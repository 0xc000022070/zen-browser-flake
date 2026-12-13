{zen-browser-flake, ...}: let
  workspaceId = "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa";
in {
  homeModule = {
    imports = [zen-browser-flake.homeModules.twilight];

    programs.zen-browser = {
      enable = true;
      profiles.default = {
        pinsForce = false;
        pins = {
          "Declared A" = {
            id = "11111111-1111-4111-8111-111111111111";
            url = "https://example.test/a";
            isEssential = true;
            position = 0;
          };
          "Declared B" = {
            id = "22222222-2222-4222-8222-222222222222";
            url = "https://example.test/b";
            isEssential = true;
            position = 1;
          };
          "Declared C" = {
            id = "33333333-3333-4333-8333-333333333333";
            url = "https://example.test/c";
            isEssential = true;
            position = 2;
          };
          "Declared D" = {
            id = "44444444-4444-4444-8444-444444444444";
            url = "https://example.test/d";
            isEssential = true;
            position = 3;
          };
        };

        spaces.Work = {
          id = workspaceId;
          position = 1000;
          pins = {
            "Workspace A" = {
              id = "55555555-5555-4555-8555-555555555555";
              url = "https://example.test/work-a";
              isEssential = true;
              position = 40;
            };
            "Workspace B" = {
              id = "66666666-6666-4666-8666-666666666666";
              url = "https://example.test/work-b";
              isEssential = true;
              position = 10;
            };
            "Workspace C" = {
              id = "77777777-7777-4777-8777-777777777777";
              url = "https://example.test/work-c";
              isEssential = true;
              position = 10;
            };
          };
        };
      };
    };

    home.stateVersion = "26.05";
  };

  testScript = ''
    machine.succeed("test -d /home/testuser/.config/zen/default")

    machine.succeed(
        """
    jq -n '
      def history($label; $length):
        [range(1; $length + 1) as $i | {
          url: ("https://example.test/" + $label + "/" + ($i | tostring)),
          title: $label,
          ID: $i,
          persist: true
        }];
      def tab($id; $label; $index; $length; $pinned; $essential; $workspace): {
        zenSyncId: ("{" + $id + "}"),
        pinned: $pinned,
        zenEssential: $essential,
        zenWorkspace: $workspace,
        index: $index,
        groupId: null,
        hidden: false,
        entries: history($label; $length)
      };
      {
        spaces: [{uuid: "{aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa}", name: "Work", position: 1000, theme: {}}],
        folders: [],
        groups: [],
        splitViewData: [],
        lastCollected: 0,
        tabs: [
          tab("11111111-1111-4111-8111-111111111111"; "A-old"; 8; 8; true; true; null),
          tab("22222222-2222-4222-8222-222222222222"; "B"; 1; 1; true; true; null),
          tab("33333333-3333-4333-8333-333333333333"; "C"; 1; 1; true; true; null),
          tab("44444444-4444-4444-8444-444444444444"; "D"; 1; 1; true; true; null),
          tab("eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee"; "E"; 1; 1; true; true; null),
          tab("88888888-8888-4888-8888-888888888888"; "Work manual A"; 11; 11; true; true; "{aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa}"),
          tab("ffffffff-ffff-4fff-8fff-ffffffffffff"; "F"; 11; 11; true; true; null),
          tab("dddddddd-dddd-4ddd-8ddd-dddddddddddd"; "Work regular"; 3; 3; false; false; "{aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa}"),
          tab("abababab-abab-4bab-8bab-abababababab"; "G"; 2; 2; true; true; null),
          tab("99999999-9999-4999-8999-999999999999"; "Work manual B"; 2; 2; true; true; "{aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa}"),
          tab("cdcdcdcd-cdcd-4dcd-8dcd-cdcdcdcdcdcd"; "H"; 6; 6; true; true; null)
        ]
      }
    ' > /tmp/sess-order.json
    jq -c '[.tabs[] | select(.zenSyncId as $id | ["{11111111-1111-4111-8111-111111111111}", "{22222222-2222-4222-8222-222222222222}", "{33333333-3333-4333-8333-333333333333}", "{44444444-4444-4444-8444-444444444444}", "{55555555-5555-4555-8555-555555555555}", "{66666666-6666-4666-8666-666666666666}", "{77777777-7777-4777-8777-777777777777}"] | index($id) | not) | .zenSyncId]' /tmp/sess-order.json > /tmp/sess-order-unmanaged-before.json
    # The source subsequence interleaves both workspaces and includes a regular tab.
    jq -e '.[0] == "{eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee}" and .[1] == "{88888888-8888-4888-8888-888888888888}" and .[2] == "{ffffffff-ffff-4fff-8fff-ffffffffffff}" and .[3] == "{dddddddd-dddd-4ddd-8ddd-dddddddddddd}" and .[4] == "{abababab-abab-4bab-8bab-abababababab}" and .[5] == "{99999999-9999-4999-8999-999999999999}" and .[6] == "{cdcdcdcd-cdcd-4dcd-8dcd-cdcdcdcdcdcd}" and length == 7' /tmp/sess-order-unmanaged-before.json
    mozlz4a /tmp/sess-order.json /home/testuser/.config/zen/default/zen-sessions.jsonlz4
    chown testuser:users /home/testuser/.config/zen/default/zen-sessions.jsonlz4
    """
    )

    machine.succeed("systemctl restart home-manager-testuser.service")
    machine.wait_for_unit("home-manager-testuser.service")
    machine.succeed("mozlz4a -d /home/testuser/.config/zen/default/zen-sessions.jsonlz4 /tmp/sess-order-first.json")
    machine.succeed(
      """jq -e '[.tabs[].zenSyncId] == ["{11111111-1111-4111-8111-111111111111}", "{22222222-2222-4222-8222-222222222222}", "{33333333-3333-4333-8333-333333333333}", "{44444444-4444-4444-8444-444444444444}", "{eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee}", "{66666666-6666-4666-8666-666666666666}", "{77777777-7777-4777-8777-777777777777}", "{55555555-5555-4555-8555-555555555555}", "{88888888-8888-4888-8888-888888888888}", "{ffffffff-ffff-4fff-8fff-ffffffffffff}", "{dddddddd-dddd-4ddd-8ddd-dddddddddddd}", "{abababab-abab-4bab-8bab-abababababab}", "{99999999-9999-4999-8999-999999999999}", "{cdcdcdcd-cdcd-4dcd-8dcd-cdcdcdcdcdcd}"]' /tmp/sess-order-first.json"""
    )
    machine.succeed(
      """jq -c '[.tabs[] | select(.zenSyncId as $id | ["{11111111-1111-4111-8111-111111111111}", "{22222222-2222-4222-8222-222222222222}", "{33333333-3333-4333-8333-333333333333}", "{44444444-4444-4444-8444-444444444444}", "{55555555-5555-4555-8555-555555555555}", "{66666666-6666-4666-8666-666666666666}", "{77777777-7777-4777-8777-777777777777}"] | index($id) | not) | .zenSyncId]' /tmp/sess-order-first.json > /tmp/sess-order-unmanaged-after.json && cmp /tmp/sess-order-unmanaged-before.json /tmp/sess-order-unmanaged-after.json"""
    )
    machine.succeed(
      """jq -e '[.tabs[] | select(.zenWorkspace == null and .zenEssential == true) | .zenSyncId] == ["{11111111-1111-4111-8111-111111111111}", "{22222222-2222-4222-8222-222222222222}", "{33333333-3333-4333-8333-333333333333}", "{44444444-4444-4444-8444-444444444444}", "{eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee}", "{ffffffff-ffff-4fff-8fff-ffffffffffff}", "{abababab-abab-4bab-8bab-abababababab}", "{cdcdcdcd-cdcd-4dcd-8dcd-cdcdcdcdcdcd}"]' /tmp/sess-order-first.json"""
    )
    machine.succeed(
      """jq -e '[.tabs[] | select(.zenWorkspace == "{aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa}") | .zenSyncId] == ["{66666666-6666-4666-8666-666666666666}", "{77777777-7777-4777-8777-777777777777}", "{55555555-5555-4555-8555-555555555555}", "{88888888-8888-4888-8888-888888888888}", "{dddddddd-dddd-4ddd-8ddd-dddddddddddd}", "{99999999-9999-4999-8999-999999999999}"]' /tmp/sess-order-first.json"""
    )
    machine.succeed(
      """jq -e '[.tabs[] | select(.zenSyncId == "{eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee}" or .zenSyncId == "{ffffffff-ffff-4fff-8fff-ffffffffffff}" or .zenSyncId == "{abababab-abab-4bab-8bab-abababababab}" or .zenSyncId == "{cdcdcdcd-cdcd-4dcd-8dcd-cdcdcdcdcdcd}") | .index] == [1, 11, 2, 6]' /tmp/sess-order-first.json"""
    )
    machine.succeed(
      """jq -e '[.tabs[] | select(.zenSyncId == "{eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee}" or .zenSyncId == "{ffffffff-ffff-4fff-8fff-ffffffffffff}" or .zenSyncId == "{abababab-abab-4bab-8bab-abababababab}" or .zenSyncId == "{cdcdcdcd-cdcd-4dcd-8dcd-cdcdcdcdcdcd}") | (.entries | length)] == [1, 11, 2, 6]' /tmp/sess-order-first.json"""
    )
    machine.succeed(
      """jq -e '[.tabs[] | select(.zenSyncId == "{eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee}" or .zenSyncId == "{ffffffff-ffff-4fff-8fff-ffffffffffff}" or .zenSyncId == "{abababab-abab-4bab-8bab-abababababab}" or .zenSyncId == "{cdcdcdcd-cdcd-4dcd-8dcd-cdcdcdcdcdcd}") | [.entries[0].url, .entries[-1].url]] == [["https://example.test/E/1", "https://example.test/E/1"], ["https://example.test/F/1", "https://example.test/F/11"], ["https://example.test/G/1", "https://example.test/G/2"], ["https://example.test/H/1", "https://example.test/H/6"]]' /tmp/sess-order-first.json"""
    )
    machine.succeed(
      """jq -e '[.tabs[] | select(.zenSyncId == "{11111111-1111-4111-8111-111111111111}") | .index, (.entries | length), .entries[0].url] == [1, 1, "https://example.test/a"]' /tmp/sess-order-first.json"""
    )
    machine.succeed(
      """jq -e '[.tabs[] | select(.zenSyncId == "{dddddddd-dddd-4ddd-8ddd-dddddddddddd}") | .index, (.entries | length)] == [3, 3]' /tmp/sess-order-first.json"""
    )

    # An unchanged activation must leave the session data stable.
    machine.succeed("jq -S . /tmp/sess-order-first.json > /tmp/sess-order-first-canonical.json")
    machine.succeed("systemctl restart home-manager-testuser.service")
    machine.wait_for_unit("home-manager-testuser.service")
    machine.succeed("mozlz4a -d /home/testuser/.config/zen/default/zen-sessions.jsonlz4 /tmp/sess-order-second.json")
    machine.succeed("jq -S . /tmp/sess-order-second.json > /tmp/sess-order-second-canonical.json")
    machine.succeed("cmp /tmp/sess-order-first-canonical.json /tmp/sess-order-second-canonical.json")

    # Changing history indices must not reorder the sidebar tabs.
    machine.succeed(
      """jq '.tabs |= map(if .zenSyncId == "{eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee}" then .index = 1 elif .zenSyncId == "{ffffffff-ffff-4fff-8fff-ffffffffffff}" then .index = 2 elif .zenSyncId == "{abababab-abab-4bab-8bab-abababababab}" then .index = 1 elif .zenSyncId == "{cdcdcdcd-cdcd-4dcd-8dcd-cdcdcdcdcdcd}" then .index = 3 elif .zenSyncId == "{88888888-8888-4888-8888-888888888888}" then .index = 2 elif .zenSyncId == "{99999999-9999-4999-8999-999999999999}" then .index = 1 else . end)' /tmp/sess-order-second.json > /tmp/sess-order-history-changed.json"""
    )
    machine.succeed(
        """
    mozlz4a /tmp/sess-order-history-changed.json /home/testuser/.config/zen/default/zen-sessions.jsonlz4
    chown testuser:users /home/testuser/.config/zen/default/zen-sessions.jsonlz4
    """
    )
    machine.succeed("systemctl restart home-manager-testuser.service")
    machine.wait_for_unit("home-manager-testuser.service")
    machine.succeed("mozlz4a -d /home/testuser/.config/zen/default/zen-sessions.jsonlz4 /tmp/sess-order-history-result.json")
    machine.succeed(
      """jq -e '[.tabs[].zenSyncId] == ["{11111111-1111-4111-8111-111111111111}", "{22222222-2222-4222-8222-222222222222}", "{33333333-3333-4333-8333-333333333333}", "{44444444-4444-4444-8444-444444444444}", "{eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee}", "{66666666-6666-4666-8666-666666666666}", "{77777777-7777-4777-8777-777777777777}", "{55555555-5555-4555-8555-555555555555}", "{88888888-8888-4888-8888-888888888888}", "{ffffffff-ffff-4fff-8fff-ffffffffffff}", "{dddddddd-dddd-4ddd-8ddd-dddddddddddd}", "{abababab-abab-4bab-8bab-abababababab}", "{99999999-9999-4999-8999-999999999999}", "{cdcdcdcd-cdcd-4dcd-8dcd-cdcdcdcdcdcd}"]' /tmp/sess-order-history-result.json"""
    )
    machine.succeed(
      """jq -e '[.tabs[] | select(.zenSyncId == "{eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee}" or .zenSyncId == "{ffffffff-ffff-4fff-8fff-ffffffffffff}" or .zenSyncId == "{abababab-abab-4bab-8bab-abababababab}" or .zenSyncId == "{cdcdcdcd-cdcd-4dcd-8dcd-cdcdcdcdcdcd}") | .index] == [1, 2, 1, 3]' /tmp/sess-order-history-result.json"""
    )
    machine.succeed(
      """jq -e '[.tabs[] | select(.zenSyncId == "{88888888-8888-4888-8888-888888888888}" or .zenSyncId == "{99999999-9999-4999-8999-999999999999}") | .index] == [2, 1]' /tmp/sess-order-history-result.json"""
    )
  '';
}
