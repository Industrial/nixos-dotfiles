# vleak (#367) under muninn's STIG test-host profile (base-safe and the 16 controls on top):
#
#   nix build .#checks.x86_64-linux.vleak-vm
#
# Planted in the system closure (so the VM's store database registers them): a store path
# with a fake OpenSSH private key, a fake GitHub token, a `.git` directory and a `.env`
# file; one fake token covered by an allowlist entry in force, one fake key whose entry has
# expired. The credentials are assembled here from pieces, so no file in the repository
# matches a rule (gitleaks runs on it in CI).
#
# Covered:
#   1. the boot generation has no vleak; the `vleak` specialisation switches it in live:
#      the unit runs as its own user `vleak`, pass after pass within its byte budget until
#      the store is caught up (vleak_paths_pending 0);
#   2. every planted credential is found, by rule, path and file; the allowlisted one is
#      `allowlisted`, the expired one counts as open;
#   3. no report, metric, state or journal line holds a planted secret;
#   4. probes as a normal user (alice reads the metrics; `vleak paths` on the planted path
#      fails, on a clean one passes: the CI gate) and as the service's own user (`vleak
#      paths --state` answers from the store pass's state);
#   5. incremental: a path added after the store is caught up is scanned by the next pass;
#   6. the memory budget: the unit's peak stays under its MemoryMax;
#   7. switched out live (the unit and its metrics gone) and back in (the state reused).
{pkgs}: let
  inherit (pkgs) lib;
  features = import ../../../lib/features.nix {inherit lib;};

  # Fake credentials, from pieces.
  pem = kind: body: "-----BEGIN ${kind} PRIVATE " + "KEY-----\n${body}\n-----END ${kind} PRIVATE " + "KEY-----\n";
  keyBody = name: let
    h = builtins.hashString "sha512" name;
  in "${h}\n${builtins.hashString "sha512" h}";
  fakeKey = pem "OPENSSH" (keyBody "vleak-vm-key");
  expiredKey = pem "RSA" (keyBody "vleak-vm-expired");
  token = name: "gh" + "p_" + builtins.substring 0 36 (builtins.hashString "sha256" name);
  fakeToken = token "vleak-vm-token";
  allowedToken = token "vleak-vm-allowed";
  # The secret parts the test greps for: none may appear in any output.
  secrets = [
    (builtins.substring 0 40 (builtins.hashString "sha512" "vleak-vm-key"))
    (builtins.substring 0 40 (builtins.hashString "sha512" "vleak-vm-expired"))
    (builtins.substring 4 30 fakeToken)
    (builtins.substring 4 30 allowedToken)
  ];

  planted = pkgs.runCommand "vleak-planted" {} ''
    mkdir -p $out/etc $out/repo/.git
    printf '%s' ${lib.escapeShellArg fakeKey} > $out/etc/backup-key
    echo 'token = "${fakeToken}"' > $out/etc/config
    echo 'ref: refs/heads/main' > $out/repo/.git/HEAD
    echo 'A=1' > $out/.env
  '';
  allowed = pkgs.writeText "vleak-allowed-fixture" "token: ${allowedToken}\n";
  expired = pkgs.writeText "vleak-expired-fixture" expiredKey;
  clean = pkgs.writeText "vleak-clean" "nothing to see\n";

  allowlist = pkgs.writeText "vleak-allowlist.json" (builtins.toJSON {
    schema = 1;
    entries = [
      {
        rule = "github-pat";
        path = "^vleak-allowed-fixture$";
        reason = "VM test fixture";
        expires = "2099-01-01";
      }
      {
        rule = "private-key";
        path = "^vleak-expired-fixture$";
        reason = "VM test fixture, expired";
        expires = "2000-01-01";
      }
    ];
  });
