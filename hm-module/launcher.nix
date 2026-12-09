{name}: {
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.programs.zen-browser;
  inherit (lib) escapeShellArg mkOption types;
  enabled = cfg.enable && cfg.launcher != null;
  isLinux = pkgs.stdenv.hostPlatform.isLinux;
  # The official Twilight asset shares the regular Twilight package layout.
  program =
    if name == "twilight-official"
    then "zen-twilight"
    else "zen-${name}";

  adapt = browser: let
    browserExe = lib.getExe' browser program;
    launcher = cfg.launcher browserExe;
    launcherExe =
      if (launcher.meta or {}) ? mainProgram
      then lib.getExe launcher
      else throw "programs.zen-browser.launcher must return a package with meta.mainProgram.";
  in
    if (browser.meta.mainProgram or null) != program
    then throw "programs.zen-browser.launcher requires the configured package's mainProgram to be ${program}."
    else
      pkgs.symlinkJoin {
        inherit (browser) name meta;
        inherit (browser) pname version;
        paths = [browser];
        passthru = browser.passthru or {};
        postBuild = ''
          base=${escapeShellArg browserExe}
          launcher=${escapeShellArg launcherExe}
          public="$out/bin/${program}"
          if [[ ! -f "$base" || ! -x "$base" || ! -L "$public" || -L "$out/bin" ]]; then
            echo "programs.zen-browser.launcher: expected an executable at $base and a linked bin/${program}" >&2
            exit 1
          fi
          if [[ ! -f "$launcher" || ! -x "$launcher" || "$launcher" -ef "$base" ]]; then
            echo "programs.zen-browser.launcher: expected a separate launcher executable at $launcher" >&2
            exit 1
          fi
          ln -sfn "$launcher" "$public"
        '';
      };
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
        Zen executable and returns a launcher package with `meta.mainProgram`.
        The launcher is installed as the variant's public command. It should
        execute the supplied path and forward the browser's arguments. Use that
        path as the target to avoid invoking the launcher again.

        Desktop entries and CLI callers that resolve the installed command use
        the same launcher. This option supports the flake's package layout.
        Other installed copies of Zen retain their own launch behavior.
        A running browser can receive a forwarded command through Gecko's
        profile remoting and retains its original process placement.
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
