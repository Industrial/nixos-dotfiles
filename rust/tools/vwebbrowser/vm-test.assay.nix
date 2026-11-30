# Colocated suite for rust/tools/vwebbrowser/vm-test.nix — the shape of the
# rendering test, evaluated, not built (building it boots two VMs; see the
# file's header).
let
  assay = import ./../../../common/assay/default.nix;
  nixos = import ./../../../common/assay/nixos.nix;
  inherit (nixos) lib;
  pkgs = nixos.flakeInputs.nixpkgs.legacyPackages.x86_64-linux;

  test = import ./vm-test.nix {inherit pkgs;};
  inherit (test.nodes) client server;
  vhost = server.services.nginx.virtualHosts."site.test";
  hasCa = builtins.any (lib.hasSuffix "/ca.pem") client.security.pki.certificateFiles;
in
  assay.suite "vwebbrowser-vm-test" {
    twoNodes = assay.eq (builtins.attrNames test.nodes) ["client" "server"];

    # The fixtures are served over HTTPS only, by a CA the client trusts.
    httpsOnly = assay.eq [vhost.onlySSL vhost.addSSL vhost.forceSSL] [true false false];
    clientTrustsTheTestCa = assay.eq hasCa true;
    # www.youtube.com: the offline YouTube fixture (#565), served by the server.
    siteTestResolves = assay.eq (builtins.elem ["site.test" "tracker.test" "untrusted.test" "www.youtube.com"] (builtins.attrValues client.networking.hosts)) true;
    youtubeFixtureIsServed = assay.eq (server.services.nginx.virtualHosts."www.youtube.com".onlySSL && lib.hasInfix "adPlacements" server.services.nginx.virtualHosts."www.youtube.com".locations."= /player".return) true;

    # Error pages: untrusted.test has its own (self-signed) certificate, not
    # the CA-signed site one; secret.html is behind basic auth.
    untrustedHasItsOwnCertificate = assay.eq (lib.hasSuffix "/untrusted.pem" server.services.nginx.virtualHosts."untrusted.test".sslCertificate) true;
    secretNeedsSignIn = assay.eq (vhost.locations."= /secret.html".basicAuthFile != null) true;

    # Blocking: the tracker is served over HTTPS too, so an allowed request
    # loads and only the filters can stop it.
    trackerHttpsOnly = assay.eq server.services.nginx.virtualHosts."tracker.test".onlySSL true;

    # Downloads: file.bin is served as an attachment (the response-policy
    # path), and the client reads the state database to check the rows.
    fileBinIsAnAttachment = assay.eq (lib.hasInfix "attachment" vhost.locations."= /file.bin".extraConfig) true;
    clientHasSqlite = assay.eq (builtins.elem "sqlite" (map lib.getName client.environment.systemPackages)) true;

    # No GPU in the VM: hardware acceleration "always" renders blank pages.
    noHardwareAcceleration = assay.eq client.environment.variables.VWEBBROWSER_HARDWARE_ACCELERATION "never";

    # The browser under test is this crate's package, not a copy.
    installsTheCrate = assay.eq (builtins.elem "vwebbrowser" (map lib.getName client.environment.systemPackages)) true;

    # A graphical session with a window manager (wmctrl closes the window).
    x11WithIcewm =
      assay.eq [client.services.xserver.enable client.services.xserver.windowManager.icewm.enable] [true true];
  }
