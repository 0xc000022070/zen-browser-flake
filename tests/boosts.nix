{
  zen-browser-flake,
  pkgs,
  ...
}: let
  page = pkgs.writeTextDir "index.html" ''
    <!doctype html>
    <title>boost</title>
    <nav id="nav">nav</nav>
    <main><article id="keep"><p id="inner">text</p></article><aside id="ad">ad</aside></main>
  '';

  report = ''
    setTimeout(() => {
      const display = id => getComputedStyle(document.getElementById(id)).display;
      const q = ["nav", "keep", "inner", "ad"].map(id => id + "=" + display(id));
      q.push("color=" + getComputedStyle(document.getElementById("inner")).color.replace(/[^0-9,]/g, ""));
      new Image().src = "/report?" + q.join("&");
    }, 1000);
  '';
in {
  machineModules = [
    {
      virtualisation.memorySize = 4096;
      networking.hosts."127.0.0.1" = ["zap.test" "focus.test" "plain.test"];
      services.nginx = {
        enable = true;
        commonHttpConfig = ''
          log_format boosts '$host $request_uri';
          access_log /var/log/nginx/boosts.log boosts;
        '';
        virtualHosts."zap.test" = {
          default = true;
          root = page;
        };
      };
    }
  ];

  homeModule = {lib, ...}: {
    imports = [zen-browser-flake.homeModules.twilight];

    programs.zen-browser = {
      enable = true;
      profiles.default = {
        settings = {
          "zen.welcome-screen.seen" = true;
          "dom.security.https_first" = false;
        };
        boosts = {
          "zap.test" = {
            name = "Zapped";
            zaps = ["#ad" "nav[id=\"nav\"]:not(.a\\@b)"];
            css = "#inner { color: rgb(1, 2, 3) !important; }";
            js = report;
          };
          "focus.test" = {
            focus = ["article"];
            js = report;
          };
        };
      };
    };

    specialisation.no-boosts.configuration.programs.zen-browser.profiles.default.boosts = lib.mkForce {};
  };

  testScript = ''
    import json

    profile = "/home/testuser/.config/zen/default"
    state = f"{profile}/zen-boosts.jsonlz4"
    managed = f"{profile}/zen-boosts-nix-managed.json"

    def read_state():
        machine.succeed(f"rm -f /tmp/out.json; mozlz4a -d {state} /tmp/out.json")
        return json.loads(machine.succeed("cat /tmp/out.json"))

    def write_state(data):
        machine.succeed(f"cat > /tmp/in.json <<'EOF'\n{json.dumps(data)}\nEOF")
        machine.succeed(f"rm -f {state}; mozlz4a /tmp/in.json {state}; chown testuser:users {state}")

    # First activation creates the file and the code next to it.
    data = read_state()
    assert set(data) == {"zap.test", "focus.test"}, f"unexpected hosts: {data}"
    zap_id = data["zap.test"]["activeBoostId"]
    zap = data["zap.test"]["boostEntries"][zap_id]["boostData"]
    assert zap["boostName"] == "Zapped" and zap["changeWasMade"] and "dotPos" in zap, f"bad entry: {zap}"
    code = f"{profile}/zen-boosts/{zap_id}"
    machine.succeed(f"test -f {code}.js -a ! -L {code}.js -a -w {code}.css")

    # Real browser: zaps, focus, css and js must all take effect.
    machine.wait_for_open_port(80)
    machine.succeed("( nohup Xvfb :99 -screen 0 1024x768x24 </dev/null >>/tmp/xvfb.log 2>&1 & )")
    machine.wait_for_file("/tmp/.X11-unix/X99")
    machine.succeed(
        "su - testuser -c 'DISPLAY=:99 nohup zen-twilight http://zap.test/ http://focus.test/ >>/tmp/zen.log 2>&1 &'"
    )
    access_log = "/var/log/nginx/boosts.log"
    machine.wait_until_succeeds(f"grep -F 'zap.test /report' {access_log}", timeout=180)
    machine.wait_until_succeeds(f"grep -F 'focus.test /report' {access_log}", timeout=180)
    out = machine.succeed(f"cat {access_log}")
    print(out)
    assert "zap.test /report?nav=none&keep=block&inner=block&ad=none&color=1,2,3" in out, "zaps/css not applied"
    assert "focus.test /report?nav=none&keep=block&inner=block&ad=none&color=0,0,0" in out, "focus not applied"
    machine.succeed("pkill -u testuser -f zen || true")
    machine.wait_until_fails("pgrep -u testuser -f zen-twilight")

    # Between switches: colors edited and zaps added on a declared boost, a boost
    # made in the browser on the same host, and one an older generation declared.
    data = read_state()
    entry = data["zap.test"]["boostEntries"][zap_id]["boostData"]
    entry["brightness"] = 0.9
    entry["zapSelectors"] = ["#clicked"]
    data["zap.test"]["boostEntries"]["mine"] = {"boostData": {"boostName": "Mine", "changeWasMade": True}}
    data["zap.test"]["activeBoostId"] = "mine"
    data["plain.test"] = {
        "activeBoostId": "old",
        "boostEntries": {"old": {"boostData": {}}, "kept": {"boostData": {"boostName": "Kept"}}},
    }
    data["gone.test"] = {"activeBoostId": "old2", "boostEntries": {"old2": {"boostData": {}}}}
    write_state(data)
    machine.succeed(f"echo tampered > {code}.css; echo 'old()' > {profile}/zen-boosts/old.js; echo 'mine()' > {profile}/zen-boosts/mine.js")
    machine.succeed(f"jq '. + {{old: \"plain.test\", old2: \"gone.test\"}}' {managed} > /tmp/m && cat /tmp/m > {managed}")
    machine.succeed("systemctl restart home-manager-testuser.service")

    data = read_state()
    entry = data["zap.test"]["boostEntries"][zap_id]["boostData"]
    assert data["zap.test"]["activeBoostId"] == zap_id, "declared boost is not active"
    assert entry["brightness"] == 0.9, "browser-side color was lost"
    assert entry["zapSelectors"][0] == "#ad" and len(entry["zapSelectors"]) == 2, f"declared zaps did not win: {entry}"
    assert data["zap.test"]["boostEntries"]["mine"]["boostData"]["boostName"] == "Mine", "browser boost was touched"
    assert data["plain.test"] == {"activeBoostId": None, "boostEntries": {"kept": {"boostData": {"boostName": "Kept"}}}}, f"stale boost: {data}"
    assert "gone.test" not in data, "host left without boosts was kept"
    machine.succeed(f"grep -F 'rgb(1, 2, 3)' {code}.css")
    machine.succeed(f"test ! -e {profile}/zen-boosts/old.js -a -e {profile}/zen-boosts/mine.js")

    # Declaring nothing anymore removes what is left, code included.
    machine.succeed(
        "su - testuser -c '~/.local/state/home-manager/gcroots/current-home/specialisation/no-boosts/activate'"
    )
    data = read_state()
    assert set(data) == {"zap.test", "plain.test"}, f"undeclared boosts survived: {data}"
    assert list(data["zap.test"]["boostEntries"]) == ["mine"], f"undeclared boost survived: {data}"
    machine.succeed(f"test ! -e {code}.js -a ! -e {code}.css -a ! -e {managed} -a -e {profile}/zen-boosts/mine.js")
  '';
}
