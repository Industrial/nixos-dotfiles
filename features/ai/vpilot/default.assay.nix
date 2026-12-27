# Colocated suite for features/ai/vpilot: the daemon is the operator's user service, it
# starts with the session, and it records facts in the operator's own state directory.
let
  assay = import ../../../common/assay/default.nix;
  nixos = import ../../../common/assay/nixos.nix;
  inherit (nixos) lib;

  cfg = nixos.eval {modules = [./default.nix];};
  unit = cfg.systemd.user.services.vpilot;
in
  assay.suite "ai-vpilot" {
    enabled = assay.eq cfg.services.id_vpilot.enable true;
    userServiceNotSystem = assay.eq [(cfg.systemd.user.services ? vpilot) (cfg.systemd.services ? vpilot)] [true false];
    startsWithTheSession = assay.eq (builtins.elem "default.target" unit.wantedBy) true;
    factsInOwnState = assay.eq (lib.hasInfix "--facts %h/.local/state/vpilot/facts.jsonl" unit.serviceConfig.ExecStart) true;
    vmBackendUsesTheHostWrapper = assay.eq cfg.services.id_vpilot.vagent "vagent";
  }
