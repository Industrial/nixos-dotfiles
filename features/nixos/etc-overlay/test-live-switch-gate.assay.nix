# Colocated suite for ./test-live-switch-gate.nix: every fleet host has its gate suite
# (./test-live-switch-<host>.assay.nix), and nothing else does. Reads file names only; each
# host's suite evaluates its own gate.
let
  assay = import ../../../common/assay/default.nix;
  inherit (import ../../../common/assay/nixos.nix) lib;
  fleet = import ../../../common/fleet.nix;
  prefix = "test-live-switch-";
  suffix = ".assay.nix";
  hostSuites =
    lib.filter (n: lib.hasPrefix prefix n && lib.hasSuffix suffix n && n != "${prefix}gate${suffix}")
    (builtins.attrNames (builtins.readDir ./.));
  hosts = map (n: lib.removeSuffix suffix (lib.removePrefix prefix n)) hostSuites;
in
  assay.suite "etc-overlay-live-switch-gate" {
    everyFleetHost = assay.eq (lib.sort lib.lessThan hosts) (lib.sort lib.lessThan fleet.names);
  }
