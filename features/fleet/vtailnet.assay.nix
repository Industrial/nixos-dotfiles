# Assay: features/fleet/vtailnet.nix (#657) installs the vtailnet wrapper with this
# revision's policy and fleet facts, and is off unless a host selects it.
let
  assay = import ../../common/assay/default.nix;
  nixos = import ../../common/assay/nixos.nix;
  inherit (nixos) lib;
  features = import ../../lib/features.nix {inherit lib;};

  cfg = nixos.eval {
    modules = [./vtailnet.nix];
    settings.username = "op";
  };
  wrappers = builtins.filter (p: (p.name or "") == "vtailnet") cfg.environment.systemPackages;
  script = (builtins.head wrappers).text or "";
  facts = import ../../tailscale/facts.nix;

  selected = features.enabledFeatures (features.evalSelection {modules = [{features.fleet.vtailnet.enable = true;}];});
  offByDefault = features.enabledFeatures (features.evalSelection {modules = [];});
in
  assay.suite "fleet-vtailnet" {
    installsTheWrapper = assay.eq (builtins.length wrappers) 1;
    # The deployed revision's policy and facts, before the operator's own options.
    passesPolicyAndFacts = assay.eq [
      (lib.hasInfix "--policy /nix/store/" script)
      (lib.hasInfix "-policy.hujson" script)
      (lib.hasInfix "--facts /nix/store/" script)
      (lib.hasInfix "vtailnet-facts.json" script)
      (lib.hasInfix "\"$@\"" script)
    ] [true true true true true];
    # Saved live policies go to the operator's state directory, not the store or /tmp.
    keepsStateInHome = assay.eq (lib.hasInfix "/.local/state}/vtailnet" script) true;
    # The facts the lockout check reads, from common/fleet.nix (what lockout-check.sh evaluated).
    factsFromTheFleet =
      assay.eq [facts.cache facts.monitoring facts.tablets facts.nfsClients facts.relay facts.server]
      ["drakkar" ["mimir" "muninn"] ["huginn"] ["drakkar" "huginn" "muninn"] "mimir" "mimir"];
    inCatalog = assay.eq (builtins.elem "fleet.vtailnet" selected) true;
    offUnlessSelected = assay.eq (builtins.elem "fleet.vtailnet" offByDefault) false;
  }
