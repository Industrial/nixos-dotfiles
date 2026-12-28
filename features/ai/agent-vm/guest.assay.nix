# Colocated suite for features/ai/agent-vm/guest.nix: the guest system every slot runs, read off
# the feature's own evaluation of it.
let
  assay = import ../../../common/assay/default.nix;
  nixos = import ../../../common/assay/nixos.nix;
  inherit (nixos) lib;

  cfg = nixos.eval {
    modules = [
      ./default.nix
      {features.ai.agent-vm.guestPackages = [];}
    ];
  };
  g = cfg.features.ai.agent-vm.guest.config;
  post = g.systemd.services.agent-session.serviceConfig.ExecStartPost;
  # The guest's shell init (every login and ssh command), as lines.
  initLines = lib.splitString "\n" g.environment.extraInit;
  lineOf = needle: lib.lists.findFirstIndex (lib.hasInfix needle) null initLines;
in
  assay.suite "ai-agent-vm-guest" {
    # The same CID and no tap in the system: both are the slot's, at run time.
    sharedCid = assay.eq g.microvm.vsock.cid 3;
    tapAtRunTime = assay.eq [g.microvm.interfaces (g.microvm.extraArgsScript != null)] [[] true];
    # The overlay for the guest's own builds is the per-session volume.
    overlayOnTheVolume = assay.eq (map (v: v.mountPoint) g.microvm.volumes) [g.microvm.writableStoreOverlay];
    # The address and proxy come from the host, before the network is wanted.
    addressFromTheHost = assay.eq [g.systemd.services.agent-net.serviceConfig.EnvironmentFile (builtins.elem "network-online.target" g.systemd.services.agent-net.before)] ["/work/.session/net.env" true];
    # The clone is the agent's, in /work, never root's.
    cloneAsAgent = assay.eq [g.systemd.services.agent-session.serviceConfig.User (lib.hasInfix "/work/repo" g.systemd.services.agent-session.serviceConfig.ExecStart)] ["agent" true];
    # #1021: the clone's .claude/ is writable for settings.local.json, also when the
    # repository makes it a link into a submodule the guest has not checked out: the last
    # step after the clone, as the service's user (the agent), on the clone.
    claudeDirAfterClone = assay.eq (lib.hasInfix "agent-claude-dir /work/repo" (lib.last post)) true;
    # #1021: without a gateway nothing accepts vagent's session bearer, so the guest drops it
    # (Claude Code sent it to api.anthropic.com: the remote managed settings 401); with one,
    # ANTHROPIC_BASE_URL keeps it and turns the remote managed settings fetch off.
    bearerOnlyWithGateway = assay.eq (builtins.elem "if [ -z \"\${ANTHROPIC_BASE_URL-}\" ]; then unset CLAUDE_CODE_OAUTH_TOKEN; fi" initLines) true;
    # Dropped after session.env is read, or it would drop nothing.
    bearerDroppedAfterSessionEnv = assay.eq (lineOf ". /work/.session/session.env" < lineOf "unset CLAUDE_CODE_OAUTH_TOKEN") true;
    agentUid = assay.eq g.users.users.agent.uid 1000;
    noRootPassword = assay.eq g.users.users.root.hashedPassword "!";
    noTimeOrDocs = assay.eq [g.services.timesyncd.enable g.documentation.enable] [false false];
  }
