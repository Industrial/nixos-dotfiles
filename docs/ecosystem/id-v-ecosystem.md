# The id_v ecosystem: context for building on it

This is the input for an LLM session (and for Tom) that builds on Tom's tool ecosystem. Give it to the session in full before it adds a tool, changes an interface, or works on any `Industrial/id_v*` repository. It states what exists, how the parts connect, the conventions every repo follows, and how new work is specified and tested.

State as of 2026-12-28. Versions change, so check `flake.nix` in nixos-dotfiles and each repo's releases before you rely on a number.

---

## 1. What the ecosystem is

The ecosystem is a set of **small, single-purpose programs and libraries, one GitHub repo each**: `Industrial/id_v<name>`.
- **Language:** everything is **Voltaic + id_effect**. There are no hand-rolled threads, loops or retries; effects, capabilities and Layers do that work.
- **Hosts:** the NixOS fleet in this repo pins each tool to a **release tag** and deploys it.
- **Releases:** **equilibrium** keeps dependencies current and cuts releases.

The flagship is the **agent stack**: Claude Code sessions run in microVMs or on the host, are driven by a daemon, and are watched and steered from a native graph UI on every host.

```
            operator
               │  vatlas (window / --act CLI)
               ▼
   ┌───────────────────────── host (drakkar, mimir, muninn) ───────────────────────────┐
   │  vpilot daemon (user service)                                                       │
   │   ├─ API socket  $XDG_RUNTIME_DIR/vpilot/api.sock   (CLI, vatlas)                   │
   │   ├─ graph       ws://127.0.0.1:7817 (bearer: $XDG_RUNTIME_DIR/vpilot/graph.token)  │
   │   ├─ mesh        QUIC udp 7818 on the tailnet IP, mTLS + pinned certs + cookie      │
   │   └─ sessions:   host backend (claude in a git worktree)                            │
   │                  vm backend   → vagent → microVM slot N (cloud-hypervisor)          │
   │                                     └─ guest claude → vgateway (per-session bearer) │
   │                                                        → operator's live Claude login│
   └─────────────────────────────────────────────────────────────────────────────────────┘
          ▲ mesh (signed operator acts, reads for any peer) ▼
                     the other hosts' vpilot daemons
```

---

## 2. Repositories

| Repo | Version | What it is | Interface you build against |
|---|---|---|---|
| **id_vpilot** | 0.9.0 | Daemon that drives interactive Claude Code TTY sessions (host or VM), keeps their facts as a graph, serves an API, the graph and the mesh | CLI `vpilot …` (below); API socket; graph WebSocket (id_effect_graph); mesh |
| **id_vatlas** | 0.10.0 | `vatlas`: the native graph UI (Dioxus Native/Blitz, Vello **CPU** renderer). A chat is a zoomed-in node of the graph | `vatlas` window; `vatlas --act`; `--screenshot`; `--test-driver` (NDJSON) |
| **id_vagent** | 0.2.1 | Starts a microVM slot for one session on a new branch, attaches a terminal, tears it down; `--export` pushes the branch back to the host | `vagent run --slot N --branch B [--repo URL] [--export] …` |
| **id_vgateway** | (pinned) | The VMs' LLM gateway: a per-session bearer in, the operator's live Claude Code login out (read per request, never refreshed) | HTTP on 10.233.N.1:3129, the host side of each slot's tap |
| **id_vrun** | (pinned) | Runs commands and filters build/test/git output for agents | `vrun …` |
| **id_voomkiller** | (pinned) | The first extracted id_v tool (an OOM killer); the reference for the repo recipe | — |
| **id_vbdd** | 0.2.0 | BDD library + `vbdd` runner: interaction models, typed scenario trees, change files, model coverage, Driver capability | Voltaic API (`Driver`, `DriverFactory`, DSL); `vbdd` CLI |
| **id_vcov** | 0.1.0 | Line coverage of `.vlt` source: llvm-cov lcov remapped through Voltaic's `.rs.map`, with a gate. **Every-hit:** a `.vlt` line counts only if every generated line mapped to it was hit; some hit = *partial* = uncovered (guard arms fold onto one line, voltaic#734). Test code is dropped (`#[cfg(test)]`, `__vlt_tests`, `tests/`), as are generated-only lines. No exclusions exist. | `id_vcov report\|check --lcov FILE [--min N] [--format text\|json\|lcov]`; `coverage.toml` (`min` only); exit 1 under min or nothing measured, 2 on bad input |
| **id_vtemplate** | not started (deferred) | The id_v repo template | until it exists, copy id_vcov |
| **id_vstore**, **id_vdiff**, … | being extracted | rust/tools crates moving to their own repos (§8) | same binaries and NixOS options as before |
| **equilibrium** | live on drakkar | Drives every dependee to its dependencies' latest release; release PRs; agent sessions when CI goes red | `equilibrium status|plan|reconcile|watch` |
| **voltaic** | 3.1.x (4.0 coming) | The language and compiler. 4.0 changes the surface syntax; `voltaic migrate` rewrites 3.x | `voltaic-driver =3.1.0` in build.rs |
| **id_effect** | 0.13.0 | The effect system: `Effect<A,E,R>`, capabilities, Layers, fibers, streams | skills `id-effect*` |
| **nixos-dotfiles** (this repo) | — | The fleet: hosts, features, pins, deploys (vdeploy), secrets (sops) | `features/ai/*`, `common/fleet.nix`, `flake.nix` |

