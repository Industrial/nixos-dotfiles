# Execution overlay: vwebbrowser 0.8.0

Same rules as the 0.2–0.5 overlays: one agent at a time, pipelined (the next leaf starts when the
previous is in CI), the issue's `## ID plan` is the contract, and `.tmp/d3-leafwatch.sh` takes each PR
through merge → deploy → Deployed → ship. Planned on 2026-12-02 from gap list #628; tracker #752.
Each card starts in Ready on board 3; move it with `.tmp/vwb-card.sh <n> <status>`.

| # | Issue | Slug | Note |
|---|-------|------|------|
| 1 | #734 | webrtcbuild | WebRTC 1/5, a WebKitGTK build with WebRTC (opt-in package) (heavy) |
| 2 | #735 | webrtcmedia | WebRTC 2/5, settings, camera/mic/screen permissions and the capture indicator (normal) |
| 3 | #736 | webrtcegress | WebRTC 3/5, egress proof and a loopback call in the VM (heavy) |
| 4 | #737 | webrtccache | WebRTC 4/5, build before merge on the cache host; never an inline build at deploy (heavy) |
| 5 | #738 | webrtcenable | WebRTC 5/5, enable on the desktop host, the Flatpak and the docs (normal) |
| 6 | #739 | webauthn | WebAuthn / passkeys / security keys, check WebKitGTK 2.54 and wire or document (normal) |
| 7 | #740 | pip | picture-in-picture video (normal) |
| 8 | #741 | readaloud | reader view read-aloud (local speech only) (normal) |
| 9 | #742 | translateengine | on-device translation 1/2, models packaged by Nix and a translate service (heavy) |
| 10 | #743 | translateui | on-device translation 2/2, translate the page (normal) |
| 11 | #744 | webappmode | web apps 1/3, app windows (`--app`) (normal) |
| 12 | #745 | webappinstall | web apps 2/3, install a site as an app (launcher entry and icon) (normal) |
| 13 | #746 | webappflatpak | web apps 3/3, install from the Flatpak (DynamicLauncher portal) (tiny) |
| 14 | #747 | a11yorca | accessibility 1/2, screen reader (Orca) over the sidebar and toolbars (normal) |
| 15 | #748 | a11ycontrast | accessibility 2/2, high contrast (normal) |
| 16 | #749 | release08 | release 0.8.0 and close the gap list + release 0.8.0: tag, GitHub release, close tracker #752 + milestone (tiny) |

Release (last leaf): bump the versions (crate, default.nix, assay, Flatpak metainfo, README), tag
`vwebbrowser-v0.8.0` after the deploy, create the GitHub release listing every 0.8.0 issue, close tracker
#752 and the milestone.

Maestro: optional per leaf (`task from-spec .maestro/specs/vwebbrowser-v0-8.md` + claim); a skipped
Maestro step is a noted deviation, not a blocker.
