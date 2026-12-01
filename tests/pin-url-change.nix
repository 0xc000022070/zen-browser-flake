{
  zen-browser-flake,
  pkgs,
  ...
}: let
  base = "http://127.0.0.1:8080";

  ids = {
    changing = "11111111-1111-4111-8111-111111111111";
    stable = "22222222-2222-4222-8222-222222222222";
    essential = "33333333-3333-4333-8333-333333333333";
    noUrl = "44444444-4444-4444-8444-444444444444";
    special = "55555555-5555-4555-8555-555555555555";
    scoped = "66666666-6666-4666-8666-666666666666";
    space = "77777777-7777-4777-8777-777777777777";
  };

  specialUrl = "${base}/q/?a=1&b=%20x#frag";
  specialTitle = "Qu\"ote \\ $HOME é";

  webroot = pkgs.runCommand "zen-test-pin-webroot" {nativeBuildInputs = [pkgs.imagemagick];} ''
    mkdir -p $out
    echo "<!doctype html><title>pin test page</title><body>ok</body>" > $out/page.html
    magick -size 16x16 xc:red $out/favicon.ico
  '';

  changed = {lib, ...}: {
    programs.zen-browser.profiles.default = {
      pins = {
        "Changing" = {
          url = lib.mkForce "${base}/new/";
          title = lib.mkForce "New";
        };
        "Stable".title = lib.mkForce "Stable Renamed";
        "Essential".url = lib.mkForce "${base}/ess-new/";
      };
      spaces."Work".pins."Scoped".url = lib.mkForce "${base}/ws-new/";
    };
  };
