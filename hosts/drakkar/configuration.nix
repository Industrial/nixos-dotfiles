# Drakkar system configuration (desktop)
{inputs, ...}: let
  # id_effect stays at 0.13 in every repository equilibrium keeps (owner, 2026-12-31: the
  # 0.14.0 rollout was reversed). equilibrium leaves these dependencies where they are; the
  # move to 0.14 is a deliberate, owner-gated change (#1052), not an update pull request.
  # Rollback: drop `map holdIdEffect` below.
  idEffectCrates = map (c: "id_effect${c}") [
    ""
    "_admin"
    "_ai"
    "_auth"
    "_authz"
    "_axum"
    "_cli"
    "_config"
    "_console"
    "_events"
    "_fp"
    "_fsm"
    "_graph"
    "_i18n"
    "_jobs"
    "_kit"
    "_logger"
    "_macro"
    "_mail"
    "_messaging"
    "_node"
    "_opentelemetry"
    "_optics"
    "_platform"
    "_proc_macro"
    "_process"
    "_redis"
    "_resilience"
    "_rpc"
    "_rpc_macros"
    "_sql"
    "_storage"
    "_test"
    "_tokio"
    "_tool"
    "_workflow"
  ];
  holdIdEffect = r:
    if r.github == "Industrial/id_effect"
    then r
    else r // {ignore = (r.ignore or []) ++ idEffectCrates;};
