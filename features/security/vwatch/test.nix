# vwatch (#348) under the STIG base-safe profile, against a local stub of every upstream
# (DISA's zips, the OpenSSH listing, GitHub's REST API, with an issues endpoint):
#
#   nix build .#checks.x86_64-linux.vwatch-vm
#
# Covered:
#   1. the boot generation has no vwatch; the `vwatch` specialisation switches the
#      feature in live: the unit runs as its own user `vwatch`, reads every source, and
#      writes vwatch.prom (readable by a normal user) with nothing to report: DISA serves
#      the vendored V1R3 XCCDF, the listing's newest OpenSSH is the host's, the pins match;
#   2. upstream changes (a V1R4 zip, OpenSSH 10.6p2, new commits on an Anduril repo) become
#      one finding each, in findings/<source>/, with the marker line;
#   3. every upstream down: each source is `vwatch_source_up 0` after its retries, never
#      "no change", the findings stay, the unit stays up; back up, the sources recover;
#   4. issues, with the real binary against the stub's issues API: the first run opens
#      one issue per finding, a second run makes no issue call, and with the local record
#      gone each issue is found by its marker and updated in place, never opened again;
#      the token reaches the API as a header (vwatch hands it to curl on stdin);
#   5. switched out live (the unit is gone, nothing else changes) and back in.
{pkgs}: let
  inherit (pkgs) lib;
  features = import ../../../lib/features.nix {inherit lib;};
  # The recorded upstream answers, from the id_vwatch source the host runs.
  fixtures = "${(import ../../../lib/id-v.nix pkgs "id_vwatch").src}/tests/fixtures";
  vendored = ../stig/data/Anduril_NixOS_STIG-V1R3.xccdf.xml;

  # DISA's zips: the vendored V1R3 as published, and a V1R4 derived from it (a release
  # number, and one control's rule revised).
  zips = pkgs.runCommand "vwatch-test-zips" {nativeBuildInputs = [pkgs.zip];} ''
    mkdir -p $out work/U_Anduril_NixOS_V1R3_Manual_STIG work/U_Anduril_NixOS_V1R4_Manual_STIG
    cp ${vendored} work/U_Anduril_NixOS_V1R3_Manual_STIG/U_Anduril_NixOS_STIG_V1R3_Manual-xccdf.xml
    sed -e 's/Release: 3 Benchmark Date: 30 Sep 2026/Release: 4 Benchmark Date: 27 Jan 2027/' \
        -e 's/SV-268078r1130947_rule/SV-268078r1300001_rule/' \
        ${vendored} > work/U_Anduril_NixOS_V1R4_Manual_STIG/U_Anduril_NixOS_STIG_V1R4_Manual-xccdf.xml
    echo readme > work/U_Anduril_NixOS_V1R3_Manual_STIG/README.txt
    (cd work && zip -qr $out/U_Anduril_NixOS_V1R3_STIG.zip U_Anduril_NixOS_V1R3_Manual_STIG)
    (cd work && zip -qr $out/U_Anduril_NixOS_V1R4_STIG.zip U_Anduril_NixOS_V1R4_Manual_STIG)
  '';

  # The stub: static files from /srv/up (the query string ignored, as GitHub's paths
  # are files here), and an issues API for Industrial/nixos-dotfiles kept in memory.
  # Every request is logged to /srv/up/requests.log with its Authorization header.
  stub = pkgs.writers.writePython3Bin "upstream-stub" {flakeIgnore = ["E501"];} ''
    import http.server
    import json
    import os

    ROOT = "/srv/up"
    ISSUES = "/api/repos/Industrial/nixos-dotfiles/issues"
    issues = []


    class H(http.server.SimpleHTTPRequestHandler):
        def __init__(self, *a, **k):
            super().__init__(*a, directory=ROOT, **k)

        def log_request(self, code="-", size="-"):
            auth = self.headers.get("Authorization", "")
            with open(os.path.join(ROOT, "requests.log"), "a") as f:
                f.write(f"{self.command} {self.path} {code} auth={auth}\n")

        def answer(self, code, value):
            body = json.dumps(value).encode()
            self.send_response(code)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def payload(self):
            n = int(self.headers.get("Content-Length", "0"))
            return json.loads(self.rfile.read(n))

        def do_GET(self):
            if self.path.startswith(ISSUES):
                return self.answer(200, issues)
            return super().do_GET()

        def do_POST(self):
            if self.path.split("?")[0] != ISSUES:
                return self.answer(404, {})
            p = self.payload()
            issue = {"number": len(issues) + 1, "title": p["title"], "body": p["body"], "labels": p.get("labels", [])}
            issues.append(issue)
            self.answer(201, issue)

        def do_PATCH(self):
            n = int(self.path.rsplit("/", 1)[1])
            p = self.payload()
            issues[n - 1].update(title=p["title"], body=p["body"])
            self.answer(200, issues[n - 1])


    http.server.ThreadingHTTPServer(("127.0.0.1", 8080), H).serve_forever()
  '';