in {
  machineModules = [
    ({extendModules, ...}: {
      virtualisation.memorySize = 4096;

      environment.systemPackages = [pkgs.perl];

      # Second home-manager generation, activated by hand mid-test.
      environment.etc."hm-url-changed".source =
        (extendModules {
          modules = [{home-manager.users.testuser.imports = [changed];}];
        }).config.home-manager.users.testuser.home.activationPackage;

      services.nginx = {
        enable = true;
        virtualHosts."127.0.0.1" = {
          listen = [
            {
              addr = "127.0.0.1";
              port = 8080;
            }
          ];
          root = webroot;
          locations."/".extraConfig = "try_files /page.html =404;";
          locations."= /favicon.ico" = {};
        };
      };
    })
  ];

  homeModule = {
    imports = [zen-browser-flake.homeModules.beta];

    programs.zen-browser = {
      enable = true;
      profiles.default = {
        settings = {
          "zen.welcome-screen.seen" = true;
          "browser.aboutwelcome.enabled" = false;
          "browser.shell.checkDefaultBrowser" = false;
        };

        spaces."Work" = {
          id = ids.space;
          position = 1000;
          pins."Scoped" = {
            id = ids.scoped;
            url = "${base}/ws-old/";
            title = "Scoped";
            position = 105;
          };
        };

        pins = {
          "Changing" = {
            id = ids.changing;
            url = "${base}/old/";
            title = "Old";
            position = 100;
          };
          "Stable" = {
            id = ids.stable;
            url = "${base}/stable/";
            title = "Stable";
            position = 101;
          };
          "Essential" = {
            id = ids.essential;
            url = "${base}/ess-old/";
            title = "Essential";
            isEssential = true;
            position = 102;
          };
          "NoUrl" = {
            id = ids.noUrl;
            title = "NoUrl";
            position = 103;
          };
          "Special" = {
            id = ids.special;
            url = specialUrl;
            title = specialTitle;
            position = 104;
          };
        };
      };
    };
  };

  testScript = ''
    import json

    BASE = "${base}"
    OLD, NEW, OTHER = f"{BASE}/old/", f"{BASE}/new/", f"{BASE}/other/"
    STABLE = f"{BASE}/stable/"
    ESS_OLD, ESS_NEW = f"{BASE}/ess-old/", f"{BASE}/ess-new/"
    WS_OLD, WS_NEW = f"{BASE}/ws-old/", f"{BASE}/ws-new/"
    SPECIAL_URL = ${builtins.toJSON specialUrl}
    SPECIAL_TITLE = ${builtins.toJSON specialTitle}

    CHANGING = "{${ids.changing}}"
    STABLE_ID = "{${ids.stable}}"
    ESSENTIAL = "{${ids.essential}}"
    NO_URL = "{${ids.noUrl}}"
    SPECIAL = "{${ids.special}}"
    SCOPED = "{${ids.scoped}}"
    UNDECLARED = "{99999999-9999-4999-8999-999999999999}"

    session_file = "/home/testuser/.config/zen/default/zen-sessions.jsonlz4"
    failures = []


    def check(cond, msg):
        print(("PIN-OK   " if cond else "PIN-FAIL ") + msg)
        if not cond:
            failures.append(msg)


    def session():
        machine.succeed(f"mozlz4a -d {session_file} /tmp/session.json")
        return json.loads(machine.succeed("cat /tmp/session.json"))


    def write_session(data):
        machine.succeed(
            "cat > /tmp/seed.json <<'SEED_EOF'\n" + json.dumps(data) + "\nSEED_EOF\n"
            + f"mozlz4a /tmp/seed.json {session_file} && chown testuser:users {session_file}"
        )


    def tab(data, tab_id):
        found = [t for t in data["tabs"] if t.get("zenSyncId") == tab_id]
        assert len(found) == 1, f"{tab_id}: {len(found)} rows in session"
        return found[0]


    def initial(data, tab_id):
        return tab(data, tab_id).get("_zenPinnedInitialState") or {}


    def initial_url(data, tab_id):
        return (initial(data, tab_id).get("entry") or {}).get("url")


    def initial_title(data, tab_id):
        return (initial(data, tab_id).get("entry") or {}).get("title")


    def entry_urls(data, tab_id):
        return [e.get("url") for e in tab(data, tab_id).get("entries") or []]


    setup_env = machine.succeed(
        "systemctl show -p ExecStart home-manager-testuser.service"
    ).split("path=")[1].split()[0]


    def activate(generation):
        if generation == "base":
            machine.succeed("systemctl restart home-manager-testuser.service")
        else:
            machine.succeed(
                f"systemd-run --wait --collect --quiet -p User=testuser {setup_env} /etc/hm-url-changed"
            )


    def launch():
        machine.succeed(
            "su - testuser -c 'DISPLAY=:99 MOZ_REMOTE_ALLOW_SYSTEM_ACCESS=1 nohup zen-beta --marionette >>/tmp/zen.log 2>&1 &'"
        )
        machine.wait_for_open_port(2828)


    def probe(tab_id, action="read", arg=""):
        result = json.loads(machine.succeed(
            f"perl ${./fixtures/pin-probe.pl} '{json.dumps([tab_id, action, arg])}'"
        ))
        print(f"PIN-PROBE {tab_id} {action} {arg}: {result}")
        return result


    def quit_zen():
        machine.succeed("perl ${./fixtures/pin-probe.pl} --quit")
        machine.wait_until_fails("pgrep -u testuser -f zen")
        machine.wait_for_closed_port(2828)


    machine.wait_for_unit("nginx.service")
    machine.wait_for_open_port(8080)
    machine.succeed("( nohup Xvfb :99 -screen 0 1024x768x24 </dev/null >>/tmp/xvfb.log 2>&1 & )")
    machine.wait_for_file("/tmp/.X11-unix/X99")

    # The browser creates the session file; nothing is declared into it before.
    launch()
    probe("", "boot")
    quit_zen()
    machine.wait_for_file(session_file)

    with subtest("first activation, then Zen takes the declared URLs as canonical"):
        activate("base")
        data = session()
        for tab_id, url in [(CHANGING, OLD), (STABLE_ID, STABLE), (ESSENTIAL, ESS_OLD), (SCOPED, WS_OLD), (SPECIAL, SPECIAL_URL)]:
            check(entry_urls(data, tab_id) == [url], f"first activation writes entries of {tab_id}")

        launch()
        for tab_id, url in [(CHANGING, OLD), (STABLE_ID, STABLE), (ESSENTIAL, ESS_OLD), (SCOPED, WS_OLD), (SPECIAL, SPECIAL_URL)]:
            check(probe(tab_id)["initialUrl"] == url, f"live canonical URL of {tab_id} is the declared one")
        for tab_id, url in [(CHANGING, OLD), (STABLE_ID, STABLE)]:
            live = probe(tab_id, "select", url)
            check(not live["changed"], f"no changed-URL indicator on untouched pin {tab_id}")
        quit_zen()

        zen_written = session()
        check(initial_url(zen_written, CHANGING) == OLD, "Zen persisted the old canonical URL")
        stable_image = initial(zen_written, STABLE_ID).get("image")
        print(f"PIN-INFO stable image after Zen run: {str(stable_image)[:60]}")

    with subtest("declared URL change reaches the canonical URL on disk"):
        activate("changed")
        data = session()
        for tab_id, url in [(CHANGING, NEW), (ESSENTIAL, ESS_NEW), (SCOPED, WS_NEW)]:
            check(entry_urls(data, tab_id) == [url], f"entries of {tab_id} follow the declaration")
            check(initial_url(data, tab_id) == url, f"canonical URL of {tab_id} follows the declaration (got {initial_url(data, tab_id)})")
        check(initial_title(data, CHANGING) == "New", "canonical title follows the declaration")
        check("image" not in initial(data, CHANGING), "icon of the old site is dropped with the old URL")
        check(initial_url(data, STABLE_ID) == STABLE, "unchanged URL stays")
        check(initial_title(data, STABLE_ID) == "Stable Renamed", "title-only change reaches the canonical title")
        check(initial(data, STABLE_ID).get("image") == stable_image, "icon survives a title-only change")
        check(initial_url(data, SPECIAL) == SPECIAL_URL, "query, fragment and escapes survive")
        check(initial_title(data, SPECIAL) == SPECIAL_TITLE, "quotes, backslash, dollar and unicode survive")
        check(not initial(data, NO_URL), "pin without a declared URL gets no canonical URL")

    with subtest("live browser: reset, indicator and sync use the new URL"):
        launch()
        live = probe(CHANGING)
        check(live["initialUrl"] == NEW, f"live canonical URL is the new one (got {live['initialUrl']})")
        live = probe(CHANGING, "select", NEW)
        check(not live["changed"], "pin showing its declared URL is not flagged as changed")
        if live["sync"] is not None:
            check(live["sync"] == NEW, f"Spaces Sync would publish the new URL (got {live['sync']})")
        else:
            print("PIN-INFO sync projection unavailable in this build")

        live = probe(CHANGING, "navigate", OTHER)
        check(live["changed"], "control: navigating away flags the pin as changed")
        live = probe(CHANGING, "reset")
        check(live["entries"] == [NEW], f"reset goes to the new URL (got {live['entries']})")
        check(not live["changed"], "reset clears the changed-URL indicator")

        for tab_id, url in [(ESSENTIAL, ESS_NEW), (SCOPED, WS_NEW)]:
            live = probe(tab_id, "reset")
            check(live["entries"] == [url], f"reset of {tab_id} goes to the new URL (got {live['entries']})")
        quit_zen()

        data = session()
        for tab_id, url in [(CHANGING, NEW), (ESSENTIAL, ESS_NEW), (SCOPED, WS_NEW)]:
            check(initial_url(data, tab_id) == url, f"Zen keeps the new canonical URL of {tab_id} across a run (got {initial_url(data, tab_id)})")

    with subtest("activation while Zen runs is skipped, then applies"):
        launch()
        probe(CHANGING)
        activate("base")
        quit_zen()
        data = session()
        check(entry_urls(data, CHANGING)[-1:] == [NEW], "activation under a running browser changed nothing")
        activate("base")
        data = session()
        check(entry_urls(data, CHANGING) == [OLD], "switching back restores entries")
        check(initial_url(data, CHANGING) == OLD, f"switching back restores the canonical URL (got {initial_url(data, CHANGING)})")
        check(initial_title(data, CHANGING) == "Old", "switching back restores the canonical title")
        check(initial_title(data, STABLE_ID) == "Stable", "switching back restores the title-only change")

    with subtest("URL edited in the browser loses to the declaration"):
        launch()
        probe(CHANGING, "edit", OTHER)
        quit_zen()
        check(initial_url(session(), CHANGING) == OTHER, "control: Zen persisted the edited canonical URL")
        activate("base")
        check(initial_url(session(), CHANGING) == OLD, "declaration overrides the in-browser edit")
        launch()
        live = probe(CHANGING, "reset")
        check(live["entries"] == [OLD], f"reset after the override goes to the declared URL (got {live['entries']})")
        quit_zen()

    with subtest("pin left on another page comes back to the declared URL"):
        launch()
        probe(CHANGING, "select", OLD)
        live = probe(CHANGING, "navigate", OTHER)
        check(live["changed"], "control: pin is flagged while away")
        quit_zen()
        check(OTHER in entry_urls(session(), CHANGING), "control: Zen persisted the navigation")
        activate("base")
        data = session()
        check(entry_urls(data, CHANGING) == [OLD], "entries are back at the declared URL")
        check(initial_url(data, CHANGING) == OLD, "canonical URL is the declared one")
        launch()
        live = probe(CHANGING, "select", OLD)
        check(not live["changed"], "pin is not flagged after the activation")
        quit_zen()

    with subtest("hostile session contents"):
        # Zen drops a pin that has no page; the activation puts it back.
        activate("base")
        seed = session()
        icon = "data:image/png;base64,AAAA"
        tab(seed, CHANGING)["_zenPinnedInitialState"] = {"entry": {"url": OTHER, "title": "x", "ID": 7}, "image": icon, "future": 1}
        tab(seed, STABLE_ID)["_zenPinnedInitialState"] = {"entry": {"url": STABLE, "title": "stale"}, "image": icon, "future": 1}
        tab(seed, ESSENTIAL)["_zenPinnedInitialState"] = None
        tab(seed, SCOPED).pop("_zenPinnedInitialState", None)
        tab(seed, NO_URL)["_zenPinnedInitialState"] = {"entry": {"url": "http://keep.invalid/", "title": "keep"}, "image": icon}
        undeclared = {
            "zenSyncId": UNDECLARED,
            "pinned": True,
            "index": 1,
            "entries": [{"url": OTHER, "title": "mine"}],
            "_zenPinnedInitialState": {"entry": {"url": OTHER, "title": "mine"}, "image": icon},
        }
        seed["tabs"].append(undeclared)
        write_session(seed)

        activate("base")
        data = session()
        check(initial(data, CHANGING) == {"entry": {"url": OLD, "title": "Old", "ID": 7}, "future": 1}, f"stale state is rewritten, icon dropped, unknown fields kept (got {initial(data, CHANGING)})")
        check(initial(data, STABLE_ID) == {"entry": {"url": STABLE, "title": "Stable"}, "image": icon, "future": 1}, f"same URL keeps icon and unknown fields (got {initial(data, STABLE_ID)})")
        check(initial(data, ESSENTIAL) == {"entry": {"url": ESS_OLD, "title": "Essential"}}, f"null state is filled (got {initial(data, ESSENTIAL)})")
        check(initial(data, SCOPED) == {"entry": {"url": WS_OLD, "title": "Scoped"}}, f"missing state is filled (got {initial(data, SCOPED)})")
        check(initial(data, NO_URL) == tab(seed, NO_URL)["_zenPinnedInitialState"], "pin without a declared URL keeps its state")
        check(tab(data, UNDECLARED) == undeclared, "undeclared pin is untouched")

        activate("base")
        check(session() == data, "second activation changes nothing")

        launch()
        for tab_id, url in [(CHANGING, OLD), (ESSENTIAL, ESS_OLD), (SCOPED, WS_OLD)]:
            check(probe(tab_id)["initialUrl"] == url, f"Zen loads the rewritten state of {tab_id}")
        quit_zen()

    assert not failures, "pin URL change:\n" + "\n".join(failures)
  '';
}
