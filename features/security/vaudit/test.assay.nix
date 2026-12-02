# Colocated suite for features/security/vaudit/test.nix — vaudit switched in and out under
# STIG base-safe, with the fleet's real Prometheus rules, Alertmanager and ntfy.
#
# Evaluates the test's node (no VM is booted here; `nix build .#checks.x86_64-linux.vaudit-vm`
# runs it), so these claims are about what the machine under test is.
let
  assay = import ../../../common/assay/default.nix;
  nixos = import ../../../common/assay/nixos.nix;
  pkgs = nixos.flakeInputs.nixpkgs.legacyPackages.x86_64-linux;

  test = import ./test.nix {inherit pkgs;};
  inherit (test.nodes) machine;
  vaudit = machine.specialisation.vaudit.configuration;
in
  assay.suite "vaudit-vm-test" {
    named = assay.eq test.name "vm-test-run-vaudit-vm";
    # The real hardening: mimir's STIG profile, auditd and its rules with it.
    underBaseSafe = assay.eq [machine.security.stig.profile machine.security.auditd.enable] ["base-safe" true];
    rulesCarryKeys = assay.eq (builtins.any (r: builtins.match ".*-k delete.*" r != null) machine.security.audit.rules) true;
    # Off at boot, so the switch in and out is a live one.
    bootsWithoutVaudit = assay.eq (machine.systemd.services ? vaudit) false;
    switchesIn = assay.eq [vaudit.features.security.vaudit.enable (vaudit.systemd.services ? vaudit) vaudit.features.security.vaudit.interval] [true true "5s"];
    # The fleet's alert path: the audit rules, an Alertmanager that sends to ntfy.
    loadsTheAuditRules =
      assay.eq (map (r: map (g: g.name) (builtins.fromJSON r).groups) machine.services.prometheus.rules) [["vposture" "vattest" "integrity" "audit" "secrets"]];
    alertmanagerSendsToNtfy = assay.eq [machine.services.prometheus.alertmanager.enable machine.services.ntfy-sh.enable] [true true];
    # No host key in the VM: ntfy's access control (#759) is off here, and only here.
    ntfyAuthOffWithoutSops = assay.eq machine.features.monitoring.alerting.ntfyAuth.enable false;
  }
