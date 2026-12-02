# Colocated suite: V-268153 — baseline change notification: vfim by default, AIDE as the
# one rollback.
let
  assay = import ./../../../../common/assay/default.nix;
  nixpkgsLib = (import <nixpkgs> {}).lib;

  control = {
    vfim ? null,
    aideMailTo ? null,
  }:
    import ./V-268153.nix {
      lib = nixpkgsLib;
      pkgs = {
        aide = "aide-pkg";
        system-sendmail = "sendmail-pkg";
      };
      config =
        {security.stig = {inherit aideMailTo;};}
        // nixpkgsLib.optionalAttrs (vfim != null) {features.security.vfim.enable = vfim;};
    };

  verdict = mod: (builtins.head mod.assertions).assertion;

  plain = control {};
  onHost = control {vfim = true;};
  rolledBackUnset = control {vfim = false;};
  rolledBack = control {
    vfim = false;
    aideMailTo = "security@example.com";
  };
in
  assay.suite "stig-V-268153" {
    # vfim is the default path: the control brings the feature in, and needs no address.
    importsVfim = assay.eq (map toString plain.imports) [(toString ./../../vfim)];
    vfimNeedsNoAddress = assay.eq [(verdict plain) (verdict onHost)] [true true];
    noAideOnTheVfimPath = assay.eq [plain.environment.systemPackages plain.environment.etc plain.systemd.services] [[] {} {}];

    # The rollback: vfim off brings AIDE back, which refuses to build without a destination,
    # because the fix text's own address would discard every report.
    rollbackRefusesWithoutADestination = assay.eq (verdict rolledBackUnset) false;
    messageRejectsThePlaceholder =
      assay.eq (builtins.match ".*notareal\\.email.*" (builtins.head rolledBackUnset.assertions).message != null) true;
    rollbackAcceptsADestination = assay.eq (verdict rolledBack) true;
    rollbackInstallsAide = assay.eq rolledBack.environment.systemPackages ["aide-pkg"];

    # The config file must be read-only, per the fix text.
    configIsReadOnly = assay.eq rolledBack.environment.etc."aide.conf".mode "0444";

    # Watches the paths that constitute "baseline configuration" on NixOS: generated /etc and
    # the bootloader (the same roots as vfim's default).
    watchesEtc = assay.eq (builtins.match ".*/etc    Config.*" rolledBack.environment.etc."aide.conf".text != null) true;
    watchesBoot = assay.eq (builtins.match ".*/boot   Full.*" rolledBack.environment.etc."aide.conf".text != null) true;
    excludesVolatilePaths =
      assay.eq (builtins.match ".*!/etc/machine-id.*" rolledBack.environment.etc."aide.conf".text != null) true;

    # A systemd timer, not the fix text's cron job piping to /bin/mail — which does not exist
    # on NixOS.
    usesSystemdNotCron = assay.eq rolledBack.systemd.services.stig-aide-check.startAt "Sun 00:00";
    doesNotUseBinMail =
      assay.eq (builtins.match ".*/bin/mail.*" rolledBack.systemd.services.stig-aide-check.script) null;

    # Re-initialises when there is no database, so a deploy does not produce a report in which
    # every file looks tampered with.
    initialisesOnFirstRun =
      assay.eq (builtins.match ".*--init.*" rolledBack.systemd.services.stig-aide-check.script != null) true;
  }
