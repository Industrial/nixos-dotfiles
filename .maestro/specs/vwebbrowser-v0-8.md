---
title: vwebbrowser 0.8.0 — WebRTC, web apps and the big ones
slug: vwebbrowser-v0-8
mode: heavy
work_type: initiative
risk_class: medium
version: 1
acceptance_criteria:
  - "Each leaf ships as one PR that closes its GitHub issue (tracker #752, milestone 'vwebbrowser 0.8.0'), merges with CI green, is confirmed deployed, and its board-3 card moves to Deployed; the issue's '## ID plan' is the contract"
  - "Same architecture rules as earlier versions: every component an id_effect service returning Effect<A,E,R>, logic in Voltaic .vlt, Rust/GTK only as a thin edge in src/gtk_edge*.rs, no hand-rolled loops/threads/retries"
  - "No runtime network fetching; vwebbrowser-egress-vm stays at 0"
  - "Every new shortcut is in keymap.vlt, the README table and the cheat sheet (cheatsheet.vlt group_of stays exhaustive); every new setting is on vwb:settings and in the config file"
  - "Tests never touch the owner's display (VM or a private Xvfb)"
  - "WebRTC is an opt-in package (features.network.vwebbrowser.webrtc, default false) built before merge by vci on the cache host (common/fleet.nix isCacheIn) and never built inline at deploy; rollback is setting it false"
  - "Translation and read-aloud run on the device only; models are Nix inputs (no runtime fetching)"
  - "The last leaf closes the gap list #628"
  - "Released as vwebbrowser-v0.8.0 in the last leaf (#749): versions bumped, tag, GitHub release, tracker #752 and the milestone closed"
non_goals:
  - "Password manager, extensions, sync (owner rulings)"
  - "#562 Flathub submission (owner-only, kind: manual)"
  - "DRM/Widevine (won't-fix)"
  - "A second nixpkgs pin for WebKitGTK (rejected: glib/gtk4/GStreamer must match)"
dependencies:
  - "vwebbrowser 0.7.0 released"
sources:
  - "GitHub #628 (gap list), tracker #752"
  - ".maestro/missions/vwebbrowser-v0-8.execution.md"
---

# vwebbrowser 0.8.0

The big items from the gap list #628. WebRTC comes first, in five leaves, because it needs our own WebKitGTK build.

Sequential, one agent at a time, pipelined (the next leaf starts while the previous is in CI).
Leaves, in order: #734, #735, #736, #737, #738, #739, #740, #741, #742, #743, #744, #745, #746, #747, #748, #749.
