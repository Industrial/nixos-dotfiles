# vdeploy

The fleet's pull-based deploy agent. In **observe mode** (GH-159, the default) it runs next
to comin, works out the switch comin would make, logs it, and never makes it. In **deploy
mode** (GH-160, the take-over) it switches the host itself: every switch is health-checked
with vhealth and rolled back when unhealthy, and comin is retired. vdeploy is written in
Voltaic 0.2.1 (`src/*.vlt`, compiled by `build.rs`) with id_effect 0.13.0.

```
vdeploy --host NAME [--once] [--url URL] [--branch NAME] [--repo DIR]
        [--interval DURATION] [--debounce DURATION] [--tick DURATION]
        [--state-dir DIR] [--textfile-dir DIR] [--db FILE] [--git PROG] [--nix PROG]
        [--dotfiles PATH [--dotfiles-user USER] [--dotfiles-group GROUP] [--dotfiles-home DIR]]
```

```
vdeploy --host NAME --mode deploy [--health-window DURATION] [--systemd-run PROG] [APPLY OPTIONS] …
vdeploy apply [--toplevel PATH] [--state-dir DIR] [--textfile-dir DIR] [APPLY OPTIONS]

APPLY OPTIONS: [--health-window DURATION] [--health-every DURATION] [--vhealth PROG]
               [--profile PATH] [--gcroot PATH] [--nix-env PROG] [--nix-store PROG]
               [--systemctl PROG] [--comin-unit UNIT] [--health-as USER [--setpriv PROG]]
```

In observe mode nothing switches. In deploy mode the switch is made only by `vdeploy apply`
(below), in its own transient unit.

## Deploy mode: the apply transaction (GH-160)

For each plan that would switch, the daemon runs

```
systemd-run --unit=vdeploy-apply --service-type=exec --collect --wait \
  vdeploy apply --toplevel X <apply options>
```

and reads the outcome back from the ledger. `vdeploy apply` (`src/apply.vlt`):

1. `prev` = `/run/current-system`. It refuses when X was rolled back before (marked bad:
   `<state-dir>/bad/<store name>`) or when comin is active (one deployer at a time). It
   writes `inflight.json` (X, prev) and GC-roots X.
2. `X/bin/switch-to-configuration test`: X runs; the boot entries are not touched.
3. Health: `X/sw/bin/vhealth check --config X/etc/vhealth/probes.json --json --wait W` (X's
   own vhealth and probes), as `--health-as` (nobody, through setpriv) like vhealth's own
   daemon. Exit 0 is healthy; 1 means a critical probe is down (`failing`).
4. Healthy: `nix-env -p /nix/var/nix/profiles/system --set X`, then
   `X/bin/switch-to-configuration boot`. Only now is X the boot default.
5. Otherwise, or when 2 failed: `prev/bin/switch-to-configuration test`, and X is marked bad.
   The boot entries were never written, so a crash anywhere before step 4 reboots into
   prev.

An apply killed between 2 and 4 leaves `inflight.json`. The next apply, or the daemon at
start, finishes the decision for it first: health check, then keep or roll back.

The outcome goes to `<state-dir>/last.json`, `<state-dir>/deploys.jsonl` and
`<textfile-dir>/vdeploy-apply.prom` (`vdeploy_applies_total{result}`,
`vdeploy_rollbacks_total`, `vdeploy_last_result{result}`,
`vdeploy_last_apply_timestamp_seconds`). `vdeploy apply` exits 0 when the host ends on X,
and 1 when it was rolled back or refused.

Why a transient unit: a switch can restart or remove `vdeploy.service`, and that must not
kill the switch. comin shows what goes wrong otherwise: it runs switch-to-configuration as
its own child, with the output piped into itself. The fixed unit name is also the lock.
The daemon waits on a Schedule until no `vdeploy-apply` runs before it starts one.

Retiring comin: in deploy mode, `features/nix/vdeploy` keeps `comin.service` as a
tombstone (`X-RestartIfChanged=false`, `Restart=no`, no `WantedBy`). So the comin that
applies the take-over generation finishes that switch, then exits as it does whenever its
unit file changes, and stays down. At start, the daemon waits on a Schedule until no
`switch-to-configuration` is left in comin's cgroup, then stops the unit.

## The wake (GH-246)

```
vdeploy wake [--wait] [--timeout DURATION] [--fifo PATH] [--state-dir DIR]
```

