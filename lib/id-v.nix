# The package of an id_v* tool (#1032): the rust/tools crates that moved to their own
# repositories, each a tag-pinned root flake input (`github:Industrial/<repo>/vX.Y.Z`,
# moved by equilibrium).
#
#   vhealth = import ../../../lib/id-v.nix pkgs "id_vhealth";
#
# Read from flake.lock, not through `inputs`, so a feature that uses it needs no module
# argument the standalone NixOS VM tests (runNixOSTest with `{pkgs}` alone) do not pass.
# The input's own nix/package.nix is built with the caller's pkgs, which is what
# `inputs.nixpkgs.follows = "nixpkgs"` gives the flake's packages too.
pkgs: name: let
  lock = builtins.fromJSON (builtins.readFile ../flake.lock);
  node = lock.nodes.${lock.nodes.${lock.root}.inputs.${name}};
  src = builtins.fetchTree node.locked;
in
  pkgs.callPackage "${src}/nix/package.nix" {}
