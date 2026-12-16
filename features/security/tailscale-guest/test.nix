# tailscale-guest beside the home tailscaled, against a real control server (headscale),
# switched into and out of a running system.
#
#   nix build .#checks.x86_64-linux.tailscale-guest-vm
#
# Three machines: `headscale` (the control server, two users: home and guest), `peer` (a
# server in the guest user's tailnet, running sshd) and `machine` (drakkar's part: the stock
# services.tailscale logged in as the home user, and this feature as a specialisation).
# The guest login uses a pre-auth key because a test has no browser; the feature itself
# takes none.
#
# Covered:
#   1. a live switch in starts the guest daemon and restarts nothing of the home one;
#   2. before any login it is shielded, its operator is set, and the operator (not root)
#      reads it; another user cannot reach the socket; the daemon runs as its own user
#      with the flags the feature states;
#   3. the operator's plain `tailscale-guest up`, which resets preferences to its flags'
#      defaults, leaves the shields up and the tailnet's DNS unaccepted (the policy);
#   4. its sockets on the host are its WireGuard UDP port and the peer API, TCP bound to
#      the device lo;
#   5. inbound: a loopback-only service on `machine` is not reachable from `peer` as
#      shipped; the operator cannot lower the shields; without the policy and with shields
#      down it is still not reachable (the kernel layer alone); without the kernel layer
#      and with shields up neither (the preference alone). CONTROL: with neither it IS
#      reachable, which is the behaviour the feature exists to close;
#   6. outbound: the operator reaches peer's sshd through `tailscale-guest-nc` and through
#      the system-wide ProxyCommand block, from the guest address; another user cannot,
#      with the helper or with the plain CLI on the guest socket;
#   7. a drifted preference is put back by the timer's service, and by the operator;
#   8. the home daemon keeps its invocation, address, interface, routes, resolver and
#      netfilter rules; plain `tailscale` still answers for it;
#   9. a live switch out removes the unit and the commands, and leaves the state directory.
{pkgs}: let
  inherit (pkgs) lib;
  tls-cert = pkgs.runCommand "tailscale-guest-test-cert" {buildInputs = [pkgs.openssl];} ''
    openssl req \
      -x509 -newkey rsa:4096 -sha256 -days 365 \
      -nodes -out cert.pem -keyout key.pem \
      -subj '/CN=headscale' -addext "subjectAltName=DNS:headscale"
    mkdir -p $out
    cp key.pem cert.pem $out
  '';
  headscalePort = 8080;
  stunPort = 3478;
  canary = 8765;
