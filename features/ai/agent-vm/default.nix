# One microVM per agent session (ADR-0009, #353, the P0 development tier of #419).
#
# `slots` declared VMs, agent-1 .. agent-N, each on microvm-host (its own uid, sandboxed VMM and
# virtiofsd), each with its own egress proxy. A session is `vagent run --slot N --branch B`:
# see Industrial/id_vagent. Per slot n:
#
#   user        agent-vm-n, uid 8100+n; its virtiofsd shows it to the guest as `agent` (1000)
#   state       /var/lib/microvm-host/agent-n: sockets (vsock notify.vsock, api.sock, work.sock),
#               session.img (the guest's overlay store, recreated each session), session/ (the
#               launcher's inputs: authorized_keys, session.env), work/ (the guest's /work)
#   network     tap agvm<n>, host 10.233.<n>.1/24, guest .2; no forwarding; the host firewall
#               admits only the proxy port from it
#   proxy       agent-vm-proxy-n: tinyproxy on 10.233.<n>.1:3128, a default-deny allowlist of
#               host names; its unit may not reach private, tailnet, link-local or loopback
#               addresses, and it resolves through public resolvers, never MagicDNS or the LAN
#   vsock       hybrid (a Unix socket per VM): readiness (Type=notify) and ssh to the guest
#   gateway     (gateway.enable) agent-vm-gateway-n: vgateway on 10.233.<n>.1:3129, the guest's
#               ANTHROPIC_BASE_URL. It accepts only the session's bearer (session/llm.token,
#               made by vagent per session), swaps in the operator's credential, which never
#               enters a guest (ADR-0009 decision 7, #402), and writes an audit line per request
#               to /var/log/vgateway. api.anthropic.com leaves the proxy's allowlist then.
#
# Every slot runs the same guest system (./guest.nix); the slot is the host side. Each start
# empties work/ and deletes session.img (as the slot's user), writes the slot's address and
# proxy (net.env) and copies session/
# into work/.session. Nothing else from the host reaches the guest.
#
# Probe (no root): `systemctl status microvm-agent-1`; as the operator, `vagent run --slot 1
# --branch probe --command 'curl -sI https://github.com'`.
#
# Rollback: `features.ai.agent-vm.enable = lib.mkForce false;`.
{
  config,
  lib,
  pkgs,
  inputs,
  ...
}: let
  cfg = config.features.ai.agent-vm;
  vagentPkg = inputs.id_vagent.packages.${pkgs.stdenv.hostPlatform.system}.default;
  gw = cfg.gateway;
  # The gateways run as the operator and read their live Claude Code login (#402).
  byUser = gw.credentialUser != null;
  # The host's absolute tools first; the operator's own options after.
  vagent = pkgs.writeShellScriptBin "vagent" ''
    exec ${vagentPkg}/bin/vagent ${lib.escapeShellArgs [
      "--systemctl"
      "${config.systemd.package}/bin/systemctl"
      "--ssh"
      "${pkgs.openssh}/bin/ssh"
      "--ssh-keygen"
      "${pkgs.openssh}/bin/ssh-keygen"
      "--ssh-proxy"
      "${config.systemd.package}/lib/systemd/systemd-ssh-proxy"
      "--git"
      "${pkgs.git}/bin/git"
      "--cp"
      "${pkgs.coreutils}/bin/cp"
    ]} "$@"
  '';

  slotNumbers = lib.range 1 cfg.slots;
  nameOf = n: "agent-${toString n}";
  stateOf = n: "/var/lib/microvm-host/${nameOf n}";

  # What differs per slot. None of it is in the guest system (see ./guest.nix).
  params = n: {
    name = nameOf n;
    uid = cfg.uidBase + n;
    tap = "agvm${toString n}";
    hostIp = "10.233.${toString n}.1";
    guestIp = "10.233.${toString n}.2";
    workDir = "${stateOf n}/work";
  };

  # The agent's uid inside every guest; each slot's virtiofsd maps it to the slot's own.
  guestUid = 1000;

  # One guest system for every slot.
  guest = import "${pkgs.path}/nixos/lib/eval-config.nix" {
    inherit (pkgs.stdenv.hostPlatform) system;
    specialArgs.agentVm = {
      inherit (cfg) memory vcpu volumeSize;
      inherit guestUid;
      packages = cfg.guestPackages;
      hostPkgs = pkgs;
    };
    modules = [inputs.microvm.nixosModules.microvm ./guest.nix] ++ cfg.guestModules;
  };

  # The slot's address and proxy, read by the guest at boot (/work/.session/net.env).
  netEnvOf = n: let
    p = params n;
    proxy = "http://${p.hostIp}:${toString cfg.proxyPort}";
  in
    pkgs.writeText "agent-vm-net-${toString n}.env" (''
        AGENT_GUEST_IP=${p.guestIp}
        http_proxy=${proxy}
        https_proxy=${proxy}
        HTTP_PROXY=${proxy}
        HTTPS_PROXY=${proxy}
        no_proxy=127.0.0.1,localhost${lib.optionalString gw.enable ",${p.hostIp}"}
        NO_PROXY=127.0.0.1,localhost${lib.optionalString gw.enable ",${p.hostIp}"}
      ''
      + lib.optionalString gw.enable ''
        ANTHROPIC_BASE_URL=http://${p.hostIp}:${toString gw.port}
      '');

  # Private, tailnet, link-local, loopback, multicast: never a proxy destination.
  denied = [
    "0.0.0.0/8"
    "10.0.0.0/8"
    "100.64.0.0/10"
    "127.0.0.0/8"
    "169.254.0.0/16"
    "172.16.0.0/12"
    "192.168.0.0/16"
    "224.0.0.0/4"
    "240.0.0.0/4"
    "::1/128"
    "fc00::/7"
    "fe80::/10"
    "ff00::/8"
  ];

  # With the gateway, model traffic has one way out: the gateway, not the proxy.
  allowed = lib.filter (h: !(gw.enable && h == "^api\\.anthropic\\.com$")) cfg.allowlist;
  filterFile = pkgs.writeText "agent-vm-allowlist" (lib.concatMapStrings (h: h + "\n") allowed);
  resolvConf = pkgs.writeText "agent-vm-resolv.conf" (lib.concatMapStrings (r: "nameserver ${r}\n") cfg.resolvers);
  hostsFile = pkgs.writeText "agent-vm-hosts" "127.0.0.1 localhost\n";
  nsswitch = pkgs.writeText "agent-vm-nsswitch.conf" "hosts: files dns\n";

  copyInputs = pkgs.writeShellScript "agent-vm-copy-inputs" ''
    set -eu
    for f in "$1"/*; do
      [ -f "$f" ] && [ ! -L "$f" ] || continue
      case "''${f##*/}" in llm.token | *.vagent-tmp) continue ;; esac
      ${pkgs.coreutils}/bin/cp --no-dereference "$f" "$2"/
    done
  '';

  proxyConf = n:
    pkgs.writeText "agent-vm-proxy-${toString n}.conf" ''
      Port ${toString cfg.proxyPort}
      Listen ${(params n).hostIp}
      Allow ${(params n).guestIp}
      Timeout 600
      MaxClients 64
      Syslog On
      LogLevel Connect
      DisableViaHeader Yes
      FilterDefaultDeny Yes
      FilterType ere
      FilterURLs No
      FilterCaseSensitive No
      Filter "${filterFile}"
      ConnectPort 443
    '';
