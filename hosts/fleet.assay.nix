# Assay: fleet-wide invariants, read off each host's full evaluated configuration.
#
# Per-feature suites prove what a module contributes on its own. These prove what a host
# ends up with once every feature, profile and override is merged — which is where a
# port opened by one feature and a service enabled by another actually meet. Hosts are
# built through lib/mk-host.nix, the same entry point flake.nix uses.
let
  assay = import ../common/assay/default.nix;
  nixos = import ../common/assay/nixos.nix;
  inherit (nixos) lib;
  mkHost = import ../lib/mk-host.nix {inputs = nixos.flakeInputs;};

  hosts = ["drakkar" "huginn" "mimir" "muninn"];
  cfgs = lib.genAttrs hosts (h: (mkHost h).config);
  forAll = f: lib.mapAttrs (_: f) cfgs;
  onAll = value: lib.genAttrs hosts (_: value);

  # Ports reachable from an untrusted interface (anything but tailscale0 / lo). Pinned
  # exactly, so opening one is a deliberate edit here, not a side effect of some feature.
  #   22/tcp    sshd — services.openssh.openFirewall defaults to true
  #   5353/udp  mDNS
  # Note what is NOT here: mimir's NFS (111, 2049, 20048) is opened on tailscale0 only.
  #   3128/tcp  muninn, drakkar and mimir only: each agent slot's egress proxy, on that slot's own
  #             tap and nowhere else (features/ai/agent-vm, #353); 3129/tcp the same three: their
  #             LLM gateway (vgateway, #402), the same way
  publicTCP =
    onAll [22]
    // {
      muninn = [22 3128 3129];
      drakkar = [22 3128 3129];
      mimir = [22 3128 3129];
    };
  publicUDP = onAll [5353];
  # mimir's NFS and drakkar's and muninn's vcache (features/nix/vcache, fleet.cachePort) on tailscale0;
  # 3128/3129 on each agent slot's agvm tap (3 slots on muninn, 2 on drakkar, 2 on mimir). The
  # taps are untrusted, so those same ports also appear in publicTCP above.
  tailnetTCP =
    onAll {}
    // {
      mimir =
        {tailscale0 = [111 2049 20048];}
        // lib.genAttrs ["agvm1" "agvm2"] (_: [3128 3129]);
      drakkar =
        {tailscale0 = [(import ../common/fleet.nix).cachePort];}
        // lib.genAttrs ["agvm1" "agvm2"] (_: [3128 3129]);
      # muninn serves its own vcache since #437 (nobody's substituter).
      muninn =
        {tailscale0 = [(import ../common/fleet.nix).cachePort];}
        // lib.genAttrs ["agvm1" "agvm2" "agvm3"] (_: [3128 3129]);
    };