in
  pkgs.testers.runNixOSTest {
    name = "tailscale-guest-vm";

    node.specialArgs.settings = {
      username = "alice";
      hostname = "machine";
    };

    nodes.headscale = {
      services.headscale = {
        enable = true;
        port = headscalePort;
        settings = {
          server_url = "https://headscale";
          ip_prefixes = ["100.64.0.0/10"];
          derp = {
            server = {
              enabled = true;
              region_id = 999;
              stun_listen_addr = "0.0.0.0:${toString stunPort}";
            };
            urls = [];
          };
          dns = {
            base_domain = "tailnet";
            override_local_dns = false;
          };
        };
      };
      services.nginx = {
        enable = true;
        virtualHosts.headscale = {
          addSSL = true;
          sslCertificate = "${tls-cert}/cert.pem";
          sslCertificateKey = "${tls-cert}/key.pem";
          locations."/" = {
            proxyPass = "http://127.0.0.1:${toString headscalePort}";
            proxyWebsockets = true;
          };
        };
      };
      networking.firewall = {
        allowedTCPPorts = [80 443];
        allowedUDPPorts = [stunPort];
      };
      environment.systemPackages = [pkgs.headscale];
    };

    nodes.peer = {
      services.tailscale.enable = true;
      security.pki.certificateFiles = ["${tls-cert}/cert.pem"];
      services.openssh.enable = true;
      networking.firewall.trustedInterfaces = ["tailscale0"];
      environment.systemPackages = [pkgs.curl];
    };

    nodes.machine = {...}: {
      # The home daemon as the fleet runs it (features/fleet/remote-access.nix forces it on).
      imports = [../tailscale/default.nix];
      services.tailscale.enable = lib.mkForce true;
      security.pki.certificateFiles = ["${tls-cert}/cert.pem"];
      users.users.alice = {
        isNormalUser = true;
        uid = 1000;
      };
      users.users.bob = {
        isNormalUser = true;
        uid = 1001;
      };
      environment.systemPackages = [pkgs.jq pkgs.python3 pkgs.iproute2];
      specialisation.guest.configuration = {
        imports = [./default.nix];
        features.security.tailscale-guest.sshHosts = ["100.64.*"];
      };
    };

    testScript = {nodes, ...}: let
      base = nodes.machine.system.build.toplevel;
      shipped = nodes.machine.specialisation.guest.configuration.systemd.services.tailscale-guest.serviceConfig.ExecStart;
      # The daemon as shipped, minus the system policy: for the steps that take one layer away.
      noPolicy = lib.concatMapStringsSep " " (a:
        if lib.hasPrefix "--syspolicy-file=" a
        then "--syspolicy-file="
        else a) (lib.splitString " " shipped);
    in ''
      import json

      UNIT = "tailscale-guest.service"
      CANARY = ${toString canary}

      def home_invocation():
          return machine.succeed("systemctl show -p InvocationID --value tailscaled.service").strip()

      def home_view():
          # What the home tailnet looks like from the host: address, interfaces, routes,
          # routing rules, resolver and netfilter rules (packet counters stripped). Not the
          # home daemon's per-peer routes (table 52): here both tailnets are users of ONE
          # headscale, so the home daemon sees the guest node arrive as a peer, which a
          # real second tailnet never shows it.
          return machine.succeed(
              "tailscale ip -4; ip -o link show | cut -d: -f2; ip route show table all | grep -v 'dev tailscale0 table 52' | sed 's/expires [0-9]*sec//' | sort; ip rule show; "
              "cat /etc/resolv.conf; iptables-save | grep -v '^#' | sed 's/\\[[0-9]*:[0-9]*\\]//'; "
              "ip6tables-save | grep -v '^#' | sed 's/\\[[0-9]*:[0-9]*\\]//'"
          )

      def prefs():
          return json.loads(machine.succeed("tailscale-guest debug prefs"))

      def reachable():
          return peer.execute(f"curl -sf -m 5 http://{guest_ip}:{CANARY}/ > /dev/null")[0] == 0

      start_all()
      headscale.wait_for_unit("headscale")
      headscale.wait_for_open_port(443)
      headscale.succeed("headscale users create home")
      headscale.succeed("headscale users create guest")
      home_key = headscale.succeed("headscale preauthkeys -u 1 create --reusable").strip().splitlines()[-1]
      guest_key = headscale.succeed("headscale preauthkeys -u 2 create --reusable").strip().splitlines()[-1]

      machine.wait_for_unit("tailscaled.service")
      peer.wait_for_unit("tailscaled.service")
      peer.wait_for_unit("sshd.service")
      machine.succeed(f"tailscale up --login-server https://headscale --auth-key {home_key}")
      peer.succeed(f"tailscale up --login-server https://headscale --auth-key {guest_key}")
      home_ip = machine.succeed("tailscale ip -4").strip()
      peer_ip = peer.succeed("tailscale ip -4").strip()
      machine.wait_until_succeeds(f"tailscale ping -c 1 {peer_ip}")

      # A loopback-only service, the kind the feature must keep unreachable.
      machine.succeed(f"systemd-run --unit canary python3 -m http.server --bind 127.0.0.1 {CANARY}")
      machine.wait_for_open_port(CANARY, "127.0.0.1")
      machine.succeed(f"curl -sf http://127.0.0.1:{CANARY}/ > /dev/null")

      with subtest("without the feature there is no guest daemon"):
          machine.fail(f"systemctl is-active {UNIT}")
          machine.fail("command -v tailscale-guest")

      invocation = home_invocation()
      before = home_view()

      with subtest("a live switch in starts the guest daemon and leaves the home one alone"):
          machine.succeed("${base}/specialisation/guest/bin/switch-to-configuration test")
          machine.wait_for_unit(UNIT)
          t.assertEqual(home_invocation(), invocation)

      with subtest("before any login: shielded, operator set, own user, the stated flags"):
          p = prefs()
          t.assertEqual([p["ShieldsUp"], p["RunSSH"], p["RouteAll"], p["CorpDNS"], p["OperatorUser"]], [True, False, False, False, "alice"])
          t.assertEqual(json.loads(machine.succeed("su - alice -c 'tailscale-guest debug prefs'"))["ShieldsUp"], True)
          pid = machine.succeed(f"systemctl show -p MainPID --value {UNIT}").strip()
          t.assertEqual(machine.succeed(f"ps -o user= -p {pid}").strip(), "tailscale-guest")
          args = machine.succeed(f"tr '\\0' ' ' < /proc/{pid}/cmdline")
          for flag in ["--tun=userspace-networking", "--statedir=/var/lib/tailscale-guest", "--socket=/run/tailscale-guest/tailscaled.sock", "--port=41642", "--syspolicy-file=/nix/store/", "--encrypt-state=false"]:
              t.assertIn(flag, args)
          t.assertIn("TS_USE_TPM=false", machine.succeed(f"tr '\\0' '\\n' < /proc/{pid}/environ"))
          print(machine.succeed("tailscale-guest syspolicy list"))
          # The state is the daemon's alone; the home daemon's is elsewhere.
          machine.succeed("test -d /var/lib/tailscale-guest")
          machine.fail("su - alice -c 'ls /var/lib/tailscale-guest'")
          # The socket is the operator's and nobody else's: not even the status.
          machine.fail("su - bob -c 'tailscale-guest debug prefs'")
          machine.fail("su - bob -c 'ls /run/tailscale-guest'")

      with subtest("the operator logs in with a plain up; the policy holds through its reset"):
          machine.succeed(f"su - alice -c 'tailscale-guest up --login-server https://headscale --auth-key {guest_key} --timeout 60s' 2>&1")
          p = prefs()
          print("prefs after up:", p)
          t.assertEqual([p["ShieldsUp"], p["RouteAll"], p["CorpDNS"]], [True, False, False])
          machine.succeed("test -e /var/lib/tailscale-guest/tailscaled.state")
          machine.succeed("su - alice -c tailscale-guest-enforce")
          machine.wait_until_succeeds("su - alice -c 'tailscale-guest status' > /dev/null", timeout=60)
          guest_ip = machine.succeed("su - alice -c 'tailscale-guest ip -4'").strip()
          t.assertNotEqual(guest_ip, home_ip)
          p = prefs()
          t.assertEqual([p["ShieldsUp"], p["RunSSH"], p["RouteAll"], p["CorpDNS"], p["OperatorUser"]], [True, False, False, False, "alice"])

      with subtest("its sockets on the host: the WireGuard UDP port, and the peer API bound to lo"):
          socks = machine.succeed(f"ss -H -lntup | grep 'pid={pid},' || true").strip().splitlines()
          print(socks)
          t.assertEqual(sorted(set(s.split()[0] for s in socks)), ["tcp", "udp"])
          t.assertTrue(any(s.split()[4].endswith(":41642") for s in socks))
          for s in socks:
              proto, local = s.split()[0], s.split()[4]
              if proto == "udp":
                  # Besides the fixed port, a STUN or port-mapping probe may be open for a moment.
                  t.assertTrue(local.endswith(":41642") or 32768 <= int(local.rsplit(":", 1)[1]) <= 60999, s)
              else:
                  t.assertIn("%lo:", local, s)
                  t.assertTrue(int(local.rsplit(":", 1)[1]) >= 32768, s)
          # As vposture reads it (/proc/net/tcp): owned by the user the allowlist names.
          uid = machine.succeed("id -u tailscale-guest").strip()
          machine.succeed(f"awk '$4 == \"0A\" && $8 == {uid}' /proc/net/tcp | grep -q .")
          t.assertEqual(machine.succeed("ip -o link show | grep -c tailscale").strip(), "1")

      with subtest("outbound: the operator reaches the guest tailnet, another user does not"):
          machine.wait_until_succeeds(f"su - alice -c 'tailscale-guest ping -c 1 {peer_ip}'", timeout=60)
          banner = machine.succeed(f"su - alice -c 'sleep 3 | tailscale-guest-nc {peer_ip} 22 | head -c 7'")
          t.assertEqual(banner, "SSH-2.0")
          # Through the system-wide Host block: the key exchange completes (the login is
          # refused, alice has no key there), and sshd saw the GUEST address.
          out = machine.execute(f"su - alice -c 'ssh -o BatchMode=yes -o StrictHostKeyChecking=no root@{peer_ip} true' 2>&1")[1]
          t.assertIn("Permission denied", out)
          peer.wait_until_succeeds(f"journalctl -u sshd --no-pager | grep -F '{guest_ip}'")
          peer.fail(f"journalctl -u sshd --no-pager | grep -F '{home_ip}'")
          for cmd in [f"sleep 1 | tailscale-guest-nc {peer_ip} 22", f"sleep 1 | tailscale --socket=/run/tailscale-guest/tailscaled.sock nc {peer_ip} 22", "tailscale-guest status", "tailscale-guest set --shields-up=false"]:
              machine.fail(f"su - bob -c '{cmd}'")

      def drop_in(text):
          machine.succeed(
              "mkdir -p /run/systemd/system/tailscale-guest.service.d && "
              f"printf '{text}' > /run/systemd/system/tailscale-guest.service.d/control.conf && "
              "systemctl daemon-reload && systemctl restart tailscale-guest.service"
          )
          machine.wait_for_unit(UNIT)
          print(machine.succeed(f"tr '\\0' ' ' < /proc/$(systemctl show -p MainPID --value {UNIT})/cmdline; tailscale-guest syspolicy list 2>&1 || true"))

      with subtest("inbound: closed as shipped, and the operator cannot lower the shields"):
          t.assertEqual(reachable(), False)
          machine.execute("su - alice -c 'tailscale-guest set --shields-up=false --accept-dns=true --accept-routes=true'")
          p = prefs()
          t.assertEqual([p["ShieldsUp"], p["CorpDNS"], p["RouteAll"]], [True, False, False])
          t.assertEqual(reachable(), False)

      machine.succeed("systemctl stop tailscale-guest-enforce.timer")

      with subtest("inbound: closed by the kernel layer alone (no policy, shields down)"):
          drop_in("[Service]\\nExecStart=\\nExecStart=${noPolicy}\\nExecStartPost=\\n")
          machine.succeed("su - alice -c 'tailscale-guest set --shields-up=false'")
          t.assertEqual(prefs()["ShieldsUp"], False)
          peer.wait_until_succeeds(f"tailscale ping -c 1 {guest_ip}", timeout=60)
          t.assertEqual(reachable(), False)

      with subtest("CONTROL: with no layer a peer reaches the host's loopback"):
          drop_in("[Service]\\nExecStart=\\nExecStart=${noPolicy}\\nExecStartPost=\\nIPAddressDeny=\\nIPAddressAllow=\\n")
          machine.succeed("su - alice -c 'tailscale-guest set --shields-up=false'")
          t.assertEqual(prefs()["ShieldsUp"], False)
          peer.wait_until_succeeds(f"curl -sf -m 5 http://{guest_ip}:{CANARY}/ > /dev/null", timeout=90)

      with subtest("inbound: closed by the preference alone (no kernel layer, no policy)"):
          machine.succeed("su - alice -c 'tailscale-guest set --shields-up=true'")
          t.assertEqual(prefs()["ShieldsUp"], True)
          t.assertEqual(reachable(), False)
          machine.succeed("su - alice -c 'tailscale-guest set --shields-up=false'")

      with subtest("the unit as shipped puts every layer back"):
          machine.succeed("rm -r /run/systemd/system/tailscale-guest.service.d && systemctl daemon-reload && systemctl restart tailscale-guest.service")
          machine.wait_for_unit(UNIT)
          t.assertEqual(prefs()["ShieldsUp"], True)
          t.assertIn("127.0.0.0/8", machine.succeed(f"systemctl show -p IPAddressDeny --value {UNIT}"))
          t.assertEqual(reachable(), False)

      with subtest("a drifted preference is put back by the timer's service"):
          machine.succeed("su - alice -c 'tailscale-guest set --advertise-routes=10.99.0.0/24 --webclient=true'")
          t.assertEqual(prefs()["RunWebClient"], True)
          machine.succeed("systemctl start tailscale-guest-enforce.service")
          p = prefs()
          t.assertEqual([p["ShieldsUp"], p["RunWebClient"], p.get("AdvertiseRoutes") or [], p["OperatorUser"]], [True, False, [], "alice"])
          machine.succeed("systemctl start tailscale-guest-enforce.timer")
          machine.succeed("systemctl is-active tailscale-guest-enforce.timer")

      with subtest("the home daemon is as it was, and plain tailscale is still its CLI"):
          t.assertEqual(home_invocation(), invocation)
          t.assertEqual(home_view(), before)
          t.assertEqual(machine.succeed("tailscale ip -4").strip(), home_ip)
          machine.succeed(f"tailscale ping -c 1 {peer_ip}")

      with subtest("a live switch out removes the unit and the commands, and leaves the state"):
          machine.succeed("${base}/bin/switch-to-configuration test")
          machine.fail(f"systemctl is-active {UNIT}")
          machine.fail("systemctl is-active tailscale-guest-enforce.timer")
          machine.fail("test -e /run/current-system/sw/bin/tailscale-guest")
          machine.fail("test -e /run/tailscale-guest")
          machine.succeed("test -e /var/lib/tailscale-guest/tailscaled.state")
          t.assertEqual(home_invocation(), invocation)
          t.assertEqual(home_view(), before)
    '';
  }
