# vdeploy's build-provenance check (#376, ADR-0014), switched into and out of a running,
# hardened deploy-mode host:
#
#   nix build .#checks.x86_64-linux.vdeploy-attest-vm
#
#   cache     drakkar-like: vci building the consumer's toplevel for every commit of the
#             fleet repository (/srv/repo.git, served over git:// too) and signing a vattest
#             record for it with a test attestation key; vcache serving the store and the
#             records at /vattest/<commit>-<host>.vattest.
#   consumer  vdeploy in DEPLOY mode with vhealth, the STIG base-safe profile (mimir's), the
#             restricted daemon (allowed-users = @wheel), substituting only from the cache.
#             It boots in attest warn mode (stage 1); the `enforce` specialisation switches
#             enforce in live (stage 2), and switching back is the rollback.
#
# The fleet repository's toplevel is a tiny derivation naming the commit, with no
# bin/switch-to-configuration: an apply of it fails its switch and rolls back to the running
# generation. So "accepted" is seen as an apply that ran (deploys.jsonl gains a line for that
# toplevel), "refused" as no apply at all, and the running generation and the system profile
# are checked unchanged after every step.
#
# Covered:
#   1. warn, valid record: verified, applied, counted;
#   2. warn, tampered record: invalid, still applied (warn-only), counted as a failure;
#   3. switched into enforce live: a valid record is verified and applied;
#   4. enforce, tampered record (its Out changed under vci's signature): refused at once,
#      nothing applied, the host stays on its generation, refused and failure counters;
#   5. enforce, missing record (held back past the wait): awaited, never refused (#776); nothing
#      is applied while it is missing, and it is applied at the next poll once it arrives;
#   6. switched out live (the rollback, back to warn): a missing record is deployed anyway and
#      awaited, never a failure;
#   after each switch: alice (no root) reads the plan and the metrics and fetches a record
#   from the cache; vci's own user reads its records on the cache.
{pkgs}: let
  inherit (pkgs) busybox;
  testKey = import ./test-key.nix {inherit pkgs;};
  # A vci attestation key for this test only (`nix key generate-secret --key-name test-attest-1`).
  attestSecret = "test-attest-1:V+A5TCbQ6bToSfC6hoMeSkh1mkkoBJwNucb7thMQQ26Rs/dkBjyBo9oodYcsFKdy1GtrRoeEcVm1ZMexsD4EBg==";
  attestPublic = "test-attest-1:kbP3ZAY8gaPaKHWHLBSnctRra0aHhHFZtWTHsbA+BAY=";
  # The cache's narinfo key, for this test only (as test-evalcache.nix).
  cacheSecret = "test-vcache-1:2kDtNwcDPPeTWBkV+9ETrTMKazto/WkPmn96l6drwlg4JEOzCseS8/jfEJpvdqohsbpOPuVkamCK2c73bhibHg==";
  cachePublic = "test-vcache-1:OCRDswrHkvP43xCab3aqIbG6Tj7lZGpgitnO924Ymx4=";
  lock = pkgs.writeText "flake.lock" ''{"nodes":{"root":{}},"root":"root","version":7}'';
  flake = pkgs.writeText "flake.nix" ''
    {
      outputs = {self}: {
        nixosConfigurations.consumer.config.system.build.toplevel = derivation {
          name = "vdeploy-attest-system";
          system = "x86_64-linux";
          builder = "${busybox}/bin/sh";
          args = ["-c" "${busybox}/bin/mkdir -p $out; echo ''${self.rev or "dirty"} > $out/rev"];
        };
      };
    }
  '';
  offline = {lib, ...}: {
    nix.settings = {
      experimental-features = ["nix-command" "flakes"];
      # The toplevel's builder is busybox, named without string context: no sandbox.
      sandbox = false;
    };
    system.extraDependencies = [busybox];
    programs.git = {
      enable = true;
      config.safe.directory = "*";
    };
  };
