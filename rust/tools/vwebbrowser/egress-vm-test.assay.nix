# Colocated suite for rust/tools/vwebbrowser/egress-vm-test.nix — the egress
# proof's firewall, evaluated, not built (building it boots two VMs).
let
  assay = import ./../../../common/assay/default.nix;
  nixos = import ./../../../common/assay/nixos.nix;
  inherit (nixos) lib;
  pkgs = nixos.flakeInputs.nixpkgs.legacyPackages.x86_64-linux;

  test = import ./egress-vm-test.nix {inherit pkgs;};
  inherit (test.nodes) client server;
  rules = client.networking.nftables.tables.egress.content;
in
  assay.suite "vwebbrowser-egress-vm-test" {
    # vm-test.nix's nodes, the client behind nftables.
    sameNodes = assay.eq (builtins.attrNames test.nodes) ["client" "server"];
    nftables = assay.eq client.networking.nftables.enable true;
    installsTheCrate = assay.eq (builtins.elem "vwebbrowser" (map lib.getName client.environment.systemPackages)) true;

    # The only way out is the server on 80/443; DNS and the rest are counted
    # and dropped.
    allowsOnlyTheServer =
      assay.eq (lib.hasInfix "ip daddr ${server.networking.primaryIPAddress} tcp dport { 80, 443 } accept" rules) true;
    countsTheRest = assay.eq (lib.hasInfix "counter name dropped log prefix" rules) true;
    countsDns = assay.eq (lib.hasInfix "th dport 53 counter name dns" rules) true;
  }
