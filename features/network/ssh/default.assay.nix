# Colocated suite: sshd hardening and crypto, on the evaluated configuration (ADR-0007).
let
  assay = import ./../../../common/assay/default.nix;
  nixos = import ../../../common/assay/nixos.nix;
  inherit (nixos) lib;
  config = nixos.eval {modules = [./default.nix];};
  s = config.services.openssh.settings;
  # The same module with the post-quantum restriction on (#350).
  strict = nixos.eval {modules = [./default.nix {features.network.ssh.modernOnly = true;}];};
  ss = strict.services.openssh.settings;
  modern = import ./modern.nix;

  matching = pat: builtins.filter (a: builtins.match pat a != null);
  hybrid = "(mlkem768x25519|sntrup761x25519)-.*";
in
  assay.suite "ssh" {
    enabled = assay.eq config.services.openssh.enable true;
    keyOnly = assay.eq [s.PasswordAuthentication s.KbdInteractiveAuthentication s.PubkeyAuthentication] [false false true];
    noRootLogin = assay.eq s.PermitRootLogin "no";
    verboseLogging = assay.eq s.LogLevel "VERBOSE";
    shortGrace = assay.eq s.LoginGraceTime 30;
    shedsFloods = assay.eq s.MaxStartups "10:30:60";
    sshguardOn = assay.eq config.services.sshguard.enable true;

    # Crypto comes from nixpkgs' defaults. These pin the property, not the list.
    kexIsPinned = assay.eq (s.KexAlgorithms != null && s.KexAlgorithms != []) true;
    kexHasPostQuantumHybrid = assay.eq ((matching hybrid s.KexAlgorithms) != []) true;
    kexNoNistOrSha1 = assay.eq (matching ".*(nistp|sha1|group1-|group14-).*" s.KexAlgorithms) [];
    noCbcCiphers = assay.eq (matching ".*-cbc.*|3des.*|arcfour.*" s.Ciphers) [];
    noWeakMacs = assay.eq (matching ".*(md5|sha1|-96).*" s.Macs) [];

    # #350: OpenSSH 10 (ML-KEM is its default) and ML-KEM first, with or without the switch.
    openssh10 = assay.eq (lib.versionAtLeast config.services.openssh.package.version "10") true;
    mlkemFirst = assay.eq (builtins.head s.KexAlgorithms) "mlkem768x25519-sha256";
    modernOnlyIsOptIn = assay.eq config.features.network.ssh.modernOnly false;

    # #350, modernOnly on: hybrid exchanges only, no RSA host key; user keys of the ed25519 family.
    strictKexIsTheHybridList = assay.eq ss.KexAlgorithms modern.kex;
    strictKexNothingClassical = assay.eq (builtins.filter (k: builtins.match hybrid k == null) ss.KexAlgorithms) [];
    strictNoRsaHostKey = assay.eq (builtins.filter (k: k.type == "rsa") strict.services.openssh.hostKeys) [];
    strictKeepsEd25519HostKey =
      assay.eq (map (k: k.path) (builtins.filter (k: k.type == "ed25519") strict.services.openssh.hostKeys)) ["/etc/ssh/ssh_host_ed25519_key"];
    strictUserKeysEd25519Only = assay.eq ss.PubkeyAcceptedAlgorithms "ssh-ed25519,ssh-ed25519-cert-v01@openssh.com,sk-ssh-ed25519@openssh.com,sk-ssh-ed25519-cert-v01@openssh.com";
    strictLeavesCiphersAlone = assay.eq [ss.Ciphers ss.Macs] [s.Ciphers s.Macs];
  }
