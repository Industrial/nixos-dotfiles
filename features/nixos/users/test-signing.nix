# NixOS VM test for store signing and an untrusted operator (#342, ADR-0007), on a fleet
# host's own configuration, under each of the two ways sops-nix decrypts:
#
#   perl      muninn's configuration with userborn off (#437): sops' activation script, the
#             STIG test-host set
#   userborn  drakkar's configuration: sops-install-secrets.service (systemd activation)
#
# The node is the host's configuration.nix through ../etc-overlay/node.nix, as in
# features/security/sops/test-operator-password.nix: its real hardening (STIG,
# allowed-users = @wheel plus the service users), with signing on and the operator still
# trusted, as a host has it after "signing on". The host's signing key is a test key made at
# build time and encrypted to sops-nix's own test host key, planted as the ed25519 host key.
#
# A second, local store on the node (/tmp/other, root's) stands in for another host: a path
# built there is unknown to the node's daemon, and `nix copy` sends it over ssh-ng as the
# operator, as deploy-rs, vpush and a fleet `nix copy` do.
#
# What it asserts, in order:
#   1. signing on, operator trusted: the key is decrypted root 0400 and named by the daemon's
#      fragment; the operator's local build carries the host's signature; the operator is
#      trusted, so an unsigned path is accepted (what makes trust root-equivalent);
#   2. live switch INTO operatorTrusted = false (nix-daemon restarts): the operator, vci and
#      vhealth are untrusted and still use the daemon; an unsigned path is refused, one
#      signed by a fleet key is accepted, one signed by a stranger's key is refused; the
#      operator's local builds still work and are signed;
#   3. live switch back OUT: trusted again, an unsigned path is accepted again;
#   4. the key missing when nix-daemon starts (moved away, as after a failed decryption):
#      no fragment, the operator's builds still succeed, unsigned, and the unit warns. The
#      counterfactual: secret-key-files naming a missing file fails every local build
#      (trace risk 1);
#   5. the key back and the daemon restarted: the fragment and the signatures return.
#
#   nix build .#checks.x86_64-linux.store-signing-vm-perl   (and -userborn)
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
  host = import ../etc-overlay/node.nix {inherit inputs hostname;};
  user = host.settings.username;
  sshKeys = import (pkgs.path + "/nixos/tests/ssh-keys.nix") pkgs;

  assets = inputs.sops-nix + "/pkgs/sops-install-secrets/test-assets";
  hostKey = assets + "/ssh-ed25519-key";
  hostKeyPub = assets + "/ssh-ed25519-key.pub";

  # Test-only keys, made at build time: the node's (encrypted to sops-nix's test host key,
  # as a host's own is to its host key), a fleet peer's, and a stranger's.
  fixture =
    pkgs.runCommand "store-signing-fixture" {
      nativeBuildInputs = [pkgs.nix pkgs.sops pkgs.ssh-to-age pkgs.jq];
    } ''
      mkdir $out
      export HOME=$TMPDIR
      for k in machine peer stranger; do
        nix --extra-experimental-features nix-command key generate-secret --key-name vm-$k-1 > $out/$k.sec
        nix --extra-experimental-features nix-command key convert-secret-to-public < $out/$k.sec > $out/$k.pub
      done
      recipient=$(ssh-to-age < ${hostKeyPub})
      jq -n --rawfile k $out/machine.sec '{"nix-store-signing-key": $k}' \
        | sops encrypt --age "$recipient" --input-type json --output-type json /dev/stdin > $out/secrets.json
      grep -q 'ENC\[' $out/secrets.json
      rm $out/machine.sec
    '';

  # A build that needs only bash: `nix-build drv.nix --argstr tag x`.
  drv = pkgs.writeText "store-signing-test-drv.nix" ''
    {tag}: let
      bash = builtins.storePath "${pkgs.bash}";
    in
      derivation {
        name = "store-signing-''${tag}";
        system = builtins.currentSystem;
        builder = "''${bash}/bin/bash";
        args = ["-c" "echo ''${tag} > $out"];
      }
  '';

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
      name = "store-signing-vm-${mode}";
      globalTimeout = 2400;
      inherit (host) node;

      nodes.machine = {
        config,
        lib,
        ...
      }: {
        imports = [host.module];
        # muninn runs userborn since #437; perl mode is its configuration with it off (its
        # rollback), so the activation-script path keeps the STIG test-host set.
        features.nixos.users.userborn.enable = lib.mkIf (mode == "perl") (lib.mkForce false);

        features.nixos.etc-overlay.enable = lib.mkForce true;
        # No fleet cache from a VM.
        features.nix.vpush.enable = lib.mkForce false;
        features.nix.vcache.enable = lib.mkForce false;
        # The host's own secrets are encrypted to its real host key, which the VM lacks.
        features.security.sops.canary.enable = lib.mkForce false;
        features.security.sops.operatorPassword.enable = lib.mkForce false;
        features.monitoring.grafana.enable = lib.mkForce false;
        # vci keeps its account and its allowed-users entry (probed below), but builds nothing.
        systemd.services.vci.wantedBy = lib.mkIf config.features.nix.vci.enable (lib.mkForce []);

        # Signing on, operator trusted: the host after "signing on" (#342, step 4), also on a
        # host whose configuration has already untrusted the operator.
        features.hardening.operatorTrusted = lib.mkForce true;
        features.hardening.storeSigning = {
          enable = true;
          publicKeys = lib.mkForce (map (k: lib.removeSuffix "\n" (builtins.readFile "${fixture}/${k}.pub")) ["machine" "peer"]);
        };
        features.security.sops.storeSigningKey.sopsFile = "${fixture}/secrets.json";
        sops.validateSopsFiles = false;

        users.users.${user}.openssh.authorizedKeys.keys = [sshKeys.snakeOilEd25519PublicKey];
        users.users.root.hashedPasswordFile = lib.mkForce null;
        environment.etc."signing-test/drv.nix".source = drv;
        system.extraDependencies = [pkgs.bash];

        system.activationScripts = lib.mkIf (!config.sops.useSystemdActivation) {
          plantTestHostKey = lib.stringAfter ["specialfs"] plantKey;
          setupSecrets.deps = ["plantTestHostKey"];
        };
        systemd.services.plant-test-host-key = lib.mkIf config.sops.useSystemdActivation {
          wantedBy = ["sops-install-secrets.service"];
          before = ["sops-install-secrets.service"];
          unitConfig.DefaultDependencies = false;
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
          };
          script = plantKey;
        };

        specialisation = {
          # The ticket's end state: the operator out of trusted-users. The only one: each
          # specialisation is another evaluation of the host (node.nix's memory budget).
          untrusted.configuration.features.hardening.operatorTrusted = lib.mkOverride 40 false;
        };
        system.switch.enable = true;
      };

      testScript = {nodes, ...}: let
        cfg = nodes.machine;
        pyBool = b:
          if b
          then "True"
          else "False";
      in ''
        USER = "${user}"
        KEY = "${cfg.features.hardening.storeSigning.secretKeyFile}"
        FRAGMENT = "/run/nix-signing/nix.conf"
        MACHINE_PUB = open("${fixture}/machine.pub").read().strip()
        MACHINE_NAME = MACHINE_PUB.split(":")[0]
        HAS_VCI = ${pyBool (cfg.users.users ? vci)}
        HAS_VHEALTH = ${pyBool (cfg.users.users ? vhealth)}
        key = "/root/operator-key"
        sshopts = (
            f"-i {key} -o BatchMode=yes -o StrictHostKeyChecking=no "
            "-o UserKnownHostsFile=/dev/null -o IdentitiesOnly=yes"
        )
        remote = f"ssh-ng://{USER}@localhost?remote-program=/run/current-system/sw/bin/nix-daemon"
        tags = [0]


        def tag():
            tags[0] += 1
            return f"t{tags[0]}"


        def activate(path, label):
            rc, out = machine.execute(f"{path}/bin/switch-to-configuration test 2>&1")
            print(f"[{label}] switch exit={rc}\n{out}")
            return rc


        def as_user(u, cmd):
            return f"runuser -u {u} -- {cmd}"


        def trusted(u):
            out = machine.succeed(as_user(u, "nix --extra-experimental-features nix-command store info --store daemon 2>&1"))
            print(f"store info as {u}: {out.strip()}")
            assert "Trusted: " in out, out
            return "Trusted: 1" in out


        def local_build(t):
            return machine.succeed(as_user(USER, f"nix-build /etc/signing-test/drv.nix --argstr tag {t} --no-out-link")).strip().splitlines()[-1]


        def sigs(path):
            return machine.succeed(f"nix --extra-experimental-features nix-command path-info --sigs {path}")


        def other_build(t):
            # A store the node's daemon does not know: root's local store under /tmp/other.
            # Root's own build would read nix.conf's fragment and sign with the host's key, so
            # the other store signs with nothing: its paths arrive unsigned unless copy() signs.
            return machine.succeed(
                f"nix-build --store /tmp/other --option secret-key-files \"\" /etc/signing-test/drv.nix --argstr tag {t} --no-out-link"
            ).strip().splitlines()[-1]


        def copy(path, signer=None):
            assert f"{MACHINE_NAME}:" not in machine.succeed(
                f"nix --extra-experimental-features nix-command path-info --store /tmp/other --sigs {path}"
            )
            if signer:
                machine.succeed(
                    f"nix --extra-experimental-features nix-command store sign --store /tmp/other -k ${fixture}/{signer}.sec {path}"
                )
            return machine.execute(
                f"NIX_SSHOPTS='{sshopts}' nix --extra-experimental-features nix-command copy --no-check-sigs "
                f"--from /tmp/other --to '{remote}' {path} 2>&1"
            )


        def valid(path):
            return machine.execute(f"nix-store --check-validity {path}")[0] == 0


        machine.wait_for_unit("multi-user.target")
        machine.wait_for_unit("sshd.service")
        machine.succeed(f"install -m 600 ${sshKeys.snakeOilEd25519PrivateKey} {key}")
        base = machine.succeed("readlink -f /run/current-system").strip()
        # bash in the other store, so builds there need nothing else.
        machine.succeed("nix --extra-experimental-features nix-command copy --no-check-sigs --to /tmp/other ${pkgs.bash}")

        # 1. Signing on, operator trusted.
        with subtest("[signed] the key is root's, 0400, and the daemon's fragment names it"):
            assert machine.succeed(f"stat -L -c '%U %a' {KEY}").strip() == "root 400"
            assert machine.succeed(f"cat {FRAGMENT}").strip() == f"secret-key-files = {KEY}"
            machine.fail(as_user(USER, f"cat {KEY}"))
            assert KEY in machine.succeed("nix --extra-experimental-features nix-command config show secret-key-files")

        with subtest("[signed] the operator's local build carries the host's signature"):
            out = local_build(tag())
            assert f"{MACHINE_NAME}:" in sigs(out), sigs(out)

        with subtest("[signed] trusted operator: an unsigned path is accepted"):
            assert trusted(USER)
            p = other_build(tag())
            rc, out = copy(p)
            assert rc == 0 and valid(p), out

        # 2. Into operatorTrusted = false.
        with subtest("[untrusted] switch in: nix-daemon restarts, nobody but root is trusted"):
            assert activate(f"{base}/specialisation/untrusted", "untrusted") == 0
            assert USER not in machine.succeed("nix --extra-experimental-features nix-command config show trusted-users").split()
            assert not trusted(USER)
            if HAS_VCI:
                assert not trusted("vci")
            if HAS_VHEALTH:
                assert not trusted("vhealth")
                machine.succeed("systemctl is-active vhealth.service")

        with subtest("[untrusted] an unsigned path is refused"):
            p = other_build(tag())
            rc, out = copy(p)
            assert rc != 0 and not valid(p), out
            assert "signature" in out, out

        with subtest("[untrusted] a path signed by a fleet key is accepted"):
            p = other_build(tag())
            rc, out = copy(p, "peer")
            assert rc == 0 and valid(p), out

        with subtest("[untrusted] a path signed by a stranger's key is refused"):
            p = other_build(tag())
            rc, out = copy(p, "stranger")
            assert rc != 0 and not valid(p), out

        with subtest("[untrusted] the operator still builds, signed by the host"):
            out = local_build(tag())
            assert f"{MACHINE_NAME}:" in sigs(out), sigs(out)

        # 3. Back out.
        with subtest("[trusted again] switch out: the operator is trusted, unsigned is accepted"):
            assert activate(base, "out") == 0
            assert trusted(USER)
            p = other_build(tag())
            rc, out = copy(p)
            assert rc == 0 and valid(p), out

        # 4. The key missing when the daemon starts (as after a failed decryption).
        with subtest("[nokey] the daemon starts without the fragment; builds succeed, unsigned"):
            machine.succeed(f"mv {KEY} /root/key.away")
            machine.succeed("systemctl restart nix-daemon.service")
            machine.fail(f"test -e {FRAGMENT}")
            machine.succeed("journalctl -u nix-signing-conf.service -o cat | grep -q 'WARNING: .* is missing or empty'")
            out = local_build(tag())
            assert f"{MACHINE_NAME}:" not in sigs(out), sigs(out)

        with subtest("[nokey] counterfactual: secret-key-files naming a missing file fails a build"):
            rc, out = machine.execute(
                "nix-build --store local --option secret-key-files /run/no-such-dir/key "
                f"/etc/signing-test/drv.nix --argstr tag {tag()} --no-out-link 2>&1"
            )
            print(out)
            assert rc != 0, out

        # 5. The key back.
        with subtest("[signed again] the key returns: the fragment and the signatures return"):
            machine.succeed(f"mv /root/key.away {KEY}")
            machine.succeed("systemctl restart nix-daemon.service")
            assert machine.succeed(f"cat {FRAGMENT}").strip() == f"secret-key-files = {KEY}"
            out = local_build(tag())
            assert f"{MACHINE_NAME}:" in sigs(out), sigs(out)
      '';
    }