A wake makes the poller poll main **now** instead of at the end of `--interval`. It
carries nothing: no commit, no toplevel, no flag. Everything after it is the ordinary
path (fetch from the pinned URL, verify, debounce, bad marks, the health gate, rollback),
so the worst a wake can do is make a host poll sooner. The poll on `--interval` stays the
default and the fallback. `fleet deploy` is `ssh <host> vdeploy wake --wait`.

- **The FIFO** `/run/vdeploy/wake` is created by systemd-tmpfiles as `root:vdeploy-wake
  0620`, in deploy mode only. The group holds the fleet's operator alone
  (`features.nix.vdeploy.wake.operators`, normal users only, asserted).
- **The daemon** (`--wake-fifo`) reads it in cycles: open it read-write (so there is never
  an end of file), wait up to 60 s for a write on the runtime's reactor, drain whatever is
  there, close. Each cycle that read something is one offer to a sliding queue of one, so a
  burst of writes is one poll. A missing, replaced or unreadable FIFO is logged once and
  retried every cycle. Nothing on the FIFO can end the daemon, and no signal is involved.
- **The poller** waits `sleep(interval).race_first(wakes.take())`. A wake during a plan is
  held, never cancelling the plan (the worker is unchanged).
- **`vdeploy wake`** opens the FIFO write-only and non-blocking and writes one byte,
  retrying for up to 2 s, because the reader reopens between cycles. Exit codes:
  - 0: woken;
  - 69: no FIFO here (observe mode, or no wake support);
  - 75: vdeploy is not reading it (starting or restarting), so it polls on its interval;
  - 77: not in vdeploy-wake.
