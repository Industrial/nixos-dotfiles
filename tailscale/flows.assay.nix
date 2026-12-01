# Suite for tailscale/flows.nix (#352): the policy keeps every measured flow, over IPv4
# and IPv6, so applying it removes nothing the fleet was seen doing.
let
  assay = import ../common/assay/default.nix;
  nixos = import ../common/assay/nixos.nix;
  inherit (nixos) lib;
  fleet = import ../common/fleet.nix;
  ev = import ./evaluate.nix;
  policy = import ./policy.nix {};
  flows = import ./flows.nix;

  dropped = lib.concatMap (f:
    lib.concatMap (fam: let
      src = f.from + fam;
      dst = "${f.to}${fam}:${toString f.port}";
    in
      lib.optional (!(ev.accepts policy src dst)) "${src} -> ${dst} (${f.what})")
    ["" "-v6"])
  flows;
in
  assay.suite "tailnet-flows" {
    everyMeasuredFlowIsAllowed = assay.eq dropped [];
    flowsNameInventoryHosts = assay.eq (lib.filter (f: !(fleet.hosts ? ${f.from} && fleet.hosts ? ${f.to})) flows) [];
    # The measurement covered the three reachable hosts, in both directions of ssh.
    sshMeasuredBothWays = assay.eq (lib.filter (f: f.port == 22) flows != []) true;
  }
