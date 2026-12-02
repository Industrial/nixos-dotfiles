# Colocated suite for features/nix/vci/default.nix — the fleet CI service on the cache
# host: what it builds, as whom, how it is sandboxed, and that statuses are off by default.
let
  assay = import ../../../common/assay/default.nix;
  nixos = import ../../../common/assay/nixos.nix;
  inherit (nixos) lib;
  fleet = import ../../../common/fleet.nix;

  plain = nixos.eval {modules = [./default.nix];};
  svc = plain.systemd.services.vci;
  exec = svc.serviceConfig.ExecStart;
  has = s: lib.hasInfix s exec;

  # Statuses turned on with a token file, on a host whose daemon is restricted.
  withToken = nixos.eval {
    modules = [
      ./default.nix
      {
        features.nix.vci.statusTokenFile = "/var/lib/secrets/vci-status-token";
        features.nix.vci.restrictedNixUsers = true;
        nix.settings.allowed-users = ["@wheel"];
      }
    ];
  };
  tokened = withToken.systemd.services.vci;

  # GH-247: statuses with a token minted from the vbump app's key.
  withApp = nixos.eval {
    modules = [
      ./default.nix
      {features.nix.vci.statusApp.privateKeyFile = "/var/lib/secrets/vbump-app.pem";}
    ];
  };
  appVci = withApp.systemd.services.vci;
  minter = withApp.systemd.services.vci-token;
  minterExec = minter.serviceConfig.ExecStart;
  both = nixos.eval {
    modules = [
      ./default.nix
      {
        features.nix.vci.statusApp.privateKeyFile = "/k";
        features.nix.vci.statusTokenFile = "/t";
      }
    ];
  };
  failed = c: map (a: a.message) (builtins.filter (a: !a.assertion) c.assertions);

  # GH-287: on each cache host (common/fleet.nix `isCacheIn`, never named here), vci is told
  # its own name, so that host's entry is evaluated and built first.
  caches = lib.filter (fleet.isCacheIn fleet.hosts) fleet.order;
  asHost = name: nixos.eval {modules = [./default.nix {networking.hostName = name;}];};
  execOf = c: c.systemd.services.vci.serviceConfig.ExecStart;
  notOwn = nixos.eval {modules = [./default.nix {features.nix.vci.ownHost = null;}];};

  # The CVE scan (#345): off by default; on, the deployed hosts (fleet role `vdeploy`).
  scanned = nixos.eval {modules = [./default.nix {features.nix.vci.scan.enable = true;}];};
  scanExec = scanned.systemd.services.vci.serviceConfig.ExecStart;
  scanHas = s: lib.hasInfix s scanExec;
  deployed = builtins.filter (h: builtins.elem h fleet.order) (fleet.withRole "vdeploy");
  pathNames = svc': map (p: p.pname or p.name or "") svc'.path;
  # The nightly's issues (#345): off by default; on, with the app key, vci files and the
  # minter asks for "issues: write" too.
  withIssues = nixos.eval {
    modules = [
      ./default.nix
      {
        features.nix.vci.scan = {
          enable = true;
          issues = true;
        };
        features.nix.vci.statusApp.privateKeyFile = "/k";
      }
    ];
  };
  issuesNoToken = nixos.eval {
    modules = [
      ./default.nix
      {
        features.nix.vci.scan = {
          enable = true;
          issues = true;
        };
      }
    ];
  };
  withOsv = nixos.eval {
    modules = [
      ./default.nix
      {
        features.nix.vci.scan = {
          enable = true;
          osv = true;
        };
      }
    ];
  };
