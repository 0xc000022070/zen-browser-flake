{
  zen-browser-flake,
  pkgs,
  ...
}: let
  stableId = import ../hm-module/lib/stable-id.nix {inherit (pkgs) lib;};

  old = {
    space = "a0000000-0000-4000-8000-000000000001";
    pin = "a0000000-0000-4000-8000-000000000002";
    folder = "a0000000-0000-4000-8000-000000000003";
    child = "a0000000-0000-4000-8000-000000000004";
    lf = "a0000000-0000-4000-8000-000000000005";
  };
  # what the module derives once the ids are removed
  derive = spaceName: pinName: let
    space = stableId "space:${spaceName}";
    folder = stableId "pin:${space}/Folder";
  in {
    inherit space folder;
    pin = stableId "pin:${space}/${pinName}";
    child = stableId "pin:${folder}/Child";
    lf = stableId "liveFolder:${space}/Feed";
  };
  new = derive "Work" "Pin";
  # attributes renamed: Work -> Job, Pin -> Renamed
  renamed = derive "Job" "Renamed";
  withId = ids: key: pkgs.lib.optionalAttrs (ids != null) {id = ids.${key};};

  profile = {
    ids ? null,
    space ? "Work",
    pin ? "Pin",
  }: {
    settings = {
      "zen.welcome-screen.seen" = true;
      "browser.aboutwelcome.enabled" = false;
      "browser.shell.checkDefaultBrowser" = false;
    };
    spacesForce = true;
    pinsForce = true;
    pinsForceAction = "remove";
    spaces.${space} =
      withId ids "space"
      // {
        position = 1;
        pins = {
          ${pin} =
            withId ids "pin"
            // {
              url = "https://example.com/pin";
              position = 10;
            };
          "Folder" =
            withId ids "folder"
            // {
              position = 11;
              pins."Child" =
                withId ids "child"
                // {
                  url = "https://example.com/child";
                  position = 12;
                };
            };
        };
        liveFolders."Feed" =
          withId ids "lf"
          // {
            feedUrl = "https://example.com/rss.xml";
            position = 13;
          };
        routes."docs".reference = "example.com/docs";
      };
  };

  generation = extendModules: args:
    (extendModules {
      modules = [
        {
          home-manager.users.testuser.imports = [
            ({lib, ...}: {programs.zen-browser.profiles.default = lib.mkForce (profile args);})
          ];
        }
      ];
    }).config.home-manager.users.testuser.home.activationPackage;
