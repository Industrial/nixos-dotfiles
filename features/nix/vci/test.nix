# vci (GH-242) on a cache host, against a local repository standing in for GitHub:
#
#   nix build .#checks.x86_64-linux.vci-vm
#
#   cache    drakkar-like: features/nix/vcache serving its store, nix.settings.allowed-users
#            = ["@wheel"] as on every host, and vci, switched in LIVE (the boot generation
#            has no vci; the `vci` specialisation adds it). The forge is
#            file:///srv/repo.git (main, refs/pull/N/head) and /srv/pulls.json (GitHub's
#            open-PR list, as the API returns it). The flake has two hosts, alpha and beta,
#            whose toplevels are tiny derivations naming the commit (no nixpkgs, no
#            network), so every commit is a real build.
#   client   a fresh store (/tmp/fresh) that may only substitute (max-jobs 0) from the
#            cache's vcache.
#
# Covered:
#   1. switched in live: vci runs as its own user and reaches the restricted daemon;
#   2. main is built for every host first: done marker, two `built` records with eval and
#      build seconds, a root per host, the metrics; the host vci runs on (`ownHost`,
#      GH-287) is built before the others;
#   3. a deploy of that commit does ZERO local builds: the client substitutes main's alpha
#      toplevel from vcache with max-jobs 0;
#   4. an open same-repository PR is built (with vdiff's summary against main) and a fork's
#      PR never is;
#   5. one host failing to evaluate is that host's result: the other host is built and the
#      commit is done;
#   6. a closed PR's roots are dropped, main's stay;
#   7. switched out live: the unit is gone, the roots stay; switched back in, it carries on;
#   9. the leak check (#367): every built host's closure checked with the real vleak; a
#      commit planting a fake token in alpha's toplevel fails alpha's check (report and
#      journal, never the secret), a host that did not build is not checked; allowlisted at the
#      commit, it passes;
#   8. veval (GH-243): each built host's record is in /var/lib/vci/veval (world-readable,
#      unsigned) and vcache serves it to the client signed with its own key; a record filed
#      under another id, an unknown id and a traversal are 404s; an eval-failed host has none.
{pkgs}: let
  inherit (pkgs) lib;

  settingsFor = hostname: {
    inherit hostname;
    username = "tom";
    userdir = "/home/tom";
    system = "x86_64-linux";
    stateVersion = "24.11";
  };

  # The repository's flake: no inputs, two hosts whose toplevel names the commit. `beta`
  # stops evaluating when the file `break-beta` exists in the commit.
  flake = pkgs.writeText "flake.nix" ''
    {
      outputs = {self}: let
        mk = name: {
          config.system.build.toplevel = derivation {
            name = "vci-test-''${name}";
            system = "x86_64-linux";
            builder = "/bin/sh";
            # `leak-<host>` in the commit lands in that host's toplevel (#367).
            leak =
              if builtins.pathExists (./. + "/leak-''${name}")
              then builtins.readFile (./. + "/leak-''${name}")
              else "";
            args = ["-c" "echo ''${name} ''${self.rev or "dirty"} > $out; echo \"$leak\" >> $out"];
          };
        };
      in {
        nixosConfigurations = {
          alpha = mk "alpha";
          beta =
            if builtins.pathExists ./break-beta
            then throw "beta is broken in this commit"
            else mk "beta";
        };
      };
    }
  '';

  # Stub scanners (#345): sbomnix writes a CycloneDX document naming the out path;
  # vulnxscan copies /srv/vulns.csv (the findings the test script wants) to its `-o`, or
  # fails while /srv/scanner-broken exists. Both leave a mark in $TMPDIR, which vci points
  # at its own state, never the host's /tmp.
  stubSbomnix = pkgs.writeShellScript "sbomnix" ''
    out=$1
    shift
    while [ $# -gt 0 ]; do
      case $1 in
      --cdx)
        printf '{"bomFormat":"CycloneDX","specVersion":"1.5","metadata":{"component":{"name":"%s"}}}' "$out" >"$2"
        shift 2
        ;;
      *) shift ;;
      esac
    done
    touch "$TMPDIR/sbomnix-ran"
  '';
  stubVulnxscan = pkgs.writeShellScript "vulnxscan" ''
    dest=
    while [ $# -gt 0 ]; do
      case $1 in
      -o)
        dest=$2
        shift 2
        ;;
      *) shift ;;
      esac
    done
    touch "$TMPDIR/vulnxscan-ran"
    if [ -e /srv/scanner-broken ]; then
      echo "stub: the scanner is broken" >&2
      exit 1
    fi
    cp /srv/vulns.csv "$dest"
  '';

  noNetworkCaches = {
    nix.settings = {
      substituters = lib.mkForce [];
      experimental-features = ["nix-command" "flakes"];
    };
  };