Hosts (facts live in `common/fleet.nix`, and features never name hosts):

| Host | Role | Stack |
|---|---|---|
| drakkar | desktop and gaming; operator host | vpilot, vatlas, 2 VM slots, vgateway, mesh |
| mimir | trading host (do not disturb `trader` processes) | vpilot, 2 VM slots, vgateway, mesh; no vatlas; host sessions capped by `agents.slice` |
| muninn | STIG test laptop, intermittent; deploys first | vpilot, 3 VM slots, vgateway, mesh |
| huginn | offline | — |

---

## 3. Using the stack

```sh
# sessions on this host
vpilot ls
vpilot start DIR [--branch B] --backend host [-- CLAUDE_ARGS]              # claude in DIR or a new worktree
vpilot start HOST_REPO --slot N --branch B [--repo URL] [--export] [-- …]  # in microVM slot N
vpilot send ID "prompt…"        # queued while a turn runs
vpilot answer ID allow|always|deny [REASON]   # a permission prompt (or the MCP dialog)
vpilot screen ID | watch ID [--screen] | turns ID | interrupt ID | stop ID
vpilot fork ID [TURN] | resume ID | retry ID TURN | edit ID TURN TEXT
vpilot graph sessions | turns ID | messages ID | permissions ID
vpilot --remote mimir ls|start|send|answer|stop|…     # another host over the mesh, signed acts
vpilot --version

# the UI
vatlas                         # window: the graph service, else vpilot's socket, else the demo
vatlas --act allow|always|deny|send|interrupt|stop|start|fork|retry|edit --on HOST/ID [--text T]
vatlas --screenshot out.png [--open ID] [--drawer history] [--zoom Z]
# fleet: ~/.config/vatlas/fleet, generated from common/fleet.nix (remote NAME IP:7818, mesh-dir …)
```

Behaviour to know:
- **`stop`** sends Esc first, then `/exit`. A pending permission is marked `abandoned` and the turn `interrupted`. Before 0.8.3, stop approved a pending prompt.
- **VM sessions clone `--repo`**, defaulting to HOST_REPO's origin. A repo with no cloneable remote is refused. `--export` pushes the session branch back as `refs/vagent/<session>`.
- **The MCP trust dialog** is answered by policy: project MCP servers are rejected. The answer is a `dialog` fact in the graph.
- **Restarting the vpilot service ends every session.** A deploy that changes vpilot does this. Use `vpilot resume ID` afterwards.

---

## 4. Conventions every id_v repo follows

