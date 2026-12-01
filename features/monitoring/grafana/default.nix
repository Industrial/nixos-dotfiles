# Grafana, with the Prometheus datasource and the dashboards provisioned from Nix.
#
# secret_key (#599): Grafana encrypts the secrets it stores in its database with it, and
# hashes login tokens with it. It comes from sops, never from Grafana's public built-in
# default: `grafana-secret-key` in secrets/hosts/<host>.json, decrypted to
# /run/secrets/grafana-secret-key (grafana, 0400) and read by Grafana through `$__file{}`.
# A host that runs Grafana therefore needs that key in its secrets file. Rotating it
# re-encrypts nothing here: the one datasource is provisioned with no secure fields, and
# there are no contact points or service accounts. Existing login sessions end.
#
# admin_password (#613): likewise from sops, `grafana-admin-password` in the host file, read
# through `$__file{}`, so the `admin` login never takes Grafana's built-in default. Grafana
# applies it only when it creates the admin user, i.e. on a fresh database. An existing
# database keeps its password: change it through the HTTP API (`PUT /api/user/password`) to
# the value in the host file. No restartUnits: an existing database ignores a new value.
{
  config,
  settings,
  ...
}: {
  sops.secrets.grafana-secret-key = {
    owner = "grafana";
    mode = "0400";
    restartUnits = ["grafana.service"];
  };
  sops.secrets.grafana-admin-password = {
    owner = "grafana";
    mode = "0400";
  };

  services = {
    grafana = {
      enable = true;
      settings = {
        analytics = {
          feedback_links_enabled = false;
          reporting_enabled = false;
        };
        security = {
          admin_password = "$__file{${config.sops.secrets.grafana-admin-password.path}}";
          disable_gravatar = true;
          secret_key = "$__file{${config.sops.secrets.grafana-secret-key.path}}";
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
