# Colocated suite for features/nix/vdeploy/test-fleet-rollback.nix, the `fleet rollback` VM
# test (#256). Evaluates the test's nodes, so the claims are about the machines under test;
# no VM is booted here (`nix build .#checks.x86_64-linux.vdeploy-fleet-rollback-vm` runs it).
let
  assay = import ../../../common/assay/default.nix;
  nixos = import ../../../common/assay/nixos.nix;
  pkgs = nixos.flakeInputs.nixpkgs.legacyPackages.x86_64-linux;
  inherit (pkgs) lib;

  test = import ./test-fleet-rollback.nix {inherit pkgs;};
  h = test.nodes.mimir;
  op = test.nodes.drakkar;
  operatorRule = lib.any (r: r.users == ["tom"] && lib.any (c: builtins.elem "NOPASSWD" c.options) r.commands);
in
  assay.suite "vdeploy-fleet-rollback-vm-test" {
    named = assay.eq test.name "vm-test-run-vdeploy-fleet-rollback-vm";
    # The host is hardened as mimir is: STIG base-safe (auditd, sudo with a password), the
    # restricted daemon, and the fleet's own operator rule (operator-ssh.nix).
    stigBaseSafe = assay.eq [h.security.auditd.enable h.security.sudo.wheelNeedsPassword] [true true];
    restrictedDaemon = assay.eq (builtins.elem "@wheel" h.nix.settings.allowed-users) true;
    realOperatorRule = assay.eq (operatorRule h.security.sudo.extraRules) true;
    # vdeploy deploys the host; vswitch's real wrapper is what the rollback runs.
    deployMode = assay.eq h.features.nix.vdeploy.mode "deploy";
    hasVswitch = assay.eq (nixos.hasPackage h "vswitch") true;
    # The operator runs this repository's bin/fleet through operator-ssh's client block.
    operatorHasFleet = assay.eq (nixos.hasPackage op "fleet") true;
    operatorClientBlock = assay.eq (lib.hasInfix "IdentityFile ~/.ssh/id_ed25519" op.programs.ssh.extraConfig) true;
  }
