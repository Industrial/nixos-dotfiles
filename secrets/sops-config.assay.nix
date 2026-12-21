# Colocated suite for secrets/sops-config.nix and the files it governs (#340).
#
# Recipients have one source: .sops.yaml is this generator's output, which reads
# common/fleet.nix. The encrypted files are sops JSON, so their metadata is readable here:
# each is encrypted to exactly its rule's recipients, and no value is plaintext.
let
  assay = import ../common/assay/default.nix;
  nixos = import ../common/assay/nixos.nix;
  inherit (nixos) lib;
  fleet = import ../common/fleet.nix;

  sopsYaml = builtins.fromJSON (builtins.readFile ../.sops.yaml);
  sopsConfig = import ./sops-config.nix;
  # operator.json exists once the operator has put a first value in it (docs/runbooks/secrets.md).
  secretFiles =
    map (name: "secrets/hosts/${name}") (lib.attrNames (builtins.readDir ./hosts))
    ++ ["secrets/shared.json"]
    ++ lib.optional (builtins.pathExists ./operator.json) "secrets/operator.json";
  operators = builtins.filter (k: k != null) (map (n: fleet.hosts.${n}.operatorKey) fleet.sopsHosts);
  readSecret = path: builtins.fromJSON (builtins.readFile (../. + "/${path}"));
  # The rule sops picks for `path`: the first whose path_regex matches.
  ruleFor = path: lib.findFirst (r: builtins.match ".*${r.path_regex}" path != null) null sopsYaml.creation_rules;
  # Leaves of a decoded sops document, its own `sops` metadata left out.
  leaves = v:
    if builtins.isAttrs v
    then lib.concatMap leaves (lib.attrValues v)
    else if builtins.isList v
    then lib.concatMap leaves v
    else [v];
  values = path: leaves (removeAttrs (readSecret path) ["sops"]);
  plaintextIn = path: lib.filter (v: !(builtins.isString v && lib.hasPrefix "ENC[" v)) (values path);
in
  assay.suite "sops-config" {
    sopsYamlIsGenerated = assay.eq sopsYaml sopsConfig;
    sopsHostsAreTheRecipientHosts = assay.eq fleet.sopsHosts ["drakkar" "mimir" "muninn"];
    # huginn holds nothing, its operator key included.
    huginnIsNoRecipient =
      assay.eq
      (lib.filter (r: lib.any (k: lib.hasSuffix "tom@huginn" k) r.age) sopsYaml.creation_rules)
      [];
    hostKeysAreEd25519 =
      assay.eq (map (n: lib.hasPrefix "ssh-ed25519 " fleet.hosts.${n}.hostKey) fleet.sopsHosts) (map (_: true) fleet.sopsHosts);
    oneSecretsFilePerSopsHost =
      assay.eq (lib.attrNames (builtins.readDir ./hosts)) (map (n: "${n}.json") fleet.sopsHosts);
    # Every file is encrypted to exactly the recipients its rule names now: a stale file
    # after a recipient change (missing `sops updatekeys`) fails here.
    secretFilesMatchTheirRule =
      assay.eq
      (map (p: lib.sort lib.lessThan (map (a: a.recipient) (readSecret p).sops.age)) secretFiles)
      (map (p: lib.sort lib.lessThan (ruleFor p).age) secretFiles);
    # No plaintext: every value in every secrets file is a sops ENC[...] blob, and there
    # is at least one value per file (so the claim cannot pass on empty documents).
    noPlaintextSecrets = assay.eq (lib.concatMap plaintextIn secretFiles) [];
    # operator.json is the operator's alone: its rule names the operator keys and no host,
    # so a compromised host never holds what the operator hands to GitHub.
    operatorFileIsOperatorsOnly =
      assay.eq (lib.sort lib.lessThan (ruleFor "secrets/operator.json").age) (lib.sort lib.lessThan operators);
    noHostDecryptsTheOperatorFile =
      assay.eq (lib.filter (n: lib.elem fleet.hosts.${n}.ageRecipient (ruleFor "secrets/operator.json").age) fleet.sopsHosts) [];
    everyFileHoldsAValue = assay.eq (lib.filter (p: values p == []) secretFiles) [];
  }
