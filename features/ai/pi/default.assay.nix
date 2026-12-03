# Assay: Pi, the terminal agent for local models, installed as a package and nothing more.
let
  assay = import ../../../common/assay/default.nix;
  nixos = import ../../../common/assay/nixos.nix;
  cfg = nixos.eval {modules = [./default.nix];};
in
  assay.suite "pi" {
    installsPi = assay.eq (nixos.hasPackage cfg "pi-coding-agent") true;
    # Package only: no unit of its own (names only, so default units are not evaluated).
    noPiService = assay.eq (builtins.filter (n: builtins.substring 0 2 n == "pi") (builtins.attrNames cfg.systemd.user.services)) [];
  }
