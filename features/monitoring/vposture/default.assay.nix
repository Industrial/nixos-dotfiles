# Colocated suite for features/monitoring/vposture: the service that writes vposture.prom,
# as whom, how sandboxed, into which directory, with which facts.
let
  assay = import ../../../common/assay/default.nix;
  nixos = import ../../../common/assay/nixos.nix;
  inherit (nixos) lib;

  cfg = nixos.eval {
    modules = [
      ./default.nix
      {
        services.openssh.enable = true;
        features.monitoring.vposture.exposure = [
          {
            proto = "tcp";
            port = 22;
            owner = "o";
            reason = "r";
          }
        ];
      }
    ];
  };
  svc = cfg.systemd.services.vposture;
  sc = svc.serviceConfig;
  has = s: lib.hasInfix s sc.ExecStart;
  # The facts file, read back from the store path in ExecStart.
  factsPath = builtins.head (builtins.filter (lib.hasSuffix ".json") (lib.splitString " " sc.ExecStart));
  facts = builtins.fromJSON (builtins.readFile (lib.removePrefix "'" (lib.removeSuffix "'" factsPath)));
  plain = nixos.eval {modules = [./default.nix];};
  # A host that is not the scan host: its summary comes from the scan host's vcache (#673).
  fetching =
    (nixos.eval {
      modules = [
        ./default.nix
        {features.monitoring.vposture.cveSummary = "http://100.69.213.35:5100/vci/scan/main-mimir.json";}
      ];
    }).systemd.services.vposture.serviceConfig;
  fetches = s: lib.hasInfix s fetching.ExecStart;
in
  assay.suite "monitoring-vposture" {
    startsAtBoot = assay.eq svc.wantedBy ["multi-user.target"];
    everyTenMinutes = assay.eq [(has "observed") (has "--interval 10m") (has "--textfile-dir /var/lib/prometheus-node-exporter-text")] [true true true];
    # Its own unprivileged user, writing only the textfile directory through its group.
    ownUser = assay.eq [sc.User cfg.users.users.vposture.isSystemUser sc.SupplementaryGroups] ["vposture" true ["prometheus-textfile"]];
    writesOnlyTheTextfileDir = assay.eq sc.ReadWritePaths ["/var/lib/prometheus-node-exporter-text"];
    # No capabilities, read-only elsewhere; the host's network namespace (it must see the
    # host's sockets), with its own traffic held to loopback.
    sandboxed = assay.eq [sc.ProtectSystem sc.ProtectHome sc.NoNewPrivileges sc.CapabilityBoundingSet] ["strict" true true ""];
    hostNetworkLoopbackOnly = assay.eq [sc.PrivateNetwork sc.IPAddressDeny sc.IPAddressAllow] [false "any" ["localhost"]];
    # Fetching the summary over the tailnet: curl, and that one address besides loopback.
    fetchesWithCurl = assay.eq [(fetches "--cve-summary http://100.69.213.35:5100/vci/scan/main-mimir.json") (fetches "/bin/curl")] [true true];
    fetchOpensOnlyTheScanHost = assay.eq [fetching.IPAddressDeny fetching.IPAddressAllow] ["any" ["localhost" "100.69.213.35"]];
    noCurlForAFile = assay.eq (has "--curl") false;
    notADaemonUser = assay.eq (builtins.elem "vposture" (cfg.nix.settings.allowed-users or [])) false;
    readableOutput = assay.eq sc.UMask "0022";
    # ssh-audit against this host's own sshd when it runs one; none otherwise.
    sshAuditWithSshd = assay.eq [(has "--ssh-audit") (has "--ssh-port 22")] [true true];
    noSshAuditWithoutSshd = assay.eq (lib.hasInfix "--ssh-audit" plain.systemd.services.vposture.serviceConfig.ExecStart) false;
    # No vci scan on this system: no CVE summary to read.
    noCveSummaryWithoutVci = assay.eq (has "--cve-summary") false;
    # #403: where vaudit runs, its summary is the STIG card's audit trail; nowhere else.
    readsVauditWhereItRuns = let
      withVaudit = nixos.eval {
        modules = [
          ./default.nix
          ((import ../../../lib/features.nix {inherit lib;}).feature ../../security/vaudit/default.nix)
          {
            features.security.vaudit.enable = true;
            security.auditd.enable = true;
          }
        ];
      };
    in
      assay.eq (lib.hasInfix "--audit-summary /var/lib/prometheus-node-exporter-text/vaudit.json" withVaudit.systemd.services.vposture.serviceConfig.ExecStart) true;
    noAuditSummaryWithoutVaudit = assay.eq (has "--audit-summary") false;
    # The facts are lib/posture.nix's, schema 1, with the allowlist given.
    factsSchemaOne = assay.eq [facts.schema facts.host] [1 cfg.networking.hostName];
    factsCarryTheAllowlist = assay.eq (map (e: e.ports) facts.exposure) [[22 22]];
  }
