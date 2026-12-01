# Colocated suite for features/network/ssh/modern.nix: what `modernOnly` pins (#350).
let
  assay = import ../../../common/assay/default.nix;
  modern = import ./modern.nix;
  hybrid = k: builtins.match "(mlkem768x25519|sntrup761x25519)-.*" k != null;
in
  assay.suite "ssh-modern" {
    mlkemFirst = assay.eq (builtins.head modern.kex) "mlkem768x25519-sha256";
    sntrupFallback = assay.eq (builtins.tail modern.kex) ["sntrup761x25519-sha512" "sntrup761x25519-sha512@openssh.com"];
    onlyHybrids = assay.eq (builtins.all hybrid modern.kex) true;
    noRsaHostKey = assay.eq (map (k: k.type) modern.hostKeys) ["ed25519" "mldsa44-ed25519"];
    # sops-nix derives each host's age identity from this exact path.
    ed25519HostKeyPathUnchanged = assay.eq (builtins.head modern.hostKeys).path "/etc/ssh/ssh_host_ed25519_key";
    userKeysEd25519Family =
      assay.eq (builtins.all (a: builtins.match "(sk-)?ssh-ed25519.*" a != null) modern.userKeyAlgorithms) true;
  }
