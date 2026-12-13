# Muninn storage layout

Declared in [`disko.nix`](./disko.nix) and `features/storage/nfs-client`. One NVMe,
no bulk disk, no swap.

| Path | Device | Role |
| --- | --- | --- |
| `/boot` | `/dev/nvme0n1`, 512M ESP | bootloader |
| `/` `/nix` `/home` `/var` | `/dev/nvme0n1`, LUKS `cryptroot` → btrfs subvolumes `@root` `@nix` `@home` `@var` | OS, store, home |
| `/mnt/mimir` | NFS4 `mimir:/data`, `x-systemd.automount,nofail` | mimir's bulk storage, mounted on first access |

`/var` holds the standby monitoring state: Prometheus and Grafana run here as well as on
mimir (`features/monitoring/prometheus`, `features/monitoring/grafana`).

## Conventions

- **Active work** → `~` on the NVMe.
- **Anything to keep** → mimir's `/data/archive/`.

## Shared storage

Muninn carries the `nfs-client` role in `common/fleet.nix`, so `features/storage/nfs-client`
mounts mimir's `/data` here and mimir's export list (`clientHosts` in
`features/storage/nfs-server`) and the tailnet policy (`tailscale/policy.nix`) both include
muninn's tailnet address. The mount is `nofail` and automounted: an unreachable mimir shows up
as an empty or failing `/mnt/mimir`, not a boot failure.
