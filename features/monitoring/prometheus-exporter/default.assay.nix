# Colocated suite for features/monitoring/prometheus-exporter/default.nix.
let
  assay = import ./../../../common/assay/default.nix;
  mod = import ./default.nix {
    config = {};
    lib = {};
    pkgs = {};
  };
  inherit (mod.services.prometheus.exporters) node;
  toSet = cs:
    builtins.listToAttrs (map (c: {
        name = c;
        value = true;
      })
      cs);
  enabledSet = toSet node.enabledCollectors;
  disabledSet = toSet node.disabledCollectors;
  # Collectors listed on both sides would silently win whichever way the
  # module merges them — they must be disjoint.
  overlap = builtins.filter (c: enabledSet ? ${c}) node.disabledCollectors;
  probe =
    (import ./default.nix {
      config.services.prometheus.exporters.node.port = 9002;
      settings.hostname = "muninn";
    }).features.nix.vhealth.probes.node-exporter;
in
  assay.suite "prometheus-exporter" {
    exporterEnabled = assay.eq node.enable true;
    scrapePort = assay.eq node.port 9002;
    coreCollectorsOn = assay.subset enabledSet {
      cpu = true;
      meminfo = true;
      systemd = true;
      filesystem = true;
      netdev = true;
    };
    enabledDisabledDisjoint = assay.eq overlap [];
    disabledSetsNonEmpty =
      assay.eq
      (builtins.length node.disabledCollectors > 0)
      true;
    # Temperatures are kept: the host dashboard's node_hwmon_* panels need this collector.
    hwmonOn = assay.eq (enabledSet ? hwmon && !(disabledSet ? hwmon)) true;
    # Unread and, for logind, slow: off (infiniband, xfs and zfs are node_exporter defaults).
    unreadCollectorsOff =
      assay.eq
      (map (c: !(enabledSet ? ${c})) ["logind" "infiniband" "xfs" "zfs"]
        ++ map (c: disabledSet ? ${c}) ["infiniband" "xfs" "zfs"])
      [true true true true true true true];
    # The vhealth probe asks for one cheap collector, not the whole page. The systemd
    # collector alone took 23s on a loaded muninn; probes every 2s then piled up past
    # --web.max-requests, node_exporter answered 503, and vdeploy rolled back every deploy.
    # node_exporter_build_info comes with any collect[] filter.
    probeAsksForOneCheapCollector = assay.eq (builtins.substring (builtins.stringLength probe.url - 24) 24 probe.url) "/metrics?collect[]=uname";
    probeStillChecksTheBuildInfo = assay.eq probe.bodyContains "node_exporter_build_info";
  }
