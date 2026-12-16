# Colocated suite: the guest tailnet's userspace tailscaled, evaluated beside the home
# daemon the way a host has both (features/fleet/remote-access.nix forces the home one on).
# What the running daemon does (shields, the kernel's loopback deny, the forwarding it
# closes) is the VM test's: features/security/tailscale-guest/test.nix.
let
  assay = import ../../../common/assay/default.nix;
  nixos = import ../../../common/assay/nixos.nix;
  inherit (nixos) lib;
  features = import ../../../lib/features.nix {inherit lib;};
  posture = import ../../../lib/posture.nix {inherit lib;};
  fleet = import ../../../common/fleet.nix;

  home = [../tailscale/default.nix {services.tailscale.enable = lib.mkForce true;}];
  eval = extra: nixos.eval {modules = home ++ [(features.feature ./default.nix)] ++ extra;};

  base = nixos.eval {modules = home;};
  off = eval [];
  on = eval [{features.security.tailscale-guest.enable = true;}];
  withHosts = eval [
    {
      features.security.tailscale-guest = {
        enable = true;
        sshHosts = ["*.guest.example"];
      };
    }
  ];

  unit = on.systemd.services.tailscale-guest;
  sc = unit.serviceConfig;
  enforceUnit = on.systemd.services.tailscale-guest-enforce;
  args = lib.splitString " " sc.ExecStart;
  flag = name: lib.removePrefix "--${name}=" (lib.findFirst (lib.hasPrefix "--${name}=") "" args);
  inherit (on.features.security.tailscale-guest) port;

  homeUnit = cfg: let
    u = cfg.systemd.services.tailscaled;
  in [u.serviceConfig u.environment u.path u.wantedBy u.after];
  homeService = cfg: {inherit (cfg.services.tailscale) enable port interfaceName useRoutingFeatures extraDaemonFlags extraSetFlags extraUpFlags openFirewall package;};
  firewall = cfg: let
    fw = cfg.networking.firewall;
  in [fw.trustedInterfaces fw.allowedTCPPorts fw.allowedUDPPorts fw.allowedTCPPortRanges fw.allowedUDPPortRanges (builtins.attrNames fw.interfaces) (nixos.openTCPPorts cfg) (nixos.openUDPPorts cfg) fw.extraCommands];

  script = name: builtins.readFile "${lib.findFirst (p: lib.getName p == name) null on.environment.systemPackages}/bin/${name}";
  enforce = script "tailscale-guest-enforce";

  facts = posture.facts {
    config = on;
    hostName = "drakkar";
    operator = "alice";
  };
  # The host's user unless a host says otherwise.
  operator = nixos.defaultSettings.username;
  entries = builtins.filter (e: e.owner == "features/security/tailscale-guest") fleet.hosts.drakkar.exposure;
  policy = builtins.fromJSON (builtins.readFile (flag "syspolicy-file"));
