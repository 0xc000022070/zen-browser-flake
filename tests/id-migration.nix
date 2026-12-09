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
  new = {
    space = stableId "space:Work";
    pin = stableId "pin:${new.space}/Pin";
    folder = stableId "pin:${new.space}/Folder";
    child = stableId "pin:${new.folder}/Child";
    lf = stableId "liveFolder:${new.space}/Feed";
  };
  withId = ids: key: pkgs.lib.optionalAttrs (ids != null) {id = ids.${key};};

  profile = ids: {
    spacesForce = true;
    pinsForce = true;
    pinsForceAction = "remove";
    spaces."Work" =
      withId ids "space"
      // {
        position = 1;
        pins = {
          "Pin" =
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

  changed = {lib, ...}: {
    programs.zen-browser.profiles.default = lib.mkForce (profile null);
  };
in {
  machineModules = [
    ({extendModules, ...}: {
      environment.etc."hm-new-ids".source =
        (extendModules {
          modules = [{home-manager.users.testuser.imports = [changed];}];
        }).config.home-manager.users.testuser.home.activationPackage;
    })
  ];

  homeModule = {
    imports = [zen-browser-flake.homeModules.twilight];
    programs.zen-browser = {
      enable = true;
      profiles.default = profile old;
    };
  };

  testScript = ''
    import json

    d = "/home/testuser/.config/zen/default"
    O = json.loads('${builtins.toJSON old}')
    N = json.loads('${builtins.toJSON new}')
    setup_env = machine.succeed(
        "systemctl show -p ExecStart home-manager-testuser.service"
    ).split("path=")[1].split()[0]


    def activate(gen):
        if gen == "old":
            machine.succeed("systemctl restart home-manager-testuser.service")
        else:
            machine.succeed(
                f"systemd-run --wait --collect --quiet -p User=testuser {setup_env} /etc/hm-new-ids"
            )


    def read(name):
        machine.succeed(f"mozlz4a -d {d}/{name}.jsonlz4 /tmp/{name}.json")
        return json.loads(machine.succeed(f"cat /tmp/{name}.json"))


    def write(name, data):
        machine.succeed(
            f"cat > /tmp/seed.json <<'EOF'\n{json.dumps(data)}\nEOF\n"
            f"mozlz4a /tmp/seed.json {d}/{name}.jsonlz4 && chown testuser:users {d}/{name}.jsonlz4"
        )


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
        r = read("zen-space-routing")
        assert {x["openIn"] for x in r["routes"]} == {b(N["space"])}, r
        machine.succeed(f"jq -e '.\"spaces/Work\" == \"{N['space']}\"' {d}/zen-ids-nix-managed.json")

        activate("new")
        assert read("zen-sessions") == s, "second activation changes nothing"

    with subtest("no ledger: spaces match by name, pins by URL"):
        machine.succeed(f"rm {d}/zen-ids-nix-managed.json")
        zen = "c0000000-0000-4000-8000-000000000001"
        zpin = "c0000000-0000-4000-8000-000000000002"
        write("zen-sessions", dict(
            empty,
            spaces=[{"uuid": b(zen), "name": "Work", "future": 2}],
            tabs=[
                {"pinned": True, "zenSyncId": b(zpin), "zenWorkspace": b(zen), "future": 3, "entries": [{"url": "https://example.com/pin"}]},
                dict(browser_tab, zenWorkspace=b(zen)),
            ],
        ))
        activate("new")
        s = read("zen-sessions")
        assert len(s["spaces"]) == 1 and s["spaces"][0]["uuid"] == b(N["space"]) and s["spaces"][0].get("future") == 2, s["spaces"]
        assert tab(s, b(N["pin"])).get("future") == 3, "Zen-created pin is adopted"
        assert zen not in json.dumps(s) and zpin not in json.dumps(s)
        machine.succeed(f"test -f {d}/zen-ids-nix-managed.json")
  '';
}
