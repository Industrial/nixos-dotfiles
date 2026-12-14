# Secrets with sops-nix (#340, ADR-0012).
#
# sops-nix is adopted upstream and used as it is; this feature only imports its module
# and fixes the fleet's choices:
#   - each host decrypts with its own ed25519 ssh host key, which sops-nix converts to an
#     age identity (the default `sops.age.sshKeyPaths`, from services.openssh.hostKeys).
#     No key material is added to any host.
#   - age only: the rsa host key is not imported as a GPG key.
#   - a host's secrets live in secrets/hosts/<hostname>.json (sops JSON, so Nix can read
#     the recipients and prove every value is encrypted), encrypted to the operator
#     keys and that host's recipient (.sops.yaml, generated from common/fleet.nix). A host
#     without such a file (huginn) declares no secret and the feature is inert there.
#
# With no secret declared sops-nix adds nothing to the system: its activation script,
# its systemd unit and its users step are all under `secrets != {}` upstream, so turning
# this on everywhere does not change a host's closure.
#
# The operator's password (#341, ADR-0013): `operatorPassword.enable` makes the operator's
# login hash `operator-password-hash` (written by bin/set-operator-password), from the
# host's own file if it has the key, else from secrets/shared.json. It is off on every host
# until the owner has written the secret; the assertion refuses to turn it on before that.
#
# The vbump GitHub App's key for equilibrium (features/nix/equilibrium): `vbump-app-key` in
# the host's own file. Where it exists and equilibrium is on, it is decrypted root-only and
# becomes `features.nix.equilibrium.app.privateKeyFile`; absent, equilibrium stays inert.
#
# Rollback: `features.security.sops.enable = lib.mkForce false;` on the host.
{
  config,
  inputs,
  lib,
  options,
  settings,
  ...
}: let
  cfg = config.features.security.sops;
  inherit (config.networking) hostName;
  fleet = import ../../../common/fleet.nix;
  hostFile = ../../../secrets/hosts + "/${hostName}.json";
  sharedFile = ../../../secrets/shared.json;
  hasHostFile = builtins.pathExists hostFile;

  # The operator's password hash (#341). Keys of a sops JSON file are plaintext, so whether
  # the owner has written the secret is known at evaluation, without decrypting anything.
  passwordKey = "operator-password-hash";
  hasPasswordKey = file: builtins.pathExists file && (lib.importJSON file) ? ${passwordKey};
  # A per-host value (bin/set-operator-password --host) beats the shared one.
  passwordFile =
    if hasPasswordKey hostFile
    then hostFile
    else sharedFile;
  isSopsHost = lib.elem hostName fleet.sopsHosts;

  # The host's Nix store signing key (#342): `nix-store-signing-key` in its own file only,
  # never shared. Delivered while features.hardening.storeSigning is on (features/nixos/users).
  storeKey = "nix-store-signing-key";
  hasStoreKey = hasHostFile && (lib.importJSON hostFile) ? ${storeKey};
  signingOn = config.features.hardening.storeSigning.enable or false;
  # vci's build-provenance key (#376): `vci-attest-key` in the host's own file only, delivered
  # where vci runs (the cache host).
  attestKey = "vci-attest-key";
  hasAttestKey = hasHostFile && (lib.importJSON hostFile) ? ${attestKey};
  vciOn = config.features.nix.vci.enable or false;
  # The vbump GitHub App's private key for equilibrium's token: `vbump-app-key` in the
  # host's own file only, delivered where features/nix/equilibrium is on.
  appKey = "vbump-app-key";
  hasAppKey = hasHostFile && (lib.importJSON hostFile) ? ${appKey};
  equilibriumOn = config.features.nix.equilibrium.enable or false;
  storeKeyFileIsOverridden = options.features.security.sops.storeSigningKey.sopsFile.highestPrio < (lib.mkOptionDefault null).priority;
  # A VM test points sopsFile at a fixture (a build output, unreadable at evaluation).
  passwordFileIsOverridden = options.features.security.sops.operatorPassword.sopsFile.highestPrio < (lib.mkOptionDefault null).priority;
