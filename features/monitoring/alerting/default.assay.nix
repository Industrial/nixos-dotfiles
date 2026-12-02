# Assay: alert delivery (#672). Alertmanager and ntfy on the alerting host's tailnet
# address only, Alertmanager's one receiver posting to ntfy's built-in Alertmanager
# template, no gossip listener, and restarts that outlast a late tailnet address.
# Access control (#759): deny-all, a write-only Alertmanager token and a read-only
# subscriber, both from sops (names only: the values are ENC[...] blobs).
let
  assay = import ../../../common/assay/default.nix;
  nixos = import ../../../common/assay/nixos.nix;
  fleet = import ../../../common/fleet.nix;
  ip = fleet.hosts.${fleet.alertingHost}.tailscaleIp;
  cfg = nixos.eval {
    # The sops feature alongside: it declares `sops.*` and the host's secrets file.
    modules = [./default.nix ../../security/sops/default.nix {networking.hostName = fleet.alertingHost;}];
    settings.hostname = fleet.alertingHost;
  };
  am = cfg.services.prometheus.alertmanager;
  ntfy = cfg.services.ntfy-sh;
  receiver = builtins.head am.configuration.receivers;
  hook = builtins.head receiver.webhook_configs;
  secretsFile = builtins.fromJSON (builtins.readFile (../../../secrets/hosts + "/${fleet.alertingHost}.json"));
  ntfySecrets = ["ntfy-alertmanager-password-hash" "ntfy-alertmanager-token" "ntfy-subscriber-password-hash"];
  envFile = cfg.sops.templates."ntfy-sh.env";
  amUnit = cfg.systemd.services.alertmanager.serviceConfig;
in
  assay.suite "monitoring-alerting" {
    # mimir today: the first always-on monitoring host.
    alertingHostIsMimir = assay.eq fleet.alertingHost "mimir";
    alertmanagerOnTheTailnetOnly = assay.eq [am.enable am.listenAddress am.port] [true ip 9093];
    noGossipListener = assay.eq (builtins.elem "--cluster.listen-address=" am.extraFlags) true;
    oneReceiverToNtfy = assay.eq [am.configuration.route.receiver receiver.name] ["ntfy" "ntfy"];
    postsToNtfysAlertmanagerTemplate = assay.eq [hook.url hook.send_resolved] ["http://${ip}:2586/fleet-alerts?template=alertmanager" true];
    # #759: nobody reads or publishes without an account.
    ntfyAuthIsOnByDefault = assay.eq cfg.features.monitoring.alerting.ntfyAuth.enable true;
    ntfyDeniesByDefault = assay.eq ntfy.settings.auth-default-access "deny-all";
    ntfyAccessIsWriteOnlyAndReadOnly =
      assay.eq ntfy.settings.auth-access ["alertmanager:fleet-alerts:wo" "subscriber:fleet-alerts:ro"];
    ntfySignupStaysOff = assay.eq (ntfy.settings.enable-signup or false) false;
    # The users and the token reach ntfy from sops, never from the store.
    ntfyUsersFromSops = assay.eq ntfy.environmentFile envFile.path;
    ntfyEnvNamesBothUsersAndTheToken =
      assay.eq
      (map (s: nixos.lib.hasInfix s envFile.content) ["NTFY_AUTH_USERS='alertmanager:" ",subscriber:" "NTFY_AUTH_TOKENS='alertmanager:"])
      [true true true];
    ntfySecretsAreRootOnly =
      assay.eq (map (s: [cfg.sops.secrets.${s}.owner cfg.sops.secrets.${s}.mode]) ntfySecrets)
      [["root" "0400"] ["root" "0400"] ["root" "0400"]];
    ntfySecretsExistInTheHostFile = assay.eq (builtins.filter (s: !(secretsFile ? ${s})) (ntfySecrets ++ ["ntfy-subscriber-password"])) [];
    # Alertmanager posts with the token as a bearer, from its systemd credential.
    alertmanagerAuthenticates = assay.eq hook.http_config.authorization {
      type = "Bearer";
      credentials_file = "/run/credentials/alertmanager.service/ntfy-token";
    };
    alertmanagerGetsTheTokenAsACredential =
      assay.eq amUnit.LoadCredential ["ntfy-token:${cfg.sops.secrets.ntfy-alertmanager-token.path}"];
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
