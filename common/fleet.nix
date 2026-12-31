# Fleet inventory — the one place that knows which hosts exist and what each does.
#
# Shared features read this instead of naming hosts themselves, so adding a fifth
# host is an edit here (plus hosts/<name>/), not a hunt through features/. It is
# plain data: no pkgs, no config, importable from a module, an assay suite, or
# flake.nix alike. Modules bind it with `let fleet = import .../common/fleet.nix;`
# rather than taking a `fleet` argument, so they evaluate the same under
# lib/mk-host.nix, common/assay/nixos.nix and a bare `import` in a suite.
#
# Fields per host:
#   roles        — tags features select on (see `withRole`). "vdeploy": vdeploy deploys
#                  the host instead of comin (features/nix/vdeploy, GH-160).
#   builder      — present when the host accepts remote nix builds; consumed by
#                  features/fleet/nix-remote-builder-client.nix.
#   operatorKey  — the host's ~/.ssh/id_ed25519.pub, installed fleet-wide by
#                  features/fleet/operator-ssh.nix. null = not yet enrolled.
#   tailscaleIp  — tailnet IPv4, for consumers that need an address rather than a
#                  MagicDNS name (NFS export lists, the vcache listener).
#   tailscaleIp6 — tailnet IPv6 (fd7a:…), read only by the tailnet policy (tailscale/,
#                  #352): MagicDNS answers with both addresses, so the policy allows both.
#                  Read with `tailscale status --json` as tom on 2026-12-01.
#   cacheKey     — public half of the host's vcache signing key (features/nix/vcache).
#                  The secret half is generated on the host at the service's first
#                  start and never leaves it; the public half is copied here so
#                  clients trust it at eval time. null/absent = the host serves no
#                  cache (yet), and clients leave it out.
#   hostKey      — the host's /etc/ssh/ssh_host_ed25519_key.pub (type and key, no comment).
#                  Read on the host as tom on 2026-12-01 and checked against ssh-keyscan
#                  and the operator's known_hosts. Rotating the host key means updating
#                  this line, ageRecipient, and re-keying the host's secrets (#340).
#   ageRecipient — `ssh-to-age` of hostKey: the age recipient sops-nix decrypts as on that
#                  host (features/security/sops). checks.<system>.sops-recipients proves the
#                  conversion. Absent = the host gets no secrets (huginn, #340).
#   storeKey     — public half of the host's Nix store signing key (#342, ADR-0007). The
#                  secret half is `nix-store-signing-key` in secrets/hosts/<host>.json,
#                  generated with `nix key generate-secret --key-name <host>-store-1` and
#                  piped straight into sops. Every host with signing on trusts every
#                  storeKey (features.hardening.storeSigning.publicKeys). Separate from
#                  cacheKey on purpose: vcache re-signs whatever drakkar's store holds.
#                  Rotating it means a new key name (-store-2), this line, and the secret.
#   meshId       — SHA-256 fingerprint (hex, of the DER certificate) of the host's vpilot mesh
#                  identity (features/ai/vpilot): what every mesh host pins in its `peers`.
#                  The certificate is features/ai/vpilot/mesh/<host>.crt, the key
#                  `vpilot-mesh-key` in secrets/hosts/<host>.json, generated straight into
#                  sops (P-384, self-signed for "cluster", as vpilot makes its own).
#                  checks.<system>.vpilot-mesh-ids proves the fingerprint is the
#                  certificate's. Absent = the host is not on the mesh. Rotating: a new
#                  certificate, key and this line, in one PR.
#   attestKey    — public half of vci's build-provenance key (#376, ADR-0014), on the host
#                  vci runs on. The secret half is `vci-attest-key` in
#                  secrets/hosts/<host>.json (`nix key generate-secret --key-name
#                  vci-attest-<n>`, piped straight into sops). vdeploy trusts every
#                  attestKey (`attestKeys`) for provenance and for nothing else; it is never
#                  a store or cache key. Rotating: generate vci-attest-<n+1> and replace the
#                  secret and this line in one PR (vsign, #407, takes the lifecycle over).
#   online       — false for a host that is out of reach for the long term. It keeps
#                  its roles and its own config, but clients stop using it as a
#                  remote builder or cache (`builders`, `binaryCaches`): Nix's build
#                  hook can pick a dead builder and wait out the TCP timeout for a
#                  derivation (GH-252). Absent = true. Bringing a host back is
#                  deleting its `online = false;` line.
#   intermittent — true for a host that is reachable and deployed (vdeploy, vhealth,
#                  fleet status) but not always on, like a laptop. It is a deploy
#                  target and keeps every role, but clients never use it as a remote
#                  builder or cache, for the same reason as `online = false` (GH-356).
#                  Absent = false. The split: `online` says whether a host is in reach
#                  at all, `intermittent` whether clients may depend on it being up;
#                  `servesClients` is the conjunction.
#
# Compartment trust facts (GH-421, epic GH-419). What the hardware can attest, read by the
# compartment policy; every host carries all four.
#   trustTier       — "local-hw-attested": a fleet machine with a TPM2 that roots its
#                     own attestation. "local-unattested": no TPM2 (or none verified).
#   cpu             — { vendor ("amd" | "intel"); model; sevSnp; tdx; }. sevSnp/tdx say
#                     whether the CPU can run confidential VMs (AMD SEV-SNP, Intel TDX);
#                     consumer parts cannot, so every host today is false/false.
#   tpm2            — a TPM 2.0 is present (/dev/tpm0, tpm_version_major = 2).
#   attestationRoot — the pinned root of the host's DICE chain, the way operatorKey pins
#                     its ssh key. Decided 2026-11-27: pure DICE chains rooted in each
#                     host's TPM, no fleet CA. null until enrolled.
# Facts were read non-root over ssh on 2026-11-27 (/proc/cpuinfo flags, /dev/tpm0,
# /sys/class/tpm/tpm0/tpm_version_major, kvm_amd's sev_snp parameter). A host that was
# unreachable says so next to its facts.
#
# Host names double as MagicDNS short names on the tailnet.
#
# Exposure allowlist (GH-351), per in-scope host (`exposure`; huginn has none by
# decision): what may listen on a non-loopback address. vposture (Industrial/id_vposture)
# judges both halves against it: CI fails a PR whose declared firewall openings or
# declared listeners (lib/posture.nix) an entry does not cover, and each host exports
# `vposture_unlisted_sockets` for what is listening and no entry names. An entry:
#   proto   "tcp", "udp" or "any"
#   port    one port, or ports = [lo hi]
#   bind    optional: "wildcard", "tailnet", "lan", "link-local" or "multicast"
#           (absent: any); loopback is never judged
#   user    optional: the socket's owner, "@operator" for the operator's account
#   owner   the feature (or program) that opens it;   reason   why it may
# The entries were read on 2026-12-01 from `ss -ltnuH` on each host (non-root), and
# from the declared facts. `trustedInterfaces = ["tailscale0"]` makes every listener
# reachable from the tailnet, so a wildcard bind is tailnet exposure (#352).
let
  # Shared entries, by what opens them.
  allow = rec {
    ssh = {
      proto = "tcp";
      port = 22;
      owner = "features/network/ssh";
      reason = "operator logins, fleet deploys and remote builds";
    };
    nodeExporter = {
      proto = "tcp";
      port = 9002;
      owner = "features/monitoring/prometheus (node exporter)";
      reason = "scraped by Prometheus on mimir and muninn over the tailnet";
    };
    tailscale = {
      proto = "udp";
      port = 41641;
      owner = "features/security/tailscale";
      reason = "tailscaled's WireGuard port";
    };
    tailscalePeerApi = {
      proto = "tcp";
      ports = [1024 65535];
      bind = "tailnet";
      user = "root";
      owner = "features/security/tailscale";
      reason = "tailscaled's peer API, on a random port of the tailnet address only";
    };
    # The second, userspace tailscaled (a guest tailnet). Its port is the feature's `port`
    # default; no firewall port is opened for it. No `user`, as for `tailscale`: the
    # declared half (lib/posture.nix) knows a listener's port, not its owner.
    tailscaleGuest = {
      proto = "udp";
      port = 41642;
      owner = "features/security/tailscale-guest";
      reason = "the guest tailnet's userspace tailscaled, its WireGuard port";
    };
    # Even in userspace mode tailscaled opens its peer API in the kernel: 0.0.0.0, a port
    # derived from its tailnet address (32768 and up), bound to the device lo, so only this
    # host reaches it. /proc/net shows the address, not the device: a wildcard bind.
    tailscaleGuestPeerApi = {
      proto = "tcp";
      ports = [32768 65535];
      bind = "wildcard";
      user = "tailscale-guest";
      owner = "features/security/tailscale-guest";
      reason = "the guest tailscaled's peer API, bound to the loopback device (SO_BINDTODEVICE)";
    };
    # vpilot's mesh (features/ai/vpilot): QUIC, so UDP, on the tailnet address only. It is
    # the operator's user service, but no `user`, as for `tailscale`: the declared half
    # (lib/posture.nix) knows a listener's port, not its owner.
    vpilotMesh = {
      proto = "udp";
      port = 7818;
      bind = "tailnet";
      owner = "features/ai/vpilot";
      reason = "vpilot's API and graph for the fleet's other hosts over id_effect's mesh (mutual TLS with pinned certificates, the cookie, operator-signed acts), on the tailnet address only";
    };
    # Its client sockets: STUN probes and port-mapping requests go out from unconnected UDP
    # sockets in the kernel's ephemeral range, open for a moment (seen in the VM test).
    tailscaleGuestEphemeral = {
      proto = "udp";
      ports = [32768 60999];
      user = "tailscale-guest";
      owner = "features/security/tailscale-guest";
      reason = "the guest tailscaled's short-lived client sockets (STUN, port mapping)";
    };
    mdns = {
      proto = "udp";
      port = 5353;
      owner = "avahi (features/nixos/networking), browsers and media apps";
      reason = "multicast DNS service discovery on the local link";
    };
    dhcpv6 = {
      proto = "udp";
      port = 546;
      bind = "link-local";
      owner = "NetworkManager / dhcpcd";
      reason = "the DHCPv6 client, on the link-local address";
    };
    searx = {
      proto = "tcp";
      port = 4001;
      owner = "features/network/searx";
      reason = "local SearXNG for the operator and mcp-searxng";
    };
    homepage = {
      proto = "tcp";
      port = 8083;
      owner = "features/monitoring/homepage-dashboard";
      reason = "the fleet dashboard page";
    };
    grafana = {
      proto = "tcp";
      port = 3000;
      owner = "features/monitoring/grafana";
      reason = "dashboards, over the tailnet";
    };
    prometheus = {
      proto = "tcp";
      port = 9001;
      owner = "features/monitoring/prometheus";
      reason = "Prometheus' UI and API, read by Grafana";
    };
    rpcbind = {
      proto = "any";
      port = 111;
      owner = "NFS (features/storage/nfs-server, nfs-client)";
      reason = "rpcbind, which NFSv3 clients and servers need";
    };
    gsconnect = {
      proto = "any";
      port = 1716;
      user = "@operator";
      owner = "features/window-manager/gnome (GSConnect)";
      reason = "KDE Connect protocol, phone pairing";
    };
    # A desktop's own apps (browsers, Spotify, qBittorrent) open client and discovery
    # sockets in the kernel's ephemeral range; only for the operator's account.
    operatorEphemeral = {
      proto = "any";
      ports = [32768 60999];
      user = "@operator";
      owner = "the operator's desktop session";
      reason = "client and discovery sockets of desktop apps, in the ephemeral range";
    };
  };

  hosts = {
    drakkar = {
      description = "desktop and gaming station";
      trustTier = "local-hw-attested";
      # Zen 4 desktop part: svm, but no SEV/SEV-SNP (kvm_amd sev_snp = N).
      cpu = {
        vendor = "amd";
        model = "AMD Ryzen 9 7950X";
        sevSnp = false;
        tdx = false;
      };
      tpm2 = true;
      attestationRoot = null;
      # vdeploy: vdeploy deploys this host, health-checked with rollback, and comin is
      # retired (features/nix/vdeploy, GH-160).
      roles = ["desktop" "builder" "nfs-client" "vdeploy"];
      tailscaleIp = "100.69.213.35";
      tailscaleIp6 = "fd7a:115c:a1e0::7938:d524";
      # Public half of /var/lib/private/vcache/secret-key, logged by vcache-ensure-key
      # (`journalctl -u vcache`). Rotating that key means updating this line.
      cacheKey = "drakkar-vcache-1:WtADMHunhHX0O8Et3619eHQwtbl4EkFEfwrujjaYMv8=";
      operatorKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIAtviEPSAz5PlJ8K8mFzSQz/Y6WqzqrBA5PzXkhjZ2/y tom@drakkar";
      hostKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIKjps300CEllTD8M5xCBDDlviK1uFiWrT+RvGWxupnGx";
      ageRecipient = "age1j3vhsezvppz4egxf3rde7ageyuyjf0kazcy0s2x4akqldqf6v44qh8xtn4";
      storeKey = "drakkar-store-1:GGd3bIOilFTiTOqFY3awhcIXZbfWps5dXgxtR73z+xI=";
      # vci signs its build provenance with this (#376, ADR-0014): `vci-attest-key` in
      # secrets/hosts/drakkar.json, generated straight into sops as storeKey was.
      attestKey = "vci-attest-1:6Eq2YEROCMebIT0WsU28a1DNqhNNbu8pcdP1IyWaTJ8=";
      meshId = "a728ede0de0cc4ad5c0771d64afa8bd1eb7a46708d5e598935b69cdd07a2d7b2";
      builder = {
        maxJobs = 8;
        speedFactor = 2;
        supportedFeatures = ["big-parallel" "kvm" "nixos-test"];
      };
      exposure = with allow; [
        ssh
        nodeExporter
        tailscale
        tailscalePeerApi
        tailscaleGuest
        tailscaleGuestPeerApi
        tailscaleGuestEphemeral
        vpilotMesh
        mdns
        dhcpv6
        searx
        rpcbind
        gsconnect
        operatorEphemeral
        {
          proto = "tcp";
          port = 5100;
          bind = "tailnet";
          owner = "features/nix/vcache";
          reason = "the fleet's binary cache, on the tailnet address only";
        }
        {
          proto = "tcp";
          port = 3128;
          bind = "lan";
          owner = "features/ai/agent-vm";
          reason = "each agent VM's allowlisting proxy, on its host-side bridge address only";
        }
        {
          proto = "tcp";
          port = 3129;
          bind = "lan";
          owner = "features/ai/agent-vm";
          reason = "each agent VM's LLM gateway (vgateway, #402), on its host-side bridge address only";
        }
        {
          proto = "any";
          port = 57621;
          user = "@operator";
          owner = "features/media/spotify";
          reason = "Spotify Connect's local discovery";
        }
        {
          proto = "udp";
          port = 1900;
          user = "@operator";
          owner = "features/media/spotify";
          reason = "SSDP discovery of speakers and casts";
        }
        {
          proto = "any";
          port = 42932;
          user = "@operator";
          owner = "features/media/qbittorrent";
          reason = "qBittorrent's incoming peer port";
        }
        {
          proto = "udp";
          port = 6771;
          user = "@operator";
          owner = "features/media/qbittorrent";
          reason = "BitTorrent local service discovery";
        }
      ];
    };
    huginn = {
      # Out of reach since 2026-11 (no WiFi, router full): no longer a builder for clients (GH-252).
      online = false;
      description = "tablet (Intel N200)";
      # UNVERIFIED: huginn was unreachable on 2026-11-27 (ssh timed out). The CPU is from
      # hosts/huginn (N200, Alder Lake-N: vmx, no TDX). Its TPM is not checked, so it
      # claims none and stays unattested until probed; the N200's PTT is a likely TPM2.
      trustTier = "local-unattested";
      cpu = {
        vendor = "intel";
        model = "Intel N200";
        sevSnp = false;
        tdx = false;
      };
      tpm2 = false;
      attestationRoot = null;
      roles = ["tablet" "builder" "nfs-client"];
      tailscaleIp = "100.70.136.13";
      tailscaleIp6 = "fd7a:115c:a1e0::4838:880e";
      operatorKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAINvaH/4XK0nQr6vo1ZZYpk0SIv0LvtJm6yxWMv7U2/Gb tom@huginn";
      builder = {
        maxJobs = 4;
        speedFactor = 1;
        supportedFeatures = ["kvm" "nixos-test"];
      };
    };
    mimir = {
      description = "always-on file server";
      trustTier = "local-hw-attested";
      # Zen 3 mobile part: svm, no SEV/SEV-SNP (kvm_amd sev_snp = N).
      cpu = {
        vendor = "amd";
        model = "AMD Ryzen 7 5825U";
        sevSnp = false;
        tdx = false;
      };
      tpm2 = true;
      attestationRoot = null;
      # vdeploy: vdeploy deploys this host instead of comin (GH-160), after drakkar's 5
      # clean deploys on 2026-11-22.
      roles = ["server" "monitoring" "nfs-server" "remote-desktop-relay" "vdeploy"];
      # vdeploy waits for main to sit still this long before it starts a plan (GH-221).
      # vdeploy never cancels a plan, so a plan started on a commit that is superseded
      # a minute later is a whole plan of lag. Measured 2026-11-21/22 over 48 h: 20 of
      # 73 gaps between merges on main were under 2 min (agents merging back to back),
      # and comin had each of mimir's generations ready a median 4 min after its merge,
      # because mimir substitutes from drakkar's cache. 2 min collapses those bursts. A
      # longer window (10 min would cover 38 of the 73 gaps) would cost more waiting than
      # a plan takes.
      deployDebounce = "2m";
      tailscaleIp = "100.103.79.41";
      tailscaleIp6 = "fd7a:115c:a1e0::a738:4f2a";
      operatorKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIHaaBOy2a1WnlGy5B6WwEmVlf7s5VUgVIbsjdGZrsmK+ tom@mimir";
      hostKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIPmAI+mn8+U+riF4SepsIDiBWVclRkyCiIPlfwWFlJny";
      ageRecipient = "age1sqw3582hsmkspeltykj0wc3xarc4x87vy6fyga9vfplyxhxu4gxs5lqn25";
      storeKey = "mimir-store-1:/vIJYP5NsYaCA28n2Zj2x7tErQmn0j6KMqkNQb+W/CM=";
      meshId = "435dab339a62a221aff9ce98e8801f1580ef94bc23d0cb357180cacaa286f376";
      exposure = with allow; [
        ssh
        nodeExporter
        tailscale
        tailscalePeerApi
        mdns
        dhcpv6
        searx
        homepage
        grafana
        prometheus
        rpcbind
        vpilotMesh
        {
          proto = "tcp";
          port = 3128;
          bind = "lan";
          owner = "features/ai/agent-vm";
          reason = "each agent VM's allowlisting proxy, on its host-side bridge address only";
        }
        {
          proto = "tcp";
          port = 3129;
          bind = "lan";
          owner = "features/ai/agent-vm";
          reason = "each agent VM's LLM gateway (vgateway, #402), on its host-side bridge address only";
        }
        {
          proto = "any";
          port = 2049;
          owner = "features/storage/nfs-server";
          reason = "nfsd, the media share for the nfs-client hosts";
        }
        {
          proto = "any";
          port = 20048;
          owner = "features/storage/nfs-server";
          reason = "rpc.mountd on its pinned port";
        }
        {
          proto = "any";
          port = 32765;
          owner = "features/storage/nfs-server";
          reason = "rpc.statd (NFSv3 locking) on its pinned port";
        }
        {
          proto = "any";
          port = 32766;
          owner = "features/storage/nfs-server";
          reason = "lockd (NFSv3 locking) on its pinned port";
        }
        {
          proto = "tcp";
          ports = [21115 21119];
          owner = "features/fleet/remote-desktop-relay";
          reason = "RustDesk rendezvous and relay (hbbs, hbbr)";
        }
        {
          proto = "udp";
          port = 21116;
          owner = "features/fleet/remote-desktop-relay";
          reason = "RustDesk rendezvous (hbbs)";
        }
        {
          proto = "udp";
          ports = [32768 65535];
          user = "rustdesk";
          owner = "features/fleet/remote-desktop-relay";
          reason = "RustDesk's own UDP socket on a port the kernel picks";
        }
        {
          proto = "tcp";
          port = 9093;
          bind = "tailnet";
          owner = "features/monitoring/alerting";
          reason = "Alertmanager, which the monitoring hosts' Prometheus send alerts to (#672)";
        }
        {
          proto = "tcp";
          port = 2586;
          bind = "tailnet";
          owner = "features/monitoring/alerting";
          reason = "ntfy, where alerts are delivered and devices subscribe (#672)";
        }
        {
          proto = "tcp";
          port = 8990;
          bind = "tailnet";
          user = "@operator";
          owner = "the trading service (outside this repository), run by the operator";
          reason = "its API, on the tailnet address only";
        }
      ];
    };
    muninn = {
      # The STIG test host (GH-356): back on the tailnet over WiFi since 2026-11-26, deployed
      # by vdeploy and checked by vhealth, but a laptop that is not always on. So it is a
      # deploy target and never a remote builder or cache for clients (GH-252).
      intermittent = true;
      description = "work laptop; monitoring standby when mimir is down";
      trustTier = "local-hw-attested";
      # Comet Lake-H: vmx, no TDX.
      cpu = {
        vendor = "intel";
        model = "Intel Core i7-10750H";
        sevSnp = false;
        tdx = false;
      };
      tpm2 = true;
      attestationRoot = null;
      # vdeploy: vdeploy deploys this host instead of comin (#437), the test host first.
      # nfs-client: mounts mimir's /data and is in its export list, as drakkar.
      roles = ["laptop" "work" "builder" "monitoring" "vdeploy" "nfs-client"];
      # WiFi; read from `tailscale status` on 2026-12-01, the same address as on 2026-11-26.
      tailscaleIp = "100.91.184.44";
      tailscaleIp6 = "fd7a:115c:a1e0::902a:b82d";
      operatorKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIAC/xRRyQ1Om1ChkxfeqfK8HjvAgzg1d+bfgU9ALxgYx tom@muninn";
      hostKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIG7UmbMfwXcu312ys9BrqdB74Zw2HbgI1rNaB7jjvtoF";
      ageRecipient = "age1qazlj70esmky5ltfr98gzf0un7kzl85u8l7xkl9epy6926jrm3sqaj3f3s";
      storeKey = "muninn-store-1:gdHIYkDbz52veT9nV+/pCGl+IkKwqAxtd2s4gp9I/ks=";
      meshId = "334ce2d2d8736b7806dbe2d235329ae2c995efa660c645454639f7df79c43105";
      builder = {
        maxJobs = 4;
        speedFactor = 1;
        supportedFeatures = ["kvm" "nixos-test"];
      };
      exposure = with allow; [
        ssh
        nodeExporter
        tailscale
        tailscalePeerApi
        mdns
        dhcpv6
        searx
        homepage
        grafana
        prometheus
        gsconnect
        operatorEphemeral
        vpilotMesh
        {
          proto = "tcp";
          port = 5100;
          bind = "tailnet";
          owner = "features/nix/vcache";
          reason = "muninn's own binary cache (#437), on the tailnet address only; no client substitutes from it";
        }
        {
          proto = "tcp";
          port = 3128;
          bind = "lan";
          owner = "features/ai/agent-vm";
          reason = "each agent VM's allowlisting proxy, on its host-side bridge address only";
        }
        {
          proto = "tcp";
          port = 3129;
          bind = "lan";
          owner = "features/ai/agent-vm";
          reason = "each agent VM's LLM gateway (vgateway, #402), on its host-side bridge address only";
        }
      ];
    };
  };

  # Order is part of the contract: prometheus target order and remote-builder
  # preference follow these lists, so they are explicit rather than attrNames
  # (which is alphabetical).
  order = ["mimir" "drakkar" "huginn" "muninn"];
  builderOrder = ["drakkar" "muninn" "huginn"];
  nfsClientOrder = ["drakkar" "huginn" "muninn"];

  hasRole = role: name: builtins.elem role hosts.${name}.roles;
  isOnline = name: hosts.${name}.online or true;
  isIntermittent = name: hosts.${name}.intermittent or false;
  # Whether clients may use the host as a remote builder or cache: in reach and always on.
  servesClients = name: isOnline name && !(isIntermittent name);

  # The builders clients actually use: builderOrder minus the offline and intermittent hosts.
  clientBuilderOrder = builtins.filter servesClients builderOrder;
  withRole = role: builtins.filter (hasRole role) order;

  # vcache's TCP port, on every serving host's tailnet address.
  cachePort = 5100;

  # vpilot's mesh port (UDP, QUIC) on every mesh host's tailnet address (allow.vpilotMesh).
  meshPort = allow.vpilotMesh.port;
  # The hosts on vpilot's mesh: a meshId and a tailnet address, in fleet order.
  meshHosts = builtins.filter (n: hosts.${n} ? meshId && hosts.${n} ? tailscaleIp) order;

  # A cache host, by the same test as binaryCaches below: a builder with a tailnet
  # address and a published cacheKey.
  isCacheIn = hs: name: let
    h = hs.${name} or {};
  in
    builtins.elem "builder" (h.roles or []) && h ? tailscaleIp && (h.cacheKey or null) != null;

  # Whether `name` pushes its builds to the fleet cache (features/nix/vpush, switched on
  # from profiles/base.nix): every builder-role host that is not a cache itself, as long
  # as some other host is one. Automatic, not opt-in; the rollback is the one option
  # `features.nix.vpush.enable = lib.mkForce false`. A cache never pushes to itself: it
  # IS the cache. Takes the host set, so the rule is testable on another inventory.
  pushesToCacheIn = hs: name: let
    h = hs.${name} or {};
    otherCaches = builtins.filter (n: n != name && isCacheIn hs n) (builtins.attrNames hs);
  in
    builtins.elem "builder" (h.roles or []) && !(isCacheIn hs name) && otherCaches != [];