in {
  machineModules = [
    ({extendModules, ...}: {
      virtualisation.memorySize = 4096;
      environment.systemPackages = [pkgs.perl];
      environment.etc."hm-new".source = generation extendModules {};
      environment.etc."hm-renamed".source = generation extendModules {
        space = "Job";
        pin = "Renamed";
      };
    })
  ];

  homeModule = {
    imports = [zen-browser-flake.homeModules.beta];
    programs.zen-browser = {
      enable = true;
      profiles.default = profile {ids = old;};
    };
  };

  testScript = ''
    import json

    d = "/home/testuser/.config/zen/default"
    O = json.loads('${builtins.toJSON old}')
    N = json.loads('${builtins.toJSON new}')
    R = json.loads('${builtins.toJSON renamed}')
    setup_env = machine.succeed(
        "systemctl show -p ExecStart home-manager-testuser.service"
    ).split("path=")[1].split()[0]


    def activate(gen):
        if gen == "old":
            machine.succeed("systemctl restart home-manager-testuser.service")
        else:
            machine.succeed(
                f"systemd-run --wait --collect --quiet -p User=testuser {setup_env} /etc/hm-{gen}"
            )


    def read(name):
        machine.succeed(f"mozlz4a -d {d}/{name}.jsonlz4 /tmp/{name}.json")
        return json.loads(machine.succeed(f"cat /tmp/{name}.json"))


    def write(name, data):
        machine.succeed(
            f"cat > /tmp/seed.json <<'EOF'\n{json.dumps(data)}\nEOF\n"
            f"mozlz4a /tmp/seed.json {d}/{name}.jsonlz4 && chown testuser:users {d}/{name}.jsonlz4"
        )


    def launch():
        machine.succeed(
            "su - testuser -c 'DISPLAY=:99 MOZ_REMOTE_ALLOW_SYSTEM_ACCESS=1 nohup zen-beta --marionette >>/tmp/zen.log 2>&1 &'"
        )
        machine.wait_for_open_port(2828)


    def probe(tab_id, action="read"):
        result = json.loads(machine.succeed(
            f"perl ${./fixtures/pin-probe.pl} '{json.dumps([tab_id, action])}'"
        ))
        print(f"PROBE {tab_id} {action}: {result}")
        return result


    def quit_zen():
        machine.succeed("perl ${./fixtures/pin-probe.pl} --quit")
        machine.wait_until_fails("pgrep -u testuser -f zen")
        machine.wait_for_closed_port(2828)


    def tab(s, sync_id):
        found = [t for t in s["tabs"] if t.get("zenSyncId") == sync_id]
        assert len(found) == 1, f"{sync_id}: {len(found)} rows"
        return found[0]


    def b(i):
        return "{" + i + "}"


    browser_tab = {"pinned": False, "zenWorkspace": None, "entries": [{"url": "https://example.com/open"}]}
    empty = {"spaces": [], "tabs": [], "folders": [], "groups": [], "splitViewData": []}

    with subtest("ledger: removed ids keep their state under spacesForce/pinsForce"):
        write("zen-sessions", empty)
        activate("old")
        s = read("zen-sessions")
        tab(s, b(O["pin"]))["future"] = 1
        s["tabs"].append(dict(browser_tab, zenWorkspace=b(O["space"])))
        write("zen-sessions", s)
        r = read("zen-space-routing")
        r["routes"].append({"id": "mine", "reference": "x", "matchType": "contains", "openIn": b(O["space"])})
        write("zen-space-routing", r)
        lf = read("zen-live-folders")
        lf[0]["dismissedItems"] = [f"{O['lf']}:/post", "https://example.com/a:b"]
        write("zen-live-folders", lf)
        machine.succeed(f"jq -e '.\"spaces/Work\" == \"{O['space']}\"' {d}/zen-ids-nix-managed.json")

        activate("new")
        s = read("zen-sessions")
        assert [x["uuid"] for x in s["spaces"]] == [b(N["space"])], s["spaces"]
        assert tab(s, b(N["pin"])).get("future") == 1, "pin state survives the id change"
        assert tab(s, b(N["child"]))["groupId"] == b(N["folder"])
        assert [t for t in s["tabs"] if t.get("entries") == browser_tab["entries"]][0]["zenWorkspace"] == b(N["space"])
        assert not [t for t in s["tabs"] if t.get("zenSyncId") in (b(O["pin"]), b(O["child"]))]
        assert {f["id"] for f in s["folders"]} == {b(N["folder"]), N["lf"]}, s["folders"]
        assert O["space"] not in json.dumps(s) and O["lf"] not in json.dumps(s)
        lf = read("zen-live-folders")
        assert [x["id"] for x in lf] == [N["lf"]], lf
        assert lf[0]["dismissedItems"] == [f"{N['lf']}:/post", "https://example.com/a:b"], "dismissed items follow the folder id"
        r = read("zen-space-routing")
        assert {x["openIn"] for x in r["routes"]} == {b(N["space"])}, r
        machine.succeed(f"jq -e '.\"spaces/Work\" == \"{N['space']}\"' {d}/zen-ids-nix-managed.json")

        activate("new")
        assert read("zen-sessions") == s, "second activation changes nothing"

    with subtest("ledger: renamed attributes keep their state"):
        s = read("zen-sessions")
        tab(s, b(N["pin"]))["future"] = 4
        tab(s, b(N["child"]))["future"] = 5
        write("zen-sessions", s)

        activate("renamed")
        s = read("zen-sessions")
        assert [(x["uuid"], x["name"]) for x in s["spaces"]] == [(b(R["space"]), "Job")], s["spaces"]
        assert tab(s, b(R["pin"])).get("future") == 4, "renamed pin keeps its state"
        assert tab(s, b(R["child"])).get("future") == 5, "pin under a renamed space keeps its state"
        assert tab(s, b(R["child"]))["groupId"] == b(R["folder"])
        assert [t for t in s["tabs"] if t.get("entries") == browser_tab["entries"]][0]["zenWorkspace"] == b(R["space"])
        assert {f["id"] for f in s["folders"]} == {b(R["folder"]), R["lf"]}, s["folders"]
        assert not [i for i in N.values() if i in json.dumps(s)], "no derived id of the old names remains"
        lf = read("zen-live-folders")
        assert [x["id"] for x in lf] == [R["lf"]] and lf[0]["dismissedItems"][0] == f"{R['lf']}:/post", lf
        assert {x["openIn"] for x in read("zen-space-routing")["routes"]} == {b(R["space"])}

        activate("new")
        s = read("zen-sessions")
        assert tab(s, b(N["pin"])).get("future") == 4 and tab(s, b(N["child"])).get("future") == 5, "renaming back"

    with subtest("no ledger: spaces match by name, pins by URL, folders by path"):
        machine.succeed(f"rm {d}/zen-ids-nix-managed.json")
        zen = "c0000000-0000-4000-8000-000000000001"
        zpin = "c0000000-0000-4000-8000-000000000002"
        zfold = "c0000000-0000-4000-8000-000000000003"
        zchild = "c0000000-0000-4000-8000-000000000004"
        zlf = "c0000000-0000-4000-8000-000000000005"
        write("zen-sessions", dict(
            empty,
            spaces=[{"uuid": b(zen), "name": "Work", "future": 2}],
            tabs=[
                {"pinned": True, "zenSyncId": b(zpin), "zenWorkspace": b(zen), "future": 3, "entries": [{"url": "https://example.com/pin"}]},
                {"pinned": True, "zenSyncId": b(zchild), "zenWorkspace": b(zen), "groupId": b(zfold), "future": 6, "entries": [{"url": "https://example.com/child"}]},
                dict(browser_tab, zenWorkspace=b(zen)),
            ],
            folders=[
                {"id": b(zfold), "name": "Folder", "workspaceId": b(zen), "parentId": None, "isLiveFolder": False},
                {"id": zlf, "name": "Feed", "workspaceId": b(zen), "parentId": None, "isLiveFolder": True},
            ],
        ))
        write("zen-live-folders", [
            {"id": zlf, "type": "rss", "data": {"state": {"url": "https://example.com/rss.xml"}}, "dismissedItems": [f"{zlf}:/post"]},
        ])
        activate("new")
        s = read("zen-sessions")
        assert len(s["spaces"]) == 1 and s["spaces"][0]["uuid"] == b(N["space"]) and s["spaces"][0].get("future") == 2, s["spaces"]
        assert tab(s, b(N["pin"])).get("future") == 3, "Zen-created pin is adopted"
        assert tab(s, b(N["child"])).get("future") == 6, "Zen-created folder child is adopted"
        assert tab(s, b(N["child"]))["groupId"] == b(N["folder"])
        assert {f["id"] for f in s["folders"]} == {b(N["folder"]), N["lf"]}, s["folders"]
        assert zen not in json.dumps(s) and zpin not in json.dumps(s) and zfold not in json.dumps(s) and zlf not in json.dumps(s)
        lf = read("zen-live-folders")
        assert [x["id"] for x in lf] == [N["lf"]], lf
        assert lf[0]["dismissedItems"] == [f"{N['lf']}:/post"], lf
        machine.succeed(f"test -f {d}/zen-ids-nix-managed.json")

    with subtest("no ledger: bare Zen-made ids become the declared braced ids"):
        machine.succeed(f"rm {d}/zen-ids-nix-managed.json")
        bare = json.dumps(s).replace(b(N["folder"]), "1766000000000-1").replace(b(N["child"]), "1766000000000-2")
        write("zen-sessions", json.loads(bare))
        activate("new")
        s = read("zen-sessions")
        assert {f["id"] for f in s["folders"]} == {b(N["folder"]), N["lf"]}, s["folders"]
        assert tab(s, b(N["child"])).get("future") == 6, "Zen-made pin keeps its state"
        assert tab(s, b(N["child"]))["groupId"] == b(N["folder"])

    with subtest("real Zen loads the migrated and renamed sessions"):
        machine.succeed(f"rm -f {d}/zen-ids-nix-managed.json {d}/zen-sessions.jsonlz4 {d}/zen-live-folders.jsonlz4 {d}/zen-space-routing.jsonlz4")
        machine.succeed("( nohup Xvfb :99 -screen 0 1024x768x24 </dev/null >>/tmp/xvfb.log 2>&1 & )")
        machine.wait_for_file("/tmp/.X11-unix/X99")
        launch()
        probe("", "boot")
        quit_zen()
        machine.wait_for_file(f"{d}/zen-sessions.jsonlz4")

        for gen, ids in [("old", O), ("new", N), ("renamed", R)]:
            activate(gen)
            launch()
            live = probe(b(ids["pin"]))
            probe(b(ids["child"]))
            quit_zen()
            assert live["spaces"] == [b(ids["space"])], f"{gen}: Zen sees only the declared space: {live['spaces']}"
            assert live["workspace"] == b(ids["space"]) and live["active"] == b(ids["space"]), f"{gen}: {live}"
            assert live["initialUrl"] == "https://example.com/pin", live
            s = read("zen-sessions")
            assert [x["uuid"] for x in s["spaces"]] == [b(ids["space"])], f"{gen}: Zen kept the space: {s['spaces']}"
            assert tab(s, b(ids["pin"]))["zenWorkspace"] == b(ids["space"])
            assert tab(s, b(ids["child"]))["groupId"] == b(ids["folder"])
            print(machine.succeed(f"grep -h zen.workspaces.active {d}/prefs.js || true"))
  '';
}
