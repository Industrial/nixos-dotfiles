# Colocated suite for lib/id-v.nix (#1032): an id_v* tool's package, from the root
# flake.lock's pin of its repository, built with the caller's pkgs.
let
  assay = import ../common/assay/default.nix;
  nixos = import ../common/assay/nixos.nix;
  pkgs = nixos.flakeInputs.nixpkgs.legacyPackages.x86_64-linux;
  idV = import ./id-v.nix pkgs;
  lock = builtins.fromJSON (builtins.readFile ../flake.lock);
  locked = name: lock.nodes.${lock.nodes.${lock.root}.inputs.${name}}.locked;
  vhealth = idV "id_vhealth";
in
  assay.suite "lib-id-v" {
    theRepositorysPackage = assay.eq [vhealth.pname vhealth.meta.mainProgram] ["id_vhealth" "vhealth"];
    # The locked revision of the input, so equilibrium's relock is what deploys.
    fromTheLockedRevision = assay.eq (builtins.match ".*-source" (toString (builtins.fetchTree (locked "id_vhealth"))) != null) true;
    sameSourceAsTheInput = assay.eq (builtins.fetchTree (locked "id_vhealth")).outPath nixos.flakeInputs.id_vhealth.outPath;
  }
