# The sops configuration (#340), generated from common/fleet.nix so recipients have one
# source. .sops.yaml at the repository root is this, as JSON (valid YAML, and readable
# by Nix); common/fleet.assay.nix fails when the two differ. Regenerate after changing a
# host's ageRecipient or the operator keys:
#
#   nix eval --json --file secrets/sops-config.nix | jq . > .sops.yaml
#   sops updatekeys secrets/hosts/<host>.json secrets/shared.json
#
# Who can decrypt what:
#   secrets/hosts/<host>.json — the operator keys and that host. One file per host in
#                               fleet.sopsHosts; huginn has none.
#   secrets/shared.json       — the operator keys and every host in fleet.sopsHosts.
#   secrets/operator.json     — the operator keys only. No host can decrypt it and sops-nix
#                               never deploys it: secrets the operator hands to other systems
#                               (GitHub repository secrets, through bin/secret-to-github).
#
# The operator keys are the ssh-ed25519 operatorKeys of the fleet.sopsHosts, used as age
# recipients directly: sops decrypts with ~/.ssh/id_ed25519 and no age key exists
# anywhere (decision on #340, the same pattern as the Secure Boot backup, #445). Hosts
# decrypt with their ed25519 host key, which sops-nix converts to the ageRecipient.
let
  fleet = import ../common/fleet.nix;
  recipient = name: fleet.hosts.${name}.ageRecipient;
  # The operator keys of the hosts that hold secrets: huginn is skipped entirely (#340),
  # its operator key included.
  operators = builtins.filter (k: k != null) (map (name: fleet.hosts.${name}.operatorKey) fleet.sopsHosts);
in {
  creation_rules =
    map (name: {
      path_regex = "(^|/)secrets/hosts/${name}\\.json$";
      age = operators ++ [(recipient name)];
    })
    fleet.sopsHosts
    ++ [
      {
        path_regex = "(^|/)secrets/shared\\.json$";
        age = operators ++ map recipient fleet.sopsHosts;
      }
      {
        path_regex = "(^|/)secrets/operator\\.json$";
        age = operators;
      }
    ];
}
