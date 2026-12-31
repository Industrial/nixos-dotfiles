# huginn's etc-overlay live-switch gate (./test-live-switch-gate.nix). huginn runs comin,
# which needs GitHub, so the VM leaves it off.
import ./test-live-switch-gate.nix "huginn" {
  userDb = "update-users-groups.pl";
  auditWatches = false;
  vhealth = false;
  offline = ["comin.service"];
}
