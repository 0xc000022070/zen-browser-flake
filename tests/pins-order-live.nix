{
  zen-browser-flake,
  pkgs,
  ...
}: let
  base = "http://127.0.0.1:8080";
  webroot = pkgs.runCommand "zen-test-pins-order-webroot" {} ''
    mkdir -p $out
    echo "<!doctype html><title>t</title><body>ok</body>" > $out/page.html
  '';
  u = n: "${base}/${n}/";
  probeJs = pkgs.writeText "pins-order-probe.js" ''
    const [action, arg] = arguments;
    return (async () => {
      const sleep = ms => new Promise(r => setTimeout(r, ms));
      const until = async (fn, what) => {
        for (let i = 0; i < 450; i++) { const v = await fn(); if (v) return v; await sleep(200); }
        throw new Error("timeout waiting for " + what);
      };
      await gZenWorkspaces.promiseInitialized;
      if (action === "boot") return true;
      const sys = Services.scriptSecurityManager.getSystemPrincipal();
      const spaces = Object.fromEntries(gZenWorkspaces.getWorkspaces().map(w => [w.name, w.uuid]));
      const spaceName = Object.fromEntries(Object.entries(spaces).map(([n, u]) => [u, n]));
      const state = t => JSON.parse(SessionStore.getTabState(t));
      const label = t => {
        const s = state(t), e = s.entries || [];
        const name = e.length ? new URL(e[0].url).pathname.split("/")[1].toUpperCase() : "?";
        return name + ":" + s.index + "/" + e.length;
      };
      const isFolder = el => el.isZenFolder || el.localName === "zen-folder";
      const ser = el => [...el.children].flatMap(c => {
        if (c.localName === "tab") return c.hasAttribute("zen-empty-tab") ? [] : [label(c)];
        if (isFolder(c)) return ["F[" + c.tabs.filter(t => !t.hasAttribute("zen-empty-tab")).map(label).join(" ") + "]"];
        if (c.localName === "tab-group") return ["G[" + c.tabs.map(label).join(" ") + "]"];
        return [];
      });
      const loaded = (tab, url) => until(() => tab.linkedBrowser.currentURI.spec === url && !tab.hasAttribute("busy"), url);
      if (action === "build") {
        const newFolders = {};
        for (const spec of arg) {
          if (spec.space) await gZenWorkspaces.changeWorkspaceWithID(spaces[spec.space]);
          const tab = gBrowser.addTab(spec.urls[0], { triggeringPrincipal: sys });
          gBrowser.selectedTab = tab;
          await loaded(tab, spec.urls[0]);
          for (const u of spec.urls.slice(1)) {
            tab.linkedBrowser.fixupAndLoadURIString(u, { triggeringPrincipal: sys });
            await loaded(tab, u);
          }
          for (let i = 0; i < (spec.back || 0); i++) {
            tab.linkedBrowser.goBack();
            await loaded(tab, spec.urls[spec.urls.length - 2 - i]);
          }
          if (spec.kind === "essential") gZenPinnedTabManager.addToEssentials(tab);
          if (spec.kind === "pinned") gBrowser.pinTab(tab);
          if (spec.folder) {
            const f = [...document.querySelectorAll("zen-folder")].find(f => f.tabs.some(t => !t.hasAttribute("zen-empty-tab") && label(t).startsWith(spec.folder + ":")));
            if (!f) throw new Error("no folder holding " + spec.folder);
            f.addTabs([tab]);
          }
          if (spec.newFolder) (newFolders[spec.newFolder] ||= { space: spec.space, tabs: [] }).tabs.push(tab);
          await sleep(300);
        }
        for (const [name, f] of Object.entries(newFolders)) {
          await gZenWorkspaces.changeWorkspaceWithID(spaces[f.space]);
          gZenFolders.createFolder(f.tabs, { label: name, workspaceId: spaces[f.space] });
        }
        await gZenWorkspaces.changeWorkspaceWithID(spaces["S1"]);
        await sleep(3000);
      }
      const out = { ess: ser(gZenWorkspaces.getEssentialsSection(0)) };
      for (const [n, u] of Object.entries(spaces)) {
        const el = gZenWorkspaces.workspaceElement(u);
        out[n] = { pinned: ser(el.pinnedTabsContainer), normal: ser(el.tabsContainer) };
      }
      out.hist = Object.fromEntries(gZenWorkspaces.allStoredTabs.filter(t => !t.hasAttribute("zen-empty-tab")).map(t => label(t).split(":")));
      out.labels = Object.fromEntries(gZenWorkspaces.allStoredTabs.filter(t => !t.hasAttribute("zen-empty-tab")).map(t => [label(t).split(":")[0], t.label]));
      out.where = Object.fromEntries(gZenWorkspaces.allStoredTabs.filter(t => !t.hasAttribute("zen-empty-tab")).map(t => [label(t).split(":")[0], spaceName[t.getAttribute("zen-workspace-id")] || "-"]));
      return out;
    })();
  '';
  swap = {lib, ...}: {
    programs.zen-browser.profiles.default = {
      pins."E0".position = lib.mkForce 1;
      pins."E1".position = lib.mkForce 0;
      spaces."S1".pins."P0".position = lib.mkForce 11;
      spaces."S1".pins."P1".position = lib.mkForce 10;
    };
  };
  remove = {lib, ...}: {
    programs.zen-browser.profiles.default = {
      pinsForce = lib.mkForce true;
      pinsForceAction = lib.mkForce "remove";
    };
  };
  demote = {lib, ...}: {
    programs.zen-browser.profiles.default = {
      pinsForce = lib.mkForce true;
      pinsForceAction = lib.mkForce "demote";
    };
  };
  gen = extendModules: m: (extendModules {modules = [{home-manager.users.testuser.imports = [m];}];}).config.home-manager.users.testuser.home.activationPackage;
