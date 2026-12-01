# What vwebbrowser's two VM tests share: the fixtures (a test CA and its
# certificates, the site, the filter lists), the launcher, the two nodes and
# the test script's helpers.
#
# - vm-test.nix (flake check vwebbrowser-vm): rendering and every feature.
# - egress-vm-test.nix (vwebbrowser-egress-vm): the same nodes behind an
#   egress firewall on the client, so no rule there can change the other.
{pkgs}: let
  inherit (pkgs) lib;
  vwebbrowser = pkgs.callPackage ./default.nix {};
  host = "site.test";
  # Listed in the test filter list below (blocking.html asks it for an image).
  tracker = "tracker.test";
  # Self-signed, by no CA the client trusts (the TLS error page).
  untrusted = "untrusted.test";
  # Plain http only, served by the client itself (HTTPS-only's interstitial).
  plain = "plain.test";
  # YouTube's watch-page host, served offline by the server (youtube.html):
  # the package's pinned uBlock Origin rules for it apply (#565).
  youtube = "www.youtube.com";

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
      "extendedKeyUsage=serverAuth" "subjectAltName=DNS:${host},DNS:${tracker},DNS:${youtube}" > ext.cnf
    openssl x509 -req -in site.csr -CA ca.pem -CAkey ca.key -CAcreateserial \
      -out site.pem -days 3650 -extfile ext.cnf
    openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes \
      -keyout untrusted.key -out untrusted.pem -days 3650 -subj "/CN=${untrusted}" \
      -addext "subjectAltName=DNS:${untrusted}"
    # secret.html's basic auth: alice / opensesame.
    printf 'alice:%s\n' "$(openssl passwd -apr1 opensesame)" > htpasswd
  '';

  # The checked-in pages plus the binary fixtures, made here so nothing in the
  # test touches the network: a woff2 web font (DejaVu Sans Mono) and 1 s,
  # 64x64 videos, VP9 in WebM and H.264 in MP4, a 10 s tone and a one-page PDF.
  site = pkgs.runCommand "vwebbrowser-test-site" {nativeBuildInputs = [pkgs.ffmpeg-headless pkgs.woff2 pkgs.python3];} ''
    mkdir $out
    cp ${./tests/fixtures/site}/*.html $out/
    cp ${pkgs.dejavu_fonts}/share/fonts/truetype/DejaVuSansMono.ttf test.ttf
    woff2_compress test.ttf
    cp test.woff2 $out/
    src="-f lavfi -i testsrc=size=64x64:rate=10:duration=1"
    ffmpeg -nostdin -loglevel error $src -c:v libvpx-vp9 -b:v 100k $out/test.webm
    ffmpeg -nostdin -loglevel error $src -c:v libx264 -pix_fmt yuv420p -movflags +faststart $out/test.mp4
    ffmpeg -nostdin -loglevel error -f lavfi -i color=c=red:s=1x1 -frames:v 1 $out/pixel.gif
    # The audio fixture (#631): 10 s of a 440 Hz sine, 8 kHz mono PCM.
    ffmpeg -nostdin -loglevel error -f lavfi -i sine=frequency=440:sample_rate=8000:duration=10 -c:a pcm_s16le $out/tone.wav
    python3 -I ${./tests/fixtures/make-pdf.py} $out/doc.pdf
    # The download: ~340 KB of deterministic bytes, served as an attachment.
    seq 1 60000 > $out/file.bin
    # No page carries the sign-in password: the test's search of the home
    # for it would otherwise find any stored copy of a page (#556).
    if grep -rqs opensesame $out; then
      echo "a served page contains the sign-in password" >&2
      exit 1
    fi
  '';

  # The filter lists the browser loads: the package's own (EasyList and
  # EasyPrivacy, so WebKit compiling them is part of the test), plus a test
  # list that blocks tracker.test, converted by the package's filtergen.
  filters = pkgs.runCommand "vwebbrowser-test-filters" {} ''
    mkdir $out
    ln -s ${vwebbrowser}/share/vwebbrowser/filters/*.json $out/
    echo '||${tracker}^' > test.txt
    ${vwebbrowser}/bin/vwebbrowser-filtergen $out test=test.txt
    # The engine's lists (src/cosmetic.vlt): the package's raw lists and
    # scriptlets, plus a test list whose rules cosmetic.html needs: uBlock
    # Origin's set-constant scriptlet and a procedural :has-text filter.
    mkdir $out/cosmetic
    ln -s ${vwebbrowser}/share/vwebbrowser/filters/cosmetic/* $out/cosmetic/
    printf '%s\n' '${host}##+js(set-constant, vwbAd, false)' '${host}#?#p.sponsor:has-text(Sponsored)' > $out/cosmetic/vmtest.txt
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
    ${lib.getExe vwebbrowser} "$@" > /tmp/vwb.log 2>&1
    echo $? > /tmp/vwb.exit
  '';
in {
  inherit vwebbrowser host tracker untrusted plain youtube certs site filters launch;

  server = {
    networking.firewall.allowedTCPPorts = [80 443];
    services.nginx = {
      enable = true;
      virtualHosts.${host} = {
        onlySSL = true;
        sslCertificate = "${certs}/site.pem";
        sslCertificateKey = "${certs}/site.key";
        root = site;
        locations."= /file.bin".extraConfig = ''
          add_header Content-Disposition 'attachment; filename="file.bin"';
        '';
        # Never cached, so every load of a tab is a request in the log.
        locations."= /tree.html".extraConfig = ''
          add_header Cache-Control no-store;
        '';
        # The connection is dropped (no response) until the test is ready.
        locations."= /flaky.html".extraConfig = ''
          if (!-f /var/lib/vwb-up) { return 444; }
        '';
        locations."= /secret.html".basicAuthFile = "${certs}/htpasswd";
        # An https page that redirects to plain http (HTTPS-only upgrades it).
        locations."= /to-http".return = "302 http://${host}/index.html";
      };
      # site.test over plain http: any request here is one HTTPS-only
      # should never have made (counted in http.log; its page fails).
      virtualHosts."${host}-http" = {
        serverName = host;
        listen = [
          {
            addr = "0.0.0.0";
            port = 80;
          }
        ];
        extraConfig = "access_log /var/log/nginx/http.log;";
        locations."/" = {
          return = "200 '<!doctype html><title>FAIL-plain-http</title>'";
          extraConfig = "default_type text/html;";
        };
      };
      virtualHosts.${untrusted} = {
        onlySSL = true;
        sslCertificate = "${certs}/untrusted.pem";
        sslCertificateKey = "${certs}/untrusted.key";
        root = site;
        # Never cached: after a restart the browser must meet the
        # certificate again, not a stored response.
        extraConfig = "add_header Cache-Control no-store;";
      };
      # www.youtube.com, offline: youtube.html, and a /player endpoint that
      # answers with ad placements, as YouTube's does (#565).
      virtualHosts.${youtube} = {
        onlySSL = true;
        sslCertificate = "${certs}/site.pem";
        sslCertificateKey = "${certs}/site.key";
        root = site;
        locations."= /player" = {
          return = "200 '{\"adPlacements\":[{\"x\":1}],\"adSlots\":[{\"x\":1}],\"videoDetails\":{\"videoId\":\"vwbfixture\"}}'";
          extraConfig = "default_type application/json;";
        };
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

  client = {nodes, ...}: {
    imports = [
      (pkgs.path + "/nixos/tests/common/user-account.nix")
      (pkgs.path + "/nixos/tests/common/x11.nix")
    ];
    test-support.displayManager.auto.user = "alice";
    virtualisation = {
      memorySize = 3072;
      cores = 2;
      # The default 1 GiB filled up late in the run (#634's subtest made
      # it "database or disk is full" in the proxies subtest).
      diskSize = 2048;
    };
    networking.hosts.${nodes.server.networking.primaryIPAddress} = [host tracker untrusted youtube];
    # plain.test is this machine, where nothing answers https (port 443
    # refuses), and its nginx serves plain.html over http.
    networking.hosts."127.0.0.1" = [plain];
    services.nginx = {
      enable = true;
      virtualHosts.${plain} = {
        listen = [
          {
            addr = "127.0.0.1";
            port = 80;
          }
        ];
        root = site;
      };
    };
    security.pki.certificateFiles = ["${certs}/ca.pem"];
    fonts.packages = [pkgs.dejavu_fonts pkgs.noto-fonts];
    environment.variables.VWEBBROWSER_HARDWARE_ACCELERATION = "never";
    environment.systemPackages = [vwebbrowser pkgs.xdotool pkgs.wmctrl pkgs.curl pkgs.sqlite];
  };

  # as_alice, title, wait_title and key, for the test scripts.
  prelude = ''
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
            try:
                retry(seen, timeout)
            except Exception:
                # What the window and the browser said, for the failure.
                client.execute("echo " + shlex.quote(f"window title: {title()}") + " >&2")
                client.execute("cat /tmp/vwb.exit /tmp/vwb.log >&2")
                client.execute("tail -n 40 /home/alice/.local/state/vwebbrowser/log >&2")
                raise

    def key(combo: str) -> None:
        client.succeed(as_alice(f"xdotool key --clearmodifiers {combo}"))
  '';
}
