# Colocated suite for features/nixos/etc-overlay/test-live-switch.nix, the feature's gate,
# once per fleet host. What each host's gate evaluates to is in its own suite
# (./test-live-switch-<host>.assay.nix, built by ./test-live-switch-gate.nix): all four in
# one suite peaked at 9.4 GiB. This one keeps the cheap claims across hosts.
let
  assay = import ../../../common/assay/default.nix;
  nixos = import ../../../common/assay/nixos.nix;
  inputs = nixos.flakeInputs;
  pkgs = inputs.nixpkgs.legacyPackages.x86_64-linux;
  name = hostname: (import ./test-live-switch.nix {inherit pkgs inputs hostname;}).name;
in
  assay.suite "etc-overlay-live-switch-test" {
    # drakkar keeps the original name; every other host gets its own.
    named = assay.eq (map name ["drakkar" "mimir" "huginn" "muninn"]) [
      "vm-test-run-etc-overlay-live-switch"
      "vm-test-run-etc-overlay-live-switch-mimir"
      "vm-test-run-etc-overlay-live-switch-huginn"
      "vm-test-run-etc-overlay-live-switch-muninn"
    ];
  }
