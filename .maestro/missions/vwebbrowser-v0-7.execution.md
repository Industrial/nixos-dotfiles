# Execution overlay: vwebbrowser 0.7.0

Same rules as the 0.2–0.5 overlays: one agent at a time, pipelined (the next leaf starts when the
previous is in CI), the issue's `## ID plan` is the contract, and `.tmp/d3-leafwatch.sh` takes each PR
through merge → deploy → Deployed → ship. Planned on 2026-12-02 from gap list #628; tracker #751.
Each card starts in Ready on board 3; move it with `.tmp/vwb-card.sh <n> <status>`.

| # | Issue | Slug | Note |
|---|-------|------|------|
| 1 | #720 | pageinfo | page info and certificate viewer (normal) |
| 2 | #721 | sitedata | site data manager (vwb:sitedata) (normal) |
| 3 | #722 | export | export bookmarks and history (tiny) |
| 4 | #723 | addresses | saved addresses (vwb:addresses), never passwords (normal) |
| 5 | #724 | addressfill | fill a form from a saved address (normal) |
| 6 | #725 | downloadsdrag | drag a finished download out; pause/resume documented as unsupported (tiny) |
| 7 | #726 | share | share a link (copy, email) and show its QR code (normal) |
| 8 | #727 | screenshot | screenshot the page (tiny) |
| 9 | #728 | useragent | per-site user agent and a mobile user agent (normal) |
| 10 | #729 | languages | content language preference (Accept-Language) (tiny) |
| 11 | #730 | fonts | fonts, minimum font size and default zoom (normal) |
| 12 | #731 | encoding | text-encoding override (tiny) |
| 13 | #732 | suggestions | opt-in search suggestions (off by default) (normal) |
| 14 | #733 | sessions | named sessions + release 0.7.0: tag, GitHub release, close tracker #751 + milestone (normal) |

Release (last leaf): bump the versions (crate, default.nix, assay, Flatpak metainfo, README), tag
`vwebbrowser-v0.7.0` after the deploy, create the GitHub release listing every 0.7.0 issue, close tracker
#751 and the milestone.

Maestro: optional per leaf (`task from-spec .maestro/specs/vwebbrowser-v0-7.md` + claim); a skipped
Maestro step is a noted deviation, not a blocker.