in
  assay.suite "fleet" {
    firewallOnEverywhere = assay.eq (forAll (c: c.networking.firewall.enable)) (onAll true);
    tailnetTrustedEverywhere =
      assay.eq (forAll (c: builtins.elem "tailscale0" c.networking.firewall.trustedInterfaces)) (onAll true);

    publicTCPPortsArePinned = assay.eq (forAll nixos.publicTCPPorts) publicTCP;
    publicUDPPortsArePinned = assay.eq (forAll nixos.publicUDPPorts) publicUDP;

    # Per-interface rules: only mimir's NFS and drakkar's vcache, and only on the tailnet.
    interfaceTCPRulesArePinned =
      assay.eq
      (forAll (c: lib.filterAttrs (_: v: v != []) (lib.mapAttrs (_: i: i.allowedTCPPorts) c.networking.firewall.interfaces)))
      tailnetTCP;
    noPublicTCPRanges = assay.eq (forAll (c: c.networking.firewall.allowedTCPPortRanges)) (onAll []);

    # Remote access: key-only sshd and the tailnet on every host.
    sshdKeyOnlyEverywhere = assay.eq (forAll (c: c.services.openssh.settings.PasswordAuthentication)) (onAll false);
    sshdNoRootEverywhere = assay.eq (forAll (c: c.services.openssh.settings.PermitRootLogin)) (onAll "no");
    tailscaleEverywhere = assay.eq (forAll (c: c.services.tailscale.enable)) (onAll true);

    # Post-quantum ssh (#350): OpenSSH 10 and ML-KEM first everywhere. The hosts with
    # features.network.ssh.modernOnly are pinned here, so each flip is a deliberate edit;
    # on them nothing but the hybrid exchanges is offered and no RSA host key is loaded.
    # huginn is not assessed (out of scope by decision on #350): it is held at off.
    openssh10Everywhere =
      assay.eq (forAll (c: lib.versionAtLeast c.services.openssh.package.version "10")) (onAll true);
    sshMlkemFirstEverywhere =
      assay.eq (forAll (c: builtins.head c.services.openssh.settings.KexAlgorithms)) (onAll "mlkem768x25519-sha256");
    sshModernOnlyHosts = assay.eq (forAll (c: c.features.network.ssh.modernOnly)) (onAll false
      // {
        muninn = true;
        drakkar = true;
        mimir = true;
      });
    sshOnlyHybridKexWhereModern =
      assay.eq
      (forAll (c:
        !c.features.network.ssh.modernOnly
        || c.services.openssh.settings.KexAlgorithms == (import ../features/network/ssh/modern.nix).kex))
      (onAll true);
    sshNoRsaHostKeyWhereModern =
      assay.eq
      (forAll (c: !c.features.network.ssh.modernOnly || !(lib.any (k: k.type == "rsa") c.services.openssh.hostKeys)))
      (onAll true);
    # The user keys the fleet authorises: ed25519 only (no RSA key in the repo).
    operatorKeysEd25519 =
      assay.eq (forAll (c: lib.all (k: lib.hasPrefix "ssh-ed25519 " k) c.users.users.tom.openssh.authorizedKeys.keys)) (onAll true);

    # RustDesk: the client everywhere, the signal/relay server on mimir alone.
    rustdeskClientEverywhere = assay.eq (forAll (c: nixos.hasPackage c "rustdesk")) (onAll true);
    rustdeskServerOnlyOnMimir =
      assay.eq (forAll (c: c.services.rustdesk-server.enable)) (onAll false // {mimir = true;});

    # Pull convergence (ADR-0002) on every host, each tracking its own configuration: comin,
    # except where vdeploy took over (the `vdeploy` role, GH-160: drakkar, mimir; muninn #437).
    cominEverywhere = assay.eq (forAll (c: c.services.comin.enable)) (onAll true
      // {
        drakkar = false;
        mimir = false;
        muninn = false;
      });
    vdeployDeploysDrakkar = assay.eq (forAll (c: c.features.nix.vdeploy.mode)) (onAll "observe"
      // {
        drakkar = "deploy";
        mimir = "deploy";
        muninn = "deploy";
      });
    # Build provenance (#376, ADR-0014), pinned host by host: stage 1 is warn on every deploy
    # host; stage 2 moves one host at a time to enforce (muninn, drakkar, mimir).
    vattestModePinned = assay.eq (forAll (c: c.features.nix.vdeploy.attest.mode)) (onAll "off"
      // {
        drakkar = "warn";
        mimir = "warn";
        muninn = "warn";
      });
    # vci signs its records on the cache host only, with the sops key, never a store path.
    vattestKeyOnlyOnTheCacheHost = assay.eq (forAll (c: c.features.nix.vci.attest.keyFile != null)) (onAll false // {drakkar = true;});
    vattestKeyOutsideTheStore = assay.eq (lib.hasPrefix "/nix/store" (toString cfgs.drakkar.features.nix.vci.attest.keyFile)) false;
    # comin is gone where vdeploy deploys (GH-225): no comin.service at all, not even the
    # take-over's tombstone. huginn (offline) still runs the real comin.
    cominUnitOnlyWhereCominRuns = assay.eq (forAll (c: c.systemd.services ? comin)) (onAll true
      // {
        drakkar = false;
        mimir = false;
        muninn = false;
      });
    cominIsTheRealOneWhereItRuns = assay.eq (forAll (c: c.systemd.services.comin.serviceConfig.Restart or null)) (onAll "always"
      // {
        drakkar = null;
        mimir = null;
        muninn = null;
      });
    cominTracksOwnHost = assay.eq (forAll (c: c.services.comin.hostname)) (lib.genAttrs hosts (h: h));

    hostnamesMatch = assay.eq (forAll (c: c.networking.hostName)) (lib.genAttrs hosts (h: h));

    # sops-nix (#340): on all four hosts, and the secrets each declares are pinned here,
    # so a new secret on a host is a deliberate edit. huginn never gets one.
    sopsEverywhere = assay.eq (forAll (c: c.features.security.sops.enable)) (onAll true);
    sopsSecretsArePinned = assay.eq (forAll (c: lib.attrNames c.sops.secrets)) (onAll []
      // {
        muninn = ["canary" "grafana-admin-password" "grafana-secret-key" "nix-store-signing-key" "operator-password-hash" "vpilot-mesh-cookie" "vpilot-mesh-key"];
        drakkar = ["canary" "nix-store-signing-key" "operator-password-hash" "vbump-app-key" "vci-attest-key" "vpilot-mesh-cookie" "vpilot-mesh-key"];
        mimir = ["canary" "grafana-admin-password" "grafana-secret-key" "nix-store-signing-key" "ntfy-alertmanager-password-hash" "ntfy-alertmanager-token" "ntfy-subscriber-password-hash" "operator-password-hash" "vpilot-mesh-cookie" "vpilot-mesh-key"];
      });
    # #342 AC: neither the operator nor @wheel is a trusted user, host by host (muninn,
    # drakkar, mimir); huginn is out of scope and keeps the default until it returns.
    trustedUsersPinned = assay.eq (forAll (c: lib.filter (u: u != "root") c.nix.settings.trusted-users)) (onAll []
      // {
        # Out of scope (#342): huginn keeps the default until it returns.
        huginn = ["tom"];
      });
    noWheelTrustAnywhere = assay.eq (forAll (c: lib.elem "@wheel" c.nix.settings.trusted-users)) (onAll false);
    # Store signing (#342) is turned on host by host: muninn, then drakkar, then mimir.
    storeSigningPinned = assay.eq (forAll (c: c.features.hardening.storeSigning.enable)) (onAll false
      // {
        muninn = true;
        drakkar = true;
        mimir = true;
      });
    # The operator's password from sops (#341) is turned on host by host, once the owner has
    # written `operator-password-hash` (bin/set-operator-password); pinned here.
    operatorPasswordFromSops = assay.eq (forAll (c: c.features.security.sops.operatorPassword.enable)) (onAll false
      // {
        muninn = true;
        drakkar = true;
        mimir = true;
      });
    # #341: no account on any host declares a usable password in the configuration (the
    # operator's "test" initial hash is retired). Only locks ("!", "*") may be declared; a
    # real hash comes from sops through hashedPasswordFile, or from /etc/shadow.
    noDeclaredPasswords = let
      usable = v: v != null && !(lib.hasPrefix "!" v) && !(lib.hasPrefix "*" v);
      declared = u: lib.filter usable [u.hashedPassword u.initialHashedPassword u.password u.initialPassword];
    in
      assay.eq (forAll (c: lib.attrNames (lib.filterAttrs (_: u: declared u != []) c.users.users))) (onAll []);
    # Every secret lands under /run/secrets, never in the store.
    sopsSecretsOutsideStore =
      assay.eq
      (forAll (c: lib.filter (s: lib.hasPrefix "/nix/store" s.path) (lib.attrValues c.sops.secrets)))
      (onAll []);
  }
