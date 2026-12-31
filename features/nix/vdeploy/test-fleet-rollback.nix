# `fleet rollback` (#256): the runtime rollback of a vdeploy host that needs neither deploy-rs
# nor vdeploy, run by the operator over ssh against a hardened host:
#
#   nix build .#checks.x86_64-linux.vdeploy-fleet-rollback-vm
#
#   mimir    the host: vdeploy deploy mode, vhealth, the restricted daemon (allowed-users =
#            @wheel, as on every host), the real STIG base-safe profile (mimir's: auditd,
#            AppArmor, require-sigs, UMASK 077, wheelNeedsPassword), the real ssh feature and
#            operator-ssh (tom's NOPASSWD rule, as on the fleet), and vswitch's real wrapper.
#   drakkar  the operator: tom with an ed25519 key, operator-ssh's real client block, and
#            this repository's bin/fleet.
#
# Generations are specialisations of the boot generation: `good` and `newer` change the web
# page, and each has a probe that expects its own page.
#
# Covered (tom on mimir, a store query through the daemon and the web page, after every
# switch):
#   1. vdeploy deploys `good` (the commit the rollback will leave);
#   2. vdeploy is killed: its service stopped and kept from starting (a runtime drop-in, as
#      the runbook says), its binary replaced by `false` (a bind mount);
#   3. `fleet rollback mimir`, as tom on drakkar: mimir runs the boot generation again, the
#      boot default moved with it, and `good` is marked bad in vdeploy's ledger;
#   4. a second `fleet rollback mimir` finds no generation that is neither running nor bad,
#      says so, and changes nothing;
#   5. what happens next: vdeploy restored, main's head (`good`) is refused, no switch; a
#      newer commit (`newer`) is deployed as usual;
#   6. by number, out and in again: `fleet rollback mimir <good's generation>` (its mark goes,
#      the one left is marked), then `fleet rollback mimir <newer's generation>`.
{pkgs}: let
  inherit (pkgs) busybox;
  keys = import "${pkgs.path}/nixos/tests/ssh-keys.nix" pkgs;

  settingsFor = hostname: {
    inherit hostname;
    username = "tom";
    userdir = "/home/tom";
    system = "x86_64-linux";
    stateVersion = "24.11";
  };

  fleet = pkgs.runCommand "fleet" {} ''
    install -Dm755 ${../../../bin/fleet} $out/bin/fleet
  '';

  tom = {
    isNormalUser = true;
    uid = 1000;
    extraGroups = ["wheel"];
    openssh.authorizedKeys.keys = [keys.snakeOilEd25519PublicKey];
  };

  fleetNode = hostname: {
    imports = [../../network/ssh/default.nix ../../fleet/operator-ssh.nix];
    _module.args.settings = settingsFor hostname;
    networking.hostName = hostname;
    users.users.tom = tom;
    services.sshguard.whitelist = ["192.168.0.0/16"];
  };
