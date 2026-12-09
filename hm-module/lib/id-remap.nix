# Rewrites $ZEN_ID_REMAP old -> new ids (bare, braced, "-empty", "<id>:" forms);
# skips pairs whose new id is already in the document.
{pkgs}: let
  emptyFile = pkgs.writeText "zen-id-remap-empty.json" "{}";
in {
  slurpfile = "\"\${ZEN_ID_REMAP:-${emptyFile}}\"";

  prelude = ''
    (reduce (.. | strings) as $s ({}; .[$s] = true)) as $idSeen |
    (($idRemap[0] // {}) | with_entries(select($idSeen[.value] != true and $idSeen["{" + .value + "}"] != true))) as $idm |
    (if ($idm | length) == 0 then . else walk(
      if type != "string" then .
      elif $idm[.] != null then $idm[.]
      elif test("^[{][^{}]+[}](-empty)?$") then
        capture("^[{](?<i>[^{}]+)[}](?<r>.*)$") as $c |
        if $idm[$c.i] != null then "{" + $idm[$c.i] + "}" + $c.r else . end
      elif endswith("-empty") and $idm[.[:-6]] != null then $idm[.[:-6]] + "-empty"
      elif test("^[0-9a-fA-F-]+:") and $idm[split(":")[0]] != null then $idm[split(":")[0]] + ":" + (split(":")[1:] | join(":"))
      else . end
    ) end) |
  '';
}
