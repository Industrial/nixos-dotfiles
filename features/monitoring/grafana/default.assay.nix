# Assay: Grafana service and its provisioning.
#
# Service claims read the evaluated NixOS config (services.grafana.*), so a value moved through
# mkMerge or an import still counts. The dashboard is JSON, i.e. the artifact itself, and is
# read and parsed as such.
let
  assay = import ../../../common/assay/default.nix;
  nixos = import ../../../common/assay/nixos.nix;
  # The sops feature is evaluated alongside: it declares `sops.*`, where this feature
  # takes Grafana's secret_key from (#599).
  evalFor = host:
    nixos.eval {
      modules = [./default.nix ../../security/sops/default.nix {networking.hostName = host;}];
      settings.hostname = host;
    };
  cfg = evalFor "mimir";
  sopsKey = cfg.sops.secrets.grafana-secret-key;
  sopsAdmin = cfg.sops.secrets.grafana-admin-password;
  # Grafana's public built-in default; a key anyone can look up encrypts nothing.
  publicDefault = "SW2YcwTIb9zpOOhoPsMm";
  # The hosts that run Grafana (mimir, and muninn as the monitoring standby), and what
  # each one's secrets file holds, as names (the values are ENC[...] blobs).
  grafanaHosts = ["mimir" "muninn"];
  secretsOf = host: builtins.fromJSON (builtins.readFile (../../../secrets/hosts + "/${host}.json"));
  inherit (cfg.services) grafana;
  inherit (grafana.provision.datasources.settings) datasources;
  ds = builtins.head datasources;
  provider = builtins.head grafana.provision.dashboards.settings.providers;
  fleet = builtins.fromJSON (builtins.readFile ./dashboards/fleet.json);
  panelTitles = map (p: p.title) fleet.panels;
  fleetTargets =
    builtins.concatMap (p: p.targets or [])
    (builtins.filter (p: p.type != "row") fleet.panels);
  # uid of the DB-assigned Prometheus datasource on mimir; provisioning
  # must NOT set a uid (Grafana aborts when rewriting an existing one).
  liveDsUid = "PBFA97CFB590B2093";

  # GH-248: the "Nix and fleet" dashboard, and the metrics its panels name.
  nixDash = builtins.fromJSON (builtins.readFile ./dashboards/nix.json);
  nixTargets = builtins.concatMap (p: p.targets or []) (builtins.filter (p: p.type != "row") nixDash.panels);
  inherit (nixos) lib;
  # Every metric name a panel uses: identifiers with an exporter's prefix.
  prefixes = ["vexporter_" "vci_" "vdeploy_" "vhealth_" "vverify_" "vcache_" "vposture_" "node_"];
  metricsIn = expr:
    builtins.filter (t: builtins.any (p: lib.hasPrefix p t) prefixes)
    (map builtins.head (builtins.filter builtins.isList (builtins.split "([a-z][a-z0-9_]*)" expr)));
  panelMetrics = lib.unique (builtins.concatMap (t: metricsIn t.expr) nixTargets);
  # #347: the Security posture dashboard.
  postureDash = builtins.fromJSON (builtins.readFile ./dashboards/posture.json);
  postureTargets = builtins.concatMap (p: p.targets or []) (builtins.filter (p: p.type != "row") postureDash.panels);
  postureMetrics = lib.unique (builtins.concatMap (t: metricsIn t.expr) postureTargets);
  # What the exporters write: their sources (node_exporter's own names are its), in
  # rust/tools or, once a tool has its own repository (#1032), in its id_<tool> input.
  tools = ["vexporter" "vci" "vdeploy" "vhealth" "vverify" "vcache" "vposture"];
  sources = builtins.concatMap (tool: let
    local = ../../../rust/tools + "/${tool}";
    dir =
      if builtins.pathExists local
      then local + "/src"
      else nixos.flakeInputs."id_${tool}".outPath + "/src";
  in
    map (f: builtins.readFile (dir + "/${f}")) (builtins.filter (lib.hasSuffix ".vlt") (builtins.attrNames (builtins.readDir dir))))
  tools;
  written = m: lib.hasPrefix "node_" m || builtins.any (s: lib.hasInfix "\"${m}" s || lib.hasInfix "${m} " s || lib.hasInfix "${m}{" s) sources;
