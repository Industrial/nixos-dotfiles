# Colocated suite for features/security/sops (#340).
#
# Evaluates the module in a real NixOS system (sops-nix resolved from flake.lock), so the
# claims are about what a host ends up with: inert with no secret declared, age-only
# with the ed25519 host key, and the canary refused on a host that has no secrets file.
let
  assay = import ./../../../common/assay/default.nix;
  nixos = import ../../../common/assay/nixos.nix;
  inherit (nixos) lib;

  ssh = {services.openssh.enable = true;};
  eval = extra: nixos.eval {modules = [./default.nix ssh] ++ extra;};
  baseline = nixos.eval {modules = [ssh];};

  inert = eval [];
  # A host with no secrets/hosts/<name>.yaml that asks for the canary anyway.
  canaryNoFile = eval [
    {
      networking.hostName = "no-such-host";
      features.security.sops.canary.enable = true;
    }
  ];
  # The operator's password (#341), asked for where the secret does not exist yet: on a sops
  # host whose files hold no `operator-password-hash`, and on a host that is no sops host.
  passwordOn = host:
    eval [
      {
        networking.hostName = host;
        features.security.sops.operatorPassword.enable = true;
      }
    ];
  # As a VM test does: the file pointed at a fixture.
  passwordFixture = eval [
    {
      features.security.sops.operatorPassword = {
        enable = true;
        sopsFile = "/nix/store/fixture-secrets.json";
      };
      # The operator account, as features/nixos/users declares it on a host.
      users.users.tom.isNormalUser = true;
    }
  ];
  # The store signing key (#342), with the real users module that declares storeSigning.
  signingOn = host:
    eval [
      ../../nixos/users/default.nix
      {
        networking.hostName = host;
        features.hardening.storeSigning.enable = true;
      }
    ];
  signingOff = eval [../../nixos/users/default.nix {networking.hostName = "muninn";}];
  # equilibrium's app key (`vbump-app-key`): on drakkar, with the feature on (its switch
  # declared as lib/features.nix does) and off. No host's file has the key yet.
  equilibriumOn = on:
    nixos.eval {
      inputs.equilibrium.packages.x86_64-linux.default = {
        type = "derivation";
        name = "equilibrium-stub";
        outPath = "/nix/store/00000000000000000000000000000000-equilibrium-stub";
      };
      modules = [
        ./default.nix
        ssh
        ../../nix/equilibrium/default.nix
        {
          options.features.nix.equilibrium.enable = lib.mkEnableOption "equilibrium";
          config = {
            networking.hostName = "drakkar";
            features.nix.equilibrium = {
              enable = on;
              repos = [{github = "Industrial/equilibrium";}];
            };
          };
        }
      ];
    };
  hostHasAppKey = (lib.importJSON ../../../secrets/hosts/drakkar.json) ? vbump-app-key;
  refusesSigning = cfg: lib.any (m: lib.hasPrefix "features.hardening.storeSigning needs" m) (failed cfg);
  passwordUsers = cfg: lib.mapAttrs (_: u: u.hashedPasswordFile) (lib.filterAttrs (_: u: u.hashedPasswordFile != null) cfg.users.users);
  failed = cfg: map (a: a.message) (lib.filter (a: !a.assertion) cfg.assertions);
  refusesPassword = cfg: lib.any (m: lib.hasPrefix "features.security.sops.operatorPassword needs" m) (failed cfg);