**Code**
- Voltaic on id_effect, a single crate, flat `src/*.vlt`, `build.rs` with `voltaic-driver` pinned (`=3.1.0`).
  - The only Rust is `include!` glue.
  - Inline `test "…"` blocks compile into `#[cfg(test)] mod __vlt_tests`.
  - Rust-API docs: skills `designing-with-id-effect`, `id-effect-*`.
- Impure edges (PTY, sockets, clock, GPU, microVM, signals) sit behind a **capability** with a live Layer and a test Layer (in-memory or scripted). That is how code is tested without exclusions.

**Repo shape**
- Files: flake (package, overlay, checks), devenv (`devenv shell -- check`, `coverage`, `bdd`), CI (`devenv`, `flake`, `reproduce`, `gitleaks`, `coverage`, `bdd`), `publish.yml` (binary, .crate, SBOM, provenance), AGENTS.md, README, CHANGELOG.
- id_vtemplate does not exist yet. Copy **id_vcov** (the newest shape, with the coverage job) or id_voomkiller.
- `coverage` script (devenv): `cargo llvm-cov --locked --no-report`, then `cargo llvm-cov report --no-default-ignore-filename-regex --ignore-filename-regex '/rustc/|/\.cargo/(registry|git)/|/nix/store/' --lcov --output-path target/cov.lcov`, then `id_vcov check --lcov target/cov.lcov`. llvm-cov must match rustc's LLVM (`pkgs.rustc.llvmPackages.llvm` through `LLVM_COV`/`LLVM_PROFDATA`). id_vcov comes from a tag-pinned flake input (`github:Industrial/id_vcov/vX.Y.Z`), so equilibrium moves it. In CI, install devenv with `--inputs-from .`.
- Workflow files are pushed over the ssh remote, because the token lacks workflow scope.

**Releases**
- **equilibrium** (v0.2.0) watches the repos listed in `hosts/drakkar/configuration.nix` (`features.nix.equilibrium.repos`). Discovery by topic `id-v` and `equilibrium doctor` (per-repo setup check) are planned, not built; new repos already carry the topic.
  - It opens a release PR (`chore(release): vX.Y.Z`); merging it tags the release, and Publish builds it.
  - Since v0.2.0 it releases **any** release-worthy merge since the last GitHub Release, whoever merged it (equilibrium, a person or an agent). Not release-worthy: its own `chore(release)` commits, `docs`/`ci`/`style`/`test`, and a `chore` that touches no manifest or lockfile. A repo that never released waits for its first tag.
  - Bump: breaking → major (minor below 1.0), `feat` → minor, anything else → patch; the highest commit wins.
  - A PR of its own that conflicts with the default branch: with no agent work (`attempt=0`) it is rebuilt from the default branch; with agent work, equilibrium merges the default branch and an agent resolves the conflict; when attempts run out it gets `needs-human`.
  - crates.io needs the `CARGO_REGISTRY_TOKEN` secret: `bin/with-devenv bin/secret-to-github crates-io-token CARGO_REGISTRY_TOKEN Industrial/<repo>` (piped from sops, never printed).
- **This repo pins each tool to a tag** in `flake.nix` (`github:Industrial/<repo>/vX.Y.Z`); equilibrium moves the pins by PR.
- **vdeploy** deploys a merge to main: muninn first, then drakkar and mimir.

**Quality bars**
- **e2e:** 100% of the interaction model, through id_vbdd (§5).
- **Unit:** 95% or more `.vlt` line coverage through id_vcov. No exclusions; a partial line counts as uncovered.
- **Until 2027-01-03 neither bar is a required check** (owner priority: extract every tool first). The `coverage` job runs in CI but is not in the ruleset; `coverage.toml` `min` only rises. Required today: `devenv`, `flake`, `reproduce`, `gitleaks`. At 100% with the gate required: id_vcov, id_voomkiller.
- **The `bdd` job** (id_vpilot now, id_vatlas next) fails on any scenario failure or unexpected pass. Its 100% model-coverage gate is added once each app's tree is complete (BDD Phase C).

