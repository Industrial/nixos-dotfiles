# ADR-0015: Secret lifecycle over sops-nix (vsecrets); sops-nix stays the delivery mechanism

**Status:** Accepted
**Date:** 2026-12-02
**Issue:** #368, part of Voltaic layer C (#362) and the security programme (#339)
**Relates to:** ADR-0012 (sops-nix), ADR-0013 (operator password), ADR-0014 (vattest),
#672 and #759 (alert delivery to ntfy).

## Context

sops-nix delivers the fleet's secrets (ADR-0012). It says nothing about which secrets are old,
which are due for rotation, which keys nobody accounted for, or which units and users can read a
secret once it is decrypted on a host. The decision on #339/#340 stands: sops-nix only, no tool
of our own in its place. This ADR records what goes around it.

## Decision

1. **sops-nix stays the delivery mechanism, unchanged.** vsecrets never decrypts: it holds no
   key, reads no age identity or host key, and never opens `/run/secrets` (its unit cannot reach
   it). It reads the sops files as JSON, for their key names and `sops` metadata only.
2. **Every secret has a declared lifecycle, in Nix, next to its sops file.**
   `secrets/hosts/<host>.lifecycle.nix` and `secrets/shared.lifecycle.nix` map every key to
   `purpose`, `created`, `rotated` (YYYY-MM-DD), `rotateEvery` and/or `expires`, and `readers`.
   `secrets/lifecycle.assay.nix`, which CI runs, refuses a key with no entry, an entry whose key
   is gone, a malformed date, a rotation before the creation, and an entry with neither an
   interval nor an expiry. The first declarations take `created` and `rotated` from each key's
   first commit: nothing had been rotated yet.
3. **Who can read is derived, then checked against the declaration.** Each host's build
   evaluates a manifest (`features/security/vsecrets`): every `sops.secrets` and `sops.templates`
   entry with owner, group, mode and path; every systemd service's `User`, `Group`,
   `SupplementaryGroups`, `DynamicUser`, `LoadCredential` and `EnvironmentFile`; every user's
   groups. A secret's readers are the owner, the group and its members, `other`, and the units
   that run as them or are handed the file (or a template rendered from it) by systemd. root, and
   every unit running as root, is implied and not listed. `vsecrets audit` runs in the host's
   build (`system.checks`), so a mismatch fails the build before it can deploy.
4. **Due dates alert through the existing path.** The `vsecrets` service reruns the audit hourly
   on its id_effect Schedule and writes node_exporter textfile metrics. Prometheus raises
   `SecretRotationDue` (30 days ahead), `SecretRotationOverdue`, `SecretAccessMismatch` and
   `SecretLifecycleUndeclared`. Alertmanager delivers them to ntfy `fleet-alerts`. A secret in
   `shared.json` is reported by every host that decrypts it, so the rotation alerts aggregate by
   file and secret.
5. **Voltaic + id_effect.** `rust/tools/vsecrets` is a standalone crate (Voltaic `=0.3.0`,
   id_effect `=0.13.0`) with a pure core (manifest, dates, readers, audit, reports) and one
   effectful edge (`app`).
6. **Intervals.** Signing keys, Grafana's secret_key, the operator's password hash and the
   canaries rotate yearly (365d). Interactive credentials rotate every 180d: Grafana's admin
   password and ntfy's subscriber password and Alertmanager token. These are the starting
   values and can be changed in the lifecycle files.

## Consequences

- A new secret needs a lifecycle entry, or CI fails. A secret wired so that someone not declared
  can read it fails the host's build.
- Rotation becomes visible: edit the value, set `rotated`, merge (docs/runbooks/secrets.md).
- `rotated` is declared, not observed. sops re-encrypts every value whenever a file is written,
  so the ciphertext cannot show when one value changed. The declaration is the record, and a
  forgotten `rotated` shows up as a rotation that falls due again.
- Readers that use a secret through a configuration file read as root (nix-daemon's
  `secret-key-files`) are covered by "root" and are not listed.

## Rollback

`features.security.vsecrets.enable = lib.mkForce false;` on a host removes the service, the
manifest and the build-time audit there. The CI check on the declarations is independent and
stays.
