# Colocated suite for features/ai/agent-vm (ADR-0009, #353): what a slot is made of, and what
# its guest does not get. The runtime half (from inside a guest) is test.nix.
let
  assay = import ../../../common/assay/default.nix;
  nixos = import ../../../common/assay/nixos.nix;
  inherit (nixos) lib;

  cfg = nixos.eval {
    modules = [
      ./default.nix
      {
        features.ai.agent-vm = {
          slots = 2;
          operators = ["tom"];
          guestPackages = [];
        };
      }
    ];
  };
  guest = cfg.features.ai.agent-vm.guest.config;
  vm = cfg.features.virtualisation.microvm-host.vms.agent-1;
  vmm = cfg.systemd.services.microvm-agent-1.serviceConfig;
  fs = cfg.systemd.services.microvm-agent-1-fs-work.serviceConfig;
  proxy = cfg.systemd.services.agent-vm-proxy-1.serviceConfig;
  shareSources = map (s: s.source) guest.microvm.shares;

  # With the gateway (#402): a stand-in package, a credential path that is never read here.
  cfgGw = nixos.eval {
    modules = [
      ./default.nix
      ({pkgs, ...}: {
        features.ai.agent-vm = {
          slots = 2;
          operators = ["tom"];
          guestPackages = [];
          gateway = {
            enable = true;
            package = pkgs.writeShellScriptBin "vgateway" "";
            credentialFile = "/nonexistent/anthropic-oauth-token";
          };
        };
      })
    ];
  };
  gwUnit = cfgGw.systemd.services.agent-vm-gateway-1;
  gw = gwUnit.serviceConfig;

  # The gateway as the operator, on their live Claude Code login (a stand-in path here).
  cfgLogin = nixos.eval {
    modules = [
      ./default.nix
      ({pkgs, ...}: {
        features.ai.agent-vm = {
          slots = 1;
          operators = ["tom"];
          guestPackages = [];
          gateway = {
            enable = true;
            package = pkgs.writeShellScriptBin "vgateway" "";
            credentialUser = "tom";
            credentialFile = "/home/tom/.claude/login-stand-in.json";
          };
        };
      })
    ];
  };
  lg = cfgLogin.systemd.services.agent-vm-gateway-1.serviceConfig;
