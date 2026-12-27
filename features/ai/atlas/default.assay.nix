# Colocated suite for features/ai/atlas: the package is installed, and nothing runs by itself.
let
  assay = import ../../../common/assay/default.nix;
  nixos = import ../../../common/assay/nixos.nix;

  cfg = nixos.eval {modules = [./default.nix];};
in
  assay.suite "ai-atlas" {
    installed = assay.eq (builtins.any (p: (p.pname or "") == "id_vatlas") cfg.environment.systemPackages) true;
    noService = assay.eq [(cfg.systemd.services ? atlas) (cfg.systemd.user.services ? atlas)] [false false];
  }
