# Colocated suite for features/network/ssh/test.nix — the two-node post-quantum ssh VM test
# (#350). Evaluates the test's nodes (no VM is booted here; `nix build
# .#checks.x86_64-linux.ssh-pq-vm` runs it): both boot without the restriction, the
# `modern` specialisation turns it on, and mimir carries the STIG base-safe profile.
let
  assay = import ../../../common/assay/default.nix;
  nixos = import ../../../common/assay/nixos.nix;
  pkgs = nixos.flakeInputs.nixpkgs.legacyPackages.x86_64-linux;
  modern = import ./modern.nix;

  test = import ./test.nix {inherit pkgs;};
  inherit (test.nodes) drakkar mimir;
  restricted = n: n.specialisation.modern.configuration;
in
  assay.suite "ssh-pq-vm-test" {
    named = assay.eq test.name "vm-test-run-ssh-pq-vm";

    bootWithoutTheRestriction =
      assay.eq (map (n: n.features.network.ssh.modernOnly) [drakkar mimir]) [false false];
    specialisationTurnsItOn =
      assay.eq (map (n: (restricted n).services.openssh.settings.KexAlgorithms) [drakkar mimir]) [modern.kex modern.kex];
    canSwitchLive = assay.eq (map (n: n.system.switch.enable) [drakkar mimir]) [true true];

    # mimir's shape: the STIG cipher list; drakkar's: the nixpkgs default.
    mimirIsStigShaped = assay.eq mimir.services.openssh.settings.Ciphers ["aes256-ctr" "aes192-ctr" "aes128-ctr"];
    drakkarIsNot = assay.eq (builtins.elem "chacha20-poly1305@openssh.com" drakkar.services.openssh.settings.Ciphers) true;

    # The refusals the test provokes must not get the test network blocked.
    sshguardSparesTheTestNet =
      assay.eq (map (n: builtins.elem "192.168.0.0/16" n.services.sshguard.whitelist) [drakkar mimir]) [true true];
  }