in
  assay.suite "nix-vci" {
    # Every fleet host, read from common/fleet.nix, never named here.
    buildsEveryFleetHost = assay.eq plain.features.nix.vci.hosts fleet.order;
    passesEachHost = assay.eq (map (h: has "--host ${h}") fleet.order) (map (_: true) fleet.order);
    # Its own host first (GH-287): the name comes from the host, the order from fleet.nix.
    aCacheHostToCheck = assay.eq (caches != []) true;
    ownHostIsTheHostName = assay.eq (map (n: (asHost n).features.nix.vci.ownHost) caches) caches;
    ownHostPassed = assay.eq (map (n: lib.hasInfix "--own-host ${n}" (execOf (asHost n))) caches) (map (_: true) caches);
    hostsStayInFleetOrder = assay.eq (map (n: (asHost n).features.nix.vci.hosts) caches) (map (_: fleet.order) caches);
    ownHostOff = assay.eq (lib.hasInfix "--own-host" (execOf notOwn)) false;
    thisRepositoryMainAndPrs = assay.eq [(has "--url https://github.com/Industrial/nixos-dotfiles.git") (has "--repo-slug Industrial/nixos-dotfiles") (has "--no-pulls")] [true true false];
    absoluteTools = assay.eq (map (f: has "${f} /nix/store/") ["--git" "--curl" "--nix"]) [true true true];
    metricsToNodeExporter = assay.eq (has "--textfile-dir /var/lib/prometheus-node-exporter-text") true;

    # Off by default: no token anywhere, no credential, no status flag.
    statusesOffByDefault = assay.eq [plain.features.nix.vci.statusTokenFile (has "--status-token-file") (svc.serviceConfig ? LoadCredential)] [null false false];
    # On: the root-only file reaches the unit as a credential, never argv or environment.
    tokenAsCredential = assay.eq tokened.serviceConfig.LoadCredential ["status-token:/var/lib/secrets/vci-status-token"];
    tokenPathOnlyByCredentialDir = assay.eq [(lib.hasInfix "--status-token-file %d/status-token" tokened.serviceConfig.ExecStart) (lib.hasInfix "vci-status-token" tokened.serviceConfig.ExecStart)] [true false];
    tokenNotInEnvironment = assay.eq (lib.any (v: lib.hasInfix "token" (toString v)) (lib.attrValues tokened.environment)) false;

    # The minted path (GH-247) is off by default: no minter unit, no user.
    mintingOffByDefault = assay.eq [plain.features.nix.vci.statusApp.privateKeyFile (plain.systemd.services ? vci-token) (plain.users.users ? vci-token)] [null false false];
    # On: the key reaches only the minter, as a credential; never vci, argv or environment.
    keyAsMinterCredential = assay.eq minter.serviceConfig.LoadCredential ["app-key:/var/lib/secrets/vbump-app.pem"];
    keyPathOnlyByCredentialDir = assay.eq [(lib.hasInfix "--key-file %d/app-key" minterExec) (lib.hasInfix "vbump-app.pem" minterExec)] [true false];
    vciNeverSeesTheKey = assay.eq [(appVci.serviceConfig ? LoadCredential) (lib.hasInfix "vbump-app" appVci.serviceConfig.ExecStart)] [false false];
    # The app, the repository, absolute tools, a refresh well inside a token's hour.
    mintsForThisAppAndRepo = assay.eq [(lib.hasInfix "--app-id 5886494" minterExec) (lib.hasInfix "--repo-slug Industrial/nixos-dotfiles" minterExec) (lib.hasInfix "--every 30m" minterExec)] [true true true];
    minterToolsAbsolute = assay.eq (map (f: lib.hasInfix "${f} /nix/store/" minterExec) ["--curl" "--openssl"]) [true true];
    # The token: written by the minter's own user into its runtime directory, 0440 with
    # group vci, kept across a restart; vci reads that file and starts after the minter.
    tokenForVciOnly = assay.eq [minter.serviceConfig.User minter.serviceConfig.Group withApp.users.users.vci-token.group minter.serviceConfig.UMask minter.serviceConfig.RuntimeDirectoryMode minter.serviceConfig.RuntimeDirectoryPreserve] ["vci-token" "vci" "vci" "0227" "0750" "yes"];
    vciReadsTheMintedToken = assay.eq [(lib.hasInfix "--status-token-file /run/vci-token/token" appVci.serviceConfig.ExecStart) (lib.hasInfix "--out /run/vci-token/token" minterExec)] [true true];
    vciAfterTheMinter = assay.eq [(builtins.elem "vci-token.service" appVci.after) (builtins.elem "vci-token.service" appVci.wants)] [true true];
    minterSandboxed = assay.eq [minter.serviceConfig.ProtectSystem minter.serviceConfig.NoNewPrivileges minter.serviceConfig.CapabilityBoundingSet] ["strict" true ""];
    # A token file and a key are two sources for the same flag: one or the other.
    oneTokenSource = assay.eq [(failed withApp) (builtins.length (failed both))] [[] 1];

    # Its own unprivileged user, allowed the daemon (never trusted), where it is restricted.
    ownUser = assay.eq [svc.serviceConfig.User plain.users.users.vci.isSystemUser] ["vci" true];
    neverTrusted = assay.eq (builtins.elem "vci" (withToken.nix.settings.trusted-users or [])) false;
    allowedOnRestrictedDaemon = assay.eq (builtins.elem "vci" withToken.nix.settings.allowed-users) true;
    notAddedWhereUnrestricted = assay.eq (builtins.elem "vci" (plain.nix.settings.allowed-users or ["*"])) false;

    # A desktop shares the cache host: idle CPU and I/O, memory-capped, read-only system.
    yieldsToTheDesktop = assay.eq [svc.serviceConfig.Nice svc.serviceConfig.CPUSchedulingPolicy svc.serviceConfig.IOSchedulingClass svc.serviceConfig.MemoryMax] [19 "idle" "idle" "12G"];
    sandboxed = assay.eq [svc.serviceConfig.ProtectSystem svc.serviceConfig.ProtectHome svc.serviceConfig.NoNewPrivileges] ["strict" true true];
    writesOnlyItsState = assay.eq (lib.sort lib.lessThan svc.serviceConfig.ReadWritePaths) ["/var/lib/prometheus-node-exporter-text" "/var/lib/vci"];
    throughTheDaemon = assay.eq svc.environment.NIX_REMOTE "daemon";
    # `nix eval` of a git+file flake runs git from PATH (the VM test found it missing).
    gitOnPath = assay.eq (builtins.any (p: (p.pname or "") == "git") svc.path) true;
    plainErrors = assay.eq svc.environment.NO_COLOR "1";
    # A busy workstation makes it wait: the switch check needs systemctl; memory floor 10G;
    # the load limit is the CPU count unless one is set.
    waitsForAQuietHost = assay.eq [(has "--systemctl /nix/store/") (has "--min-free-memory 10G") (has "--max-load")] [true true false];

    # The leak check (#367) follows the vleak store pass: off without it, on with it, and
    # then reading its state; on by itself, without the state.
    leakFollowsVleak = let
      features = import ../../../lib/features.nix {inherit lib;};
      withVleak = nixos.eval {modules = [./default.nix (features.feature ../../security/vleak/default.nix) {features.security.vleak.enable = true;}];};
      onExec = withVleak.systemd.services.vci.serviceConfig.ExecStart;
      alone = nixos.eval {modules = [./default.nix {features.nix.vci.leak.enable = true;}];};
      aloneExec = alone.systemd.services.vci.serviceConfig.ExecStart;
    in
      assay.eq [
        plain.features.nix.vci.leak.enable
        (has "--vleak")
        (lib.hasInfix "/bin/vleak --vleak-state /var/lib/vleak/state.sqlite" onExec)
        (lib.hasInfix "/bin/vleak" aloneExec)
        (lib.hasInfix "--vleak-state" aloneExec)
      ] [false false true true false];

    # The CVE scan (#345, ADR-0011). Off by default: no flag, no scanner on PATH.
    scanOffByDefault = assay.eq [plain.features.nix.vci.scan.enable (has "--scan-host") (has "--sbomnix") (builtins.elem "grype" (pathNames svc))] [false false false false];
    # The scanned hosts are the deployed ones, read from common/fleet.nix, never named here.
    scanHostsAreTheDeployedOnes = assay.eq plain.features.nix.vci.scan.hosts deployed;
    scanHostsAllDeployed = assay.eq (builtins.all (fleet.hasRole "vdeploy") plain.features.nix.vci.scan.hosts) true;
    someHostIsScanned = assay.eq (deployed != []) true;
    passesEachScannedHost = assay.eq (map (h: scanHas "--scan-host ${h}") deployed) (map (_: true) deployed);
    # Absolute scanners; vulnix, grype and nix on the unit's PATH (vulnxscan and sbomnix run them by name).
    scannersAbsolute = assay.eq (map (f: scanHas "${f} /nix/store/") ["--sbomnix" "--vulnxscan"]) [true true];
    scannersOnPath = assay.eq (map (n: builtins.elem n (pathNames scanned.systemd.services.vci)) ["vulnix" "grype" "git"]) [true true true];
    # CISA's KEV feed; osv.dev off unless asked for.
    kevFromCisa = assay.eq (scanHas "--kev-url https://www.cisa.gov/") true;
    osvOffByDefault = assay.eq [(scanHas "--scan-osv") (lib.hasInfix "--scan-osv" withOsv.systemd.services.vci.serviceConfig.ExecStart)] [false true];
    # The scan changes nothing else about the unit: same user, sandbox and writable paths.
    scanSameSandbox = assay.eq [scanned.systemd.services.vci.serviceConfig.User scanned.systemd.services.vci.serviceConfig.ProtectSystem (lib.sort lib.lessThan scanned.systemd.services.vci.serviceConfig.ReadWritePaths)] ["vci" "strict" ["/var/lib/prometheus-node-exporter-text" "/var/lib/vci"]];
    # The nightly re-scan's issues (#345): off by default, and never asked for in the token.
    issuesOffByDefault = assay.eq [plain.features.nix.vci.scan.issues (scanHas "--scan-issues") (lib.hasInfix "--issues" minterExec)] [false false false];
    issuesOnAskTheToken = assay.eq [(lib.hasInfix "--scan-issues" withIssues.systemd.services.vci.serviceConfig.ExecStart) (lib.hasInfix "--issues" withIssues.systemd.services.vci-token.serviceConfig.ExecStart)] [true true];
    issuesNeedAToken = assay.eq [(failed withIssues) (builtins.length (failed issuesNoToken))] [[] 1];

    # Build provenance (#376): no key, no records and no credential; with one, the key is a
    # systemd credential (never argv or the environment) beside the status token.
    attestOffWithoutKey = assay.eq [(lib.hasInfix "--attest-key-file" plain.systemd.services.vci.serviceConfig.ExecStart) (plain.systemd.services.vci.serviceConfig ? LoadCredential)] [false false];
    attestKeyIsACredential = let
      c = nixos.eval {modules = [./default.nix {features.nix.vci.attest.keyFile = "/var/lib/secrets/attest";}];};
      both' = nixos.eval {modules = [./default.nix {features.nix.vci.attest.keyFile = "/var/lib/secrets/attest";} {features.nix.vci.statusTokenFile = "/var/lib/secrets/token";}];};
    in
      assay.eq [(lib.hasInfix "--attest-key-file %d/attest-key" c.systemd.services.vci.serviceConfig.ExecStart) c.systemd.services.vci.serviceConfig.LoadCredential both'.systemd.services.vci.serviceConfig.LoadCredential]
      [true ["attest-key:/var/lib/secrets/attest"] ["status-token:/var/lib/secrets/token" "attest-key:/var/lib/secrets/attest"]];
  }
