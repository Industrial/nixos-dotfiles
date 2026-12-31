# NixOS VM test for features.security.sops.operatorPassword (#341): the operator's login
# password hash from sops, on a fleet host's own configuration, under each of the two ways
# users are written.
#
#   perl      muninn's configuration with userborn off (#437): update-users-groups.pl, setupSecretsForUsers as an
#             activation script, the STIG test-host set (pam_faillock, pwquality), /etc overlay
#   userborn  drakkar's configuration: userborn, sops-install-secrets-for-users as a unit,
#             /etc overlay
#
# The node is the host's configuration.nix through ../../nixos/etc-overlay/node.nix, as in
# ./test.nix. The secret is a test-only yescrypt hash of a test-only password, encrypted at
# build time to sops-nix's own test key; neither is the owner's. The test key is planted as
# the ed25519 host key before secrets are installed on the first boot: an enrolled fresh
# install (docs/runbooks/secrets.md, "Fresh install").
#
# What it asserts, in order:
#   1. fresh install: the operator's shadow hash is the sops hash; the sops password logs in
#      at a console, "test" is refused; root is locked; key SSH and `sudo -n` work; the secret
#      is root's, under /run/secrets-for-users.d, not in the store;
#   2. an installed host whose operator has set their own password with `passwd`: a live
#      switch OUT of the feature and back IN. perl keeps the operator's hash both times
#      (mutable users); userborn keeps it going out and writes the sops hash coming in;
#   3. decryption fails (the host key is no recipient, as after a re-key gone wrong): a cold
#      boot, then an account created while the secret is missing. What each manager does is
#      asserted; key SSH and sudo, the way back in, keep working while an entry exists.
#
#   nix build .#checks.x86_64-linux.operator-password-vm-perl   (and -userborn)
{
  pkgs,
  inputs,
  mode,
}: let
  inherit (inputs.nixpkgs) lib;
  hostname =
    {
      perl = "muninn";
      userborn = "drakkar";
    }
    .${
      mode
    };
  host = import ../../nixos/etc-overlay/node.nix {inherit inputs hostname;};
  user = host.settings.username;
  sshKeys = import (pkgs.path + "/nixos/tests/ssh-keys.nix") pkgs;

  assets = inputs.sops-nix + "/pkgs/sops-install-secrets/test-assets";
  hostKey = assets + "/ssh-ed25519-key";
  hostKeyPub = assets + "/ssh-ed25519-key.pub";

  # Test-only, compliant with the test host's pwquality, so `passwd` would take them too.
  sopsPassword = "Sops-VM-operator-9vK#mQ2!";
  ownPassword = "Own-choice-4Ns@xLp7$Wz";

  # The hash is made at build time (yescrypt, a fresh salt), so no hash is committed.
  fixture =
    pkgs.runCommand "operator-password-fixture" {
      nativeBuildInputs = [pkgs.sops pkgs.ssh-to-age pkgs.mkpasswd pkgs.jq];
    } ''
      mkdir $out
      printf '%s\n' '${sopsPassword}' | mkpasswd --method=yescrypt --stdin > $out/hash
      grep -q '^\$y\$' $out/hash
      recipient=$(ssh-to-age < ${hostKeyPub})
      jq -n --rawfile h $out/hash '{"operator-password-hash": ($h | rtrimstr("\n"))}' \
        | sops encrypt --age "$recipient" --input-type json --output-type json /dev/stdin > $out/secrets.json
      grep -q 'ENC\[' $out/secrets.json
    '';

  # Install the test key as the host key if there is none yet: on the first boot this runs
  # before secrets are installed, as an enrolled host key would already be there.
  plantKey = ''
    if [ ! -e /etc/ssh/ssh_host_ed25519_key ]; then
      mkdir -p /etc/ssh
      install -m 0600 ${hostKey} /etc/ssh/ssh_host_ed25519_key
      install -m 0644 ${hostKeyPub} /etc/ssh/ssh_host_ed25519_key.pub
    fi
  '';
