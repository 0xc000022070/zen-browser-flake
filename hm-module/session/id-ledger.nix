# Path -> id ledger: ids changed under a stable path are remapped before the
# writers run, so spacesForce/pinsForce never see them as undeclared.
{
  config,
  pkgs,
  lib,
  ...
}: let
  inherit (lib) getAttrFromPath getExe mkIf;

  cfg = getAttrFromPath ["programs" "zen-browser"] config;

  mkStateUpdater = import ../lib/state-writer.nix {inherit pkgs lib;};
  jq = getExe pkgs.jq;
  mozlz4a = getExe pkgs.mozlz4a;

  fromLedger = pkgs.writeText "zen-id-remap-from-ledger.jq" ''
    def kind: split("/")[0];
    def leaf: split("/")[-1];
    def missing($xs): . as $v | $xs | index($v) | not;
    # Renamed paths: pair vanished and new paths of a kind by unique leaf name, then a lone leftover pair.
    def renames($g; $a):
      [$g[] | . as $x | ($x.key | leaf) as $l
        | select([$g[] | select(.key | leaf == $l)] | length == 1)
        | [$a[] | select(.key | leaf == $l)] | select(length == 1)
        | {key: $x.value, value: .[0].value}] as $p
      | [$g[] | select(.value | missing([$p[].key]))] as $g2
      | [$a[] | select(.value | missing([$p[].value]))] as $a2
      | $p + (if ($g2 | length) == 1 and ($a2 | length) == 1 then [{key: $g2[0].value, value: $a2[0].value}] else [] end);
    ($old[0]) as $o | ($new[0]) as $n | ([$n[]]) as $live | ([$o[]]) as $was |
    [$o | to_entries[] | select(.value | missing($live))] as $stale |
    [$stale[] | select($n[.key] != null) | {key: .value, value: $n[.key]}] as $moved |
    [$stale[] | select($n[.key] == null)] as $gone |
    [$n | to_entries[] | select($o[.key] == null and (.value | missing($was)))] as $added |
    $moved + ([$gone[].key | kind] | unique | map(. as $k
      | renames([$gone[] | select(.key | kind == $k)]; [$added[] | select(.key | kind == $k)])) | add // [])
    | from_entries
  '';

  fromSession = pkgs.writeText "zen-id-remap-from-session.jq" ''
    def unbrace: ltrimstr("{") | rtrimstr("}");
    # Zen-made ids are bare ("<ms>-<n>"); declared ones may be braced.
    def pair($old; $new): {key: ($old | unbrace), value: (if ($old | startswith("{")) then ($new | unbrace) else $new end)};
    def folder_path($byId; $wsMap; $seen):
      . as $f
      | ($f.workspaceId | if . == null then "" else (unbrace | ($wsMap[.] // .)) end) as $ws
      | (if ($f.parentId != null) and ($byId[$f.parentId] != null)
            and (($seen | index($f.parentId)) == null)
         then ([$byId[$f.parentId] | folder_path($byId; $wsMap; $seen + [$f.id])] + [$f.name])
         else [$f.name] end) as $names
      | $ws + "/" + ($names | join("/"));
    ($declared[0]) as $d |
    (.spaces // []) as $es | (.tabs // []) as $et | (.folders // []) as $ef |
    ([$d.spaces[].uuid]) as $dsU | ([$d.pins[].id]) as $dpU |
    ([$d.folders[].id]) as $dfIds |
    ([$d.folders[] | {key: .id, value: .}] | from_entries) as $dfById |
    ([$ef[] | {key: .id, value: .}] | from_entries) as $efById |
    ([$d.spaces[] | . as $x | select([$es[].uuid] | index($x.uuid) | not)
      | [$es[] | select(.name == $x.name and (.uuid as $u | $dsU | index($u) | not))]
      | select(length == 1) | {key: (.[0].uuid | unbrace), value: ($x.uuid | unbrace)}]
      | from_entries) as $sm |
    ([$d.folders[] | . as $f | {
        id: $f.id,
        live: ($f.isLiveFolder // false),
        path: ($f | folder_path($dfById; $sm; []))
      }]) as $declPaths |
    ([$ef[] | select(.id as $id | $dfIds | index($id) | not) | . as $f | {
        id: $f.id,
        live: ($f.isLiveFolder // false),
        path: ($f | folder_path($efById; $sm; []))
      }]) as $oldPaths |
    [
      ($d.spaces[] | . as $x | select([$es[].uuid] | index($x.uuid) | not)
        | [$es[] | select(.name == $x.name and (.uuid as $u | $dsU | index($u) | not))]
        | select(length == 1) | {key: (.[0].uuid | unbrace), value: ($x.uuid | unbrace)}),
      ($d.pins[] | . as $x | select([$et[].zenSyncId] | index($x.id) | not)
        | [$et[] | select((.pinned == true or .zenEssential == true)
            and ((._zenPinnedInitialState.entry.url // .entries[0].url) == $x.url)
            and (.zenSyncId as $u | $dpU | index($u) | not))]
        | select(length == 1) | pair(.[0].zenSyncId; $x.id)),
      ($d.folders[] | . as $x | select([$ef[].id] | index($x.id) | not)
        | ($declPaths | map(select(.id == $x.id)) | .[0]) as $dp
        | [$oldPaths[] | select(.path == $dp.path and .live == $dp.live)]
        | select(length == 1) | pair(.[0].id; $x.id))
    ] | from_entries
  '';
in {
  config = mkIf cfg.enable {
    programs.zen-browser.activationFragments = let
      inherit (builtins) toJSON;
      inherit (lib) attrValues filter filterAttrs mapAttrs' nameValuePair;

      prefixed = prefix: mapAttrs' (k: v: nameValuePair "${prefix}/${k}" v.id);
      ledgerOf = profile:
        prefixed "pins" profile.pinsResolved
        // prefixed "spaces" profile.spaces
        // prefixed "liveFolders" profile.liveFolders;
    in
      mapAttrs' (
        profileName: profile: let
          dir = "${cfg.profilesPath}/${profile.path}";
          ledgerPath = "${dir}/zen-ids-nix-managed.json";
          sessionsFile = "${dir}/zen-sessions.jsonlz4";
          ledgerFile = pkgs.writeText "zen-ids-${profileName}.json" (toJSON (ledgerOf profile));
          declaredFile = pkgs.writeText "zen-ids-declared-${profileName}.json" (toJSON {
            spaces = map (s: {inherit (s) name uuid;}) profile.sessionStore.spaces;
            pins = map (p: {
              id = "{${p.id}}";
              inherit (p) url;
            }) (filter (p: p.url != null && !p.isGroup) (attrValues profile.pinsResolved));
            folders =
              map (f: {
                inherit (f) id name workspaceId parentId;
                isLiveFolder = f.isLiveFolder or false;
              })
              profile.sessionStore.folders;
          });

          ledgerWriter = mkStateUpdater {
            name = "zen-ids-ledger-update-${profileName}";
            logPrefix = "zen-ids";
            subject = "id ledger";
            skipSubject = "id ledger";
            stateFile = ledgerPath;
            lockFile = "${dir}/.parentlock";
            slurpfiles.ledger = ledgerFile;
            jqFilterFile = pkgs.writeText "zen-ids-ledger-filter.jq" "$ledger[0]";
            compressed = false;
            initialFile = ledgerFile;
          };
        in
          nameValuePair profileName [
            {
              priority = 5;
              requiresLock = true;
              text = ''
                ZEN_IDS_HOLD=
                ZEN_ID_REMAP="$(mktemp)"
                export ZEN_ID_REMAP
                if [ -f "${ledgerPath}" ]; then
                  ${jq} -n --slurpfile old "${ledgerPath}" --slurpfile new ${ledgerFile} -f ${fromLedger} > "$ZEN_ID_REMAP"
                elif [ -f "${sessionsFile}" ]; then
                  ${mozlz4a} -d "${sessionsFile}" "$ZEN_ID_REMAP.session" \
                    && ${jq} --slurpfile declared ${declaredFile} -f ${fromSession} "$ZEN_ID_REMAP.session" > "$ZEN_ID_REMAP"
                else
                  echo '{}' > "$ZEN_ID_REMAP"
                fi || {
                  echo "zen-ids: Failed to compute id changes for profile '${profileName}'; ids are not remapped"
                  echo '{}' > "$ZEN_ID_REMAP"
                  ZEN_IDS_HOLD=1
                }
                rm -f "$ZEN_ID_REMAP.session"
                $VERBOSE_ECHO "zen-ids: Remapping $(${jq} length "$ZEN_ID_REMAP") changed id(s) for profile '${profileName}'"
              '';
            }
            {
              priority = 90;
              requiresLock = true;
              text = ''
                if [ -z "''${ZEN_IDS_HOLD:-}" ]; then
                  ${ledgerWriter} || echo "zen-ids: Failed to write ${ledgerPath}"
                fi
                rm -f "''${ZEN_ID_REMAP:-}"
                unset ZEN_ID_REMAP
              '';
            }
          ]
      )
      (filterAttrs (_: profile: ledgerOf profile != {}) cfg.profiles);
  };
}
