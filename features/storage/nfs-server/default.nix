# NFS server for fleet bulk storage (Mimir /data).
#
# Every port is pinned (#670), so the exposure allowlist in common/fleet.nix names each one
# instead of a broad ephemeral range. The clients mount NFSv4.2 (features/storage/nfs-client),
# which needs only nfsd on 2049; mountd, statd and lockd serve NFSv3 and stay up for it.
# statd and lockd sit just below the kernel's ephemeral range (32768-60999), so nothing
# else can be handed their ports.
{lib, ...}: let
  fleet = import ../../../common/fleet.nix;
  # Tailscale IPv4 of every "nfs-client" host in common/fleet.nix.
  clientHosts = map (name: "${fleet.hosts.${name}.tailscaleIp}/32") fleet.nfsClients;

  exportOptions = "rw,sync,no_subtree_check,sec=sys";

  clientExports = lib.concatMapStringsSep " " (host: "${host}(${exportOptions})") clientHosts;

  ports = {
    rpcbind = 111;
    nfsd = 2049;
    mountd = 20048;
    statd = 32765;
    lockd = 32766;
  };
in {
  services.nfs.server = {
    enable = true;
    exports = ''
      /data ${clientExports}
    '';
    mountdPort = ports.mountd;
    statdPort = ports.statd;
    lockdPort = ports.lockd;
  };

  # NFS over Tailscale only (no WAN exposure). statd and lockd are deliberately not opened:
  # the clients mount NFSv4.2, which never uses them, and the tailnet policy
  # (tailscale/policy.nix) admits only 111, 2049 and 20048 to this host. Opening them would
  # be dead configuration that also widens the policy; pinned, they are at least named.
  networking.firewall.interfaces.tailscale0.allowedTCPPorts = [ports.rpcbind ports.nfsd ports.mountd];
}
