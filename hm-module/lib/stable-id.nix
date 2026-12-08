# Deterministic UUID from a seed (kind + owner id + attr name): stable across
# rebuilds, but renaming the attribute changes it.
{lib}: seed: let
  h = builtins.hashString "sha256" seed;
  s = start: len: builtins.substring start len h;
  variant = builtins.substring (lib.mod (lib.fromHexString (s 16 1)) 4) 1 "89ab";
in "${s 0 8}-${s 8 4}-4${s 13 3}-${variant}${s 17 3}-${s 20 12}"
