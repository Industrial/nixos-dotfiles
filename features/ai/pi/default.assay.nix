# Assay: Pi, the terminal agent for local models, and its settings linked from the checkout.
#
# The module is applied directly with a stub user, so the claims read the declared vfiles
# entry and the rollback script as data.
let
  assay = import ../../../common/assay/default.nix;
  nixos = import ../../../common/assay/nixos.nix;
  cfg = nixos.eval {modules = [./default.nix];};
  mod = import ./default.nix {
    pkgs = {pi-coding-agent = "pi-coding-agent";};
    settings = {
      username = "alice";
      userdir = "/home/alice";
    };
  };
  file = mod.vfiles.files."/home/alice/.pi/agent/settings.json";
  committed = builtins.fromJSON (builtins.readFile ./settings.json);
in
  assay.suite "pi" {
    installsPi = assay.eq (nixos.hasPackage cfg "pi-coding-agent") true;
    # Package and a linked file only: no unit of its own (names only, so default units are
    # not evaluated).
    noPiService = assay.eq (builtins.filter (n: builtins.substring 0 2 n == "pi") (builtins.attrNames cfg.systemd.user.services)) [];

    # Linked from the checkout, so editing features/ai/pi/settings.json applies at once.
    linksFromTheCheckout = assay.eq file.source "/home/alice/.dotfiles/features/ai/pi/settings.json";
    committedCopyIsTheFallback = assay.eq file.fallback ./settings.json;
    ownedByTheUser = assay.eq file.user "alice";
    rollbackLinksTheSameFile =
      assay.eq (builtins.match ".*ln -sfn /home/alice/.dotfiles/features/ai/pi/settings.json /home/alice/.pi/agent/settings.json.*" mod.vfiles.legacy.linkPiSettings.text != null) true;

    # The local model by default: the provider and the preset name in features/ai/llama-server.
    defaultsToTheLocalRouter = assay.eq committed.defaultProvider "llama.cpp";
    defaultsToTheServedModel = assay.eq committed.defaultModel "deepseek-r1-qwen3-8b-heretic";
  }
