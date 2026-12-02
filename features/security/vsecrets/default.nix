# vsecrets (rust/tools/vsecrets, #368, ADR-0015): the lifecycle of the secrets sops-nix
# delivers. sops-nix stays the delivery mechanism; this says what it does not.
#
#   declared  every key of every sops file has an entry in the lifecycle file next to it
#             (secrets/<file>.lifecycle.nix): purpose, created, last rotated, a rotation
#             interval and/or an expiry, and who besides root may read it once decrypted.
#             secrets/lifecycle.assay.nix (CI) refuses a key without one.
#   manifest  built here from the evaluated host: the sops files this host decrypts (their
#             encrypted copies, for key names and sops metadata), every sops.secrets and
#             sops.templates entry (owner, group, mode, path; which secrets a template is
#             rendered from), every systemd service's User, Group, SupplementaryGroups,
#             DynamicUser, LoadCredential and EnvironmentFile, and every user's groups. No
#             value: there is none to have. /etc/vsecrets/manifest.json.
#   audit     `vsecrets audit` runs in the host's build (system.checks): a key with no
#             declaration, a stale or malformed one, or an installed secret readable by a
#             principal not in its `readers` (or not readable by one that is) fails the build.
#   watch     the vsecrets service reruns the audit every `interval` on its id_effect
#             Schedule, with the clock: vsecrets.prom (node_exporter textfile) and
#             vsecrets.json. Prometheus' SecretRotationDue (within `warn`), SecretRotationOverdue,
#             SecretAccessMismatch and SecretUndeclared (features/monitoring/prometheus) go
#             through Alertmanager to ntfy `fleet-alerts` (features/monitoring/alerting).
#
# Privilege: a DynamicUser with no capability and no network. It reads the manifest and the
# encrypted sops files from the store, and writes only its two files in the textfile
# directory. It never reads /run/secrets, a host key or an age identity.
#
# Rollback: `features.security.vsecrets.enable = lib.mkForce false;` on the host. The CI
# check (secrets/lifecycle.assay.nix) is independent of it.
#
# Probe (no root):
#   vsecrets report --manifest /etc/vsecrets/manifest.json | jq '.counts'
#   grep -E '^vsecrets_(secret_overdue|secrets_undeclared|secret_access_mismatch)' \
#     /var/lib/prometheus-node-exporter-text/vsecrets.prom
{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.features.security.vsecrets;
  vsecrets = pkgs.callPackage ../../../rust/tools/vsecrets/default.nix {};
  lifecycle = import ../../../secrets/lifecycle.nix;
  inherit (config.networking) hostName;
  textfileDir = "/var/lib/prometheus-node-exporter-text";
  group = "prometheus-textfile";

  files = lifecycle.forHost hostName;
  # The encrypted file alone in the store (not the whole repository it sits in).
  stored = f:
    builtins.path {
      inherit (f) path;
      name = "sops-" + builtins.replaceStrings ["/"] ["-"] f.name;
    };
  # A sops.secrets entry's file, as the repository names it.
  fileName = sopsFile: let
    match = builtins.filter (f: toString f.path == toString sopsFile) lifecycle.all;
  in
    if match == []
    then toString sopsFile
    else (builtins.head match).name;
  orEmpty = v:
    if v == null
    then ""
    else toString v;

  secrets = lib.mapAttrsToList (attr: s: {
    name = attr;
    inherit (s) key mode;
    file = fileName s.sopsFile;
    inherit (s) path;
    owner = orEmpty s.owner;
    group = orEmpty s.group;
  }) (config.sops.secrets or {});

  templates = lib.mapAttrsToList (_: t: {
    inherit (t) name path mode;
    owner = orEmpty t.owner;
    group = orEmpty t.group;
    secrets = builtins.filter (n: lib.hasInfix config.sops.placeholder.${n} t.content) (builtins.attrNames (config.sops.secrets or {}));
  }) (config.sops.templates or {});

  asList = v:
    if v == null
    then []
    else lib.toList v;
  # `id:path` (LoadCredential) -> path.
  credentialPath = c: let
    m = builtins.match "[^:]*:(.*)" (toString c);
  in
    if m == null
    then toString c
    else builtins.head m;
  # `-path` (EnvironmentFile, optional) -> path.
  environmentPath = e: lib.removePrefix "-" (toString e);

  # Every service but this one (whose ExecStart carries the manifest).
  units = lib.mapAttrsToList (n: svc: let
    sc = svc.serviceConfig;
  in {
    name = "${n}.service";
    user = orEmpty (sc.User or null);
    group = orEmpty (sc.Group or null);
    supplementaryGroups = map toString (asList (sc.SupplementaryGroups or null));
    dynamicUser = sc.DynamicUser or false;
    credentials = map credentialPath (asList (sc.LoadCredential or null));
    environmentFiles = map environmentPath (asList (sc.EnvironmentFile or null));
  }) (lib.filterAttrs (n: svc: n != "vsecrets" && svc.enable) config.systemd.services);

  groupsOf = name:
    builtins.attrNames (lib.filterAttrs (_: g: builtins.elem name (g.members or [])) config.users.groups);
  users =
    lib.mapAttrsToList (n: u: {
      name = n;
      group = orEmpty u.group;
      groups = lib.unique (u.extraGroups ++ groupsOf n);
    })
    config.users.users;

  manifestData = {
    host = hostName;
    files =
      map (f: {
        inherit (f) name;
        path = "${stored f}";
        declared = lifecycle.declaredOf f;
      })
      files;
    inherit secrets templates units users;
  };
  manifest = pkgs.writeText "vsecrets-manifest-${hostName}.json" (builtins.toJSON manifestData);

  # The clockless audit, in the build: a declaration fault or an access mismatch fails it.
  audit = pkgs.runCommand "vsecrets-audit-${hostName}" {} ''
    ${vsecrets}/bin/vsecrets audit --manifest ${manifest} 2> $out || { cat $out >&2; exit 1; }
  '';
in {
  imports = [
    ../../../common/vhealth-probes.nix
    ../../monitoring/textfile-collector.nix
  ];

  options.features.security.vsecrets = {
    interval = lib.mkOption {
      type = lib.types.strMatching "[0-9]+[smhdw]?";
      default = "1h";
      description = "How often the audit runs (vsecrets' id_effect Schedule).";
    };
    warn = lib.mkOption {
      type = lib.types.strMatching "[0-9]+[smhdw]?";
      default = "30d";
      description = "How far ahead a rotation or expiry date counts as due soon.";
    };
    manifest = lib.mkOption {
      type = lib.types.package;
      readOnly = true;
      default = manifest;
      description = "The host's vsecrets manifest (names, wiring and declarations; no value).";
    };
    manifestData = lib.mkOption {
      type = lib.types.attrs;
      readOnly = true;
      default = manifestData;
      description = "What the manifest holds, as Nix (for tests).";
    };
  };

  config = {
    environment.systemPackages = [vsecrets];
    environment.etc."vsecrets/manifest.json".source = manifest;
    system.checks = [audit];

    features.nix.vhealth.probes.vsecrets-metrics = {
      type = "file";
      path = "${textfileDir}/vsecrets.prom";
      maxAge = 24 * 3600;
      critical = false;
      description = "vsecrets' textfile metrics are at most a day old";
    };

    systemd.services.vsecrets = {
      description = "vsecrets: rotation, expiry and readers of the sops-nix secrets (#368)";
      wantedBy = ["multi-user.target"];
      serviceConfig = {
        Type = "simple";
        ExecStart = lib.escapeShellArgs ["${vsecrets}/bin/vsecrets" "watch" "--manifest" "${manifest}" "--interval" cfg.interval "--warn" cfg.warn "--textfile-dir" textfileDir "--report" "${textfileDir}/vsecrets.json"];
        ExecStopPost = "${pkgs.coreutils}/bin/rm -f ${textfileDir}/vsecrets.prom ${textfileDir}/vsecrets.json";
        Restart = "always";
        RestartSec = "30s";

        DynamicUser = true;
        User = "vsecrets";
        Group = "vsecrets";
        SupplementaryGroups = [group];
        UMask = "0022";
        CapabilityBoundingSet = [""];
        AmbientCapabilities = [""];
        NoNewPrivileges = true;
        Nice = 10;

        ProtectSystem = "strict";
        ReadWritePaths = [textfileDir];
        ProtectHome = true;
        PrivateTmp = true;
        PrivateDevices = true;
        PrivateNetwork = true;
        IPAddressDeny = "any";
        RestrictAddressFamilies = ["AF_UNIX"];
        # /run/secrets is never read; make it unreachable as well.
        InaccessiblePaths = ["-/run/secrets" "-/run/secrets.d" "-/run/secrets-for-users" "-/etc/ssh"];
        ProtectProc = "invisible";
        ProcSubset = "pid";
        ProtectKernelTunables = true;
        ProtectKernelModules = true;
        ProtectKernelLogs = true;
        ProtectControlGroups = true;
        ProtectClock = true;
        ProtectHostname = true;
        RestrictNamespaces = true;
        RestrictRealtime = true;
        RestrictSUIDSGID = true;
        LockPersonality = true;
        MemoryDenyWriteExecute = true;
        SystemCallArchitectures = "native";
        SystemCallFilter = ["@system-service" "~@privileged" "~@resources"];
        SystemCallErrorNumber = "EPERM";
      };
    };
  };
}
