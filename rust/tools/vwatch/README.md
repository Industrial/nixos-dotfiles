# vwatch

Watches the upstream security baselines this repository depends on and reports each
change once (#348). Deterministic, no LLM in the loop, and nothing is ever applied.

| Source | Upstream | Compared with |
|---|---|---|
| `stig` | DISA's `U_Anduril_NixOS_V<v>R<r>_STIG.zip`: the vendored release and its successors `V<v>R<r+1>`, `V<v+1>R1` (HEAD requests; NIST NCP is a script-rendered page behind a challenge) | the vendored XCCDF: release, sha256, controls added / removed / changed |
| `openssh` | the OpenSSH portable directory listing | the host's sshd version |
| `github:<repo>` | GitHub's REST API: latest release, tags, or the default branch's newest commit | the pin (flake.lock's ref, nixpkgs' version), or the tag/head last reported |

A change is a **finding**: a title, a Markdown body, and a marker line
`<!-- vwatch:<source>:<key> -->`. Findings are files in
`<state>/findings/<source>/`; with issues on, each is one GitHub issue, found again by
its marker (open or closed) and updated in place, never opened twice.

```
vwatch --config FILE --state-dir DIR [--textfile-dir DIR] [--once]
       [--every DURATION] [--check DURATION] [--retry DURATION]
```

- The daemon checks every `--check` (1h, an id_effect `Schedule`) and runs when every
  source was last read `--every` ago (1d; `last-ok.at`, so a restart does not re-read).
- Each fetch is curl, retried on a bounded exponential `Schedule` (`--retry`, 10s then
  20s). A source still unreadable is **down**: `vwatch_source_up{source} 0`, its old
  findings kept, `last-ok.at` untouched (the next check retries), never "no change".
  `--once` exits 1 when a source is down.
- An upstream without a pin starts from what it sees on the first run; its baseline
  (`<state>/seen/`) advances only when the finding was filed as an issue.
- Metrics in `<textfile-dir>/vwatch.prom`: `vwatch_source_up`, `vwatch_findings`,
  `vwatch_issues_enabled`, `vwatch_issues_unfiled`, `vwatch_last_run_timestamp_seconds`,
  `vwatch_last_success_timestamp_seconds`.
- Issues use a token read from a file at every filing and handed to curl on stdin
  (never argv). On a host this is vci's minted installation token; see
  `features/security/vwatch`.

The configuration is JSON, written by the NixOS module (`src/config.vlt` documents it).

## Tests

`cargo test`: each watcher's recorded old and new upstream answer in `tests/fixtures/`
gives no finding and the expected issue body (`*.expected.md`) byte for byte; sources
down, retries, baselines and the tracker run against scripted capabilities.
`VWATCH_BLESS=1 cargo test` rewrites the expected bodies (then read the diff).
The VM test is `nix build .#checks.x86_64-linux.vwatch-vm`.