in
  assert lib.elem mode ["perl" "userborn"];
    pkgs.testers.runNixOSTest {
      name = "operator-password-vm-${mode}";
      globalTimeout = 2400;
      inherit (host) node;

      nodes.machine = {
        config,
        lib,
        ...
      }: {
        imports = [host.module];
        # muninn runs userborn since #437; perl mode is its configuration with it off.
        features.nixos.users.userborn.enable = lib.mkIf (mode == "perl") (lib.mkForce false);

        features.nixos.etc-overlay.enable = lib.mkForce true;
        # As in ./test.nix: no fleet cache from a VM.
        features.nix.vpush.enable = lib.mkForce false;
        features.nix.vcache.enable = lib.mkForce false;

        # The host's own secrets are encrypted to its real host key, which the VM does not
        # have; they would fail to decrypt and fail their consumers, for no reason of this test's.
        features.security.sops.canary.enable = lib.mkForce false;
        features.monitoring.grafana.enable = lib.mkForce false;

        features.security.sops.operatorPassword = {
          enable = true;
          sopsFile = "${fixture}/secrets.json";
        };
        # The fixture is a build output; hashing it at evaluation would be IFD.
        sops.validateSopsFiles = false;

        # A test key for the operator (the fleet's enrolled keys have no private half here).
        users.users.${user}.openssh.authorizedKeys.keys = [sshKeys.snakeOilPublicKey];
        # The test instrumentation gives root an empty password; root carries what the host declares.
        users.users.root.hashedPasswordFile = lib.mkForce null;

        system.activationScripts = lib.mkIf (!config.sops.useSystemdActivation) {
          plantTestHostKey = lib.stringAfter ["specialfs"] plantKey;
          setupSecretsForUsers = lib.mkIf config.features.security.sops.operatorPassword.enable {
            deps = ["plantTestHostKey"];
          };
        };
        systemd.services.plant-test-host-key = lib.mkIf config.sops.useSystemdActivation {
          wantedBy = ["sops-install-secrets-for-users.service"];
          before = ["sops-install-secrets-for-users.service"];
          unitConfig.DefaultDependencies = false;
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
          };
          script = plantKey;
        };

        # The live switch target: the feature off, the host otherwise unchanged.
        specialisation.off.configuration = {
          features.security.sops.operatorPassword.enable = lib.mkForce false;
        };
        system.switch.enable = true;
      };

      testScript = {nodes, ...}: let
        cfg = nodes.machine;
      in ''
        ${import ../stig/tests/vm/console.nix}

        USER = "${user}"
        MODE = "${mode}"
        SOPS_PW = "${sopsPassword}"
        OWN_PW = "${ownPassword}"
        SOPS_HASH = open("${fixture}/hash").read().strip()
        SECRET = "${cfg.sops.secrets.operator-password-hash.path}"
        FOR_USERS = "sops-install-secrets-for-users.service"
        key = "/root/operator-key"
        ssh = (
            f"ssh -n -i {key} -o BatchMode=yes -o StrictHostKeyChecking=no "
            f"-o UserKnownHostsFile=/dev/null -o IdentitiesOnly=yes {USER}@localhost"
        )
        tty = [1]


        def next_tty():
            tty[0] += 1
            return tty[0]


        def shadow(name):
            rc, out = machine.execute(f"getent shadow {name}")
            return out.strip().split(":")[1] if rc == 0 else None


        def failed_units():
            out = machine.succeed("systemctl list-units --failed --plain --no-legend --full")
            return sorted(l.split()[0] for l in out.splitlines() if l.strip())


        def way_back_in(label):
            with subtest(f"[{label}] key SSH and passwordless sudo"):
                assert machine.succeed(f"{ssh} id -un").strip() == USER
                assert machine.succeed(f"{ssh} sudo -n id -u").strip() == "0"


        def root_locked(label):
            with subtest(f"[{label}] root is locked"):
                h = shadow("root")
                assert h is not None and h.startswith("!"), f"root hash is {h!r}"


        def activate(path, label):
            rc, out = machine.execute(f"{path}/bin/switch-to-configuration test 2>&1")
            print(f"[{label}] switch exit={rc}\n{out}")
            return rc


        machine.wait_for_unit("multi-user.target")
        # Kernel messages on the console would land on top of a login prompt.
        machine.succeed("dmesg -n 1")
        machine.wait_for_unit("sshd.service")
        machine.succeed(f"install -m 600 ${sshKeys.snakeOilPrivateKey} {key}")
        base = machine.succeed("readlink -f /run/current-system").strip()

        # 1. Fresh install, host key enrolled.
        with subtest("[fresh] the operator's hash is the one from sops"):
            assert shadow(USER) == SOPS_HASH, f"operator hash is {shadow(USER)!r}"
            assert machine.succeed(f"stat -L -c '%U %a' {SECRET}").strip() == "root 400"
            real = machine.succeed(f"realpath {SECRET}").strip()
            assert real.startswith("/run/secrets-for-users.d/"), real
            machine.fail(f"runuser -u {USER} -- cat {SECRET}")
            if MODE == "userborn":
                machine.succeed(f"systemctl is-active {FOR_USERS}")
                before = machine.succeed(f"systemctl show -p Before --value {FOR_USERS}").split()
                assert "userborn.service" in before, f"{FOR_USERS} is not before userborn: {before}"
                machine.succeed("systemctl is-active userborn.service lock-root-password.service")
            else:
                machine.fail("journalctl -b -o cat | grep -q 'password file .* does not exist'")
            print("failed units:", failed_units())

        with subtest("[fresh] console: the sops password logs in, 'test' is refused"):
            refused(next_tty(), USER, "test")
            accepted(next_tty(), USER, SOPS_PW)

        root_locked("fresh")
        way_back_in("fresh")

        # 2. Installed host: the operator's own password survives the switch (perl), or the
        # sops value is authoritative (userborn).
        machine.succeed(f"echo '{USER}:{OWN_PW}' | chpasswd")
        own_hash = shadow(USER)
        assert own_hash not in (None, SOPS_HASH)

        with subtest("[installed] switch out of the feature: the operator's hash is kept"):
            assert activate(f"{base}/specialisation/off", "out") == 0
            assert shadow(USER) == own_hash, f"switching out changed the hash to {shadow(USER)!r}"

        with subtest("[installed] switch back in"):
            assert activate(base, "in") == 0
            got = shadow(USER)
            if MODE == "perl":
                assert got == own_hash, f"perl changed an existing hash to {got!r}"
                accepted(next_tty(), USER, OWN_PW)
            else:
                assert got == SOPS_HASH, f"userborn left {got!r}, not the sops hash"
                accepted(next_tty(), USER, SOPS_PW)
            current = got

        root_locked("installed")
        way_back_in("installed")

        # 3. Decryption fails: the host key is no longer a recipient.
        with subtest("[undecryptable] cold boot with a host key that is no recipient"):
            machine.succeed("rm -f /etc/ssh/ssh_host_ed25519_key /etc/ssh/ssh_host_ed25519_key.pub")
            machine.succeed("ssh-keygen -q -t ed25519 -N ''' -f /etc/ssh/ssh_host_ed25519_key")
            machine.shutdown()
            machine.start()
            machine.wait_for_unit("multi-user.target")
            machine.succeed("dmesg -n 1")
            machine.fail(f"test -e {SECRET}")
            print("failed units:", failed_units())
            if MODE == "userborn":
                print(machine.execute(f"systemctl status {FOR_USERS} userborn.service 2>&1 | tail -n 30")[1])
            else:
                print(machine.succeed("journalctl -b -o cat | grep -iE 'secrets for users|password file|sops' || true"))
            got = shadow(USER)
            print(f"operator hash after the failed boot: {got!r}")
            assert got == current, "an existing operator hash changed when decryption failed"

        root_locked("undecryptable")
        way_back_in("undecryptable")

        with subtest("[undecryptable] an account created while the secret is missing"):
            # The operator's shadow entry removed, as for an account not created yet.
            machine.succeed(f"sed -i '/^{USER}:/d' /etc/shadow")
            rc = activate(base, "create")
            got = shadow(USER)
            print(f"activation exit={rc}; operator hash: {got!r}")
            assert got != SOPS_HASH
            if MODE == "perl":
                # Created; locked, or the old initial hash while one is still declared.
                assert got is not None, "perl did not create the operator's entry"
            else:
                # userborn cannot read hashedPasswordFile and writes nothing (ADR-0013).
                assert rc != 0, "activation succeeded although userborn cannot read the hash"
            root_locked("created")
      '';
    }