in {
  imports = [../../virtualisation/microvm-host];

  options.features.ai.agent-vm = {
    slots = lib.mkOption {
      type = lib.types.ints.between 1 32;
      default = 3;
      description = "How many sessions may run at once.";
    };
    operators = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [];
      description = "Users who may start sessions (members of `agent-vm`).";
    };
    uidBase = lib.mkOption {
      type = lib.types.int;
      default = 8100;
      description = "Slot n's user (and the guest's agent) has uid uidBase + n.";
    };
    memory = lib.mkOption {
      type = lib.types.int;
      default = 4096;
      description = "Guest memory per slot, MiB.";
    };
    vcpu = lib.mkOption {
      type = lib.types.int;
      default = 4;
    };
    volumeSize = lib.mkOption {
      type = lib.types.int;
      default = 32768;
      description = "The per-session overlay volume, MiB (sparse).";
    };
    proxyPort = lib.mkOption {
      type = lib.types.port;
      default = 3128;
    };
    allowlist = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      description = "POSIX extended regular expressions over host names; everything else is refused.";
      default = [
        "^github\\.com$"
        "^api\\.github\\.com$"
        "^codeload\\.github\\.com$"
        "^(.+\\.)?githubusercontent\\.com$"
        "^cache\\.nixos\\.org$"
        "^nix-community\\.cachix\\.org$"
        # The flake registry (`nixpkgs#…` refs).
        "^channels\\.nixos\\.org$"
        "^api\\.anthropic\\.com$"
        "^statsig\\.anthropic\\.com$"
        "^console\\.anthropic\\.com$"
        "^claude\\.ai$"
        # Claude Code's own service checks at start-up (it quits when they fail).
        "^platform\\.claude\\.com$"
        "^crates\\.io$"
        "^(index|static)\\.crates\\.io$"
        "^registry\\.npmjs\\.org$"
        "^pypi\\.org$"
        "^files\\.pythonhosted\\.org$"
      ];
    };
    resolvers = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      description = "Public resolvers the proxies use (Quad9). Never the LAN's or MagicDNS.";
      default = ["9.9.9.9" "149.112.112.112"];
    };
    guestPackages = lib.mkOption {
      type = lib.types.listOf lib.types.package;
      default = with pkgs; [git gh curl jq ripgrep fd claude-code nix-output-monitor];
      description = "What the guest's agent has on PATH.";
    };
    gateway = {
      enable = lib.mkEnableOption "the host-side LLM gateway per slot (vgateway, #402)";
      package = lib.mkOption {
        type = lib.types.package;
        inherit (inputs.id_vgateway.packages.${pkgs.stdenv.hostPlatform.system}) default;
        defaultText = lib.literalExpression "inputs.id_vgateway.packages.\${system}.default";
      };
      port = lib.mkOption {
        type = lib.types.port;
        default = 3129;
      };
      credentialFile = lib.mkOption {
        type = lib.types.str;
        example = lib.literalExpression "config.sops.secrets.anthropic-oauth-token.path";
        description = ''
          The operator's Claude credential. Without `credentialUser`: a `claude setup-token`
          token in a file only root reads, which systemd hands to each gateway with
          LoadCredential. With `credentialUser`: that user's Claude Code login file, which the
          gateway reads for every request (so account switches apply at once) and never
          refreshes; the user's own `claude` keeps it fresh.
        '';
      };
      credentialUser = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        example = "alice";
        description = ''
          Run the gateways as this user, the owner of `credentialFile` (their Claude Code
          login), instead of the vgateway system user. Their home is hidden from the unit but
          for the login file's directory, read-only. The user must be in agent-vm (as the
          operator who runs vagent is) to read the slot's session token.
        '';
      };
      upstream = lib.mkOption {
        type = lib.types.str;
        default = "https://api.anthropic.com";
      };
      budgetRequests = lib.mkOption {
        type = lib.types.int;
        default = 4000;
        description = "Model requests per session before the gateway refuses (429).";
      };
      budgetOutputTokens = lib.mkOption {
        type = lib.types.int;
        default = 4000000;
        description = "Output tokens per session before the gateway refuses (429).";
      };
    };
    guestModules = lib.mkOption {
      type = lib.types.listOf lib.types.deferredModule;
      default = [];
      description = "Extra NixOS modules for every guest.";
    };
    guest = lib.mkOption {
      type = lib.types.raw;
      readOnly = true;
      default = guest;
      description = "The evaluated guest system every slot runs (for tests and measurements).";
    };
  };

  config = {
    assertions = [
      {
        assertion = !(gw.enable && byUser) || builtins.elem gw.credentialUser cfg.operators;
        message = "features.ai.agent-vm.gateway.credentialUser must be one of the operators (it reads the slots' session tokens through agent-vm).";
      }
    ];
    environment.systemPackages = [vagent];

    features.virtualisation.microvm-host = {
      operatorGroup = "agent-vm";
      inherit (cfg) operators;
      vms = lib.listToAttrs (map (n: let
        p = params n;
        st = stateOf n;
      in
        lib.nameValuePair p.name {
          runner = guest.config.microvm.declaredRunner;
          user = "agent-vm-${toString n}";
          inherit (p) uid;
          tap = {
            name = p.tap;
            address = "${p.hostIp}/24";
          };
          # Read by the guest's runner (`--net tap=$AGENT_TAP`, ./guest.nix).
          environment.AGENT_TAP = p.tap;
          shares = [
            {
              tag = "work";
              source = p.workDir;
              socket = "work.sock";
              inherit guestUid;
            }
          ];
          # A fresh session: empty /work and a new overlay volume; the slot's address and
          # proxy, and the launcher's inputs, copied in (those are absent when the slot is
          # started without vagent: it then boots with no session). `find -delete` never
          # follows the links a guest may have left.
          preStart = [
            "${pkgs.findutils}/bin/find ${p.workDir} -mindepth 1 -delete"
            "${pkgs.coreutils}/bin/rm -f ${st}/session.img"
            "${pkgs.coreutils}/bin/mkdir -p ${p.workDir}/.session ${p.workDir}/home"
            "${pkgs.coreutils}/bin/cp ${netEnvOf n} ${p.workDir}/.session/net.env"
            # Every input but the gateway's copy of the bearer (the guest has it in session.env).
            "-${copyInputs} ${st}/session ${p.workDir}/.session"
          ];
          memoryMax = "${toString (cfg.memory + 1024)}M";
          cpuQuota = "${toString (cfg.vcpu * 100)}%";
        })
      slotNumbers);
    };

    systemd.tmpfiles.rules = lib.concatMap (n:
      ["d ${stateOf n}/session 2770 agent-vm-${toString n} agent-vm - -"]
      ++ lib.optionals (gw.enable && !byUser) [
        "a+ ${stateOf n} - - - - group:vgateway:--x"
        # The default entry makes every file vagent writes there readable to the gateway.
        "a+ ${stateOf n}/session - - - - group:vgateway:r-x,default:group:vgateway:r--"
      ])
    slotNumbers;

    # Only the slot's own proxy (and gateway), only from its own tap.
    networking.firewall.interfaces = lib.listToAttrs (map (n: lib.nameValuePair (params n).tap {allowedTCPPorts = [cfg.proxyPort] ++ lib.optional gw.enable gw.port;}) slotNumbers);

    # Not in agent-vm (that group may start and stop slots): it reads session/llm.token through
    # ACLs on the slot's state and session directories only (see tmpfiles below).
    users.users.vgateway = lib.mkIf (gw.enable && !byUser) {
      isSystemUser = true;
      group = "vgateway";
    };
    users.groups.vgateway = lib.mkIf (gw.enable && !byUser) {};
    # No forwarding to or from any slot, whatever else the host routes.
    networking.firewall.extraCommands = lib.mkIf (!config.networking.nftables.enable) ''
      iptables -w -I FORWARD -i agvm+ -j DROP
      iptables -w -I FORWARD -o agvm+ -j DROP
    '';
    networking.nftables.tables.agent-vm = lib.mkIf config.networking.nftables.enable {
      family = "inet";
      content = ''
        chain forward {
          type filter hook forward priority -10; policy accept;
          iifname "agvm*" drop
          oifname "agvm*" drop
        }
      '';
    };

    systemd.services = lib.mkMerge [
      (lib.mkIf gw.enable (lib.listToAttrs (map (n: let
        p = params n;
        unit = "microvm-${p.name}";
      in
        lib.nameValuePair "agent-vm-gateway-${toString n}" {
          description = "agent slot ${toString n}: LLM gateway (vgateway)";
          bindsTo = ["${unit}-tap.service"];
          after = ["${unit}-tap.service"];
          requiredBy = ["${unit}.service"];
          before = ["${unit}.service"];
          partOf = ["${unit}.service"];
          serviceConfig = {
            ExecStart = lib.escapeShellArgs [
              "${gw.package}/bin/vgateway"
              "serve"
              "--listen"
              "${p.hostIp}:${toString gw.port}"
              "--slot"
              (toString n)
              "--session-token-file"
              "${stateOf n}/session/llm.token"
              "--credential-file"
              (
                if byUser
                then gw.credentialFile
                else "%d/anthropic-oauth-token"
              )
              "--upstream"
              gw.upstream
              "--audit-log"
              "/var/log/vgateway/agent-${toString n}.jsonl"
              "--budget-requests"
              (toString gw.budgetRequests)
              "--budget-output-tokens"
              (toString gw.budgetOutputTokens)
            ];
            # With credentialUser: that user (systemd adds their groups, agent-vm among them),
            # the home hidden but for the login's directory. Otherwise the vgateway user and a
            # root-only token handed over by LoadCredential.
            User =
              if byUser
              then gw.credentialUser
              else "vgateway";
            Group = lib.mkIf (!byUser) "vgateway";
            LoadCredential = lib.mkIf (!byUser) ["anthropic-oauth-token:${gw.credentialFile}"];
            LogsDirectory = "vgateway";
            LogsDirectoryMode = "0750";
            ReadOnlyPaths = ["${stateOf n}/session"];
            NoNewPrivileges = true;
            ProtectSystem = "strict";
            ProtectHome =
              if byUser
              then "tmpfs"
              else true;
            PrivateTmp = true;
            PrivateDevices = true;
            ProtectKernelTunables = true;
            ProtectKernelModules = true;
            ProtectControlGroups = true;
            RestrictNamespaces = true;
            LockPersonality = true;
            CapabilityBoundingSet = "";
            RestrictAddressFamilies = ["AF_INET" "AF_INET6" "AF_UNIX"];
            SystemCallFilter = ["@system-service"];
            # Like the proxy: the guest may call it, it may call public addresses only.
            IPAddressAllow = ["${p.guestIp}/32" "${p.hostIp}/32"] ++ cfg.resolvers;
            IPAddressDeny = denied;
            # The login's directory, not the file: Claude Code may replace the file on refresh,
            # which a bind of the file itself would not follow. Optional ("-", #1029): on a host
            # where the operator has never logged in the directory is missing; the gateway (and
            # so the slot) still starts and answers 5xx until the login appears, since vgateway
            # reads the file per request.
            BindReadOnlyPaths =
              ["${resolvConf}:/etc/resolv.conf" "${hostsFile}:/etc/hosts" "${nsswitch}:/etc/nsswitch.conf"]
              ++ lib.optional byUser "-${builtins.dirOf gw.credentialFile}";
            InaccessiblePaths = ["-/run/nscd" "-/var/run/nscd"];
            MemoryMax = "256M";
            TasksMax = 256;
            Restart = "on-failure";
          };
        })
      slotNumbers)))
      (lib.listToAttrs (map (n: let
        p = params n;
        unit = "microvm-${p.name}";
      in
        lib.nameValuePair "agent-vm-proxy-${toString n}" {
          description = "agent slot ${toString n}: egress proxy (allowlist)";
          bindsTo = ["${unit}-tap.service"];
          after = ["${unit}-tap.service"];
          requiredBy = ["${unit}.service"];
          before = ["${unit}.service"];
          partOf = ["${unit}.service"];
          serviceConfig = {
            ExecStart = "${pkgs.tinyproxy}/bin/tinyproxy -d -c ${proxyConf n}";
            DynamicUser = true;
            NoNewPrivileges = true;
            ProtectSystem = "strict";
            ProtectHome = true;
            PrivateTmp = true;
            PrivateDevices = true;
            ProtectKernelTunables = true;
            ProtectKernelModules = true;
            ProtectControlGroups = true;
            RestrictNamespaces = true;
            LockPersonality = true;
            CapabilityBoundingSet = "";
            RestrictAddressFamilies = ["AF_INET" "AF_INET6" "AF_UNIX"];
            SystemCallFilter = ["@system-service"];
            # The guest's own address may talk to it; the public resolvers may answer it; no
            # other private address is reachable, whatever a name resolves to.
            IPAddressAllow = ["${p.guestIp}/32" "${p.hostIp}/32"] ++ cfg.resolvers;
            IPAddressDeny = denied;
            BindReadOnlyPaths = ["${resolvConf}:/etc/resolv.conf" "${hostsFile}:/etc/hosts" "${nsswitch}:/etc/nsswitch.conf"];
            InaccessiblePaths = ["-/run/nscd" "-/var/run/nscd"];
            MemoryMax = "64M";
            TasksMax = 128;
            Restart = "on-failure";
          };
        })
      slotNumbers))
    ];
  };
}
