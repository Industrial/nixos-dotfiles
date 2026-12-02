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
# switched off (one instance; it would otherwise bind 0.0.0.0:9094).
#
# Access control (#759): ntfy denies everything by default (`auth-default-access: deny-all`).
# Two users, provisioned declaratively at every start from sops (secrets/hosts/<host>.json):
#   alertmanager  write-only on `fleet-alerts`. Alertmanager authenticates with a bearer token
#                 (`ntfy-alertmanager-token`), handed to it as a systemd credential (it runs
#                 as a DynamicUser). The user's password is random and was never kept: only
#                 its hash (`ntfy-alertmanager-password-hash`) exists.
#   subscriber    read-only on `fleet-alerts`, for the owner's devices (the ntfy app or the
#                 web app). Its password is `ntfy-subscriber-password`, which the owner reads
#                 with `sops decrypt --extract '["ntfy-subscriber-password"]' secrets/hosts/mimir.json`;
#                 ntfy gets only its bcrypt hash (`ntfy-subscriber-password-hash`).
# The hashes and the token reach ntfy through an EnvironmentFile rendered by sops-nix
# (NTFY_AUTH_USERS, NTFY_AUTH_TOKENS); the access list is public and stays in Nix. Users and
# tokens removed here are deleted from ntfy's user.db at the next start.
#
# Rollback: drop `features.monitoring.alerting.enable` from the alerting host. Prometheus
# keeps evaluating the rules and shows them; nothing is delivered.
#
# Probe (no root, any fleet host):
#   curl -sf http://<alerting ip>:9093/-/ready
#   curl -s -o /dev/null -w '%{http_code}' "http://<alerting ip>:2586/fleet-alerts/json?poll=1"   # 403
#   curl -sf -u subscriber:<password> "http://<alerting ip>:2586/fleet-alerts/json?poll=1&since=1h"
{
  config,
  lib,
  options,
  ...
}: let
  fleet = import ../../../common/fleet.nix;
  inherit (config.networking) hostName;
  cfg = config.features.monitoring.alerting;
  ip = fleet.hosts.${hostName}.tailscaleIp or null;
  topic = "fleet-alerts";
  amTokenCredential = "ntfy-token";
  ntfyBase = "http://${toString ip}:${toString fleet.ntfyPort}";
  # Keep restarting until the tailnet address exists (boot), never give up.
  untilTheTailnetIsUp = {
    startLimitIntervalSec = 0;
    serviceConfig = {
      Restart = "always";
      RestartSec = "5s";
    };
  };
  # sops-nix's options exist where features/security/sops is imported (every host). A
  # definition under `sops` must not even be written where they do not.
  haveSops = options ? sops;
in {
  options.features.monitoring.alerting.ntfyAuth.enable = lib.mkOption {
    type = lib.types.bool;
    default = true;
    description = ''
      ntfy's access control (#759): deny-all, a write-only token for Alertmanager and a
      read-only subscriber, from sops. Needs features/security/sops. Off only in VM tests
      that have no host key to decrypt with; never on a host.'';
  };

  config = lib.mkMerge [
    {
      assertions = [
        {
          assertion = fleet.alertingHost == hostName;
          message = "features.monitoring.alerting: the alerting host is common/fleet.nix `alertingHost` (${toString fleet.alertingHost}), not ${hostName}.";
        }
        {
          assertion = !cfg.ntfyAuth.enable || haveSops;
          message = "features.monitoring.alerting.ntfyAuth needs features/security/sops (its credentials come from sops).";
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
                ({
                    url = "${ntfyBase}/${topic}?template=alertmanager";
                    send_resolved = true;
                  }
                  // lib.optionalAttrs cfg.ntfyAuth.enable {
                    # The publish-only token (#759), from the unit's credentials directory.
                    http_config.authorization = {
                      type = "Bearer";
                      credentials_file = "/run/credentials/alertmanager.service/${amTokenCredential}";
                    };
                  })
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

    (lib.optionalAttrs haveSops (lib.mkIf cfg.ntfyAuth.enable {
      services.ntfy-sh = {
        settings = {
          # #759: nobody reads or publishes without an account. The users and the token
          # come from the environment file below; who may do what is public and declared here.
          auth-default-access = "deny-all";
          auth-access = [
            "alertmanager:${topic}:wo"
            "subscriber:${topic}:ro"
          ];
          # The web app's login form; sign-up stays off (ntfy's default).
          enable-login = true;
        };
        environmentFile = config.sops.templates."ntfy-sh.env".path;
      };

      # The credentials, from the host's sops file (root, 0400). systemd reads them as root
      # before ntfy and Alertmanager drop to their dynamic users.
      sops.secrets = let
        rootOnly = restartUnits: {
          owner = "root";
          mode = "0400";
          inherit restartUnits;
        };
      in {
        ntfy-alertmanager-password-hash = rootOnly ["ntfy-sh.service"];
        ntfy-alertmanager-token = rootOnly ["ntfy-sh.service" "alertmanager.service"];
        ntfy-subscriber-password-hash = rootOnly ["ntfy-sh.service"];
      };
      # Single quotes: systemd takes the bcrypt hashes' `$` literally.
      sops.templates."ntfy-sh.env" = {
        content = ''
          NTFY_AUTH_USERS='alertmanager:${config.sops.placeholder.ntfy-alertmanager-password-hash}:user,subscriber:${config.sops.placeholder.ntfy-subscriber-password-hash}:user'
          NTFY_AUTH_TOKENS='alertmanager:${config.sops.placeholder.ntfy-alertmanager-token}:Alertmanager'
        '';
        restartUnits = ["ntfy-sh.service"];
      };

      systemd.services.alertmanager.serviceConfig.LoadCredential = ["${amTokenCredential}:${config.sops.secrets.ntfy-alertmanager-token.path}"];
    }))
  ];
}
