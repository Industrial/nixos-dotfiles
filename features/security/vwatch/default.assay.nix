# Colocated suite for features/security/vwatch (#348): what the watcher is told to watch
# and against what, as whom it runs, how sandboxed, and that issues stay off until vci's
# minted token can write them (#608).
let
  assay = import ../../../common/assay/default.nix;
  nixos = import ../../../common/assay/nixos.nix;
  inherit (nixos) lib;
  features = import ../../../lib/features.nix {inherit lib;};

  evalWith = extra:
    nixos.eval {
      modules = [(features.feature ./default.nix) (features.feature ../../nix/vci) {features.security.vwatch.enable = true;} extra];
    };
  cfg = evalWith {};
  svc = cfg.systemd.services.vwatch;
  sc = svc.serviceConfig;
  w = cfg.features.security.vwatch;
  has = s: lib.hasInfix s sc.ExecStart;
  repos = map (u: u.repo) w.settings.github.upstreams;
  byRepo = r: lib.findFirst (u: u.repo == r) null w.settings.github.upstreams;
  lock = builtins.fromJSON (builtins.readFile ../../../flake.lock);
  failing = c: map (a: a.message) (lib.filter (a: !a.assertion) c.assertions);
  withIssues = evalWith {features.security.vwatch.issues.enable = true;};
in
  assay.suite "security-vwatch" {
    startsAtBoot = assay.eq svc.wantedBy ["multi-user.target"];
    dailyCheckedHourly = assay.eq [(has "--every 1d") (has "--check 1h") (has "--retry 10s") (has "--state-dir /var/lib/vwatch")] [true true true true];
    # Its own unprivileged user, writing only its state and the textfile directory.
    ownUser = assay.eq [sc.User cfg.users.users.vwatch.isSystemUser sc.SupplementaryGroups sc.StateDirectory] ["vwatch" true ["prometheus-textfile"] "vwatch"];
    writesOnlyTheTextfileDir = assay.eq sc.ReadWritePaths ["/var/lib/prometheus-node-exporter-text"];
    sandboxed = assay.eq [sc.ProtectSystem sc.ProtectHome sc.NoNewPrivileges sc.CapabilityBoundingSet sc.MemoryDenyWriteExecute] ["strict" true true "" true];
    notADaemonUser = assay.eq (builtins.elem "vwatch" (cfg.nix.settings.allowed-users or [])) false;
    restartsOnFailure = assay.eq sc.Restart "always";

    # The STIG it compares with is the one the STIG feature parses.
    vendoredIsTheParsedStig = let
      name = baseNameOf (toString ../stig/data/Anduril_NixOS_STIG-V1R3.xccdf.xml);
    in
      assay.eq [(lib.hasSuffix name w.settings.stig.vendored) (lib.hasInfix name (builtins.readFile ../stig/lib/parse-xccdf.nix))] [true true];
    disaDownloads = assay.eq [w.settings.stig.base w.settings.stig.name] ["https://dl.dod.cyber.mil/wp-content/uploads/stigs/zip" "Anduril_NixOS"];
    # OpenSSH against the host's own sshd.
    opensshIsTheHosts = assay.eq w.settings.openssh.pinned cfg.services.openssh.package.version;
    # Pins read from the repository at evaluation time, not fetched: flake.lock's ref, nixpkgs.
    pinsFromTheRepository = assay.eq [(byRepo "nix-community/lanzaboote").pinned (byRepo "tiiuae/sbomnix").pinned] [lock.nodes.lanzaboote.original.ref nixos.flakeInputs.nixpkgs.legacyPackages.x86_64-linux.sbomnix.version];
    trackedUpstreams = assay.eq repos ["nix-community/lanzaboote" "tiiuae/sbomnix" "microvm-nix/microvm.nix" "anduril/jetpack-nixos" "anduril/nixel"];
    watchKinds = assay.eq (map (u: u.watch) w.settings.github.upstreams) ["release" "release" "tag" "activity" "activity"];
    programsFromTheStore = assay.eq [(lib.hasPrefix "/nix/store/" w.settings.curl) (lib.hasPrefix "/nix/store/" w.settings.unzip)] [true true];

    # Issues: off by default; on, they need vci's minted token (#608), in vci's group.
    issuesOffByDefault = assay.eq [w.settings.issues (has "vci")] [null false];
    issuesNeedTheApp = assay.eq (lib.any (lib.hasInfix "#608") (failing withIssues)) true;
    issuesWithTheAppToken = let
      on = evalWith {
        features.security.vwatch.issues.enable = true;
        features.nix.vci = {
          enable = true;
          statusApp.privateKeyFile = "/run/keys/app.pem";
          scan.issues = true;
        };
      };
      s = on.features.security.vwatch.settings.issues;
    in
      assay.eq [s.tokenFile s.repo s.labels on.systemd.services.vwatch.serviceConfig.SupplementaryGroups (builtins.elem "vci-token.service" on.systemd.services.vwatch.after)] ["/run/vci-token/token" "Industrial/nixos-dotfiles" ["security" "automated"] ["prometheus-textfile" "vci"] true];
    defaultOffAsAFeature = assay.eq ((evalWith {features.security.vwatch.enable = lib.mkForce false;}).systemd.services ? vwatch) false;
  }
