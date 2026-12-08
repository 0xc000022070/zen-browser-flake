#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."

upstream=zen-browser/desktop
repo=${GITHUB_REPOSITORY:-0xc000022070/zen-browser-flake}
systems=(x86_64-linux aarch64-linux aarch64-darwin)

asset_name() {
    case "$1" in
        aarch64-darwin) echo zen.macos-universal.dmg ;;
        *-linux) echo "zen.linux-${1%-linux}.tar.xz" ;;
        *)
            printf 'Unsupported system: %s\n' "$1" >&2
            return 1
            ;;
    esac
}

release_asset() {
    local name
    name=$(asset_name "$1")
    jq -ec --arg name "${name}" '
        [.assets[] | select(.name == $name)] |
        if length == 1 then .[0] | {id, updated_at, digest}
        else error("expected exactly one release asset named " + $name)
        end |
        select((.id | type == "number") and (.updated_at | type == "string")
               and (.digest | strings | test("^sha256:[0-9a-f]{64}$")))
    ' <<<"$2"
}

download_asset() {
    local asset=$1 path=$2 id digest actual
    id=$(jq -er .id <<<"${asset}")
    digest=$(jq -er .digest <<<"${asset}")
    gh api -H 'Accept: application/octet-stream' "repos/${upstream}/releases/assets/${id}" >"${path}"
    actual=$(sha256sum "${path}")
    if [[ "sha256:${actual%% *}" != "${digest}" ]]; then
        echo "Release asset ${id} no longer matches its recorded SHA-256" >&2
        return 1
    fi
}

prefetch() {
    local system=$1 url=$2 result platform_ini name milestone=
    local args=()
    if [[ "${system}" == *-linux ]]; then
        args+=(--unpack)
    fi
    name=$(asset_name "${system}")
    result=$(nix store prefetch-file --json --hash-type sha256 --name "${name}" "${args[@]}" "${url}")
    if [[ "${system}" == *-linux ]]; then
        platform_ini="$(jq -er .storePath <<<"${result}")/platform.ini"
        if [[ -f "${platform_ini}" ]]; then
            milestone=$(sed -n 's/^Milestone=//p' "${platform_ini}" | tr -d '[:space:]')
        fi
    fi
    jq -ec --arg milestone "${milestone}" '
        {sha256: .hash} + (if $milestone == "" then {} else {firefoxVersion: $milestone} end)
    ' <<<"${result}"
}

