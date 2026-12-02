# Colocated suite for features/security/vsecrets/default.nix (#368): the manifest a host's
# secrets are audited from (names, wiring, declarations; no value), the audit in the build,
# and the sandboxed service that exports the metrics. Evaluated as mimir, with the sops
# feature (the host's secrets) and Grafana (an owned secret read by a unit) alongside.
let
  assay = import ../../../common/assay/default.nix;
  nixos = import ../../../common/assay/nixos.nix;
  inherit (nixos) lib;

  cfg = nixos.eval {
    modules = [
      ./default.nix
      ../sops/default.nix
      ../../monitoring/grafana
      {
        networking.hostName = "mimir";
        features.security.sops.canary.enable = true;
        users.users.tom.isNormalUser = true;
        features.security.sops.operatorPassword.enable = true;
      }
    ];
    settings.hostname = "mimir";
  };
  m = cfg.features.security.vsecrets.manifestData;
  secret = name: lib.findFirst (s: s.name == name) null m.secrets;
  unit = name: lib.findFirst (u: u.name == name) null m.units;
  sc = cfg.systemd.services.vsecrets.serviceConfig;
  args = lib.splitString " " sc.ExecStart;
in
  assay.suite "vsecrets-feature" {
    # The files mimir decrypts, each with what is declared for its keys.
    manifestNamesTheHostsFiles = assay.eq (map (f: f.name) m.files) ["secrets/hosts/mimir.json" "secrets/shared.json"];
    manifestCarriesTheDeclarations = assay.eq (lib.sort (a: b: a < b) (builtins.attrNames (builtins.head m.files).declared)) (lib.sort (a: b: a < b) (builtins.filter (k: k != "sops") (builtins.attrNames (lib.importJSON ../../../secrets/hosts/mimir.json))));
    # Each encrypted file is copied alone, not the repository around it.
    filesAreCopiedAlone = assay.eq (map (f: builtins.match "/nix/store/[a-z0-9]+-sops-secrets-.*\\.json" f.path != null) m.files) [true true];
    # sops-nix's view of an installed secret: owner, group, mode, path, file.
    secretsCarryTheirWiring = assay.eq (secret "grafana-secret-key") {
      name = "grafana-secret-key";
      key = "grafana-secret-key";
      file = "secrets/hosts/mimir.json";
      path = "/run/secrets/grafana-secret-key";
      owner = "grafana";
      group = "grafana";
      mode = "0400";
    };
    # A secret with no owner is root's.
    rootIsTheEmptyOwner = assay.eq [(secret "operator-password-hash").owner (secret "operator-password-hash").file] ["" "secrets/shared.json"];
    # systemd's view: who a unit runs as.
    unitsCarryTheirUsers = assay.eq [(unit "grafana.service").user (unit "grafana.service").dynamicUser] ["grafana" false];
    # The service itself is left out (its ExecStart carries the manifest).
    leavesItselfOut = assay.eq (unit "vsecrets.service") null;
    usersCarryTheirGroups = assay.eq (lib.findFirst (u: u.name == "grafana") null m.users).group "grafana";

    # The clockless audit is part of the host's build.
    auditInTheBuild = assay.eq (builtins.any (c: lib.hasPrefix "vsecrets-audit-mimir" c.name) cfg.system.checks) true;
    manifestInEtc = assay.eq (cfg.environment.etc ? "vsecrets/manifest.json") true;

    # The service: watch, hourly, both outputs in the textfile directory.
    watchesHourly = assay.eq [(builtins.elemAt args 1) (builtins.elemAt args 5)] ["watch" "1h"];
    publishesToTheTextfileDirectory =
      assay.eq (lib.sublist 8 4 args) ["--textfile-dir" "/var/lib/prometheus-node-exporter-text" "--report" "/var/lib/prometheus-node-exporter-text/vsecrets.json"];
    # Least privilege: a dynamic user, no capability, no network, no way to /run/secrets.
    dynamicUserNoCapabilities = assay.eq [sc.DynamicUser sc.CapabilityBoundingSet sc.AmbientCapabilities sc.NoNewPrivileges] [true [""] [""] true];
    noNetwork = assay.eq [sc.PrivateNetwork sc.IPAddressDeny sc.RestrictAddressFamilies] [true "any" ["AF_UNIX"]];
    secretsUnreachable = assay.eq (builtins.elem "-/run/secrets" sc.InaccessiblePaths && builtins.elem "-/etc/ssh" sc.InaccessiblePaths) true;
    writesOnlyTheTextfileDirectory = assay.eq [sc.ProtectSystem sc.ReadWritePaths] ["strict" ["/var/lib/prometheus-node-exporter-text"]];
  }