---

## 5. Specifying and testing behaviour (id_vbdd)

The interaction model is the definition of "everything". Each app lists **every way into it** in `spec/model.vlt`:

| Kind | Examples |
|---|---|
| `handler` | a click, key, wheel, drag, drop or input handler |
| `event` | a graph event or an API request |
| `timer` | a scheduled tick |
| `animation` | with keyframes |
| `cli` | a subcommand or flag |

- Each entry has a stable id, its source (`file:fn`) and the states it applies in.
- A **lint** scans the source and fails the build when the model misses something or names something that no longer exists.
- Current denominators: vatlas has 196 entries and 333 (entry, state) pairs plus keyframes; vpilot has 124 pairs.

**The tree.** Feature → Rule → Scenario → Steps, in `spec/features/<area>.vlt` with one file per area, each registered with one line. A step is a typed value:
- `given_fixture "name"` / `given_act a`: setting the scene. `given` is reserved until Voltaic 4.0.
- `when "entry.id" (act)` / `when_in id state act` / `when_all [...] act`: exercises model entries.
- `then (query) (expectation)` / `then_frame entry frame q e`: asserts an outcome, or an animation keyframe at an injected-clock time.

**Drivers.** Each app implements id_vbdd's `Driver` capability (`start/stop/act/query/advance/snapshot`) and a `DriverFactory` (a fresh driver per scenario, a parallelism limit, `patience` for apps that change on their own).
- **vatlas:** `vatlas --test-driver` speaks NDJSON on stdin/stdout.
  - Commands: `dump`, `click {sel}`, `key`, `type`, `wheel`, `drag`, `advance {ms}`, `snapshot`.
  - Headless with test time by default; `--window` for the real window under Xvfb.
  - Every interactive element has a stable `id`, listed in `spec/ids.md`.
  - Animation progress shows in the dump.
- **vpilot:** the CLI against a throwaway daemon (its own socket and ports), with stand-in `claude`/`vagent` binaries that play scripts. No model calls; deterministic.

**Change files: how all new work starts.**
1. Write `changes/NNNN-slug.vlt`: `id, title, why, adds, modifies, removes, status`. Also write the scenarios it adds or modifies.
2. While the status is `proposed` or `accepted`, those scenarios run **expected-fail**. If one passes, that's an error: the test proves nothing.
3. Implement until they pass, then set the status to `implemented`; now they must pass.
4. Bugs found by scenarios get a change file too: the scenario stays in the tree, expected-fail until fixed.

**Running it**

```sh
devenv shell -- bdd                  # the whole tree: report, coverage, JUnit; exit 1 on failure or XPASS
vbdd run --filter area/ --mode headless|window
vbdd coverage                        # every entry, (entry, state) pair and keyframe; the bar is 100%
vbdd change new SLUG | vbdd change status | vbdd tree
devenv shell -- coverage             # unit, through id_vcov
```

---

## 6. Working rules for agents (they apply to every session)

- **Work through vpilot sessions** visible in vatlas, not hidden subagents. Start one with `vpilot start … --backend host` and the brief as its first prompt.
- **Memory.** drakkar is Tom's desktop.
  - Run every build or test as `systemd-run --user --scope -q --slice=agents.slice -p MemoryMax=6G -p MemorySwapMax=0 -- <cmd>`.
  - Use `CARGO_BUILD_JOBS=8` and nix `--max-jobs 1 --cores 8`. `agents.slice` caps all agent work at 20 GB.
  - Check `free -g` first, and wait if under 10 GB is available.
