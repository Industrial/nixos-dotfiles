# Runbook: vaudit, audit log summaries for STIG evidence

vaudit (`rust/tools/vaudit`, `features/security/vaudit`, #403) reads auditd's log and turns it
into evidence that the STIG's audit controls do their job. It summarises the log per rule key
(`-k`) and per STIG control for each UTC day, exports counters to Prometheus, and alerts when
records are lost.

It runs on **muninn** (the full audit set, ADR-0008). drakkar follows once muninn is verified.
mimir waits for an explicit owner go. It is an addition, not a replacement, so the rollback is
`features.security.vaudit.enable = lib.mkForce false;`.

## What it reads

| Source | What | Why |
|---|---|---|
| `/var/log/audit/audit.log*` | every record auditd wrote: `audit.log` and its rotations | the evidence itself |
| the journal, `_TRANSPORT=kernel` + `SYSLOG_IDENTIFIER=auditd` | the kernel's `audit: backlog limit exceeded`, `audit_lost=`, `rate limit exceeded`; auditd's disk space and disk error notices | only the journal carries them |

The journal is **not** the source of the records. On muninn, measured 2026-12-02 as the
operator, it held `_TRANSPORT=audit` records for 2026-12-01 18:27–18:52 only (the #349 A/B
run) and none before or since, although auditd and the rules were active the whole time.

A pass resumes at the **inode and byte offset** where the last one stopped. auditd's ROTATE
renames files without changing their inodes, so a rotation loses nothing that was still on
disk. A position whose inode is gone was rotated away before vaudit finished reading it. That
is counted as a **gap** (`vaudit_gaps_total`, the `VauditGap` alert), and the day is marked
partial. The first day vaudit sees is partial too, because it starts mid-day. The pass runs
every 5 minutes.

auditd only rotates when `num_logs` is 2 or more. The fleet leaves it unset, so
`audit.log` is never rotated and keeps growing until the space actions fire. On muninn,
vaudit's first pass (2026-12-02) found 7.27 million records covering 11 days in one file. vaudit
reads the log 8 MiB at a time, so a file of any size costs the same memory; the unit is
capped at 512 MB (`MemoryMax`). That first pass took about 95 s of CPU, and later passes read
only what is new. Bounding the log itself (`num_logs`, `max_log_file`) is an auditd setting
the STIG controls own, and vaudit does not touch it.

## What it produces

| Output | Where | Readable by |
|---|---|---|
| per-day report, JSON and Markdown | `/var/lib/vaudit/reports/<YYYY-MM-DD>.{json,md}` (really `/var/lib/private/vaudit`) | root (0700, like the audit log it is derived from) |
| counts-only summary of today and the last complete day | `/var/lib/prometheus-node-exporter-text/vaudit.json` | everyone: no user names, no executables |
| counters | `/var/lib/prometheus-node-exporter-text/vaudit.prom` | node_exporter, so Prometheus |

A day report holds, for the day:

- **per STIG control:** the rule keys its rules carry, with events and failures. Every
  configured key is listed, including those with zero events: zero means the rule is loaded
  and nothing matched.
- **per rule key:** events, failures (`success=no`), and the top users, executables and
  syscalls. The user is the login uid (auid), which survives sudo.
- record types, failed authentications by account, the kernel and auditd notices.
- **anomalies:** a key absent from every stored prior day (up to 7), or a count over 3× their
  mean plus 100.

A day's report is written whole when its last record is read, and rewritten every pass until
then (`complete: false`). The store keeps 400 days and at most 64 MiB, oldest first.

To read a report (root):

```bash
sudo cat /var/lib/vaudit/reports/$(date -u +%F).md
```

Without root, today's counts per key and control:

```bash
jq '.today | {day, records, events, failures, controls}' /var/lib/prometheus-node-exporter-text/vaudit.json
```

## The privilege it needs, and why

The STIG keeps the audit log root's: `log_group = root` (V-268110), directory and file owned and
grouped by root (V-268111, V-268112), directory 0700 (V-268113), log 0600 (V-268114). Each of
the obvious ways to let a service read it weakens one of these:

| Option | Rejected because |
|---|---|
| `log_group = vaudit` | breaks V-268110 and V-268112 |
| an ACL on `/var/log/audit` | the ACL mask shows as group bits, so the modes V-268113/V-268114 check stop being 0700/0600 |
| a group-readable directory | breaks V-268113 |
| a root service | more than reading needs |

So vaudit leaves the log alone and gets **one capability, `CAP_DAC_READ_SEARCH`** (read and
search past file permissions, nothing else), as a systemd **DynamicUser** `vaudit`. What that
capability can reach is narrowed by the unit's mount namespace:

| Path | In vaudit's namespace |
|---|---|
| `/etc`, `/var`, `/run`, `/srv`, `/mnt`, `/media`, `/opt`, `/nix/var` | empty read-only tmpfs |
| `/var/log/audit`, `/var/log/journal`, `/run/log/journal` | bound back read-only |
| `/etc/passwd`, `/etc/group`, `/etc/machine-id` | bound back read-only (uid → name, the journal's machine) |
| `/var/lib/vaudit` (its state), the textfile directory | the only writable paths |
| `/home`, `/root` | hidden (`ProtectHome`) |
| `/boot`, `/efi` | inaccessible |

So `/etc/shadow`, the ssh host keys, sops keys under `/var/lib` and `/run`, and `/boot` are not
in its namespace at all. It also has no network (`PrivateNetwork`, `IPAddressDeny=any`,
`AF_UNIX` only), no other capability in its bounding set, `NoNewPrivileges`, and a
`@system-service` syscall filter without `@privileged`.

The VM test (`nix build .#checks.x86_64-linux.vaudit-vm`) checks each of these on a running
system under the real STIG base-safe:

- the process's `CapEff`, `CapBnd` and `CapAmb` are exactly `0x4`;
- `/proc/<pid>/root/etc` holds only `group`, `machine-id` and `passwd`;
- `/etc/shadow`, `/etc/ssh`, `/var/lib/nixos`, `/run/wrappers` and `/nix/var/nix/db` are
  absent from its root;
- as the `vaudit` user, the log is refused without the capability and read with it, and it
  cannot be written;
- the log's modes are `700 root root` / `600 root root` before and after.

The feature's assay suite (`features/security/vaudit/default.assay.nix`) also checks that the
evaluated auditd settings and the tmpfiles modes on `/var/log/audit` are identical with and
without vaudit. **No STIG control is weakened.**

## STIG controls it serves

| Control | Evidence |
|---|---|
| V-268080 (auditd enabled) | records flow: `vaudit_records_total` grows, and the day report counts them by type |
| V-268091, V-268094 – V-268100, V-268163 – V-268167 | per-key and per-control events and failures, every day, with who and what (the key → control map is checked against the controls' own rules) |
| V-268093 (backlog limit) | `VauditRecordsLost` on the kernel's backlog, lost and rate-limit messages |
| V-268101 – V-268106 (space and disk actions = `syslog`) | `VauditSpaceLow`: the syslog notice reaches a person through Alertmanager and ntfy. Without a destination, the stig-compliance runbook calls these notices "decorative". |
| vposture's STIG card | observed `stig.audit_evidence` (a fresh, readable pass), `stig.audit_lost`, `stig.audit_failures`, `stig.audit_anomalies` |

## Alerts

All go through the alerting host's Alertmanager to ntfy `fleet-alerts` (#672):

| Alert | Fires on | Severity |
|---|---|---|
| `VauditRecordsLost` | `increase(vaudit_kernel_messages_total{kind=~"lost\|backlog\|rate_limit"}[1h]) > 0` | critical |
| `VauditSpaceLow` | the same for `space\|disk_error` | critical |
| `VauditSourceDown` | `vaudit_source_up{source="audit_log"} == 0` for 15m | critical |
| `VauditGap` | `increase(vaudit_gaps_total[1h]) > 0` | warning |

The counters live in vaudit's state, so a restart counts nothing twice. vhealth's
`vaudit-metrics` probe fails when `vaudit.prom` is more than an hour old.

## Operating it

- Probe, no root: `systemctl is-active vaudit && grep -E '^vaudit_(source_up|events_total)' /var/lib/prometheus-node-exporter-text/vaudit.prom`
- One pass by hand (root, the unit's sandbox does not apply): `sudo vaudit --once --state-dir /tmp/vaudit-x --host $(hostname)` writes its reports under `/tmp/vaudit-x`.
- Restarting `vaudit.service` is safe at any time. It resumes from its state.
- A new rule key in a STIG control: add it to `features.security.vaudit.controls`. The assay
  claim `controlsAreTheStigsKeys` fails until the map matches the controls.
