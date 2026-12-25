# Code is copied, not symlinked: Zen rewrites every boost's files on any save.
# Runs without declared boosts too, to remove previously declared ones.
{
  config,
  pkgs,
  lib,
  ...
}: let
  inherit (lib) getAttrFromPath mkIf mkOption setAttrByPath types;

  modulePath = [
    "programs"
    "zen-browser"
  ];

  cfg = getAttrFromPath modulePath config;

  mkStateUpdater = import ./lib/state-writer.nix {inherit pkgs lib;};
  stableId = import ./lib/stable-id.nix {inherit lib;};

  boostDefaults = {
    dotAngleDeg = 131.61;
    dotPos = {
      x = 0.76;
      y = 0.66;
    };
    dotDistance = 0.91;
    secondaryDotAngleDegDelta = 55;
    secondaryDotPos = {
      x = 0.5;
      y = 0.81;
    };
    brightness = 0.5;
    saturation = 0.5;
    contrast = 0.75;
    fontFamily = "";
    enableColorBoost = false;
    smartInvert = false;
    autoTheme = false;
    textCaseOverride = "none";
    sizeOverride = 1;
  };
in {
  options = setAttrByPath modulePath {
    profiles = mkOption {
      type = with types;
        attrsOf (
          submodule (
            {...}: {
              options.boosts = mkOption {
                type = attrsOf (submodule ({name, ...}: {
                  options = {
                    name = mkOption {
                      type = str;
                      default = name;
                      description = "Name shown in the site panel.";
                    };
                    zaps = mkOption {
                      type = listOf str;
                      default = [];
                      example = ["#related" ".ad-banner"];
                      description = "CSS selectors of elements to hide.";
                    };
                    focus = mkOption {
                      type = listOf str;
                      default = [];
                      example = ["article"];
                      description = "CSS selectors of the only elements to keep; the rest of the page is hidden. No effect on pages where none match.";
                    };
                    css = mkOption {
                      type = lines;
                      default = "";
                      description = "CSS applied to the site. Needs `!important` to override the site's own rules.";
                    };
                    js = mkOption {
                      type = lines;
                      default = "";
                      description = "JavaScript run once per top-level page load with the page's privileges. Requires Zen 1.28b or later; ends up world-readable in the Nix store.";
                    };
                  };
                }));
                default = {};
                example = {"www.youtube.com".zaps = ["#related"];};
                description = "Boosts keyed by exact host (`www.example.com` and `example.com` are different sites).";
              };
            }
          )
        );
    };
  };

  config = mkIf cfg.enable {
    programs.zen-browser.activationFragments = let
      inherit (builtins) toJSON;
      inherit (lib) concatStrings mapAttrs mapAttrs' mapAttrsToList nameValuePair optionalString;
    in
      mapAttrs' (
        profileName: profile: let
          profileDir = "${cfg.profilesPath}/${profile.path}";

          declared =
            mapAttrs (host: boost: {
              id = stableId "boost:${host}";
              inherit (boost) css js;
              boostData = {
                boostName = boost.name;
                zapSelectors = boost.zaps;
                focusSelectors = boost.focus;
                changeWasMade = true;
              };
            })
            profile.boosts;

          declaredFile = pkgs.writeText "zen-declared-boosts-${profileName}.json" (toJSON (
            mapAttrs (_: b: {inherit (b) id boostData;}) declared
          ));
          defaultsFile = pkgs.writeText "zen-boost-defaults.json" (toJSON boostDefaults);
          managedFile = pkgs.writeText "zen-managed-boosts-${profileName}.json" (toJSON (
            mapAttrs' (host: b: nameValuePair b.id host) declared
          ));
          emptyFile = pkgs.writeText "zen-managed-boosts-empty.json" "{}";

          installCode = id: extension: code: let
            target = ''"$CODE_DIR/${id}.${extension}"'';
          in
            if lib.trim code == ""
            then ''
              rm -f ${target} || exit 1
            ''
            else ''
              mkdir -p "$CODE_DIR" && install -m600 ${pkgs.writeText "zen-boost-${id}.${extension}" code} ${target} || exit 1
            '';

          updateScript = mkStateUpdater {
            name = "zen-boosts-update-${profileName}";
            logPrefix = "zen-boosts";
            subject = "boosts";
            skipSubject = "boosts";
            stateFile = "${profileDir}/zen-boosts.jsonlz4";
            lockFile = "${profileDir}/.parentlock";
            slurpfiles = {
              declared = declaredFile;
              defaults = defaultsFile;
              managed = ''"$MANAGED_INPUT"'';
            };
            preChecks = ''
              CODE_DIR="${profileDir}/zen-boosts"
              MANAGED_FILE="${profileDir}/zen-boosts-nix-managed.json"
              MANAGED_INPUT="$MANAGED_FILE"
              if [ ! -f "$MANAGED_FILE" ]; then
                ${optionalString (declared == {}) "exit 0"}
                MANAGED_INPUT=${emptyFile}
              fi
            '';
            initialFile = pkgs.writeText "zen-initial-boosts-${profileName}.json" (toJSON (
              mapAttrs (_: b: {
                activeBoostId = b.id;
                boostEntries.${b.id}.boostData = boostDefaults // b.boostData;
              })
              declared
            ));
            jqFilterFile = pkgs.writeText "zen-boosts-filter.jq" ''
              $declared[0] as $decl |
              reduce ($managed[0] | to_entries[]) as {key: $id, value: $host} (
                (if type == "object" then . else {} end);
                if .[$host] == null or $decl[$host].id == $id then .
                else
                  del(.[$host].boostEntries[$id])
                  | if .[$host].activeBoostId == $id then .[$host].activeBoostId = null else . end
                  | if (.[$host].boostEntries | length) == 0 then del(.[$host]) else . end
                end
              ) |
              reduce ($decl | to_entries[]) as {key: $host, value: $b} (.;
                .[$host].activeBoostId = $b.id
                | .[$host].boostEntries[$b.id].boostData |= ($defaults[0] + (. // {}) + $b.boostData)
              )
            '';
            postApply = ''
              STALE_IDS="$(${lib.getExe pkgs.jq} -r --slurpfile current ${managedFile} \
                'keys - ($current[0] | keys) | .[]' "$MANAGED_INPUT")" || exit 1
              for id in $STALE_IDS; do
                rm -f "$CODE_DIR/$id.css" "$CODE_DIR/$id.js" || exit 1
              done
              ${concatStrings (mapAttrsToList (_: b: installCode b.id "css" b.css + installCode b.id "js" b.js) declared)}
              ${
                if declared == {}
                then ''rm -f "$MANAGED_FILE" || exit 1''
                else ''install -m600 ${managedFile} "$MANAGED_FILE" || exit 1''
              }
            '';
          };
        in
          nameValuePair profileName [
            {
              priority = 60;
              requiresLock = true;
              skipSubject = "boosts";
              text = ''
                ${updateScript}
                if [[ "$?" -eq 0 ]]; then
                  $VERBOSE_ECHO "zen-boosts: Updated boosts for profile '${profileName}'"
                else
                  echo "zen-boosts: Failed to update boosts for profile '${profileName}'!" >&2
                fi
              '';
            }
          ]
      )
      cfg.profiles;
  };
}
