# Assay: Prometheus and its fleet scrape config.
#
# Claims read the evaluated services.prometheus.scrapeConfigs, not the module text, so they
# hold however the host list is produced (inline, or from common/fleet.nix) and fail only if
# the scrape config the server actually gets changes.
let
  assay = import ../../../common/assay/default.nix;
  nixos = import ../../../common/assay/nixos.nix;
  cfg = nixos.eval {
    modules = [./default.nix];
    settings.hostname = "test-host";
  };
  prom = cfg.services.prometheus;
  jobs = prom.scrapeConfigs;
  nodes = builtins.head jobs;
in
  assay.suite "prometheus" {
    enablesPrometheus = assay.eq prom.enable true;
    # Grafana's datasource (features/monitoring/grafana) points at this port.
    listensOn9001 = assay.eq prom.port 9001;
    listensOnAllAddresses = assay.eq prom.listenAddress "0.0.0.0";
    noTCPPortsOpened = assay.eq (nixos.openTCPPorts cfg) (nixos.openTCPPorts nixos.baseline);

    onlyTheNodesJob = assay.eq (map (j: j.job_name) jobs) ["nodes"];
    # #351: the unlisted-socket alert, on vposture's gauge, for 15 minutes.
    unlistedSocketAlert = let
      rule = builtins.head (builtins.head (builtins.fromJSON (builtins.head prom.rules)).groups).rules;
    in
      assay.eq [rule.alert rule.expr rule.for] ["VpostureUnlistedSocket" "vposture_unlisted_sockets > 0" "15m"];
    # #376: vdeploy's build-provenance failures (any mode) and refusals (enforce) alert.
    vattestAlerts = let
      group = builtins.elemAt (builtins.fromJSON (builtins.head prom.rules)).groups 1;
    in
      assay.eq (map (r: [r.alert r.expr r.labels.severity]) group.rules) [
        ["VdeployAttestationFailed" "increase(vdeploy_attest_failures_total[1h]) > 0" "warning"]
        ["VdeployAttestationRefused" "increase(vdeploy_attest_refused_total[1h]) > 0" "critical"]
      ];
    # #375: the integrity alerts, vfim's (STIG V-268153) and vverify's, with no `for`.
    integrityAlerts = let
      group = builtins.elemAt (builtins.fromJSON (builtins.head prom.rules)).groups 2;
    in
      assay.eq [group.name (map (r: [r.alert r.expr (r.for or null)]) group.rules)] [
        "integrity"
        [
          ["VfimBaselineChanged" "vfim_files_changed + vfim_files_added + vfim_files_removed > 0" null]
          ["VfimBaselineUntrusted" "vfim_baseline_trusted == 0" null]
          ["VverifyStoreFault" "vverify_paths_corrupt + vverify_paths_missing + vverify_paths_unreadable > 0" null]
        ]
      ];
    # #403: the audit trail's alerts, on vaudit's counters. One rules document: Prometheus
    # reads only the first of several in a rules file.
    oneRulesDocument = assay.eq (builtins.length prom.rules) 1;
    auditAlerts = let
      group = builtins.elemAt (builtins.fromJSON (builtins.head prom.rules)).groups 3;
    in
      assay.eq [group.name (map (r: [r.alert (r.for or null) r.labels.severity]) group.rules)] [
        "audit"
        [
          ["VauditRecordsLost" null "critical"]
          ["VauditSpaceLow" null "critical"]
          ["VauditSourceDown" "15m" "critical"]
          ["VauditGap" null "warning"]
        ]
      ];
    auditLossCountsEveryKind = let
      rule = builtins.head (builtins.elemAt (builtins.fromJSON (builtins.head prom.rules)).groups 3).rules;
    in
      assay.eq rule.expr ''increase(vaudit_kernel_messages_total{kind=~"lost|backlog|rate_limit"}[1h]) > 0'';
    # #368: the secrets' lifecycle; rotation alerts aggregate by file and secret (a shared
    # secret is one alert, not one per host that decrypts it).
    secretsAlerts = let
      group = builtins.elemAt (builtins.fromJSON (builtins.head prom.rules)).groups 4;
    in
      assay.eq [group.name (map (r: [r.alert r.labels.severity]) group.rules) (map (r: builtins.match ".*by \\(file, secret\\).*" r.expr != null) group.rules)] [
        "secrets"
        [["SecretRotationDue" "warning"] ["SecretRotationOverdue" "critical"] ["SecretAccessMismatch" "critical"] ["SecretLifecycleUndeclared" "warning"]]
        [true true false false]
      ];
    oneSecondScrape = assay.eq nodes.scrape_interval "1s";
    # #672: alerts go to the alerting host's Alertmanager, on its tailnet address.
    sendsToTheAlertingHost =
      assay.eq (map (a: (builtins.head a.static_configs).targets) prom.alertmanagers) [["100.103.79.41:9093"]];

    # Local node_exporter by address, then every fleet host by name, all on node_exporter's 9002.
    scrapesEveryFleetHost =
      assay.eq
      (map (c: c.targets) nodes.static_configs)
      [["0.0.0.0:9002"] ["mimir:9002"] ["drakkar:9002"] ["huginn:9002"] ["muninn:9002"]];
    # Explicit host labels so dashboards legend by fleet hostname instead of raw addresses;
    # the local entry carries this host's own name.
    allHostsLabeled =
      assay.eq
      (map (c: c.labels.host) nodes.static_configs)
      ["test-host" "mimir" "drakkar" "huginn" "muninn"];
  }