prepare() {
    local only_check=$1 tags beta_tag beta beta_version beta_sha twilight twilight_version release_tag stamp snapshot
    local system asset data name url candidate previous updated source mirror mirrors='{}'
    local beta_targets=() beta_pin_changes=() twilight_targets=()
    tags=$(gh api "repos/${upstream}/tags")
    beta_tag=$(jq -ec 'first(.[] | select(.name | test("^([0-9]+[.])+[0-9]+b$")))' <<<"${tags}")
    beta_version=$(jq -er '.name' <<<"${beta_tag}")
    beta_sha=$(jq -er '.commit.sha | select(test("^[0-9a-f]{40}$"))' <<<"${beta_tag}")
    beta=$(gh api "repos/${upstream}/releases/tags/${beta_version}")
    twilight=$(gh api "repos/${upstream}/releases/tags/twilight-1")
    twilight_version=$(jq -er '.name | match("([0-9]+[.])+[0-9]+(t|-t[.][0-9]+)").string' <<<"${twilight}")

    # Every platform compares its own asset, even if the release tag never changes.
    snapshot='[]'
    for system in "${systems[@]}"; do
        asset=$(release_asset "${system}" "${twilight}")
        snapshot=$(jq -c --argjson asset "${asset}" '. + [$asset]' <<<"${snapshot}")
    done
    stamp=$(jq -er 'map(.updated_at | fromdateiso8601) | max' <<<"${snapshot}")
    release_tag=$(printf '%s' "${snapshot}" | sha256sum)
    release_tag="${twilight_version}-${stamp}-${release_tag:0:12}"

    candidate=$(jq -c . sources.json)
    for system in "${systems[@]}"; do
        asset=$(release_asset "${system}" "${beta}")
        if jq -e --arg system "${system}" --arg sha "${beta_sha}" --argjson asset "${asset}" '
            .variants.beta[$system].sha1 != $sha or .metadata_for.beta.assets[$system] != $asset
        ' <<<"${candidate}" >/dev/null; then
            beta_targets+=("${system}")
        fi
        asset=$(release_asset "${system}" "${twilight}")
        if jq -e --arg system "${system}" --argjson asset "${asset}" '.metadata_for.twilight.assets[$system] != $asset' <<<"${candidate}" >/dev/null; then
            twilight_targets+=("${system}")
        fi
    done

    if ((${#beta_targets[@]} + ${#twilight_targets[@]} == 0)); then
        output should_update false
        return
    fi
    output should_update true
    if "${only_check}"; then
        return
    fi

    scratch=$(mktemp -d)
    for system in "${beta_targets[@]}"; do
        asset=$(release_asset "${system}" "${beta}")
        name=$(asset_name "${system}")
        url="https://github.com/${upstream}/releases/download/${beta_version}/${name}"
        download_asset "${asset}" "${scratch}/${name}"
        data=$(prefetch "${system}" "file://${scratch}/${name}")
        previous=$(jq -cS --arg system "${system}" '.variants.beta[$system]' <<<"${candidate}")
        updated=$(jq -cS --arg version "${beta_version}" --arg sha "${beta_sha}" --arg url "${url}" '
            {$version, sha1: $sha, $url} + .
        ' <<<"${data}")
        candidate=$(jq -c --arg system "${system}" --argjson data "${updated}" --argjson asset "${asset}" '
            .variants.beta[$system] = $data |
            .metadata_for.beta.assets[$system] = $asset
        ' <<<"${candidate}")
        if [[ "${previous}" != "${updated}" ]]; then
            beta_pin_changes+=("${system}")
        fi
    done

    for system in "${twilight_targets[@]}"; do
        asset=$(release_asset "${system}" "${twilight}")
        name=$(asset_name "${system}")
        source="https://github.com/${upstream}/releases/download/twilight-1/${name}"
        mirror="https://github.com/${repo}/releases/download/${release_tag}/${name}"

        # Download by asset ID to hash the exact artifact described by this snapshot.
        download_asset "${asset}" "${scratch}/${name}"
        data=$(prefetch "${system}" "file://${scratch}/${name}")
        candidate=$(jq -c --arg system "${system}" --arg version "${twilight_version}" \
            --arg source "${source}" --arg mirror "${mirror}" --argjson data "${data}" --argjson asset "${asset}" '
            .variants["twilight-official"][$system] = ({$version, url: $source} + $data) |
            .variants.twilight[$system] = (.variants["twilight-official"][$system] | .url = $mirror) |
            .metadata_for.twilight.assets[$system] = $asset
        ' <<<"${candidate}")
        mirrors=$(jq -c --arg system "${system}" --argjson asset "${asset}" '.[$system] = $asset' <<<"${mirrors}")
    done
    candidate=$(jq -c 'del(.metadata_for.twilight.last_updated_at)' <<<"${candidate}")

    local message='chore(update):' advance_beta=false
    if [[ ${#beta_pin_changes[@]} -gt 0 ]]; then
        # revert-beta.yml uses this subject prefix to find Beta updates.
        message+=" beta @ ${beta_pin_changes[*]} to ${beta_version}"
        advance_beta=true
    fi
    if [[ ${#twilight_targets[@]} -gt 0 ]]; then
        if "${advance_beta}"; then
            message+=' and'
        fi
        message+=" twilight @ ${twilight_targets[*]} to ${twilight_version}#${stamp}"
    fi
    if [[ "${message}" == 'chore(update):' ]]; then
        message+=' record release asset identities'
    fi

    output sources "${candidate}"
    output mirrors "${mirrors}"
    output mirror_tag "${release_tag}"
    output commit_message "${message}"
    output should_advance_beta "${advance_beta}"
}

publish_mirrors() {
    local tag=$1 mirrors=$2 info system asset name digest existing existing_digest is_draft starter_id mirror_count
    local files=()

    mirror_count=$(jq length <<<"${mirrors}")
    if [[ "${mirror_count}" == 0 ]]; then
        return
    fi

    # A previous run may have uploaded verified mirrors before its branch push failed.
    if ! info=$(gh release view --repo "${repo}" "${tag}" --json isDraft,assets); then
        info=null
    fi
    is_draft=$(jq -r .isDraft <<<"${info}")
    scratch=$(mktemp -d)

    for system in "${systems[@]}"; do
        asset=$(jq -c --arg system "${system}" '.[$system]' <<<"${mirrors}")
        if [[ "${asset}" == null ]]; then
            continue
        fi

        name=$(asset_name "${system}")
        digest=$(jq -r .digest <<<"${asset}")
        existing=$(jq -c --arg name "${name}" 'first(.assets[]? | select(.name == $name)) // null' <<<"${info}")
        existing_digest=$(jq -r .digest <<<"${existing}")
        if [[ "${existing_digest}" == "${digest}" ]]; then
            continue
        fi

        starter_id=
        if [[ "${is_draft}" == true ]] &&
            jq -e '.state == "starter" and .size == 0' <<<"${existing}" >/dev/null; then
            # GitHub can leave an empty starter after an interrupted upload.
            starter_id=$(jq -er '.apiUrl | split("/") | last | select(test("^[0-9]+$"))' <<<"${existing}")
        elif [[ "${existing}" != null || "${is_draft}" == false ]]; then
            echo "Existing mirror ${tag}/${name} differs from the verified asset" >&2
            return 1
        fi

        download_asset "${asset}" "${scratch}/${name}"
        if [[ -n "${starter_id}" ]]; then
            gh api --method DELETE "repos/${repo}/releases/assets/${starter_id}"
        fi
        files+=("${scratch}/${name}")
    done

    if [[ "${info}" == null ]]; then
        gh release create --repo "${repo}" "${tag}" "${files[@]}" --target "${GITHUB_SHA:?missing GitHub workflow commit}" \
            --title "${tag}" --latest=false \
            --notes "Verified assets from https://github.com/${upstream}/releases/tag/twilight-1"
    elif [[ "${is_draft}" == true ]]; then
        if [[ ${#files[@]} -gt 0 ]]; then
            gh release upload --repo "${repo}" "${tag}" "${files[@]}"
        fi
        gh release edit --repo "${repo}" "${tag}" --draft=false --latest=false
    fi
}

output() {
    printf '%s=%s\n' "$1" "$2" >>"${GITHUB_OUTPUT:-/dev/stdout}"
}

scratch=
trap 'if [[ -n "${scratch}" ]]; then rm -rf -- "${scratch}"; fi' EXIT

case "${1:-}" in
    --only-check) prepare true ;;
    --prepare) prepare false ;;
    --publish-mirrors) publish_mirrors "${CANDIDATE_MIRROR_TAG:?missing mirror tag}" "${CANDIDATE_MIRRORS:?missing mirrors}" ;;
    *)
        echo "Usage: $0 --only-check | --prepare | --publish-mirrors" >&2
        exit 2
        ;;
esac
