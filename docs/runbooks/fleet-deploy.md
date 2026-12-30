# Fleet deploy runbook

Operator push-deploy for Drakkar, Huginn, Mimir, and Muninn using **deploy-rs** on the **root flake**.

> **Push before you deploy.** vdeploy (comin on huginn, ADR-0002) converges every
> host to `origin/main` (see "Who deploys which host" below), so activating an
> uncommitted or unpushed tree gets reverted within minutes. Commit and push first.

## Prerequisites

1. Root flake checked out at `~/.dotfiles` (or `$DOTFILES_ROOT`).
2. Operator SSH key on target (`tom@<host>`), tested over **Tailscale**.
3. SSH as `tom` (`sshUser`); activate as `root` (`user`) via **passwordless sudo** (`interactiveSudo = false`; NOPASSWD in `features/fleet/operator-ssh.nix`).
4. **Operator pubkeys** in `features/fleet/operator-ssh.nix` — one Ed25519 slot per host (all four enrolled; muninn 2026-10-26).
5. Client SSH uses `IdentitiesOnly` for `drakkar huginn mimir muninn` (system `/etc/ssh/ssh_config`).

## Local validation

```bash
cd ~/.dotfiles
nix flake check
bin/fleet check huginn    # includes --dry-activate when SSH works
```

## Deploy one host

```bash
bin/fleet deploy huginn --dry-activate   # always first on a new generation
bin/fleet deploy huginn
```

Deploy all nodes (continues if one host fails; non-zero exit if any failed):

```bash
bin/fleet deploy all
```

Underlying CLI: `nix run github:serokell/deploy-rs -- .#<host>`.

## Runtime rollback: `fleet rollback` (#256)

The rollback of a vdeploy host (drakkar, mimir, muninn) that needs neither deploy-rs nor
vdeploy:

```bash
bin/fleet rollback <host>          # the newest generation that is neither running nor marked bad
bin/fleet rollback <host> <N>      # /nix/var/nix/profiles/system-<N>-link
```

Over ssh as the operator, the host runs `vswitch switch --toplevel <generation>`: vdeploy's
apply transaction linked into vswitch, health-checked by vhealth, in the `vdeploy-apply`
unit, elevated by the operator's sudo. Then the generation it left is **marked bad** in
vdeploy's ledger (`/var/lib/vdeploy/bad/<store name>`). That is the decision on what
happens next: a running vdeploy refuses main's head at its next poll ("marked bad; waiting
for a newer commit") instead of switching straight back, and deploys the next commit whose
generation differs as usual. So: roll back, then fix or revert on main. A generation asked
for by number is the operator's choice: its own mark is removed first.

If vdeploy itself is broken (crash-looping), keep it down before rolling back: a switch
starts `vdeploy.service` again, and a unit that fails then makes `switch-to-configuration`
exit 4, which the apply treats as a failed switch. A runtime drop-in does it, and goes at
the next boot or `rm`:

```bash
sudo systemctl stop vdeploy.service
sudo mkdir -p /run/systemd/system/vdeploy.service.d
printf '[Unit]\nConditionPathExists=/vdeploy-is-down\n' | sudo tee /run/systemd/system/vdeploy.service.d/down.conf
sudo systemctl daemon-reload
```

Tested by `nix build .#checks.x86_64-linux.vdeploy-fleet-rollback-vm`: STIG base-safe host,
vdeploy stopped and its binary replaced by `false`, the operator (non-root) rolls back.

## Rollback — MANUAL ONLY on this fleet

**There is no automatic rollback.** `flake.nix` sets both `magicRollback = false`
and `autoRollback = false` (the dbus monitor times out when systemd/journald
restart mid-switch). A failed activation stays applied until you revert it by
hand, so `--dry-activate` first and keep console access for anything that could
cut SSH.

Manual rollback on host:

```bash
sudo nixos-rebuild switch --rollback
# or pick a generation:
sudo vgen list            # every system profile: system, and comin's under system-profiles/
sudo /nix/var/nix/profiles/system-profiles/comin-<N>-link/bin/switch-to-configuration switch
# (or /nix/var/nix/profiles/system-<N>-link/... for a nixos-rebuild/deploy-rs generation)
```

Re-enabling `magicRollback` is tracked as follow-up in
`docs/principles/fleet-deploy.md`; until then treat every deploy as
non-self-healing.

## Emergency local rebuild

When SSH is broken:

```bash
cd ~/.dotfiles
sudo nixos-rebuild switch --flake ".#$(hostname)"
```

Or legacy path via host shim (same root eval; the shims are slated for removal):

```bash
cd ~/.dotfiles/hosts/$(hostname)
sudo nixos-rebuild switch --flake ".#$(hostname)"
```

## Network path

**Default:** Tailscale mesh (`services.tailscale.enable = true`). Public firewall stays closed.

## Who deploys which host

| Host | Reachability (`common/fleet.nix`) | Deployed by |
|---|---|---|
| drakkar | always on | vdeploy (`vdeploy` role, GH-160) |
| mimir | always on | vdeploy |
| muninn | `intermittent`: tailnet over WiFi, a laptop that is not always on | vdeploy since 2026-11-29 (#437/#470): polls main, switches with `test`, runs vhealth, keeps or rolls back. Rollback deployer: `bin/fleet deploy muninn --legacy` |
| huginn | `online = false`: out of reach, untouched | comin (below) |

muninn is the STIG test host (ADR-0008). Every merge to main that changes its toplevel
reaches it within minutes while it is up, and a powered-off muninn catches up when it
next boots. It is never a remote builder or cache for clients
([nix-remote-build](nix-remote-build.md)).

## Comin (pull convergence)

comin now runs only where vdeploy does not, which is huginn (`features/fleet/comin.nix`,
ADR-0002). It polls `origin/main` every 300s and runs `switch`, so an offline host
self-heals on next boot without an operator.

```bash
ssh <host> systemctl status comin.service
ssh <host> journalctl -u comin.service -n 50
curl -s http://<host>:4243/metrics | grep '^comin_'   # over tailscale0
```

Key metrics: `comin_last_deployment_failed`, `comin_last_build_failed`,
`comin_last_eval_failed`, `comin_need_to_reboot`.

**Operating rules**

| Situation | Do this |
|---|---|
| Normal change | commit → push → `bin/fleet deploy <host>` (comin's next poll is then a no-op) |
| Experiment on one host | push to `testing-<hostname>`; comin applies it with `test`, so a reboot discards it |
| Hands-on intervention | `sudo systemctl stop comin.service` first, or it will revert you within 300s |
| Host was offline | one manual `bin/fleet deploy <host>` installs comin; convergence is automatic from then on |

## Related docs

- ADRs: `docs/adr/0001-fleet-deploy-rs.md`, `docs/adr/0002-comin-pull-convergence.md`
- Principle: `docs/principles/fleet-deploy.md`
- Maestro mission: `pln-mt0fxitc-f74sm9`
- Remote builds: `docs/runbooks/nix-remote-build.md`
