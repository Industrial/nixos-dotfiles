# Colocated suite for rust/tools/vwebbrowser/vm-common.nix — what the two VM
# tests share, evaluated, not built.
let
  assay = import ./../../../common/assay/default.nix;
  nixos = import ./../../../common/assay/nixos.nix;
  inherit (nixos) lib;
  pkgs = nixos.flakeInputs.nixpkgs.legacyPackages.x86_64-linux;

  common = import ./vm-common.nix {inherit pkgs;};
in
  assay.suite "vwebbrowser-vm-common" {
    hostNames = assay.eq [common.host common.tracker common.untrusted common.plain] ["site.test" "tracker.test" "untrusted.test" "plain.test"];

    # The nodes are modules (the client reads the server's address from nodes).
    serverIsAnAttrset = assay.eq (builtins.isAttrs common.server) true;
    clientIsAFunction = assay.eq (builtins.isFunction common.client) true;

    # The helpers every test script starts with.
    preludeDefinesHelpers =
      assay.eq (map (d: lib.hasInfix "def ${d}(" common.prelude) ["as_alice" "title" "wait_title" "key"]) [true true true true];
  }
