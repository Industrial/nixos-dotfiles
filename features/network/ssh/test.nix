# features.network.ssh.modernOnly (#350), switched into and out of two running fleet nodes:
#
#   nix build .#checks.x86_64-linux.ssh-pq-vm
#
#   drakkar  the real ssh feature and operator-ssh (drakkar's shape: nixpkgs Ciphers/MACs)
#   mimir    the same plus the STIG base-safe profile (mimir's and muninn's shape: CTR
#            ciphers, non-ETM MACs from V-268089/V-268157)
#
# Both boot WITHOUT the restriction; the `modern` specialisation turns it on and is switched
# into live (switch-to-configuration test restarts sshd, as a deploy does), then out again.
# The operator is tom with an ed25519 key, logging in through operator-ssh's real client
# block (`ssh mimir`: User, IdentitiesOnly, IdentityFile ~/.ssh/id_ed25519, accept-new).
#
# Covered, on mimir unless said otherwise:
#   1. before: the operator logs in and negotiates ML-KEM; a classical-only client still
#      gets in (the state being removed); an RSA host key is offered;
#   2. an operator ControlMaster opened before the switch survives sshd's restart: the way
#      back in that the live rollout relies on;
#   3. switched in: sshd -T lists the hybrids only, ML-KEM first, and no RSA host key;
#      a fresh operator login negotiates mlkem768x25519-sha256; an sntrup761-only client
#      gets in; a client offering only curve25519/DH is refused ("no matching key exchange
#      method"); no RSA host key is offered (ssh-keyscan); an authorised RSA user key is
#      refused; Ciphers/MACs are still the STIG's;
#   4. the service paths, as root with the operator key: vpush's ssh invocation (its own
#      known_hosts, accept-new, learned before the switch) and a remote-build store
#      (ssh-ng://, as nix-daemon's build hook opens it, root's default known_hosts) connect.
#      The one client that breaks is a known_hosts that pinned ONLY the RSA host key:
#      OpenSSH calls that a changed host key even under accept-new, and refuses. That is
#      asserted, so the limit is on record; the rollout checks the readable known_hosts for
#      RSA-only entries first;
#   5. both nodes restricted: mimir's STIG-shaped client logs in to drakkar with ML-KEM;
#   6. switched out: the classical-only client gets in again, the operator too.
{pkgs}: let
  inherit (pkgs) lib;
  keys = import "${pkgs.path}/nixos/tests/ssh-keys.nix" pkgs;
  modern = import ./modern.nix;

  settingsFor = hostname: {
    inherit hostname;
    username = "tom";
    userdir = "/home/tom";
    system = "x86_64-linux";
    stateVersion = "24.11";
  };

  node = hostname: extra: {lib, ...}: {
    imports = [./default.nix ../../fleet/operator-ssh.nix] ++ extra;
    _module.args.settings = settingsFor hostname;
    networking.hostName = hostname;
    system.switch.enable = true;

    users.users.tom = {
      isNormalUser = true;
      uid = 1000;
      extraGroups = ["wheel"];
      openssh.authorizedKeys.keys = [keys.snakeOilEd25519PublicKey];
    };
    nix.settings.experimental-features = ["nix-command"];
    nix.settings.substituters = lib.mkForce [];
    environment.systemPackages = [pkgs.openssh];
    # The refusals below are sshguard "attacks"; the test network must not get blocked.
    services.sshguard.whitelist = ["192.168.0.0/16"];

    specialisation.modern.configuration.features.network.ssh.modernOnly = true;

    virtualisation = {
      memorySize = 1536;
      cores = 2;
    };
  };
