# tailscale-guest: a second tailscaled, logged in to someone else's tailnet, in userspace
# mode. Beside the home daemon (features/security/tailscale), never instead of it.
#
# Why: an outside organisation requires the operator to join THEIR tailnet to ssh into
# their servers. A Tailscale client is in one tailnet at a time, and `tailscale switch`
# would take this host off the home tailnet, which deploys, remote builds, scrapes and NFS
# run over. So the guest tailnet gets its own daemon with `--tun=userspace-networking`: no
# interface, no routes, no DNS change, no netfilter rule. Both tailnets use 100.64.0.0/10
# and 100.100.100.100, and they cannot collide, because the guest one exists only inside
# this process. Nothing reaches it unless it is sent there on purpose:
#
#   tailscale-guest <args>       the tailscale CLI on the guest daemon's socket
#   tailscale-guest-nc %h %p     an ssh ProxyCommand (asserts the state below, then `nc`)
#   tailscale-guest-enforce      asserts the state below, and fails if it does not hold
#
# `tailscale` and `vtailnet` keep the default socket: the home daemon.
#
# INBOUND IS CLOSED, THREE TIMES. A userspace tailscaled hands every tailnet connection
# to its own address, TCP and UDP, to the same port on the host's 127.0.0.1
# (wgengine/netstack: acceptTCP, forwardUDP; read at v1.104.6, the packaged version, and
# shown by the control step of ./test.nix). Tailscale's userspace-networking page does not
# mention it and no flag turns it off. This host has loopback-only services that count on
# not being reachable (features/ai/paseo, features/ai/cloudcli), so:
#   1. The kernel refuses it: IPAddressDeny on the unit's cgroup covers 127.0.0.0/8 and
#      ::1. The daemon can neither open nor receive anything on loopback, whatever its
#      preferences say, before login and after. Its local API is a unix socket and is not
#      affected. The same list denies it the home tailnet's range as the host sees it
#      (100.64.0.0/10, fd7a:115c:a1e0::/48), except the MagicDNS resolver, so the two
#      tailnets do not meet on the host either.
#      It follows that the host's resolver must not be on loopback (an assertion refuses
#      systemd-resolved's stub); drakkar's is the home tailnet's 100.100.100.100.
#   2. A system policy pins it: `--syspolicy-file` (a store path) says incoming connections
#      never, and never the tailnet's DNS, its subnet routes, or being an exit node.
#      tailscaled re-applies the policy on every preference write, so `tailscale-guest set
#      --shields-up=false` and the first `tailscale-guest up` (which otherwise REPLACES the
#      preferences with its flags' defaults: shields down, DNS accepted) leave them as they
#      are. The flag also keeps this daemon off /etc/tailscale/syspolicy.json, the default
#      path, which would be the home daemon's.
#   3. The rest is asserted: `tailscale-guest-enforce` sets shields-up, no Tailscale SSH
#      server, no accepted routes or DNS, no exit node, nothing advertised, no web client
#      and the operator, reads the preferences back, and checks the policy is loaded (a
#      policy file with a key a later tailscaled does not know is ignored whole, with a log
#      line). It runs as ExecStartPost (if it fails the daemon is stopped), every five
#      minutes from a timer, and before every connection `tailscale-guest-nc` makes.
#      `tailscale set` works before the first login, held in memory, which is why it is run
#      at every start.
# With shields up tailscaled still lets its own peer API through (file sharing and the
# like, authorised per peer inside the daemon); see "The listeners".
#
# Sandbox: the static system user `tailscale-guest`, no capabilities, no devices (so no
# /dev/net/tun: userspace mode is not a preference here), ProtectSystem=strict, and the
# usual restrictions. Relaxed, and why:
#   - not a DynamicUser: the peer API's port is not fixed, so the exposure allowlist has
#     to name the socket's owner, and vposture reads owners from /etc/passwd;
#   - no PrivateNetwork: it is a network daemon;
#   - AF_NETLINK allowed: tailscaled watches links and routes to notice a network change;
#   - no PrivateUsers: the local API authorises by the caller's uid (SO_PEERCRED), and in
#     a user namespace every caller is `nobody`, so the operator would be read-only.
# The socket directory is the daemon's (0750, a group without members) with an ACL for
# the operator. tailscaled makes its socket
# world-connectable and lets ANY local user who reaches it read the status and dial into
# the tailnet (`nc` needs no write permission), so the directory is the access control.
#
# The listeners, all in common/fleet.nix's exposure allowlist for drakkar (with the
# momentary UDP sockets its STUN and port-mapping probes go out from), none with a
# firewall port:
#   - UDP `port` (41642) on every address: WireGuard. Connections are made outbound (or
#     through DERP) and the firewall lets the answers in.
#   - TCP on a port derived from its tailnet address (32768 and up), one per address
#     family: the peer API. Even in userspace mode tailscaled opens it in the kernel, on
#     0.0.0.0 bound to the device `lo` (ipn/ipnlocal/peerapi_linux.go), so only the host
#     itself reaches it, and layer 1 drops what arrives from 127.0.0.0/8.
#
# No credential is in the store or the repo: the first login is interactive, by the
# operator (docs/runbooks/tailscale-guest.md). TS_USE_TPM=false as in
# features/security/tailscale/default.nix; 1.104.6 no longer reads that variable (state
# sealing is `--encrypt-state`, off unless asked for), so the flag says it too, and the
# sandbox has no /dev/tpm0.
#
# Rollback: disable the feature (`features.security.tailscale-guest.enable = lib.mkForce
# false;`). The units and the three commands go. Left on disk: /var/lib/tailscale-guest
# (the node key and preferences; with it a re-enable is logged in again) and the
# `tailscale-guest` account. Delete the directory as root to forget the node, and remove
# the node in the guest tailnet's admin console. The operator's own ~/.ssh/config Host
# block is theirs to remove.
{
  config,
  lib,
  pkgs,
  settings,
  ...
}: let
  inherit (lib) mkOption types;
  cfg = config.features.security.tailscale-guest;
  pkg = config.services.tailscale.package;

  name = "tailscale-guest";
  stateDir = "/var/lib/${name}";
  runDir = "/run/${name}";
  socket = "${runDir}/tailscaled.sock";
  cli = "${pkg}/bin/tailscale --socket=${socket}";

  # Layer 2. Only keys tailscaled 1.104.6 defines (util/syspolicy/pkey): an unknown key
  # makes it ignore the file, which tailscale-guest-enforce would report.
  policy = pkgs.writeText "tailscale-guest-syspolicy.json" (builtins.toJSON {
    AllowIncomingConnections = "never";
    UseTailscaleDNSSettings = "never";
    UseTailscaleSubnets = "never";
    AdvertiseExitNode = "never";
  });

  tailscale-guest = pkgs.writeShellScriptBin "tailscale-guest" ''
    exec ${cli} "$@"
  '';

  # Layer 3: sets the preferences, reads them back, and checks the policy is loaded. `set`
  # is idempotent and takes only what it is given. The operator is named only by root or
  # the daemon's own user: it is not the operator's to change.
  enforce = pkgs.writeShellScriptBin "tailscale-guest-enforce" ''
    set -u
    operator=()
    case "$(${pkgs.coreutils}/bin/id -un)" in
      root | ${name}) operator=(--operator=${lib.escapeShellArg cfg.operator}) ;;
    esac
    # The local API answers once the backend is up, a moment after the daemon is ready.
    n=0
    until out=$(${cli} set \
      --shields-up=true \
      --ssh=false \
      --accept-routes=false \
      --accept-dns=false \
      --exit-node= \
      --exit-node-allow-lan-access=false \
      --advertise-routes= \
      --advertise-exit-node=false \
      --advertise-connector=false \
      --webclient=false \
      "''${operator[@]}" 2>&1); do
      n=$((n + 1))
      # Not the caller's socket (the directory's ACL): waiting will not change that.
      case "$out" in *"permission denied"* | *"ccess denied"*) n=20 ;; esac
      if [ "$n" -ge 20 ]; then
        echo "tailscale-guest-enforce: cannot set the preferences: $out" >&2
        exit 1
      fi
      ${pkgs.coreutils}/bin/sleep 0.5
    done
    if ! prefs=$(${cli} debug prefs); then
      echo "tailscale-guest-enforce: cannot read the preferences back" >&2
      exit 1
    fi
    if ! printf '%s' "$prefs" | ${pkgs.jq}/bin/jq -e '
      .ShieldsUp == true
      and .RunSSH == false
      and .RouteAll == false
      and .CorpDNS == false
      and (.ExitNodeID // "") == ""
      and ((.ExitNodeIP // "") | tostring | . == "" or . == "invalid IP")
      and ((.AdvertiseRoutes // []) | length) == 0
      and (.RunWebClient // false) == false
      and ((.AppConnector.Advertise // false) == false)
    ' > /dev/null; then
      echo "tailscale-guest-enforce: the guest daemon's preferences are not the enforced ones:" >&2
      printf '%s\n' "$prefs" >&2
      exit 1
    fi
    if ! loaded=$(${cli} syspolicy list 2>&1) || ! printf '%s' "$loaded" | ${pkgs.gnugrep}/bin/grep -q AllowIncomingConnections; then
      echo "tailscale-guest-enforce: the system policy (${policy}) is not loaded:" >&2
      printf '%s\n' "$loaded" >&2
      exit 1
    fi
  '';

  # ssh's ProxyCommand. Nothing goes out through a daemon whose state cannot be asserted.
  nc = pkgs.writeShellScriptBin "tailscale-guest-nc" ''
    if [ "$#" -ne 2 ]; then
      echo "usage: tailscale-guest-nc <host> <port>   (ssh: ProxyCommand tailscale-guest-nc %h %p)" >&2
      exit 64
    fi
    ${enforce}/bin/tailscale-guest-enforce || exit 1
    exec ${cli} nc "$1" "$2"
  '';

  hardening = {
    User = name;
    Group = name;
    UMask = "0077";
    ProtectSystem = "strict";
    ProtectHome = true;
    PrivateTmp = true;
    PrivateDevices = true;
    DevicePolicy = "closed";
    ProtectProc = "invisible";
    ProtectKernelTunables = true;
    ProtectKernelModules = true;
    ProtectKernelLogs = true;
    ProtectControlGroups = true;
    ProtectClock = true;
    ProtectHostname = true;
    NoNewPrivileges = true;
    CapabilityBoundingSet = [""];
    AmbientCapabilities = [""];
    RestrictNamespaces = true;
    RestrictRealtime = true;
    RestrictSUIDSGID = true;
    RemoveIPC = true;
    LockPersonality = true;
    MemoryDenyWriteExecute = true;
    SystemCallArchitectures = "native";
    SystemCallFilter = ["@system-service" "~@privileged"];
    SystemCallErrorNumber = "EPERM";
    # tailscaled probes the host's DNS manager over D-Bus at start; it manages none here.
    InaccessiblePaths = ["-/run/dbus"];
  };
in {
  options.features.security.tailscale-guest = {
    port = mkOption {
      type = types.port;
      default = 41642;
      description = ''
        The guest daemon's WireGuard UDP port. Fixed, so common/fleet.nix's exposure
        allowlist can name it; not 41641, which is the home daemon's.
      '';
    };
    operator = mkOption {
      type = types.str;
      default = settings.username;
      defaultText = "settings.username";
      description = "The one account that may use the guest daemon, without sudo (tailscale's --operator, and the socket directory's ACL).";
    };
    sshHosts = mkOption {
      type = types.listOf types.str;
      default = [];
      example = ["*.example-tailnet.ts.net"];
      description = ''
        ssh host patterns reached through the guest tailnet: a system-wide
        `Host … / ProxyCommand tailscale-guest-nc %h %p` block (/etc/ssh/ssh_config).
        Empty (the default): no block, and the operator writes their own in ~/.ssh/config.
        No default, because the guest tailnet's name is not ours to know.
      '';
    };
  };

  config = {
    assertions = [
      {
        assertion = cfg.port != config.services.tailscale.port;
        message = "features.security.tailscale-guest.port must differ from services.tailscale.port (${toString config.services.tailscale.port}), the home daemon's.";
      }
      {
        assertion = !config.services.resolved.enable;
        message = "features.security.tailscale-guest denies its daemon the loopback addresses (IPAddressDeny=localhost), so it cannot use systemd-resolved's stub on 127.0.0.53. Point the host at a resolver that is not on loopback.";
      }
    ];

    environment.systemPackages = [tailscale-guest nc enforce];

    programs.ssh.extraConfig = lib.mkIf (cfg.sshHosts != []) ''
      Host ${lib.concatStringsSep " " cfg.sshHosts}
        ProxyCommand ${nc}/bin/tailscale-guest-nc %h %p
    '';

    users.users.${name} = {
      isSystemUser = true;
      group = name;
      description = "tailscaled for the guest tailnet";
    };
    users.groups.${name} = {};

    systemd.services.tailscale-guest = {
      description = "tailscaled for the guest tailnet (userspace networking, shields up)";
      wantedBy = ["multi-user.target"];
      wants = ["network-online.target"];
      # After the home daemon where there is one: on drakkar it is the resolver.
      after = ["network-online.target" "tailscaled.service"];
      environment.TS_USE_TPM = "false";
      serviceConfig =
        hardening
        // {
          Type = "notify";
          # The operator, and nobody else, reaches the socket (see the header).
          ExecStartPre = "${pkgs.acl}/bin/setfacl -m u:${cfg.operator}:r-x ${runDir}";
          # Plain words (store paths, fixed names, a port): nothing here needs quoting.
          ExecStart = lib.concatStringsSep " " [
            "${pkg}/bin/tailscaled"
            "--tun=userspace-networking"
            "--statedir=${stateDir}"
            "--socket=${socket}"
            "--port=${toString cfg.port}"
            "--syspolicy-file=${policy}"
            "--encrypt-state=false"
          ];
          # Fails the unit, and so stops the daemon, when the state does not hold.
          ExecStartPost = "${enforce}/bin/tailscale-guest-enforce";
          Restart = "on-failure";
          RestartSec = "10s";
          StateDirectory = name;
          StateDirectoryMode = "0700";
          RuntimeDirectory = name;
          # 0750, not 0700: with the ACL the directory's group bits are the ACL mask, and
          # systemd, which sets this mode again before every Exec line, would otherwise
          # clear the mask and with it the operator's entry. The group has no members.
          RuntimeDirectoryMode = "0750";
          # Layer 1 (see the header): nothing to or from loopback, in the kernel; nor the
          # home tailnet, but for its resolver.
          IPAddressDeny = ["localhost" "100.64.0.0/10" "fd7a:115c:a1e0::/48"];
          IPAddressAllow = ["100.100.100.100" "fd7a:115c:a1e0::53"];
          RestrictAddressFamilies = ["AF_UNIX" "AF_INET" "AF_INET6" "AF_NETLINK"];
        };
    };

    # The same assertion on a timer, as the daemon's user (which the local API treats as
    # its own, so it may also name the operator).
    systemd.services.tailscale-guest-enforce = {
      description = "Assert the guest tailscaled's state (shields up, nothing accepted or advertised)";
      requisite = ["tailscale-guest.service"];
      after = ["tailscale-guest.service"];
      serviceConfig =
        hardening
        // {
          Type = "oneshot";
          ExecStart = "${enforce}/bin/tailscale-guest-enforce";
          PrivateNetwork = true;
          RestrictAddressFamilies = ["AF_UNIX"];
        };
    };
    systemd.timers.tailscale-guest-enforce = {
      description = "Assert the guest tailscaled's state every five minutes";
      wantedBy = ["timers.target"];
      timerConfig = {
        OnActiveSec = "1min";
        OnUnitActiveSec = "5min";
      };
    };
  };
}