in
  assay.suite "grafana" {
    enablesGrafana = assay.eq grafana.enable true;
    # 9000 is taken on mimir by the rootless container stack (yb-tserver UI).
    listensOn3000 = assay.eq grafana.settings.server.http_port 3000;
    listensOnAllAddresses = assay.eq grafana.settings.server.http_addr "0.0.0.0";
    domainIsHostname = assay.eq grafana.settings.server.domain "mimir";
    # Reachability is the tailnet's job: the feature opens no firewall ports itself.
    noTCPPortsOpened = assay.eq (nixos.openTCPPorts cfg) (nixos.openTCPPorts nixos.baseline);

    analyticsReportingOff = assay.eq grafana.settings.analytics.reporting_enabled false;
    feedbackLinksOff = assay.eq grafana.settings.analytics.feedback_links_enabled false;
    gravatarOff = assay.eq grafana.settings.security.disable_gravatar true;

    # #599: secret_key is not the public default but a reference to the sops secret, which
    # only the grafana user reads and which restarts Grafana when it changes.
    secretKeyIsNotTheDefault =
      assay.eq (grafana.settings.security.secret_key == publicDefault) false;
    secretKeyReferencesTheSopsSecret =
      assay.eq grafana.settings.security.secret_key "$__file{/run/secrets/grafana-secret-key}";
    sopsSecretKeyIsGrafanas = assay.eq [sopsKey.path sopsKey.owner sopsKey.mode sopsKey.restartUnits] ["/run/secrets/grafana-secret-key" "grafana" "0400" ["grafana.service"]];
    sopsSecretKeyComesFromTheHostFile = assay.eq sopsKey.sopsFile ../../../secrets/hosts/mimir.json;
    everyGrafanaHostHoldsTheKey =
      assay.eq (builtins.filter (h: !((secretsOf h) ? grafana-secret-key)) grafanaHosts) [];

    # #613: the admin password is not Grafana's default but the sops secret, which only the
    # grafana user reads. It applies on a fresh database, so nothing restarts for it.
    adminPasswordReferencesTheSopsSecret =
      assay.eq grafana.settings.security.admin_password "$__file{/run/secrets/grafana-admin-password}";
    sopsAdminPasswordIsGrafanas = assay.eq [sopsAdmin.path sopsAdmin.owner sopsAdmin.mode sopsAdmin.restartUnits] ["/run/secrets/grafana-admin-password" "grafana" "0400" []];
    sopsAdminPasswordComesFromTheHostFile = assay.eq sopsAdmin.sopsFile ../../../secrets/hosts/mimir.json;
    everyGrafanaHostHoldsTheAdminPassword =
      assay.eq (builtins.filter (h: !((secretsOf h) ? grafana-admin-password)) grafanaHosts) [];

    # Exactly one datasource: the local Prometheus (features/monitoring/prometheus, port 9001).
    singlePrometheusDatasource = assay.eq (map (d: d.type) datasources) ["prometheus"];
    datasourcePointsAtPrometheusPort = assay.eq ds.url "http://0.0.0.0:9001";
    datasourceIsDefault = assay.eq ds.isDefault true;
    datasourceUidNotPinned = assay.eq (ds.uid or null) null;

    # A provider path must be a DIRECTORY; a single-file path never provisioned anything.
    dashboardProviderReadsDirectory = assay.eq provider.options.path ./dashboards;
    dashboardProviderIsFileType = assay.eq provider.options.type "file";

    fleetDashboardValidJson = assay.eq fleet.title "Fleet Overview";
    fleetDashboardHasFixedUid = assay.eq fleet.uid "fleet-overview";
    fleetDashboardRefreshes = assay.eq fleet.refresh "10s";
    fleetQueriesUseLiveDatasourceUid =
      assay.eq (builtins.all (t: t.datasource.uid == liveDsUid) fleetTargets) true;
    fleetCoversEssentials =
      assay.eq
      (builtins.all
        (t: builtins.elem t panelTitles)
        ["Hosts up" "Load average (1m)" "Memory used" "CPU busy" "Root filesystem used" "Network in" "Network out"])
      true;
    legendsByHostLabel =
      assay.eq
      (builtins.all (t: t.legendFormat == "{{host}}" || t.legendFormat == "{{host}} {{device}}") fleetTargets)
      true;

    # GH-248: the "Nix and fleet" dashboard is provisioned from the same directory, has
    # panels, uses the live datasource, and names only metrics some exporter writes, so a typo
    # cannot ship as an empty panel.
    nixDashboardProvisioned = assay.eq [(builtins.pathExists (provider.options.path + "/nix.json")) nixDash.uid] [true "nix-and-fleet"];
    nixDashboardHasPanels = assay.eq ((builtins.length nixTargets) >= 15) true;
    nixDashboardUsesTheLiveDatasource = assay.eq (lib.unique (map (t: t.datasource.uid) nixTargets)) [liveDsUid];
    nixDashboardMetricsExist = assay.eq (builtins.filter (m: !(written m)) panelMetrics) [];
    postureDashboardProvisioned = assay.eq [(builtins.pathExists (provider.options.path + "/posture.json")) postureDash.uid] [true "security-posture"];
    postureDashboardUsesTheLiveDatasource = assay.eq (lib.unique (map (t: t.datasource.uid) postureTargets)) [liveDsUid];
    postureDashboardMetricsExist = assay.eq (builtins.filter (m: !(written m)) postureMetrics) [];
    postureDashboardShowsTheGauges = assay.eq (builtins.all (m: builtins.elem m postureMetrics) ["vposture_checks_passed" "vposture_unlisted_sockets" "vposture_unlisted" "vposture_check"]) true;
    nixDashboardNamesVexporter = assay.eq (builtins.elem "vexporter_deploy_lag_seconds" panelMetrics) true;
    nixDashboardNamesVcache = assay.eq (builtins.all (m: builtins.elem m panelMetrics) ["vcache_narinfo_requests_total" "vcache_nar_bytes_served_total"]) true;
    # The check bites: a name no exporter writes is caught.
    aTypoIsCaught = assay.eq [(written "vexporter_deploy_lag_secnds") (written "vci_build_seconds")] [false true];
  }