in {
  imports = [
    inputs.disko.nixosModules.disko
    ./disko.nix
    ./filesystems.nix
    ./hardware.nix
  ];

  profiles.ai.enable = true;
  profiles.base.enable = true;
  profiles.communication.enable = true;
  # profiles.creative.enable = true;
  profiles.desktop.enable = true;
  profiles.development.enable = true;
  profiles.gaming.enable = true;

  # OpenHands Agent Canvas, drakkar only — DISABLED in favour of
  # features/ai/paseo (profiles/ai.nix), which is now the single browser surface
  # over this host's coding agents. Agent Canvas is the same category: a web UI
  # driving agent CLIs, on 127.0.0.1:8000.
  #
  # Commented rather than deleted, because its feature carries findings worth
  # keeping — the PYTHONPATH collision this repo's devenv shell causes for any
  # uv/venv tool, and the CLAUDE_CODE_EXECUTABLE fix for the agent SDK's
  # generic-linux `claude`. Read that header before re-enabling anything that
  # drives Claude Code through uvx.
  #
  # Paseo is preferred over it on three counts: packaged in nixpkgs rather than
  # pulled from a third-party flake, hermetic rather than fetching its backend
  # from PyPI on first run, and a declarative service rather than a
  # run-it-yourself CLI.
  # features.ai.openhands.enable = true;

  # Local LLMs are off (owner, 2026-12-04). Tried and parked, each a one-line opt-in:
  #   features.ai.llama-server.enable = true;  llama.cpp router (Vulkan) on 127.0.0.1:9931
  #   features.ai.pi.enable = true;            Pi, the terminal agent for it
  #   features.ai.linger.enable = true;        Linger (plans local models for NVIDIA only)
  # The 8B DeepSeek R1 distills made unreliable tool calls in Pi; see those features.

  # vdeploy (Voltaic) deploys drakkar: the `vdeploy` role in common/fleet.nix (GH-160); comin
  # is gone (GH-225). Rollback: `fleet rollback drakkar` (vswitch, #256).
  features.nix.vdeploy.enable = true;
  # sops-nix canary (#340): secrets/hosts/drakkar.json decrypted with the ed25519 host key
  # to /run/secrets/canary (tom, 0400) by sops-install-secrets.service, before sysinit.target
  # (userborn). Read by nothing, restarts nothing. Rollback: delete this line.
  features.security.sops.canary.enable = true;
  # The operator's password from sops (#341, ADR-0013): operator-password-hash (shared.json)
  # becomes tom's hashedPasswordFile. drakkar runs userborn, so the sops hash REPLACES the
  # current password at this switch and at every activation after it (owner's choice); a
  # passwd here is undone by the next activation. Rollback: delete this line.
  features.security.sops.operatorPassword.enable = true;
  # Store signing (#342, ADR-0007): every local build is signed with drakkar-store-1
  # (nix-store-signing-key from secrets/hosts/drakkar.json, root 0400), and paths signed by
  # any fleet storeKey are trusted. The operator stays trusted for now. Changes nix.conf, so
  # the switch restarts nix-daemon. Rollback: delete this line.
  features.hardening.storeSigning.enable = true;
  # The operator out of nix.settings.trusted-users (#342, ADR-0007): pushes from muninn
  # (vpush, Signed mode) and remote builds from mimir (vbuild) arrive signed by fleet keys.
  # Changes nix.conf, so the switch restarts nix-daemon.
  # Rollback: features.hardening.operatorTrusted = lib.mkForce true;
  features.hardening.operatorTrusted = false;
  features.fleet.nix-remote-builder-server.enable = true;
  features.fleet.remote-access.enable = true;
  # Post-quantum-only ssh: hybrid ML-KEM/sntrup kex, no RSA host key, ed25519 user keys (#350).
  features.network.ssh.modernOnly = true;
  features.monitoring.prometheus-exporter.enable = true;
  # vposture (#347, #351): the security scorecard and the exposure check, after muninn.
  # It reads vci's CVE summary for this host (the scan host). Rollback: delete this line.
  features.monitoring.vposture.enable = true;
  features.nixos.graphics.amd.enable = true;
  # The fleet binary cache (GH-147); its cacheKey in common/fleet.nix is filled in
  # from the first start's journal.
  features.nix.vcache.enable = true;
  # vdaemon-proxy (GH-157): every nix-daemon op logged to the journal as JSON.
  # Rollback: lib.mkForce false, or at runtime the fallback keeps Nix reachable.
  features.nix.vdaemon-proxy.enable = true;
  # ... in conformance mode (GH-183): native answers checked against the daemon's, which
  # clients still get. Counters: /run/vdaemon-proxy/conformance.prom. Rollback: delete.
  features.nix.vdaemon-proxy.conformance = true;
  # ... and answering these itself (GH-183): the ops with 0 diffs in 133,768 real checks;
  # QueryValidPaths after 311 matches and 0 diffs in the shadow (GH-224).
  # Kill switch (root): touch /run/vdaemon-proxy/forward-all. Rollback: lib.mkForce [].
  features.nix.vdaemon-proxy.native = ["IsValidPath" "QueryPathInfo" "QueryValidPaths"];
  # vverify (Voltaic): the store checked against its database weekly, into node_exporter (GH-158).
  features.nix.vverify.enable = true;
  # vbump (Voltaic): per-input flake.lock bumps, one PR each; bin/update/flake runs it (GH-189).
  features.cli.vbump.enable = true;
  # vfetch, the concurrent closure fetcher vdeploy (#159) calls (GH-155), as a CLI.
  features.cli.vfetch.enable = true;
  # vfetch serve: the first substituter, so every substitution here fetches through
  # vfetch (GH-155). Rollback: `lib.mkForce false`, and Nix substitutes directly.
  features.nix.vfetch.enable = true;
  # vfiles (Voltaic): declared dotfiles placed by one linker, not 16 activation scripts (GH-188).
  # Rollback: lib.mkForce false brings the scripts back.
  features.nixos.vfiles.enable = true;
  # vgen (Voltaic) owns generation retention and the boot entries; vgc only collects (GH-190).
  features.nixos.vgen.enable = true;
  # vci's CVE scan (#345, ADR-0011): sbomnix + vulnxscan on each deployed host's toplevel
  # after vci builds it, into /var/lib/vci/scan; a nightly re-scan of main. Advisory statuses.
  # Rollback (the one kept): `features.nix.vci.scan.enable = lib.mkForce false;`.
  features.nix.vci.scan.enable = true;
  # vwatch (Voltaic, #348): DISA's Anduril NixOS STIG, OpenSSH and tracked upstreams watched
  # daily; each change one finding in /var/lib/vwatch/findings and vwatch.prom. Issues stay
  # off until vci's app can write them (#608). Rollback: lib.mkForce false.
  features.security.vwatch.enable = true;
  # vhealth (Voltaic): the probes drakkar's features declare (vcache, node_exporter, sshd,
  # vverify's metrics), checked every minute into node_exporter; `vhealth check` (GH-180).
  features.nix.vhealth.enable = true;
  # equilibrium: Industrial's repositories kept on each other's latest releases, as the
  # operator (the agent uses the operator's Claude Code login), with an installation-wide
  # token of the vbump app. Inert, with a warning, until `vbump-app-key` is in
  # secrets/hosts/drakkar.json (docs/runbooks/equilibrium.md).
  # Rollback: `features.nix.equilibrium.enable = lib.mkForce false;`.
  features.nix.equilibrium.enable = true;
  # The id_effect lockstep train (owner, 2026-12-31: when id_effect updates, every use of it
  # in every project updates too). Every Industrial repository that depends on an id_effect*
  # crate carries the GitHub topic `id-effect-train`, and equilibrium makes each a member on
  # its next pass, listed below or not (a listed one keeps its own settings). Until the hold
  # above is dropped (x0-drop-hold), a found repository holds id_effect too.
  # Rollback: drop `discover`; the listed repositories stay.
  features.nix.equilibrium.discover = {
    topic = "id-effect-train";
    ignore = idEffectCrates;
  };
  # In every agent brief of the train: the 0.15 helpers that replace copied code.
  features.nix.equilibrium.agent.guide = ''
    The id_effect lockstep train (0.13 to 0.15): every id_effect* crate of a repository moves
    to the same new version, exact pins stay exact (types from two id_effect versions do not
    unify). Port to the new API (id_effect's CHANGELOG, 0.14.0 and 0.15.0), then adopt the
    upstream helpers where this repository copied them, and delete the copies:
    id_effect::from_result(r) for a local `lifted` (a Result made a ready succeed/fail);
    Schedule::transient(base, retries) for hand-rolled jittered exponential backoff;
    Effect::repeat_catching(make, schedule, on_failure) for a daemon loop that reports a
    failure and goes on; id_effect_cli::main_code / main_code_with, on_executor and Failed for
    a copied main, exit-code or usage wrapper.
  '';
  features.nix.equilibrium.repos = map holdIdEffect [
    {github = "Industrial/id_effect";}
    # Released by hand (every Voltaic release so far; 4.0.0 is owner-gated, voltaic#503).
    # equilibrium cannot relock it either: its crates' src/ is generated from vlt/
    # (Industrial/equilibrium#41), and a release it cannot prepare stalls every dependent.
    {
      github = "Industrial/voltaic";
      release = false;
    }
    {github = "Industrial/id_vassay";}
    # equilibrium updates itself too (Voltaic included): its own pull request, its agent.
    {github = "Industrial/equilibrium";}
    # The id_v* tools (#875). Their own dependencies (id_effect, voltaic) are bumped by
    # pull request, and their releases cascade: equilibrium opens a release pull request
    # (version, Cargo.lock, CHANGELOG.md) and tags its merge; the tool's own publish.yml
    # makes the GitHub Release and publishes (Industrial/equilibrium#13; tags unsigned,
    # owner 2026-12-22).
    {github = "Industrial/id_voomkiller";}
    # vagent (#649): released with CARGO_REGISTRY_TOKEN until Trusted Publishing is set up.
    {github = "Industrial/id_vagent";}
    # vrun (#946), released the same way.
    {github = "Industrial/id_vrun";}
    # The agent cockpit's parts (#402, vatlas): the VMs' LLM gateway, the session daemon and the
    # desktop app, released the same way.
    {github = "Industrial/id_vgateway";}
    {github = "Industrial/id_vpilot";}
    {github = "Industrial/id_vatlas";}
    # The BDD runner and change language (id_vbdd): vatlas' and vpilot's spec trees run on it.
    {github = "Industrial/id_vbdd";}
    # The coverage gate of every id_v* repo (#1032): .vlt line coverage from llvm-cov.
    {github = "Industrial/id_vcov";}
    # The rust/tools crates moved to their own repositories (#1032).
    {github = "Industrial/id_vtailnet";}
    {github = "Industrial/id_vhealth";}
    {github = "Industrial/id_vposture";}
    {github = "Industrial/id_vwatch";}
    # The Nix store primitives (formerly rust/tools/nix-store-core) and the closure differ
    # (#1032): crates.io libraries the store tools take under their old names.
    {github = "Industrial/id_vstore";}
    # The tools that moved out of assay (2026-12-31), released the same way.
    {github = "Industrial/id_vnixq";}
    {github = "Industrial/id_vdrv";}
    {github = "Industrial/id_vnixfetch";}
    {github = "Industrial/id_vdiff";}
    {github = "Industrial/id_vctx";}
    {github = "Industrial/id_vaudit";}
    {github = "Industrial/id_vnotify";}
    {github = "Industrial/id_vlocate";}
    {github = "Industrial/id_vexporter";}
    {github = "Industrial/id_vmon";}
    {github = "Industrial/id_vverify";}
    {github = "Industrial/id_vfim";}
    {github = "Industrial/id_vpush";}
    {github = "Industrial/id_vwhy";}
    {github = "Industrial/id_vbump";}
    {github = "Industrial/id_vwebbrowser";}
    {github = "Industrial/id_vgc";}
    {github = "Industrial/id_vopt";}
    {github = "Industrial/id_vgen";}
    {github = "Industrial/id_vfiles";}
    {github = "Industrial/id_vfetch";}
    {github = "Industrial/id_vcache";}
    {github = "Industrial/id_vdaemon-proxy";}
    {github = "Industrial/id_vbuild";}
    {github = "Industrial/id_vdeploy";}
    {github = "Industrial/id_vswitch";}
    {github = "Industrial/id_vci";}
    # The id_v agent toolbelt (#1072), released the same way.
    {github = "Industrial/id_vcheck";}
    {github = "Industrial/id_vdap";}
    {github = "Industrial/id_vdocs";}
    {github = "Industrial/id_vedit";}
    {github = "Industrial/id_vledger";}
    {github = "Industrial/id_vmem";}
    {github = "Industrial/id_vscript";}
    {github = "Industrial/id_vtest";}
    {github = "Industrial/id_vvcs";}
    {github = "Industrial/id_vweb";}
    # This repository, as a dependee only: its root flake.nix pins the id_v* tools to
    # release tags (github:Industrial/<tool>/vX.Y.Z), and equilibrium moves those pins
    # and relocks, by pull request with auto-merge; vdeploy deploys the merge. Each
    # rust/tools/<tool> (modsys, nixos-users) is its own lane: its own branch, pull
    # request and agent attempts, waiting only on its own dependencies (Voltaic). Never
    # released.
    {
      github = "Industrial/nixos-dotfiles";
      release = false;
      split = ["rust/tools/*"];
    }
  ];
  features.storage.nfs-client.enable = true;
  # vbuild (Voltaic) replaces build-remote as the Nix build hook (GH-156). drakkar
  # has no remote builders, so its visible effect is an immediate decline.
  features.fleet.vbuild.enable = true;
  # userborn writes /etc/passwd, group and shadow in place of update-users-groups.pl
  # (GH-187). Root is locked: switch over and roll back per docs/runbooks/userborn.md.
  # Rollback: set it to false, then userdel any user created while it was on.
  features.nixos.users.userborn.enable = true;
  # /etc is the upstream overlay, with the host's stateful files carried in and out (GH-185;
  # gate: etc-overlay-live-switch). Rollback: lib.mkForce false copies the state back out.
  features.nixos.etc-overlay.enable = true;
  # vwebbrowser (Voltaic, WebKitGTK), installed beside librewolf; searches go to the
  # local SearXNG. Rollback of the whole browser: remove this line.
  features.network.vwebbrowser.enable = true;
  # ... and the default browser for html and http(s) links (#492). Rollback: remove this
  # line; librewolf stays installed and is the default again on the next deploy.
  features.network.vwebbrowser.default = true;
  # vtailnet (#657): the tailnet policy's lockout check and guarded apply, run by the
  # operator here (docs/runbooks/tailnet-policy.md). Rollback: remove this line.
  features.fleet.vtailnet.enable = true;
  # A second, userspace tailscaled for a guest tailnet (an outside organisation's servers,
  # over ssh), beside the home one: no interface, no routes, inbound closed. Inert until the
  # operator logs it in (docs/runbooks/tailscale-guest.md).
  # Rollback: `features.security.tailscale-guest.enable = lib.mkForce false;`; the node's
  # state stays in /var/lib/private/tailscale-guest.
  features.security.tailscale-guest.enable = true;
  # One microVM per agent session (ADR-0009, #353), the ticket's own host after muninn:
  # `vagent run --slot N --branch B`. drakkar is the cache and the builder, so the slots are
  # capped: 2 at once, 4 GiB and 4 vCPU each (unit caps 5 GiB, 400 %), at most 10 GiB.
  # Measured on 2026-12-02 (#649): a slot holds ~4.2 GiB of host RAM from its first minute until
  # it stops (free page reporting returns nothing with virtiofs' shared memory), so N slots cost
  # N x ~4.3 GiB. Two at once beside a crate build and other sessions' evals left 16 GiB
  # available (74 % used), no OOM kill, vcache unchanged; a third would cross 80 % on a busy
  # day (19 GiB available on 2026-12-01). N stays 2. The way back to a host session is plain
  # `claude`. Rollback: `features.ai.agent-vm.enable = lib.mkForce false;`.
  # vpilot: the operator's session daemon, for the CLI and vatlas (host or agent-vm slots).
  # Rollback: `features.ai.vpilot.enable = lib.mkForce false;`.
  features.ai.vpilot.enable = true;
  # vatlas, the window onto vpilot's graph (#402 follow-up). Rollback: `features.ai.vatlas.enable = lib.mkForce false;`.
  features.ai.vatlas.enable = true;
  # The id_v agent toolbelt (#1072): installed only; claude-setup wires what agents call.
  # Rollback of one: `features.ai.<tool>.enable = lib.mkForce false;`.
  features.ai.vcheck.enable = true;
  features.ai.vdap.enable = true;
  features.ai.vdocs.enable = true;
  features.ai.vedit.enable = true;
  features.ai.vledger.enable = true;
  features.ai.vmem.enable = true;
  features.ai.vscript.enable = true;
  features.ai.vtest.enable = true;
  features.ai.vvcs.enable = true;
  features.ai.vweb.enable = true;
  # agents.slice: agent work on drakkar (builds, tests, sessions started in it) never takes
  # more than 20G together, and never swaps. Rollback: delete this line.
  features.ai.agents-slice.enable = true;
  features.ai.agent-vm = {
    enable = true;
    operators = ["tom"];
    slots = 2;
    memory = 4096;
    vcpu = 4;
    # The VMs' model traffic goes through vgateway (#402, ADR-0009 Amendment 1): the guests
    # get a per-session bearer, never the operator's login. The gateways run as tom and use
    # tom's live Claude Code login, read per request (an account switch applies at once) and
    # never refreshed: tom's own `claude` keeps it fresh. Rollback: `gateway.enable = false`
    # (guests then log in for themselves, decision 7's exception).
    gateway = {
      enable = true;
      credentialUser = "tom";
      credentialFile = "/home/tom/.claude/.credentials.json";
    };
  };
}
