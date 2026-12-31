# drakkar's etc-overlay live-switch gate (./test-live-switch-gate.nix).
import ./test-live-switch-gate.nix "drakkar" {
  userDb = "userborn";
  auditWatches = false;
  vhealth = true;
  offline = ["vcache.service"];
  extra = facts: {
    # No RSA key: drakkar runs features.network.ssh.modernOnly (#350).
    sshKeysFromHostKeys = (import ../../../common/assay/default.nix).eq facts.sshKeys ["ssh/ssh_host_ed25519_key" "ssh/ssh_host_mldsa44_ed25519_key"];
  };
}
