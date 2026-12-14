# vci

The fleet's CI on the cache host (GH-242). It builds every fleet host's toplevel for `main`
and every open same-repository PR, in the store vcache serves, so a built commit is in the
cache with nothing pushed and a deploy of it only substitutes. Each result is recorded
with its eval and build time. Written in Voltaic 0.3.0 (`src/*.vlt`, compiled by
`build.rs`) with id_effect 0.13.0. It links vdeploy's command runner and vdiff as
libraries; neither is changed.

```
vci --host NAME [--host NAME...] [--once] [--url URL] [--branch NAME]
    [--pulls-url URL | --no-pulls] [--repo-slug OWNER/REPO] [--repo DIR]
    [--state-dir DIR] [--textfile-dir DIR] [--interval DURATION]
    [--status-token-file FILE] [--api URL] [--git PROG] [--curl PROG] [--nix PROG] [--db FILE]
    [--systemctl PROG] [--max-load N] [--min-free-memory SIZE] [--own-host NAME]
    [--scan-host NAME...] [--sbomnix PROG] [--vulnxscan PROG] [--kev-url URL] [--scan-osv]
    [--scan-issues]
```

## One step

Every `--interval` (2 minutes in the feature), on a spaced id_effect Schedule:

1. **List**: `main` with `git ls-remote <url> refs/heads/<branch>`, and the open PRs from
   GitHub's `GET /repos/<slug>/pulls?state=open`. Both are read **without a token**: the
   repository is public, and the unauthenticated API allows 60 requests an hour, of which
   one step makes one. Only **same-repository** PRs are kept (head repo = base repo =
   `--repo-slug`). A fork's PR is someone else's code, and vci evaluates and builds what
   it is given. `refs/pull/*/head` is never listed: GitHub keeps it for every PR ever
   opened. Listing and fetching are retried on a bounded exponential Schedule (10 s, 20 s).
2. **Fetch** those heads into vci's own bare clone (`/var/lib/vci/repo`), as
   `refs/vci/main` and `refs/vci/pull/<n>`.
3. **Prune**: the result roots of refs that are gone (a merged or closed PR, a host that
   left the fleet) are dropped, so vgc can collect what only they kept.
4. **Pick** the next commit (`refs.vlt` `next_of`): main first (deploys follow it), then the
   PRs newest first. A commit is built once, whichever ref names it.