- **Disk.** /home runs about 93% full. Give each session its own small `CARGO_TARGET_DIR` (`CARGO_INCREMENTAL=0`, no debug info) and delete it after merging.
- **No root on hosts:** no sudo, no switch-to-configuration, no system service restarts. vdeploy deploys.
- **Credentials:** never read login or credential files. A credential-guard refusal is final; ask Tom. Secrets come only from sops through `bin/secret-to-github`, piped.
- **GitHub:** `GH_TOKEN=$(gh auth token --user Industrial)` for Industrial/*, always.
- **This repo's workflow:**
  - Use a git worktree under `.tmp/`, then a PR and squash-merge.
  - Commit with `git commit --only <paths> --no-verify`.
  - Take `mkdir .tmp/muninn-switch.lock` before merging anything that changes a host, and remove it afterwards.
  - Run `bin/with-devenv` from the main checkout.
- **Never** delete branches, run vatlas with `--gpu` on drakkar, or disturb mimir's `trader` processes.
- **Local first:** build and test locally until done, then open one PR. CI is confirmation, not the test loop.
- **Ownership:**
  - BDD, drivers, models and e2e: the BDD sessions (id_vbdd and each app's `spec/`).
  - Unit coverage, id_vcov, the coverage gate, id_vtemplate, the extraction of `rust/tools/*` and the equilibrium fixes: the coverage/extraction track (epic nixos-dotfiles#1032).

---

## 7. Adding a new tool to the ecosystem

1. Create `Industrial/id_v<name>` by copying id_vcov's shape (id_vtemplate is deferred). Voltaic + id_effect; capabilities for every impure edge. Topic `id-v`; ruleset as id_vcov's.
2. Write `spec/model.vlt` (every way in) and its lint, a Driver for the tool, and the first scenarios. Change files come before features.
3. Gates in CI: `bdd` (100% model coverage), `coverage` (95% or more via id_vcov), `reproduce`, `gitleaks`.
4. Add the crates.io secret, then release v0.1.0.
5. Add `{github = "Industrial/id_v<name>";}` to equilibrium's repos in `hosts/drakkar/configuration.nix`.
6. Pin it in this repo's `flake.nix` to the tag. Add a feature under `features/<category>/<name>/` with an assay, enable it per host or profile, and add its host facts to `common/fleet.nix`.
7. If it talks to the stack, use vpilot's API or graph and the mesh, not new sockets. Record graph facts so vatlas can show them.

---

## 8. Open work (2026-12-28)

- BDD Phase B: scenario trees for every vatlas area and the remaining vpilot pairs. Phase C: `vbdd coverage` gated at 100% in CI.
- **First, until 2027-01-03: extract every `rust/tools` crate** except modsys and nixos-users into its own repo, released, tag-pinned in `flake.nix` and in equilibrium's list (track #1032; recipe `.tmp/extract/RECIPE.md`, status `.tmp/extract/STATUS.md`).
  - Names: `id_<crate>` for v-names (vtailnet → id_vtailnet); nix-store-core → **id_vstore**, nixos-update-notifier → id_vnotify. Binary, unit and option names do not change; the dotfiles feature keeps its module and takes the package from the input.
  - Waves: leaves (vtailnet, vhealth, vposture, vwatch, vaudit, id_vnotify, vctx, vwebbrowser) ‖ libraries id_vstore + id_vdiff, then the crates that need them (vlocate, vexporter, vmon, vwhy, vbump, vverify, vfim, vpush), then root/store path (vgc, vopt, vgen, vfiles, vfetch, vcache, vdaemon-proxy, vbuild), then deploy path (id_vdeploy, vswitch, vci). Dependents use `nix-store-core = { package = "id_vstore", version = "=X" }`, so their source does not change.
- Then unit coverage to 95% as a required check: id_vbdd gate, vagent, vgateway, vrun, vatlas, vpilot, then every extracted repo.
- Equilibrium: discovery by topic `id-v`, `equilibrium doctor`, keeping agent work across a re-release (#22), keeping the agent's summary (#24).
- The rename to `given` after Voltaic 4.0; migrating the repos with `voltaic migrate`.
- vatlas#58: the layout of a host with many branches (one tall column; fit at 24%). The two dead buttons found by the model ("start in slot", tool-call rows) are change files.
- Needs Tom:
  - log in to Claude Code on mimir;
  - `vtailnet apply --yes`;
  - muninn back online, then its VM test.
