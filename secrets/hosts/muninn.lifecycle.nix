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
  grafana-admin-password = {
    purpose = "Grafana's `admin` login (#613).";
    created = "2026-12-01";
    rotated = "2026-12-01";
    rotateEvery = "180d";
    readers = ["unit:grafana.service" "user:grafana"];
  };
  grafana-secret-key = {
    purpose = "Grafana's secret_key: encrypts what it stores, hashes login tokens (#599).";
    created = "2026-12-01";
    rotated = "2026-12-01";
    rotateEvery = "365d";
    readers = ["unit:grafana.service" "user:grafana"];
  };
  nix-store-signing-key = {
    purpose = "This host's Nix store signing key; nix-daemon signs what it builds with it (#342).";
    created = "2026-12-01";
    rotated = "2026-12-01";
    rotateEvery = "365d";
    readers = ["unit:vpush.service"];
  };
}
