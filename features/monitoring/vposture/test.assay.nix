# Colocated suite for features/monitoring/vposture/test.nix (#347, #351). Evaluates the
# test's node; no VM is booted here (`nix build .#checks.x86_64-linux.vposture-vm` runs it).
let
  assay = import ../../../common/assay/default.nix;
  nixos = import ../../../common/assay/nixos.nix;
  pkgs = nixos.flakeInputs.nixpkgs.legacyPackages.x86_64-linux;

  test = import ./test.nix {inherit pkgs;};
  m = test.nodes.machine;
  s = m.specialisation.vposture.configuration;
in
  assay.suite "vposture-vm-test" {
    named = assay.eq test.name "vm-test-run-vposture-vm";
    # mimir's hardening (auditd is one of base-safe's controls), in both configurations.
    stigBaseSafe = assay.eq [m.security.auditd.enable s.security.auditd.enable] [true true];
    # The live switch: the booted system has no vposture, the specialisation does.
    bootsWithout = assay.eq (m.systemd.services ? vposture) false;
    switchesInto = assay.eq s.systemd.services.vposture.serviceConfig.User "vposture";
    aNormalReader = assay.eq m.users.users.alice.isNormalUser true;
  }