in {
  imports = [inputs.sops-nix.nixosModules.sops];

  options.features.security.sops = {
    canary.enable = lib.mkEnableOption ''
      the canary secret: `canary` from this host's secrets file, decrypted to
      /run/secrets/canary, owned by the operator with mode 0400. It proves decryption at
      activation end to end and is read by nothing; no unit is restarted for it'';

    operatorPassword = {
      enable = lib.mkEnableOption ''
        the operator's login password from sops (#341): `operator-password-hash` (a yescrypt
        hash, written by bin/set-operator-password) is decrypted to
        /run/secrets-for-users/ before users are created and becomes the operator's
        `hashedPasswordFile`. With the perl user manager (mutable users) it applies when the
        account is created; under userborn it is applied at every activation. See
        docs/runbooks/secrets.md, "The operator's password"'';

      sopsFile = lib.mkOption {
        type = lib.types.path;
        default = passwordFile;
        defaultText =
          lib.literalExpression ''
            secrets/hosts/<hostName>.json if it has `operator-password-hash`, else secrets/shared.json'';
        description = "The sops file holding `operator-password-hash`.";
      };
    };

    storeSigningKey.sopsFile = lib.mkOption {
      type = lib.types.nullOr lib.types.path;
      default =
        if hasStoreKey
        then hostFile
        else null;
      defaultText = lib.literalExpression "secrets/hosts/<hostName>.json if it has `${storeKey}`, else null";
      description = ''
        The sops file holding this host's Nix store signing key (`${storeKey}`, #342). While
        features.hardening.storeSigning is on, it is decrypted to /run/secrets (root, 0400)
        and becomes `storeSigning.secretKeyFile`.'';
    };
  };

  config = lib.mkMerge [
    {
      sops.gnupg.sshKeyPaths = [];
      sops.defaultSopsFormat = "json";
      sops.defaultSopsFile = lib.mkIf hasHostFile hostFile;

      assertions = [
        {
          # Keyed on the option, not the file: a VM test points defaultSopsFile at a fixture.
          assertion = !cfg.canary.enable || options.sops.defaultSopsFile.isDefined;
          message = "features.security.sops.canary needs secrets/hosts/${hostName}.json.";
        }
        {
          # The guard against a lock-out: under userborn a missing hashedPasswordFile fails
          # the whole user database, so the option is refused until the value exists for
          # this host (ADR-0013).
          assertion =
            !cfg.operatorPassword.enable
            || passwordFileIsOverridden
            || (isSopsHost && hasPasswordKey passwordFile);
          message = ''
            features.security.sops.operatorPassword needs `${passwordKey}` in
            secrets/shared.json or secrets/hosts/${hostName}.json, and ${hostName} must be a
            sops host (an ageRecipient in common/fleet.nix). The owner writes it with
            bin/set-operator-password (docs/runbooks/secrets.md, "The operator's password").'';
        }
        {
          # Key before signing (#342): signing on a host whose key cannot arrive is refused
          # at evaluation, unless the key path was pointed elsewhere on purpose.
          assertion =
            !signingOn
            || storeKeyFileIsOverridden
            || (isSopsHost && hasStoreKey)
            || config.features.hardening.storeSigning.secretKeyFile != "/run/secrets/${storeKey}";
          message = ''
            features.hardening.storeSigning needs `${storeKey}` in secrets/hosts/${hostName}.json
            (and ${hostName} must be a sops host), or an explicit storeSigning.secretKeyFile.
            See docs/adr/0007-fleet-security-baseline.md, "Runbook: store-path signing".'';
        }
      ];

      sops.secrets.canary = lib.mkIf cfg.canary.enable {
        owner = settings.username;
        mode = "0400";
      };
    }

    (lib.mkIf (signingOn && cfg.storeSigningKey.sopsFile != null) {
      # Root-owned, 0400 (the sops-nix defaults, stated). nix-daemon reads it as root, and
      # vpush gets it as a systemd credential.
      sops.secrets.${storeKey} = {
        inherit (cfg.storeSigningKey) sopsFile;
        owner = "root";
        mode = "0400";
        # A key that arrives or changes reaches the daemon (which reads secret-key-files at
        # start) and nix-signing-conf, which runs again before it (features/nixos/users).
        restartUnits = ["nix-daemon.service"];
      };
      # At sops-nix's default path, /run/secrets/${storeKey}: storeSigning.secretKeyFile's
      # default (features/nixos/users), so neither module sets the other's options.
    })

    (lib.mkIf (vciOn && hasAttestKey) {
      # Root-owned, 0400: vci reads it only through LoadCredential (features/nix/vci).
      sops.secrets.${attestKey} = {
        owner = "root";
        mode = "0400";
        restartUnits = ["vci.service"];
      };
    })
    # Where vci's module is imported (every fleet host; not every test node).
    (lib.optionalAttrs (options ? features && options.features ? nix && options.features.nix ? vci) {
      features.nix.vci.attest.keyFile = lib.mkIf (vciOn && hasAttestKey) config.sops.secrets.${attestKey}.path;
    })

    (lib.mkIf (equilibriumOn && hasAppKey) {
      # Root-owned, 0400: only equilibrium-token reads it, through LoadCredential
      # (features/nix/equilibrium); the operator, whom equilibrium runs as, never does.
      sops.secrets.${appKey} = {
        owner = "root";
        mode = "0400";
        restartUnits = ["equilibrium-token.service"];
      };
    })
    # Where equilibrium's module is imported (every fleet host; not every test node).
    (lib.optionalAttrs (options ? features && options.features ? nix && options.features.nix ? equilibrium) {
      features.nix.equilibrium.app.privateKeyFile = lib.mkIf (equilibriumOn && hasAppKey) (lib.mkDefault config.sops.secrets.${appKey}.path);
    })

    (lib.mkIf cfg.operatorPassword.enable {
      # Root-owned (neededForUsers allows nothing else), under /run/secrets-for-users.
      sops.secrets.${passwordKey} = {
        inherit (cfg.operatorPassword) sopsFile;
        neededForUsers = true;
      };
      users.users.${settings.username}.hashedPasswordFile = config.sops.secrets.${passwordKey}.path;

      # Under userborn (systemd activation) upstream orders the for-users unit before
      # systemd-sysusers.service, which userborn.service only aliases. Say userborn by name,
      # and join sysinit-reactivation.target as the regular unit does, so a live switch
      # decrypts again before userborn re-reads the file (features/security/sops/
      # test-operator-password.nix proves both).
      systemd.services.sops-install-secrets-for-users = lib.mkIf config.services.userborn.enable {
        wantedBy = ["userborn.service"];
        requiredBy = ["sysinit-reactivation.target"];
        before = ["userborn.service" "sysinit-reactivation.target"];
      };
    })
  ];
}
