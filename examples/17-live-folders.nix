# Live folders: Zen fills the folder with fetched items (RSS feed or GitHub
# queries). Member tabs are browser-owned — only the container and provider
# config are declared. State lands in two files that must share the folder id:
# zen-sessions.jsonlz4 (the sidebar folder row) and zen-live-folders.jsonlz4
# (provider config). The module writes both; runtime state the browser tracks
# (lastFetched, dismissed items, discovered repos) survives re-activation.
#
# Every live folder belongs to exactly one space, so `workspace` is required
# at profile level. Without declared spaces, copy Zen's auto-created space id
# from the `zen.workspaces.active` pref in about:config, minus the braces.
#
# GitHub kinds reuse the browser's logged-in github.com session — no token.
# Keep "zen.window-sync.enabled" = true (the default) or Zen may drop the
# entries on restore.
#
# A live folder can be nested inside a regular folder pin via `folderParentId`
# (Zen can't nest a live folder under another live folder, so the parent must
# be a declared `isGroup = true` pin).
{config, ...}: {
  programs.zen-browser.profiles.default = let
    profile = config.programs.zen-browser.profiles.default;
    workSpaceId = profile.spaces."Work".id;
    blogFolderId = profile.pins."Blogs".id;
  in {
    pins."Blogs" = {
      isGroup = true;
      workspace = workSpaceId;
      position = 399;
    };

    liveFolders = {
      "Prisma blog" = {
        kind = "rss";
        feedUrl = "https://www.prisma.io/blog/rss.xml";
        folderIcon = "https://www.prisma.io/favicon.ico";
        workspace = workSpaceId;
        position = 400;
        maxItems = 5;
        # Nest this live folder inside the "Blogs" folder pin above.
        folderParentId = blogFolderId;
        # timeRange = 86400000;   # only items from the last 24 h; 0 (default) keeps all
        # fetchInterval = 900000; # 15 min; omit to let the browser manage it
      };

      "Pull requests" = {
        kind = "github:pull-requests";
        workspace = workSpaceId;
        position = 401;
        github = {
          assignedMe = true; # default
          reviewRequested = true;
          # authorMe = true;
          # repoExcludes = ["owner/noisy-repo"];
        };
      };

      "My issues" = {
        kind = "github:issues";
        workspace = workSpaceId;
        position = 402;
        github.authorMe = true;
      };
    };

    # Space-scoped form: same options as liveFolders.* except workspace,
    # which is set to the owning space's id automatically.
    spaces."Work" = {
      liveFolders."Team PRs" = {
        kind = "github:pull-requests";
        position = 403;
        github.reviewRequested = true;
      };
    };
  };
}
