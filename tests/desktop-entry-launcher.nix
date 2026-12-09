{
  pkgs,
  home-manager,
  zen-browser-flake,
}: let
  inherit (pkgs) lib;

  configure = variant: options:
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
          programs.zen-browser = {enable = true;} // options;
        }
      ];
    }).config;

  launcher = browser:
    pkgs.writeShellScriptBin "zen-launch-fixture" ''
      printf '%s\n' ${lib.escapeShellArg browser} "$@"
    '';

  enabled = variant: private:
    configure variant {
      enablePrivateDesktopEntry = private;
      desktopEntry.launcher = launcher;
    };

  beta = enabled "beta" true;
  disabled = configure "beta" {enablePrivateDesktopEntry = true;};
  main = variant: "applications/zen-${variant}.desktop";
  private = variant: "applications/zen-${variant}-private.desktop";

  checkVariant = variant: let
    entries = (enabled variant false).xdg.dataFile;
    withPrivate = (enabled variant true).xdg.dataFile;
  in
    builtins.hasAttr (main variant) entries
    && !(builtins.hasAttr (private variant) entries)
    && builtins.hasAttr (private variant) withPrivate;

  checkEntry = config: path: let
    browser = config.programs.zen-browser.finalPackage;
    wrapper = lib.getExe (launcher (lib.getExe browser));
    original = "${browser}/share/${path}";
    rewritten = config.xdg.dataFile.${path}.source;
  in ''
    diff -u <(sed 's|^Exec=${browser.meta.mainProgram} |Exec=${wrapper} |' ${original}) ${rewritten}
  '';
in
  assert !(builtins.hasAttr (main "beta") disabled.xdg.dataFile);
  assert !(builtins.hasAttr (private "beta") disabled.xdg.dataFile);
  assert lib.all checkVariant ["beta" "twilight" "twilight-official"];
    pkgs.runCommand "zen-desktop-entry-launcher-test" {
      nativeBuildInputs = [pkgs.glib pkgs.python3];
    } ''
      ${checkEntry beta (main "beta")}
      ${checkEntry beta (private "beta")}

      export HOME="$TMPDIR"
      export XDG_DATA_HOME="$HOME/data"
      mkdir -p "$XDG_DATA_HOME/applications"
      ln -s ${beta.xdg.dataFile.${main "beta"}.source} "$XDG_DATA_HOME/${main "beta"}"
      url='https://example.invalid/a%2Fb?cash=$$&name=''${FIXTURE}&pct=%25'
      printf '%s\n' ${lib.escapeShellArg (lib.getExe beta.programs.zen-browser.finalPackage)} \
        --name zen-beta "$url" > expected
      gio launch "$XDG_DATA_HOME/${main "beta"}" "$url" | diff -u expected -

      ln -s ${beta.xdg.dataFile.${private "beta"}.source} "$XDG_DATA_HOME/${private "beta"}"
      printf '%s\n' ${lib.escapeShellArg (lib.getExe beta.programs.zen-browser.finalPackage)} \
        --private-window "$url" > expected
      gio launch "$XDG_DATA_HOME/${private "beta"}" "$url" | diff -u expected -

      browser=${lib.escapeShellArg (lib.getExe beta.programs.zen-browser.finalPackage)}
      wrapper=${lib.escapeShellArg (lib.getExe (launcher (lib.getExe beta.programs.zen-browser.finalPackage)))}
      source=${beta.programs.zen-browser.finalPackage}/share/${main "beta"}
      reject() {
        if python3 ${../hm-module/rewrite-desktop-entry.py} invalid.desktop "$browser" "$wrapper" output.desktop 2>error; then
          echo "unexpectedly accepted invalid desktop entry" >&2
          exit 1
        fi
        grep -F "$1" error
      }
      sed '/^\[Desktop Entry\]/a DBusActivatable=true' "$source" > invalid.desktop
      reject 'DBusActivatable entries can bypass Exec'
      sed '/^Exec=.*--new-window/d' "$source" > invalid.desktop
      reject 'expected one Exec'
      sed 's/^Exec=zen-beta --new-window/Exec=another-program --new-window/' "$source" > invalid.desktop
      reject 'unexpected Exec executable'

      sed 's|^Exec=zen-beta --name zen-beta %U$|Exec=zen-beta --name zen-beta %% %U|' "$source" > literal.desktop
      python3 ${../hm-module/rewrite-desktop-entry.py} literal.desktop "$browser" "$wrapper" output.desktop
      grep -Fx "Exec=$wrapper --name zen-beta %% %U" output.desktop

      touch "$out"
    ''
