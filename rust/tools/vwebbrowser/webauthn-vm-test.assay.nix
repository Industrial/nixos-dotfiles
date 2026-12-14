# Colocated suite for rust/tools/vwebbrowser/webauthn-vm-test.nix — the shape
# of the WebAuthn test, evaluated, not built (building it builds QEMU and
# boots two VMs; see the file's header).
let
  assay = import ./../../../common/assay/default.nix;
  nixos = import ./../../../common/assay/nixos.nix;
  inherit (nixos) lib;
  pkgs = nixos.flakeInputs.nixpkgs.legacyPackages.x86_64-linux;

  test = import ./webauthn-vm-test.nix {inherit pkgs;};
  inherit (test.nodes) client server;
  vhost = server.services.nginx.virtualHosts."site.test";
  qemu = client.virtualisation.qemu.package;
in
  assay.suite "vwebbrowser-webauthn-vm-test" {
    twoNodes = assay.eq (builtins.attrNames test.nodes) ["client" "server"];

    # The relying party verifies on the server, behind the HTTPS site (a page
    # may use a security key over https only).
    relyingPartyBehindTheSite = assay.eq [vhost.onlySSL (lib.hasPrefix "http://127.0.0.1:" vhost.locations."/rp/".proxyPass)] [true true];
    relyingPartyIsAService = assay.eq (lib.hasInfix "rp.py site.test" server.systemd.services.webauthn-rp.serviceConfig.ExecStart) true;

    # The client's QEMU has both emulated keys, and a USB bus to plug them into.
    qemuHasTheKeys = assay.eq (map (flag: builtins.elem flag qemu.configureFlags) ["--enable-canokey" "--enable-u2f"]) [true true];
    usbBusForTheKeys = assay.eq (builtins.any (lib.hasInfix "qemu-xhci,id=keys") client.virtualisation.qemu.options) true;

    # The browser under test is this crate's package; getfacl reads the key's ACL.
    installsTheCrate = assay.eq (builtins.elem "vwebbrowser" (map lib.getName client.environment.systemPackages)) true;
    clientHasGetfacl = assay.eq (builtins.elem "acl" (map lib.getName client.environment.systemPackages)) true;
  }
