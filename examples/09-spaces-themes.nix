# Zen Spaces with custom gradient themes
# Spaces are workspaces for organizing tabs across different contexts.
# ⚠ Only if using spaces or spacesForce: close Zen before home-manager switch
# (activation script decompresses zen-sessions.jsonlz4, modifies with jq, recompresses)
{
  programs.zen-browser.profiles.default = {
    spacesForce = true; # Delete spaces not declared here
    spaces = {
      "Personal" = {
        position = 1000;
        icon = "🏠";

        # Pins can be declared under their space instead of the flat
        # `pins` + `workspace` pairing (see 10-pinned-tabs.nix).
        pins."Email" = {
          url = "https://mail.protonmail.com";
          position = 100;
        };
      };
      "Work" = {
        position = 2000;
        icon = "💼";
        theme = {
          type = "gradient";
          colors = [
            {
              red = 100;
              green = 150;
              blue = 200;
              algorithm = "floating";
              type = "explicit-lightness";
              lightness = 50;
            }
          ];
          opacity = 0.8;
          texture = 0.5;
        };
      };
      "Shopping" = {
        position = 3000;
        icon = "💸";
      };
    };
  };
}
# Note: renaming a space or changing its id keeps its tabs: the next switch
# moves them to the new id.

