---
title: vwebbrowser 0.6.0 — daily-use polish and engineering follow-ups
slug: vwebbrowser-v0-6
mode: heavy
work_type: initiative
risk_class: low
version: 1
acceptance_criteria:
  - "Each leaf ships as one PR that closes its GitHub issue (tracker #750, milestone 'vwebbrowser 0.6.0'), merges with CI green, is confirmed deployed, and its board-3 card moves to Deployed; the issue's '## ID plan' is the contract"
  - "Same architecture rules as earlier versions: every component an id_effect service returning Effect<A,E,R>, logic in Voltaic .vlt, Rust/GTK only as a thin edge in src/gtk_edge*.rs, no hand-rolled loops/threads/retries"
  - "No runtime network fetching; vwebbrowser-egress-vm stays at 0"
  - "Every new shortcut is in keymap.vlt, the README table and the cheat sheet (cheatsheet.vlt group_of stays exhaustive); every new setting is on vwb:settings and in the config file"
  - "Tests never touch the owner's display (VM or a private Xvfb)"
  - "#566 is the first leaf: its View Transitions fix makes vwebbrowser-vm deterministic before the nightly job"
  - "DRM/Widevine is documented as a won't-fix (README + vwb:welcome), never implemented"
  - "Released as vwebbrowser-v0.6.0 in the last leaf (#719): versions bumped, tag, GitHub release, tracker #750 and the milestone closed"
non_goals:
  - "Password manager, extensions, sync (owner rulings)"
  - "#562 Flathub submission (owner-only, kind: manual)"
  - "DRM/Widevine (won't-fix, documented)"
  - "0.7.0 and 0.8.0 items"
dependencies:
  - "vwebbrowser 0.5.0 released (#629)"
sources:
  - "GitHub #628 (gap list), tracker #750"
  - ".maestro/missions/vwebbrowser-v0-6.execution.md"
---

# vwebbrowser 0.6.0

Daily-use polish and every known engineering follow-up from the gap list #628. The engineering leaves go first so the nightly VM job starts green.

Sequential, one agent at a time, pipelined (the next leaf starts while the previous is in CI).
Leaves, in order: #566, #706, #707, #708, #709, #710, #711, #712, #713, #714, #715, #716, #717, #718, #719.
