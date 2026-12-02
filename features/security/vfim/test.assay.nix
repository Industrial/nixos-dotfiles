# Colocated suite for features/security/vfim/test.nix — vfim switched in and out under STIG
# base-safe, with the fleet's real Prometheus rules, Alertmanager and ntfy.
#
# Evaluates the test's node (no VM is booted here; `nix build .#checks.x86_64-linux.vfim-vm`
# runs it), so these claims are about what the machine under test is.
let
  assay = import ../../../common/assay/default.nix;
  nixos = import ../../../common/assay/nixos.nix;
  pkgs = nixos.flakeInputs.nixpkgs.legacyPackages.x86_64-linux;

  test = import ./test.nix {inherit pkgs;};
  inherit (test.nodes) machine;
  vfim = machine.specialisation.vfim.configuration;
  aide = machine.specialisation.aide.configuration;
in
  assay.suite "vfim-vm-test" {
    named = assay.eq test.name "vm-test-run-vfim-vm";
    # The real hardening: mimir's STIG profile.
    underBaseSafe = assay.eq machine.security.stig.profile "base-safe";
    # Off at boot, so the switch in and out is a live one.
    bootsWithoutVfim = assay.eq [(machine.systemd.services ? vfim) ((machine.features.security or {}) ? vfim)] [false false];
    # On through V-268153, wrapped as on a host: the control turns vfim on.
    switchesInThroughTheControl = assay.eq [vfim.features.security.vfim.enable (vfim.systemd.services ? vfim)] [true true];
    # The rollback: vfim forced off, AIDE back.
    rollbackRunsAide = assay.eq [(aide.systemd.services ? vfim) (aide.systemd.services ? stig-aide-check)] [false true];
    # The fleet's alert path: the integrity rules, an Alertmanager that sends to ntfy.
    loadsTheIntegrityRules =
      assay.eq (map (g: g.name) (builtins.fromJSON (builtins.head machine.services.prometheus.rules)).groups) ["vposture" "vattest" "integrity" "audit" "secrets"];
    alertmanagerSendsToNtfy = assay.eq [machine.services.prometheus.alertmanager.enable machine.services.ntfy-sh.enable] [true true];
    # No host key in the VM: ntfy's access control (#759) is off here, and only here.
    ntfyAuthOffWithoutSops = assay.eq [machine.features.monitoring.alerting.ntfyAuth.enable (machine.services.ntfy-sh.settings ? auth-default-access)] [false false];
  }
