# Colocated suite for features/nix/vcache/default.nix — vcache serving the local store to
# the fleet, sandboxed, on the tailnet only.
#
# Evaluated as drakkar (a builder with a tailnet address), so the listener claims read the
# address common/fleet.nix holds for it rather than a literal.
let
  assay = import ../../../common/assay/default.nix;
  nixos = import ../../../common/assay/nixos.nix;
  inherit (nixos) lib;
  fleet = import ../../../common/fleet.nix;

  serving = "drakkar";
  cfg = nixos.eval {
    modules = [./default.nix];
    settings.hostname = serving;
  };
  service = cfg.systemd.services.vcache;
  sc = service.serviceConfig;
  env = service.environment;

  failedAssertions = c: map (a: a.message) (lib.filter (a: !a.assertion) c.assertions);
  # A host without a tailnet address, and a non-builder (mimir). Every fleet builder has an
  # address since muninn got its own (#356), so the first is a name outside the inventory.
  noAddress = "not-in-the-fleet";
  notBuilder = lib.findFirst (n: !(fleet.hasRole "builder" n)) null fleet.order;
  assertionsAs = hostname:
    failedAssertions (nixos.eval {
      modules = [./default.nix];
      settings.hostname = hostname;
    });
  # The same host with vci on (GH-243): the option vci's feature wrapper declares.
  withVci = nixos.eval {
    modules = [
      ./default.nix
      {options.features.nix.vci.enable = lib.mkOption {default = true;};}
    ];
    settings.hostname = serving;
  };
  vciEnv = withVci.systemd.services.vcache.environment;
in
  assay.suite "vcache-server" {
    installsVcache = assay.eq (nixos.hasPackage cfg "id_vcache") true;
    runsTheInstalledBinary =
      assay.eq (builtins.match "/nix/store/[a-z0-9]+-id_vcache-[^/]+/bin/vcache" sc.ExecStart != null) true;
    startsAtBoot = assay.eq service.wantedBy ["multi-user.target"];
    waitsForTheTailnet = assay.eq (builtins.elem "tailscaled.service" service.after) true;

    # Supervised: back after any exit, and never parked by a start limit.
    restartsAlways = assay.eq [sc.Restart sc.RestartSec] ["always" "5s"];
    neverHitsAStartLimit = assay.eq service.startLimitIntervalSec 0;

    # Tailnet only: the host's fleet.nix address, the fleet port, and only tailscale0 open.
    bindsTheTailnetAddress = assay.eq env.HOST fleet.hosts.${serving}.tailscaleIp;
    listensOnTheFleetPort = assay.eq env.PORT (toString fleet.cachePort);
    opensOnlyTailscale0 = assay.eq [
      cfg.networking.firewall.interfaces.tailscale0.allowedTCPPorts
      (builtins.elem fleet.cachePort cfg.networking.firewall.allowedTCPPorts)
    ] [[fleet.cachePort] false];

    # Sandbox.
    dynamicUser = assay.eq sc.DynamicUser true;
    protectSystemStrict = assay.eq sc.ProtectSystem "strict";
    readsStoreAndDbReadOnly = assay.eq sc.ReadOnlyPaths ["/nix/store" "/nix/var/nix/db"];
    noDaemonSocket = assay.eq sc.InaccessiblePaths ["-/nix/var/nix/daemon-socket"];
    noCapabilities = assay.eq [sc.CapabilityBoundingSet sc.AmbientCapabilities sc.NoNewPrivileges] [[""] [""] true];
    hardened = assay.subset sc {
      ProtectHome = true;
      PrivateTmp = true;
      PrivateDevices = true;
      ProtectKernelTunables = true;
      ProtectKernelModules = true;
      ProtectControlGroups = true;
      RestrictNamespaces = true;
      RestrictSUIDSGID = true;
      MemoryDenyWriteExecute = true;
      LockPersonality = true;
      SystemCallArchitectures = "native";
    };
    onlyIpAndUnixSockets = assay.eq sc.RestrictAddressFamilies ["AF_INET" "AF_INET6" "AF_UNIX"];
    readsTheLocalStore = assay.eq [env.VCACHE_STORE_DIR env.VCACHE_DB] ["/nix/store" "/nix/var/nix/db/db.sqlite"];

    # The key: generated into the private StateDirectory at start, never in the store.
    keyInStateDirectory = assay.eq [sc.StateDirectory sc.StateDirectoryMode env.VCACHE_SIGN_KEY_FILE] ["vcache" "0700" "/var/lib/vcache/secret-key"];
    keyNotInStore = assay.eq (lib.hasPrefix "/nix/store" env.VCACHE_SIGN_KEY_FILE) false;
    generatesKeyBeforeServing = assay.eq (lib.hasInfix "vcache-ensure-key" (toString sc.ExecStartPre)) true;

    # Serving hosts are builders with a tailnet address; anything else fails evaluation.
    servingHostPassesAssertions = assay.eq (failedAssertions cfg) [];
    hostWithoutAddressRefused = assay.eq (builtins.length (lib.filter (lib.hasInfix "has no tailscaleIp") (assertionsAs noAddress))) 1;
    nonBuilderRefused = assay.eq (builtins.length (assertionsAs notBuilder) >= 1) true;

    # GH-248: the request counters go straight to node_exporter's textfile directory, as
    # the group's member, with only that directory writable; the sandbox is unchanged.
    countersInTheTextfileDir = assay.eq [env.VCACHE_TEXTFILE_DIR sc.SupplementaryGroups sc.ReadWritePaths] ["/var/lib/prometheus-node-exporter-text" ["prometheus-textfile"] ["/var/lib/prometheus-node-exporter-text"]];
    noCopierUnit = assay.eq (cfg.systemd.services ? vcache-metrics) false;
    sandboxKept = assay.eq [sc.PrivateUsers sc.UMask sc.DynamicUser] [true "0077" true];

    # veval (GH-243): with vci on this host, vcache serves its records from vci's state;
    # without it there is no directory, and every /veval/ request is a 404. The sandbox
    # is unchanged: the directory is world-readable, so nothing is added to ReadOnlyPaths.
    servesVciRecords = assay.eq (vciEnv.VCACHE_VEVAL_DIR or null) "/var/lib/vci/veval";
    noRecordsWithoutVci = assay.eq (env ? VCACHE_VEVAL_DIR) false;
    vevalKeepsTheSandbox = assay.eq withVci.systemd.services.vcache.serviceConfig.ReadOnlyPaths sc.ReadOnlyPaths;
  }
