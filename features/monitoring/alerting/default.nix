# Alert delivery (#672): Alertmanager and a self-hosted ntfy server on the fleet's alerting
# host (common/fleet.nix `alertingHost`: the first always-on monitoring host, mimir).
#
#   Prometheus (every monitoring host; features/monitoring/prometheus)
#     -> Alertmanager  <tailnet ip>:9093   groups by alertname and host, resends every 12h,
#                                          sends the resolve
#     -> ntfy          <tailnet ip>:2586   topic `fleet-alerts`, rendered by ntfy's built-in
#                                          `alertmanager` template (title, body, priority)
#     -> subscribers   the ntfy app (Android, or the web app at http://<tailnet ip>:2586)
#                      subscribed to `fleet-alerts` on this server
#
# Why ntfy: self-hosted, a single static binary in nixpkgs with a NixOS module, it renders
# Alertmanager's webhook with no bridge, and the phone app keeps its own connection to a
# self-hosted server (no Firebase, no third party) over the tailnet. Mail would need an MTA
# and a mailbox the fleet does not run; Matrix a homeserver. The one human step is a
# subscription on a device in the tailnet.
#
# Both listen on the tailnet address only. Binding it fails until tailscaled has it, so both
# restart every 5s without a start limit, as vcache does. Alertmanager's gossip listener is
# switched off (one instance; it would otherwise bind 0.0.0.0:9094). ntfy keeps the default
# access (anyone who reaches it reads and publishes): the tailnet is the boundary, and the
# tailnet policy (tailscale/policy.nix) admits only fleet hosts. Tokens are a follow-up.
#
# Rollback: drop `features.monitoring.alerting.enable` from the alerting host. Prometheus
# keeps evaluating the rules and shows them; nothing is delivered.
#
# Probe (no root, any fleet host):
#   curl -sf http://<alerting ip>:9093/-/ready
#   curl -sf "http://<alerting ip>:2586/fleet-alerts/json?poll=1&since=1h"
{
  config,
  lib,
  ...
}: let
  fleet = import ../../../common/fleet.nix;
  inherit (config.networking) hostName;
  ip = fleet.hosts.${hostName}.tailscaleIp or null;
  topic = "fleet-alerts";
  ntfyBase = "http://${toString ip}:${toString fleet.ntfyPort}";
  # Keep restarting until the tailnet address exists (boot), never give up.
  untilTheTailnetIsUp = {
    startLimitIntervalSec = 0;
    serviceConfig = {
      Restart = "always";
      RestartSec = "5s";
    };
  };
in {
  assertions = [
    {
      assertion = fleet.alertingHost == hostName;
      message = "features.monitoring.alerting: the alerting host is common/fleet.nix `alertingHost` (${toString fleet.alertingHost}), not ${hostName}.";
    }
  ];

  services.prometheus.alertmanager = {
    enable = true;
    listenAddress = toString ip;
    port = fleet.alertmanagerPort;
    webExternalUrl = "http://${toString ip}:${toString fleet.alertmanagerPort}";
    # One instance: no gossip listener.
    extraFlags = ["--cluster.listen-address="];
    configuration = {
      route = {
        receiver = "ntfy";
        group_by = ["alertname" "host"];
        group_wait = "30s";
        group_interval = "5m";
        repeat_interval = "12h";
      };
      receivers = [
        {
          name = "ntfy";
          webhook_configs = [
            {
              url = "${ntfyBase}/${topic}?template=alertmanager";
              send_resolved = true;
            }
          ];
        }
      ];
    };
  };

  services.ntfy-sh = {
    enable = true;
    settings = {
      base-url = ntfyBase;
      listen-http = "${toString ip}:${toString fleet.ntfyPort}";
      # Alerts kept for a day, so a device that was off catches up.
      cache-duration = "24h";
    };
  };

  systemd.services.alertmanager = untilTheTailnetIsUp;
  systemd.services.ntfy-sh = untilTheTailnetIsUp;
}
