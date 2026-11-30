# World of Warcraft Forever configuration management
# Manages WTF (settings) and Interface (AddOns) directories via symlinks
# USAGE: Run `bin/wow link` to create symlinks from dotfiles to WoW installation
# This must be done manually after each fresh install or if symlinks are broken
{
  pkgs,
  settings,
  ...
}: let
  linkWowForever = pkgs.writeShellScriptBin "link-wow-forever" ''
    ${builtins.readFile ./bin/link-wow-forever}
  '';

  seedWowCharacter = pkgs.writeShellScriptBin "seed-wow-character" ''
    ${builtins.readFile ./bin/seed-wow-character}
  '';
in {
  environment.systemPackages = [
    linkWowForever
    seedWowCharacter
  ];

  # Note: Symlinks are created manually via `bin/wow link` script
  # This approach is similar to the cursor feature and allows for:
  # - Manual control over when symlinks are created
  # - Easier troubleshooting
  # - No conflicts with Wine prefix permissions
  # - Works even if WoW path doesn't exist at build time
}
