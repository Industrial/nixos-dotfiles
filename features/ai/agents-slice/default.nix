# agents.slice: a user slice that caps what agent work may take from the host. Its unit is
# in every user manager (/etc/systemd/user/agents.slice), so it is there from the first
# login, permanent, and anything started in it shares one memory budget:
#
#   systemd-run --user --scope -q --slice=agents.slice -p MemoryMax=6G -p MemorySwapMax=0 -- nix build ...
#
# A unit or scope in it may cap itself lower; together they never pass `memoryMax`, and
# nothing in it swaps (MemorySwapMax=0): when the budget is spent the kernel OOM-kills
# inside the slice, not the desktop or the cache. The memory controller is delegated to
# user managers by systemd's default (user@.service Delegate=pids memory cpu).
#
# Probe (no root): `systemctl --user show agents.slice -p MemoryMax -p MemorySwapMax`.
# Off on one host: `features.ai.agents-slice.enable = lib.mkForce false;`.
{
  config,
  lib,
  ...
}: let
  cfg = config.features.ai.agents-slice;
in {
  options.features.ai.agents-slice.memoryMax = lib.mkOption {
    type = lib.types.str;
    default = "20G";
    description = "MemoryMax of agents.slice: what all agent work on the host may take together.";
  };

  config.systemd.user.slices.agents = {
    description = "Agent work, capped (features/ai/agents-slice)";
    sliceConfig = {
      MemoryAccounting = true;
      MemoryMax = cfg.memoryMax;
      MemorySwapMax = "0";
    };
  };
}
