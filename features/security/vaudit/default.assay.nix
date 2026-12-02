# Colocated suite for features/security/vaudit/default.nix — auditd's log summarised per rule
# key for STIG evidence (#403), sandboxed with one capability and a mount namespace that
# holds the audit log and little else, writing node_exporter textfile metrics.
let
  assay = import ../../../common/assay/default.nix;
  nixos = import ../../../common/assay/nixos.nix;
  inherit (nixos) lib;

  dir = "/var/lib/prometheus-node-exporter-text";
  audited = {security.auditd.enable = true;};
  cfg = nixos.eval {modules = [./default.nix audited];};
  service = cfg.systemd.services.vaudit;
  sc = service.serviceConfig;
  args = lib.splitString " " sc.ExecStart;
  argAfter = flag: let
    i = lib.lists.findFirstIndex (a: a == flag) null args;
  in
    if i == null
    then null
    else builtins.elemAt args (i + 1);
  argsAfter = flag: lib.concatLists (lib.imap0 (i: a: lib.optional (i > 0 && builtins.elemAt args (i - 1) == flag) a) args);

  # The STIG's own rule keys, read from the controls' text (comment lines left out): every
  # `-k <key>` and `-F key=<key>`, by control.
  controlsDir = ../stig/controls;
  controlFiles = builtins.filter (n: lib.hasSuffix ".nix" n && !(lib.hasSuffix ".assay.nix" n)) (builtins.attrNames (builtins.readDir controlsDir));
  keysIn = text: let
    code = builtins.filter (l: builtins.match "[[:space:]]*#.*" l == null) (lib.splitString "\n" text);
    found = l: let
      m = builtins.match ".*(-k |key=)([a-zA-Z_-]+).*" l;
    in
      if m == null
      then []
      else [(builtins.elemAt m 1)];
  in
    lib.unique (lib.concatMap found code);
  stigKeys =
    lib.foldl' (acc: f: let
      id = lib.removeSuffix ".nix" f;
    in
      lib.foldl' (a: k: a // {${k} = lib.sort lib.lessThan ((a.${k} or []) ++ [id]);}) acc (keysIn (builtins.readFile (controlsDir + "/${f}"))))
    {}
    controlFiles;

  # The STIG's audit settings with and without vaudit: base-safe's audit controls.
  stig = nixos.eval {modules = [../stig/profiles/base-safe.nix];};
  stigWithVaudit = nixos.eval {modules = [../stig/profiles/base-safe.nix ./default.nix];};
  auditPaths = c: builtins.filter (r: lib.hasInfix "/var/log/audit" r) c.systemd.tmpfiles.rules;
in
  assay.suite "vaudit-service" {
    installsVaudit = assay.eq (nixos.hasPackage cfg "vaudit") true;
    runsTheInstalledBinary =
      assay.eq (builtins.match "/nix/store/[a-z0-9]+-vaudit-[^/]+/bin/vaudit" (builtins.head args) != null) true;
    startsAtBoot = assay.eq service.wantedBy ["multi-user.target"];

    # A daemon on vaudit's own Schedule, every five minutes: no systemd timer drives it.
    daemonNotOnce = assay.eq (builtins.elem "--once" args) false;
    everyFiveMinutes = assay.eq (argAfter "--interval") "5m";
    noTimer = assay.eq (cfg.systemd.timers ? vaudit) false;
    restartsAlways = assay.eq sc.Restart "always";

    # Its inputs and outputs.
    readsAuditdsLog = assay.eq (argAfter "--log-dir") "/var/log/audit";
    readsTheJournalWithSystemdsJournalctl = assay.eq (lib.hasSuffix "/bin/journalctl" (argAfter "--journalctl")) true;
    writesTheTextfileDir = assay.eq (argAfter "--textfile-dir") dir;
    boundedStore = assay.eq [(argAfter "--retention-days") (argAfter "--max-store-bytes")] ["400" "67108864"];
    namesTheHost = assay.eq (argAfter "--host") cfg.networking.hostName;
    clearsItsFilesOnStop = assay.eq (lib.hasInfix "${dir}/vaudit.prom ${dir}/vaudit.json" sc.ExecStopPost) true;

    # Every rule key the STIG controls set maps to exactly the controls that set it, and
    # the map is what vaudit is given.
    controlsAreTheStigsKeys = assay.eq cfg.features.security.vaudit.controls stigKeys;
    elevenKeys = assay.eq (builtins.length (builtins.attrNames stigKeys)) 11;
    passesEveryKey =
      assay.eq (argsAfter "--control") (lib.mapAttrsToList (k: ids: lib.escapeShellArg "${k}=${lib.concatStringsSep "," ids}") stigKeys);

    # Least privilege: a dynamic user, one capability (read past DAC), and a namespace in
    # which that capability reaches the audit log and the journal, not /etc/shadow, the
    # ssh keys, /var/lib or /boot.
    dynamicUser = assay.eq [sc.DynamicUser sc.User sc.Group] [true "vaudit" "vaudit"];
    oneCapability = assay.eq [sc.AmbientCapabilities sc.CapabilityBoundingSet sc.NoNewPrivileges] [["CAP_DAC_READ_SEARCH"] ["CAP_DAC_READ_SEARCH"] true];
    emptyTrees = assay.eq sc.TemporaryFileSystem ["/etc:ro" "/var:ro" "/run:ro" "/srv:ro" "/mnt:ro" "/media:ro" "/opt:ro" "/nix/var:ro"];
    boundBackReadOnly = assay.eq sc.BindReadOnlyPaths ["/var/log/audit" "-/var/log/journal" "-/run/log/journal" "/etc/passwd" "/etc/group" "-/etc/machine-id"];
    writesOnlyTheTextfileDir = assay.eq [sc.BindPaths (sc.ReadWritePaths or [])] [[dir] []];
    privateState = assay.eq [sc.StateDirectory sc.StateDirectoryMode] ["vaudit" "0700"];
    bootHidden = assay.eq [sc.InaccessiblePaths sc.ProtectHome sc.ProtectSystem] [["-/boot" "-/efi"] true "strict"];
    boundedMemory = assay.eq [sc.MemoryHigh sc.MemoryMax] ["256M" "512M"];
    noNetwork = assay.eq [sc.PrivateNetwork sc.IPAddressDeny sc.RestrictAddressFamilies] [true "any" ["AF_UNIX"]];
    textfileGroup = assay.eq [sc.SupplementaryGroups sc.UMask] [["prometheus-textfile"] "0022"];

    # No STIG control is weakened to make the log readable: the audit settings and the
    # tmpfiles modes on /var/log/audit are the same with vaudit as without it (V-268110 to
    # V-268114), and vaudit sets no auditd option of its own.
    auditdSettingsUnchanged = assay.eq stigWithVaudit.security.auditd.settings stig.security.auditd.settings;
    auditLogModesUnchanged = assay.eq (auditPaths stigWithVaudit) (auditPaths stig);
    logStaysRootOnly = assay.eq [stig.security.auditd.settings.log_group (auditPaths stig)] ["root" ["z /var/log/audit/audit.log 0600 root root -" "d /var/log/audit 0700 root root -"]];

    # It needs auditd, and says so.
    requiresAuditd =
      assay.eq (builtins.any (a: !a.assertion) (nixos.eval {modules = [./default.nix];}).assertions) true;

    # Freshness through vhealth: the metrics at most an hour old.
    freshnessProbe = assay.eq [cfg.features.nix.vhealth.probes.vaudit-metrics.path cfg.features.nix.vhealth.probes.vaudit-metrics.maxAge] ["${dir}/vaudit.prom" 3600];
  }
