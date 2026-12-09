{name}: {
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.programs.zen-browser;
  inherit (lib) escapeShellArg mkIf mkOption types;

  browser = cfg.finalPackage;
  browserExe = lib.getExe browser;
  launcher = cfg.desktopEntry.launcher browserExe;
  launcherExe =
    if (launcher.meta or {}) ? mainProgram
    then lib.getExe launcher
    else throw "programs.zen-browser.desktopEntry.launcher must return a package with meta.mainProgram.";
  desktopId = "zen-${name}";
  entryNames =
    ["${desktopId}.desktop"]
    ++ lib.optional cfg.enablePrivateDesktopEntry "${desktopId}-private.desktop";
  rewriteEntry = entryName:
    pkgs.runCommand entryName {nativeBuildInputs = [pkgs.desktop-file-utils pkgs.python3];} ''
      source=${escapeShellArg "${browser}/share/applications/${entryName}"}
      if [[ ! -f "$source" ]]; then
        echo "programs.zen-browser.desktopEntry.launcher: missing ${entryName} in finalPackage" >&2
        exit 1
      fi
      desktop-file-validate "$source"
      python3 ${./rewrite-desktop-entry.py} "$source" ${escapeShellArg browserExe} ${escapeShellArg launcherExe} "$out"
      desktop-file-validate "$out"
    '';
in {
  options.programs.zen-browser.desktopEntry.launcher = mkOption {
    type = types.nullOr (types.functionTo types.package);
    default = null;
    example = lib.literalExpression ''
      browser: pkgs.writeShellScriptBin "zen-launch"
        "exec ''${lib.escapeShellArg browser} \"$@\""
    '';
    description = ''
      Linux-only function that receives the absolute executable path of the
      configured Zen browser and returns a launcher package with
      `meta.mainProgram`. The launcher must accept and forward the browser's
      arguments.

      Home Manager installs launch commands for the same desktop IDs, including
      their actions and the optional standalone private entry. The launcher is
      used when a desktop consumer executes those entries. The normal command-line
      executable remains available. A running browser may receive a launch
      through its existing profile's remote connection.
    '';
  };

  config = mkIf (cfg.enable && cfg.desktopEntry.launcher != null) {
    assertions = [
      {
        assertion = pkgs.stdenv.hostPlatform.isLinux;
        message = "programs.zen-browser.desktopEntry.launcher is only supported on Linux.";
      }
      {
        assertion = browser != null;
        message = "programs.zen-browser.desktopEntry.launcher requires a Zen package.";
      }
    ];

    xdg.dataFile = mkIf (pkgs.stdenv.hostPlatform.isLinux && browser != null) (
      lib.genAttrs (map (id: "applications/${id}") entryNames) (
        path: {source = rewriteEntry (baseNameOf path);}
      )
    );
  };
}
