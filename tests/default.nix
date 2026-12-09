{
  self,
  nixpkgs,
  home-manager,
}: let
  pkgs = nixpkgs;

  mkGenericTest = name: suitePath: let
    suite = import suitePath {
      inherit pkgs home-manager;
      zen-browser-flake = self;

      wrapWithX11 = testScript: ''
        machine.succeed("( nohup Xvfb :99 -screen 0 1024x768x24 </dev/null >>/tmp/xvfb.log 2>&1 & )")
        machine.wait_for_file("/tmp/.X11-unix/X99")
        machine.succeed("su - testuser -c 'DISPLAY=:99 timeout 5 zen-beta about:blank' || true")
        ${testScript}
      '';
    };
  in
    pkgs.testers.nixosTest {
      inherit name;
      nodes.machine = {
        imports =
          [
            {
              imports = [home-manager.nixosModules.home-manager];

              environment.systemPackages = with pkgs; [
                jq
                mozlz4a
                xorg-server
              ];

              users.users.testuser = {
                isNormalUser = true;
                home = "/home/testuser";
                createHome = true;
                group = "users";
                uid = 1000;
              };

              home-manager = {
                useGlobalPkgs = true;
                useUserPackages = true;

                users.testuser = {
                  imports = [suite.homeModule];

                  home.stateVersion = "26.05";
                };
              };
            }
          ]
          ++ (suite.machineModules or []);
      };

      testScript = ''
        machine.wait_for_unit("multi-user.target")
        ${pkgs.lib.optionalString (suite.waitForActivation or true) ''
          machine.wait_for_unit("home-manager-testuser.service")
        ''}
        ${suite.testScript}
      '';
    };

  suites = {
    "enable-beta-via-module" = ./enable-beta.nix;
    "pins-persistent" = ./pins-persistent.nix;
    "pins-force-demote" = ./pins-force-demote.nix;
    "space-scoped-pins" = ./space-scoped-pins.nix;
    "pin-url-change" = ./pin-url-change.nix;
    "id-migration" = ./id-migration.nix;
    "spaces-order" = ./spaces-order.nix;
    "joined-tabs" = ./joined-tabs.nix;
    "joined-tabs-sizes" = ./joined-tabs-sizes.nix;
    "joined-tabs-sizes-three-hsep" = ./joined-tabs-sizes-three-hsep.nix;
    "joined-tabs-with-folder" = ./joined-tabs-with-folder.nix;
    "live-folders" = ./live-folders.nix;
    "space-routing" = ./space-routing.nix;
    "default-browser" = ./default-browser.nix;
    "private-desktop-entry" = ./private-desktop-entry.nix;
    "policies" = ./policies.nix;
    "env-vars" = ./env-vars.nix;
    "preset-cleanup" = ./preset-cleanup.nix;
    "extension-buttons" = ./extension-buttons.nix;
    "keyboard-shortcuts" = ./keyboard-shortcuts.nix;
    "system-certificates" = ./system-certificates.nix;
    "sine" = ./sine.nix;
    "sine-mods" = ./sine-mods.nix;
    "sine-mod-incompat" = ./sine-mod-incompat.nix;
  };
in
  pkgs.lib.mapAttrs (name: path: mkGenericTest name path) suites
  // {
    desktop-entry-launcher = import ./desktop-entry-launcher.nix {
      inherit pkgs home-manager;
      zen-browser-flake = self;
    };
  }
