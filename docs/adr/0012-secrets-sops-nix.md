# ADR-0012: Secrets with sops-nix, keyed on ssh keys the fleet already has

**Status:** Accepted
**Date:** 2026-12-01
**Issue:** #340, part of the security programme #339 (section 3, "Secrets, and what waits on them")
**Relates to:** ADR-0007 (lists secrets management as a follow-up), ADR-0009 (agent microVMs,
which close the hole stated below), #445 (the Secure Boot backup uses the same recipients).
**Unblocks:** #341 (the operator password hash), #342 (store-signing keys), #354 (agent App keys).

## Context

Until now the fleet had no secrets management. Anything secret was either generated on the host
and never left it (vcache's signing key), or kept out of the configuration entirely. Three items
are waiting on a way to put a secret in the configuration without putting it in the repository or
the Nix store in plaintext.

The owner decided on 2026-11-26 to use **sops-nix only for now**: no YubiKey age plugin, and no
tool of our own yet. Further decisions, recorded on #340 on 2026-12-01:

1. **The operator's recipient is the operator's existing ssh-ed25519 key.** These are the
   `operatorKey`s in `common/fleet.nix`. sops accepts an ssh-ed25519 public key as an age
   recipient and decrypts with the matching private key (`~/.ssh/id_ed25519`). No new private key
   material is created anywhere. This is the pattern of #445's Secure Boot backup.
2. **Host recipients come from each host's ed25519 ssh host key.** This is sops-nix's default
   `sops.age.sshKeyPaths`, which it converts to an age identity at activation. The public half is
   recorded once, in `common/fleet.nix` (`hostKey`, `ageRecipient`).
3. **huginn is skipped.** It is neither a host recipient nor an operator recipient, and it has no
   secrets file. The feature evaluates there and is inert.
4. **The first secret is a canary.** The first real consumer is #341.
5. **Rollout order is muninn, then drakkar, then mimir.** Each host is a separate PR, and each is
   verified before the next.

## Decision

- **`features.security.sops`** (`features/security/sops/default.nix`) imports
  `inputs.sops-nix.nixosModules.sops` unchanged and is enabled on every host by
  `profiles/base.nix`.
  - It fixes age as the only mechanism: the ed25519 host key, and `sops.gnupg.sshKeyPaths = []`.
  - It fixes sops JSON as the file format.
  - Each host reads its own `secrets/hosts/<host>.json`.
  - With no secret declared, sops-nix adds no unit, no activation snippet, no `/etc` entry and no
    package. This was verified per host against `origin/main` before the input landed.
- **One encrypted file per host, plus one shared file**, both governed by `.sops.yaml`.
  - `.sops.yaml` is *generated* by `secrets/sops-config.nix` from `common/fleet.nix`, so the
    recipients have one source.
  - `secrets/hosts/<host>.json` is encrypted to the operator keys of the sops hosts plus that host.
  - `secrets/shared.json` is encrypted to the same operator keys plus every sops host.
- **Guards.**
  - `secrets/sops-config.assay.nix` checks that:
    - `.sops.yaml` is the generated config;
    - every file is encrypted to exactly its rule's recipients (a missing `sops updatekeys` fails);
    - every value is an `ENC[...]` blob;
    - huginn is no recipient.
  - `checks.<system>.sops-recipients` proves that each `ageRecipient` is `ssh-to-age` of the
    `hostKey`.
  - `hosts/fleet.assay.nix` pins the secrets each host declares, and that none of their paths is
    in the store.
- **The canary**, `features.security.sops.canary.enable`, decrypts the host file's `canary` key to
  `/run/secrets/canary`, owned by the operator with mode 0400.
  - Nothing reads it and nothing is restarted for it.
  - It is proven on two real host configurations by `checks.x86_64-linux.sops-vm-{perl,userborn}`:
    muninn's activation-script path and drakkar's userborn unit, both on the `/etc` overlay.
  - It is then switched on host by host.
- **Tooling.** `sops` and `ssh-to-age` are in the devenv.

## Known hole: the operator key is readable by agent sessions

The operator keys decrypt every secret in the repository, and they are passphrase-free files in
`~/.ssh`. Every agent session runs as the operator, so every agent session can read them, and with
them every secret. sops adds no new exposure, because the same key already opens ssh to every host.
But it does make the key worth more.

**This stays true until agents run in per-session microVMs (ADR-0009, #353)**, where the guest has
no ssh keys. Until then, treat a secret in `secrets/` as readable by any agent session on an
operator machine. Do not put a secret there whose disclosure to such a session would be worse than
the access that session already has.

## Consequences

- **Decryption failure at activation.** A host that cannot decrypt its secrets fails activation:
  the perl path's `setupSecrets` errors, and the systemd path's unit fails. vdeploy's health gate
  then rolls the host back. On a host's **first boot after a fresh install**, the ed25519 host key
  does not exist yet when secrets are installed, because sshd generates it later. The secrets
  appear from the second boot on. See the runbook.
- **Host key rotation means re-keying.** A new host key means a new `ageRecipient`, a regenerated
  `.sops.yaml` and `sops updatekeys` on that host's files, before the host is switched.
- **Secrets live in git history.** Rotating a secret means changing its value. Re-encrypting is not
  enough, because an old recipient can still read old commits.
- **huginn** stays safe only while no secret is declared for it. Its secrets file does not exist,
  and the canary option asserts that a file is present.

## Deferred

- **A YubiKey-held operator key** (age-plugin-yubikey or similar), so that the operator key is not a
  file an agent can read. This is the real fix for the hole above, together with ADR-0009.
- **A tool of our own** (Voltaic + id_effect) in place of sops/sops-nix. The security programme's
  decision is sops-nix for now.
- **Secrets for huginn**, if it comes back.

## Rollback

`features.security.sops.enable = lib.mkForce false;` on a host, or revert. A host's canary alone is
`features.security.sops.canary.enable = false;`.
