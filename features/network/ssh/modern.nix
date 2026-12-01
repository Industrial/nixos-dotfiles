# What `features.network.ssh.modernOnly` pins (#350), shared by the module, its claims and
# the VM test, so the three cannot drift apart.
{
  # Hybrid post-quantum exchanges only, ML-KEM-768 first. No curve25519 or DH on its own.
  kex = [
    "mlkem768x25519-sha256"
    "sntrup761x25519-sha512"
    "sntrup761x25519-sha512@openssh.com"
  ];

  # The nixpkgs default list without the RSA key. Same paths, so the ed25519 key sops-nix
  # derives each host's age identity from is untouched.
  hostKeys = [
    {
      path = "/etc/ssh/ssh_host_ed25519_key";
      type = "ed25519";
    }
    {
      path = "/etc/ssh/ssh_host_mldsa44_ed25519_key";
      type = "mldsa44-ed25519";
    }
  ];

  # User keys: ed25519 and hardware-backed sk-ed25519, plain or certified.
  userKeyAlgorithms = [
    "ssh-ed25519"
    "ssh-ed25519-cert-v01@openssh.com"
    "sk-ssh-ed25519@openssh.com"
    "sk-ssh-ed25519-cert-v01@openssh.com"
  ];
}
