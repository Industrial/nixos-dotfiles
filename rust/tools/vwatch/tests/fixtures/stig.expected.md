DISA's current Anduril NixOS STIG is not the vendored one.

| | vendored | upstream |
|---|---|---|
| Release | V1R3 (Release: 3 Benchmark Date: 30 Sep 2026) | V1R4 (Release: 4 Benchmark Date: 27 Jan 2027) |
| XCCDF sha256 | `5038c0a0e4fdf2534a78c16c0bf2ca71d0e929fbf814fdda5b701cb1fe3fbb61` | `16be6b16ee68133c62afa1ac43f86e2a01c71a3d615bd428e9c90efbad40d520` |
| Controls | 3 | 3 |

Source: https://dl.dod.cyber.mil/wp-content/uploads/stigs/zip/U_Anduril_NixOS_V1R4_STIG.zip

### Added (1)

- `V-269999` (medium): NixOS must log "sudo" use & its arguments.

### Removed (1)

- `V-268080` (medium): NixOS must enable the audit daemon.

### Changed (1)

- `V-268078`: rule SV-268078r1130947_rule -> SV-268078r1300001_rule; severity medium -> high

Nothing is applied automatically. To adopt it, follow "Updating to a new release" in `features/security/stig/data/PROVENANCE.md`: `lib/manifest.nix` throws until every added control is implemented and every removed one deleted.

<!-- vwatch:stig:V1R4-16be6b16ee68 -->
