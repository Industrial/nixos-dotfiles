# Assay: alert delivery (#672). Alertmanager and ntfy on the alerting host's tailnet
# address only, Alertmanager's one receiver posting to ntfy's built-in Alertmanager
# template, no gossip listener, and restarts that outlast a late tailnet address.
let
  assay = import ../../../common/assay/default.nix;
  nixos = import ../../../common/assay/nixos.nix;
  fleet = import ../../../common/fleet.nix;
  ip = fleet.hosts.${fleet.alertingHost}.tailscaleIp;
  cfg = nixos.eval {
    modules = [./default.nix {networking.hostName = fleet.alertingHost;}];
    settings.hostname = fleet.alertingHost;
  };
  am = cfg.services.prometheus.alertmanager;
  ntfy = cfg.services.ntfy-sh;
  receiver = builtins.head am.configuration.receivers;
  hook = builtins.head receiver.webhook_configs;
in
  assay.suite "monitoring-alerting" {
    # mimir today: the first always-on monitoring host.
    alertingHostIsMimir = assay.eq fleet.alertingHost "mimir";
    alertmanagerOnTheTailnetOnly = assay.eq [am.enable am.listenAddress am.port] [true ip 9093];
    noGossipListener = assay.eq (builtins.elem "--cluster.listen-address=" am.extraFlags) true;
    oneReceiverToNtfy = assay.eq [am.configuration.route.receiver receiver.name] ["ntfy" "ntfy"];
    postsToNtfysAlertmanagerTemplate = assay.eq [hook.url hook.send_resolved] ["http://${ip}:2586/fleet-alerts?template=alertmanager" true];
    groupedByAlertAndHost = assay.eq am.configuration.route.group_by ["alertname" "host"];
    ntfyOnTheTailnetOnly = assay.eq [ntfy.enable ntfy.settings.listen-http ntfy.settings.base-url] [true "${ip}:2586" "http://${ip}:2586"];
    # The tailnet address appears after boot: keep restarting, never hit a start limit.
    restartUntilTheTailnetIsUp =
      assay.eq
      (map (u: [cfg.systemd.services.${u}.serviceConfig.Restart cfg.systemd.services.${u}.startLimitIntervalSec]) ["alertmanager" "ntfy-sh"])
      [["always" 0] ["always" 0]];
    # Nothing opened in the firewall: tailscale0 is trusted, and nothing else may reach them.
    noPortsOpened = assay.eq (nixos.openTCPPorts cfg) (nixos.openTCPPorts nixos.baseline);
    # The allowlist names both, bound to the tailnet.
    allowlisted =
      assay.eq
      (map (e: [e.port e.bind]) (builtins.filter (e: e.owner == "features/monitoring/alerting") fleet.hosts.${fleet.alertingHost}.exposure))
      [[9093 "tailnet"] [2586 "tailnet"]];
  }
