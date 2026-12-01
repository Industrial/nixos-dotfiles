#!/usr/bin/env bash
# Lockout check for the tailnet policy (#352): does the fleet still do what it needs to?
#
#   bash tailscale/lockout-check.sh           every online member
#   bash tailscale/lockout-check.sh mimir     one source host only
#
# Run as the operator (tom) on a fleet host, no root. tailscale/apply.sh runs it before an
# apply (it must pass, or the apply never starts) and after (a failure rolls back). From
# each online member, over the tailnet addresses in tailscale/policy.hujson:
#   - ssh to every other online member, IPv4 and IPv6 (fresh login, BatchMode)
#   - vdeploy's path: ssh to the host and the wake FIFO is there (it is never written)
#   - vpush's path: the cache's nix-daemon over ssh (`nix store info --store ssh-ng://…`)
#   - vcache: /nix-cache-info from the cache
#   - NFS: the client's mount of the server answers
#   - Prometheus: node_exporter on every member, from the monitoring hosts
#   - dashboards, the RustDesk relay and the tearsheet port, from operator hosts
# Prints one PASS/FAIL/SKIP line per probe and exits 1 on any FAIL.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
policy="$(grep -v '^[[:space:]]*//' "$here/policy.hujson")"
only="${1:-}"

ip() { jq -r --arg h "$1" '.hosts[$h]' <<<"$policy"; }
mapfile -t members < <(jq -r '.hosts | keys[] | select(endswith("-v6") | not)' <<<"$policy")

# Online per the local tailscaled (no root needed for status).
self="$(hostname)"
online=()
for h in "${members[@]}"; do
    if [[ "$h" == "$self" ]] || tailscale status --json | jq -e --arg ip "$(ip "$h")" \
        '[.Peer[] | select(.Online and (.TailscaleIPs | index($ip)))] | length > 0' >/dev/null; then
        online+=("$h")
    else
        echo "SKIP $h: offline on the tailnet"
    fi
done

fleet_nix="$here/../common/fleet.nix"
role_hosts() { nix-instantiate --eval --json -E "(import $fleet_nix).withRole \"$1\"" | jq -r '.[]'; }
mapfile -t monitoring < <(role_hosts monitoring)
mapfile -t tablets < <(role_hosts tablet)
mapfile -t nfs_clients < <(nix-instantiate --eval --json -E "(import $fleet_nix).nfsClients" | jq -r '.[]')
cache="$(nix-instantiate --eval --json -E "(builtins.head (import $fleet_nix).binaryCaches).name" | jq -r .)"
relay="$(role_hosts remote-desktop-relay | head -n1)"
server="$(role_hosts server | head -n1)"

has() {
    local x="$1"
    shift
    for y in "$@"; do [[ "$x" == "$y" ]] && return 0; done
    return 1
}

# The probes one source host runs, as a script for `bash -s` there.
# The single quotes below are deliberate: those lines run on the remote host.
# shellcheck disable=SC2016
probes_for() {
    local src="$1" t
    echo 'set -u; fails=0'
    echo 'ok() { if eval "$2" </dev/null >/dev/null 2>&1; then echo "PASS $(hostname) $1"; else echo "FAIL $(hostname) $1"; fails=1; fi; }'
    echo 'tcp() { timeout 6 bash -c "exec 3<>/dev/tcp/$1/$2"; }'
    echo 'S="ssh -o BatchMode=yes -o ConnectTimeout=8 -o ControlPath=none"'
    for t in "${online[@]}"; do
        [[ "$t" == "$src" ]] && continue
        has "$src" "${tablets[@]}" && ! has "$t" "$cache" && continue
        echo "ok 'ssh -> $t' '\$S -o HostKeyAlias=$t tom@$(ip "$t") true'"
        echo "ok 'ssh -> $t-v6' 'tcp $(ip "$t-v6") 22'"
        echo "ok 'vdeploy wake path on $t' '\$S -o HostKeyAlias=$t tom@$(ip "$t") test -p /run/vdeploy/wake'"
    done
    if [[ "$src" != "$cache" ]] && has "$cache" "${online[@]}"; then
        echo "ok 'vpush path (ssh-ng) -> $cache' 'NIX_SSHOPTS=\"-o BatchMode=yes -o HostKeyAlias=$cache\" timeout 30 nix store info --store ssh-ng://tom@$(ip "$cache")'"
    fi
    if has "$cache" "${online[@]}"; then
        echo "ok 'vcache -> $cache' 'curl -sf --max-time 8 http://$(ip "$cache"):5100/nix-cache-info'"
    fi
    if has "$src" "${nfs_clients[@]}"; then
        echo "ok 'NFS mount of $server answers' 'timeout 10 stat -f /mnt/$server'"
    fi
    if has "$src" "${monitoring[@]}"; then
        for t in "${online[@]}"; do
            echo "ok 'scrape node_exporter on $t' 'curl -sf --max-time 8 -o /dev/null http://$(ip "$t"):9002/metrics'"
        done
    fi
    if ! has "$src" "${tablets[@]}"; then
        for t in "${monitoring[@]}"; do
            has "$t" "${online[@]}" || continue
            echo "ok 'grafana on $t' 'curl -sf --max-time 8 -o /dev/null http://$(ip "$t"):3000/api/health'"
            echo "ok 'prometheus on $t' 'curl -sf --max-time 8 -o /dev/null http://$(ip "$t"):9001/-/ready'"
            echo "ok 'homepage on $t' 'tcp $(ip "$t") 8083'"
        done
        echo "ok 'tearsheets on $server' 'tcp $(ip "$server") 8990'"
    fi
    echo "ok 'rustdesk relay on $relay' 'tcp $(ip "$relay") 21116 && tcp $(ip "$relay") 21117'"
    echo 'exit $fails'
}

status=0
for src in "${online[@]}"; do
    [[ -n "$only" && "$src" != "$only" ]] && continue
    if [[ "$src" == "$self" ]]; then
        probes_for "$src" | bash -s || status=1
    else
        # A fresh login (no ControlMaster): a broken ssh must show, not hide behind a socket.
        probes_for "$src" | ssh -o BatchMode=yes -o ConnectTimeout=8 -o ControlPath=none -o HostKeyAlias="$src" "tom@$(ip "$src")" bash -s || {
            echo "FAIL $self: ssh -> $src (or a probe there)"
            status=1
        }
    fi
done
exit "$status"
