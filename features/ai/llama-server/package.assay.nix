# Colocated suite for features/ai/llama-server/package.nix.
# Asserts on the evaluated derivation: the pinned Unsloth Vulkan archive and how it is linked.
let
  assay = import ./../../../common/assay/default.nix;
  nixos = import ./../../../common/assay/nixos.nix;
  inherit (nixos) lib;
  inherit (nixos.evalSystem {modules = [];}) pkgs;
  drv = pkgs.callPackage ./package.nix {};
in
  assay.suite "llama-server-package" {
    names = assay.eq drv.pname "llama-cpp-unsloth-vulkan";
    pinsTag = assay.eq drv.version "b12757-mix-ef2df21";

    # The URL embeds the tag, so the two move together.
    urlEmbedsTag = assay.eq drv.src.url "https://github.com/unslothai/llama.cpp/releases/download/${drv.version}/app-${drv.version}-linux-x64-vulkan.tar.gz";
    pinsHash = assay.eq drv.src.outputHash "sha256-J3KxL75eEEYzf+L3uFtV7cqjxi7OOU54ZWsU4G4tu9U=";

    # Prebuilt: the inkling2 architecture is only in Unsloth's merged release builds.
    patchesElf = assay.eq (map lib.getName drv.nativeBuildInputs) ["auto-patchelf-hook"];
    linksVulkanLoader = assay.eq (builtins.elem "vulkan-loader" (map lib.getName drv.buildInputs)) true;
    exposesServer = assay.eq (lib.hasInfix "for b in llama-server" drv.installPhase) true;

    x86_64Only = assay.eq drv.meta.platforms ["x86_64-linux"];
  }
