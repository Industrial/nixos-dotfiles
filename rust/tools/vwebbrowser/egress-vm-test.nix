# Egress proof for vwebbrowser (#491): with the client's network cut down to
# the fixture server, a whole browsing session makes no connection the pages
# did not ask for.
#
#   nix build .#checks.x86_64-linux.vwebbrowser-egress-vm -L
#
# The nodes and fixtures are vm-test.nix's (vm-common.nix); only the client
# gains an nftables output chain:
# - DNS (port 53, also on loopback) is counted in `dns` and dropped. Names
#   resolve through networking.hosts only, so any query is one too many.
# - Loopback, and the server's address on ports 80 and 443, are accepted.
# - IPv6 neighbour discovery and MLD (the kernel's link upkeep, no program's
#   traffic) are accepted.
# - Everything else is logged ("vwb-egress: ") and counted in `dropped`.
#
# The scenario: start, idle 60 s, load pages (scripts, styles, a web font,
# video through GStreamer, a blocked tracker), open vwb: pages, download a
# file, pick an address-bar suggestion, close, relaunch into the restored
# session, close. Both counters must still be 0. The negative controls then
# show that the rules count: curl https://1.1.1.1 raises `dropped`, and a
# lookup of a name not in the hosts file raises `dns`.
#
# Separate from vm-test.nix so the firewall cannot change the other test.
# CI does not build VM tests on pull requests; run it by hand.
{pkgs}: let
  common = import ./vm-common.nix {inherit pkgs;};
  inherit (common) host launch;
in
  pkgs.testers.runNixOSTest {
    name = "vwebbrowser-egress";

    nodes.server = common.server;

    nodes.client = {nodes, ...}: {
      imports = [common.client];
      networking.nftables = {
        enable = true;
        tables.egress = {
          family = "inet";
          content = ''
            counter dropped {}
            counter dns {}

            chain output {
              type filter hook output priority filter; policy accept;
              meta l4proto { tcp, udp } th dport 53 counter name dns log prefix "vwb-egress dns: " drop
              oif lo accept
              ip daddr ${nodes.server.networking.primaryIPAddress} tcp dport { 80, 443 } accept
              icmpv6 type { nd-router-solicit, nd-neighbor-solicit, nd-neighbor-advert, mld2-listener-report } accept
              counter name dropped log prefix "vwb-egress: " drop
            }
          '';
        };
      };
    };

    testScript = ''
      ${common.prelude}
      import json

      def counter(name: str) -> int:
          out = client.succeed(f"nft -j list counter inet egress {name}")
          return next(o["counter"]["packets"] for o in json.loads(out)["nftables"] if "counter" in o)

      def assert_no_egress(when: str) -> None:
          seen = {name: counter(name) for name in ["dropped", "dns"]}
          # Every destination that was refused, for the record.
          client.execute("journalctl -k -o cat --grep vwb-egress >&2")
          assert seen == {"dropped": 0, "dns": 0}, f"{when}: {seen}"

      def wait_prefix(prefix: str, timeout: int = 120) -> None:
          with client.nested(f"waiting for a window title starting {prefix!r}"):
              try:
                  retry(lambda _: title().startswith(prefix), timeout)
              except Exception:
                  client.execute("echo " + shlex.quote(f"window title: {title()}") + " >&2")
                  raise

      def go(address: str) -> None:
          key("ctrl+l")
          client.succeed(as_alice(f"xdotool type --delay 20 {shlex.quote(address)}"))
          key("Return")

      def close_and_wait(token: str) -> None:
          client.succeed(as_alice(f"wmctrl -c {shlex.quote(token)}"))
          client.wait_for_file("/tmp/vwb.exit", timeout=60)
          assert client.succeed("cat /tmp/vwb.exit").strip() == "0"

      start_all()
      server.wait_for_unit("nginx.service")
      server.wait_for_open_port(443)

      client.wait_for_unit("nftables.service")
      client.wait_for_x()
      client.wait_for_file("/home/alice/.Xauthority")
      client.succeed("xauth merge ~alice/.Xauthority")
      client.wait_until_succeeds(as_alice("wmctrl -m"), timeout=120)

      with subtest("the server is reachable through the firewall; nothing was refused yet"):
          client.succeed("curl --fail -sS -o /tmp/expected.bin https://${host}/file.bin")
          assert_no_egress("after boot")
          assert False, "deliberate failure for the #709 issue proof"

      with subtest("start, then idle for 60 s"):
          client.succeed(as_alice("${launch} https://${host}/index.html >/dev/null 2>&1 &"))
          wait_title("INDEX-HTTPS-0")
          client.sleep(60)

      with subtest("pages: scripts, styles, a web font, video and a blocked tracker"):
          for path, token in [
              ("js.html", "JS-OK-5736396"),
              ("css.html", "CSS-OK"),
              ("font.html", "FONT-OK"),
              ("video.html", "VIDEO-OK"),
              ("blocking.html", "BLOCK-OK"),
              ("bookmark.html", "BM-1"),
          ]:
              go(f"https://${host}/{path}")
              wait_title(token)

      with subtest("a download lands in ~/Downloads"):
          go("https://${host}/file.bin")
          client.wait_until_succeeds("cmp /tmp/expected.bin /home/alice/Downloads/file.bin", timeout=120)

      with subtest("vwb: pages"):
          for address, prefix in [
              ("vwb:downloads", "Downloads ("),
              ("vwb:history", "History ("),
              ("vwb:bookmarks", "Bookmarks ("),
          ]:
              go(address)
              wait_prefix(prefix)

      with subtest("the address bar suggests a visited page; choosing it loads it"):
          key("ctrl+l")
          client.succeed(as_alice("xdotool type --delay 20 font"))
          client.sleep(2)
          key("Down")
          key("Return")
          wait_title("FONT-OK")
          close_and_wait("FONT-OK")

      with subtest("a relaunch restores the session; closing it exits 0"):
          client.succeed(as_alice("${launch} >/dev/null 2>&1 &"))
          wait_title("FONT-OK")
          client.sleep(10)
          close_and_wait("FONT-OK")

      with subtest("the whole scenario refused nothing"):
          assert_no_egress("after the scenario")

      with subtest("negative controls: an outside address and a DNS lookup are counted"):
          client.fail("curl -sS --connect-timeout 3 https://1.1.1.1")
          assert counter("dropped") >= 1, "curl https://1.1.1.1 was not counted"
          client.fail("getent hosts example.com")
          assert counter("dns") >= 1, "a DNS lookup was not counted"
          client.execute("journalctl -k -o cat --grep vwb-egress >&2")
    '';
  }
