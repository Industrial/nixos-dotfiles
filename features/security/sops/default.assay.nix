# Colocated suite for features/security/sops (#340).
#
# Evaluates the module in a real NixOS system (sops-nix resolved from flake.lock), so the
# claims are about what a host ends up with: inert with no secret declared, age-only
# with the ed25519 host key, and the canary refused on a host that has no secrets file.
let
  assay = import ./../../../common/assay/default.nix;
  nixos = import ../../../common/assay/nixos.nix;
  inherit (nixos) lib;

  ssh = {services.openssh.enable = true;};
  eval = extra: nixos.eval {modules = [./default.nix ssh] ++ extra;};
  baseline = nixos.eval {modules = [ssh];};

  inert = eval [];
  # A host with no secrets/hosts/<name>.yaml that asks for the canary anyway.
  canaryNoFile = eval [
    {
      networking.hostName = "no-such-host";
      features.security.sops.canary.enable = true;
    }
  ];
  failed = cfg: map (a: a.message) (lib.filter (a: !a.assertion) cfg.assertions);
in
  assay.suite "sops" {
    # Inert: no secret, and none of sops-nix's activation paths is in the system.
    declaresNoSecret = assay.eq inert.sops.secrets {};
    noActivationSnippet = assay.eq (lib.attrNames inert.system.activationScripts) (lib.attrNames baseline.system.activationScripts);
    noInstallUnit = assay.eq (inert.systemd.services ? sops-install-secrets) false;
    sameUnitsAsWithout = assay.eq (lib.attrNames inert.systemd.services) (lib.attrNames baseline.systemd.services);

    # Decrypts with the ed25519 host key, as age; the rsa host key is not a GPG key.
    ageFromEd25519HostKey = assay.eq inert.sops.age.sshKeyPaths ["/etc/ssh/ssh_host_ed25519_key"];
    noGpg = assay.eq inert.sops.gnupg.sshKeyPaths [];
    canaryOffByDefault = assay.eq inert.features.security.sops.canary.enable false;

    # The canary needs the host's secrets file; without one the evaluation says so.
    canaryNeedsHostFile =
      assay.eq (failed canaryNoFile)
      ["features.security.sops.canary needs secrets/hosts/no-such-host.yaml."];
  }
