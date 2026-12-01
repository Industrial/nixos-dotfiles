# Nix remote build (fleet)

**Mimir** offloads builds to drakkar over SSH (Tailscale), using the same operator keys
as deploy-rs. It is the only build client.

## Config

| Host | Module | Role |
|------|--------|------|
| mimir | `features/fleet/nix-remote-builder-client.nix` | client: `nix.distributedBuilds = true` |
| drakkar, huginn, muninn | `features/fleet/nix-remote-builder-server.nix` | builder: advertises `nixos-test benchmark big-parallel kvm` |

The client's `nix.buildMachines` is `fleet.builders` from `common/fleet.nix`:

| Builder | maxJobs | speedFactor | Features |
|---------|---------|-------------|----------|
| drakkar | 8 | 2 | `big-parallel kvm nixos-test` |

huginn and muninn carry a `builder` block and run the builder server, but clients leave
them out: huginn is `online = false` (out of reach) and muninn is `intermittent = true`
(a laptop on WiFi that is deployed but not always on). Both facts feed
`fleet.servesClients`, which `fleet.builders` and `fleet.binaryCaches` filter on.

Nix does **not** skip an unreachable builder quickly: its build hook can pick a dead
builder and wait out the TCP connect timeout for each derivation. Measured on mimir on
2026-11-22 (GH-252): 28 remote builds of about 15 s in total took 36.7 min while huginn
and muninn were listed but powered off. So a host that is not always on is never a
builder for clients, and every listed builder gets `ConnectTimeout 5` in the system
`ssh_config` as a second guard. Making muninn a builder again is a choice for the
owner, not a side effect of it being online.

`builders-use-substitutes = true` lets builders fetch from the binary cache themselves
instead of receiving every dependency from mimir.

Requirements (already satisfied by fleet setup):

- `tom` in `trusted-users` on the builders (`features/nixos/users`)
- Operator SSH keys in `features/fleet/operator-ssh.nix`
- `IdentitiesOnly` + `~/.ssh/id_ed25519` for fleet hosts

## Verify from mimir

```bash
nix show-config | rg 'builders|distributed'
cat /etc/nix/machines
# ssh://tom@drakkar x86_64-linux /home/tom/.ssh/id_ed25519 8 2 big-parallel,kvm,nixos-test - -

nix build nixpkgs#hello --print-build-logs
# build may run on a builder when the local machine is busy or max-jobs is exceeded
```

Force remote building for one shot:

```bash
nix build .#somePackage --max-jobs 0
```

## Drakkar storage

See `hosts/drakkar/DATA.md`: active work under `/data/cache/`, archives copied to mimir's
`/data/archive/`.