in
  assay.suite "sops" {
    # Inert: no secret, and none of sops-nix's activation paths is in the system.
    declaresNoSecret = assay.eq inert.sops.secrets {};
    noActivationSnippet = assay.eq (lib.attrNames inert.system.activationScripts) (lib.attrNames baseline.system.activationScripts);
    noInstallUnit = assay.eq (inert.systemd.services ? sops-install-secrets) false;
    sameUnitsAsWithout = assay.eq (lib.attrNames inert.systemd.services) (lib.attrNames baseline.systemd.services);

    # Decrypts with the ed25519 host key, as age; the rsa host key is not a GPG key.
    ageFromEd25519HostKey = assay.eq inert.sops.age.sshKeyPaths ["/etc/ssh/ssh_host_ed25519_key"];
    noGpg = assay.eq inert.sops.gnupg.sshKeyPaths [];
    canaryOffByDefault = assay.eq inert.features.security.sops.canary.enable false;

    # The canary needs the host's secrets file; without one the evaluation says so.
    canaryNeedsHostFile =
      assay.eq (failed canaryNoFile)
      ["features.security.sops.canary needs secrets/hosts/no-such-host.json."];

    # The operator's password (#341): off by default, so no host's users change.
    passwordOffByDefault = assay.eq inert.features.security.sops.operatorPassword.enable false;
    noPasswordFileByDefault = assay.eq (passwordUsers inert) {};
    # Refused on a host that cannot decrypt shared.json (huginn). Accepted on the sops hosts
    # since the owner wrote `operator-password-hash` into secrets/shared.json (#341); before
    # that it was refused on all four.
    passwordNeedsTheSecret = assay.eq (map (h: refusesPassword (passwordOn h)) ["muninn" "drakkar" "mimir" "huginn"]) [false false false true];
    # Where it applies: the operator's hashedPasswordFile, decrypted before users, root-owned.
    passwordFromFixtureEvaluates = assay.eq (failed passwordFixture) [];
    passwordIsTheOperators =
      assay.eq (passwordUsers passwordFixture) {tom = "/run/secrets-for-users/operator-password-hash";};
    passwordSecretAsDeclared = assay.eq {inherit (passwordFixture.sops.secrets.operator-password-hash) neededForUsers uid mode sopsFile;} {
      neededForUsers = true;
      uid = 0;
      mode = "0400";
      sopsFile = "/nix/store/fixture-secrets.json";
    };
    # The perl path: decrypted by an activation step that `users` waits for.
    passwordDecryptsBeforeUsers =
      assay.eq (lib.elem "setupSecretsForUsers" passwordFixture.system.activationScripts.users.deps) true;

    # The store signing key (#342): inert while signing is off; on, refused where the key
    # cannot arrive (huginn has no secrets file), and decrypted root 0400 from the host's
    # own file, at the path nix.conf's fragment names, before that fragment is written.
    signingKeyInertWhenOff = assay.eq (signingOff.sops.secrets ? nix-store-signing-key) false;
    signingNeedsTheKey = assay.eq (map (h: refusesSigning (signingOn h)) ["muninn" "drakkar" "mimir" "huginn"]) [false false false true];
    signingKeyAsDeclared = assay.eq (map (h: let
      s = (signingOn h).sops.secrets.nix-store-signing-key;
    in [s.owner s.mode s.path (baseNameOf s.sopsFile)]) ["muninn" "drakkar" "mimir"])
    (map (h: ["root" "0400" "/run/secrets/nix-store-signing-key" "${h}.json"]) ["muninn" "drakkar" "mimir"]);
    signingKeyIsTheConfiguredFile =
      assay.eq (signingOn "muninn").features.hardening.storeSigning.secretKeyFile (signingOn "muninn").sops.secrets.nix-store-signing-key.path;
    # equilibrium's app key: declared, and the feature's key file, only where the host's
    # file has `vbump-app-key` and the feature is on; never with the feature off.
    appKeyOnlyWhenPresent = assay.eq (map (on: let
      c = equilibriumOn on;
    in [(c.sops.secrets ? vbump-app-key) (c.features.nix.equilibrium.app.privateKeyFile != null)]) [true false])
    [[hostHasAppKey hostHasAppKey] [false false]];
    appKeyAsDeclared = assay.eq (
      if hostHasAppKey
      then let
        s = (equilibriumOn true).sops.secrets.vbump-app-key;
      in [s.owner s.mode s.restartUnits (equilibriumOn true).features.nix.equilibrium.app.privateKeyFile]
      else ["root" "0400" ["equilibrium-token.service"] "/run/secrets/vbump-app-key"]
    ) ["root" "0400" ["equilibrium-token.service"] "/run/secrets/vbump-app-key"];
    signingKeyRestartsTheDaemon =
      assay.eq (signingOn "muninn").sops.secrets.nix-store-signing-key.restartUnits ["nix-daemon.service"];
  }
