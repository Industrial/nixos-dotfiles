# mimir's etc-overlay live-switch gate (./test-live-switch-gate.nix). mimir (base-safe)
# carries the STIG identity watches, so its gate checks the audit trail.
import ./test-live-switch-gate.nix "mimir" {
  userDb = "update-users-groups.pl";
  auditWatches = true;
  vhealth = true;
  offline = [];
  extra = facts: {
    watchesPasswd = (import ../../../common/assay/default.nix).eq (builtins.elem "/etc/passwd" facts.auditWatches) true;
  };
}
