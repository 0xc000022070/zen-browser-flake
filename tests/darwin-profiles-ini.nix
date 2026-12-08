{
  self,
  pkgs,
  home-manager,
}: let
  inherit (pkgs) lib;

  mkHome = module:
    (home-manager.lib.homeManagerConfiguration {
      inherit pkgs;
      modules = [
        self.homeModules.beta
        {
          home = {
            username = "testuser";
            homeDirectory = lib.mkDefault "/Users/testuser";
            stateVersion = "26.05";
          };
          programs.zen-browser = {
            enable = true;
            profiles.default.id = lib.mkDefault 0;
          };
        }
        module
      ];
    }).config;

  iniOf = cfg: cfg.home.file."${cfg.programs.zen-browser.configPath}/profiles.ini";
  scriptOf = cfg: (iniOf cfg).source.buildCommand;
  macosDirs = cfg: lib.length (lib.splitString "/Contents/MacOS" (scriptOf cfg)) - 1;
  appName = (mkHome {}).programs.zen-browser.finalPackage.applicationName;

  check = name: cond: assert cond; pkgs.runCommand name {} "touch $out";

  renamedDefault = mkHome {
    programs.zen-browser.profiles = {
      default.id = 1;
      work.id = 0;
    };
  };

  customCopyDir = mkHome {
    targets.darwin.copyApps.directory = "Applications/Nix Zen";
  };

  noCopyApps = mkHome {
    targets.darwin.copyApps.enable = false;
  };

  wrapped = mkHome {
    programs.zen-browser.darwin.packageMode = "wrapped";
  };
in {
  pins-id0-profile-not-the-one-named-default = check "pins-id0-profile-not-the-one-named-default" (
    lib.hasInfix "python3 - ${lib.escapeShellArg "Profiles/work"} " (scriptOf renamedDefault)
  );

  pins-custom-copyapps-directory = check "pins-custom-copyapps-directory" (
    lib.hasInfix (lib.escapeShellArg "/Users/testuser/Applications/Nix Zen/${appName}.app/Contents/MacOS") (scriptOf customCopyDir)
    && !lib.hasInfix "Home Manager Apps" (scriptOf customCopyDir)
  );

  pins-one-dir-per-install-location = check "pins-one-dir-per-install-location" (
    macosDirs noCopyApps == 1 && macosDirs (mkHome {}) == 2
  );

  wrapped-keeps-legacy-profiles-without-pin = check "wrapped-keeps-legacy-profiles-without-pin" (
    wrapped.programs.zen-browser.profileVersion
    == null
    && !lib.hasInfix "[Install" ((iniOf wrapped).text or "")
    && !((iniOf wrapped).source ? buildCommand && lib.hasInfix "CityHash64" (iniOf wrapped).source.buildCommand)
    && lib.elem "MOZ_LEGACY_PROFILES" wrapped.programs.zen-browser.finalPackage.makeWrapperArgs
  );
}
