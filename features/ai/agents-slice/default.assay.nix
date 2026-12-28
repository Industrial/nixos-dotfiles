# Colocated suite for features/ai/agents-slice: a permanent user slice, 20G and no swap.
let
  assay = import ../../../common/assay/default.nix;
  nixos = import ../../../common/assay/nixos.nix;
  inherit (nixos) lib;

  features = import ../../../lib/features.nix {inherit lib;};
  cfg = nixos.eval {
    modules = [
      (features.feature ./default.nix)
      {features.ai.agents-slice.enable = true;}
    ];
  };
  off = nixos.eval {modules = [(features.feature ./default.nix)];};
  slice = cfg.systemd.user.slices.agents.sliceConfig;
in
  assay.suite "ai-agents-slice" {
    userSliceNotSystem = assay.eq [(cfg.systemd.user.slices ? agents) (cfg.systemd.slices ? agents)] [true false];
    capped = assay.eq [slice.MemoryMax slice.MemorySwapMax] ["20G" "0"];
    offAddsNothing = assay.eq (off.systemd.user.slices ? agents) false;
  }