5. **Build it for every host**, one after another, in `--host` order except that
   `--own-host` (the host vci runs on, the feature's `ownHost` = `networking.hostName`)
   goes first when it is one of them (GH-287): the cache host's vdeploy plans a new commit
   at once, so its veval record has to be written before the others':
   `nix eval --raw git+file://<repo>?rev=<sha>#nixosConfigurations."<host>".config.system.build.toplevel.drvPath`,
   then `nix build --out-link /var/lib/vci/roots/<ref>-<host> <drv>^out`. Each out-link is
   an indirect GC root. For a PR, vdiff's summary against main's generation for the same
   host (packages changed, added, removed, closure size delta). One host failing is its
   own result, never the commit's: the others are still built, and the commit is done.
6. **Record** (and, for a built host, its veval record: below) one line per (commit, host) in `/var/lib/vci/builds.jsonl` (schema 1:
   `sha`, `ref`, `host`, `result` built / eval-failed / build-failed, `drv`, `out`,
   `evalSeconds`, `buildSeconds`, `error`, `diff`, `at`), a marker in `done/<sha>`, and
   `vci.prom` in the textfile directory.

A commit is done once every host has a result, failures included. It is not built again
until its ref moves to a new commit. When a failure was the machine's and not the
commit's, `rm /var/lib/vci/done/<sha>` (as root) has the next step build it again.

A step builds one commit to its end. A build in flight is never cancelled because a ref
moved; the next step lists again and takes the newest heads then (latest-wins). The long
steps are tokio child processes (vdeploy's `exec`), so an hour-long build holds no
executor thread. Ctrl-C or a systemd stop kills the child with its fiber.

## Shared evaluations (veval, GH-243)

vdeploy and vswitch evaluate the same (commit, host) vci already evaluated: the drv is
identical (34 of 34 plans checked on drakkar and mimir, #243). So every host vci **builds**
also gets a record, `/var/lib/vci/veval/<key id>.veval` (nix-store-core's `veval`), written
after the build so that a consumer's hit always finds the out in the cache:

```
Version: veval-1
Key: <sha256 of the fields below>
Form: git+file?rev
Commit: <sha>
Tree: <git rev-parse sha^{tree}>
Lock: <git rev-parse sha:flake.lock>
Host: mimir
Nix: nix (Nix) 2.31.2
Drv: /nix/store/…-nixos-system-mimir-….drv
Out: /nix/store/…-nixos-system-mimir-…
EvalSeconds: 32
```

The key is the commit, not the tree: `self.rev` is an evaluation input
(`system.configurationRevision`), so one tree at two commits evaluates to two toplevels.
`Nix` is the evaluating `nix --version`, so two Nix versions never share a record. The
record is unsigned; vcache serves it at `GET /veval/<key id>.veval` signed at serve time with
the key it signs narinfos with, so vci never holds a key. An eval-failed or build-failed
host, or a commit without a `flake.lock`, has no record. Records older than two weeks are
removed at the start of a step. Nothing here can fail a step: a record that is missing is
a consumer's miss.

## Build provenance (vattest, #376)

With `--attest-key-file FILE` (vci's attestation key in Nix's secret key format,
`vci-attest-<n>`, from sops through `LoadCredential`; read at every write), every host built
for **main** (never a PR) gets a signed provenance record,
`/var/lib/vci/vattest/<commit>-<host>.vattest` (nix-store-core's `vattest`, 0644): the builder
(`vci@<own host>`), the ref, the commit, its tree and `flake.lock` blob, the host, the drv,
the out, `sha256:` over the out's closure paths (from the store database, `--db`), how many
paths, the CVE line and the time, signed with the attestation key. vcache serves it as written
at `GET /vattest/<commit>-<host>.vattest`; vdeploy verifies it before it activates the out.

The CVE line is the host's scan of that commit, `<result> findings=<n> critical=<n> kev=<n>
new=<n>` (`scan-failed …` included), written right after that host's own scan; a host that is
not scanned gets `not-scanned`, written as soon as every host is built and before the scans
start. The nightly re-scan writes none. Without the key, a failed build, or anything that
cannot be read (the key, git, the database), there is no record: one journal line,
`vci: vattest <host>: …`, and the step goes on. Records older than two weeks are pruned with
the veval records.

## CVE scan (off by default, #345)

Decided in `docs/adr/0011-sbom-cve-scanner.md`. With `--scan-host NAME` (the feature's
`scan.enable`, and `scan.hosts` = the fleet's `vdeploy` hosts), a commit vci builds also
gets a **scan phase**. It runs after every host is built, so it never delays a deploy's
veval record:

1. **KEV**: CISA's Known Exploited Vulnerabilities feed (`--kev-url`). It is fetched once
   per commit, retried on the same bounded Schedule as the forge (10 s, 20 s).
2. **Allowlist**: `common/ci/cve-allowlist.json`, read from the commit being scanned.
3. For each scanned host that built, one after another:
   - **sbomnix** writes the CycloneDX SBOM of the toplevel's runtime closure.
   - **vulnxscan** scans the **store path**: grype on its own SBOM, plus vulnix. Given an
     SBOM instead, it would drop vulnix and the nixpkgs patch detection. osv.dev is skipped
     unless `--scan-osv` is given.
   - Its scratch, and grype's database download, go to `/var/lib/vci/tmp`. The host's /tmp
     is a 2 GiB tmpfs, and the database is 3.5 GB. The scanners' caches live in
     `/var/lib/vci/.cache`.
4. Each finding is one (CVE id, package). It is marked:
   - **kev**: the CVE is in the feed.
   - **allowlisted**: an entry names exactly this (CVE id, package) and has not expired.
     The match is exact, never a pattern. An entry counts through its `expires` day (UTC)
     and not after it.
   - **new**: main's latest scan of the same host (`scan/main-<host>.json`) does not
     have it.
5. **Verdict**, in this order:
   - `fail`: some new, not allowlisted finding is in KEV or has CVSS ≥ 9.0.
   - `incomplete`: something needed is missing (the KEV feed, main's baseline, or a
     readable allowlist).
   - `pass`: otherwise.
   - `scan-failed`: the scanner failed. A feed or scanner that is down is never `pass`.
   - Existing findings are reported, never blocking.

Files, world-readable, per commit:
`/var/lib/vci/scan/<sha>/<host>/{sbom.cdx.json,vulns.csv,summary.json}`.
- `vulns.csv` is vulnxscan's, unfiltered.
- Commit directories older than 7 days are removed at the start of a step.
- `scan/main-<host>.json` is the baseline: a copy of main's latest `summary.json` that did
  not fail.

### summary.json (schema 1)

| field | |
|---|---|
| `schema` | `1` |
| `sha`, `ref`, `host`, `out` | the commit, `main` or `pull/N`, the host, the scanned toplevel |
| `result` | `pass`, `fail`, `incomplete` or `scan-failed` |
| `error` | the scanner's last lines when `scan-failed`, else `""` |
| `scanSeconds`, `at` | how long sbomnix + vulnxscan took; when (Unix seconds) |
| `kevFeed` | whether the KEV feed was read |
| `baseline` | main's commit the findings were compared with, or `null` |
| `allowlistError` | why the allowlist was unusable, or `null` |
| `counts` | `{critical, high, medium, low, unknown}`: findings not allowlisted, by CVSS (≥ 9.0, ≥ 7.0, ≥ 4.0, > 0, none) |
| `kev`, `new`, `allowlisted` | counts: not-allowlisted findings in KEV; not-allowlisted findings new against main; allowlisted findings |
| `blocking` | the findings that made it `fail` |
| `findings` | every finding: `id`, `package`, `version`, `severity` (CVSS or `null`), `band`, `kev`, `allowlisted`, `new` |

The per-host counts for vposture (#347) are `counts` and `kev`.

### The nightly re-scan

With scan hosts, the daemon runs a second id_effect Schedule beside the step: hourly, it
checks whether a day (`NIGHTLY_SECS`) has passed since the last re-scan. The time of the
last re-scan is kept in `scan/nightly.at`, so a restart never re-scans early.

When one is due and the host is not busy, it does the following:
- fetches KEV once;
- re-scans main's root of each scanned host, at the commit of its last scan, with
  refreshed databases. A root that has moved past its last scan is left to the next scan
  of main.

The re-scan is an ordinary scan of `main`: summary.json, the baseline, the metrics and
the status are all updated. The step and the re-scan share one permit, so a re-scan
never runs beside an evaluation or a build.

Findings that the previous scan of main did not have become a note: a CVE published
since, or a database that learned more. The note is a table, KEV first, then by CVSS,
at most 50 rows. With `--scan-issues` (the feature's `scan.issues`, off by default) it
goes to **one open issue per host**:
- the title is `vci: new CVE findings on <host>`, the label `security`;
- the issue is opened once and commented on after that;
- the issue goes out with the status token, which then needs `issues: write`
  (vci-token `--issues`);
- a note that could not be filed (GitHub down, no token yet) is kept in
  `scan/unfiled-<host>.md` and goes out with the next one.

Without `--scan-issues` the new findings stay in summary.json and the journal.

## Metrics

| metric | |
|---|---|
| `vci_eval_seconds{host,ref}` | the latest evaluation, `ref` = `main` or `pr` |
| `vci_build_seconds{host,ref}` | the latest build |
| `vci_last_result{host,ref,result}` | 1 for the result it had |
| `vci_commits_built_total` | commits built for every host |
| `vci_pending_commits` | open heads not built yet |
| `vci_last_build_timestamp_seconds`, `vci_last_step_timestamp_seconds` | liveness |
| `vci_scan_seconds{host,ref}` | the latest CVE scan (sbomnix + vulnxscan), #345 |
| `vci_scan_result{host,ref,result}` | 1 for the latest scan's verdict: `pass`, `fail`, `incomplete`, `scan-failed` |
| `vci_cve_findings{host,ref,severity}` | findings not allowlisted, per band, in the latest scan that ran |
| `vci_cve_kev{host,ref}`, `vci_cve_new{host,ref}` | of those, in CISA KEV; new against main |

The eval seconds per host, and how often a commit leaves a host's `drv` unchanged, are
what veval (#243) is decided on.

## Commit statuses (off by default)

Without `--status-token-file`, vci posts nothing: the PR's CI result stays GitHub
Actions'. With it, every host gets a `vci/<host>` status on every commit vci builds:
`pending` when it starts, then `success` ("built in 3m12s (eval 41s) · 4 changed, 1 added,
0 removed, +12.3 MiB vs main") or `failure`. The token is read from the file at every
post, so whatever mints it can replace it. It is handed to curl on stdin as a header,
never in argv or the environment. The NixOS feature passes the file with systemd's
`LoadCredential` (option `statusTokenFile`, null by default). The intended token is an
installation token of the vbump GitHub App (#189, #228), which has **Commit statuses:
Read and write**.

With the CVE scan on (#345), every scanned host also gets `vci/cve/<host>`: `pending`
while it is scanned, then `success` (no new critical or KEV CVE against main), `failure`
("1 new critical/KEV vs main: CVE-… (zlib)") or `error` (`incomplete` or `scan-failed`:
the scan could not judge, never a pass). It is advisory, not a required check (#345).

### vci-token (GH-247)

The crate's second binary mints that token:

```
vci-token --app-id ID --key-file FILE --out FILE [--repo-slug OWNER/REPO]
          [--every DURATION] [--once] [--api URL] [--curl PROG] [--openssl PROG] [--issues]
          [--wide]
```

Each refresh signs a JWT for the app (RS256, `openssl dgst -sha256 -sign` with the
app's private key, valid nine minutes), looks up the app's installation on the
repository, and asks for an installation token narrowed to that repository and to
`statuses: write` (and `issues: write` with `--issues`, for the nightly CVE issues, #345).
The token is written atomically to `--out`. The JWT goes to curl on
stdin, never argv; the key is only ever a path. Refreshes repeat on a spaced id_effect
Schedule (`--every`, default 30m; tokens last an hour) and a failed mint is retried on
vci's bounded `transient` Schedule. The NixOS feature runs it as the `vci-token` unit
when `features.nix.vci.statusApp.privateKeyFile` is set (null by default): the key comes
from a root-only file through `LoadCredential`, and the token lands in
`/run/vci-token/token` (vci-token:vci, 0440), which vci reads. Setup:
`docs/runbooks/updates.md` §7.

`--wide` (features/nix/equilibrium) mints an installation-wide token instead: the
installation is still found through `--repo-slug`, but the request body is `{}`, so the
token carries the app's own permissions on every repository the app is installed on
(`--issues` adds nothing to it). The `equilibrium-token` unit runs it that way and writes
`/run/equilibrium-token/token` (`docs/runbooks/equilibrium.md`). Without `--wide` the
request is unchanged.

## Tests

- `src/*.vlt` (cargo test, also the package's checkPhase):
  - which commit is next;
  - forks and deleted head repos refused;
  - root names and pruning;
  - the record's JSON round trip;
  - the metrics' bounded labels;
  - the status text in 140 characters;
  - the ledger on disk;
  - a token file never reaching argv;
  - whole steps against a scripted world: main first, then the PR with its diff, one
    host's failure isolated, statuses per host, a forge that is down, a closed PR's roots
    dropped;
  - the CVE scan (`scan.vlt`, #345): vulns.csv parsed, the allowlist with its expiry, KEV,
    the verdict (a new critical or KEV fails, allowlisted passes, expired fails, a feed,
    baseline or allowlist missing is incomplete), summary.json, the scan metrics' bounded
    labels, the `vci/cve/<host>` status in 140 characters, the nightly's note and the
    host's issue (due once a day, busy waits, a forge that is down keeps the note for the
    next one), and whole steps: scanned
    after every build, a scanner or feed that is down never clean, an unbuilt host never
    scanned.
- `features/nix/vci/test.nix` (`nix build .#checks.x86_64-linux.vci-vm`): a cache node
  with vcache and a restricted daemon, switched into vci live and out again, against a
  local repository and open-PR list:
  - main built for both hosts, with roots and metrics;
  - a client substituting the result with `max-jobs 0` (zero local builds);
  - a same-repository PR built with its diff, and a fork's PR never;
  - one host failing to evaluate without stopping the other;
  - a closed PR's roots dropped;
  - the CVE scan switched in live with stub scanners (an SBOM and a report for the scanned
    host only, readable by others, scratch under vci's state), a PR adding a critical CVE
    failing, allowlisted passing, expired failing, the KEV feed down `incomplete`, the
    scanner down `scan-failed`, and switched out live: built, not scanned.
