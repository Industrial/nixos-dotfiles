# Colocated suite for features/security/vleak (#367): what the scanner runs with, as whom,
# how sandboxed and how budgeted, and what it exports.
let
  assay = import ../../../common/assay/default.nix;
  nixos = import ../../../common/assay/nixos.nix;
  inherit (nixos) lib;
  features = import ../../../lib/features.nix {inherit lib;};

  evalWith = extra:
    nixos.eval {
      modules = [(features.feature ./default.nix) {features.security.vleak.enable = true;} extra];
    };
  cfg = evalWith {};
  svc = cfg.systemd.services.vleak;
  sc = svc.serviceConfig;
  has = s: lib.hasInfix s sc.ExecStart;
  allowlist = builtins.fromJSON (builtins.readFile ../../../common/ci/vleak-allowlist.json);
  off = nixos.eval {modules = [(features.feature ./default.nix)];};
in
  assay.suite "security-vleak" {
    startsAtBoot = assay.eq svc.wantedBy ["multi-user.target"];
    storePass = assay.eq [(has " scan ") (has "--state /var/lib/vleak/state.sqlite") (has "--db /nix/var/nix/db/db.sqlite")] [true true true];
    budgeted = assay.eq [(has "--budget 16G") (has "--jobs 2") (has "--max-file 16M") (has "--interval 10m")] [true true true true];
    exports = assay.eq [(has "--textfile-dir /var/lib/prometheus-node-exporter-text") (has "--report /var/lib/prometheus-node-exporter-text/vleak.json")] [true true];
    allowlistFromTheRepository = assay.eq (has "-vleak-allowlist.json") true;

    # Its own unprivileged user, never a Nix daemon user, writing only its state and the
    # textfile directory.
    ownUser = assay.eq [sc.User cfg.users.users.vleak.isSystemUser sc.SupplementaryGroups sc.StateDirectory] ["vleak" true ["prometheus-textfile"] "vleak"];
    notADaemonUser = assay.eq [(builtins.elem "vleak" (cfg.nix.settings.allowed-users or [])) (builtins.elem "vleak" (cfg.nix.settings.trusted-users or []))] [false false];
    readsTheStoreOnly = assay.eq [sc.ReadOnlyPaths sc.ReadWritePaths sc.InaccessiblePaths] [["/nix/store" "/nix/var/nix/db"] ["/var/lib/prometheus-node-exporter-text"] ["-/nix/var/nix/daemon-socket"]];
    sandboxed = assay.eq [sc.ProtectSystem sc.ProtectHome sc.NoNewPrivileges sc.CapabilityBoundingSet sc.PrivateNetwork sc.MemoryDenyWriteExecute] ["strict" true true [""] true true];
    # The budget: lowest CPU and I/O priority, and a memory ceiling.
    lowPriority = assay.eq [sc.Nice sc.IOSchedulingClass sc.MemoryMax sc.MemoryHigh] [19 "idle" "1G" "75%"];
    # A switched-out host exports nothing stale.
    clearsItsMetrics = assay.eq (lib.hasInfix "vleak.prom" sc.ExecStopPost) true;
    healthProbe = assay.eq [cfg.features.nix.vhealth.probes.vleak-metrics.type cfg.features.nix.vhealth.probes.vleak-metrics.critical] ["file" false];

    # Off: no unit and no user.
    offIsInert = assay.eq [(off.systemd.services ? vleak) (off.users.users ? vleak)] [false false];

    # The allowlist: schema 1, every entry with a rule, a path, a reason and a date.
    allowlistSchema = assay.eq allowlist.schema 1;
    allowlistEntriesComplete =
      assay.eq (builtins.all (e: e ? rule && e ? path && e ? reason && e ? expires && builtins.match "[0-9]{4}-[0-9]{2}-[0-9]{2}" e.expires != null) allowlist.entries) true;
  }
