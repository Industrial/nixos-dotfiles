# Lifecycle of every key in the sops file next to this one (#368, ADR-0015): what it is,
# when it was created and last rotated (YYYY-MM-DD; from the key's first commit, as nothing
# has been rotated yet), how often it is rotated and/or when it expires, and who besides root
# may read it once a host decrypts it (`user:`, `group:`, `unit:`, `other`; see
# rust/tools/vsecrets/src/readers.vlt). Names and dates only: never a value.
#
# secrets/lifecycle.assay.nix refuses a key with no entry here, and an entry whose key is
# gone. vsecrets reports and alerts on due dates, and fails the host's build when the
# readers it derives from the sops-nix and systemd wiring differ from `readers`.
{
  canary = {
    purpose = "Proves decryption at activation end to end; read by nothing (#340).";
    created = "2026-12-01";
    rotated = "2026-12-01";
    rotateEvery = "365d";
    readers = ["unit:oomkiller.service" "user:tom"];
  };
  nix-store-signing-key = {
    purpose = "This host's Nix store signing key; nix-daemon signs what it builds with it (#342).";
    created = "2026-12-01";
    rotated = "2026-12-01";
    rotateEvery = "365d";
    readers = [];
  };
  vci-attest-key = {
    purpose = "vci's build-provenance signing key; vdeploy checks its records before a switch (#376, ADR-0014).";
    created = "2026-12-02";
    rotated = "2026-12-02";
    rotateEvery = "365d";
    readers = ["unit:vci.service"];
  };
}
