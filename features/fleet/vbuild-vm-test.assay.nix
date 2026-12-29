# Colocated suite for features/fleet/vbuild-vm-test.nix — the shape of the two-node test,
# evaluated, not built (building it boots two VMs; see the file's header).
let
  assay = import ./../../common/assay/default.nix;
  nixos = import ./../../common/assay/nixos.nix;
  inherit (nixos) lib;
  pkgs = nixos.flakeInputs.nixpkgs.legacyPackages.x86_64-linux;

  test = import ./vbuild-vm-test.nix {inherit pkgs;};
  inherit (test.nodes) client;
  inherit (test.nodes) builder;
  machine = builtins.head client.nix.buildMachines;
  untrusted = import ./vbuild-vm-test.nix {
    inherit pkgs;
    untrusted = true;
  };
  uMachine = builtins.head untrusted.nodes.client.nix.buildMachines;
in
  assay.suite "vbuild-vm-test" {
    twoNodes = assay.eq (builtins.attrNames test.nodes) ["builder" "client"];

    # The client runs the feature under test, not a copy of its settings.
    clientHookIsVbuild = assay.eq (lib.hasInfix "/bin/vbuild " client.nix.settings.build-hook) true;

    # The builder-only feature is what forces the remote build: the builder has it,
    # the machines entry advertises it, the client lacks it.
    featureOnlyOnTheBuilder = assay.eq [
      (builtins.elem "vbuild-remote" builder.nix.settings.system-features)
      (builtins.elem "vbuild-remote" machine.supportedFeatures)
      (builtins.elem "vbuild-remote" (client.nix.settings.system-features or []))
    ] [true true false];

    # Builders come from nix.buildMachines (/etc/nix/machines), as on the fleet.
    machinesFileDriven = assay.eq [client.nix.distributedBuilds machine.hostName] [true "builder"];

    # No substituters: every path either machine needs is copied or built here.
    offline = assay.eq [client.nix.settings.substituters builder.nix.settings.substituters] [[] []];

    # vbuild-vm-untrusted (#342): the client connects as tom, whom the builder does not
    # trust; the client signs its builds with a key the builder trusts.
    untrustedNamed = assay.eq untrusted.name "vm-test-run-vbuild-untrusted";
    untrustedConnectsAsTom = assay.eq uMachine.sshUser "tom";
    untrustedBuilderTrustsOnlyRoot =
      assay.eq (builtins.filter (u: u != "root") untrusted.nodes.builder.nix.settings.trusted-users) [];
    untrustedClientSigns = assay.eq untrusted.nodes.client.nix.settings.secret-key-files ["/etc/vbuild-test/sign-key"];
    untrustedHookIsVbuild = assay.eq (lib.hasInfix "/bin/vbuild " untrusted.nodes.client.nix.settings.build-hook) true;
    trustedVariantUnchanged = assay.eq machine.sshUser "root";
  }
