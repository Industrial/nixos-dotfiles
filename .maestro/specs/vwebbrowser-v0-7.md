---
title: vwebbrowser 0.7.0 — data, desktop and settings
slug: vwebbrowser-v0-7
mode: heavy
work_type: initiative
risk_class: low
version: 1
acceptance_criteria:
  - "Each leaf ships as one PR that closes its GitHub issue (tracker #751, milestone 'vwebbrowser 0.7.0'), merges with CI green, is confirmed deployed, and its board-3 card moves to Deployed; the issue's '## ID plan' is the contract"
  - "Same architecture rules as earlier versions: every component an id_effect service returning Effect<A,E,R>, logic in Voltaic .vlt, Rust/GTK only as a thin edge in src/gtk_edge*.rs, no hand-rolled loops/threads/retries"
  - "No runtime network fetching; vwebbrowser-egress-vm stays at 0"
  - "Every new shortcut is in keymap.vlt, the README table and the cheat sheet (cheatsheet.vlt group_of stays exhaustive); every new setting is on vwb:settings and in the config file"
  - "Tests never touch the owner's display (VM or a private Xvfb)"
  - "Download pause/resume is documented as unsupported (WebKitGTK 2.54 WebKitDownload has cancel only)"
  - "Search suggestions are off by default; the egress VM stays at 0"
  - "Released as vwebbrowser-v0.7.0 in the last leaf (#733): versions bumped, tag, GitHub release, tracker #751 and the milestone closed"
non_goals:
  - "Password manager, extensions, sync (owner rulings)"
  - "#562 Flathub submission (owner-only, kind: manual)"
  - "Saved passwords and card data (owner ruling: none)"
  - "Download pause/resume (no WebKitGTK API)"
dependencies:
  - "vwebbrowser 0.6.0 released"
sources:
  - "GitHub #628 (gap list), tracker #751"
  - ".maestro/missions/vwebbrowser-v0-7.execution.md"
---

# vwebbrowser 0.7.0

Data the user owns, desktop hand-offs and content settings, from the gap list #628.

Sequential, one agent at a time, pipelined (the next leaf starts while the previous is in CI).
Leaves, in order: #720, #721, #722, #723, #724, #725, #726, #727, #728, #729, #730, #731, #732, #733.
