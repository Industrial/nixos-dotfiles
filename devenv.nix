# Consumer devenv: enable shared `nix/devenv-modules` features; keep project-only packages/hooks here.
{
  inputs,
  pkgs,
  lib,
  config,
  ...
}: let
  inherit (pkgs.stdenv.hostPlatform) system;

  hookCmd = cmd: "${config.local.withDevenv}/bin/with-devenv ${cmd}";
in {
  imports = [./nix/devenv-modules];

  name = "dotfiles";

  # Shared modules, vendored in nix/devenv-modules (formerly Industrial/cursor-setup).
  # blaze is the default Rust build/check/run/test command (see moon.yml). It
  # ships its own toolchain, so languages-rust and packages-rust-dev stay on:
  # rust-analyzer, clippy, rustfmt and the cargo-* helpers are still cargo's.
  local.features.program-blaze.enable = true;
  local.features.program-moon.enable = true;
  local.features.program-assay.enable = true;
  local.features.packages-base.enable = true;
  local.features.packages-formatters.enable = true;
  local.features.packages-rust-dev.enable = true;
  local.features.languages-javascript.enable = true;
  local.features.languages-rust.enable = true;
  local.features.dotenv.enable = true;
  local.features.git-hooks-prek.enable = true;

  # Project-only packages (not in shared features).
  packages = with pkgs; [
    inputs.definitively.packages.${system}.definitively

    # The companions that moved out of assay (the CLI itself comes from program-assay).
    inputs.id_vnixq.packages.${system}.default
    inputs.id_vdrv.packages.${system}.default
    inputs.id_vnixfetch.packages.${system}.default
    nix-unit
    namaka
    nixt

    # Host / NixOS tooling extras
    systemd
    libinput

    llvmPackages.llvm

    # Secrets (#340): sops edits secrets/*.json with the operator's ssh key; ssh-to-age
    # derives a host's ageRecipient from its host key (common/fleet.nix).
    sops
    ssh-to-age
  ];

  env = {
    RUST_BACKTRACE = "1";
    RUST_LOG = "debug";
    NIXPKGS_ALLOW_UNFREE = "1";
    LLVM_COV = "${pkgs.llvmPackages.llvm}/bin/llvm-cov";
    LLVM_PROFDATA = "${pkgs.llvmPackages.llvm}/bin/llvm-profdata";
  };

  scripts = {
    # `dev check`, `dev test nushell`, ...: bin/dev on PATH inside the shell
    # (and under direnv). bin/dev with no arguments lists every command.
    dev.exec = ''exec "$DEVENV_ROOT/bin/dev" "$@"'';
    format.exec = "moon run dotfiles:format";
    # Dotfiles-appropriate targets for git-hooks-prek entry points.
    pre-push.exec = ''
      unset GIT_INDEX_FILE GIT_PREFIX || true
      moon run dotfiles:test
    '';
    pre-commit.exec = ''
      unset GIT_INDEX_FILE GIT_PREFIX || true
      moon run dotfiles:test --affected
    '';
  };

  # Project-specific hooks (affected tests on commit).
  git-hooks.hooks = {
    moon-test = {
      enable = true;
      stages = ["pre-commit"];
      name = "moon test (affected)";
      description = "Run moon :test --affected on changed files";
      pass_filenames = false;
      always_run = true;
      entry = hookCmd "moon run dotfiles:test --affected";
    };
    moon-coverage = {
      enable = false;
    };
  };
}
