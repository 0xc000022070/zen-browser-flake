{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.programs.zen-browser;
  inherit (lib) escapeShellArg mkOption types;
  enabled = cfg.enable && cfg.launcher != null;
  isLinux = pkgs.stdenv.hostPlatform.isLinux;
  executableName = role: package: let
    program = package.meta.mainProgram or null;
  in
    if builtins.isString program && builtins.match "[A-Za-z0-9_][A-Za-z0-9_.+-]*" program != null
    then program
    else throw "programs.zen-browser.launcher requires ${role} to declare a single executable name in meta.mainProgram.";

  adapt = browser: let
    program = executableName "the browser package" browser;
    browserExe = lib.getExe' browser program;
    launcher = cfg.launcher browserExe;
    launcherExe = lib.getExe' launcher (executableName "the launcher package" launcher);
  in
    pkgs.symlinkJoin ({
        inherit (browser) name meta;
        paths = [browser];
        passthru = browser.passthru or {};
        postBuild = ''
          base=${escapeShellArg browserExe}
          launcher=${escapeShellArg launcherExe}
          program=${escapeShellArg program}
          public="$out/bin/$program"
          if [[ ! -f "$base" || ! -x "$base" || ! -L "$public" || -L "$out/bin" ]]; then
            echo "programs.zen-browser.launcher: expected an executable at $base and a linked bin/$program" >&2
            exit 1
          fi
          if [[ ! -f "$launcher" || ! -x "$launcher" || "$launcher" -ef "$base" ]]; then
            echo "programs.zen-browser.launcher: expected a separate launcher executable at $launcher" >&2
            exit 1
          fi
          ln -sfn "$launcher" "$public"
        '';
      }
      // lib.optionalAttrs (browser ? pname) {inherit (browser) pname;}
      // lib.optionalAttrs (browser ? version) {inherit (browser) version;});
in {
  options.programs.zen-browser = {
    launcher = mkOption {
      type = types.nullOr (types.functionTo types.package);
      default = null;
      example = lib.literalExpression ''
        browser: pkgs.writeShellScriptBin "zen-launch"
          "exec ''${lib.escapeShellArg browser} \"$@\""
      '';
      description = ''
        Linux-only function that receives the absolute path to the configured
        Zen executable. Return a launcher package with `meta.mainProgram`
        and have it execute the supplied path with the original arguments.
        The supplied path includes Home Manager's wrapper settings and avoids
        calling the launcher recursively.

        Home Manager installs the launcher at the public executable named by
        the browser package's `meta.mainProgram`. The default `null` installs
        the configured browser package directly. Desktop entries keep their
        contents. Entries that resolve this public command use the launcher.
        Other installed copies retain their own
        launch behavior. When Gecko forwards to a running browser, that process
        keeps its existing placement.
      '';
    };

    # Home Manager sets the read-only value after applying its wrapper options.
    finalPackage = mkOption {
      apply = browser:
        if enabled && isLinux
        then
          if browser == null
          then throw "programs.zen-browser.launcher requires a Zen package."
          else adapt browser
        else browser;
    };
  };

  config.assertions = [
    {
      assertion = !enabled || isLinux;
      message = "programs.zen-browser.launcher is only supported on Linux.";
    }
  ];
}
