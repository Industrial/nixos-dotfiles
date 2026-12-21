# Colocated suite for features/cli/oomkiller/test.nix — the live-switch VM test of the
# id_voomkiller take-over (#871). Evaluates the test's node (no VM is booted here;
# `nix build .#checks.x86_64-linux.oomkiller-vm` runs it): it boots without the feature,
# the `oomkiller` specialisation is the feature, and the node carries the STIG base-safe profile.
let
  assay = import ../../../common/assay/default.nix;
  nixos = import ../../../common/assay/nixos.nix;
  pkgs = nixos.flakeInputs.nixpkgs.legacyPackages.x86_64-linux;

  test = import ./test.nix {
    inherit pkgs;
    inputs = nixos.flakeInputs;
  };
  node = test.nodes.machine;
  switchedIn = node.specialisation.oomkiller.configuration;
in
  assay.suite "oomkiller-vm-test" {
    named = assay.eq test.name "vm-test-run-oomkiller-vm";

    bootsWithoutTheFeature = assay.eq (node.systemd.services ? oomkiller) false;
    specialisationTurnsItOn = assay.eq switchedIn.systemd.services.oomkiller.serviceConfig.User "tom";
    canSwitchLive = assay.eq node.system.switch.enable true;
    # The fleet's hardening, as on mimir and muninn: base-safe's STIG cipher list.
    isStigShaped = assay.eq node.services.openssh.settings.Ciphers ["aes256-ctr" "aes192-ctr" "aes128-ctr"];
  }
