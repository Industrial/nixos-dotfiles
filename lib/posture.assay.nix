# Colocated suite for lib/posture.nix — the declared posture facts vposture scores (#347,
# #351). Evaluated against a small NixOS configuration and the real fleet allowlists; the
# per-host documents themselves are `nix eval --json .#postureFacts.<host>` (bin/ci/posture).
let
  assay = import ../common/assay/default.nix;
  nixos = import ../common/assay/nixos.nix;
  inherit (nixos) lib;
  posture = import ./posture.nix {inherit lib;};
  fleet = import ../common/fleet.nix;

  cfg = nixos.eval {
    modules = [
      {
        services.openssh = {
          enable = true;
          settings.KexAlgorithms = ["mlkem768x25519-sha256"];
        };
        services.prometheus.exporters.node.enable = true;
        services.grafana = {
          enable = true;
          settings.server.http_addr = "127.0.0.1";
        };
        networking.firewall = {
          allowedUDPPorts = [5353];
          interfaces.br0.allowedTCPPortRanges = [
            {
              from = 21115;
              to = 21119;
            }
          ];
          trustedInterfaces = ["tailscale0"];
        };
        nix.settings.trusted-users = ["root" "@wheel"];
        users.users.alice = {
          isNormalUser = true;
          extraGroups = ["wheel"];
        };
      }
    ];
  };

  facts = posture.facts {
    config = cfg;
    hostName = "muninn";
    operator = "alice";
  };
  ports = map (o: "${o.proto}/${toString o.from}-${toString o.to}@${o.interface}");
  in_scope = builtins.filter (n: fleet.hosts.${n} ? exposure) fleet.names;
  entries = lib.concatMap (n: fleet.hosts.${n}.exposure) in_scope;
in
  assay.suite "posture" {
    schemaOne = assay.eq facts.schema 1;
    # sshd's openFirewall, the global UDP port and a per-interface range, each with its interface.
    openings = assay.eq (lib.sort (a: b: a < b) (ports facts.firewall.open)) ["tcp/21115-21119@br0" "tcp/22-22@any" "udp/5353-5353@any"];
    trustedInterfaces = assay.eq (builtins.elem "tailscale0" facts.firewall.trustedInterfaces) true;
    # Listeners on loopback (grafana here) are not exposure; sshd and the node exporter are.
    listeners = assay.eq (map (l: "${l.service}:${l.bind}") facts.listeners) ["sshd:wildcard" "node-exporter:wildcard"];
    # Trusted through a group counts as trusted.
    operatorTrustedThroughWheel = assay.eq facts.nix.operatorTrusted true;
    kexAsPinned = assay.eq facts.ssh.kex ["mlkem768x25519-sha256"];
    noStigWithoutAReport = assay.eq facts.stig null;
    bindClasses = assay.eq (map posture.bindOf [null "0.0.0.0" "127.0.0.1" "100.69.213.35" "192.168.8.1"]) ["wildcard" "wildcard" "loopback" "tailnet" "lan"];
    entryNormalised =
      assay.eq (posture.entry "tom" {
        proto = "any";
        port = 1716;
        user = "@operator";
        owner = "o";
        reason = "r";
      }) {
        proto = "any";
        ports = [1716 1716];
        bind = "any";
        user = "tom";
        owner = "o";
        reason = "r";
      };
    # The allowlist (#351): the three in-scope hosts, huginn none by decision; every
    # entry has an owner and a reason and a known protocol and bind class.
    inScopeHosts = assay.eq in_scope ["drakkar" "mimir" "muninn"];
    everyEntryJustified = assay.eq (builtins.all (e: e.owner != "" && e.reason != "") entries) true;
    knownProtocols = assay.eq (builtins.all (e: builtins.elem e.proto ["tcp" "udp" "any"]) entries) true;
    knownBinds = assay.eq (builtins.all (e: builtins.elem (e.bind or "any") ["any" "wildcard" "tailnet" "lan" "link-local" "multicast"]) entries) true;
    noDuplicates = assay.eq (builtins.all (n: let xs = fleet.hosts.${n}.exposure; in builtins.length xs == builtins.length (lib.unique xs)) in_scope) true;
  }