in
  assay.suite "ai-agent-vm" {
    slotsAreDeclared = assay.eq (builtins.attrNames cfg.features.virtualisation.microvm-host.vms) ["agent-1" "agent-2"];

    # The store is this guest's closure on an image, not the host's /nix/store.
    closureOnlyStore = assay.eq [guest.microvm.storeOnDisk guest.microvm.storeDiskType] [true "erofs"];
    noHostStoreShare = assay.eq (builtins.elem "/nix/store" shareSources) false;
    # The one share is the slot's work directory: nothing from any home directory.
    onlyOneShare = assay.eq (builtins.length shareSources) 1;
    slotSharesItsWork = assay.eq (map (s: s.source) vm.shares) ["/var/lib/microvm-host/agent-1/work"];
    noHomeShare = assay.eq (builtins.any (lib.hasPrefix "/home") shareSources) false;
    # No operator key: the only authorized keys are the session's, on the share.
    noOperatorKey = assay.eq [guest.users.users.agent.openssh.authorizedKeys.keys guest.services.openssh.authorizedKeysFiles] [[] ["/work/.session/authorized_keys"]];
    noRootLogin = assay.eq guest.services.openssh.settings.PermitRootLogin "no";
    sshOverVsockOnly = assay.eq [guest.microvm.vsock.ssh.enable guest.services.openssh.openFirewall guest.networking.firewall.allowedTCPPorts] [true false []];
    # No route, no resolver: the proxy is the way out.
    noResolver = assay.eq guest.networking.nameservers [];
    proxyIsTheWayOut = assay.eq [(lib.hasInfix "/work/.session/net.env" guest.environment.extraInit) (lib.hasInfix "agent-vm-net-1.env" (builtins.concatStringsSep " " vmm.ExecStartPre))] [true true];
    slotTapAtRunTime = assay.eq [cfg.systemd.services.microvm-agent-1.environment.AGENT_TAP guest.microvm.interfaces] ["agvm1" []];
    guestUidMapped = assay.eq (lib.hasInfix "--translate-uid=map:1000:8101:1" fs.ExecStart) true;
    cloudHypervisor = assay.eq guest.microvm.hypervisor "cloud-hypervisor";
    ownDaemonNotTheHosts = assay.eq (lib.unique guest.nix.settings.trusted-users) ["root"];

    # Host side: the VMM and virtiofsd as the slot's own user, sandboxed, limited.
    ownUser = assay.eq [vmm.User fs.User cfg.users.users.agent-vm-1.uid] ["agent-vm-1" "agent-vm-1" 8101];
    vmmSandboxed = assay.eq [vmm.ProtectSystem vmm.ProtectHome vmm.NoNewPrivileges vmm.CapabilityBoundingSet vmm.DevicePolicy] ["strict" true true "" "closed"];
    vmmLimited = assay.eq [vmm.MemoryMax vmm.CPUQuota vmm.MemorySwapMax] ["5120M" "400%" "0"];
    virtiofsdNoNetwork = assay.eq [fs.PrivateNetwork fs.ReadWritePaths] [true ["/var/lib/microvm-host/agent-1/work"]];
    tapOwnedBySlot = assay.eq (lib.hasInfix "user agent-vm-1" (builtins.head cfg.systemd.services.microvm-agent-1-tap.serviceConfig.ExecStart)) true;
    operatorsInGroup = assay.eq cfg.users.groups.agent-vm.members ["tom"];
    stateDir = assay.eq vm.stateDir "/var/lib/microvm-host/agent-1";

    # The proxy: no private, tailnet or loopback destination, only the guest as a client.
    proxyDeniesFleet = assay.eq (map (r: builtins.elem r proxy.IPAddressDeny) ["100.64.0.0/10" "192.168.0.0/16" "10.0.0.0/8" "127.0.0.0/8" "fc00::/7"]) [true true true true true];
    proxyAllowsOnlyItsGuest = assay.eq (builtins.head proxy.IPAddressAllow) "10.233.1.2/32";
    proxyResolvesPublicly = assay.eq (lib.hasSuffix ":/etc/resolv.conf" (builtins.head proxy.BindReadOnlyPaths)) true;
    firewallOnlyProxyPort = assay.eq cfg.networking.firewall.interfaces.agvm1.allowedTCPPorts [3128];

    # The gateway is off unless asked for, and then one per slot, bound to its slot.
    noGatewayByDefault = assay.eq (cfg.systemd.services ? agent-vm-gateway-1) false;
    gatewayPerSlot = assay.eq (map (n: cfgGw.systemd.services ? "agent-vm-gateway-${n}") ["1" "2"]) [true true];
    gatewayListensOnSlotHost = assay.eq (lib.hasInfix "--listen 10.233.1.1:3129" gw.ExecStart) true;
    gatewayReadsSlotBearer = assay.eq (lib.hasInfix "--session-token-file /var/lib/microvm-host/agent-1/session/llm.token" gw.ExecStart) true;
    # The credential reaches the gateway through systemd, never through the guest's share.
    gatewayCredentialViaSystemd = assay.eq [gw.LoadCredential (lib.hasInfix "%d/anthropic-oauth-token" gw.ExecStart)] [["anthropic-oauth-token:/nonexistent/anthropic-oauth-token"] true];
    # Its own user, not in agent-vm (which may start slots); it reads the bearer by ACL.
    gatewayOwnUser = assay.eq [gw.User cfgGw.users.users.vgateway.isSystemUser cfgGw.users.users.vgateway.extraGroups cfgGw.users.groups.agent-vm.members] ["vgateway" true [] ["tom"]];
    gatewayReadsByAcl = assay.eq (builtins.elem "a+ /var/lib/microvm-host/agent-1/session - - - - group:vgateway:r-x,default:group:vgateway:r--" cfgGw.systemd.tmpfiles.rules) true;
    gatewaySandboxed = assay.eq [gw.ProtectSystem gw.ProtectHome gw.NoNewPrivileges gw.CapabilityBoundingSet] ["strict" true true ""];
    gatewayDeniesFleet = assay.eq (map (r: builtins.elem r gw.IPAddressDeny) ["100.64.0.0/10" "192.168.0.0/16" "10.0.0.0/8" "127.0.0.0/8"]) [true true true true];
    gatewayOnlyItsGuest = assay.eq (builtins.head gw.IPAddressAllow) "10.233.1.2/32";
    gatewayStartsWithTheSlot = assay.eq [gwUnit.requiredBy gwUnit.bindsTo] [["microvm-agent-1.service"] ["microvm-agent-1-tap.service"]];
    firewallProxyAndGateway = assay.eq cfgGw.networking.firewall.interfaces.agvm1.allowedTCPPorts [3128 3129];
    # Every session input reaches the guest but the gateway's copy of the bearer.
    inputsCopiedButBearer = assay.eq (lib.hasInfix "agent-vm-copy-inputs" (builtins.concatStringsSep " " vmm.ExecStartPre)) true;
    # Every ExecStartPre is one command line (no text glued onto a store path).
    gatewayStartLinesAreSingle = assay.eq (builtins.any (l: lib.hasInfix "\n" l) cfgGw.systemd.services.microvm-agent-1.serviceConfig.ExecStartPre) false;
    # A driven session starts at the prompt: the guest seeds Claude Code's first-run state.
    guestSeedsClaude = assay.eq (lib.hasInfix "agent-seed-claude" (builtins.concatStringsSep " " guest.systemd.services.agent-session.serviceConfig.ExecStartPost)) true;
    guestSourcesSessionEnv = assay.eq (lib.hasInfix "/work/.session/session.env" guest.environment.extraInit) true;

    # credentialUser: the gateway is the operator, reads their login file directly (no
    # LoadCredential), sees only that file's directory of their home, read-only.
    loginGatewayIsTheOperator = assay.eq [lg.User (lg ? Group) (lg ? LoadCredential)] ["tom" false false];
    loginGatewayReadsTheFile = assay.eq (lib.hasInfix "--credential-file /home/tom/.claude/login-stand-in.json" lg.ExecStart) true;
    loginGatewaySeesOnlyItsDir = assay.eq [lg.ProtectHome (builtins.elem "-/home/tom/.claude" lg.BindReadOnlyPaths)] ["tmpfs" true];
    # #1029: the login's directory may not exist yet (the operator never ran claude). The bind
    # is optional ("-"), so the gateway and its slot still start; it answers 5xx until login.
    loginBindIsOptional = assay.eq (builtins.filter (lib.hasInfix "/home/tom/.claude") lg.BindReadOnlyPaths) ["-/home/tom/.claude"];
    loginGatewayStillSandboxed = assay.eq [lg.ProtectSystem lg.NoNewPrivileges lg.CapabilityBoundingSet (builtins.elem "10.0.0.0/8" lg.IPAddressDeny)] ["strict" true "" true];
    # No vgateway user and no ACLs then: the operator reads the bearer through agent-vm.
    loginGatewayNoSystemUser = assay.eq [(cfgLogin.users.users ? vgateway) (builtins.any (lib.hasInfix "group:vgateway") cfgLogin.systemd.tmpfiles.rules)] [false false];
  }
