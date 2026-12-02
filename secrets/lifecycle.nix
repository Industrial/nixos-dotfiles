# The sops files and the lifecycle declared next to each (#368, ADR-0015).
#
#   secrets/hosts/<host>.json   ->  secrets/hosts/<host>.lifecycle.nix
#   secrets/shared.json         ->  secrets/shared.lifecycle.nix
#
# Each lifecycle file maps every key of its sops file to { purpose, created, rotated,
# rotateEvery and/or expires, readers }. Read by features/security/vsecrets (the host's
# manifest) and secrets/lifecycle.assay.nix (the CI check). Plain builtins: no nixpkgs.
let
  jsonNames = dir:
    builtins.filter (n: n != null) (map (n: let
      m = builtins.match "(.*)\\.json" n;
    in
      if m == null
      then null
      else builtins.head m) (builtins.attrNames (builtins.readDir dir)));

  file = name: {
    # As the repository names it, and as vsecrets reports it.
    name = "secrets/${name}.json";
    path = ./. + "/${name}.json";
    lifecycle = ./. + "/${name}.lifecycle.nix";
  };
in rec {
  # Every sops file in the repository.
  all = map (h: file "hosts/${h}") (jsonNames ./hosts) ++ [(file "shared")];

  # The files a host decrypts: its own, if it has one, and the shared file.
  forHost = host: builtins.filter (f: f.name == "secrets/hosts/${host}.json" || f.name == "secrets/shared.json") all;

  # The keys of a sops file (its values are ENC[...] blobs and are not looked at).
  keysOf = f: builtins.filter (k: k != "sops") (builtins.attrNames (builtins.fromJSON (builtins.readFile f.path)));

  # What is declared for a file's keys; nothing when it has no lifecycle file.
  declaredOf = f:
    if builtins.pathExists f.lifecycle
    then import f.lifecycle
    else {};
}
