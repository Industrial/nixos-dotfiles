{
  lib,
  settings,
  ...
}: {
  # Leaving the /etc overlay (features/nixos/etc-overlay, GH-185) has to work in every
  # generation that does not enable it, so that half lives here, on every host.
  imports = [./etc-overlay/exit.nix];

  # Locale configuration - ensures locales are pre-generated at system level
  # (prevents pressure-vessel/steamrt from regenerating on every game launch)
  i18n = {
    defaultLocale = "en_US.UTF-8";
    supportedLocales = [
      "en_US.UTF-8/UTF-8"
      "C.UTF-8/UTF-8"
    ];
  };

  system = {
    inherit (settings) stateVersion;
  };

  nix = {
    settings = {
      # Enable parallel builds
      max-jobs = "auto";
      cores = 0;

      # Binary cache substituters for faster builds
      substituters = [
        "https://cache.nixos.org"
        "https://nix-community.cachix.org"
        "https://devenv.cachix.org"
      ];

      # Trusted public keys for binary caches
      trusted-public-keys = [
        "cache.nixos.org-1:6NCHdD59X431o0gWypbMrAURkbJ16ZPMQFGspcDShjY="
        # https://nix-community.org/cache/
        "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
        # https://devenv.sh/binary-caching/
        "devenv.cachix.org-1:w1cLUi8dv3hnoSPGAuibQv+f9TZLr6cv/Hm9XgU50cw="
      ];

      # Enable experimental features for better performance
      experimental-features = ["nix-command" "flakes"];

      # Allow import from derivation for better caching
      allow-import-from-derivation = true;

      # Enable auto-optimise-store for better performance
      auto-optimise-store = true;

      # Set build timeout
      build-timeout = 3600;

      # Set build directory outside temporary file system to accomodate big
      # builds.
      build-dir = "/var/temproot";

      # Enable sandbox for security
      sandbox = true;

      # Enable keep-derivations for better caching
      keep-derivations = true;

      # Enable keep-outputs for better caching
      keep-outputs = true;
    };

    # Configure garbage collection
    gc = {
      automatic = true;
      dates = "weekly";
      options = "--delete-older-than 30d";
    };
  };

  nixpkgs = {
    inherit (settings) hostPlatform;
    config = {
      allowUnfree = true;
      # Allow insecure packages (required for some gaming applications)
      permittedInsecurePackages = [
        "mbedtls-2.28.10"
      ];
    };
    overlays = [
      # Disable openldap tests (flaky syncreplication test)
      (final: prev: {
        openldap = prev.openldap.overrideAttrs (old: {
          doCheck = false;
        });
      })
      # pipx 1.14.0 check phase fails on pytest parametrize in test_inject.py
      (final: prev: let
        disablePipxCheck = pkg:
          pkg.overridePythonAttrs (old: {
            doCheck = false;
          });
      in {
        pipx = disablePipxCheck prev.pipx;
        python314Packages = prev.python314Packages.override {
          overrides = self: super: {
            pipx = disablePipxCheck super.pipx;
          };
        };
      })
      # nixpkgs' cargoUseSystemLibs setup hook exports ZSTD_SYS_USE_PKG_CONFIG,
      # AWS_LC_SYS_USE_SYSTEM and friends for every buildRustPackage, but these
      # packages do not carry the matching system libraries: zstd-sys then
      # panics on its pkg-config probe and aws-lc-sys on a missing AWS-LC
      # install. Opt each out so the vendored C sources build instead — the
      # same escape hatch nixpkgs itself uses for tokei. Drop a name once
      # nixpkgs fixes it upstream.
      (final: prev: let
        noSystemLibs = pkg:
          pkg.overrideAttrs (_: {
            dontCargoUseSystemLibs = true;
          });
      in {
        # Pinned ahead of nixpkgs (0.3.6 on master, older in our lock): the
        # runtime has to keep up with Path of Building 2's data. Drop the
        # version, src and cargoHash once nixpkgs carries 0.3.7 or newer.
        rusty-path-of-building = (noSystemLibs prev.rusty-path-of-building).overrideAttrs (_: rec {
          version = "0.3.7";
          src = final.fetchFromGitHub {
            owner = "meehl";
            repo = "rusty-path-of-building";
            tag = "v${version}";
            hash = "sha256-lBFymtahWazHeVYte3E9UOjNvTew9zdLXc6huSPXDak=";
          };
          cargoHash = "sha256-+h0FYTstWDLrlWYatFo3y+owJhUObDTA14IAWwrj2s8=";
        });
        slumber = noSystemLibs prev.slumber;
        ashell = noSystemLibs prev.ashell;
        nushellPlugins =
          prev.nushellPlugins
          // {
            polars = noSystemLibs prev.nushellPlugins.polars;
          };
      })
    ];
  };

  # Cap journal size so a runaway user unit cannot fill /var/log/journal and
  # break dbus-broker reload during nixos-rebuild switch.
  services = {
    journald = {
      settings = {
        Journal = {
          SystemMaxUse = "1G";
          RuntimeMaxUse = "256M";
          MaxFileSec = "1week";
        };
      };
    };
  };
}
