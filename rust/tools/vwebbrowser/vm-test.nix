# Rendering acceptance test for vwebbrowser: a real X11 session browsing a site
# served over HTTPS, as the 0.1.0 release gate (leaf-vm-render-release).
#
#   nix build .#checks.x86_64-linux.vwebbrowser-vm -L
#
# server: nginx serving tests/fixtures/site/ (plus a web font and two videos
#   generated below) as https://site.test, with a certificate from a test CA
#   made at build time.
# client: X11 + IceWM (nixpkgs' tests/common/x11.nix), auto-login as alice,
#   the CA in security.pki, and the package from ./default.nix. There is no
#   GPU, so hardware acceleration is off (it renders blank pages without GL).
#
# Every fixture sets document.title to a token only once its check passed
# (else FAIL-<reason>), and the window title follows the selected tab, so the
# assertions read the title through xdotool rather than OCR. index.html is one
# viewport-sized target=_blank link: each click opens the next fixture as a
# background child tab, and Ctrl+Tab then walks the tree depth-first.
#
# Blocking (src/blocker.vlt): the browser loads the package's filter lists
# plus a test list that blocks tracker.test. blocking.html asks tracker.test
# for an image (BLOCK-OK when blocked, ALLOW-OK when loaded; nginx counts the
# requests). The shield switches blocking off for site.test, and the switch
# must survive a restart. The browser log shows the lists compiled on the
# first start and reused from the cache on the next.
#
# CI does not build VM tests on pull requests (only the STIG job, on main), so
# this is run by hand, e.g. on drakkar through .tmp/vnla/vmtest.sh.
{pkgs}: let
  inherit (pkgs) lib;
  vwebbrowser = pkgs.callPackage ./default.nix {};
  host = "site.test";
  # Listed in the test filter list below (blocking.html asks it for an image).
  tracker = "tracker.test";

  # A test CA and a leaf for site.test, generated at build time. GnuTLS
  # (glib-networking) wants the CA's basicConstraints and keyUsage explicit.
  certs = pkgs.runCommand "vwebbrowser-test-certs" {nativeBuildInputs = [pkgs.openssl];} ''
    mkdir $out && cd $out
    openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes \
      -keyout ca.key -out ca.pem -days 3650 -subj "/CN=vwebbrowser test CA" \
      -addext "basicConstraints=critical,CA:TRUE" -addext "keyUsage=critical,keyCertSign,cRLSign"
    openssl req -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes \
      -keyout site.key -out site.csr -subj "/CN=${host}"
    printf '%s\n' "basicConstraints=critical,CA:FALSE" "keyUsage=critical,digitalSignature" \
      "extendedKeyUsage=serverAuth" "subjectAltName=DNS:${host},DNS:${tracker}" > ext.cnf
    openssl x509 -req -in site.csr -CA ca.pem -CAkey ca.key -CAcreateserial \
      -out site.pem -days 3650 -extfile ext.cnf
  '';

  # The checked-in pages plus the binary fixtures, made here so nothing in the
  # test touches the network: a woff2 web font (DejaVu Sans Mono) and 1 s,
  # 64x64 videos, VP9 in WebM and H.264 in MP4.
  site = pkgs.runCommand "vwebbrowser-test-site" {nativeBuildInputs = [pkgs.ffmpeg-headless pkgs.woff2];} ''
    mkdir $out
    cp ${./tests/fixtures/site}/*.html $out/
    cp ${pkgs.dejavu_fonts}/share/fonts/truetype/DejaVuSansMono.ttf test.ttf
    woff2_compress test.ttf
    cp test.woff2 $out/
    src="-f lavfi -i testsrc=size=64x64:rate=10:duration=1"
    ffmpeg -nostdin -loglevel error $src -c:v libvpx-vp9 -b:v 100k $out/test.webm
    ffmpeg -nostdin -loglevel error $src -c:v libx264 -pix_fmt yuv420p -movflags +faststart $out/test.mp4
    ffmpeg -nostdin -loglevel error -f lavfi -i color=c=red:s=1x1 -frames:v 1 $out/pixel.gif
  '';

  # The filter lists the browser loads: the package's own (EasyList and
  # EasyPrivacy, so WebKit compiling them is part of the test), plus a test
  # list that blocks tracker.test, converted by the package's filtergen.
  filters = pkgs.runCommand "vwebbrowser-test-filters" {} ''
    mkdir $out
    ln -s ${vwebbrowser}/share/vwebbrowser/filters/*.json $out/
    echo '||${tracker}^' > test.txt
    ${vwebbrowser}/bin/vwebbrowser-filtergen $out test=test.txt
  '';

  # Runs the browser as the session user and records its exit status, so the
  # test can assert that closing the window exits 0.
  launch = pkgs.writeShellScript "vwebbrowser-launch" ''
    export DISPLAY=:0 GDK_BACKEND=x11
    export XDG_RUNTIME_DIR=/run/user/$(id -u)
    export DBUS_SESSION_BUS_ADDRESS=unix:path=$XDG_RUNTIME_DIR/bus
    export VWEBBROWSER_HARDWARE_ACCELERATION=never
    export VWEBBROWSER_FILTER_DIR=${filters}
    rm -f /tmp/vwb.exit
    ${lib.getExe vwebbrowser} "$1" > /tmp/vwb.log 2>&1
    echo $? > /tmp/vwb.exit
  '';
in
  pkgs.testers.runNixOSTest {
    name = "vwebbrowser";

    nodes.server = {
      networking.firewall.allowedTCPPorts = [443];
      services.nginx = {
        enable = true;
        virtualHosts.${host} = {
          onlySSL = true;
          sslCertificate = "${certs}/site.pem";
          sslCertificateKey = "${certs}/site.key";
          root = site;
        };
        # The "tracker": pixel.gif, each request counted in its own log.
        virtualHosts.${tracker} = {
          onlySSL = true;
          sslCertificate = "${certs}/site.pem";
          sslCertificateKey = "${certs}/site.key";
          root = site;
          extraConfig = "access_log /var/log/nginx/tracker.log;";
        };
      };
    };

    nodes.client = {nodes, ...}: {
      imports = [
        (pkgs.path + "/nixos/tests/common/user-account.nix")
        (pkgs.path + "/nixos/tests/common/x11.nix")
      ];
      test-support.displayManager.auto.user = "alice";
      virtualisation = {
        memorySize = 3072;
        cores = 2;
      };
      networking.hosts.${nodes.server.networking.primaryIPAddress} = [host tracker];
      security.pki.certificateFiles = ["${certs}/ca.pem"];
      fonts.packages = [pkgs.dejavu_fonts pkgs.noto-fonts];
      environment.variables.VWEBBROWSER_HARDWARE_ACCELERATION = "never";
      environment.systemPackages = [vwebbrowser pkgs.xdotool pkgs.wmctrl pkgs.curl];
    };

    testScript = ''
      import shlex

      def as_alice(cmd: str) -> str:
          return "su - alice -c " + shlex.quote("DISPLAY=:0 " + cmd)

      def title() -> str:
          _, out = client.execute(as_alice("xdotool getactivewindow getwindowname"))
          return out.strip()

      def wait_title(want: str, timeout: int = 300) -> None:
          def seen(_last: bool) -> bool:
              t = title()
              if t.startswith("FAIL-"):
                  client.execute("cat /tmp/vwb.log >&2")
                  raise Exception(f"fixture failed: {t} (wanted {want})")
              return t == want
          with client.nested(f"waiting for the window title {want!r}"):
              retry(seen, timeout)

      def key(combo: str) -> None:
          client.succeed(as_alice(f"xdotool key --clearmodifiers {combo}"))

      start_all()
      server.wait_for_unit("nginx.service")
      server.wait_for_open_port(443)

      client.wait_for_x()
      client.wait_for_file("/home/alice/.Xauthority")
      client.succeed("xauth merge ~alice/.Xauthority")
      client.wait_until_succeeds(as_alice("wmctrl -m"), timeout=120)

      with subtest("the CA is trusted and site.test is reachable"):
          client.succeed("curl --fail -sS https://${host}/index.html >/dev/null")

      with subtest("an HTTPS page loads without a TLS error"):
          client.succeed(as_alice("${launch} https://${host}/index.html >/dev/null 2>&1 &"))
          wait_title("INDEX-HTTPS-0")

      with subtest("each target=_blank click opens a background child tab"):
          for n in range(1, 5):
              # Well right of the sidebar, below the address bar: always the page.
              client.succeed(as_alice(
                  "sh -c 'eval $(xdotool getactivewindow getwindowgeometry --shell);"
                  " xdotool mousemove --window $WINDOW $((WIDTH * 3 / 4)) $((HEIGHT * 2 / 3)) click 1'"
              ))
              # The opener stays selected; its title counts the click.
              wait_title(f"INDEX-HTTPS-{n}")
          client.screenshot("tree")

      with subtest("Ctrl+Tab walks the children depth-first; each fixture passed"):
          for token in ["JS-OK-5736396", "CSS-OK", "FONT-OK", "VIDEO-OK"]:
              key("ctrl+Tab")
              wait_title(token)
          key("ctrl+Tab")
          wait_title("INDEX-HTTPS-4")

      with subtest("closing the window exits 0"):
          client.succeed(as_alice("wmctrl -c INDEX-HTTPS-4"))
          client.wait_for_file("/tmp/vwb.exit", timeout=60)
          status = client.succeed("cat /tmp/vwb.exit").strip()
          client.execute("cat /tmp/vwb.log >&2")
          assert status == "0", f"vwebbrowser exited {status}"

      vwb_log = "/home/alice/.local/state/vwebbrowser/log"

      def tracker_hits() -> int:
          return int(server.succeed("grep -c 'GET /pixel.gif' /var/log/nginx/tracker.log || true").strip() or "0")

      def close_and_wait(title: str) -> None:
          client.succeed(as_alice(f"wmctrl -c {title}"))
          client.wait_for_file("/tmp/vwb.exit", timeout=60)
          assert client.succeed("cat /tmp/vwb.exit").strip() == "0"

      with subtest("the lists were compiled on the first start, and WebKit took all of them"):
          client.succeed(f"grep -q 'filter list easylist-.*compiled in' {vwb_log}")
          client.succeed(f"grep -q 'filter list easyprivacy-.*compiled in' {vwb_log}")
          client.succeed(f"grep -q 'filter list test-.*compiled in' {vwb_log}")
          client.fail(f"grep -q 'is not applied' {vwb_log}")
          client.succeed(f"grep -h 'compiled in' {vwb_log} >&2")

      with subtest("the tracker request is blocked by default; the cache is reused on the second start"):
          client.succeed(as_alice("${launch} https://${host}/blocking.html >/dev/null 2>&1 &"))
          wait_title("BLOCK-OK")
          assert tracker_hits() == 0, "the blocked request reached the tracker"
          client.succeed(f"grep -q 'filter list easylist-.*reused the compiled cache' {vwb_log}")

      with subtest("the shield switches blocking off for the site: the page reloads and the tracker loads"):
          # The shield is the toolbar's last button, at the window's top right.
          client.succeed(as_alice(
              "sh -c 'eval $(xdotool getactivewindow getwindowgeometry --shell);"
              " xdotool mousemove --window $WINDOW $((WIDTH - 22)) 22 click 1'"
          ))
          try:
              wait_title("ALLOW-OK", timeout=120)
          finally:
              client.screenshot("shield")
          assert tracker_hits() >= 1
          client.succeed(f"grep -q 'blocking switched off for ${host}' {vwb_log}")

      with subtest("the switch survives a restart"):
          close_and_wait("ALLOW-OK")
          client.succeed(as_alice("${launch} https://${host}/blocking.html >/dev/null 2>&1 &"))
          wait_title("ALLOW-OK")
          close_and_wait("ALLOW-OK")
    '';
  }
