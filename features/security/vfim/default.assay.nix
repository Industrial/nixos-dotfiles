# Colocated suite for features/security/vfim/default.nix — the file integrity monitor for
# the paths outside the store (STIG V-268153), sandboxed with one capability, writing
# node_exporter textfile metrics.
let
  assay = import ../../../common/assay/default.nix;
  nixos = import ../../../common/assay/nixos.nix;
  inherit (nixos) lib;

  dir = "/var/lib/prometheus-node-exporter-text";
  cfg = nixos.eval {modules = [./default.nix];};
  tuned = nixos.eval {
    modules = [
      ./default.nix
      {
        features.security.vfim = {
          roots = ["/etc"];
          exclude = ["/etc/x"];
          interval = "5m";
        };
      }
    ];
  };
  service = cfg.systemd.services.vfim;
  accept = cfg.systemd.services.vfim-accept;
  sc = service.serviceConfig;
  argsOf = s: lib.splitString " " s.serviceConfig.ExecStart;
  args = argsOf service;
  argAfter = flag: let
    i = lib.lists.findFirstIndex (a: a == flag) null args;
  in
    if i == null
    then null
    else builtins.elemAt args (i + 1);
  lastTwo = l: lib.drop (builtins.length l - 2) l;
in
  assay.suite "vfim-service" {
    installsVfim = assay.eq (nixos.hasPackage cfg "vfim") true;
    runsTheInstalledBinary =
      assay.eq (builtins.match "/nix/store/[a-z0-9]+-vfim-[^/]+/bin/vfim" (builtins.head args) != null) true;
    startsAtBoot = assay.eq service.wantedBy ["multi-user.target"];

    # A daemon on vfim's own Schedule, hourly by default: no systemd timer drives it.
    daemonNotOnce = assay.eq (builtins.elem "--once" args) false;
    hourly = assay.eq (argAfter "--interval") "1h";
    noTimer = assay.eq (cfg.systemd.timers ? vfim) false;
    restartsAlways = assay.eq sc.Restart "always";

    # What it watches: /etc and /boot (aide.conf's paths in the fix text), with the files
    # that change for benign reasons left out; the roots are the last arguments.
    watchesEtcAndBoot = assay.eq (lastTwo args) ["/etc" "/boot"];
    excludesTheBenignChurn =
      assay.eq (map (x: builtins.elem x args) ["/etc/resolv.conf" "/etc/adjtime" "/boot/loader/random-seed"]) [true true true];
    optionsReachTheCommand = let
      t = argsOf tuned.systemd.services.vfim;
    in
      assay.eq [(lib.last t) (builtins.elem "/etc/x" t) (builtins.elem "5m" t) (builtins.elem "/boot" t)] ["/etc" true true false];

    # A switch takes a new baseline: the generation link is passed.
    followsTheGeneration = assay.eq (argAfter "--generation") "/run/current-system";
    keepsStateInItsOwnDirectory = assay.eq [(argAfter "--state-dir") sc.StateDirectory sc.StateDirectoryMode] ["/var/lib/vfim" "vfim" "0700"];
    writesTheTextfileDir = assay.eq [(argAfter "--textfile-dir") (argAfter "--report")] [dir "${dir}/vfim.json"];
    removesItsMetricsWhenStopped = assay.eq (lib.hasInfix "rm -f ${dir}/vfim.prom ${dir}/vfim.json" sc.ExecStopPost) true;

    # Least privilege: a dynamic user that reads everything and writes nothing but its two
    # directories. CAP_DAC_READ_SEARCH only, because /etc/shadow, the ssh host keys and a
    # vfat /boot are root's to read.
    dynamicUser = assay.eq [sc.DynamicUser sc.User] [true "vfim"];
    oneCapability = assay.eq [sc.AmbientCapabilities sc.CapabilityBoundingSet sc.NoNewPrivileges] [["CAP_DAC_READ_SEARCH"] ["CAP_DAC_READ_SEARCH"] true];
    protectSystemStrict = assay.eq sc.ProtectSystem "strict";
    onlyWritesTheTextfileDir = assay.eq sc.ReadWritePaths [dir];
    writesThroughTheTextfileGroup = assay.eq [sc.SupplementaryGroups sc.UMask] [["prometheus-textfile"] "0022"];
    noNetwork = assay.eq [sc.PrivateNetwork sc.IPAddressDeny sc.RestrictAddressFamilies] [true "any" ["AF_UNIX"]];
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

    # Accepting reported changes is a unit in the same sandbox, as the same user.
    acceptIsOneShotAccept = assay.eq [accept.serviceConfig.Type (builtins.elem "--accept" (argsOf accept)) (builtins.elem "--once" (argsOf accept))] ["oneshot" true true];
    acceptSharesTheSandbox = assay.eq (removeAttrs accept.serviceConfig ["Type" "ExecStart"]) (removeAttrs sc ["Type" "ExecStart" "ExecStopPost" "Restart" "RestartSec"]);
    acceptIsNotStartedByItself = assay.eq (accept.wantedBy or []) [];

    # vhealth watches the metrics' age.
    freshnessProbe = assay.eq [cfg.features.nix.vhealth.probes.vfim-metrics.path cfg.features.nix.vhealth.probes.vfim-metrics.critical] ["${dir}/vfim.prom" false];

    # The textfile directory, shared with vverify and vhealth.
    textfileDirCreated = assay.eq (builtins.elem "d ${dir} 2775 root prometheus-textfile - -" cfg.systemd.tmpfiles.rules) true;
  }
