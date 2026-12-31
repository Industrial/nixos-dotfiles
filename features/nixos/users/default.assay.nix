# Colocated suite: users, root lock, and the Nix daemon trust boundary (ADR-0007).
#
# Evaluates the module inside a real NixOS system (common/assay/nixos.nix, pinned to the
# flake's nixpkgs), so assertions read the merged configuration rather than the module's
# literal attrset.
let
  assay = import ./../../../common/assay/default.nix;
  nixos = import ../../../common/assay/nixos.nix;
  inherit (nixos) lib;

  settings = {
    hostname = "h";
    username = "alice";
    userdir = "/home/alice";
    userfullname = "Alice";
  };

  evalWith = extra:
    nixos.eval {
      modules = [./default.nix] ++ extra;
      inherit settings;
    };

  default = evalWith [];
  signing = evalWith [
    {
      features.hardening = {
        operatorTrusted = false;
        storeSigning = {
          enable = true;
          publicKeys = ["h-1:AAAA"];
        };
      };
    }
  ];
  rootUnlocked = evalWith [{features.hardening.lockRoot = false;}];
  userborn = evalWith [{features.nixos.users.userborn.enable = true;}];
  untrustedWithoutSigning = evalWith [{features.hardening.operatorTrusted = false;}];
  signingWithoutKeys = evalWith [
    {
      features.hardening.storeSigning = {
        enable = true;
        publicKeys = [];
      };
    }
  ];
  # Signing with the fleet's keys, as a host turns it on (#342).
  fleetSigning = evalWith [{features.hardening.storeSigning.enable = true;}];
  fleet = import ../../../common/fleet.nix;

  failedAssertions = config: builtins.filter (a: !a.assertion) config.assertions;
  failsWith = config: pat:
    builtins.any (a: builtins.match pat a.message != null) (failedAssertions config);
