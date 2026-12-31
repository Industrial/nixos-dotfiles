# ADR-0014: vattest, signed build provenance from vci, checked by vdeploy before a switch

- Status: accepted (2026-12-02), #376
- Context: #342 (store signing, ADR-0007), #345 (CVE scan, ADR-0011), #243 (veval), #221
  (signed commits), #407 (vsign, key lifecycle)

## Context

vdeploy deploys every merge to main on every host. Before #376 it checked that the head of
main is signed by GitHub (#221) and that every store path it substitutes is signed by a key
the host trusts (#342). Nothing said that the toplevel it is about to activate is the one the
fleet's own CI built from that commit. A cache that served a different closure under a valid
store signature, or a host that evaluated something else, would switch.

## Decision

vci (on the cache host) writes one **provenance record** per (commit of main, host) it built,
signed with a dedicated key, and vdeploy checks it after the plan and before the apply.

### Format: SLSA Provenance v1's fields in veval's signed text, not in-toto/DSSE JSON

Industrial/id_vstore `src/vattest.vlt`, version `vattest-1`:

| Field | SLSA Provenance v1 |
|---|---|
| `Builder` (`vci@drakkar`) | `runDetails.builder.id` |
| `Ref` (`main`), `Host` | `buildDefinition.externalParameters` |
| `Commit`, `Tree`, `Lock` (flake.lock's blob id) | `buildDefinition.resolvedDependencies` |
| `Out`, `Closure` (sha256 over the closure's sorted store paths), `ClosurePaths` | `subject` and its digest |
| `Drv` | `internalParameters` |
| `Cve` (vci's scan verdict and counts, or `not-scanned`) | `byproducts` |
| `BuiltAt` | `runDetails.metadata.finishedOn` |
| `Sig` | the envelope's signature |

Why not an in-toto Statement in a DSSE envelope: vdeploy and vci already parse, sign and
verify veval's narinfo-style text with ed25519 keys in Nix's format; a second encoding (JSON,
its canonicalisation, base64 payloads) is a second parser on the switch path for no gain inside
the fleet. The fields map one to one, so an exporter to in-toto is a pure function if a
consumer outside the fleet ever needs one.

The closure digest is over **store paths**, not narHashes: paths are input-addressed, so
every host that has the closure computes the same digest, while a narHash differs on a host
that built a path itself. The contents behind each path are what the narinfo signatures
(#342) vouch for when the path is substituted.

### The key

`vci-attest-1`, separate from every store key (`<host>-store-1`) and cache key: a record says
"the fleet's CI built this from that commit", which a store key does not. Generated with
`nix key generate-secret --key-name vci-attest-1` piped straight into `sops set
--value-stdin` (never printed, never on disk), as `vci-attest-key` in
`secrets/hosts/drakkar.json`. The public half is drakkar's `attestKey` in `common/fleet.nix`
(`fleet.attestKeys`, what vdeploy trusts). sops-nix decrypts it root-only; vci gets it through
LoadCredential and reads it at every write. Keys are Nix's format and vdeploy takes a list, so
vsign (#407) can rotate by adding `vci-attest-2` before dropping `-1`.

### What vdeploy checks

After the plan (evaluate, realise, diff) and only when it would switch: `GET
<cache>/vattest/<commit>-<host>.vattest` (vcache serves vci's files as written), then

1. one of `attest.keys` signed it (before any field is read);
2. its host, commit, toplevel, closure digest (from this host's store database), tree and
   flake.lock (from vdeploy's own clone) are the plan's;
3. the commit is on main.

A missing record is asked for again every `attest.every` (1m) up to `attest.wait` (45m), on an
id_effect Schedule: vci writes it after the build and the host's CVE scan, a few minutes after
the merge. A missing record is never a final verdict (#776): one drakkar eval took 1491 s, and
its record landed 41 s after the 45m wait. A plan still missing its record when the wait ends
is **awaited**. vdeploy asks once more after every poll until the record verifies (counted
verified, and `vdeploy_attest_verified_late_total`), arrives invalid, or main moves past the
commit (superseded). It is neither a failure nor a refusal, and `vdeploy_attest_awaiting` is
1 meanwhile. An invalid record is final at once. vci is latest-wins too: when two merges land
while it is busy it builds only the newer one, so the older never gets a record. A wait whose
commit main has moved past therefore ends **superseded**: nothing is applied (in any mode),
it is no failure, and the newer commit is planned next (`vdeploy_attest_superseded_total`).

### Modes and roll-out

- `off` (observe-mode hosts): nothing is asked.
- `warn` (stage 1, every deploy host): applied as before. A failure (an invalid record; a missing
  one is awaited, not failed) is a journal line, the plan's `attestation` field, `vdeploy_attest_failures_total` and the
  `VdeployAttestationFailed` alert (Prometheus → Alertmanager → ntfy).
- `enforce` (stage 2, host by host: muninn, drakkar, mimir): an invalid record is refused.
  Nothing is applied, the host keeps its generation, and `vdeploy_attest_refused_total` and
  the critical `VdeployAttestationRefused` alert fire. The head is not retried until main moves.
  A missing record is awaited, not refused: the host keeps its generation (plan action
  `awaiting`) until the record verifies and the switch is applied, or main moves on. An
  awaited record still missing after 2h raises `VdeployAttestationAwaited`.

A host goes to enforce only after warn has verified at least two real deploys there with no
failure; drakkar, additionally, after a week of warn with zero false failures (#376's AC).
mimir goes last and only with the owner's go.

**Rollback** of enforce, per host, one option: `features.nix.vdeploy.attest.mode =
lib.mkForce "warn";`. Of everything: `"off"` on the hosts and `features.nix.vci.attest.keyFile
= lib.mkForce null;` on drakkar.

## Consequences

- vdeploy is how every host gets every fix, so a bug that refuses everything strands the
  fleet. Mitigations: warn first, enforce per host with evidence, one-option rollback, and
  `fleet deploy <host> --legacy` (deploy-rs) still activates without vdeploy.
- What vci did not build cannot be deployed under enforce: a local `vdeploy-apply <toplevel>`
  by hand and `fleet deploy --legacy` are the operator's paths outside it, by design.
- Deploys wait for vci's scan of the host (a few minutes) in both warn and enforce, so warn
  measures exactly what enforce would do.
- vci down for longer than `attest.wait` holds deploys on enforce hosts (awaited, never refused).
  They resume on their own when the record arrives, and an alert fires after 2h.