in
  pkgs.testers.runNixOSTest {
    name = "vci-vm";

    nodes = {
      cache = {
        config,
        lib,
        ...
      }: {
        imports = [../vcache/default.nix ./default.nix noNetworkCaches];

        # The flag vci's feature wrapper declares on a host: vcache serves vci's veval
        # records where it is on (GH-243).
        options.features.nix.vci.enable = lib.mkOption {default = true;};

        options.vmtest.vci = lib.mkOption {
          type = lib.types.bool;
          default = false;
        };
        # The CVE scan (#345), switched in by the `vci-scan` specialisation.
        options.vmtest.scan = lib.mkOption {
          type = lib.types.bool;
          default = false;
        };

        config = {
          _module.args.settings = settingsFor "drakkar";
          systemd.services.vcache.environment.HOST = lib.mkForce "0.0.0.0";
          systemd.services.vcache.after = lib.mkForce ["network-online.target"];
          networking.firewall.allowedTCPPorts = [5100];

          # Every host's restriction (features/nixos/users), told to vci as vhealth is told.
          nix.settings.allowed-users = ["@wheel"];
          features.nix.vci = {
            hosts = ["alpha" "beta"];
            # The host vci runs on, as a cache host's own name (GH-287): built first.
            ownHost = "beta";
            url = "file:///srv/repo.git";
            pullsUrl = "file:///srv/pulls.json";
            repoSlug = "Industrial/nixos-dotfiles";
            interval = "3s";
            # The leak check (#367), with the real vleak and its rules; no store pass here.
            leak.enable = true;
            memoryMax = "1G";
            restrictedNixUsers = true;
            # A 2-CPU, 2-GiB VM: the workstation defaults (load above the CPU count, under
            # 10 GiB free) would keep it waiting. The switch check is kept, and tested.
            maxLoad = 100;
            minFreeMemory = "64M";
            # The scan with stub scanners (no network, no grype database): alpha only, so
            # an unscanned host is covered too.
            scan = {
              enable = config.vmtest.scan;
              hosts = ["alpha"];
              sbomnix = "${stubSbomnix}";
              vulnxscan = "${stubVulnxscan}";
              kevUrl = "file:///srv/kev.json";
            };
          };
          # The boot generation has no vci; the `vci` specialisation switches it in, and
          # `vci-scan` switches in vci with the CVE scan (#345).
          systemd.services.vci.enable = config.vmtest.vci;
          specialisation = lib.mkIf (!config.vmtest.vci) {
            vci.configuration.vmtest.vci = true;
            vci-scan.configuration.vmtest = {
              vci = true;
              scan = true;
            };
          };

          # The test repository is root's; vci (another user) reads it.
          programs.git = {
            enable = true;
            config.safe.directory = "*";
          };
          system.switch.enable = true;
          services.prometheus.exporters.node.enable = true;
          virtualisation = {
            memorySize = 2048;
            diskSize = 4096;
            writableStoreUseTmpfs = false;
          };
        };
      };

      client = {pkgs, ...}: {
        environment.systemPackages = [pkgs.curl];
        imports = [noNetworkCaches];
        virtualisation.memorySize = 1024;
      };
    };

    testScript = ''
      import json
      import shlex

      prom = "/var/lib/prometheus-node-exporter-text/vci.prom"

      def git(cmd):
          return cache.succeed(f"git -C /srv/work {cmd}").strip()

      def commit(msg):
          git("add -A")
          git(f"-c user.name=t -c user.email=t@t commit -q -m '{msg}'")
          return git("rev-parse HEAD")

      def pulls(entries):
          body = [
              {"number": n, "head": {"sha": sha, "repo": {"full_name": repo}}, "base": {"repo": {"full_name": "Industrial/nixos-dotfiles"}}}
              for (n, sha, repo) in entries
          ]
          cache.succeed(f"echo '{json.dumps(body)}' > /srv/pulls.json.new && mv /srv/pulls.json.new /srv/pulls.json")

      def records():
          text = cache.succeed("cat /var/lib/vci/builds.jsonl 2>/dev/null || true")
          return [json.loads(l) for l in text.splitlines() if l.strip()]

      def built(sha):
          cache.wait_until_succeeds(f"test -e /var/lib/vci/done/{sha}", timeout=300)
          return {r["host"]: r for r in records() if r["sha"] == sha}

      def roots():
          return cache.succeed("ls /var/lib/vci/roots").split()

      def veval_id(sha, host, nixv):
          # nix-store-core's veval::key_id (GH-243), recomputed from the repository.
          import hashlib
          tree = cache.succeed(f"git -C /srv/repo.git rev-parse {sha}^{{tree}}").strip()
          lock = cache.succeed(f"git -C /srv/repo.git rev-parse {sha}:flake.lock").strip()
          text = f"veval-1\nform=git+file?rev\ncommit={sha}\ntree={tree}\nlock={lock}\nhost={host}\nnix={nixv}\n"
          return hashlib.sha256(text.encode()).hexdigest()

      def as_vci(cmd):
          return f"setpriv --reuid vci --regid vci --clear-groups -- {cmd}"

      start_all()
      cache.wait_for_unit("vcache.service")
      cache.wait_for_open_port(5100)
      cache.fail("systemctl is-active vci.service")

      # The forge: a work tree, its bare clone, and an empty open-PR list.
      cache.succeed("mkdir -p /srv/work && git -C /srv/work init -q -b main")
      cache.succeed("cp ${flake} /srv/work/flake.nix && chmod u+w /srv/work/flake.nix")
      # A flake without inputs still has a lock; the veval key (GH-243) names its blob.
      cache.succeed("echo '{\"nodes\":{\"root\":{}},\"root\":\"root\",\"version\":7}' > /srv/work/flake.lock")
      main1 = commit("main 1")
      cache.succeed("git clone -q --bare /srv/work /srv/repo.git")
      pulls([])

      with subtest("switched in live: vci runs as its own user and reaches the restricted daemon"):
          base = cache.succeed("readlink -f /run/booted-system").strip()
          cache.succeed(f"{base}/specialisation/vci/bin/switch-to-configuration test")
          cache.wait_for_unit("vci.service")
          t.assertEqual(cache.succeed("systemctl show -p User --value vci").strip(), "vci")
          cache.succeed(as_vci("nix-store --store daemon -q --hash /run/current-system"))

      with subtest("main is built first, for every host: records, roots and metrics"):
          r = built(main1)
          t.assertEqual(sorted(r), ["alpha", "beta"])
          # GH-287: its own host (ownHost = beta) is evaluated and built first, then the
          # rest in `hosts` order.
          t.assertEqual([x["host"] for x in records() if x["sha"] == main1], ["beta", "alpha"])
          cache.succeed("journalctl -u vci -o cat | grep -q 'vci: building main at .* for beta, alpha'")
          for host in ["alpha", "beta"]:
              t.assertEqual((r[host]["result"], r[host]["ref"]), ("built", "main"), r[host])
              t.assertTrue(r[host]["drv"].endswith(".drv") and r[host]["out"].startswith("/nix/store/"), r[host])
              out = cache.succeed(f"readlink -f /var/lib/vci/roots/main-{host}").strip()
              t.assertEqual(out, r[host]["out"])
              t.assertEqual(cache.succeed(f"cat {out}").split(), [host, main1])
          cache.wait_until_succeeds(f"grep -q '^vci_build_seconds{{host=\"alpha\",ref=\"main\"}} ' {prom}", timeout=60)
          cache.succeed(f"grep -q '^vci_commits_built_total 1$' {prom}")
          # The ledger and the metrics are readable by anyone.
          cache.succeed(as_vci(f"cat {prom}") + " > /dev/null")


      with subtest("veval: vcache serves each built host's record signed; an eval-failed host has none"):
          nixv = cache.succeed("nix --version").splitlines()[0].strip()
          pub = cache.succeed("cat /var/lib/vcache/public-key").strip()
          r = records()
          for host in ["alpha", "beta"]:
              rec = [x for x in r if x["sha"] == main1 and x["host"] == host][0]
              rid = veval_id(main1, host, nixv)
              # vci's file: world-readable, unsigned, under the key id.
              cache.succeed(as_vci(f"test -r /var/lib/vci/veval/{rid}.veval"))
              cache.fail(f"grep -q '^Sig:' /var/lib/vci/veval/{rid}.veval")
              # vcache's answer, from another host: signed with the cache's own key.
              text = client.succeed(f"curl -sf http://cache:5100/veval/{rid}.veval")
              fields = dict(l.split(": ", 1) for l in text.splitlines() if ": " in l)
              t.assertEqual((fields["Key"], fields["Host"], fields["Commit"], fields["Drv"], fields["Out"]), (rid, host, main1, rec["drv"], rec["out"]), text)
              t.assertEqual(fields["Nix"], nixv, text)
              t.assertTrue(fields["Sig"].startswith(pub.split(":")[0] + ":"), text)
          # A record filed under another key's id is never signed or served.
          wrong = veval_id(main1, "gamma", nixv)
          cache.succeed(f"cp /var/lib/vci/veval/{veval_id(main1, 'alpha', nixv)}.veval /var/lib/vci/veval/{wrong}.veval")
          client.fail(f"curl -sf http://cache:5100/veval/{wrong}.veval")
          cache.succeed(f"rm /var/lib/vci/veval/{wrong}.veval")
          client.fail("curl -sf http://cache:5100/veval/" + "0" * 64 + ".veval")
          client.fail("curl -sf http://cache:5100/veval/..%2F..%2Fvcache%2Fsecret-key.veval")
          cache.wait_until_succeeds("grep -q 'vcache_veval_requests_total{result=\"hit\"} 2' /var/lib/prometheus-node-exporter-text/vcache.prom", timeout=60)

      with subtest("a deploy of a vci-built commit does zero local builds"):
          out = records()[0]["out"]
          key = cache.succeed("cat /var/lib/vcache/public-key").strip()
          client.succeed(
              "nix-store --store /tmp/fresh --realise " + out
              + " --option substituters http://cache:5100"
              + f" --option trusted-public-keys '{key}' --option max-jobs 0"
          )
          client.succeed(f"nix-store --store /tmp/fresh --check-validity {out}")

      with subtest("an open same-repository PR is built against main; a fork's PR never is"):
          git("checkout -q -b feature")
          cache.succeed("echo pr > /srv/work/pr.txt")
          pr = commit("pr 1")
          git("checkout -q -b fork main")
          cache.succeed("echo fork > /srv/work/fork.txt")
          fork = commit("fork pr")
          git("checkout -q main")
          git(f"push -q /srv/repo.git {pr}:refs/pull/1/head {fork}:refs/pull/2/head")
          pulls([(1, pr, "Industrial/nixos-dotfiles"), (2, fork, "someone/nixos-dotfiles")])
          r = built(pr)
          for host in ["alpha", "beta"]:
              t.assertEqual((r[host]["result"], r[host]["ref"]), ("built", "pull/1"), r[host])
              t.assertIsNotNone(r[host]["diff"], r[host])
          t.assertIn("pull-1-alpha", roots())
          # Steps go on; the fork's commit is never evaluated or built.
          cache.wait_until_succeeds(f"grep -q '^vci_pending_commits 0$' {prom}", timeout=60)
          cache.fail(f"test -e /var/lib/vci/done/{fork}")
          t.assertEqual([x for x in records() if x["sha"] == fork], [])

      with subtest("one host failing to evaluate is its own result; the commit is done"):
          cache.succeed("touch /srv/work/break-beta")
          main2 = commit("main 2: beta breaks")
          git("push -q /srv/repo.git main")
          r = built(main2)
          t.assertEqual(r["alpha"]["result"], "built")
          t.assertEqual(r["beta"]["result"], "eval-failed")
          t.assertIn("beta is broken in this commit", r["beta"]["error"])
          cache.succeed(f"grep -q '^vci_last_result{{host=\"beta\",ref=\"main\",result=\"eval-failed\"}} 1$' {prom}")
          # GH-243: no record for the host that failed to evaluate.
          cache.fail(f"test -e /var/lib/vci/veval/{veval_id(main2, 'beta', cache.succeed('nix --version').splitlines()[0].strip())}.veval")
          cache.succeed(f"test -e /var/lib/vci/veval/{veval_id(main2, 'alpha', cache.succeed('nix --version').splitlines()[0].strip())}.veval")

      with subtest("while a switch is in progress, vci waits; after it, it builds"):
          # A stand-in for vdeploy's apply: the unit name vci checks.
          cache.succeed("systemd-run --unit=vdeploy-apply --service-type=exec --collect sleep 600")
          cache.wait_until_succeeds("journalctl -u vci -o cat | grep -q 'vci: waiting: a switch is in progress'", timeout=60)
          cache.succeed("echo waits > /srv/work/waits.txt")
          waited = commit("main: pushed during a switch")
          git("push -q /srv/repo.git main")
          # Several steps go by; the commit is not listed, evaluated or built.
          cache.sleep(10)
          cache.fail(f"test -e /var/lib/vci/done/{waited}")
          t.assertEqual([x for x in records() if x["sha"] == waited], [])
          cache.succeed("systemctl stop vdeploy-apply.service")
          r = built(waited)
          t.assertEqual(r["alpha"]["result"], "built")

      with subtest("the leak check (#367): a commit whose closure holds a credential fails its host's check"):
          # Every commit so far was checked, and was clean.
          t.assertEqual(json.loads(cache.succeed(f"cat /var/lib/vci/leak/{waited}/alpha.json"))["open"], 0)
          # A fake token, assembled at run time (no literal in the repository), in alpha's toplevel.
          fake = "gh" + "p_" + "Zq8Xw7Ev6Rt5Yu4Io3Pa2Sd1Fg0HjKlMnBvC"
          cache.succeed(f"echo 'token = \"{fake}\"' > /srv/work/leak-alpha")
          leaked = commit("main: a credential in the alpha closure")
          git("push -q /srv/repo.git main")
          r = built(leaked)
          # beta is still broken in main (the eval-failure subtest): it is not built, so not checked.
          t.assertEqual((r["alpha"]["result"], r["beta"]["result"]), ("built", "eval-failed"))
          report = json.loads(cache.succeed(f"cat /var/lib/vci/leak/{leaked}/alpha.json"))
          t.assertEqual(report["open"], 1)
          t.assertEqual(report["findings"][0]["rule"], "github-pat")
          t.assertEqual(report["findings"][0]["path"], r["alpha"]["out"])
          cache.fail(f"test -e /var/lib/vci/leak/{leaked}/beta.json")
          cache.succeed("journalctl -u vci -o cat | grep -q 'alpha: failure: 1 credential finding(s) in the closure'")
          # The secret is in the store (planted there), and nowhere in vci's output.
          cache.succeed(f"grep -qF '{fake}' {r['alpha']['out']}")
          cache.fail(f"grep -rqF '{fake[4:]}' /var/lib/vci/leak /var/lib/vci/builds.jsonl")
          cache.fail(f"journalctl -u vci -o cat | grep -qF '{fake[4:]}'")
          # Allowlisted at the commit (with a reason and an expiry), the same closure passes.
          cache.succeed("mkdir -p /srv/work/common/ci && echo '{\"schema\":1,\"entries\":[{\"rule\":\"github-pat\",\"path\":\"^vci-test-alpha$\",\"reason\":\"VM test\",\"expires\":\"2099-01-01\"}]}' > /srv/work/common/ci/vleak-allowlist.json")
          allowed = commit("main: the fake token allowlisted")
          git("push -q /srv/repo.git main")
          built(allowed)
          t.assertEqual(json.loads(cache.succeed(f"cat /var/lib/vci/leak/{allowed}/alpha.json"))["open"], 0)
          cache.succeed("rm -r /srv/work/leak-alpha /srv/work/common")
          cleaned = commit("main: clean again")
          git("push -q /srv/repo.git main")
          built(cleaned)

      with subtest("a closed PR's roots are dropped; main's stay"):
          pulls([])
          cache.wait_until_fails("test -e /var/lib/vci/roots/pull-1-alpha", timeout=60)
          t.assertIn("main-alpha", roots())

      with subtest("switched out live, then back in"):
          cache.succeed(f"{base}/bin/switch-to-configuration test")
          cache.fail("systemctl is-active vci.service")
          t.assertIn("main-alpha", roots())
          cache.succeed(f"{base}/specialisation/vci/bin/switch-to-configuration test")
          cache.wait_for_unit("vci.service")
          cache.succeed("rm /srv/work/break-beta")
          main3 = commit("main 3: beta fixed")
          git("push -q /srv/repo.git main")
          r = built(main3)
          t.assertEqual(sorted(x["result"] for x in r.values()), ["built", "built"])
          cache.succeed(as_vci("nix-store --store daemon -q --hash /run/current-system"))
          # Without the scan, nothing is scanned.
          cache.fail(f"test -e /var/lib/vci/scan/{main3}")

      def put(path, text):
          cache.succeed(f"printf %s {shlex.quote(text)} > {path}.new && mv {path}.new {path}")

      def findings(rows):
          head = '"vuln_id","url","package","version_local","severity","grype","vulnix"\n'
          return head + "".join(f'"{i}","https://nvd.nist.gov/vuln/detail/{i}","{p}","1.0","{s}","1","0"\n' for (i, p, s) in rows)

      def scanned(sha, host="alpha"):
          built(sha)
          return json.loads(cache.succeed(f"cat /var/lib/vci/scan/{sha}/{host}/summary.json"))

      def allowlist(entries):
          cache.succeed("mkdir -p /srv/work/common/ci")
          put("/srv/work/common/ci/cve-allowlist.json", json.dumps({"schema": 1, "entries": entries}))

      def pr_commit(msg):
          cache.succeed(f"echo {shlex.quote(msg)} >> /srv/work/pr-log.txt")
          sha = commit(msg)
          git(f"push -q -f /srv/repo.git {sha}:refs/pull/3/head")
          pulls([(3, sha, "Industrial/nixos-dotfiles")])
          return sha

      existing = ("CVE-2099-0002", "glibc", "5.0")
      critical = ("CVE-2099-0003", "zlib", "9.8")

      with subtest("the CVE scan, switched in live: main gets an SBOM and a report, never 'pass' without a baseline"):
          put("/srv/kev.json", json.dumps({"vulnerabilities": [{"cveID": "CVE-2099-0001"}]}))
          put("/srv/vulns.csv", findings([existing]))
          cache.succeed(f"{base}/specialisation/vci-scan/bin/switch-to-configuration test")
          cache.wait_for_unit("vci.service")
          cache.wait_until_succeeds("systemctl show -p ExecStart --value vci | grep -q -- '--scan-host alpha'", timeout=60)
          cache.succeed("echo scan > /srv/work/scan.txt")
          main4 = commit("main 4: scanned")
          git("push -q /srv/repo.git main")
          s = scanned(main4)
          t.assertEqual((s["schema"], s["ref"], s["host"], s["result"], s["kevFeed"], s["baseline"]), (1, "main", "alpha", "incomplete", True, None), s)
          t.assertEqual(s["counts"], {"critical": 0, "high": 0, "medium": 1, "low": 0, "unknown": 0}, s)
          out = cache.succeed("readlink -f /var/lib/vci/roots/main-alpha").strip()
          t.assertEqual(s["out"], out)
          t.assertIn(out, cache.succeed(f"cat /var/lib/vci/scan/{main4}/alpha/sbom.cdx.json"))
          # Every file is readable by others (the operator, vposture), as the service user wrote it.
          for f in ["sbom.cdx.json", "vulns.csv", "summary.json"]:
              t.assertEqual(cache.succeed(f"stat -c %U /var/lib/vci/scan/{main4}/alpha/{f}").strip(), "vci")
              cache.succeed(f"setpriv --reuid nobody --regid nogroup --clear-groups -- test -r /var/lib/vci/scan/{main4}/alpha/{f}")
          # beta is built, not scanned; the scratch went to vci's state, not /tmp.
          cache.fail(f"test -e /var/lib/vci/scan/{main4}/beta")
          cache.succeed("test -e /var/lib/vci/tmp/sbomnix-ran && test -e /var/lib/vci/tmp/vulnxscan-ran")
          cache.succeed("test -e /var/lib/vci/scan/main-alpha.json")
          cache.succeed("journalctl -u vci -o cat | grep -q 'vci: scan main .* alpha: incomplete'")

      with subtest("a PR that adds a critical CVE fails; allowlisted it passes; expired it fails again"):
          git("checkout -q -b cve main")
          put("/srv/vulns.csv", findings([existing, critical]))
          cache.succeed("echo cve > /srv/work/cve.txt")
          s = scanned(pr_commit("pr: adds a critical"))
          t.assertEqual((s["ref"], s["result"], s["baseline"], s["new"]), ("pull/3", "fail", main4, 1), s)
          t.assertEqual([(b["id"], b["package"]) for b in s["blocking"]], [("CVE-2099-0003", "zlib")], s)
          # The scan metrics (bounded labels: host, main/pr, band, verdict).
          cache.wait_until_succeeds(f"grep -q '^vci_scan_result{{host=\"alpha\",ref=\"pr\",result=\"fail\"}} 1$' {prom}", timeout=60)
          cache.succeed(f"grep -q '^vci_cve_findings{{host=\"alpha\",ref=\"pr\",severity=\"critical\"}} 1$' {prom}")
          cache.succeed(f"grep -q '^vci_cve_new{{host=\"alpha\",ref=\"pr\"}} 1$' {prom}")
          cache.succeed(f"grep -q '^vci_cve_findings{{host=\"alpha\",ref=\"main\",severity=\"medium\"}} 1$' {prom}")
          cache.succeed(f"grep -q '^vci_scan_seconds{{host=\"alpha\",ref=\"main\"}} ' {prom}")
          cache.fail(f"grep -q 'pull/3\\|CVE-' {prom}")
          t.assertEqual(len(cache.succeed("cat /var/lib/vci/scans.jsonl").splitlines()), 2)
          allowlist([{"id": "CVE-2099-0003", "package": "zlib", "reason": "vm test", "expires": "2999-12-31"}])
          s = scanned(pr_commit("pr: allowlisted"))
          t.assertEqual((s["result"], s["allowlisted"], s["blocking"]), ("pass", 1, []), s)
          allowlist([{"id": "CVE-2099-0003", "package": "zlib", "reason": "vm test", "expires": "2000-01-01"}])
          s = scanned(pr_commit("pr: allowlist expired"))
          t.assertEqual((s["result"], s["allowlisted"]), ("fail", 0), s)

      with subtest("a feed or a scanner that is down is never clean"):
          put("/srv/vulns.csv", findings([existing]))
          cache.succeed("mv /srv/kev.json /srv/kev.json.off")
          s = scanned(pr_commit("pr: the KEV feed is down"))
          t.assertEqual((s["result"], s["kevFeed"]), ("incomplete", False), s)
          cache.succeed("mv /srv/kev.json.off /srv/kev.json && touch /srv/scanner-broken")
          s = scanned(pr_commit("pr: the scanner is broken"))
          t.assertEqual(s["result"], "scan-failed", s)
          t.assertIn("the scanner is broken", s["error"])
          cache.succeed("rm /srv/scanner-broken")
          git("checkout -q main")
          pulls([])

      with subtest("switched out of the scan live: vci goes on building, and scans nothing"):
          cache.succeed(f"{base}/specialisation/vci/bin/switch-to-configuration test")
          cache.wait_until_succeeds("! systemctl show -p ExecStart --value vci | grep -q -- '--scan-host'", timeout=60)
          cache.wait_for_unit("vci.service")
          cache.succeed("echo after > /srv/work/after.txt")
          main5 = commit("main 5: not scanned")
          git("push -q /srv/repo.git main")
          r = built(main5)
          t.assertEqual(r["alpha"]["result"], "built")
          cache.fail(f"test -e /var/lib/vci/scan/{main5}")
          # What the scan wrote stays.
          cache.succeed(f"test -e /var/lib/vci/scan/{main4}/alpha/summary.json")
    '';
  }