in
  assay.suite "users" {
    username = assay.eq default.users.users.alice.isNormalUser true;
    operatorIsWheel = assay.eq (builtins.elem "wheel" default.users.users.alice.extraGroups) true;
    # NFS authorises by number: uid and the data gid must be identical on every host for
    # mimir's /data ownership to mean the same user on its clients.
    nfsStableIds = assay.eq [default.users.users.alice.uid default.users.groups.data.gid] [1000 1111];

    # Root: locked by declaration, and the old "test" hash is gone.
    rootLocked = assay.eq default.users.users.root.hashedPassword "!";
    rootHasNoInitialHash = assay.eq default.users.users.root.initialHashedPassword null;
    # #341: the operator's "test" initial hash is retired; the module declares no password.
    operatorDeclaresNoPassword =
      assay.eq (map (o: default.users.users.alice.${o}) ["hashedPassword" "hashedPasswordFile" "initialHashedPassword" "initialPassword" "password"])
      [null null null null null];
    lockScriptPresent = assay.eq (default.system.activationScripts ? lockRootPassword) true;
    lockScriptRunsAfterUsers =
      assay.eq default.system.activationScripts.lockRootPassword.deps ["users"];
    # The safety interlock: root is only locked while the operator has a real hash.
    lockScriptGuardsOperator =
      assay.eq
      (builtins.match ".*operator_hash.*usermod -L root.*" default.system.activationScripts.lockRootPassword.text != null)
      true;
    lockIsOptOut = assay.eq (rootUnlocked.system.activationScripts ? lockRootPassword) false;
    optOutLeavesRootUndeclared = assay.eq rootUnlocked.users.users.root.hashedPassword null;

    # Trust: operator stays trusted by default, because remote builds need it (deploy-rs did too, until #256).
    # Membership, not equality: nixpkgs' own ["root"] default merges into the list too.
    operatorTrustedByDefault =
      assay.eq (builtins.elem "alice" default.nix.settings.trusted-users) true;
    onlyWheelMayUseNix = assay.eq default.nix.settings.allowed-users ["@wheel"];
    noSigningKeyByDefault = assay.eq (default.nix.settings ? secret-key-files) false;
    defaultEvaluatesCleanly = assay.eq (failedAssertions default) [];

    # With signing on, the operator leaves trusted-users and fleet keys are trusted.
    signingDropsOperatorTrust =
      assay.eq (builtins.filter (u: u != "root") signing.nix.settings.trusted-users) [];
    # secret-key-files is never in nix.conf itself: nix.conf `!include`s a fragment that the
    # activation writes only while the key exists, so a missing key leaves builds unsigned
    # instead of failing them all (#342).
    signingKeyNotInNixConf = assay.eq (signing.nix.settings ? secret-key-files) false;
    signingIncludesTheFragment =
      assay.eq (lib.hasInfix "!include /run/nix-signing/nix.conf" signing.nix.extraOptions) true;
    noFragmentByDefault = assay.eq (lib.hasInfix "nix-signing" default.nix.extraOptions) false;
    fragmentWrittenBeforeTheDaemon = assay.eq (map (p: lib.hasInfix p signing.systemd.services.nix-signing-conf.script) [
      "key=/run/secrets/nix-store-signing-key"
      "if [ -s \"$key\" ]"
      "secret-key-files = %s"
      "rm -f /run/nix-signing/nix.conf"
    ]) [true true true true];
    noFragmentUnitByDefault = assay.eq (default.systemd.services ? nix-signing-conf) false;
    # Ordered between sops and the daemon, pulled in by every daemon start, and never kept
    # active (so the next start runs it again).
    fragmentUnitOrdering =
      assay.eq (with signing.systemd.services.nix-signing-conf; [after before serviceConfig.Type (serviceConfig.RemainAfterExit or false)])
      [["sops-install-secrets.service"] ["nix-daemon.service"] "oneshot" false];
    daemonPullsTheFragmentIn =
      assay.eq (with signing.systemd.services.nix-daemon; [(lib.elem "nix-signing-conf.service" wants) (lib.elem "nix-signing-conf.service" after)]) [true true];
    daemonRestartsOnAnotherKeyPath =
      assay.eq (lib.elem "/run/secrets/nix-store-signing-key" signing.systemd.services.nix-daemon.restartTriggers) true;
    keyFileIsTheSopsPath =
      assay.eq signing.features.hardening.storeSigning.secretKeyFile "/run/secrets/nix-store-signing-key";
    # The fleet's public halves are the default, and they are the three sops hosts'.
    publicKeysDefaultToTheFleet =
      assay.eq fleetSigning.features.hardening.storeSigning.publicKeys fleet.storeKeys;
    fleetSigningTrustsEveryStoreKey =
      assay.eq (lib.all (k: builtins.elem k fleetSigning.nix.settings.trusted-public-keys) fleet.storeKeys) true;
    fleetSigningEvaluatesCleanly = assay.eq (failedAssertions fleetSigning) [];
    signingTrustsFleetKeys =
      assay.eq (builtins.elem "h-1:AAAA" signing.nix.settings.trusted-public-keys) true;
    signingEvaluatesCleanly = assay.eq (failedAssertions signing) [];

    # Interlocks that stop a deploy-breaking combination.
    untrustRequiresSigning = assay.eq (failsWith untrustedWithoutSigning ".*needs features.hardening.storeSigning.enable.*") true;
    signingRequiresKeys = assay.eq (failsWith signingWithoutKeys ".*publicKeys is empty.*") true;

    # userborn (GH-187): off by default; on, it replaces the perl script and root is still
    # locked, by the activation snippet and by a unit that runs once userborn has written
    # /etc/shadow (on a fresh boot the snippet runs first and finds no file).
    userbornOffByDefault = assay.eq default.services.userborn.enable false;
    noLockUnitByDefault = assay.eq (default.systemd.services ? lock-root-password) false;
    userbornOptIn = assay.eq userborn.services.userborn.enable true;
    userbornReplacesPerl = assay.eq userborn.system.activationScripts.users "";
    userbornKeepsLockSnippet = assay.eq (userborn.system.activationScripts ? lockRootPassword) true;
    userbornLocksAfterUserborn =
      assay.eq userborn.systemd.services.lock-root-password.after ["userborn.service"];
    lockToleratesMissingShadow =
      assay.eq (builtins.match ".*if [[] -e /etc/shadow []]; then.*" default.system.activationScripts.lockRootPassword.text != null) true;
    userbornEvaluatesCleanly = assay.eq (failedAssertions userborn) [];
  }
