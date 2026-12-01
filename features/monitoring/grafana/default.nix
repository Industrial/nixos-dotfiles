# Grafana, with the Prometheus datasource and the dashboards provisioned from Nix.
#
# secret_key (#599): Grafana encrypts the secrets it stores in its database with it, and
# hashes login tokens with it. The literal below is Grafana's own public default, so on a
# host that turns on `sopsSecretKey` the key comes from sops instead: `grafana-secret-key`
# in secrets/hosts/<host>.json, decrypted to /run/secrets/grafana-secret-key (grafana,
# 0400) and read by Grafana through `$__file{}`. Rotating it re-encrypts nothing here: the
# one datasource is provisioned with no secure fields, and there are no contact points or
# service accounts. Existing login sessions end.
{
  config,
  lib,
  settings,
  ...
}: let
  cfg = config.features.monitoring.grafana;
in {
  options.features.monitoring.grafana.sopsSecretKey.enable = lib.mkEnableOption ''
    Grafana's secret_key from sops: `grafana-secret-key` in this host's secrets file,
    instead of Grafana's public default'';

  config.sops.secrets.grafana-secret-key = lib.mkIf cfg.sopsSecretKey.enable {
    owner = "grafana";
    mode = "0400";
    restartUnits = ["grafana.service"];
  };

  config.services = {
    grafana = {
      enable = true;
      settings = {
        analytics = {
          feedback_links_enabled = false;
          reporting_enabled = false;
        };
        security = {
          disable_gravatar = true;
          secret_key =
            if cfg.sopsSecretKey.enable
            then "$__file{${config.sops.secrets.grafana-secret-key.path}}"
            else "SW2YcwTIb9zpOOhoPsMm";
        };
        server = {
          domain = settings.hostname;
          enforce_domain = false;
          http_addr = "0.0.0.0";
          # 9000 is taken on mimir by the rootless container stack (yb-tserver UI).
          http_port = 3000;
        };
      };

      # NOTE: deliberately NO uid pin on the datasource. This Grafana
      # version's provisioner aborts startup ("data source not found")
      # if provisioning tries to change the uid of an existing datasource.
      # Dashboards reference the DB-assigned uid of the first datasource:
      # PBFA97CFB590B2093 (stable since db creation).
      provision = {
        datasources = {
          settings = {
            datasources = [
              {
                name = "Prometheus";
                type = "prometheus";
                access = "proxy";
                url = "http://0.0.0.0:9001";
                isDefault = true;
              }
            ];
          };
        };
        dashboards = {
          settings = {
            providers = [
              {
                options.name = "default";
                options.type = "file";
                # A provider path must be a DIRECTORY; the previous
                # single-file path never provisioned anything.
                options.path = ./dashboards;
              }
            ];
          };
        };
      };
    };
  };
}
