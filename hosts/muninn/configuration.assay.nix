# Colocated suite for hosts/muninn/configuration.nix — evaluated selection, not source text.
let
  assay = import ../../common/assay/default.nix;
  nixos = import ../../common/assay/nixos.nix;
  features = import ../../lib/features.nix {inherit (nixos) lib;};
  cfg = features.evalSelection {
    modules = [
      ./configuration.nix
      {disabledModules = [./disko.nix ./filesystems.nix ./hardware.nix];}
    ];
  };
  has = f: builtins.elem f (features.enabledFeatures cfg);

  # The STIG posture is read off the full evaluated host, built through lib/mk-host.nix as
  # flake.nix does: the selection above cannot see what a profile's imports switch on.
  mkHost = import ../../lib/mk-host.nix {inputs = nixos.flakeInputs;};
  muninn = mkHost "muninn";
  host = muninn.config;
  # The one-option rollback: the same host with Secure Boot turned off again.
  rolledBack = (muninn.extendModules {modules = [{features.hardening.secureBoot.enable = nixos.lib.mkForce false;}];}).config;
  inherit (host.security) stig;
  manifest = import ../../features/security/stig/lib/manifest.nix;
  accountedFor = stig.implemented ++ builtins.attrNames stig.exclude ++ builtins.attrNames stig.satisfiedExternally;
  sorted = builtins.sort (a: b: a < b);
  # The rendered PAM file of a service matches a regex. `[^\n]*` keeps a match on one line,
  # so a pattern spanning "\n" pins that two lines are adjacent and in that order.
  pamMatches = service: regex: builtins.match regex host.security.pam.services.${service}.text != null;
  faillockPolicy = "deny=3 fail_interval=900";
