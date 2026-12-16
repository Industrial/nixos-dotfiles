# Colocated suite for features/security/tailscale-guest/test.nix. Evaluates the test's
# nodes; no VM is booted here (`nix build .#checks.x86_64-linux.tailscale-guest-vm` runs it).
let
  assay = import ../../../common/assay/default.nix;
  nixos = import ../../../common/assay/nixos.nix;
  pkgs = nixos.flakeInputs.nixpkgs.legacyPackages.x86_64-linux;

  test = import ./test.nix {inherit pkgs;};
  m = test.nodes.machine;
  s = m.specialisation.guest.configuration;
in
  assay.suite "tailscale-guest-vm-test" {
    named = assay.eq test.name "vm-test-run-tailscale-guest-vm";
    # The home daemon as the fleet runs it, in both configurations.
    homeDaemon = assay.eq [m.services.tailscale.enable s.services.tailscale.enable (builtins.elem "tailscale0" m.networking.firewall.trustedInterfaces)] [true true true];
    # The live switch: the booted system has no guest daemon, the specialisation does.
    bootsWithout = assay.eq (m.systemd.services ? tailscale-guest) false;
    switchesInto = assay.eq [s.systemd.services.tailscale-guest.serviceConfig.User s.features.security.tailscale-guest.operator] ["tailscale-guest" "alice"];
    # An operator and somebody who is not.
    twoUsers = assay.eq [m.users.users.alice.isNormalUser m.users.users.bob.isNormalUser] [true true];
    # A real control server and a peer that runs sshd, for the inbound and outbound halves.
    controlServerAndPeer = assay.eq [test.nodes.headscale.services.headscale.enable test.nodes.peer.services.openssh.enable] [true true];
  }