in
  pkgs.testers.runNixOSTest {
    name = "vwatch-vm";

    nodes.machine = {
      config,
      lib,
      ...
    }: {
      # The features as a host has them: wrapped, so `enable` switches them in and out.
      # vci is there (off) because vwatch's issues need its minted token.
      imports = [
        (features.feature ./default.nix)
        (features.feature ../../nix/vci)
        ../stig/profiles/base-safe.nix
      ];

      options.vmtest.vwatch = lib.mkOption {
        type = lib.types.bool;
        default = false;
      };

      config = {
        features.security.vwatch = {
          enable = config.vmtest.vwatch;
          every = "1s";
          check = "2s";
          retry = "1s";
          stig.base = "http://127.0.0.1:8080/zip";
          opensshListing = "http://127.0.0.1:8080/openssh/";
          githubApi = "http://127.0.0.1:8080/api";
          activity = ["anduril/jetpack-nixos"];
        };
        specialisation = lib.mkIf (!config.vmtest.vwatch) {
          vwatch.configuration.vmtest.vwatch = true;
        };

        systemd.services.upstream-stub = {
          wantedBy = ["multi-user.target"];
          serviceConfig.ExecStart = "${stub}/bin/upstream-stub";
        };

        services.timesyncd.enable = lib.mkForce true;
        services.prometheus.exporters.node.enable = true;
        users.users.alice = {
          isNormalUser = true;
          uid = 1000;
        };
        environment.systemPackages = [pkgs.jq pkgs.unzip];
        system.switch.enable = true;
        virtualisation.memorySize = 1536;
      };
    };

    testScript = ''
      import json

      prom = "/var/lib/prometheus-node-exporter-text/vwatch.prom"
      sources = ["stig", "openssh", "github:nix-community/lanzaboote", "github:tiiuae/sbomnix", "github:microvm-nix/microvm.nix", "github:anduril/jetpack-nixos"]

      def gauge(name, source):
          return machine.succeed(f"grep -F '{name}{{source=\"{source}\"}} ' {prom} | cut -d' ' -f2").strip()

      def serve(path, src):
          machine.succeed(f"install -D -m 0644 {src} /srv/up/{path}")

      def requests():
          return machine.succeed("cat /srv/up/requests.log 2>/dev/null || true")

      machine.wait_for_unit("multi-user.target")
      machine.wait_for_unit("upstream-stub.service")
      machine.fail("systemctl cat vwatch.service")

      # Upstream as it is: DISA has V1R3 only; the OpenSSH listing tops out at the host's
      # own release; lanzaboote and sbomnix at their pins; microvm.nix's and an Anduril
      # repository's state recorded on the first run.
      ssh = machine.succeed("ssh -V 2>&1 | grep -o 'OpenSSH_[0-9.p]*' | cut -d_ -f2").strip()
      serve("zip/U_Anduril_NixOS_V1R3_STIG.zip", "${zips}/U_Anduril_NixOS_V1R3_STIG.zip")
      machine.succeed(f"mkdir -p /srv/up/openssh && echo '<a href=\"openssh-{ssh}.tar.gz\">openssh-{ssh}.tar.gz</a>' > /srv/up/openssh/index.html")
      serve("api/repos/nix-community/lanzaboote/releases/latest", "${fixtures}/release-old.json")
      machine.succeed("mkdir -p /srv/up/api/repos/tiiuae/sbomnix/releases && echo '{\"tag_name\":\"${pkgs.sbomnix.version}\"}' > /srv/up/api/repos/tiiuae/sbomnix/releases/latest")
      serve("api/repos/microvm-nix/microvm.nix/tags", "${fixtures}/tags-old.json")
      serve("api/repos/anduril/jetpack-nixos/commits", "${fixtures}/commits-old.json")
      t.assertEqual(ssh, "${pkgs.openssh.version}")

      base = machine.succeed("readlink -f /run/booted-system").strip()

      with subtest("switched in live: its own user reads every source; nothing to report"):
          machine.succeed(f"{base}/specialisation/vwatch/bin/switch-to-configuration test")
          machine.wait_for_unit("vwatch.service")
          t.assertEqual(machine.succeed("systemctl show -p User --value vwatch").strip(), "vwatch")
          machine.wait_until_succeeds(f"grep -q '^vwatch_last_success_timestamp_seconds [1-9]' {prom}", timeout=120)
          for s in sources:
              t.assertEqual(gauge("vwatch_source_up", s), "1", s)
              t.assertEqual(gauge("vwatch_findings", s), "0", s)
          t.assertIn("vwatch_issues_enabled 0", machine.succeed(f"cat {prom}"))
          machine.succeed(f"su - alice -c 'cat {prom}' > /dev/null")
          # The baselines of the unpinned upstreams, recorded on the first run.
          t.assertEqual(machine.succeed("cat /var/lib/vwatch/seen/microvm-nix_microvm.nix").strip(), "v0.5.0")
          machine.succeed("test -s /var/lib/vwatch/seen/anduril_jetpack-nixos")
          # Owned by vwatch, closed to others.
          t.assertEqual(machine.succeed("stat -c '%U %a' /var/lib/vwatch").strip(), "vwatch 750")

      with subtest("upstream changes: one finding each, with its marker"):
          serve("zip/U_Anduril_NixOS_V1R4_STIG.zip", "${zips}/U_Anduril_NixOS_V1R4_STIG.zip")
          serve("openssh/index.html", "${fixtures}/openssh-new.html")
          serve("api/repos/anduril/jetpack-nixos/commits", "${fixtures}/commits-new.json")
          machine.wait_until_succeeds(f"grep -qF 'vwatch_findings{{source=\"stig\"}} 1' {prom}", timeout=120)
          machine.wait_until_succeeds(f"grep -qF 'vwatch_findings{{source=\"github:anduril/jetpack-nixos\"}} 1' {prom}", timeout=60)
          stig = machine.succeed("cat /var/lib/vwatch/findings/stig/*.md")
          t.assertIn("V1R4 released (V1R3 vendored)", stig)
          t.assertIn("`V-268078`: rule SV-268078r1130947_rule -> SV-268078r1300001_rule", stig)
          t.assertIn("<!-- vwatch:stig:V1R4-", stig)
          if ssh != "10.6p2":
              t.assertEqual(gauge("vwatch_findings", "openssh"), "1")
              t.assertIn("<!-- vwatch:openssh:10.6p2 -->", machine.succeed("cat /var/lib/vwatch/findings/openssh/10.6p2.md"))
          t.assertIn("<!-- vwatch:github:anduril/jetpack-nixos -->", machine.succeed("cat /var/lib/vwatch/findings/github-anduril_jetpack-nixos/*.md"))

      with subtest("every upstream down: each source is down after its retries, never 'no change'"):
          ok_before = machine.succeed(f"grep '^vwatch_last_success_timestamp_seconds ' {prom}")
          machine.succeed("systemctl stop upstream-stub.service")
          machine.wait_until_succeeds(f"grep -qF 'vwatch_source_up{{source=\"stig\"}} 0' {prom}", timeout=120)
          for s in sources:
              t.assertEqual(gauge("vwatch_source_up", s), "0", s)
          t.assertEqual(machine.succeed(f"grep '^vwatch_last_success_timestamp_seconds ' {prom}"), ok_before)
          # The findings of a source that is down are kept.
          machine.succeed("test -s $(ls /var/lib/vwatch/findings/stig/*.md)")
          machine.succeed("systemctl is-active vwatch.service")
          machine.succeed("systemctl start upstream-stub.service")
          machine.wait_until_succeeds(f"grep -qF 'vwatch_source_up{{source=\"stig\"}} 1' {prom}", timeout=120)

      with subtest("issues: opened once, then updated in place by marker, never duplicated"):
          conf = machine.succeed("systemctl show -p ExecStart --value vwatch | grep -o '/nix/store/[^ ]*-vwatch.json'").strip()
          machine.succeed("install -d -o alice /tmp/w && echo secret-token > /tmp/w/token && chown alice /tmp/w/token")
          machine.succeed(f"jq '.issues = {{api: \"http://127.0.0.1:8080/api\", repo: \"Industrial/nixos-dotfiles\", tokenFile: \"/tmp/w/token\", labels: [\"security\", \"automated\"]}}' {conf} > /tmp/w/c.json")
          run = "su - alice -c 'vwatch --config /tmp/w/c.json --state-dir /tmp/w/state --once --retry 1s'"
          machine.succeed(run)
          issues = json.loads(machine.succeed("curl -s http://127.0.0.1:8080/api/repos/Industrial/nixos-dotfiles/issues"))
          n = len(issues)
          t.assertGreaterEqual(n, 2)
          t.assertTrue(all(i["labels"] == ["security", "automated"] for i in issues))
          t.assertTrue(all("<!-- vwatch:" in i["body"] for i in issues))
          posts = requests().count("POST /api/repos/Industrial/nixos-dotfiles/issues ")
          t.assertEqual(posts, n)
          t.assertIn("auth=Bearer secret-token", requests())
          # Unchanged findings: no issue call at all.
          before = requests()
          machine.succeed(run)
          after = requests()[len(before):]
          t.assertNotIn("/issues", after)
          # The local record lost: each issue found by its marker and patched, none opened.
          machine.succeed("rm /tmp/w/state/issues.json")
          before = requests()
          machine.succeed(run)
          after = requests()[len(before):]
          t.assertEqual(after.count("PATCH /api/repos/Industrial/nixos-dotfiles/issues/"), n)
          t.assertNotIn("POST /api", after)
          t.assertEqual(len(json.loads(machine.succeed("curl -s http://127.0.0.1:8080/api/repos/Industrial/nixos-dotfiles/issues"))), n)
          # A source down is the run's failure (exit 1), with the reason.
          machine.succeed("systemctl stop upstream-stub.service")
          out = machine.fail(f"{run} 2>&1")
          t.assertIn("down:", out)
          machine.succeed("systemctl start upstream-stub.service")

      with subtest("switched out live, and back in"):
          machine.succeed(f"{base}/bin/switch-to-configuration test")
          machine.fail("systemctl is-active vwatch.service")
          machine.fail("systemctl cat vwatch.service")
          machine.succeed(f"{base}/specialisation/vwatch/bin/switch-to-configuration test")
          machine.wait_for_unit("vwatch.service")
          t.assertEqual(machine.succeed("systemctl show -p User --value vwatch").strip(), "vwatch")
    '';
  }