in
  pkgs.testers.runNixOSTest {
    name = "vdeploy-attest-vm";

    nodes.cache = {lib, ...}: {
      imports = [../vcache/default.nix ../vci/default.nix offline];
      # The flag vci's feature wrapper declares: vcache serves vci's records where it is on.
      options.features.nix.vci.enable = lib.mkOption {default = true;};
      config = {
        _module.args.settings = {
          hostname = "drakkar";
          username = "tom";
          userdir = "/home/tom";
          system = "x86_64-linux";
          stateVersion = "24.11";
        };
        nix.settings.substituters = lib.mkForce [];
        systemd.services.vcache.environment = {
          HOST = lib.mkForce "0.0.0.0";
          VCACHE_SIGN_KEY_FILE = lib.mkForce "/etc/vcache-test-key";
        };
        systemd.services.vcache.after = lib.mkForce ["network-online.target"];
        environment.etc."vcache-test-key".text = cacheSecret;
        # Root-only, as sops-nix delivers the real one; vci reads it through LoadCredential.
        environment.etc."vci-attest-key" = {
          text = attestSecret;
          mode = "0400";
        };
        nix.settings.allowed-users = ["@wheel"];
        features.nix.vci = {
          hosts = ["consumer"];
          url = "file:///srv/repo.git";
          pulls = false;
          interval = "3s";
          memoryMax = "1G";
          restrictedNixUsers = true;
          maxLoad = 100;
          minFreeMemory = "64M";
          attest.keyFile = "/etc/vci-attest-key";
        };
        services.gitDaemon = {
          enable = true;
          basePath = "/srv";
          exportAll = true;
        };
        networking.firewall.allowedTCPPorts = [5100 9418];
        services.prometheus.exporters.node.enable = true;
        environment.systemPackages = [pkgs.gnupg];
        virtualisation = {
          memorySize = 2048;
          diskSize = 4096;
        };
      };
    };

    nodes.consumer = {
      config,
      lib,
      ...
    }: {
      imports = [./default.nix ../vhealth/default.nix ../../security/stig/profiles/base-safe.nix offline];

      options.vmtest.enforce = lib.mkOption {
        type = lib.types.bool;
        default = false;
      };

      config = {
        services.timesyncd.enable = lib.mkForce true;
        system.switch.enable = true;
        features.nix.vdeploy = {
          mode = "deploy";
          url = "git://cache/repo.git";
          interval = "2s";
          healthWindow = "10s";
          dotfiles.enable = false;
          trustedSigningKeys = ["${testKey}/public.asc"];
          evalCache.enable = false;
          # Boots in warn (stage 1); the `enforce` specialisation is stage 2.
          attest = {
            mode =
              if config.vmtest.enforce
              then "enforce"
              else "warn";
            keys = [attestPublic];
            caches = ["http://cache:5100"];
            wait = "6s";
            every = "2s";
          };
        };
        specialisation = lib.mkIf (!config.vmtest.enforce) {
          enforce.configuration.vmtest.enforce = true;
        };
        # The restricted daemon, told to vhealth (features/nixos/users does both on hosts).
        nix.settings = {
          substituters = lib.mkForce ["http://cache:5100"];
          trusted-public-keys = lib.mkForce [cachePublic];
          allowed-users = ["@wheel"];
        };
        features.nix.vhealth = {
          restrictedNixUsers = true;
          interval = "5s";
          probes.self = {
            type = "tcp";
            host = "127.0.0.1";
            port = 9002;
            timeout = 1000;
          };
        };
        users.users.alice = {
          isNormalUser = true;
          uid = 1000;
          extraGroups = ["wheel"];
        };
        services.prometheus.exporters.node.enable = true;
        environment.systemPackages = [pkgs.curl pkgs.jq];
        virtualisation = {
          memorySize = 2048;
          cores = 2;
        };
      };
    };

    testScript = {nodes, ...}: let
      base = nodes.consumer.system.build.toplevel;
    in ''
      import json

      prom = "/var/lib/prometheus-node-exporter-text/vdeploy.prom"

      def as_alice(cmd):
          return f"su - alice -c {json.dumps(cmd)}"

      def as_vci(cmd):
          return f"setpriv --reuid vci --regid vci --clear-groups -- {cmd}"

      def git(cmd):
          return cache.succeed(f"git -C /srv/work {cmd}").strip()

      def commit(n):
          cache.succeed(f"echo {n} > /srv/work/n")
          git("add -A")
          git(f"-c user.name=t -c user.email=t@t -c user.signingkey=$(cat ${testKey}/fingerprint) -c commit.gpgsign=true -c gpg.program=${pkgs.gnupg}/bin/gpg commit -q -m 'commit {n}'")
          git("push -q /srv/repo.git main")
          return git("rev-parse HEAD")

      def record(sha):
          return f"/var/lib/vci/vattest/{sha}-consumer.vattest"

      def vci_attested(sha):
          cache.wait_until_succeeds(f"test -e /var/lib/vci/done/{sha}", timeout=300)
          cache.wait_until_succeeds(f"test -s {record(sha)}", timeout=60)
          lines = cache.succeed("cat /var/lib/vci/builds.jsonl").splitlines()
          r = [json.loads(l) for l in lines if l.strip() and json.loads(l)["sha"] == sha][0]
          t.assertEqual(r["result"], "built", r)
          text = cache.succeed(as_vci(f"cat {record(sha)}"))
          t.assertIn(f"Out: {r['out']}", text)
          t.assertIn("Sig: test-attest-1:", text)
          t.assertIn("Cve: not-scanned", text)
          return r

      def planned(sha):
          consumer.wait_until_succeeds(f"jq -e '.commit == \"{sha}\"' /var/lib/vdeploy/plan.json", timeout=300)
          return json.loads(consumer.succeed(as_alice("cat /var/lib/vdeploy/plan.json")))

      def metric_is(name, value):
          consumer.wait_until_succeeds(as_alice(f"grep -qx '{name} {value}' {prom}"), timeout=60)

      def metric(name):
          return int(float(consumer.succeed(as_alice(f"grep '^{name} ' {prom}")).split()[1]))

      def counters():
          return {n: metric(f"vdeploy_attest_{n}_total") for n in ["verified", "failures", "refused"]}

      def settled():
          # A switch restarts vdeploy, which plans main's tip at once: stop it, and let any
          # apply it started finish, before the step's baseline is read.
          consumer.succeed("systemctl stop vdeploy.service")
          consumer.wait_until_fails("systemctl is-active vdeploy-apply.service", timeout=120)

      def cursor():
          return consumer.succeed("journalctl -u vdeploy -n 0 --show-cursor -o cat | sed -n 's/^-- cursor: //p'").strip()

      def journal_since(c):
          return consumer.succeed(f"journalctl -u vdeploy -o cat --after-cursor='{c}'")

      def generation():
          return consumer.succeed("readlink -f /run/current-system; readlink -f /nix/var/nix/profiles/system")

      def applies():
          return int(consumer.succeed("cat /var/lib/vdeploy/deploys.jsonl 2>/dev/null | wc -l").strip())

      def applied(c, out):
          # The daemon logs the apply's outcome after it returns.
          consumer.wait_until_succeeds(f"journalctl -u vdeploy -o cat --after-cursor='{c}' | grep -q '^vdeploy: apply '", timeout=120)
          consumer.wait_until_succeeds(f"grep -q '{out}' /var/lib/vdeploy/deploys.jsonl", timeout=60)

      def plan(sha):
          consumer.succeed("systemctl start vdeploy.service")
          return planned(sha)

      def probes(sha):
          consumer.succeed(as_alice(f"cat {prom} /var/lib/vdeploy/plan.json > /dev/null"))
          consumer.succeed(as_alice(f"curl -sf http://cache:5100/vattest/{sha}-consumer.vattest | grep -q '^Sig: test-attest-1:'"))
          consumer.succeed(as_alice("timeout 60 nix-store --store daemon -q --hash /run/current-system"))
          cache.succeed(as_vci("ls /var/lib/vci/vattest"))

      start_all()
      cache.wait_for_unit("vcache.service")
      cache.wait_for_open_port(5100)
      cache.wait_for_unit("git-daemon.service")
      consumer.wait_for_unit("multi-user.target")
      consumer.succeed("systemctl stop vdeploy.service")

      cache.succeed("gpg --batch --import ${testKey}/secret.asc")
      cache.succeed("mkdir -p /srv/work && git -C /srv/work init -q -b main")
      cache.succeed("cp ${flake} /srv/work/flake.nix && cp ${lock} /srv/work/flake.lock")
      cache.succeed("git init -q --bare -b main /srv/repo.git")
      cache.succeed("touch /srv/repo.git/git-daemon-export-ok")
      # vci's key never reaches argv, the environment or its user.
      cache.succeed("grep -q -- 'attest-key-file' /etc/systemd/system/vci.service")
      cache.succeed("grep -q 'LoadCredential=attest-key:/etc/vci-attest-key' /etc/systemd/system/vci.service")
      cache.fail(as_vci("cat /etc/vci-attest-key"))
      gen0 = generation()

      with subtest("warn, valid record: verified and applied"):
          a = commit(1)
          r = vci_attested(a)
          t.assertIn("--attest warn", consumer.succeed("systemctl show -p ExecStart --value vdeploy"))
          c = cursor()
          p = plan(a)
          t.assertEqual((p["action"], p["attestation"]["mode"], p["attestation"]["verdict"]), ("switch", "warn", "verified"), p)
          t.assertEqual(p["attestation"]["cve"], "not-scanned", p)
          applied(c, r["out"])
          metric_is("vdeploy_attest_verified_total", 1)
          metric_is("vdeploy_attest_failures_total", 0)
          metric_is("vdeploy_attest_last_ok", 1)
          t.assertEqual(generation(), gen0)
          probes(a)

      with subtest("warn, tampered record: invalid, deployed anyway, counted"):
          consumer.succeed("systemctl stop vdeploy.service")
          b = commit(2)
          rb = vci_attested(b)
          cache.succeed(f"sed -i 's|^Cve: .*|Cve: pass|' {record(b)}")
          c = cursor()
          p = plan(b)
          t.assertEqual((p["action"], p["attestation"]["verdict"]), ("switch", "invalid"), p)
          t.assertIn("no trusted signature", p["attestation"]["why"])
          applied(c, rb["out"])
          t.assertIn("warn-only: deploying anyway", journal_since(c))
          metric_is("vdeploy_attest_failures_total", 1)
          metric_is("vdeploy_attest_refused_total", 0)
          metric_is("vdeploy_attest_last_ok", 0)

      with subtest("switched into enforce live: a valid record is verified and applied"):
          consumer.succeed("systemctl stop vdeploy.service")
          d = commit(3)
          rd = vci_attested(d)
          consumer.succeed("${base}/specialisation/enforce/bin/switch-to-configuration test")
          gen1 = generation()
          t.assertNotEqual(gen1, gen0)
          t.assertIn("--attest enforce", consumer.succeed("systemctl show -p ExecStart --value vdeploy"))
          settled()
          k = counters()
          c = cursor()
          p = plan(d)
          t.assertEqual((p["action"], p["attestation"]["mode"], p["attestation"]["verdict"]), ("switch", "enforce", "verified"), p)
          applied(c, rd["out"])
          metric_is("vdeploy_attest_verified_total", k["verified"] + 1)
          t.assertEqual(generation(), gen1)
          probes(d)

      with subtest("enforce, tampered record: refused at once, the host keeps its generation"):
          consumer.succeed("systemctl stop vdeploy.service")
          e = commit(4)
          re = vci_attested(e)
          # Out pointed at another commit's toplevel, under vci's signature.
          cache.succeed(f"sed -i 's|^Out: .*|Out: {rd['out']}|' {record(e)}")
          before = applies()
          k = counters()
          c = cursor()
          p = plan(e)
          t.assertEqual((p["action"], p["attestation"]["verdict"]), ("refused", "invalid"), p)
          metric_is("vdeploy_attest_refused_total", k["refused"] + 1)
          metric_is("vdeploy_attest_failures_total", k["failures"] + 1)
          out = journal_since(c)
          t.assertIn("Keeping the current generation", out)
          t.assertNotIn("vdeploy: apply ", out)
          t.assertEqual(applies(), before)
          t.assertEqual(generation(), gen1)
          consumer.succeed("systemctl is-active vdeploy.service")

      with subtest("enforce, missing record: awaited, not applied, then applied when it arrives late (#776)"):
          consumer.succeed("systemctl stop vdeploy.service")
          f = commit(5)
          rf = vci_attested(f)
          # vci late: the record is held back until the wait is over, then put back.
          cache.succeed(f"mv {record(f)} {record(f)}.held")
          before = applies()
          k = counters()
          c = cursor()
          p = plan(f)
          t.assertEqual((p["action"], p["attestation"]["verdict"]), ("awaiting", "missing"), p)
          metric_is("vdeploy_attest_awaiting", 1)
          metric_is("vdeploy_attest_refused_total", k["refused"])
          metric_is("vdeploy_attest_failures_total", k["failures"])
          out = journal_since(c)
          t.assertIn("Asked for again at every poll", out)
          t.assertNotIn("vdeploy: apply ", out)
          t.assertEqual(applies(), before)
          t.assertEqual(generation(), gen1)
          consumer.succeed(as_alice(f"cat {prom} /var/lib/vdeploy/plan.json > /dev/null"))
          cache.succeed(f"mv {record(f)}.held {record(f)}")
          applied(c, rf["out"])
          t.assertIn("attestation verified late for", journal_since(c))
          metric_is("vdeploy_attest_awaiting", 0)
          metric_is("vdeploy_attest_verified_late_total", 1)
          metric_is("vdeploy_attest_verified_total", k["verified"] + 1)
          metric_is("vdeploy_attest_refused_total", k["refused"])
          t.assertEqual(generation(), gen1)

      with subtest("switched out live (the rollback to warn): a missing record is deployed anyway, awaited, no failure"):
          consumer.succeed("systemctl stop vdeploy.service")
          g = commit(6)
          rg = vci_attested(g)
          cache.succeed(f"rm {record(g)}")
          consumer.succeed("${base}/bin/switch-to-configuration test")
          t.assertEqual(generation(), gen0)
          t.assertIn("--attest warn", consumer.succeed("systemctl show -p ExecStart --value vdeploy"))
          settled()
          k = counters()
          c = cursor()
          p = plan(g)
          t.assertEqual((p["action"], p["attestation"]["mode"], p["attestation"]["verdict"]), ("switch", "warn", "missing"), p)
          applied(c, rg["out"])
          metric_is("vdeploy_attest_refused_total", k["refused"])
          metric_is("vdeploy_attest_failures_total", k["failures"])
          metric_is("vdeploy_attest_awaiting", 1)
          t.assertEqual(generation(), gen0)
          probes(a)
    '';
  }