- **`--wait`** follows the outcome as the operator, from files any user may read:
  `status.json` (written after every poll: `head`, `done`, `polledAt`, `planning`,
  `debounceLeft`), `plan.json` and `last.json`. It prints one line and exits 0 when the
  host is on main (switched, already, or observe mode's "would switch") and 1 otherwise
  (rolled back, refused, the plan failed, not settled in `--timeout`). A debounced main is
  reported and left to the interval.

Rollback: `features.nix.vdeploy.wake.enable = false;` (no flag, no FIFO, no group).

## One plan

1. **Poll**: `git fetch` of `main` from `--url` into vdeploy's own clone (`--repo`, default
   `/var/lib/vdeploy/repo`; never the user's checkout). The fetch is retried on a bounded
   exponential Schedule (10 s, then 20 s).
2. **Verify**: the commit must be on `refs/remotes/origin/main`, as last fetched over TLS
   from the pinned URL (`git merge-base --is-ancestor`). A commit that is not there is
   refused (`Unverified`), a failed plan. Before that, the worker checks the head's
   signature (see "Signatures" below): with `--require-signed`, a head that does not
   verify is refused and never planned.
3. **Evaluate**: `nix eval --raw git+file://<repo>?rev=<sha>#nixosConfigurations."<host>".config.system.build.toplevel.drvPath`.
   The flake is the commit, never a work tree.
4. **Realise**: first through the `Fetcher`, which only substitutes, then through the `Builder`
   for whatever is left (`nix build <drv>^out`). The live Fetcher is a temporary one,
   `nix build --max-jobs 0`, with C++ Nix doing the substitution. It is swapped for vfetch
   (#155) when that lands. Only the capability's implementation changes.
5. **Diff**: vdiff's code, linked as a library, produces the schema-1 report of
   `/run/current-system` against the new toplevel.
6. **Log**: one journal line saying what it would do (`would switch drakkar from <rev> to
   <sha>: …; Observe mode: not switching.`, or `already runs …: nothing to switch.`), one
   JSON line on stdout, `<state-dir>/plan.json` (the latest plan with the whole vdiff
   report), and one line appended to `<state-dir>/plans.jsonl` (the history, counts only).

## No starvation

comin cancels a host's build whenever main moves, so a slow host never finished a
generation. vdeploy is built differently:

- Two fibers share one `Ref<Status>`. The **poller** (a spaced Schedule, `--interval`) only
  records the newest head. The **worker** (a spaced Schedule, `--tick`) runs a whole plan
  inside one step of its repeat. Nothing can preempt a plan, so a build in flight is
  **never cancelled** because main moved.
- **Latest-wins**: when a plan finishes, the next one is for the newest head. The commits in
  between are skipped and counted (`vdeploy_commits_skipped_total`).
- **Debounce** (`--debounce`, default 0): main must stay on one commit for that long before
  a plan starts. The window is counted in whole polls, so it is deterministic under the test
  clock. Slow hosts can be given a longer window. Only interval polls count: a wake's poll
  (`vdeploy wake`) that sees main where it was is left out (watch.vlt `quiet_seen`), so no
  number of wakes shortens the debounce; `wake --wait` reports the polls left and exits 0.
  A wake that sees main move starts the count afresh, as any poll does.
- A commit whose plan fails is not retried until main moves again.

The decision rules are pure (`src/watch.vlt`). `src/agent.vlt` tests them end to end on the
id_effect test clock: commits land every second, a build takes five, and the agent still
plans the newest commit. Every build it starts finishes, and the commits in between are
skipped.


### Measuring supersession (#257)

A plan is never cancelled, so a commit that lands while a plan runs waits for that plan to finish.
#257 asked whether that wait is worth a supersede path. It was measured over 2026-11-22 to
2026-11-29: 125 commits on main, about 1 deploy cycle in 16 superseded, and no wait longer than
about one cycle outside the 2026-11-22 builder incident. The owner closed it with no code on
2026-11-30. The design that was approved, should it be needed, stays on #257. To re-measure,
without root:

- **Sources:** `plans.jsonl` and `deploys.jsonl` in `/var/lib/vdeploy` (world-readable), and
  `journalctl -u vdeploy`.
- **Start** of a deploy cycle: the journal's `planning <commit>` line. Where the journal does not
  reach back, use `max(commitTime, end of the previous cycle)`, because vdeploy starts planning
  as soon as it is free and sees the commit.
- **End:** the matching `deploys.jsonl` record.
- **Superseded:** a newer first-parent commit of main landed while the cycle ran.
- **Wait:** the cycle's end minus that newer commit's landing. A host's `--debounce` counts toward
  its waits by design.
- **Close threshold** (2026-11-26): at most about 10 % of cycles superseded per host, and no wait
  longer than one evaluation, about 60 s.

If this needs to become a tool, it belongs in vdeploy itself (a `vdeploy report` subcommand, in
Voltaic), not in a script.

## The user's dotfiles checkout

Each host's nushell config symlinks into `~/.dotfiles`, and comin never updates that
checkout. A stale one breaks the nu login shell and GDM. With `--dotfiles`, every poll does
this, as `--dotfiles-user` (through `setpriv`, with no PAM and no shell):

```
git fetch --no-recurse-submodules <url> main
git merge --ff-only FETCH_HEAD
```

It **refuses**, and reports the reason in the journal (once per change) and in
`vdeploy_dotfiles_state{state=…}`, when the checkout:

- is not on `main` (`wrong-branch`);
- has changes to tracked files (`dirty`). Untracked files and submodule state do not count,
  because a fast-forward touches neither;
- is ahead of main (`ahead`);
- has diverged from main (`diverged`).

A checkout that is already at the head vdeploy fetched is `up-to-date`, and no network call
is made.

## Signatures

```
vdeploy … --trusted-keys KEYRING [--require-signed] [--gpgv PROG]
```

vdeploy deploys a head of main only when its commit signature verifies against the trusted
keys (GH-221). Since the `main` ruleset of 2026-11-20 every commit on main is a GitHub
squash merge, and GitHub signs each one with its web-flow key: the last 87 first-parent
commits all verify against it, and the 213 before them are direct pushes from before the
ruleset (the measurement is on #221). The key is pinned in `keys/github-web-flow.asc`, with
its fingerprint; `features/nix/vdeploy` builds a keyring from it at Nix build time
(`trustedSigningKeys`) and passes `--trusted-keys` and `--require-signed`
(`requireSignedCommits`, default true).

The check (`src/signature.vlt`) is `gpgv`, not `git verify-commit`: one keyring, no trust
database, no agent, no key server, no network. The commit object is split as git splits it
(the `gpgsig` header is the signature, the object without it is what was signed), both go
into a scratch directory, and gpgv's status lines decide: verified only on exit 0 with
`GOODSIG` and `VALIDSIG`. A key not in the keyring, a bad signature, an expired or revoked
key, no signature at all: unverified.

An unverified head, while signatures are required, is **refused**: not evaluated, built or
switched, and so never marked bad. One journal line says why (`not deploying <sha> to
<host>: its signature does not verify (<why>). No bad mark; …`), the record in `plan.json`
and `plans.jsonl` has `"action": "refused"` and `"signatureVerified": false`,
`vdeploy_commits_unverified_total` counts it, and `vdeploy wake --wait` reports it and exits
1. It is done, like a planned head, so it is not checked again until main moves; the next
verified head is planned and deployed as usual. Every plan records `signatureVerified`
(and, as before, `signedByGithub`: whether the committer is GitHub with a `gpgsig`
header, which is not a check).

Rollback: `features.nix.vdeploy.requireSignedCommits = lib.mkForce false;`. The verdict is
still checked and recorded in every plan; nothing is refused.

## The eval cache (GH-243)

```
vdeploy … [--eval-cache URL --eval-cache-key KEY …] [--curl PROG] | --no-eval-cache
```

vci (GH-242) evaluates every fleet host at every commit of main on the cache host, and
vdeploy evaluates the same (commit, host) again: the drv is identical (34 of 34 plans, #243).
So before evaluating, a plan asks each `--eval-cache`, in order, for vci's record of it
(`src/evalcache.vlt`, nix-store-core's `veval`):

1. the key: the commit, `git rev-parse <sha>^{tree}` and `<sha>:flake.lock` in vdeploy's
   clone, the host, and `--nix`'s `nix --version`;
2. `GET <cache>/veval/<key id>.veval`, accepted only when it parses, is the record of exactly
   that key, and one of the `--eval-cache-key`s signed it (the cache's key, the one the
   host already trusts for store paths);
3. `GET <cache>/<out's hash part>.narinfo`: the cache has the out, and its `Deriver` is the
   record's drv.

Then the plan:

- **hit**: the record's drv is realised as any drv is (Fetcher, else Builder). No
  evaluation. If the realised path is not the record's out, the record is refused after
  all: a **fallback**;
- **fallback** (the narinfo names another drv, or the realised path differs): evaluated
  here, as without the cache;
- **miss** (no cache answered, no record, unsigned, badly signed, unparseable, another key,
  the out not cached): evaluated here. A miss is never an error;
- `--no-eval-cache`, or no `--eval-cache`: nothing is asked.

The commit is verified (signature, on main) before any of this. One journal line says which
it was (`eval cache hit: <drv> (vci evaluated it in 32s)`, `eval cache miss, evaluating: …`).
On a host where vdeploy plans before vci has built the commit (the cache host itself: vci
builds the other hosts first) the answer is a miss, and the plan is what it was before.

Rollback: `features.nix.vdeploy.evalCache.enable = lib.mkForce false;` (`--no-eval-cache`,
for vswitch too).

## Build provenance (#376)

```
vdeploy … [--attest off|warn|enforce --attest-key KEY … --attest-cache URL …
           [--attest-wait DURATION] [--attest-every DURATION]]
```

vci writes a signed provenance record for every host toplevel it builds from main
(nix-store-core's `vattest`: builder, ref, commit, tree, flake.lock blob, host, drv, out,
closure digest, CVE summary), signed with vci's attestation key (`vci-attest-<n>`, never a
store or cache key). With `--attest warn` or `enforce`, a plan that switches checks it after
the diff and before anything is applied (`src/attest.vlt`):

1. `GET <cache>/vattest/<commit>-<host>.vattest` from each `--attest-cache`, in order;
2. `vattest::check`: one of the `--attest-key`s signed it, and its host, commit, out,
   closure (`sha256` over the out's closure paths, read from `--db`), tree and flake.lock
   (`git rev-parse` in vdeploy's clone) are this plan's;
3. the record's commit is on main (`Source::verify`).

The verdict is **verified**, **missing** (no cache has it: vci writes it after the build and
the CVE scan, so it is asked for again every `--attest-every`, 1m, up to `--attest-wait`,
45m, on an id_effect Schedule) or **invalid** (a record that fails a check, or a host that
cannot compute what it checks against: final at once).

- **warn**: the switch is applied as before; a failure is one journal line (`attestation
  missing for … (warn-only: deploying anyway)`) and `vdeploy_attest_failures_total`.
- **enforce**: a missing or invalid record is refused: nothing is applied, the host keeps
  its current generation, the plan is `"action": "refused"` with the reason as its note,
  `vdeploy_attest_refused_total` counts it, and the head is not tried again until main
  moves (no bad mark). `--once` and `vdeploy wake --wait` fail with the reason.
- **off** (the default), or a plan that does not switch: nothing is asked.
- **superseded** (any mode): main moved past the plan's commit while its record was still
  missing. vci is latest-wins too, so a commit it skipped never gets a record; every ask
  first reads the poller's head, and once main has moved the wait ends at once. Nothing is
  applied, it is no failure and no refusal (`vdeploy_attest_superseded_total`, plan action
  `superseded`), and the next step plans the newer head. `vdeploy wake --wait` keeps
  following, to the newer plan.

Every plan record carries `"attestation": {"mode", "verdict" (verified, missing, invalid or
superseded or skipped), "why", "cve", "builder"}`.

## Metrics

The metrics go in `<textfile-dir>/vdeploy.prom` for node_exporter's textfile collector,
rewritten on every poll:

| metric | meaning |
|---|---|
| `vdeploy_generation_age_seconds` | now minus the commit time of the commit the running system was built from (`system.configurationRevision`); how far a starved host lags |
| `vdeploy_switch_pending` | 1 when the last plan would switch |
| `vdeploy_plans_started_total`, `…_finished_total`, `…_failed_total` | finished equals started, or is one behind while a plan runs (never cancelled) |
| `vdeploy_commits_skipped_total` | commits never planned because a newer one landed (latest-wins) |
| `vdeploy_commits_unverified_total` | heads refused because their signature did not verify (GH-221) |
| `vdeploy_eval_cache_hits_total`, `…_misses_total`, `…_fallbacks_total` | plans that took vci's record, found none usable, or refused one after accepting it (GH-243) |
| `vdeploy_eval_seconds_saved_total` | vci's own eval seconds for every record taken |
| `vdeploy_last_poll_timestamp_seconds`, `vdeploy_poll_failures_total`, `vdeploy_polls_total`, `vdeploy_head_changes_total` | the poller |
| `vdeploy_last_plan_timestamp_seconds`, `vdeploy_last_plan_duration_seconds` | the worker |
| `vdeploy_dotfiles_state{state=…}` | 1 for the checkout's current state |
| `vdeploy_observe_mode`, `vdeploy_deploy_mode` | 1 for the mode the daemon runs in |
| `vdeploy_attest_verified_total`, `…_failures_total`, `…_refused_total`, `…_superseded_total` | switching plans whose build provenance verified; was missing or invalid (any mode: what the alert fires on); was refused in enforce mode; was left unapplied because main moved on while it was awaited (#376) |
| `vdeploy_attest_mode{mode=…}`, `vdeploy_attest_last_ok` | 1 for the attestation mode; 1 when the last checked record verified (absent until one is checked) |

The `_total` counters are totals across restarts (GH-221), not since the process started.
`<state-dir>/counters.json` holds them. It is read once when the agent starts, as a base,
and is rewritten atomically, with base + this run, before every metrics write. A restart
therefore neither resets a total nor counts anything twice. A file that cannot be read is
said in the journal and counted from zero. A restarted agent plans main's tip once more (it
does not know what it planned last), and that shows as one more plan started and finished.

## Capabilities

| capability | live | tests |
|---|---|---|
| `Source` (head, verify, signature, commit_time) | `git` on vdeploy's clone, `gpgv` | `Scripted` (`unsigned`, `untrusted`, `off_main`) |
| `Nix` (drv, shared) | `nix eval`; the eval cache (curl, GH-243) | `Scripted` (`cache_on`, `cached`, `bad_records`) |
| `Fetcher` (fetch) | `nix build --max-jobs 0` (temporary, until vfetch) | `Scripted` |
| `Builder` (build) | `nix build` | `Scripted` (a build takes N s on the test clock) |
| `Differ` (json) | vdiff on the store database | `Scripted` |
| `Host` (running, dotfiles) | `/run/current-system`, its `nixos-version`, git via `setpriv` | `Scripted` |
| `Deployer` (retire, apply) | `systemctl`, `systemd-run vdeploy apply` (deploy mode) | `takeover::Scripted` |
| `System` (`vdeploy apply`) | switch-to-configuration, nix-env, nix-store, vhealth | `apply::Scripted` |

## Tests

Run `cargo test`. `default.nix` runs the tests as part of the package build, with git and
gnupg in the sandbox. The signature tests verify a real GitHub-signed commit of main
(`testdata/signed-commit`, b3d359d7) with gpgv against the pinned key, and refuse it
against GitHub's expired 2017 key (`testdata/web-flow-2017.asc`) and once it is changed. The NixOS VM test is `features/nix/vdeploy/test.nix`
(`checks.x86_64-linux.vdeploy-vm`).