in {
  machineModules = [
    ({extendModules, ...}: {
      virtualisation.memorySize = 4096;
      environment.systemPackages = [pkgs.perl];
      environment.etc."hm-swap".source = gen extendModules swap;
      environment.etc."hm-demote".source = gen extendModules demote;
      environment.etc."hm-remove".source = gen extendModules remove;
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
        pinsForce = false;
        spaces = {
          "S1" = {
            id = "a1a1a1a1-0000-4000-8000-000000000001";
            position = 1;
            pins = {
              "P0" = {
                url = u "p0";
                position = 10;
              };
              "P1" = {
                url = u "p1";
                position = 11;
                title = "Renamed";
                editedTitle = true;
              };
              "F" = {
                position = 12;
                pins."C0" = {
                  url = u "c0";
                  position = 0;
                };
                pins."C1" = {
                  url = u "c1";
                  position = 1;
                };
              };
            };
          };
          "S2" = {
            id = "a2a2a2a2-0000-4000-8000-000000000002";
            position = 2;
            pins."Q0" = {
              url = u "q0";
              position = 10;
            };
          };
        };
        pins = {
          "E0" = {
            url = u "e0";
            isEssential = true;
            position = 0;
          };
          "E1" = {
            url = u "e1";
            isEssential = true;
            position = 1;
          };
        };
      };
    };
  };

  testScript = ''
    import json
    B = "${base}"
    session_file = "/home/testuser/.config/zen/default/zen-sessions.jsonlz4"
    failures = []

    def check(cond, msg, detail=""):
        print(("ORD-OK   " if cond else "ORD-FAIL ") + msg + ((" :: " + detail) if detail and not cond else ""))
        if not cond:
            failures.append(msg)

    setup_env = machine.succeed("systemctl show -p ExecStart home-manager-testuser.service").split("path=")[1].split()[0]

    def activate(g="base"):
        if g == "base":
            machine.succeed("systemctl restart home-manager-testuser.service")
        else:
            machine.succeed(f"systemd-run --wait --collect --quiet -p User=testuser {setup_env} /etc/hm-{g}")

    def launch():
        machine.succeed("su - testuser -c 'DISPLAY=:99 MOZ_REMOTE_ALLOW_SYSTEM_ACCESS=1 nohup zen-beta --marionette >>/tmp/zen.log 2>&1 &'")
        machine.wait_for_open_port(2828)

    def probe(action, arg=None):
        out = json.loads(machine.succeed(f"perl ${./fixtures/pins-order-probe.pl} ${probeJs} '{json.dumps([action, arg])}'"))
        print(f"ORD-SNAP {action}: {json.dumps(out)}")
        return out

    def quit_zen():
        machine.succeed("perl ${./fixtures/pins-order-probe.pl} --quit")
        machine.wait_until_fails("pgrep -u testuser -f zen")
        machine.wait_for_closed_port(2828)

    def session():
        machine.succeed(f"mozlz4a -d {session_file} /tmp/s.json")
        return json.loads(machine.succeed("cat /tmp/s.json"))

    def snap_after(g="base"):
        activate(g)
        launch()
        s = probe("read")
        quit_zen()
        return s

    def names(xs):
        return [x.split(":")[0] if not x.startswith("F[") else "F[" + " ".join(y.split(":")[0] for y in x[2:-1].split()) + "]" for x in xs]

    def same(a, b, path, msg):
        check(a == b, msg, f"before={a} after={b}")

    def urls(n, k):
        return [f"{B}/{n}/{i}" for i in range(k)]

    machine.wait_for_unit("nginx.service")
    machine.wait_for_open_port(8080)
    machine.succeed("( nohup Xvfb :99 -screen 0 1024x768x24 </dev/null >>/tmp/xvfb.log 2>&1 & )")
    machine.wait_for_file("/tmp/.X11-unix/X99")

    launch(); probe("boot"); quit_zen()
    machine.wait_for_file(session_file)
    activate()

    with subtest("build manual state in the live browser"):
        launch()
        a = probe("build", [
            {"space": "S1", "kind": "essential", "urls": urls("me", 5)},
            {"space": "S1", "kind": "essential", "urls": urls("mz", 1)},
            {"space": "S1", "kind": "pinned", "urls": urls("mp", 3), "back": 1},
            {"space": "S1", "kind": "pinned", "urls": urls("mf", 2), "folder": "C0"},
            {"space": "S1", "kind": "pinned", "urls": urls("mga", 4), "newFolder": "G"},
            {"space": "S1", "kind": "pinned", "urls": urls("mgb", 1), "newFolder": "G"},
            {"space": "S1", "urls": urls("n1", 1)},
            {"space": "S1", "urls": urls("n2", 5)},
            {"space": "S2", "kind": "pinned", "urls": urls("mq", 4)},
            {"space": "S2", "urls": urls("n3", 1)},
            {"space": "S2", "urls": urls("n4", 6)},
        ])
        quit_zen()
        launch(); a = probe("read"); quit_zen()
        print("ORD-INFO control (Zen relaunch, no activation): " + json.dumps(a))
        check(a["S1"]["normal"][0].split(":")[1] > a["S1"]["normal"][-1].split(":")[1] and a["ess"][-1].startswith("MZ:1/"), "setup is adversarial: higher history first in normal strip, short-history manual essential last", json.dumps(a))

    with subtest("activation keeps every live order and all history"):
        b = snap_after()
        same(a["ess"], b["ess"], "ess", "essentials order and history")
        for sp in ["S1", "S2"]:
            same(a[sp]["pinned"], b[sp]["pinned"], sp, f"{sp} pinned strip (incl. folders) order and history")
            same(a[sp]["normal"], b[sp]["normal"], sp, f"{sp} normal strip order and history")
        same(a["where"], b["where"], "where", "every tab stays in its space")
        check(b["labels"]["P1"] == "Renamed" and b["labels"]["P0"] != "Renamed", "editedTitle pin keeps its static label", json.dumps(b["labels"]))

    with subtest("activation is idempotent"):
        activate(); s1 = session(); activate(); s2 = session()
        check(s1 == s2, "second activation leaves the session byte-identical (as JSON)")

    with subtest("changing declared positions still reorders declared pins"):
        c = snap_after("swap")
        check(names(c["ess"])[:2] == ["E1", "E0"], "essential position swap applied", str(names(c["ess"])))
        pn = names(c["S1"]["pinned"])
        check(pn.index("P1") < pn.index("P0"), "space pin position swap applied", str(pn))
        check([x for x in names(c["ess"]) if x.startswith("M")] == [x for x in names(b["ess"]) if x.startswith("M")], "manual essentials keep their order through a swap")
        same(b["S1"]["normal"], c["S1"]["normal"], "S1", "S1 normal strip unchanged by a swap")

    with subtest("pinsForceAction = demote keeps every tab's history"):
        snap_after("base")
        pre = snap_after("base")
        machine.succeed(f"cp -p {session_file} /tmp/pre-demote.jsonlz4")
        dm = snap_after("demote")
        print("ORD-INFO demote S1: " + json.dumps(dm["S1"]) + " ess: " + json.dumps(dm["ess"]))
        for k, h in pre["hist"].items():
            if k[0] in "MN":
                check(dm["hist"].get(k) == h, f"demote keeps history cursor of {k}", f"before={h} after={dm['hist'].get(k)}")
        check(not any(x.startswith("M") for x in names(dm["ess"])), "manual essentials demoted", str(dm["ess"]))
        machine.succeed(f"cp -p /tmp/pre-demote.jsonlz4 {session_file}")

    with subtest("pinsForceAction = remove keeps normal order"):
        r = snap_after("remove")
        check(not any(x.startswith("M") for x in names(r["ess"])), "manual essentials removed", str(names(r["ess"])))
        check(not any(x.startswith("M") for x in names(r["S1"]["pinned"]) + names(r["S2"]["pinned"])), "manual pins removed", str(r["S1"]["pinned"]) + str(r["S2"]["pinned"]))
        same(b["S1"]["normal"], r["S1"]["normal"], "S1", "S1 normal strip order under remove")
        same(b["S2"]["normal"], r["S2"]["normal"], "S2", "S2 normal strip order under remove")

    print("ORD-SUMMARY failures=" + json.dumps(failures))
    assert not failures, "\n".join(failures)
  '';
}