in
  pkgs.testers.runNixOSTest {
    name = "vdeploy-fleet-rollback-vm";

    nodes.mimir = {
      config,
      lib,
      ...
    }: let
      inherit (config.vmtest) gen;
    in {
      imports = [
        (fleetNode "mimir")
        ./default.nix
        ../vhealth/default.nix
        ../../cli/vswitch/default.nix
        ../../security/stig/profiles/base-safe.nix
      ];

      options.vmtest.gen = lib.mkOption {
        type = lib.types.enum ["base" "good" "newer"];
        default = "base";
      };

      config = {
        # qemu-vm turns timesyncd off; base-safe's V-268151 turns it on. The control wins here.
        services.timesyncd.enable = lib.mkForce true;
        system.switch.enable = true;
        features.nix.vdeploy = {
          mode = "deploy";
          url = "/srv/nothing";
          interval = "1h";
          healthWindow = "10s";
          dotfiles.enable = false;
        };
        nix.settings.allowed-users = ["@wheel"];
        features.nix.vhealth.restrictedNixUsers = true;
        # The ssh feature's probe dials mimir's tailnet address (common/fleet.nix), which
        # the test network does not have.
        features.nix.vhealth.probes.sshd.host = lib.mkForce "127.0.0.1";

        environment.etc."web/index.html".text = "${gen}\n";
        systemd.services.web = {
          wantedBy = ["multi-user.target"];
          serviceConfig.ExecStart = "${busybox}/bin/httpd -f -p 127.0.0.1:8080 -h /etc/web";
        };
        features.nix.vhealth = {
          interval = "5s";
          probes.web = {
            type = "http";
            url = "http://127.0.0.1:8080/index.html";
            bodyContains = gen;
            timeout = 2000;
          };
        };

        nix.settings.experimental-features = ["nix-command"];
        services.prometheus.exporters.node.enable = true;
        environment.systemPackages = [pkgs.curl pkgs.jq];
        virtualisation = {
          memorySize = 2048;
          cores = 2;
        };

        specialisation = lib.mkIf (gen == "base") {
          good.configuration.vmtest.gen = "good";
          newer.configuration.vmtest.gen = "newer";
        };
      };
    };

    nodes.drakkar = {
      imports = [(fleetNode "drakkar")];
      environment.systemPackages = [fleet];
    };

    testScript = {nodes, ...}: let
      base = nodes.mimir.system.build.toplevel;
    in ''
      import json

      KEY = "${keys.snakeOilEd25519PrivateKey}"
      base = "${base}"
      m = mimir

      def gen(name):
          return m.succeed(f"readlink -f {base}/specialisation/{name}").strip()

      def current():
          return m.succeed("readlink -f /run/current-system").strip()

      def profile():
          return m.succeed("readlink -f /nix/var/nix/profiles/system").strip()

      def number(toplevel):
          for line in m.succeed("cd /nix/var/nix/profiles && for l in system-*-link; do echo \"$l $(readlink -f $l)\"; done").splitlines():
              link, path = line.split()
              if path == toplevel:
                  n = link.split("-")[1]
          return n

      def marked(toplevel):
          return m.execute(f"test -e /var/lib/vdeploy/bad/$(basename {toplevel})")[0] == 0

      def last():
          return json.loads(m.succeed("cat /var/lib/vdeploy/last.json"))

      def non_root(page):
          m.succeed("timeout 60 su - tom -c 'nix-store --store daemon -q --hash /run/current-system'")
          body = m.succeed("timeout 30 su - tom -c 'curl -sf http://127.0.0.1:8080/index.html'").strip()
          t.assertEqual(body, page)

      def fleet(args):
          rc, out = drakkar.execute(f"runuser -u tom -- fleet rollback {args} 2>&1")
          print(f"fleet rollback {args}: rc={rc}\n{out}")
          return rc, out

      start_all()
      m.wait_for_unit("multi-user.target")
      m.wait_for_unit("vdeploy.service")
      m.wait_for_unit("web.service")
      m.wait_for_unit("sshd.service")
      drakkar.wait_for_unit("multi-user.target")
      drakkar.succeed("install -d -m 700 -o tom -g users /home/tom/.ssh")
      drakkar.succeed(f"install -m 600 -o tom -g users {KEY} /home/tom/.ssh/id_ed25519")
      t.assertEqual(current(), base)
      # The installed generation (system-1-link), as on a host: an installer writes it.
      if m.execute("test -e /nix/var/nix/profiles/system")[0] != 0:
          m.succeed(f"nix-env -p /nix/var/nix/profiles/system --set {base}")
      non_root("base")
      good, newer = gen("good"), gen("newer")

      with subtest("vdeploy deploys good: the commit the rollback leaves"):
          m.succeed(f"vdeploy-apply {good}")
          t.assertEqual((current(), profile()), (good, good))
          non_root("good")

      with subtest("vdeploy is dead: stopped, kept from starting, its binary false"):
          vdeploy = m.succeed("readlink -f $(command -v vdeploy)").strip()
          m.succeed("systemctl stop vdeploy.service")
          # The runbook's way to keep a broken vdeploy down (docs/runbooks/fleet-deploy.md):
          # a runtime drop-in whose condition never holds. A switch starts vdeploy.service
          # again (it is wanted by multi-user.target), and a vdeploy that fails then is a
          # failed unit, which makes switch-to-configuration exit 4 and the apply roll back.
          m.succeed("mkdir -p /run/systemd/system/vdeploy.service.d")
          m.succeed("printf '[Unit]\\nConditionPathExists=/vdeploy-is-down\\n' > /run/systemd/system/vdeploy.service.d/down.conf")
          m.succeed("systemctl daemon-reload")
          m.succeed(f"mount --bind ${pkgs.coreutils}/bin/false {vdeploy}")
          m.fail("vdeploy --help")
          m.fail("vdeploy-apply")
          m.fail("systemctl is-active vdeploy.service")

      with subtest("fleet rollback mimir, as the operator: the boot generation runs again"):
          rc, out = fleet("mimir")
          t.assertEqual(rc, 0, out)
          t.assertEqual((current(), profile()), (base, base))
          t.assertTrue(marked(good))
          t.assertIn("left by fleet rollback (tom", m.succeed(f"cat /var/lib/vdeploy/bad/$(basename {good})"))
          t.assertFalse(marked(base))
          l = last()
          t.assertEqual((l["result"], l["toplevel"], l["prev"]), ("switched", base, good), l)
          m.succeed("journalctl -u vdeploy-apply -o cat | grep -q .")
          non_root("base")

      with subtest("nothing older that is neither running nor bad: refused, nothing changes"):
          rc, out = fleet("mimir")
          t.assertNotEqual(rc, 0, out)
          t.assertIn("no earlier generation", out)
          t.assertEqual(current(), base)
          non_root("base")

      with subtest("vdeploy back: main's head is refused, a newer commit deploys"):
          m.fail("systemctl is-active vdeploy.service")
          m.succeed(f"umount {vdeploy}")
          m.succeed("rm -r /run/systemd/system/vdeploy.service.d && systemctl daemon-reload")
          m.succeed("systemctl start vdeploy.service")
          m.wait_for_unit("vdeploy.service")
          m.fail(f"vdeploy-apply {good}")
          l = last()
          t.assertEqual(l["result"], "refused", l)
          t.assertIn("marked bad", l["reason"])
          t.assertEqual(current(), base)
          non_root("base")
          m.succeed(f"vdeploy-apply {newer}")
          t.assertEqual((current(), profile()), (newer, newer))
          non_root("newer")

      with subtest("by number, out and in again"):
          n_good, n_newer = number(good), number(newer)
          rc, out = fleet(f"mimir {n_good}")
          t.assertEqual(rc, 0, out)
          t.assertIn("the mark goes", out)
          t.assertEqual((current(), profile()), (good, good))
          t.assertEqual((marked(good), marked(newer)), (False, True))
          non_root("good")
          rc, out = fleet(f"mimir {n_newer}")
          t.assertEqual(rc, 0, out)
          t.assertEqual((current(), profile()), (newer, newer))
          t.assertEqual((marked(newer), marked(good)), (False, True))
          non_root("newer")
          rc, out = fleet(f"mimir {n_newer}")
          t.assertEqual(rc, 0, out)
          t.assertIn("already running", out)
          rc, out = fleet("mimir nope")
          t.assertNotEqual(rc, 0, out)
    '';
  }
