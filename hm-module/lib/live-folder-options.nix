# Live-folder submodule shared by `liveFolders` and the space-scoped
# `spaces.*.liveFolders`. Space-scoped folders exclude `workspace`: it is
# derived from the owning space during desugaring (session/spaces.nix).
# `folderParentId` stays in both forms; the parent is always a regular
# folder pin, since Zen cannot nest a live folder under another live folder.
{
  lib,
  includeWorkspace ? true,
  idPrefix ? null,
}: let
  inherit (lib) mkOption types;
  stableId = import ./stable-id.nix {inherit lib;};
in
  {name, ...}: {
    options = with types;
      {
        title = mkOption {
          type = str;
          description = "Sidebar label for the folder.";
          default = name;
        };
        id = mkOption {
          type = str;
          default = stableId "liveFolder:${lib.optionalString (idPrefix != null) "${idPrefix}/"}${name}";
          defaultText = lib.literalMD "UUID derived from the attribute path";
          description = ''
            Stable folder ID, written verbatim to both state files. To adopt a
            live folder created in Zen, copy its exact id from the session file.
            The default changes when the attribute is renamed.
          '';
        };
        kind = mkOption {
          type = enum [
            "rss"
            "github:pull-requests"
            "github:issues"
          ];
          description = "Live folder provider.";
          default = "rss";
        };
        position = mkOption {
          type = ints.unsigned;
          default = 1000;
          description = "Position of the folder.";
        };
        collapsed = mkOption {
          type = bool;
          default = true;
          description = "Whether the folder starts collapsed.";
        };
        folderParentId = mkOption {
          type = nullOr str;
          default = null;
          description = ''
            Pin UUID of a declared folder pin (`isGroup = true`) that contains
            this live folder. Live folders cannot nest inside other live
            folders in Zen, so the parent must be a regular folder pin.
          '';
        };
        folderIcon = mkOption {
          type = nullOr (either str path);
          description = "Folder icon (sessions `userIcon`). Emoji, `chrome://…`, or path (`file://…`).";
          apply = v:
            if lib.isPath v
            then "file://${v}"
            else v;
          default = null;
        };
        feedUrl = mkOption {
          type = nullOr str;
          default = null;
          description = "RSS or Atom feed URL. Required when `kind = \"rss\"`.";
        };
        maxItems = mkOption {
          type = ints.positive;
          default = 10;
          description = "RSS only: maximum items shown.";
        };
        timeRange = mkOption {
          type = ints.unsigned;
          default = 0;
          description = "RSS only: only items newer than this many milliseconds; 0 keeps all.";
        };
        fetchInterval = mkOption {
          type = nullOr ints.positive;
          default = null;
          description = ''
            Refetch interval in milliseconds. Null lets the browser manage it
            (30 minutes by default; RSS feeds may tune it via their `ttl`).
          '';
        };
        github = mkOption {
          type = submodule {
            options = {
              authorMe = mkOption {
                type = bool;
                default = false;
                description = "Include items you authored.";
              };
              assignedMe = mkOption {
                type = bool;
                default = true;
                description = "Include items assigned to you.";
              };
              reviewRequested = mkOption {
                type = bool;
                default = false;
                description = "Pull requests only: include review requests.";
              };
              repoExcludes = mkOption {
                type = listOf str;
                default = [];
                description = "`owner/repo` list excluded from the query.";
              };
            };
          };
          default = {};
          description = "GitHub kinds only; ignored for RSS.";
        };
      }
      // lib.optionalAttrs includeWorkspace {
        workspace = mkOption {
          type = nullOr str;
          default = null;
          description = ''
            REQUIRED. Workspace ID owning the folder (bare UUID, as in
            `spaces.*.id`); Zen folders belong to exactly one space. Without
            declared spaces, copy Zen's auto-created space id from the
            `zen.workspaces.active` pref in `about:config`, minus the braces.
          '';
        };
      };
  }
