# muninn's etc-overlay live-switch gate (./test-live-switch-gate.nix). muninn (test-host,
# ADR-0008) carries the STIG identity watches; userborn and vhealth since #437, deployed by
# vdeploy, so the VM leaves vcache (tailnet) off.
import ./test-live-switch-gate.nix "muninn" {
  userDb = "userborn";
  auditWatches = true;
  vhealth = true;
  offline = ["vcache.service"];
  extra = facts: {
    watchesPasswd = (import ../../../common/assay/default.nix).eq (builtins.elem "/etc/passwd" facts.auditWatches) true;
  };
}
