# Execution overlay: vwebbrowser 0.6.0

Same rules as the 0.2–0.5 overlays: one agent at a time, pipelined (the next leaf starts when the
previous is in CI), the issue's `## ID plan` is the contract, and `.tmp/d3-leafwatch.sh` takes each PR
through merge → deploy → Deployed → ship. Planned on 2026-12-02 from gap list #628; tracker #750.
Each card starts in Ready on board 3; move it with `.tmp/vwb-card.sh <n> <status>`.

| # | Issue | Slug | Note |
|---|-------|------|------|
| 1 | #566 | viewtransition | startViewTransition with acceleration off (existing issue) (tiny) |
| 2 | #706 | retryreload | the error page's Retry reloads instead of navigating (tiny) |
| 3 | #707 | httpproxyvm | VM coverage for HTTP proxies (tiny) |
| 4 | #708 | easylistbump | vbump keeps EasyList and EasyPrivacy fresh (normal) |
| 5 | #709 | nightlyci | nightly CI for the VM tests on main (normal) |
| 6 | #710 | sessionstate | keep back/forward history and scroll across unload and restart (normal) |
| 7 | #711 | historymenu | back/forward history menu (tiny) |
| 8 | #712 | duplicate | duplicate tab; reopen closed window (normal) |
| 9 | #713 | dragwindows | drag a tab between windows, or out into a new one (normal) |
| 10 | #714 | pdftitle | a PDF tab is titled with its file name (tiny) |
| 11 | #715 | searchselection | "Search for selection" in the context menu (tiny) |
| 12 | #716 | sidebar | show/hide the sidebar and remember its width (tiny) |
| 13 | #717 | autoplay | autoplay policy setting (normal) |
| 14 | #718 | firstrun | first-run page (vwb:welcome) (normal) |
| 15 | #719 | drmdoc | DRM/Widevine is a won't-fix (README + first-run page) + release 0.6.0: tag, GitHub release, close tracker #750 + milestone (tiny) |

Release (last leaf): bump the versions (crate, default.nix, assay, Flatpak metainfo, README), tag
`vwebbrowser-v0.6.0` after the deploy, create the GitHub release listing every 0.6.0 issue, close tracker
#750 and the milestone.

Maestro: optional per leaf (`task from-spec .maestro/specs/vwebbrowser-v0-6.md` + claim); a skipped
Maestro step is a noted deviation, not a blocker.
