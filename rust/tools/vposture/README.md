# vposture

A per-host security scorecard (#347) and exposure inventory (#351), in Voltaic + id_effect.

```
vposture declared --facts FILE [--host H] [--json] [--now SECS]
vposture observed --facts FILE [--json] [--textfile-dir DIR [--once] [--interval D]]
                  [--ssh-audit PROG] [--ssh-port N] [--cve-summary FILE|URL [--curl PROG]] [--root DIR]
vposture pin CARD.json...
vposture gate --baseline FILE --exceptions FILE [--today YYYY-MM-DD] CARD.json...
```

Two halves, kept apart:

- **declared**: what the evaluated configuration says. `lib/posture.nix` reads the facts
  (`nix eval --json .#postureFacts.<host>`); `vposture declared` scores them. CI gates
  it (`bin/ci/posture`, the `posture` job).
- **observed**: what the running host does, read as the `vposture` user with no
  privilege (`features/monitoring/vposture`). Exported as node_exporter's textfile
  `vposture.prom`, with both halves' cards in `vposture.json` beside it.

Scoring and the gate are pure functions (`check.vlt`, `declared.vlt`, `exposure.vlt`,
`gate.vlt`); `observed.vlt` reads the host; `app.vlt` is the CLI and the daemon (an
id_effect `Schedule`, as vexporter).

## Facts (schema 1)

`nix eval --json .#postureFacts.<host>`, built by `lib/posture.nix`:

| field | |
|---|---|
| `schema`, `host` | `1`, the host |
| `stig` | the STIG report's summary: `profile`, `total`, `compliant`, `catOneOpen`, `pendingReboot`; `null` without a report |
| `nix` | `requireSigs`, `operator`, `trustedUsers`, `operatorTrusted` (directly or through a group) |
| `boot` | `secureBoot` (`features.hardening.secureBoot.enable`, lanzaboote), `kernelParams` |
| `sops` | `secrets` (declared through sops-nix), `operatorPassword`, `sopsHost` |
| `ssh` | `enable`, `modernOnly`, `kex`, `ciphers`, `macs` (`null` = OpenSSH's defaults), `hostKeyTypes`, `passwordAuthentication`, `permitRootLogin`, `ports` |
| `firewall` | `enable`, `trustedInterfaces`, `open`: every opened port or range, `{proto, from, to, interface}` (`interface` `any` = global) |
| `listeners` | services whose options state a non-loopback port: `{proto, from, to, service, bind}` |
| `exposure` | the host's allowlist from `common/fleet.nix`, normalised: `{proto, ports: [lo, hi], bind, user, owner, reason}` |
| `inputs` | each root `flake.lock` input: `{name, lastModified}` |

Nothing in the tree imports `profiles/hardened` or a `linux-hardened` kernel, so neither
is a fact.

## The scorecard (schema 1)

`vposture declared --json` and each element of `vposture.json`:

| field | |
|---|---|
| `schema`, `host`, `half`, `at` | `1`, the host, `declared` or `observed`, Unix seconds |
| `passed`, `known` | checks that pass, of the checks with a verdict: the score |
| `checks` | `{id, pass, value, better, gated, detail}` |
| `listening`, `unlisted` | observed only: sockets `{proto, addr, port, bind, user}` |

`pass` is `true`, `false` or `null` (no verdict: the input is missing, or the check is a
count with no target). `better` is `flag` (pass is better), `higher`, `lower` (a count; a
`lower` count passes at zero) or `info` (reported, never gated).

Declared checks: `stig.compliant` (higher), `stig.cat1_open` (lower),
`stig.pending_reboot` (info), `nix.require_sigs`, `nix.operator_untrusted`,
`boot.secure_boot`, `sops.in_use`, `sops.operator_password`, `ssh.modern_only`,
`ssh.kex_pq_only`, `ssh.no_rsa_host_key`, `ssh.no_password_auth`, `ssh.no_root_login`,
`firewall.enabled`, `exposure.unlisted` (lower: openings and listeners no allowlist entry
covers), `exposure.trusted_interfaces` (info: every listener is reachable there),
`inputs.oldest_age_days` (info: it worsens with no change, so it is never gated).

Observed checks: `secureboot.enabled`, `secureboot.keys_enrolled` (SetupMode 0; "not
enrolled" until #585 and #586), `tpm.present`, `kernel.cmdline_missing` (declared kernel
parameters the running kernel did not boot with: the pending-reboot case),
`ssh_audit.kex_pq_only`, `ssh_audit.no_rsa_host_key`, `ssh_audit.cves`,
`ssh_audit.failures`, `ssh_audit.version` (from `ssh-audit -j` against the host's own sshd
over loopback, #350), `cve.critical`, `cve.high`, `cve.kev`, `cve.medium` (vci's
`summary.json` schema 1, #345), `exposure.unlisted`, and where vaudit runs (#403,
`--audit-summary`, its `vaudit.json`) the STIG card's audit trail: `stig.audit_evidence`
(auditd's log read by a pass at most an hour old), `stig.audit_lost` (lower: the kernel's
lost, backlog and rate-limit messages and gaps today), `stig.audit_failures` and
`stig.audit_anomalies` (info).

The CVE counts come from vci's scan of main for this host. On the scan host (drakkar) that
is the file `/var/lib/vci/scan/main-<host>.json`; on every other fleet host it is the same
file served by the scan host's vcache at `http://<tailnet ip>:5100/vci/scan/main-<host>.json`
(#673), fetched with `curl` (`--curl`) each run. The unit's own traffic is allowed to that
one address besides loopback. A fetch that fails is `vposture_source_up{source="cve"} 0`.

Generation age and deploy lag are vexporter's (`vexporter_on_main`,
`vexporter_deploy_lag_seconds`, `vexporter_reboot_pending`), not measured again.

## The exposure allowlist (#351)

Per host in `common/fleet.nix` (`exposure`). An entry names a protocol (`tcp`, `udp`,
`any`), a port or range, optionally a bind class and a user, and carries its owner and
reason. A socket is listening when it is TCP LISTEN or unconnected UDP; `/proc/net` gives
its address, port and owning uid to any user, so the observed check needs no privilege
(the owning process is not read). Its address is classed `loopback` (never judged),
`wildcard`, `tailnet` (100.64/10, fd7a:115c:a1e0::/48), `link-local`, `multicast` or `lan`.

- Declared: a firewall opening or declared listener no entry covers (by protocol and the
  whole range) is `exposure.unlisted` in the declared card, which the gate holds at 0.
- Observed: a non-loopback socket no entry names is in `unlisted`, and in
  `vposture_unlisted_sockets` and `vposture_unlisted{...}`.

## The gate

`vposture gate` judges each card against its host's pins (`common/posture/baseline.json`,
written by `vposture pin` / `bin/ci/posture --pin`). A gated check regresses when a pinned
pass fails, a `higher` value drops, a `lower` value rises, or a pinned check disappears. A
check with no verdict and no value is never a regression. An exception in
`common/posture/exceptions.json` (`{host, check, reason, expires: "YYYY-MM-DD"}`) excuses a
regression through its `expires` day (UTC); an expired one does not, and is reported.
Improvements pass and are reported, and the pin is raised on purpose. A host with no pins
fails until it is pinned.

## Metrics

| metric | |
|---|---|
| `vposture_check{half,check}` | 1 pass, 0 fail (checks with a verdict) |
| `vposture_check_value{half,check}` | the check's count |
| `vposture_checks_passed{half}`, `vposture_checks_known{half}` | the score |
| `vposture_listening{proto,addr,port,bind,user}` | each listening socket (at most 256) |
| `vposture_unlisted{proto,addr,port,bind,user}` | each unlisted socket (at most 256) |
| `vposture_unlisted_sockets` | how many |
| `vposture_source_up{source}` | facts, sockets, secureboot, tpm, cmdline, ssh_audit, cve |
| `vposture_last_run_timestamp_seconds` | liveness |