in
  pkgs.testers.runNixOSTest {
    name = "vleak-vm";

    nodes.machine = {
      config,
      lib,
      ...
    }: {
      imports = [
        (features.feature ./default.nix)
        ../stig/profiles/test-host.nix
      ];

      options.vmtest.vleak = lib.mkOption {
        type = lib.types.bool;
        default = false;
      };

      config = {
        features.security.vleak = {
          enable = config.vmtest.vleak;
          interval = "2s";
          # Small, so the VM's store takes many passes.
          budget = "256M";
          inherit allowlist;
        };
        specialisation = lib.mkIf (!config.vmtest.vleak) {
          vleak.configuration.vmtest.vleak = true;
        };

        system.extraDependencies = [planted allowed expired clean];
        # The STIG's time sync against the VM's qemu default (as in the vwatch test).
        services.timesyncd.enable = lib.mkForce true;
        services.prometheus.exporters.node.enable = true;
        users.users.alice = {
          isNormalUser = true;
          uid = 1000;
        };
        environment.systemPackages = [pkgs.jq config.features.security.vleak.package];
        system.switch.enable = true;
        virtualisation.memorySize = 2048;
      };
    };

    testScript = ''
      import json

      dir = "/var/lib/prometheus-node-exporter-text"
      prom = f"{dir}/vleak.prom"
      report = f"{dir}/vleak.json"
      secrets = ${builtins.toJSON secrets}

      def gauge(name):
          return machine.succeed(f"grep '^{name} ' {prom} | cut -d' ' -f2").strip()

      def findings():
          return json.loads(machine.succeed(f"cat {report}"))["findings"]

      def found(rule, name, file):
          return [f for f in findings() if f["rule"] == rule and f["path"].endswith("-" + name) and f["file"] == file]

      machine.wait_for_unit("multi-user.target")
      machine.fail("systemctl cat vleak.service")
      base = machine.succeed("readlink -f /run/booted-system").strip()

      with subtest("switched in live: its own user, pass after pass until caught up"):
          machine.succeed(f"{base}/specialisation/vleak/bin/switch-to-configuration test")
          machine.wait_for_unit("vleak.service")
          t.assertEqual(machine.succeed("systemctl show -p User --value vleak").strip(), "vleak")
          machine.wait_until_succeeds(f"grep -q '^vleak_paths_pending 0$' {prom}", timeout=900)
          t.assertGreater(int(gauge("vleak_rules_loaded")), 200)
          passes = machine.succeed("journalctl -u vleak -o cat | grep -c '^vleak: scanning '").strip()
          t.assertGreater(int(passes), 2)

      with subtest("every planted credential is found, by rule, path and file"):
          for rule, name, file in [
              ("private-key", "vleak-planted", "etc/backup-key"),
              ("github-pat", "vleak-planted", "etc/config"),
              ("git-directory", "vleak-planted", "repo/.git/HEAD"),
              ("env-file", "vleak-planted", ".env"),
          ]:
              hits = found(rule, name, file)
              t.assertEqual(len(hits), 1, f"{rule} {file}")
              t.assertEqual(hits[0]["status"], "open")
              t.assertRegex(hits[0]["hash"], "^[0-9a-f]{12}$")
          t.assertEqual(found("github-pat", "vleak-allowed-fixture", "")[0]["status"], "allowlisted")
          t.assertEqual(found("private-key", "vleak-expired-fixture", "")[0]["status"], "expired")
          t.assertEqual(found("github-pat", "vleak-clean", ""), [])
          t.assertGreaterEqual(int(gauge("vleak_findings_open")), 5)
          t.assertGreaterEqual(int(gauge("vleak_findings_allowlisted")), 1)
          t.assertEqual(gauge("vleak_allowlist_expired"), "1")

      with subtest("no report, metric, state or journal line holds a secret"):
          machine.succeed("journalctl -u vleak -o cat > /tmp/vleak-journal")
          for s in secrets:
              machine.fail(f"grep -rqF '{s}' {dir} /var/lib/vleak /tmp/vleak-journal")
          # ...while the secrets are really in the store, where they were planted.
          machine.succeed(f"grep -qF '{secrets[0]}' ${planted}/etc/backup-key")

      with subtest("as a normal user: the metrics, and the CI gate"):
          machine.succeed(f"su - alice -c 'cat {prom} {report}' > /dev/null")
          out = machine.fail("su - alice -c 'vleak paths ${planted}' 2>&1")
          t.assertIn("open credential finding(s) in the store", out)
          for s in secrets:
              t.assertNotIn(s, out)
          machine.succeed("su - alice -c 'vleak paths ${clean}'")
          # A closure: the planted path is in the system's, so the system fails the gate.
          machine.fail(f"su - alice -c 'vleak paths --closure {base}' > /dev/null 2>&1")

      with subtest("as the service's own user: the store pass's state answers"):
          out = machine.fail("runuser -u vleak -- vleak paths --state /var/lib/vleak/state.sqlite ${planted} 2>&1")
          t.assertIn("1 already scanned by the store pass", out)
          t.assertIn("open credential finding(s)", out)
          t.assertEqual(machine.succeed("stat -c '%U %a' /var/lib/vleak").strip(), "vleak 755")

      with subtest("incremental: a path added later is scanned by the next pass"):
          late = "gh" + "p_" + "Q" * 6 + "${builtins.substring 0 30 (builtins.hashString "sha256" "vleak-vm-late")}"
          machine.succeed(f"echo 'token = \"{late}\"' > /tmp/vleak-late")
          path = machine.succeed("nix-store --add /tmp/vleak-late").strip()
          machine.wait_until_succeeds(f"jq -e '.findings[] | select(.path == \"{path}\" and .rule == \"github-pat\")' {report}", timeout=120)
          machine.fail(f"grep -rqF '{late[4:]}' {dir} /var/lib/vleak")

      with subtest("the memory budget: the unit's peak stays under its MemoryMax"):
          peak = int(machine.succeed("systemctl show -p MemoryPeak --value vleak").strip())
          cap = int(machine.succeed("systemctl show -p MemoryMax --value vleak").strip())
          t.assertLess(peak, cap)
          print(f"vleak MemoryPeak {peak} of MemoryMax {cap}")

      with subtest("switched out live, and back in with the state reused"):
          machine.succeed(f"{base}/bin/switch-to-configuration test")
          machine.fail("systemctl is-active vleak.service")
          machine.fail("systemctl cat vleak.service")
          machine.fail(f"test -e {prom}")
          machine.succeed(f"{base}/specialisation/vleak/bin/switch-to-configuration test")
          machine.wait_for_unit("vleak.service")
          machine.wait_until_succeeds(f"grep -q '^vleak_paths_pending 0$' {prom}", timeout=120)
          t.assertEqual(len(found("private-key", "vleak-planted", "etc/backup-key")), 1)
          t.assertEqual(gauge("vleak_paths_scanned"), "0")
    '';
  }