in {
  inherit hosts order hasRole isOnline isIntermittent servesClients withRole cachePort isCacheIn pushesToCacheIn meshPort meshHosts;

  pushesToCache = pushesToCacheIn hosts;

  # The hosts that push their builds to the cache, in fleet order.
  cachePushers = builtins.filter (pushesToCacheIn hosts) order;

  # The fleet's binary caches (features/nix/vcache), in builder preference order:
  # builder-role hosts that serve clients, with a tailnet address and a published cacheKey.
  binaryCaches =
    map (name: {
      inherit name;
      url = "http://${hosts.${name}.tailscaleIp}:${toString cachePort}";
      publicKey = hosts.${name}.cacheKey;
    })
    (builtins.filter (name: hasRole "builder" name && hosts.${name} ? tailscaleIp && (hosts.${name}.cacheKey or null) != null) clientBuilderOrder);

  # Alphabetical, like builtins.attrNames.
  names = builtins.attrNames hosts;

  # Where alerts are delivered from (#672, features/monitoring/alerting): the first
  # monitoring-role host that clients may depend on (online, not intermittent), with a
  # tailnet address. Every monitoring host's Prometheus sends to its Alertmanager. null
  # when there is none.
  alertingHost = let
    candidates = builtins.filter (n: servesClients n && hosts.${n} ? tailscaleIp) (withRole "monitoring");
  in
    if candidates == []
    then null
    else builtins.head candidates;

  # Alertmanager and ntfy ports on the alerting host (tailnet address only).
  alertmanagerPort = 9093;
  ntfyPort = 2586;

  # Remote builders for clients, in preference order; offline and intermittent hosts are left out.
  builders = map (name: {inherit name;} // hosts.${name}.builder) clientBuilderOrder;

  nfsClients = builtins.filter (hasRole "nfs-client") nfsClientOrder;

  operatorKeys = builtins.filter (k: k != null) (map (name: hosts.${name}.operatorKey) (builtins.attrNames hosts));

  # Keys trusted to act on agent sessions over the vpilot mesh: online hosts only (huginn is
  # online = false and stays out; decided 2026-12-28).
  meshOperatorKeys = builtins.filter (k: k != null) (map (name: hosts.${name}.operatorKey) (builtins.filter isOnline (builtins.attrNames hosts)));

  # Hosts that hold sops secrets (#340): those with an ageRecipient, alphabetical.
  sopsHosts = builtins.filter (name: hosts.${name} ? ageRecipient) (builtins.attrNames hosts);

  # Public halves of the fleet's store signing keys (#342), in fleet order.
  storeKeys = map (name: hosts.${name}.storeKey) (builtins.filter (name: hosts.${name} ? storeKey) order);

  # Public halves of vci's build-provenance keys (#376), in fleet order: what vdeploy
  # checks a provenance record's signature against.
  attestKeys = map (name: hosts.${name}.attestKey) (builtins.filter (name: hosts.${name} ? attestKey) order);
}
