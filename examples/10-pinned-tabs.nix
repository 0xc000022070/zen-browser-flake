# Pinned tabs with groups, folders, and container assignment
# Two declaration forms, freely mixable:
#   - flat `pins`, targeting a space via `workspace = <spaceId>`
#   - `spaces.<name>.pins`, same options minus `workspace` (derived from
#     the owning space's `id`); participates in `pinsForce` accounting
#     like any other declared pin
# Folders, two forms, freely mixable:
#   - embedded: nest children under the folder pin's `pins` — `isGroup` is
#     implied, children inherit `workspace` and `folderParentId`, nesting
#     can go deeper
#   - flat: declare the folder with `isGroup = true` and point siblings at
#     it via `folderParentId = pins."<folder>".id`
# Leave `id` unset: it defaults to a UUID derived from the attribute path
# (a rename keeps the pin's state); reference it as `pins."<name>".id`.
#
# ⚠ Only if using pins or pinsForce: close Zen before home-manager switch
# (activation script needs exclusive access to modify zen-sessions.jsonlz4)
{config, ...}: {
  programs.zen-browser.profiles.default = let
    pins = {
      "Email" = {
        url = "https://mail.protonmail.com";
        position = 101;
        isEssential = true;
      };

      # Embedded form: children live inside the folder pin.
      "Dev Tools" = {
        isFolderCollapsed = false;
        editedTitle = true;
        position = 200;
        folderIcon = "chrome://browser/skin/zen-icons/selectable/eye.svg";

        pins."NixOS Packages" = {
          url = "https://search.nixos.org/packages";
          position = 201;
        };
      };

      # Flat form: same result, folder and child are siblings.
      "Reference" = {
        isGroup = true;
        position = 300;
      };
      "NixOS Options" = {
        url = "https://search.nixos.org/options";
        folderParentId = config.programs.zen-browser.profiles.default.pins."Reference".id;
        position = 301;
      };
    };
  in {
    pinsForce = true;
    pinsForceAction = "remove"; # omit or "demote" to keep undeclared pins as normal tabs
    inherit pins;

    # Space-scoped form: pins declared under the space that owns them.
    spaces."Work" = {
      position = 1000;

      pins."GitHub" = {
        url = "https://github.com";
        position = 102;
      };
    };
  };
}
