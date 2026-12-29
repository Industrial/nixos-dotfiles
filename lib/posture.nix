# The declared posture of one host (#347, #351): plain data read from its evaluated
# configuration, for `vposture declared` (Industrial/id_vposture, README "facts, schema 1").
#
#   nix eval --json .#postureFacts.muninn
#
# Facts only: no scoring here. Which fact passes, and what a regression is, are
# vposture's pure functions, so the CI gate and the host's own service score the same
# document the same way (the feature renders this file into the store for the host).
#
#   stig       the STIG report's summary (features/security/stig/lib/report.nix)
#   nix        store signing, and whether the operator is trusted by the daemon
#   boot       the Secure Boot option (lanzaboote, features/nixos/boot) and the kernel
#              parameters the running kernel is expected to have booted with
#   sops       secrets declared through sops-nix (#340) and the operator's password (#341)
#   ssh        sshd's crypto lists, host key types and login settings (#350)
#   firewall   every opened port, globally and per interface, and the trusted interfaces
#   listeners  services that state a listening port in an option, with the address
#   exposure   this host's allowlist from common/fleet.nix (#351), normalised
#   inputs     each root flake.lock input's lastModified (reported, never gated)
#
# The `hardened` profile: nothing in the tree imports profiles/hardened or a
# linux-hardened kernel, so neither is a fact here.
{lib}: let
  fleet = import ../common/fleet.nix;

  get = path: default: attrs: lib.attrByPath path default attrs;

  # "tcp" 22 or "tcp" [lo hi] → {proto; from; to}.
  span = proto: p:
    if builtins.isList p
    then {
      inherit proto;
      from = builtins.elemAt p 0;
      to = builtins.elemAt p 1;
    }
    else {
      inherit proto;
      from = p;
      to = p;
    };

  # One allowlist entry from common/fleet.nix, normalised: `port` or `ports`, the
  # operator's account named by "@operator".
  entry = operator: e: {
    inherit (e) proto;
    ports = let
      s = span e.proto (e.ports or e.port);
    in [s.from s.to];
    bind = e.bind or "any";
    user =
      if (e.user or null) == "@operator"
      then operator
      else e.user or null;
    inherit (e) owner reason;
  };

  # The firewall's openings: global and per interface, ports and ranges.
  openings = fw: let
    one = iface: c:
      map (p: span "tcp" p // {interface = iface;}) (c.allowedTCPPorts or [])
      ++ map (p: span "udp" p // {interface = iface;}) (c.allowedUDPPorts or [])
      ++ map (r: span "tcp" [r.from r.to] // {interface = iface;}) (c.allowedTCPPortRanges or [])
      ++ map (r: span "udp" [r.from r.to] // {interface = iface;}) (c.allowedUDPPortRanges or []);
  in
    one "any" fw ++ lib.concatLists (lib.mapAttrsToList one (fw.interfaces or {}));

  # A listening address as vposture classes it (the observed half does the same).
  bindOf = addr:
    if addr == null || addr == "" || addr == "0.0.0.0" || addr == "::" || addr == "[::]" || addr == "*"
    then "wildcard"
    else if lib.hasPrefix "127." addr || addr == "::1" || addr == "localhost"
    then "loopback"
    else if lib.hasPrefix "100." addr || lib.hasPrefix "fd7a:115c:a1e0:" addr
    then "tailnet"
    else "lan";

  listener = name: proto: port: addr:
    (span proto port)
    // {
      service = name;
      bind = bindOf addr;
    };

  # Services that state their port in an option. Best effort by design: a service
  # configured through a free-form blob is seen by the observed half only.
  listenersOf = config: let
    s = config.services;
    on = path: get (path ++ ["enable"]) false s;
  in
    lib.optionals (on ["openssh"]) (map (p: listener "sshd" "tcp" p null) s.openssh.ports)
    ++ lib.optional (on ["prometheus"]) (listener "prometheus" "tcp" s.prometheus.port s.prometheus.listenAddress)
    ++ lib.optional (on ["prometheus" "exporters" "node"]) (listener "node-exporter" "tcp" s.prometheus.exporters.node.port s.prometheus.exporters.node.listenAddress)
    ++ lib.optional (on ["grafana"]) (listener "grafana" "tcp" (get ["settings" "server" "http_port"] 3000 s.grafana) (get ["settings" "server" "http_addr"] null s.grafana))
    ++ lib.optional (on ["searx"]) (listener "searx" "tcp" (get ["settings" "server" "port"] 8888 s.searx) (get ["settings" "server" "bind_address"] null s.searx))
    ++ lib.optional (on ["homepage-dashboard"]) (listener "homepage-dashboard" "tcp" s.homepage-dashboard.listenPort null)
    ++ lib.optionals (on ["nfs" "server"]) (
      [(listener "nfsd" "tcp" 2049 null) (listener "rpcbind" "tcp" 111 null)]
      ++ lib.concatMap (d: lib.optionals (s.nfs.server.${d.option} or null != null) [(listener d.name "tcp" s.nfs.server.${d.option} null) (listener d.name "udp" s.nfs.server.${d.option} null)]) [
        {
          name = "rpc.mountd";
          option = "mountdPort";
        }
        {
          name = "rpc.statd";
          option = "statdPort";
        }
        {
          name = "lockd";
          option = "lockdPort";
        }
      ]
    )
    ++ lib.optionals (on ["rustdesk-server"]) [(listener "rustdesk-server" "tcp" [21115 21119] null) (listener "rustdesk-server" "udp" 21116 null)]
    ++ lib.optional (on ["tailscale"]) (listener "tailscaled" "udp" s.tailscale.port null)
    # The guest tailnet's userspace tailscaled (features/security/tailscale-guest): its
    # WireGuard port, the one socket it opens on the host.
    ++ lib.optional (get ["features" "security" "tailscale-guest" "enable"] false config) (listener "tailscale-guest" "udp" config.features.security.tailscale-guest.port null)
    ++ lib.optional (on ["avahi"]) (listener "avahi" "udp" 5353 null)
    # vpilot's mesh (features/ai/vpilot), a user service: QUIC on `IP:PORT`.
    ++ lib.optional (on ["id_vpilot"] && get ["id_vpilot" "mesh" "listen"] null s != null) (let
      parts = lib.splitString ":" s.id_vpilot.mesh.listen;
    in
      listener "vpilot" "udp" (lib.toInt (lib.last parts)) (lib.concatStringsSep ":" (lib.init parts)));

  # The STIG report's summary, as bin/ci/stig reads it.
  stigOf = summary: {
    inherit (summary) profile total compliant catOneOpen;
    pendingReboot = summary.byStatus."Configured (pending reboot)" or 0;
  };

  lockInputs = lock: let
    root = lock.nodes.${lock.root};
    named = lib.filterAttrs (_: n: builtins.isString n) root.inputs;
  in
    lib.mapAttrsToList (name: node: {
      inherit name;
      lastModified = lock.nodes.${node}.locked.lastModified or null;
    })
    named;
in {
  inherit bindOf entry openings;

  # The facts for `hostName`, from its evaluated `config`. `stigSummary` is the report's
  # `passthru.summary` (or null where it is not built); `lock` is flake.lock, parsed.
  facts = {
    config,
    hostName,
    operator,
    stigSummary ? null,
    lock ? null,
    # The allowlist, raw as in common/fleet.nix; null = the host's own there.
    exposure ? null,
  }: let
    ssh = config.services.openssh;
    fw = config.networking.firewall;
    nixs = config.nix.settings;
    trusted = nixs.trusted-users or [];
    groups = get ["users" "users" operator "extraGroups"] [] config;
    sops = get ["features" "security" "sops"] {} config;
  in {
    schema = 1;
    host = hostName;
    stig =
      if stigSummary == null
      then null
      else stigOf stigSummary;
    nix = {
      requireSigs = nixs.require-sigs or true;
      inherit operator;
      trustedUsers = trusted;
      operatorTrusted = builtins.elem operator trusted || builtins.any (g: builtins.elem "@${g}" trusted) groups;
    };
    boot = {
      secureBoot = get ["features" "hardening" "secureBoot" "enable"] false config;
      inherit (config.boot) kernelParams;
    };
    sops = {
      secrets = builtins.length (builtins.attrNames (get ["sops" "secrets"] {} config));
      operatorPassword = get ["operatorPassword" "enable"] false sops;
      sopsHost = builtins.elem hostName fleet.sopsHosts;
    };
    ssh = {
      inherit (ssh) enable;
      modernOnly = get ["features" "network" "ssh" "modernOnly"] false config;
      kex = ssh.settings.KexAlgorithms or null;
      ciphers = ssh.settings.Ciphers or null;
      macs = ssh.settings.Macs or null;
      hostKeyTypes = map (k: k.type) ssh.hostKeys;
      passwordAuthentication = ssh.settings.PasswordAuthentication or true;
      permitRootLogin = ssh.settings.PermitRootLogin or "prohibit-password";
      inherit (ssh) ports;
    };
    firewall = {
      inherit (fw) enable trustedInterfaces;
      open = openings fw;
    };
    listeners = builtins.filter (l: l.bind != "loopback") (listenersOf config);
    exposure = map (entry operator) (
      if exposure == null
      then fleet.hosts.${hostName}.exposure or []
      else exposure
    );
    inputs =
      if lock == null
      then []
      else lockInputs lock;
  };
}
