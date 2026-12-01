#!/usr/bin/env bash
# Render tailscale/policy.nix to tailscale/policy.hujson (#352).
#
#   bash tailscale/render.sh          rewrite policy.hujson
#   bash tailscale/render.sh --check  exit 1 if policy.hujson is not the rendering
#
# tailscale/policy.assay.nix makes the same comparison in CI; this is the way to fix it.
# Needs nix-instantiate and jq (bin/with-devenv bash tailscale/render.sh).
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
out="$here/policy.hujson"

render() {
    cat <<'HEADER'
// Tailnet policy for the fleet (#352). GENERATED from tailscale/policy.nix and
// common/fleet.nix by `bash tailscale/render.sh`: edit those, never this file, and never
// the admin console. An emergency console edit must be followed by a PR that puts the
// same change here (docs/runbooks/tailnet-policy.md).
HEADER
    nix-instantiate --eval --strict --json -E "import $here/policy.nix {}" | jq .
}

if [[ "${1:-}" == "--check" ]]; then
    if ! diff -u "$out" <(render); then
        echo "tailscale/policy.hujson is stale: run bash tailscale/render.sh" >&2
        exit 1
    fi
else
    render >"$out"
fi
