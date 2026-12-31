# Live-switch gate for features.network.vwebbrowser.default (#492), the take-over of the
# default browser on drakkar. The node is drakkar's own configuration
# (features/nixos/etc-overlay/node.nix: every profile and feature, the real STIG and
# hardening, its /etc overlay), booted WITHOUT the default and with the user's own
# ~/.config/mimeapps.list pinning librewolf the way drakkar's GNOME wrote it. Then
#
#   1. switches LIVE into the default (switch-to-configuration test),
#   2. switches LIVE out again (the rollback: the one host line removed),
#
# and after the boot and each switch probes as the user (non-root), in a GNOME
# environment: `xdg-mime query default` for html, xhtml, http and https, `gio mime` for
# https (what GNOME itself resolves), and `xdg-open https://site.test` starting the
# expected browser process on a private Xvfb, the other one not.
#
#   nix build .#checks.x86_64-linux.vwebbrowser-live-switch
{
  pkgs,
  inputs,
}: let
  inherit (inputs.nixpkgs) lib;
  host = import ../../nixos/etc-overlay/node.nix {inherit inputs;};
  user = host.settings.username;
  webTypes = ["text/html" "application/xhtml+xml" "x-scheme-handler/http" "x-scheme-handler/https"];
in
  pkgs.testers.runNixOSTest {
    name = "vwebbrowser-live-switch";
    inherit (host) node;

    nodes.machine = {
      config,
      extendModules,
      ...
    }: {
      imports = [host.module];
      options.vwb492 = {
        withDefault = lib.mkOption {
          type = lib.types.raw;
          description = "This node with features.network.vwebbrowser.default on.";
        };
        isDefaultVariant = lib.mkEnableOption "the extension of the node with the default on";
      };
      config = {
        # drakkar as it runs: its /etc overlay is on (node.nix turns it off for its own gates).
        features.nixos.etc-overlay.enable = lib.mkOverride 50 true;
        # Boots without the default, whatever the host says; the extension turns it on.
        features.network.vwebbrowser.default = lib.mkOverride 60 false;
        system.switch.enable = true;
        environment.variables.VWEBBROWSER_HARDWARE_ACCELERATION = "never";
        # The VM holds no age key: sops cannot decrypt the operator's password hash, and
        # without it userborn never creates the user (#1047). A stand-in, in this test only;
        # it guards nothing, so gitleaks may skip this one line.
        features.security.sops.operatorPassword.enable = lib.mkForce false;
        users.users.${user}.initialPassword = "vwb492-stand-in"; # gitleaks:allow
        vwb492.withDefault = extendModules {
          modules = [
            {
              features.network.vwebbrowser.default = lib.mkForce true;
              vwb492.isDefaultVariant = true;
            }
          ];
        };
        # The switch target reaches the VM's store this way (the script drops its context).
        system.extraDependencies = lib.optional (!config.vwb492.isDefaultVariant) config.vwb492.withDefault.config.system.build.toplevel;
      };
    };

    testScript = {nodes, ...}: let
      base = nodes.machine;
      on = base.vwb492.withDefault.config;
      uid = toString base.users.users.${user}.uid;
      # drakkar's ~/.config/mimeapps.list, the web lines of its [Default Applications].
      pin = pkgs.writeText "librewolf-pin" ("[Default Applications]\n" + lib.concatMapStrings (t: "${t}=librewolf.desktop\n") webTypes);
    in ''
      import shlex

      USER = "${user}"
      UID = "${uid}"
      TYPES = ${builtins.toJSON webTypes}
      on_system = "${on.system.build.toplevel}"

      def as_user(cmd):
          env = (f"XDG_CURRENT_DESKTOP=GNOME XDG_RUNTIME_DIR=/run/user/{UID} "
                 f"DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/{UID}/bus DISPLAY=:99 GDK_BACKEND=x11 ")
          # drakkar's login shell is nushell: bash, with the login environment (/etc/profile).
          return f"su - {USER} -s /run/current-system/sw/bin/bash -c " + shlex.quote(env + cmd)

      def running(proc):
          return machine.execute(f"pgrep -u {USER} -f {shlex.quote(proc)}")[0] == 0

      def probe(label, want, proc, other):
          for t in TYPES:
              got = machine.succeed(as_user(f"xdg-mime query default {t}")).strip()
              print(f"VWB492 [{label}] xdg-mime query default {t} -> {got}")
              assert got == want, f"[{label}] {t}: {got}, wanted {want}"
          gio = machine.succeed(as_user("gio mime x-scheme-handler/https"))
          print(f"VWB492 [{label}] gio mime:\n{gio}")
          assert want in gio.splitlines()[0], f"[{label}] gio default is not {want}"
          machine.succeed(as_user("xdg-open https://site.test >/dev/null 2>&1 &"))
          machine.wait_until_succeeds(f"pgrep -u {USER} -f {shlex.quote(proc)}", timeout=90)
          assert not running(other), f"[{label}] {other} started as well"
          print(f"VWB492 [{label}] xdg-open started {proc}, not {other}")
          machine.succeed(f"pkill -u {USER} -f {shlex.quote(proc)} || true")
          machine.wait_until_fails(f"pgrep -u {USER} -f {shlex.quote(proc)}", timeout=60)

      def link(label):
          _, out = machine.execute(f"readlink /home/{USER}/.config/gnome-mimeapps.list")
          print(f"VWB492 [{label}] ~/.config/gnome-mimeapps.list -> {out.strip() or '(none)'}")
          return out.strip()

      def switch(target, label):
          # rc 4 is a unit that cannot (re)start in a VM (vcache: no tailnet); the probes judge.
          rc, out = machine.execute(f"{target}/bin/switch-to-configuration test 2>&1")
          print(f"VWB492 [{label}] switch rc={rc}\n{out[-3000:]}")

      machine.wait_for_unit("multi-user.target")
      base_system = machine.succeed("readlink -f /run/current-system").strip()

      with subtest("boot drakkar without the default, with the user's librewolf pin"):
          machine.succeed(as_user("mkdir -p ~/.config && cp ${pin} ~/.config/mimeapps.list && chmod 644 ~/.config/mimeapps.list"))
          machine.succeed(f"systemctl start user@{UID}.service")
          machine.succeed("systemd-run --unit vwb492-xvfb ${pkgs.xvfb}/bin/Xvfb :99 -nolisten tcp")
          machine.wait_for_file("/tmp/.X11-unix/X99")
          assert link("off") == ""
          probe("off", "librewolf.desktop", "librewolf", "bin/vwebbrowser")

      with subtest("live switch INTO the default"):
          switch(on_system, "in")
          assert link("in") == "/etc/xdg/vwebbrowser/mimeapps.list"
          machine.succeed("grep -qx 'x-scheme-handler/https=io.github.Industrial.vwebbrowser.desktop' /etc/xdg/mimeapps.list")
          probe("in", "io.github.Industrial.vwebbrowser.desktop", "bin/vwebbrowser", "librewolf")
          # The user's own file is untouched.
          machine.succeed(f"cmp ${pin} /home/{USER}/.config/mimeapps.list")

      with subtest("live switch OUT of the default (the rollback)"):
          switch(base_system, "out")
          assert link("out") == ""
          probe("out", "librewolf.desktop", "librewolf", "bin/vwebbrowser")
          machine.succeed(f"cmp ${pin} /home/{USER}/.config/mimeapps.list")
    '';
  }
