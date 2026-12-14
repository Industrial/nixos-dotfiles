# WebAuthn acceptance test for vwebbrowser (#819): security keys, with no real
# key and nobody's hands.
#
#   nix build .#checks.x86_64-linux.vwebbrowser-webauthn-vm -L
#
# server: vm-common's nginx, plus a relying party (tests/fixtures/webauthn/rp.py,
#   python-fido2) behind https://site.test/rp/ that verifies every answer on
#   its side: origin, challenge, RP ID hash, signature, the user-verified flag.
# client: vm-common's X11 session, on a QEMU built with its two emulated
#   security keys (`canokeySupport`, `u2fEmuSupport`; nixpkgs builds neither
#   in by default, so this check builds QEMU itself and is a check of its own,
#   not part of vwebbrowser-vm). The test plugs them in and out through the
#   QEMU monitor:
#     canokey       a FIDO2 key (CTAP2, with a PIN once one is set); it
#                   answers a touch by itself
#     u2f-emulated  a U2F-only key (CTAP1)
#
# webauthn.html (tests/fixtures/site) runs one step per load and puts the
# outcome in the title; the security-key dialog's own title says what it
# waits for ("Insert your security key", "Security key PIN", "Wrong security
# key PIN"), so the assertions read window titles through xdotool.
#
# What it proves:
# - the page gets PublicKeyCredential and navigator.credentials;
# - no key: the dialog asks for one, and the request ends NotAllowedError at
#   the page's timeout; Escape in the dialog ends it at once;
# - a key plugged in is the user's to use (the hidraw node's ACL);
# - registration and sign-in, verified by the relying party;
# - a key the site excludes is InvalidStateError, and the dialog says why;
# - with a PIN and user verification required: a wrong PIN asks again, the
#   right one signs in (the relying party checks the flag), and the PIN is in
#   no file under the home and not in the log;
# - a frame from another origin that posts to the script message handler
#   itself gets nothing, and no dialog shows;
# - the U2F-only key registers and signs in;
# - the browser exits 0.
{pkgs}: let
  inherit (pkgs) lib;
  common = import ./vm-common.nix {inherit pkgs;};
  inherit (common) host launch;

  pin = "271828";
  rpPort = 8819;

  # One python for the relying party (server) and for setting the key's PIN
  # (client): python-fido2 is both a WebAuthn server and a CTAP client.
  python = pkgs.python3.withPackages (p: [p.fido2]);

  setPin = pkgs.writeText "vwebbrowser-webauthn-set-pin.py" ''
    import sys
    from fido2.ctap2 import ClientPin, Ctap2
    from fido2.hid import CtapHidDevice

    device = next(CtapHidDevice.list_devices())
    ClientPin(Ctap2(device)).set_pin(sys.argv[1])
  '';

  # What the plugged-in key says it is (the test log shows it).
  describe = pkgs.writeText "vwebbrowser-webauthn-describe.py" ''
    from fido2.ctap2 import Ctap2
    from fido2.hid import CtapHidDevice

    for device in CtapHidDevice.list_devices():
        print("capabilities:", device.capabilities, "version:", device.device_version)
        try:
            info = Ctap2(device).get_info()
            print("versions:", info.versions, "options:", info.options, "pin protocols:", info.pin_uv_protocols)
        except Exception as e:
            print("no CTAP2:", type(e).__name__, e)
  '';
