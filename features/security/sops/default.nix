# Secrets with sops-nix (#340, ADR-0012).
#
# sops-nix is adopted upstream and used as it is; this feature only imports its module
# and fixes the fleet's choices:
#   - each host decrypts with its own ed25519 ssh host key, which sops-nix converts to an
#     age identity (the default `sops.age.sshKeyPaths`, from services.openssh.hostKeys).
#     No key material is added to any host.
#   - age only: the rsa host key is not imported as a GPG key.
#   - a host's secrets live in secrets/hosts/<hostname>.json (sops JSON, so Nix can read
#     the recipients and prove every value is encrypted), encrypted to the operator
#     keys and that host's recipient (.sops.yaml, generated from common/fleet.nix). A host
#     without such a file (huginn) declares no secret and the feature is inert there.
#
# With no secret declared sops-nix adds nothing to the system: its activation script,
# its systemd unit and its users step are all under `secrets != {}` upstream, so turning
# this on everywhere does not change a host's closure.
#
# Rollback: `features.security.sops.enable = lib.mkForce false;` on the host.
{
  config,
  inputs,
  lib,
  options,
  settings,
  ...
}: let
  cfg = config.features.security.sops;
  hostFile = ../../../secrets/hosts + "/${config.networking.hostName}.json";
  hasHostFile = builtins.pathExists hostFile;
in {
  imports = [inputs.sops-nix.nixosModules.sops];

  options.features.security.sops.canary.enable = lib.mkEnableOption ''
    the canary secret: `canary` from this host's secrets file, decrypted to
    /run/secrets/canary, owned by the operator with mode 0400. It proves decryption at
    activation end to end and is read by nothing; no unit is restarted for it'';

  config = {
    sops.gnupg.sshKeyPaths = [];
    sops.defaultSopsFormat = "json";
    sops.defaultSopsFile = lib.mkIf hasHostFile hostFile;

    assertions = [
      {
        # Keyed on the option, not the file: a VM test points defaultSopsFile at a fixture.
        assertion = !cfg.canary.enable || options.sops.defaultSopsFile.isDefined;
        message = "features.security.sops.canary needs secrets/hosts/${config.networking.hostName}.json.";
      }
    ];

    sops.secrets.canary = lib.mkIf cfg.canary.enable {
      owner = settings.username;
      mode = "0400";
    };
  };
}
