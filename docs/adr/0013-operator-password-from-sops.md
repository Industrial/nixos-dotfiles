# ADR-0013: The operator's password hash comes from sops

**Status:** Accepted
**Date:** 2026-12-01
**Issue:** #341, part of the security programme #339 (section 3, "Secrets, and what waits on them")
**Relates to:** ADR-0007 (decision 1: the `"test"` initial hash), ADR-0011 (sops-nix, the
secrets runbook), #349 (V-268138, `users.mutableUsers = false`, waits on this).

## Context

The operator's `initialHashedPassword` was the hash of `"test"`. It applied only when the account
was created, so installed hosts were not exposed, but every fresh install started with a known
password. sops-nix is live on muninn, drakkar and mimir (#340). The owner decided on 2026-11-26
that the operator password comes from a sops `hashedPasswordFile`, and on 2026-12-01 ("full
auto") that the agent builds everything around one owner-only step: no agent sees, generates or
handles the real password or hash.

## Decision

1. **The owner writes the secret with `bin/set-operator-password`.** It prompts twice without
   echo, hashes with yescrypt (`mkpasswd --stdin`) and stores `operator-password-hash` with
   `sops set --value-stdin`. Neither the password nor the hash touches the disk in plaintext or a
   command line, and it prints only the changed files.
2. **One shared secret, `secrets/shared.json`, by default.** The fleet has one operator who types
   one password at every console, and `shared.json` is already encrypted to exactly the enrolled
   hosts (huginn is not one). A per-host value (`--host <name>`, in `secrets/hosts/<name>.json`)
   takes precedence on that host, so a host can be split off later without a code change. The
   cost, accepted: whoever holds one host's key can read the hash all hosts use. It is a yescrypt
   hash of a password of at least 15 characters, and that host's root already has the operator's
   `NOPASSWD` sudo there.
3. **`features.security.sops.operatorPassword.enable`, per host, off everywhere.** It declares
   `sops.secrets.operator-password-hash` with `neededForUsers = true` (root-owned, under
   `/run/secrets-for-users`) and sets the operator's `hashedPasswordFile` to it. An assertion
   refuses it until the key exists in the host's file or `shared.json` (the keys of a sops JSON
   file are plaintext, so this is known at evaluation) and the host is a sops host.
4. **Under userborn the unit is ordered by name.** Upstream orders
   `sops-install-secrets-for-users` before `systemd-sysusers.service`, which `userborn.service`
   only aliases. The feature adds `before`/`wantedBy` `userborn.service` and joins
   `sysinit-reactivation.target`, as the regular unit does.
5. **The `"test"` initial hash is retired.** The users module declares no operator password. A
   fleet claim (`hosts/fleet.assay.nix`) says no account on any host declares a usable password.

## What the VM tests measured

`checks.x86_64-linux.operator-password-vm-perl` (muninn's configuration, STIG test-host set) and
`-userborn` (drakkar's), with a test-only hash:

| | perl (muninn, mimir) | userborn (drakkar) |
|---|---|---|
| Enrolled fresh install | operator gets the sops hash; console login with it; `test` refused; root locked; key SSH and `sudo -n` | the same; the for-users unit runs before userborn |
| Installed host, live switch in | the existing `/etc/shadow` hash is **kept** (mutable users) | the sops hash **replaces** it, at every activation |
| Live switch out | existing hash kept | existing hash kept |
| Host key no longer decrypts (cold boot) | setup step fails with a warning; existing hash kept; root stays locked; key SSH and sudo work | `sops-install-secrets-for-users` fails; userborn logs it and keeps the existing entry; the same way back in |
| Account created while it cannot decrypt | operator entry created locked (`!`) | no shadow entry for the operator |

Consequences:

- On perl hosts the secret matters only when the account is created (a reinstall). Changing it
  does not change an installed host's password, until V-268138 (`mutableUsers = false`) makes the
  declared hash authoritative.
- **On drakkar (userborn) the secret is authoritative.** Enabling it sets the operator's password
  to the sops value at once, and a later `passwd` is undone at the next activation. The owner
  must put the password they want on drakkar.
- A fresh install whose host key is not enrolled has no operator password (and, under userborn,
  no shadow entry); root is locked by declaration. The guard is the per-host switch plus the
  assertion, and the fresh-install procedure in `docs/runbooks/secrets.md`: enrol the new host
  key before enabling the switch there, or set the password with `nixos-enter … passwd tom`.

## Rollback

`features.security.sops.operatorPassword.enable = false` on the host: the existing `/etc/shadow`
entry is kept on both paths (measured above).