in
  pkgs.testers.runNixOSTest {
    name = "vwebbrowser-webauthn";

    nodes.server = {
      imports = [common.server];
      services.nginx.virtualHosts.${host}.locations."/rp/".proxyPass = "http://127.0.0.1:${toString rpPort}";
      systemd.services.webauthn-rp = {
        description = "WebAuthn relying party (test fixture)";
        wantedBy = ["multi-user.target"];
        serviceConfig = {
          ExecStart = "${python}/bin/python3 ${./tests/fixtures/webauthn/rp.py} ${host} ${toString rpPort}";
          DynamicUser = true;
        };
      };
    };

    nodes.client = {
      imports = [common.client];
      # The emulated keys, and a USB 3 bus to plug them into.
      virtualisation.qemu.package = lib.mkForce (pkgs.qemu_test.override {
        canokeySupport = true;
        u2fEmuSupport = true;
      });
      virtualisation.qemu.options = ["-device qemu-xhci,id=keys"];
      environment.systemPackages = [python pkgs.acl];
    };

    testScript = ''
      ${common.prelude}
      import os

      vwb_log = "/home/alice/.local/state/vwebbrowser/log"
      run = 0

      def step(query: str, token: str | None, timeout: int = 120) -> str:
          """Load webauthn.html?<query>; with `token`, wait for that title."""
          global run
          run += 1
          key("ctrl+l")
          client.succeed(as_alice(f"xdotool type --delay 20 'https://${host}/webauthn.html?{query}&n={run}'"))
          key("Return")
          want = f"{token}-{run}" if token else ""
          if token:
              wait_title(want, timeout)
          return want

      def dialog(name: str, timeout: int = 60) -> None:
          """The security-key dialog titled `name` is up; it gets the keys."""
          try:
              client.wait_until_succeeds(as_alice(f"xdotool search --name '^{name}$'"), timeout=timeout)
          except Exception:
              # What is on the screen instead, and what the browser logged.
              client.execute(as_alice("sh -c 'for w in $(xdotool search --class vwebbrowser); do xdotool getwindowname $w; done'") + " >&2")
              client.execute(f"cat /tmp/vwb.log >&2; tail -n 40 {vwb_log} >&2")
              client.screenshot("webauthn-no-dialog")
              raise
          client.succeed(as_alice(
              f"sh -c 'w=$(xdotool search --name \"^{name}$\" | head -1);"
              " xdotool windowactivate --sync $w || xdotool windowfocus --sync $w'"
          ))

      def no_dialog() -> None:
          for name in ["Touch your security key", "Insert your security key", "Security key PIN", "Wrong security key PIN", "Security key"]:
              client.fail(as_alice(f"xdotool search --name '^{name}$'"))

      def plug(device: str) -> None:
          client.send_monitor_command(f"device_add {device},id=key,bus=keys.0")
          # udev's fido_id marks it a security token, and the seat's user gets it.
          client.wait_until_succeeds("getfacl -p /dev/hidraw* 2>/dev/null | grep -q '^user:alice:rw'", timeout=60)
          print(client.succeed("${python}/bin/python3 ${describe}"))

      def unplug() -> None:
          client.send_monitor_command("device_del key")
          client.wait_until_fails("getfacl -p /dev/hidraw* 2>/dev/null | grep -q '^user:alice:rw'", timeout=60)

      def assert_no_pin() -> None:
          _, out = client.execute("grep -rls ${pin} /home/alice")
          files = out.split()
          assert not files, f"the security key's PIN is on disk: {files}"

      start_all()
      server.wait_for_unit("nginx.service")
      server.wait_for_unit("webauthn-rp.service")
      server.wait_for_open_port(443)
      server.wait_for_open_port(${toString rpPort})
      client.wait_for_x()
      client.wait_for_file("/home/alice/.Xauthority")
      client.succeed("xauth merge ~alice/.Xauthority")
      client.wait_until_succeeds(as_alice("wmctrl -m"), timeout=120)

      with subtest("a page gets PublicKeyCredential and navigator.credentials; no built-in authenticator is claimed"):
          client.succeed(as_alice("${launch} 'https://${host}/webauthn.html?step=ready' >/dev/null 2>&1 &"))
          wait_title("WA-ready-function-function-uvpa_false")

      with subtest("no key: the dialog asks for one, and the request ends at the page's timeout"):
          step("step=register&timeout=10000", None)
          dialog("Insert your security key")
          client.screenshot("webauthn-touch")
          wait_title(f"WA-register-NotAllowedError-{run}", timeout=60)
          no_dialog()

      with subtest("Escape in the dialog ends the request at once"):
          step("step=register", None)
          dialog("Insert your security key")
          key("Escape")
          wait_title(f"WA-register-NotAllowedError-{run}", timeout=20)
          no_dialog()
          client.succeed(f"grep -q 'security key for ${host}: cancelled (by the user)' {vwb_log}")

      with subtest("a FIDO2 key registers and signs in; the relying party verifies both"):
          plug("canokey,file=" + os.path.join(os.environ.get("TMPDIR", "/tmp"), "canokey.bin"))
          step("step=register", "WA-register-OK")
          step("step=authenticate", "WA-authenticate-OK")
          no_dialog()

      with subtest("a key the site excludes is InvalidStateError, and the dialog says why until it is closed"):
          step("step=register&exclude=1", None)
          dialog("Security key")
          client.screenshot("webauthn-excluded")
          key("Escape")
          client.wait_until_fails(as_alice("xdotool search --name '^Security key$'"), timeout=30)
          wait_title(f"WA-register-InvalidStateError-{run}", timeout=30)

      with subtest("with a PIN and verification required: a wrong PIN asks again, the right one signs in"):
          client.succeed("${python}/bin/python3 ${setPin} ${pin}")
          print(client.succeed("${python}/bin/python3 ${describe}"))
          step("step=authenticate&uv=required", None)
          dialog("Security key PIN")
          client.screenshot("webauthn-pin")
          client.succeed(as_alice("sh -c 'xdotool type --delay 40 000000; xdotool key Return'"))
          dialog("Wrong security key PIN")
          client.succeed(as_alice("sh -c 'xdotool type --delay 40 ${pin}; xdotool key Return'"))
          wait_title(f"WA-authenticate-OK-{run}", timeout=60)
          no_dialog()
          assert_no_pin()
          client.fail(f"grep -q ${pin} {vwb_log}")

      with subtest("a frame from another origin that posts to the handler itself gets nothing, and no dialog shows"):
          step("step=frame", None)
          # refused: every answer was a refusal. no-handler: WebKit no longer
          # shows the handler to frames at all, which is as good.
          try:
              client.wait_until_succeeds(as_alice("xdotool getactivewindow getwindowname") + " | grep -Eq '^WA-frame-(refused|no-handler)-'", timeout=60)
          except Exception:
              client.execute("echo " + shlex.quote(f"window title: {title()}") + " >&2")
              raise
          no_dialog()
          if "refused" in title():
              client.succeed(f"grep -q \"security-key request that was not from the page's own top frame was refused\" {vwb_log}")

      with subtest("a U2F-only key registers and signs in"):
          unplug()
          client.succeed("curl --fail -sS -X POST https://${host}/rp/reset")
          plug("u2f-emulated")
          step("step=register", "WA-register-OK")
          step("step=authenticate", "WA-authenticate-OK")

      with subtest("closing the window exits 0, and the PIN is nowhere"):
          client.succeed(as_alice("wmctrl -c WA-authenticate-OK"))
          client.wait_for_file("/tmp/vwb.exit", timeout=60)
          assert client.succeed("cat /tmp/vwb.exit").strip() == "0"
          assert_no_pin()
    '';
  }
