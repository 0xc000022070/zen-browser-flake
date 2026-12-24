# Space routing: rules that send a URL to a specific space when a tab opens,
# plus a global default for links opened from outside the browser. State lands
# in zen-space-routing.jsonlz4, independent of the session file. Undeclared
# routes Zen created are preserved unless `force = true`; runtime edits to a
# declared route are overwritten on re-activation.
#
# `openIn` / `defaultExternalRoute` take a space id or the literal
# "most-recent-space" / "little-window". A space id is brace-wrapped internally to match Zen's
# workspace uuid — declare it here without braces, exactly like `pins.workspace`.
{ config, ... } : {
  programs.zen-browser.profiles.default = let
    profile = config.programs.zen-browser.profiles.default;
    workId = profile.spaces."Work".id;
    personalId = profile.pins."Personal".id;
  in {
    spaceRouting = {
      # Link previews / external opens with no matching rule land here.
      defaultExternalRoute = workId;

      routes = {
        "github" = {
          reference = "github.com";
          matchType = "contains"; # default
          openIn = workId;
        };

        # Exact host match, protocol/www/trailing-slash normalized.
        "reddit" = {
          reference = "reddit.com";
          matchType = "equal-to";
          openIn = personalId;
        };

        # Any *.slack.com URL.
        "slack" = {
          reference = "https?://.*\\.slack\\.com";
          matchType = "regex";
          openIn = workId;
        };
      };
    };

    # Space-scoped form: same options as spaceRouting.routes.* except openIn,
    # which is set to the owning space's id automatically. Only `reference` is
    # required; `matchType` defaults to "contains" and `id` defaults to the
    # attribute name (namespaced per space, so equal names don't collide).
    spaces = {
      "Work" = {
        routes."Jira" = {
          reference = "atlassian.net"; # matchType = "contains" (default)
        };
      };

      "Personal" = {
        routes."YouTube" = {
          reference = "youtube.com"; # matchType = "contains" (default)
        };
      };
    };
  };
}