in
  assay.suite "configuration" {
    # muninn is an Intel laptop (UHD 630); amd.nix would load amdgpu for a GPU it lacks.
    intelGraphics = assay.eq [(has "nixos.graphics.intel") (has "nixos.graphics.amd")] [true false];
    enablesFleetAccess = assay.eq (has "fleet.remote-access") true;
    enablesAi = assay.eq cfg.profiles.ai.enable true;
    # vhealth runs its probes here (#437), and the vhealth user may use the Nix daemon that
    # the STIG profile restricts (allowed-users), or the nix-daemon probe is down.
    vhealthProbesAsAnAllowedNixUser =
      assay.eq [(has "nix.vhealth") (builtins.elem "vhealth" host.nix.settings.allowed-users) (host.environment.etc ? "vhealth/probes.json")] [true true true];
    # The first host with agent microVMs (ADR-0009, #353): 3 slots of 4 GiB, 4 vCPU, the count
    # measured on #649. Model traffic goes through vgateway on tom's live login, as on drakkar.
    enablesAgentVm = let
      a = cfg.features.ai.agent-vm;
    in
      assay.eq [(has "ai.agent-vm") a.operators a.slots a.memory a.vcpu a.gateway.enable a.gateway.credentialUser] [true ["tom"] 3 4096 4 true "tom"];
    # muninn is the monitoring standby for when mimir is down.
    monitoringStandby = assay.eq [(has "monitoring.prometheus") (has "monitoring.grafana")] [true true];
    # vposture runs here first (#347, #351).
    vposture = assay.eq (has "monitoring.vposture") true;
    # vaudit summarises the full audit set here first (#403).
    vaudit = assay.eq (has "security.vaudit") true;
    noRelay = assay.eq (has "fleet.remote-desktop-relay") false;
    # mimir's /data is mounted here too, as on drakkar.
    mountsMimirData = assay.eq (has "storage.nfs-client") true;
    # drakkar's features, minus the games and vci.
    drakkarFeaturesWithoutGames = assay.eq (map has ["cli.vbump" "fleet.vtailnet" "network.vwebbrowser" "nix.vdaemon-proxy" "security.vwatch"]) [true true true true true];
    # Serves its own cache (#437), but is nobody's: no vci, no published cacheKey, not in
    # fleet.binaryCaches, and it still pushes its builds to drakkar's (full host).
    servesItsOwnCacheOnly = let
      n = host.features.nix;
      fleet = import ../../common/fleet.nix;
    in
      assay.eq [n.vcache.enable n.vci.enable n.vpush.enable (fleet.hosts.muninn ? cacheKey) (builtins.elem "muninn" (map (c: c.name) fleet.binaryCaches)) (host.features.nix.vhealth.probes ? vcache)] [true false true false false true];
    noGames = assay.eq (builtins.filter (f: builtins.substring 0 6 f == "games.") (features.enabledFeatures cfg)) [];
    librewolfStaysTheDefaultBrowser = assay.eq host.features.network.vwebbrowser.default false;
    # vdeploy deploys muninn (#437): the vdeploy role, deploy mode, comin gone.
    deploysWithVdeploy =
      assay.eq [(has "nix.vdeploy") host.features.nix.vdeploy.mode (has "fleet.comin") ((import ../../common/fleet.nix).hasRole "vdeploy" "muninn")] [true "deploy" false true];
    # vdeploy keeps the claude-setup submodule at main's pin here (#758).
    syncsClaudeSetup = assay.eq host.features.nix.vdeploy.dotfiles.submodules [".claude-setup"];

    # muninn is the STIG test host (ADR-0008): every one of the 103 controls is configured,
    # excluded in writing, or covered by external evidence, each exactly once.
    enablesStigTestHost = assay.eq (has "security.stig.profiles.test-host") true;
    stigProfileIsTestHost = assay.eq [stig.enable stig.profile] [true "test-host"];
    stigAccountsForExactlyTheManifest = assay.eq (sorted accountedFor) (sorted manifest.ids);
    stigCountsAre84Configured18Excluded1External =
      assay.eq [(builtins.length stig.implemented) (builtins.length (builtins.attrNames stig.exclude)) (builtins.attrNames stig.satisfiedExternally)] [85 17 ["V-268144"]];
    # V-268132 is excluded because nothing enforces it; the file must not carry the line
    # whose presence is all the published check looks at.
    noMinimumAgeLineWithoutAnEnforcer = assay.eq (host.security.loginDefs.settings ? PASS_MIN_DAYS) false;
    stigExclusionsAreWritten =
      assay.eq (builtins.filter (id: builtins.stringLength stig.exclude.${id} <= 80) (builtins.attrNames stig.exclude)) [];

    # A merge to main reaches this laptop without anyone at it, so what keeps it reachable
    # and usable is pinned on the evaluated host. Each line is a control the profile
    # excludes; carrying one by accident fails here before it fails on the machine.
    #
    # The operator's sudo stays passwordless (features/fleet/operator-ssh.nix), which is what
    # the deployer activates through: V-268156 and V-268155 change the wheel rule and the
    # credential cache, not this rule.
    operatorKeepsPasswordlessSudo =
      assay.eq (builtins.any (r: r.users == ["tom"] && builtins.any (c: c.command == "ALL" && c.options == ["NOPASSWD"]) r.commands) host.security.sudo.extraRules) true;
    sshStaysKeyOnlyWithTheOperatorKeys =
      assay.eq [host.services.openssh.settings.PasswordAuthentication (builtins.length host.users.users.tom.openssh.authorizedKeys.keys > 0)] [false true];
    wifiStaysUp = assay.eq [host.networking.networkmanager.enable host.networking.wireless.enable] [true true]; # V-268146
    bluetoothStaysOn = assay.eq host.hardware.bluetooth.enable true; # V-268147
    usersStayMutable = assay.eq host.users.mutableUsers true; # V-268138
    noUsbguardWithoutAPolicy = assay.eq host.services.usbguard.enable false; # V-268139
    noTokenModuleInTheLoginStacks = assay.eq host.security.pam.p11.enable false; # V-268177, V-268179
    # userborn manages the user database (#437; docs/runbooks/userborn.md), root still locked,
    # and the operator's hash comes from sops (applied at every activation under userborn).
    managesUsersWithUserborn =
      assay.eq [host.services.userborn.enable host.users.users.root.hashedPassword (host.users.users.tom.hashedPasswordFile != null) (host.systemd.services ? lock-root-password)] [true "!" true true];
    # V-268081 and V-268170 are carried (ADR-0008). What is pinned is the lines that ENFORCE,
    # in the order that makes them enforce: a pam_faillock or pam_pwquality line being present
    # is what these controls once had while doing nothing. That the stacks below lock an
    # account and refuse a weak password on this host's configuration is the VM gate
    # features/security/stig/tests/test-host-logon.nix.
    #
    # login: preauth ahead of the first pam_unix; authfail directly behind the `sufficient`
    # pam_unix, ending the stack; the account line that clears the tally after a success.
    loginRefusesALockedAccountBeforeAskingForAPassword = assay.eq [
      (pamMatches "login" ".*\nauth required [^\n]*pam_faillock\\.so preauth audit ${faillockPolicy} silent unlock_time=0[^\n]*\nauth [^\n]*pam_unix\\.so.*")
      # No pam_unix auth line anywhere ahead of it.
      (pamMatches "login" ".*\nauth [^\n]*pam_unix\\.so.*\nauth required [^\n]*pam_faillock\\.so preauth.*")
    ] [true false];
    loginRecordsAFailureRightBehindPamUnix =
      assay.eq (pamMatches "login" ".*\nauth sufficient [^\n]*pam_unix\\.so[^\n]*\nauth \\[default=die] [^\n]*pam_faillock\\.so authfail audit ${faillockPolicy} unlock_time=0[^\n]*\n.*") true;
    loginClearsTheTallyOnSuccess =
      assay.eq (pamMatches "login" ".*\naccount required [^\n]*pam_faillock\\.so[^\n]*\naccount required [^\n]*pam_unix\\.so.*") true;
    # The greeter and the lock screen get all of that through `login`, and add nothing.
    graphicalLogonUsesTheLoginStack =
      assay.eq [(pamMatches "gdm-password" ".*\nauth substack login[^\n]*\n.*") (pamMatches "gdm-password" ".*\naccount include login[^\n]*\n.*") (pamMatches "gdm-password" ".*pam_faillock.*")] [true true false];
    # sshd carries the same lines, and its auth stack has no pam_unix: a password is never
    # accepted over SSH, a key logon does not run the auth stack, and so the lock cannot
    # shut the operator out of SSH (sshStaysKeyOnlyWithTheOperatorKeys above).
    sshdAuthStackTakesNoPassword =
      assay.eq [(pamMatches "sshd" ".*\nauth required [^\n]*pam_faillock\\.so preauth [^\n]*\n.*") (pamMatches "sshd" ".*\nauth [^\n]*pam_unix\\.so.*")] [true false];
    # passwd, chpasswd, sudo: pam_pwquality directly AHEAD of the `sufficient` pam_unix, which
    # stores the password that was checked.
    passwordStacksCheckQualityBeforePamUnixStores =
      assay.eq (map (s: pamMatches s ".*\npassword requisite [^\n]*pam_pwquality\\.so[^\n]*\npassword sufficient [^\n]*pam_unix\\.so [^\n]*use_authtok[^\n]*\n.*") ["passwd" "chpasswd" "sudo"]) [true true true];
    # ... and never behind it, which is where the line sat when it enforced nothing.
    noQualityLineBehindPamUnix =
      assay.eq (map (s: pamMatches s ".*pam_unix\\.so[^\n]*\npassword [^\n]*pam_pwquality.*") ["passwd" "chpasswd" "sudo"]) [false false false];
    noFipsOnTheKernelCommandLine = assay.eq (builtins.elem "fips=1" host.boot.kernelParams) false; # V-268168
    # GH-184: muninn boots through lanzaboote (signed UKIs), not the Python systemd-boot
    # installer, through our all-profiles install hook (comin's system-profiles/comin).
    secureBootOn = assay.eq host.features.hardening.secureBoot.enable true;
    bootsThroughLanzaboote =
      assay.eq [host.boot.lanzaboote.enable host.boot.loader.systemd-boot.enable host.boot.loader.external.enable] [true false true];
    lanzabooteUsesTheAllProfilesHook =
      assay.eq (builtins.match ".*/bin/lzbt-all-profiles" host.boot.loader.external.installHook != null) true;
    lanzabooteKeysInSbctl = assay.eq host.boot.lanzaboote.pkiBundle "/var/lib/sbctl";
    # The keys are created on muninn (GH-343), backed up encrypted to the operators.
    createsItsKeys = assay.eq [host.features.hardening.secureBoot.createKeys.enable (host.systemd.services ? sbctl-keys)] [true true];
    backupGoesToTheOperators = assay.eq (builtins.length host.features.hardening.secureBoot.createKeys.recipients > 0) true;
    # Rolled back, the key unit goes too (the keys and the backup stay on disk).
    rollbackDropsTheKeyUnit = assay.eq (rolledBack.systemd.services ? sbctl-keys) false;
    # Rollback is one option: off again, and the Python installer is back, lanzaboote gone.
    secureBootRollsBackWithOneOption =
      assay.eq [rolledBack.boot.loader.systemd-boot.enable rolledBack.boot.lanzaboote.enable rolledBack.boot.loader.external.enable] [true false false];
    timeServersAreNotPinned = assay.eq (builtins.any (s: builtins.match ".*navy\\.mil" s != null) host.networking.timeServers) false; # V-268149

    # /etc on the overlay, mutable, state carried across (GH-185).
    etcOnTheOverlay = assay.eq (has "nixos.etc-overlay") true;
    # Rollback: lib.mkForce false turns it off; that generation carries the state back out
    # (features/nixos/etc-overlay/default.assay.nix rollbackCarriesOut, and the VM gate).
    etcOverlayRollsBack = let
      off = features.evalSelection {
        modules = [
          ./configuration.nix
          {disabledModules = [./disko.nix ./filesystems.nix ./hardware.nix];}
          {features.nixos.etc-overlay.enable = nixos.lib.mkForce false;}
        ];
      };
    in
      assay.eq (builtins.elem "nixos.etc-overlay" (features.enabledFeatures off)) false;
  }
