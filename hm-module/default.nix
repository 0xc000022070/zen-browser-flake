{
  home-manager,
  self,
  name,
}: {
  config,
  pkgs,
  lib,
  ...
}: let
  inherit (lib) getAttrFromPath mkIf;

  modulePath = [
    "programs"
    "zen-browser"
  ];

  cfg = getAttrFromPath modulePath config;

  mkSinePack = {}: let
    sources = builtins.fromJSON (builtins.readFile "${self}/sources.json");
  in {
    manager = pkgs.fetchFromGitHub {
      inherit (sources.addons.sine.manager) owner repo rev hash;
    };
    bootloader = pkgs.fetchFromGitHub {
      inherit (sources.addons.sine.bootloader) owner repo rev hash;
    };
  };

  applicationName = "Zen";
  linuxConfigPath = "${config.xdg.configHome}/zen";
  darwinConfigPath = "${config.home.homeDirectory}/Library/Application Support/Zen";

  mkFirefoxModule = import "${home-manager.outPath}/modules/programs/firefox/mkFirefoxModule.nix";

  toWidgetId = import ./lib/widget-id.nix {inherit lib;};
in {
  imports = [
    (mkFirefoxModule {
      inherit modulePath;
      name = applicationName;
      wrappedPackageName = "zen-${name}";
      unwrappedPackageName = "zen-${name}-unwrapped";
      platforms = {
        linux.configPath = linuxConfigPath;
        darwin = {
          configPath = darwinConfigPath;
          defaultsId = "app.zen-browser.zen";
        };
      };
    })
    (import ./package.nix {inherit self name mkSinePack;})
    (import ./activation.nix)
    (import ./session/store.nix)
    (import ./session/spaces.nix)
    (import ./session/pins.nix)
    (import ./session/joined-tabs.nix)
    (import ./session/live-folders.nix)
    (import ./session/space-routing.nix)
    (import ./session/id-ledger.nix)
    (import ./keyboard-shortcuts.nix)
    (import ./boosts.nix)
    (import ./extension-buttons.nix)
    (import ./mods.nix)
    (import ./sine.nix {inherit mkSinePack;})
    (import ./default-browser.nix {inherit name;})
    (import ./presets/catppuccin.nix {inherit self;})
    (import ./presets/betterfox.nix {inherit self;})
    (import ./presets/arkenfox.nix {inherit self;})
    (import ./presets/cleanup.nix)
  ];

  config = mkIf cfg.enable {
    warnings = let
      essentialPinsWarning = let
        hasIssue = lib.any (
          profile:
            ((profile.settings or {})."zen.window-sync.enabled" or true)
            == false
            && lib.any (p: p.isEssential or false) (lib.attrValues (profile.pinsResolved or {}))
        ) (lib.attrValues cfg.profiles);
      in
        if hasIssue
        then ''
          [Zen Browser] You have essential pins (isEssential = true) but window-sync is disabled.
          Essentials may not display. Consider enabling window-sync, e.g. with:
            "zen.window-sync.enabled" = true;
            "zen.window-sync.sync-only-pinned-tabs" = true;
        ''
        else null;

      liveFoldersWindowSyncWarning = let
        hasIssue = lib.any (
          profile:
            ((profile.settings or {})."zen.window-sync.enabled" or true)
            == false
            && (profile.liveFolders or {}) != {}
        ) (lib.attrValues cfg.profiles);
      in
        if hasIssue
        then ''
          [Zen Browser] You have liveFolders but window-sync is disabled. Zen restores live
          folders through the synced window; without it the folder may not attach and Zen
          can clear zen-live-folders.jsonlz4 on its next save. Consider:
            "zen.window-sync.enabled" = true;
        ''
        else null;

      pinIconIgnoredWarnings = lib.concatLists (
        lib.mapAttrsToList (
          profileName: profile:
            lib.concatLists (
              lib.mapAttrsToList (
                pinName: pin:
                  lib.optional ((pin.icon or null) != null) ''
                    [Zen Browser] '${profileName}' / '${pinName}': `pins.*.icon` does nothing — tab icons are not declarative here; set them in Zen for now. Folders only: `folderIcon` with `isGroup`; workspaces: `spaces.*.icon`.
                  ''
              )
              (profile.pinsResolved or {})
            )
        )
        cfg.profiles
      );

      urlOnFolderWarnings = lib.concatLists (
        lib.mapAttrsToList (
          profileName: profile:
            lib.concatLists (
              lib.mapAttrsToList (
                pinName: pin:
                  lib.optional (pin.isGroup && (pin.url or null) != null) ''
                    [Zen Browser] '${profileName}' / '${pinName}': `url` does nothing on a folder pin — folders have no page. Note that nesting child pins under a pin makes it a folder (`isGroup` is implied).
                  ''
              )
              (profile.pinsResolved or {})
            )
        )
        cfg.profiles
      );

      folderIconMisuseWarnings = lib.concatLists (
        lib.mapAttrsToList (
          profileName: profile:
            lib.concatLists (
              lib.mapAttrsToList (
                pinName: pin:
                  lib.optional ((pin.folderIcon or null) != null && !(pin.isGroup or false)) ''
                    [Zen Browser] '${profileName}' / '${pinName}': `folderIcon` only applies when `isGroup = true`; ignored here.
                  ''
              )
              (profile.pinsResolved or {})
            )
        )
        cfg.profiles
      );
      hiddenPanelButtonWarnings = lib.concatLists (
        lib.mapAttrsToList (
          profileName: profile:
            lib.optional (
              ((profile.extensionButtons or {})."unified-extensions-area" or [])
              != []
              && !((profile.settings or {}) ? "zen.theme.hide-unified-extensions-button")
            ) ''
              [Zen Browser] '${profileName}': buttons declared in 'unified-extensions-area' sit behind the
              extensions (puzzle) button, which Zen hides by default. Set it explicitly, e.g.:
                "zen.theme.hide-unified-extensions-button" = false;
              (true keeps it hidden and silences this warning.)
            ''
        )
        cfg.profiles
      );
      keyboardShortcutsVersionWarnings =
        lib.mapAttrsToList (profileName: _: ''
          [Zen Browser] '${profileName}': keyboardShortcutsVersion has no effect since Zen 1.24b
          (shortcuts moved to about:keyboard / customKeys.json, which has no schema version). Remove it.
        '')
        (lib.filterAttrs (_: profile: (profile.keyboardShortcutsVersion or null) != null) cfg.profiles);
      explicitIdWarnings = let
        stableId = import ./lib/stable-id.nix {inherit lib;};
        derived = kind: prefix: n: stableId "${kind}:${lib.optionalString (prefix != null) "${prefix}/"}${n}";
        pinPaths = prefix: label: pins:
          lib.concatLists (lib.mapAttrsToList (n: p:
            lib.optional (p.id != derived "pin" prefix n) "${label}${n}"
            ++ pinPaths p.id "${label}${n}.pins." p.pins)
          pins);
        liveFolderPaths = prefix: label: lfs:
          map (n: "${label}${n}") (lib.attrNames (lib.filterAttrs (n: lf: lf.id != derived "liveFolder" prefix n) lfs));
        explicitPaths = profile: let
          desugared = lib.concatLists (lib.mapAttrsToList (sn: s: map (n: "spaces/${sn}/${n}") (lib.attrNames s.pins ++ lib.attrNames s.liveFolders)) profile.spaces);
          own = attrs: removeAttrs attrs desugared;
        in
          map (n: "spaces.${n}") (lib.attrNames (lib.filterAttrs (n: s: s.id != derived "space" null n) profile.spaces))
          ++ lib.concatLists (lib.mapAttrsToList (sn: s:
            pinPaths s.id "spaces.${sn}.pins." s.pins
            ++ liveFolderPaths s.id "spaces.${sn}.liveFolders." s.liveFolders)
          profile.spaces)
          ++ pinPaths null "pins." (own profile.pins)
          ++ liveFolderPaths null "liveFolders." (own profile.liveFolders);
      in
        lib.mapAttrsToList (profileName: paths: ''
          [Zen Browser] '${profileName}': `id` is set on ${lib.concatStringsSep ", " paths}.
          Leave it unset: the default is derived from the attribute path, and the next switch moves
          their state to it. Reference ids as `spaces."<name>".id` / `pins."<name>".id` instead of copying UUIDs.
        '')
        (lib.filterAttrs (_: paths: paths != []) (lib.mapAttrs (_: explicitPaths) cfg.profiles));
      danglingSpaceWarnings = lib.concatLists (lib.mapAttrsToList (profileName: profile: let
        declared = map (s: s.id) (lib.attrValues profile.spaces);
        refs =
          lib.mapAttrsToList (n: p: {
            path = "pins.${n}.workspace";
            id = p.workspace or null;
          })
          profile.pinsResolved
          ++ lib.mapAttrsToList (n: lf: {
            path = "liveFolders.${n}.workspace";
            id = lf.workspace or null;
          })
          profile.liveFolders
          ++ lib.mapAttrsToList (n: r: {
            path = "spaceRouting.routes.${n}.openIn";
            id = r.openIn;
          })
          profile.spaceRouting.routes
          ++ [
            {
              path = "spaceRouting.defaultExternalRoute";
              id = profile.spaceRouting.defaultExternalRoute;
            }
          ];
        dangling = lib.filter (r: r.id != null && !lib.elem r.id (declared ++ ["most-recent-space" "little-window"])) refs;
      in
        lib.optional (declared != [] && dangling != []) ''
          [Zen Browser] '${profileName}': ${lib.concatMapStringsSep ", " (r: "${r.path} = \"${r.id}\"") dangling} match no declared space.
          If that is a space's former `id`, reference `spaces."<name>".id` instead${lib.optionalString profile.spacesForce "; spacesForce deletes any undeclared space"}.
        '')
      cfg.profiles);
    in
      lib.filter (w: w != null) ([essentialPinsWarning liveFoldersWindowSyncWarning] ++ pinIconIgnoredWarnings ++ urlOnFolderWarnings ++ folderIconMisuseWarnings ++ hiddenPanelButtonWarnings ++ keyboardShortcutsVersionWarnings ++ explicitIdWarnings ++ danglingSpaceWarnings);

    assertions = let
      isSignedDarwin = pkgs.stdenv.hostPlatform.isDarwin && cfg.darwin.packageMode == "signed";

      # Only deliverable by writing inside the .app, which signed mode refuses.
      signedDarwinAssertions =
        lib.mapAttrsToList (option: used: {
          assertion = !(isSignedDarwin && used);
          message = ''
            ${option} is unsupported with programs.zen-browser.darwin.packageMode = "signed",
            because it can only be applied by modifying the Zen application bundle.
            Set darwin.packageMode = "wrapped" to enable it, at the cost of the upstream signature.
          '';
        }) {
          "programs.zen-browser.extraPrefs" = cfg.extraPrefs != "";
          "programs.zen-browser.extraPrefsFiles" = cfg.extraPrefsFiles != [];
          "programs.zen-browser.pkcs11Modules" = cfg.pkcs11Modules != [];
        };
    in
      [
        {
          assertion = cfg.icon == null || pkgs.stdenv.hostPlatform.isLinux;
          message = "The 'icon' option is only supported on Linux.";
        }
        {
          assertion = cfg.env == {} || pkgs.stdenv.hostPlatform.isLinux;
          message = "The 'env' option is only supported on Linux.";
        }
        {
          assertion = !cfg.nixGL.enable || (config.lib ? nixGL && config.lib.nixGL ? wrap);
          message = "You don't meet the requirements to use the 'nixGL.enable' option. See https://github.com/nix-community/nixGL for details.";
        }
      ]
      ++ signedDarwinAssertions
      ++ (lib.mapAttrsToList (profileName: profile: {
          # Both modes: the bootloader injection only knows $out/lib/zen-bin-*.
          assertion = !(pkgs.stdenv.hostPlatform.isDarwin && profile.sine.enable);
          message = "Profile '${profileName}': sine.enable is not supported on macOS. Sine installs a bootloader inside the Zen application, which would break the upstream code signature and is not implemented for the macOS app layout.";
        })
        cfg.profiles)
      ++ (lib.mapAttrsToList (profileName: profile: {
          assertion = !(profile.sine.enable && profile.mods != []);
          message = "Profile '${profileName}': sine.enable and mods options are mutually exclusive. When sine.enable is true, mods must be empty.";
        })
        cfg.profiles)
      ++ (lib.mapAttrsToList (profileName: profile: {
          assertion = !(profile.sine.mods != [] && !profile.sine.enable);
          message = "Profile '${profileName}': sine.mods requires sine.enable to be true.";
        })
        cfg.profiles)
      ++ (lib.mapAttrsToList (profileName: profile: {
          assertion = !(profile.sine.enable && (cfg.extraPrefs != "" || cfg.extraPrefsFiles != []));
          message = "Profile '${profileName}': sine.enable is mutually exclusive with extraPrefs and extraPrefsFiles. Both claim general.config.filename in the application directory and sine's bootloader wins, so the extra prefs would be dropped without notice. Put them in profiles.${profileName}.settings instead.";
        })
        cfg.profiles)
      ++ (lib.flatten (lib.mapAttrsToList (
          profileName: profile:
            lib.mapAttrsToList (groupName: group: [
              {
                assertion = builtins.length group.tabs >= 2;
                message = "Profile '${profileName}' joinedTabs '${groupName}': at least two tabs are required.";
              }
              {
                assertion = builtins.length group.tabs <= 3;
                message = "Profile '${profileName}' joinedTabs '${groupName}': at most three tabs are allowed.";
              }
              {
                assertion = group.sizes == [] || builtins.length group.sizes == builtins.length group.tabs;
                message = "Profile '${profileName}' joinedTabs '${groupName}': sizes length (${toString (builtins.length group.sizes)}) must match tabs length (${toString (builtins.length group.tabs)}).";
              }
              {
                assertion = group.sizes == [] || lib.foldl' (a: b: a + b) 0 group.sizes == 100;
                message = "Profile '${profileName}' joinedTabs '${groupName}': sizes must sum to 100 (got ${toString (lib.foldl' (a: b: a + b) 0 group.sizes)}).";
              }
              {
                assertion =
                  group.folderParentId
                  == null
                  || lib.any (p: p.isGroup && p.id == group.folderParentId) (lib.attrValues (profile.pinsResolved or {}));
                message = "Profile '${profileName}' joinedTabs '${groupName}': folderParentId must match the id of a pin with isGroup = true.";
              }
            ])
            (profile.joinedTabs or {})
        )
        cfg.profiles))
      ++ (lib.flatten (lib.mapAttrsToList (
          profileName: profile:
            lib.mapAttrsToList (lfName: lf: [
              {
                assertion = lf.kind != "rss" || lf.feedUrl != null;
                message = "Profile '${profileName}' liveFolders '${lfName}': feedUrl is required when kind = \"rss\".";
              }
              {
                assertion = lf.kind == "rss" || lf.feedUrl == null;
                message = "Profile '${profileName}' liveFolders '${lfName}': feedUrl only applies to kind = \"rss\".";
              }
              {
                assertion = lf.workspace or null != null;
                message = "Profile '${profileName}' liveFolders '${lfName}': workspace is required — Zen folders belong to exactly one space. Use spaces.<name>.liveFolders, or set workspace to a space id (without declared spaces: copy the zen.workspaces.active pref from about:config, minus the braces).";
              }
              {
                assertion =
                  lf.folderParentId
                  == null
                  || lib.any (p: p.isGroup && p.id == lf.folderParentId) (lib.attrValues (profile.pinsResolved or {}));
                message = "Profile '${profileName}' liveFolders '${lfName}': folderParentId must match the id of a pin with isGroup = true.";
              }
            ])
            (profile.liveFolders or {})
        )
        cfg.profiles))
      ++ (lib.mapAttrsToList (profileName: profile: let
          # Spaces, pins, joinedTabs and liveFolders all become rows keyed by
          # id in zen-sessions.jsonlz4, so they share one id namespace: the
          # upsert merges entries sharing an id into the first declaration and
          # silently drops the rest.
          declared =
            lib.mapAttrsToList (n: v: {
              inherit (v) id;
              name = "pins.'${n}'";
            }) (profile.pinsResolved or {})
            ++ lib.mapAttrsToList (n: v: {
              inherit (v) id;
              name = "spaces.'${n}'";
            }) (profile.spaces or {})
            ++ lib.mapAttrsToList (n: v: {
              inherit (v) id;
              name = "joinedTabs.'${n}'";
            }) (profile.joinedTabs or {})
            ++ lib.mapAttrsToList (n: v: {
              inherit (v) id;
              name = "liveFolders.'${n}'";
            }) (profile.liveFolders or {});
          byId = lib.foldl' (acc: d: acc // {${d.id} = (acc.${d.id} or []) ++ [d.name];}) {} declared;
          collisions = lib.filterAttrs (_: names: builtins.length names > 1) byId;
        in {
          assertion = collisions == {};
          message = "Profile '${profileName}': duplicate ids — entries sharing an id merge into the first declaration and the rest are silently dropped. Reused: ${
            lib.concatStringsSep "; " (
              lib.mapAttrsToList (
                id: names: "'${id}' by ${lib.concatStringsSep ", " names}"
              )
              collisions
            )
          }";
        })
        cfg.profiles)
      ++ (lib.flatten (lib.mapAttrsToList (
          profileName: profile:
            lib.mapAttrsToList (pinName: pin: {
              assertion = !(pin.isEssential && pin.folderParentId != null);
              message = "Profile '${profileName}' pins '${pinName}': essential pins live in the essentials strip and cannot be inside a folder (isEssential = true with a folder parent).";
            })
            (profile.pinsResolved or {})
        )
        cfg.profiles))
      ++ (lib.flatten (lib.mapAttrsToList (
          profileName: profile:
            lib.mapAttrsToList (routeName: route: {
              assertion = route.reference != "";
              message = "Profile '${profileName}' spaceRouting route '${routeName}': reference must be non-empty — empty routes never match and Zen strips them on next save.";
            })
            (profile.spaceRouting.routes or {})
        )
        cfg.profiles))
      ++ (lib.flatten (lib.mapAttrsToList (
          profileName: profile:
            lib.mapAttrsToList (host: boost: let
              # Zen pastes selectors in front of a rule block; one that escapes it
              # breaks the whole stylesheet. Escapes and strings may hold anything.
              isSafeSelector = selector: let
                bare = lib.concatStrings (lib.filter lib.isString (builtins.split "\\\\.|\"([^\"\\]|\\\\.)*\"|'([^'\\]|\\\\.)*'" selector));
                count = c: builtins.length (lib.splitString c bare);
              in
                lib.trim selector
                != ""
                && !lib.any (c: lib.hasInfix c bare) ["{" "}" ";" "@" "/*" "\"" "'" "\\"]
                && !lib.hasInfix "\n" selector
                && count "(" == count ")"
                && count "[" == count "]";
              unsafe = lib.filter (s: !isSafeSelector s) (boost.zaps ++ boost.focus);
            in [
              {
                assertion = builtins.match "[a-z0-9._-]+" host != null;
                message = "Profile '${profileName}' boosts '${host}': the name must be a bare lowercase host such as \"www.example.com\" — no scheme, port or path (punycode for international domains).";
              }
              {
                assertion = unsafe == [];
                message = "Profile '${profileName}' boosts '${host}': not valid CSS selectors: ${lib.concatMapStringsSep ", " builtins.toJSON unsafe}.";
              }
            ])
            profile.boosts
        )
        cfg.profiles))
      ++ (lib.mapAttrsToList (profileName: profile: let
          byWidget =
            lib.foldl' (
              acc: entry:
                acc
                // {
                  ${entry.widget} = (acc.${entry.widget} or []) ++ [entry.area];
                }
            ) {}
            (lib.flatten (lib.mapAttrsToList (
                area: ids:
                  map (id: {
                    inherit area;
                    widget = toWidgetId id;
                  })
                  ids
              )
              (profile.extensionButtons or {})));
          collisions = lib.filterAttrs (_: areas: builtins.length areas > 1) byWidget;
        in {
          assertion = collisions == {};
          message = "Profile '${profileName}': extensionButtons places the same button in several areas: ${
            lib.concatStringsSep "; " (
              lib.mapAttrsToList (
                widget: areas: "'${widget}' in ${lib.concatStringsSep ", " areas}"
              )
              collisions
            )
          }";
        })
        cfg.profiles);
  };
}