in
  pkgs.testers.runNixOSTest {
    name = "ssh-pq-vm";

    nodes = {
      drakkar = node "drakkar" [];
      mimir = node "mimir" [
        ../../security/stig/profiles/base-safe.nix
        # V-268151 wants time sync on; qemu-vm turns it off.
        {services.timesyncd.enable = lib.mkForce true;}
      ];
    };

    testScript = ''
      import re

      KEX = ${builtins.toJSON modern.kex}
      KEY = "${keys.snakeOilEd25519PrivateKey}"

      def tom(m, cmd):
          rc, out = m.execute(f"runuser -u tom -- {cmd}")
          assert rc == 0, f"[{m.name}] rc={rc}: {cmd}\n{out}"
          return out

      def negotiated(out):
          m = re.search(r"kex: algorithm: (\S+)", out)
          assert m, f"no kex line in:\n{out}"
          return m.group(1)

      def login(src, dst, extra=""):
          # A fresh connection: no master, the operator's own client config.
          out = tom(src, f"ssh -n -v -o ControlPath=none -o BatchMode=yes {extra} {dst} 'echo ok-$(hostname)' 2>&1")
          assert f"ok-{dst}" in out, out
          return negotiated(out)

      def refused(src, dst, extra):
          rc, out = src.execute(f"runuser -u tom -- ssh -n -o ControlPath=none -o BatchMode=yes {extra} {dst} true 2>&1")
          assert rc != 0, f"expected refusal for {extra}:\n{out}"
          return out

      def effective(m):
          conf = m.succeed("sshd -T")
          def setting(key):
              m = re.search(rf"(?mi)^{key}\s+(\S+)", conf)
              assert m is not None, f"sshd -T has no {key}:\n{conf}"
              return m.group(1).split(",")
          hostkeys = re.findall(r"(?mi)^hostkey\s+(\S+)", conf)
          return setting("kexalgorithms"), hostkeys, setting("ciphers"), setting("macs")

      def switch(m, target, label):
          rc, out = m.execute(f"{target}/bin/switch-to-configuration test 2>&1")
          print(f"SSH-PQ [{label}] switch rc={rc}\n{out[-2000:]}")
          assert rc == 0, out
          m.wait_for_unit("sshd.service")
          m.wait_for_open_port(22)

      CLASSIC = "-o KexAlgorithms=curve25519-sha256,curve25519-sha256@libssh.org,diffie-hellman-group-exchange-sha256"

      start_all()
      for m in (drakkar, mimir):
          m.wait_for_unit("sshd.service")
          m.wait_for_open_port(22)
          m.succeed("install -d -m 700 -o tom -g users /home/tom/.ssh")
          m.succeed(f"cp {KEY} /home/tom/.ssh/id_ed25519")
          m.succeed("chown tom:users /home/tom/.ssh/id_ed25519 && chmod 600 /home/tom/.ssh/id_ed25519")
          m.succeed("install -m 600 /home/tom/.ssh/id_ed25519 /etc/operator-key")

      base = {m.name: m.succeed("readlink -f /run/current-system").strip() for m in (drakkar, mimir)}
      VPUSH = "ssh -n -F /dev/null -i /etc/operator-key -o IdentitiesOnly=yes -o BatchMode=yes -o StrictHostKeyChecking=accept-new -o UserKnownHostsFile=/root/vpush_known_hosts -o ConnectTimeout=10"

      with subtest("before: ML-KEM negotiated, classical still accepted, RSA host key offered"):
          assert login(drakkar, "mimir") == "mlkem768x25519-sha256"
          assert login(drakkar, "mimir", CLASSIC) == "curve25519-sha256"
          drakkar.succeed("ssh-keyscan -t rsa mimir 2>/dev/null | grep -q ssh-rsa")
          # vpush learns the host key the way it does in the fleet.
          drakkar.succeed(f"{VPUSH} tom@mimir true")
          # A client that pinned ONLY the RSA host key.
          drakkar.succeed("ssh-keyscan -t rsa mimir 2>/dev/null > /root/rsa_only_known_hosts")
          # tom's RSA key, authorised, to show it is refused by type afterwards.
          tom(drakkar, "ssh-keygen -q -t rsa -b 3072 -N ''' -f /home/tom/.ssh/id_rsa")
          rsapub = drakkar.succeed("cat /home/tom/.ssh/id_rsa.pub").strip()
          mimir.succeed(f"printf '%s\\n' '{rsapub}' > /home/tom/.ssh/authorized_keys && chown tom:users /home/tom/.ssh/authorized_keys && chmod 600 /home/tom/.ssh/authorized_keys")
          tom(drakkar, "ssh -n -o ControlPath=none -o BatchMode=yes -F /dev/null -o IdentitiesOnly=yes -i /home/tom/.ssh/id_rsa mimir true")

      with subtest("an operator master opened before the switch"):
          tom(drakkar, "ssh -f -N -o ControlMaster=yes -o ControlPath=/tmp/master-mimir -o ControlPersist=10m mimir >/dev/null 2>&1")
          tom(drakkar, "ssh -n -o ControlPath=/tmp/master-mimir -O check mimir")

      with subtest("mimir switched live INTO modernOnly"):
          switch(mimir, f"{base['mimir']}/specialisation/modern", "mimir in")
          kex, hostkeys, ciphers, macs = effective(mimir)
          print(f"SSH-PQ [mimir in] kex={kex} hostkeys={hostkeys} ciphers={ciphers} macs={macs}")
          assert kex == KEX, kex
          assert not [h for h in hostkeys if "rsa" in h], hostkeys
          # The STIG's lists are left alone: the deviation recorded on #350.
          assert ciphers == ["aes256-ctr", "aes192-ctr", "aes128-ctr"], ciphers
          assert macs == ["hmac-sha2-512", "hmac-sha2-256"], macs

      with subtest("the master survived sshd's restart"):
          out = tom(drakkar, "ssh -n -o ControlPath=/tmp/master-mimir mimir 'echo via-master'")
          assert "via-master" in out, out

      with subtest("fresh logins: ML-KEM, sntrup fallback, classical refused, no RSA"):
          assert login(drakkar, "mimir") == "mlkem768x25519-sha256"
          assert login(drakkar, "mimir", "-o KexAlgorithms=sntrup761x25519-sha512") == "sntrup761x25519-sha512"
          out = refused(drakkar, "mimir", CLASSIC)
          assert "no matching key exchange method" in out, out
          print(f"SSH-PQ classical-only client: {out.strip().splitlines()[-1]}")
          drakkar.fail("ssh-keyscan -t rsa mimir 2>/dev/null | grep -q ssh-rsa")
          drakkar.succeed("ssh-keyscan -t ed25519 mimir 2>/dev/null | grep -q ssh-ed25519")
          out = refused(drakkar, "mimir", "-F /dev/null -o IdentitiesOnly=yes -i /home/tom/.ssh/id_rsa")
          assert "Permission denied" in out, out
          print(f"SSH-PQ RSA user key: {out.strip().splitlines()[-1]}")

      with subtest("service paths: vpush, an RSA-pinned known_hosts, a remote-build store"):
          out = drakkar.succeed(f"{VPUSH} -v tom@mimir 'echo vpush-ok' 2>&1")
          assert "vpush-ok" in out and negotiated(out) == "mlkem768x25519-sha256", out
          # The limit: an RSA-only pin is a changed host key, accept-new or not.
          rc, out = drakkar.execute("ssh -n -F /dev/null -i /etc/operator-key -o IdentitiesOnly=yes -o BatchMode=yes -o StrictHostKeyChecking=accept-new -o UserKnownHostsFile=/root/rsa_only_known_hosts tom@mimir true 2>&1")
          assert rc != 0 and "Host key for mimir has changed" in out, out
          print("SSH-PQ RSA-only known_hosts: refused as a changed host key")
          out = drakkar.succeed("nix store info --store 'ssh-ng://tom@mimir?ssh-key=/etc/operator-key' </dev/null 2>&1")
          print(f"SSH-PQ remote-build store: {out.strip()}")

      with subtest("both restricted: the STIG-shaped client logs in to drakkar"):
          switch(drakkar, f"{base['drakkar']}/specialisation/modern", "drakkar in")
          assert effective(drakkar)[0] == KEX
          assert login(mimir, "drakkar") == "mlkem768x25519-sha256"
          assert login(drakkar, "mimir") == "mlkem768x25519-sha256"

      with subtest("mimir switched live OUT again"):
          switch(mimir, base["mimir"], "mimir out")
          kex = effective(mimir)[0]
          assert kex[0] == "mlkem768x25519-sha256" and "curve25519-sha256" in kex, kex
          assert login(drakkar, "mimir") == "mlkem768x25519-sha256"
          assert login(drakkar, "mimir", CLASSIC) == "curve25519-sha256"
          drakkar.succeed("ssh-keyscan -t rsa mimir 2>/dev/null | grep -q ssh-rsa")
    '';
  }
