{settings, ...}: let
  fleet = import ../../../common/fleet.nix;
in {
  # Comprehensive Prometheus monitoring stack
  services = {
    prometheus = {
      enable = true;
      listenAddress = "0.0.0.0";
      port = 9001;

      # #351: a listening socket no allowlist entry names (common/fleet.nix `exposure`),
      # for 15 minutes. Shown in Prometheus and on the Security posture dashboard; nothing
      # delivers it yet (no Alertmanager, #672). JSON is YAML.
      rules = [
        (builtins.toJSON {
          groups = [
            {
              name = "vposture";
              rules = [
                {
                  alert = "VpostureUnlistedSocket";
                  expr = "vposture_unlisted_sockets > 0";
                  for = "15m";
                  labels.severity = "warning";
                  annotations = {
                    summary = "{{ $labels.host }}: {{ $value }} listening socket(s) not in the exposure allowlist";
                    description = "vposture_unlisted on {{ $labels.host }} names them. Close the socket, or add an entry with an owner and a reason to the host's exposure in common/fleet.nix.";
                  };
                }
              ];
            }
          ];
        })
      ];

      # Scrape configurations
      scrapeConfigs = [
        {
          job_name = "nodes";
          scrape_interval = "1s";
          # Explicit host labels so dashboards legend by fleet hostname
          # instead of raw instance addresses. Local host uses 0.0.0.0,
          # remote hosts use their hostnames, in common/fleet.nix order.
          static_configs =
            [
              {
                targets = ["0.0.0.0:9002"];
                labels = {host = settings.hostname;};
              }
            ]
            ++ map (name: {
              targets = ["${name}:9002"];
              labels = {host = name;};
            })
            fleet.order;
        }
      ];
    };
  };
}
