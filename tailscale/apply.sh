#!/usr/bin/env bash
# Apply tailscale/policy.hujson to the tailnet, with a saved rollback and a lockout check (#352).
#
#   bash tailscale/apply.sh fetch           save the live policy (the rollback) and print its path
#   bash tailscale/apply.sh diff            fetch, then diff the live policy against the file
#   bash tailscale/apply.sh validate        Tailscale validates the file and runs its `tests`
#   bash tailscale/apply.sh apply --yes     the guarded apply (below)
#   bash tailscale/apply.sh rollback FILE   put FILE back as the live policy
#
# Credential, from the environment (never from argv): TS_API_KEY, or TS_OAUTH_ID and
# TS_OAUTH_SECRET of an OAuth client with the policy_file scope. TS_TAILNET defaults to
# "-" (the credential's own tailnet). Nothing here needs root, and nothing touches a host.
#
# `apply --yes`, in order, stopping at the first failure:
#   1. policy.hujson is the rendering of policy.nix (render.sh --check)
#   2. the live policy and its ETag are saved under .tmp/tailnet/ (no saved copy, no apply)
#   3. Tailscale validates the file and its tests pass
#   4. tailscale/lockout-check.sh passes BEFORE the change (a fleet already broken is not
#      the policy's fault, and must not be blamed on it afterwards)
#   5. the file is posted with If-Match on the saved ETag (a console edit in between
#      makes Tailscale refuse instead of overwriting it)
#   6. tailscale/lockout-check.sh runs AFTER; if it fails, the saved policy is posted back
#      at once and the check runs again
# The rollback goes over the Tailscale API (the internet), not the tailnet, so a policy
# that cuts ssh between hosts does not cut the way back.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/.." && pwd)"
policy="$here/policy.hujson"
state="$root/.tmp/tailnet"
api="https://api.tailscale.com/api/v2/tailnet/${TS_TAILNET:--}/acl"
mkdir -p "$state"
chmod 700 "$state"

die() {
    echo "apply.sh: $*" >&2
    exit 1
}

# A bearer token from the environment's credential, on stdout.
token() {
    if [[ -n "${TS_API_KEY:-}" ]]; then
        printf '%s' "$TS_API_KEY"
    elif [[ -n "${TS_OAUTH_ID:-}" && -n "${TS_OAUTH_SECRET:-}" ]]; then
        curl -sfS https://api.tailscale.com/api/v2/oauth/token \
            --data-urlencode "client_id=$TS_OAUTH_ID" \
            --data-urlencode "client_secret=$TS_OAUTH_SECRET" |
        jq -er .access_token
    else
        die "no credential: set TS_API_KEY, or TS_OAUTH_ID and TS_OAUTH_SECRET (policy_file scope)"
    fi
}

# fetch → prints the path of the saved live policy; its ETag sits next to it (.etag).
fetch() {
    local out headers
    out="$state/live-$(date -u +%Y%m%dT%H%M%SZ).hujson"
    headers="$out.headers"
    curl -sfS -H "Authorization: Bearer $TOK" -H "Accept: application/hujson" \
        -D "$headers" -o "$out" "$api" || die "could not read the live policy"
    tr -d '\r' <"$headers" | sed -n 's/^[Ee][Tt]ag: *"\{0,1\}\([^"]*\)"\{0,1\}$/\1/p' >"$out.etag"
    rm -f "$headers"
    [[ -s "$out" && -s "$out.etag" ]] || die "live policy or its ETag is empty: $out"
    echo "$out"
}

# post FILE ETAG → the new live policy, refused by Tailscale if the ETag is stale.
post() {
    curl -sfS -H "Authorization: Bearer $TOK" -H "Content-Type: application/hujson" \
        -H "If-Match: \"$2\"" --data-binary "@$1" -o "$state/last-post.json" "$api" ||
    die "Tailscale refused $1 (see $state/last-post.json)"
}

validate() {
    local result
    result="$(grep -v '^[[:space:]]*//' "$policy" |
    curl -sfS -H "Authorization: Bearer $TOK" -H "Content-Type: application/hujson" \
      --data-binary @- "$api/validate")" || die "validate request failed"
    # An empty object (or no message/data) means the policy parsed and every test passed.
    if jq -e '(.message // "") != "" or ((.data // []) | length) > 0' <<<"$result" >/dev/null; then
        jq . <<<"$result" >&2
        die "Tailscale rejected the policy or a test failed"
    fi
    echo "validate: OK (the policy parses and its tests pass on Tailscale)"
}

case "${1:-}" in
    fetch | diff | validate | rollback | apply)
        [[ "$1" != apply || "${2:-}" == "--yes" ]] || die "apply changes the whole tailnet: run it as 'apply --yes'"
        TOK="$(token)"
        ;;
esac

case "${1:-}" in
    fetch) fetch ;;
    diff)
        live="$(fetch)"
        diff -u --label live "$live" --label policy.hujson "$policy" || true
        ;;
    validate) validate ;;
    rollback)
        [[ -f "${2:-}" ]] || die "rollback needs a saved policy file"
        current="$(fetch)"
        post "$2" "$(cat "$current.etag")"
        echo "rolled back to $2 (the policy it replaced is saved as $current)"
        ;;
    apply)
        [[ "${2:-}" == "--yes" ]] || die "apply changes the whole tailnet: run it as 'apply --yes'"
        bash "$here/render.sh" --check
        backup="$(fetch)"
        echo "rollback saved: $backup"
        validate
        echo "lockout check, before:"
        bash "$here/lockout-check.sh" || die "the fleet fails the lockout check BEFORE any change; fix that first"
        post "$policy" "$(cat "$backup.etag")"
        echo "applied $policy"
        echo "lockout check, after:"
        if bash "$here/lockout-check.sh"; then
            echo "apply: OK. Rollback, if needed later: bash tailscale/apply.sh rollback $backup"
        else
            echo "apply: the lockout check FAILED after the apply; rolling back to $backup" >&2
            now="$(fetch)"
            post "$backup" "$(cat "$now.etag")"
            bash "$here/lockout-check.sh" || die "still failing after the rollback: use the admin console (docs/runbooks/tailnet-policy.md)"
            die "rolled back; the previous policy is live again"
        fi
        ;;
    *)
        sed -n '2,9p' "$0" >&2
        exit 2
        ;;
esac