in
  assay.suite "tailscale-guest" {
    # Off by default: no unit, no timer, no command.
    offByDefault = assay.eq [off.features.security.tailscale-guest.enable (off.systemd.services ? tailscale-guest) (off.systemd.timers ? tailscale-guest-enforce) (nixos.hasPackage off "tailscale-guest")] [false false false false];

    # The daemon: the home daemon's package, userspace tun, its own state and socket, a
    # fixed port that is not the home one.
    samePackage = assay.eq (builtins.head args) "${on.services.tailscale.package}/bin/tailscaled";
    userspaceTun = assay.eq (flag "tun") "userspace-networking";
    ownStateDir = assay.eq [(flag "statedir") sc.StateDirectory sc.StateDirectoryMode] ["/var/lib/tailscale-guest" "tailscale-guest" "0700"];
    ownSocket = assay.eq [(flag "socket") sc.RuntimeDirectory] ["/run/tailscale-guest/tailscaled.sock" "tailscale-guest"];
    notTheHomeDaemons = assay.eq [(lib.hasPrefix "/var/lib/tailscale/" "${flag "statedir"}/") (flag "socket" == "/run/tailscale/tailscaled.sock")] [false false];
    fixedPort = assay.eq [(flag "port") (port != 41641) (port != on.services.tailscale.port)] ["41642" true true];
    samePortRefused = assay.eq (builtins.any (a: !a.assertion && lib.hasInfix "tailscale-guest.port" a.message)
      (eval [
        {
          features.security.tailscale-guest = {
            enable = true;
            port = 41641;
          };
        }
      ]).assertions)
    true;
    noProxyListeners = assay.eq (builtins.any (a: lib.hasPrefix "--socks5-server" a || lib.hasPrefix "--outbound-http-proxy-listen" a) args) false;
    # The variable the home feature sets, and the flag 1.104.6 reads.
    tpmOff = assay.eq [unit.environment.TS_USE_TPM (flag "encrypt-state")] ["false" "false"];

    # Sandbox: its own unprivileged system user (static: the allowlist names it), no
    # capabilities, no devices (so no tun).
    unprivileged =
      assay.eq [sc.User sc.Group (sc.DynamicUser or false) on.users.users.tailscale-guest.isSystemUser sc.CapabilityBoundingSet sc.AmbientCapabilities sc.NoNewPrivileges]
      ["tailscale-guest" "tailscale-guest" false true [""] [""] true];
    # The socket directory is the daemon's, plus an ACL for the operator alone.
    socketForTheOperatorOnly = assay.eq [sc.RuntimeDirectoryMode (lib.hasSuffix "/bin/setfacl -m u:${operator}:r-x /run/tailscale-guest" sc.ExecStartPre) on.users.groups.tailscale-guest.members] ["0750" true []];
    sandboxed = assay.eq [sc.ProtectSystem sc.ProtectHome sc.PrivateDevices sc.PrivateTmp sc.MemoryDenyWriteExecute sc.RestrictNamespaces] ["strict" true true true true true];
    # Relaxed on purpose: the local API authorises by peer uid, which a user namespace hides.
    noPrivateUsers = assay.eq [(sc.PrivateUsers or false) (sc.PrivateNetwork or false)] [false false];
    addressFamilies = assay.eq sc.RestrictAddressFamilies ["AF_UNIX" "AF_INET" "AF_INET6" "AF_NETLINK"];

    # Inbound, layer 1: the kernel denies the daemon the loopback addresses, and the home
    # tailnet's range but for its resolver.
    loopbackDenied = assay.eq [sc.IPAddressDeny sc.IPAddressAllow] [["localhost" "100.64.0.0/10" "fd7a:115c:a1e0::/48"] ["100.100.100.100" "fd7a:115c:a1e0::53"]];
    # Inbound, layer 2: a system policy of its own (not /etc/tailscale/syspolicy.json, the
    # default, which would be the home daemon's) that no preference write overrides.
    policyPinsInbound =
      assay.eq [(lib.hasPrefix builtins.storeDir (flag "syspolicy-file")) policy]
      [
        true
        {
          AllowIncomingConnections = "never";
          UseTailscaleDNSSettings = "never";
          UseTailscaleSubnets = "never";
          AdvertiseExitNode = "never";
        }
      ];
    loopbackResolverRefused = assay.eq (builtins.any (a: !a.assertion && lib.hasInfix "IPAddressDeny=localhost" a.message)
      (eval [
        {
          features.security.tailscale-guest.enable = true;
          services.resolved.enable = true;
        }
      ]).assertions)
    true;
    # Inbound, layer 3: the preferences are asserted after every start (a failure stops the
    # daemon), on a timer, and before every ProxyCommand connection.
    enforcedAtStart = assay.eq [sc.Type (lib.hasSuffix "/bin/tailscale-guest-enforce" sc.ExecStartPost)] ["notify" true];
    enforcedOnATimer = assay.eq [
      (on.systemd.timers.tailscale-guest-enforce.wantedBy == ["timers.target"])
      on.systemd.timers.tailscale-guest-enforce.timerConfig.OnUnitActiveSec
      enforceUnit.requisite
      enforceUnit.serviceConfig.User
      enforceUnit.serviceConfig.PrivateNetwork
    ] [true "5min" ["tailscale-guest.service"] "tailscale-guest" true];
    enforcedBeforeEveryConnection = let
      nc = script "tailscale-guest-nc";
    in
      assay.eq [(lib.hasInfix "/bin/tailscale-guest-enforce || exit 1" nc) (lib.hasInfix "--socket=/run/tailscale-guest/tailscaled.sock nc \"$1\" \"$2\"" nc)] [true true];
    enforcedPreferences = assay.eq (map (f: lib.hasInfix f enforce) [
      "--shields-up=true"
      "--ssh=false"
      "--accept-routes=false"
      "--accept-dns=false"
      "--exit-node= "
      "--advertise-routes= "
      "--advertise-exit-node=false"
      "--webclient=false"
      "--operator=${operator}"
      ".ShieldsUp == true"
      "syspolicy list"
    ]) [true true true true true true true true true true true];

    # The commands: the wrapper is the CLI on the guest socket and nothing else.
    wrapper = assay.eq (lib.hasInfix "/bin/tailscale --socket=/run/tailscale-guest/tailscaled.sock \"$@\"" (script "tailscale-guest")) true;
    commands = assay.eq (map (nixos.hasPackage on) ["tailscale-guest" "tailscale-guest-nc" "tailscale-guest-enforce"]) [true true true];
    # No auth key, no credential: nothing in the unit or the scripts names one.
    noCredential = assay.eq (builtins.any (lib.hasInfix "auth") ([sc.ExecStart enforce (script "tailscale-guest-nc")] ++ builtins.attrNames unit.environment)) false;

    # The ssh block exists only for the patterns a host names.
    noSshBlockByDefault = assay.eq (lib.hasInfix "tailscale-guest-nc" on.programs.ssh.extraConfig) false;
    sshBlockForNamedHosts = assay.eq [(lib.hasInfix "Host *.guest.example\n" withHosts.programs.ssh.extraConfig) (lib.hasInfix "/bin/tailscale-guest-nc %h %p" withHosts.programs.ssh.extraConfig)] [true true];

    # The home tailnet is not touched: the same service options, the same unit, the same
    # firewall (trusted interfaces, every opened port, the extra commands).
    homeServiceUnchanged = assay.eq (homeService on) (homeService base);
    homeUnitUnchanged = assay.eq (homeUnit on) (homeUnit base);
    firewallUnchanged = assay.eq (firewall on) (firewall base);
    noPublicPort = assay.eq [(nixos.publicTCPPorts on) (nixos.publicUDPPorts on)] [(nixos.publicTCPPorts base) (nixos.publicUDPPorts base)];
    guestPortNotOpened = assay.eq (builtins.elem port (nixos.openUDPPorts on ++ nixos.openTCPPorts on)) false;

    # The allowlist: drakkar's entries are this feature's port, its peer API (TCP, bound
    # to lo by tailscaled) and its momentary client sockets, the two ranges for the daemon's user only; the declared posture names the
    # UDP listener, so a port change without the entry fails the posture gate.
    allowlisted =
      assay.eq (map (e: [e.proto (e.ports or e.port) (e.user or null)]) entries)
      [["udp" port null] ["tcp" [32768 65535] "tailscale-guest"] ["udp" [32768 60999] "tailscale-guest"]];
    onlyOnDrakkar = assay.eq (builtins.filter (n: builtins.any (e: e.owner == "features/security/tailscale-guest") (fleet.hosts.${n}.exposure or [])) fleet.names) ["drakkar"];
    declaredListener = assay.eq (map (l: [l.proto l.from l.to l.bind]) (builtins.filter (l: l.service == "tailscale-guest") facts.listeners)) [["udp" port port "wildcard"]];
  }
