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
    ($old[0]) as $o | ($new[0]) as $n | ([$n[]]) as $live |
    [$o | to_entries[]
      | select($n[.key] != null and $n[.key] != .value and (.value as $v | $live | index($v) | not))
      | {key: .value, value: $n[.key]}
    ] | from_entries
  '';

  fromSession = pkgs.writeText "zen-id-remap-from-session.jq" ''
    def unbrace: ltrimstr("{") | rtrimstr("}");
    ($declared[0]) as $d |
    (.spaces // []) as $es | (.tabs // []) as $et |
    ([$d.spaces[].uuid]) as $dsU | ([$d.pins[].id]) as $dpU |
    [
      ($d.spaces[] | . as $x | select([$es[].uuid] | index($x.uuid) | not)
        | [$es[] | select(.name == $x.name and (.uuid as $u | $dsU | index($u) | not))]
        | select(length == 1) | {key: (.[0].uuid | unbrace), value: ($x.uuid | unbrace)}),
      ($d.pins[] | . as $x | select([$et[].zenSyncId] | index($x.id) | not)
        | [$et[] | select((.pinned == true or .zenEssential == true)
            and ((._zenPinnedInitialState.entry.url // .entries[0].url) == $x.url)
            and (.zenSyncId as $u | $dpU | index($u) | not))]
        | select(length == 1) | {key: (.[0].zenSyncId | unbrace), value: ($x.id | unbrace)})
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
