# NixOS VM test for features/security/sops (#340): the canary secret on a fleet host's own
# configuration, under each of the two ways sops-nix installs secrets.
#
#   perl      muninn's configuration with userborn off (#437; mimir's path): the setupSecrets activation
#             script, the full STIG test-host set, /etc overlay
#   userborn  drakkar's configuration: the sops-install-secrets unit ordered before
#             sysinit.target (userborn turns useSystemdActivation on), /etc overlay
#
# The node is the host's configuration.nix through ../../nixos/etc-overlay/node.nix: every
# profile and feature the host enables, its real hardening included, with only disko left
# out. The node turns the /etc overlay back on (node.nix starts without it), because every
# fleet host runs it. Each host decrypts with its ed25519 ssh host key, which in the fleet
# is state: sshd generates it on the first boot and it lives in the overlay's upper layer.
#
# The fixture: sops-nix's own test key (an upstream test asset, not committed here) as the
# host key, and a sops JSON file encrypted to its age recipient at build time. The value
# is a test string, not a secret.
#
# What it asserts, in order:
#   1. first boot, as on a fresh install: no ed25519 host key exists when secrets are
#      installed, so the canary is absent, and the boot still completes;
#   2. the host key is planted as state (in /etc, so in the overlay's upper layer) and the
#      machine boots cold: the canary is decrypted before anything needs it, at the declared
#      path, owned by the operator with mode 0400, under /run/secrets.d (not the store);
#      the operator reads the right value, another user is refused;
#   3. a live switch OUT (the specialisation without the canary) and back IN, each probed
#      the same way; no unit has failed beyond the first boot's baseline;
#   4. the plaintext is in neither the sops manifest nor the encrypted file in the store.
#
#   nix build .#checks.x86_64-linux.sops-vm-perl       (and sops-vm-userborn)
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

  assets = inputs.sops-nix + "/pkgs/sops-install-secrets/test-assets";
  hostKey = assets + "/ssh-ed25519-key";
  hostKeyPub = assets + "/ssh-ed25519-key.pub";
  value = "sops-vm-test-canary-not-a-secret";

  # Encrypted to the fixture host key's age recipient, as secrets/hosts/<host>.json is to
  # the real one. Not reproducible (sops picks a fresh data key), which a test fixture
  # need not be.
  fixture =
    pkgs.runCommand "sops-vm-fixture.json" {
      nativeBuildInputs = [pkgs.sops pkgs.ssh-to-age];
    } ''
      recipient=$(ssh-to-age < ${hostKeyPub})
      printf '{"canary":"%s"}' ${value} \
        | sops encrypt --age "$recipient" --input-type json --output-type json /dev/stdin > $out
      grep -q 'ENC\[' $out
    '';
in
  assert lib.elem mode ["perl" "userborn"];
    pkgs.testers.runNixOSTest {
      name = "sops-vm-${mode}";
      inherit (host) node;

      nodes.machine = {lib, ...}: {
        imports = [host.module];
        # muninn runs userborn since #437; perl mode is its configuration with it off.
        features.nixos.users.userborn.enable = lib.mkIf (mode == "perl") (lib.mkForce false);

        # Every fleet host runs the overlay (over node.nix's mkOverride 60 false).
        features.nixos.etc-overlay.enable = lib.mkForce true;

        # No fleet cache from a VM: vpush (muninn) and vcache (drakkar) restart and fail on every
        # switch (vpush 243/CREDENTIALS, vcache without its tailnet address),
        # which would make switch-to-configuration exit 4 for a reason that is not sops'.
        features.nix.vpush.enable = lib.mkForce false;
        features.nix.vcache.enable = lib.mkForce false;

        features.security.sops.canary.enable = true;
        sops = {
          defaultSopsFile = lib.mkForce fixture;
          # The fixture is a build output; hashing it at evaluation would be IFD.
          validateSopsFiles = false;
        };

        # The live switch target without the canary: the feature on and inert.
        specialisation.off.configuration = {
          features.security.sops.canary.enable = lib.mkForce false;
        };
        system.switch.enable = true;
      };

      testScript = {nodes, ...}: let
        cfg = nodes.machine;
      in ''
        USER = "${user}"
        VALUE = "${value}"
        CANARY = "/run/secrets/canary"
        SYSTEMD = ${
          if cfg.sops.useSystemdActivation
          then "True"
          else "False"
        }
        UNIT = "sops-install-secrets.service"

        def failed_units():
            out = machine.succeed("systemctl list-units --failed --plain --no-legend --full")
            return {l.split()[0] for l in out.splitlines() if l.strip()}

        def check_canary(label):
            owner_mode = machine.succeed(f"stat -L -c '%U %a' {CANARY}").strip()
            assert owner_mode == f"{USER} 400", f"[{label}] owner/mode {owner_mode!r}"
            real = machine.succeed(f"realpath {CANARY}").strip()
            assert real.startswith("/run/secrets.d/"), f"[{label}] canary resolves to {real}"
            assert not real.startswith("/nix/store"), f"[{label}] canary is in the store: {real}"
            got = machine.succeed(f"runuser -u {USER} -- cat {CANARY}")
            assert got == VALUE, f"[{label}] the operator read the wrong value"
            machine.fail(f"runuser -u nobody -- cat {CANARY}")
            if SYSTEMD:
                machine.succeed(f"systemctl is-active {UNIT}")

        machine.start()
        machine.wait_for_unit("multi-user.target")

        with subtest("first boot: no host key when secrets are installed, the boot completes"):
            machine.fail(f"test -e {CANARY}")
            if SYSTEMD:
                state = machine.execute(f"systemctl is-failed {UNIT}")[1].strip()
                print(f"first boot: {UNIT} is {state}")
            baseline = failed_units() - {UNIT}
            print(f"first boot: failed units (baseline) {sorted(baseline)}")

        with subtest("the host key is planted as state, and a cold boot decrypts the canary"):
            machine.succeed("install -m 0600 -o root -g root ${hostKey} /etc/ssh/ssh_host_ed25519_key")
            machine.succeed("install -m 0644 -o root -g root ${hostKeyPub} /etc/ssh/ssh_host_ed25519_key.pub")
            machine.shutdown()
            machine.start()
            machine.wait_for_unit("multi-user.target")
            check_canary("cold boot")
            if SYSTEMD:
                # Ordered before sysinit.target: decrypted before any ordinary service starts.
                before = machine.succeed(f"systemctl show -p Before --value {UNIT}").split()
                assert "sysinit.target" in before, f"{UNIT} is not before sysinit.target: {before}"
            assert failed_units() <= baseline, f"new failed units: {failed_units() - baseline}"

        with subtest("live switch out of the canary"):
            machine.succeed("/run/booted-system/specialisation/off/bin/switch-to-configuration test")
            present = machine.execute(f"test -e {CANARY}")[0] == 0
            print(f"after switching out: canary {'still present (until reboot)' if present else 'gone'}")
            if present:
                # Still the operator's alone.
                machine.fail(f"runuser -u nobody -- cat {CANARY}")
            assert failed_units() <= baseline, f"new failed units: {failed_units() - baseline}"

        with subtest("live switch back in"):
            machine.succeed("/run/booted-system/bin/switch-to-configuration test")
            check_canary("switched in")
            assert failed_units() <= baseline, f"new failed units: {failed_units() - baseline}"

        with subtest("no plaintext in the store: the manifest and the encrypted file"):
            machine.succeed("test -r ${cfg.system.build.sops-nix-manifest} && test -r ${fixture}")
            machine.fail("grep -qF ${value} ${cfg.system.build.sops-nix-manifest} ${fixture}")
      '';
    }
