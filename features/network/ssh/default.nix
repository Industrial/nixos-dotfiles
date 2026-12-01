# OpenSSH server and sshguard, fleet-wide (via features/fleet/remote-access.nix).
#
# Crypto (ADR-0007): the nixpkgs 26.11 defaults are already the modern set: ML-KEM/sntrup
# hybrid and curve25519 key exchange, chacha20-poly1305 and AES-GCM/CTR ciphers, and
# encrypt-then-MAC SHA-2 MACs. Ciphers and MACs are not pinned here, since a copy would
# only go stale; default.assay.nix asserts on the evaluated lists instead, so an upstream or
# local regression to CBC, SHA-1 or NIST-curve exchange fails CI.
#
# Key exchange and keys are the exception (#350, ADR-0007 section 4). With `modernOnly` on,
# a host offers ONLY the hybrid post-quantum exchanges (ML-KEM-768 first, sntrup761 as the
# fallback), loads no RSA host key, and accepts ed25519 / sk-ed25519 user keys only. The
# classical exchanges the defaults still offer are what "record now, decrypt later" targets.
# This list is pinned on purpose; the claims in default.assay.nix and hosts/fleet.assay.nix
# keep it from going stale (OpenSSH >= 10, ML-KEM first, nothing non-hybrid). Every fleet
# client is OpenSSH 10.6 and already negotiates ML-KEM; a client with neither mlkem768 nor
# sntrup761 (an old phone app) is refused. It is a per-host switch so hosts flip one at a
# time, sshd being the only remote way in. The RSA host key file stays on disk; only sshd
# stops loading it. VM test: ./test.nix (checks.ssh-pq-vm).
#
# On mimir and muninn the STIG controls V-268089/V-268157 narrow Ciphers/MACs to the STIG's
# CTR/HMAC list. That is a conformance choice (ADR-0004, ADR-0008), recorded as a deviation
# in docs/security/stig-triage.md; no STIG control sets KexAlgorithms, so the post-quantum
# exchange is unaffected by it.
#
# Brute force: sshguard, not fail2ban. sshguard is already wired and blocks through the
# firewall backend NixOS picks. fail2ban would watch the same log a second time and add
# nothing for a key-only server.
#
# vhealth (features/nix/vhealth): a TCP connect to sshd on this host's tailnet address from
# common/fleet.nix (loopback on a host without one). The connection closes before the
# banner exchange, which sshd logs once per check; the source address is the host's own,
# inside sshguard's whitelist.
{
  config,
  lib,
  settings,
  ...
}: let
  fleet = import ../../../common/fleet.nix;
  ip = (fleet.hosts.${settings.hostname} or {}).tailscaleIp or "127.0.0.1";
  modern = import ./modern.nix;
  inherit (config.features.network.ssh) modernOnly;
in {
  imports = [../../../common/vhealth-probes.nix];

  options.features.network.ssh.modernOnly = lib.mkEnableOption ''
    hybrid post-quantum key exchange only (${lib.concatStringsSep ", " modern.kex}), no RSA
    host key, and ed25519 / sk-ed25519 user keys only (#350)'';

  config = {
    features.nix.vhealth.probes.sshd = {
      type = "tcp";
      host = ip;
      port = builtins.head config.services.openssh.ports;
      timeout = 3000;
      description = "sshd accepts connections on the tailnet address";
    };

    services = {
      openssh = {
        enable = true;
        hostKeys = lib.mkIf modernOnly modern.hostKeys;
        settings =
          {
            PasswordAuthentication = false;
            PubkeyAuthentication = true;
            PermitRootLogin = "no";
            KbdInteractiveAuthentication = false;
            # Low by design; fleet clients use IdentitiesOnly (see features/fleet/operator-ssh.nix).
            MaxAuthTries = 3;
            X11Forwarding = false;
            # Logs the fingerprint of the key that authenticated, which is what an incident
            # review needs. Same value the STIG sets on mimir (V-268088).
            LogLevel = lib.mkDefault "VERBOSE";
            # Unauthenticated connections get 30s instead of 120s, and get shed early under a
            # flood. Agent forwarding and TCP forwarding stay on: pam sshAgentAuth and remote
            # development use them.
            LoginGraceTime = lib.mkDefault 30;
            MaxStartups = lib.mkDefault "10:30:60";
          }
          // lib.optionalAttrs modernOnly {
            KexAlgorithms = modern.kex;
            PubkeyAcceptedAlgorithms = lib.concatStringsSep "," modern.userKeyAlgorithms;
          };
      };

      sshguard = {
        enable = true;
        whitelist = [
          "127.0.0.1"
          "::1"
          # Tailscale CGNAT — fleet peers authenticate over the mesh.
          "100.64.0.0/10"
        ];
      };
    };
  };
}
