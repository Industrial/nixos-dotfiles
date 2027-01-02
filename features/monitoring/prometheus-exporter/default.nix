# Node exporter agent for fleet-wide host monitoring (single source of truth
# for services.prometheus.exporters.node)
{
  config,
  settings ? {},
  ...
}: let
  fleet = import ../../../common/fleet.nix;
  # This host's tailnet address from common/fleet.nix (where prometheus scrapes it), or
  # loopback on a host without one.
  ip = (fleet.hosts.${settings.hostname or ""} or {}).tailscaleIp or "127.0.0.1";
in {
  imports = [../../../common/vhealth-probes.nix];

  # vhealth (features/nix/vhealth): the exporter answers with its own build info.
  # One cheap collector only: the full page (systemd collector) can take 20s+ on a loaded
  # host, probes then queue past --web.max-requests and vdeploy reads the 503s as a failed
  # deploy. node_exporter_build_info comes with any collect[] filter.
  features.nix.vhealth.probes.node-exporter = {
    type = "http";
    url = "http://${ip}:${toString config.services.prometheus.exporters.node.port}/metrics?collect[]=uname";
    bodyContains = "node_exporter_build_info";
    description = "node_exporter serves /metrics on the address prometheus scrapes";
  };

  services.prometheus.exporters.node = {
    enable = true;
    port = 9002; # Keep consistent with existing prometheus config
    # Nothing in the fleet reads logind, infiniband, xfs or zfs metrics (no dashboard or
    # rule names them), and logind is the second-slowest collector (~0.15s, a D-Bus call
    # per scrape). hwmon is on: drive and CPU temperatures (the host dashboard's panels
    # already query node_hwmon_*), which no collector kept before 2027-01-02.
    enabledCollectors = [
      "systemd"
      "tcpstat"
      "diskstats"
      "filesystem"
      "hwmon"
      "loadavg"
      "meminfo"
      "netdev"
      "processes"
      "cpu"
      "conntrack"
      "entropy"
      "filefd"
      "interrupts"
      "ksmd"
      "mdadm"
      "meminfo_numa"
      "mountstats"
      "nfs"
      "nfsd"
      "pressure"
      "rapl"
      "schedstat"
      "sockstat"
      "softnet"
      "stat"
      "time"
      "thermal_zone"
      "udp_queues"
      "uname"
      "vmstat"
    ];
    # infiniband, xfs and zfs are on by default in node_exporter, so they are turned off
    # here, not just left out above.
    disabledCollectors = [
      "bonding"
      "infiniband"
      "ipvs"
      "powersupplyclass"
      "runit"
      "supervisord"
      "tapestats"
      "wifi"
      "xfs"
      "zfs"
    ];
  };
}
