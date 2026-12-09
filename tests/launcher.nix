{
  pkgs,
  home-manager,
  zen-browser-flake,
}: let
  inherit (pkgs) lib;

  configure = variant: launcher: overrides:
    (home-manager.lib.homeManagerConfiguration {
      inherit pkgs;
      modules = [
        zen-browser-flake.homeModules.${variant}
        {
          home = {
            username = "fixture";
            homeDirectory = "/home/fixture";
            stateVersion = "26.05";
          };
          programs.zen-browser =
            {
              enable = true;
              enablePrivateDesktopEntry = true;
              configPath = ".config/zen-launcher-fixture";
              inherit launcher;
            }
            // overrides;
        }
      ];
    }).config;

  recordArgs = browser:
    pkgs.writeShellScriptBin "zen-fixture-launcher" ''
      printf '%s\n' ${lib.escapeShellArg browser} "$@"
    '';

  base = (configure "beta" null {}).programs.zen-browser.finalPackage;
  enabled = configure "beta" recordArgs {};
  adapted = enabled.programs.zen-browser.finalPackage;
  wrapZen = import ../wrap-zen.nix pkgs.wrapFirefox;
  renamedBrowser = wrapZen zen-browser-flake.packages.${pkgs.stdenv.hostPlatform.system}.beta-unwrapped {
    nameSuffix = "-custom";
  };
  renamedConfig = launcher:
    configure "beta" launcher {
      package = renamedBrowser;
      enablePrivateDesktopEntry = false;
    };
  renamedBase = (renamedConfig null).programs.zen-browser.finalPackage;
  renamedEnabled = renamedConfig recordArgs;
  renamed = renamedEnabled.programs.zen-browser.finalPackage;
  checkVariant = variant: publicName:
    (configure variant recordArgs {}).programs.zen-browser.finalPackage.meta.mainProgram == publicName;
in
  assert checkVariant "beta" "zen-beta";
  assert checkVariant "twilight" "zen-twilight";
  assert checkVariant "twilight-official" "zen-twilight";
  assert adapted.version == base.version;
  assert renamed.meta.mainProgram == "zen-beta-custom";
  assert !(builtins.hasAttr "applications/zen-beta.desktop" enabled.xdg.dataFile);
  assert !(builtins.hasAttr "applications/zen-beta-private.desktop" enabled.xdg.dataFile);
    pkgs.runCommand "zen-launcher-test" {
      nativeBuildInputs = [pkgs.desktop-file-utils pkgs.glib];
    } ''
      installed=${enabled.home.path}
      expectedTarget=${lib.escapeShellArg (lib.getExe base)}
      test "$(readlink -f "$installed/bin/zen-beta")" != "$(readlink -f "$expectedTarget")"
      test ! -e "$installed/bin/zen-fixture-launcher"
      grep -Fq '/home/fixture/.config/zen-launcher-fixture' "$expectedTarget"

      for id in zen-beta.desktop zen-beta-private.desktop; do
        original="${base}/share/applications/$id"
        effective="$installed/share/applications/$id"
        cmp "$original" "$effective"
        desktop-file-validate "$effective"
        if grep '^Exec=' "$effective" | grep -Ev '^Exec=zen-beta([[:blank:]]|$)'; then
          echo "A desktop command bypasses the installed Zen executable in $id" >&2
          exit 1
        fi
      done

      export HOME="$TMPDIR"
      export XDG_DATA_HOME="$HOME/data"
      export PATH="$installed/bin:$PATH"
      url='https://example.invalid/a%2Fb?cash=$$&name=''${FIXTURE}&pct=%25'
      printf '%s\n' "$expectedTarget" "$url" '--literal extra argument' > expected

      zen-beta "$url" '--literal extra argument' | diff -u expected -
      "$installed/bin/zen-beta" "$url" '--literal extra argument' | diff -u expected -

      printf '%s\n' "$expectedTarget" --name zen-beta "$url" > expected
      gio launch "$installed/share/applications/zen-beta.desktop" "$url" | diff -u expected -

      printf '%s\n' "$expectedTarget" --private-window "$url" > expected
      gio launch "$installed/share/applications/zen-beta-private.desktop" "$url" | diff -u expected -
      printf '%s\n' ${lib.escapeShellArg (lib.getExe renamedBase)} "$url" > expected
      renamedInstalled=${renamedEnabled.home.path}
      "$renamedInstalled/bin/zen-beta-custom" "$url" | diff -u expected -

      export PATH="$renamedInstalled/bin:$PATH"
      printf '%s\n' ${lib.escapeShellArg (lib.getExe renamedBase)} --name zen-beta "$url" > expected
      gio launch "$renamedInstalled/share/applications/zen-beta-custom.desktop" "$url" | diff -u expected -

      touch "$out"
    ''
