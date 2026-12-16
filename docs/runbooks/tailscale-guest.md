# A guest tailnet beside the home one (tailscale-guest)

drakkar is in the home tailnet through `tailscaled` (`features/security/tailscale`), and
the fleet runs over it. `features/security/tailscale-guest` adds a second tailscaled for
one outside organisation's tailnet, in userspace mode: no interface, no routes, no DNS
change. Only what is sent through it on purpose reaches the guest tailnet, and nothing
from the guest tailnet reaches drakkar. The feature's header says why and how; this page
is the operator's part.

| Command | What it is |
|---|---|
| `tailscale-guest …` | The tailscale CLI on the guest daemon. `tailscale` (and `vtailnet`) stay the home daemon's. |
| `tailscale-guest-nc %h %p` | The ssh ProxyCommand. Asserts the daemon's state, then connects. |
| `tailscale-guest-enforce` | Asserts the state (shields up, nothing accepted or advertised, the policy loaded). Exit 0 means it holds. |

Only the operator account (and root) can use them: the socket's directory is closed to
everyone else. None of it needs sudo.

## First login (needs a human, once)

After the deploy that enables the feature:

```sh
systemctl is-active tailscale-guest      # active: the daemon started and its state was asserted
tailscale-guest up --shields-up --accept-dns=false   # prints a URL; open it and sign in to THEIR tailnet
tailscale-guest-enforce && echo ok       # the checks below in one command
```

There is no auth key, by design: nothing that can join their tailnet is stored in the
repo or the Nix store. If their admin has to approve the device, do that in their console
and wait for `tailscale-guest status` to list their machines.

Give `up` those two flags every time. Once the daemon has spoken to Tailscale's control
plane (an `up` that printed a URL is enough), a bare `tailscale-guest up` stops with
"changing settings via 'tailscale up' requires mentioning all non-default flags", because
the enforced settings are not `up`'s defaults; seen on drakkar on 2026-12-16. The command
it suggests is the one above. A bare `up` on a fresh daemon is still safe here. On an ordinary node the first `up` replaces
every preference with its flags' defaults (shields down, their DNS accepted); this daemon
runs under a system policy that puts incoming connections, their DNS, their subnet routes
and being an exit node out of reach of `up` and `set`. `tailscale-guest-enforce` then sets
the rest (no Tailscale SSH server, no exit node, no web client, the operator).

## Checks after login

```sh
tailscale-guest status                                   # their machines, this node's guest address
tailscale-guest debug prefs | jq '{ShieldsUp, RunSSH, CorpDNS, RouteAll, OperatorUser}'
#   ShieldsUp true, RunSSH false, CorpDNS false, RouteAll false, OperatorUser "<you>"
tailscale-guest syspolicy list                           # AllowIncomingConnections never, and three more
tailscale-guest set --shields-up=false; tailscale-guest debug prefs | jq .ShieldsUp
#   still true: the policy holds
tailscale status && vtailnet check                       # the home tailnet, unchanged
ip -br link | grep -c tailscale                          # 1: tailscale0, the home one
```

Then one ssh through it. Add the Host block yourself (agents may not write `~/.ssh`):

```
Host *.their-tailnet.ts.net
  ProxyCommand tailscale-guest-nc %h %p
```

```sh
ssh host.their-tailnet.ts.net
```

`tailscale-guest-nc` resolves their MagicDNS names and tailnet addresses inside the guest
daemon; the host's own resolver and routes are not involved. For a system-wide block
instead, set `features.security.tailscale-guest.sshHosts = ["*.their-tailnet.ts.net"];`
in `hosts/drakkar/configuration.nix`.

## What keeps inbound closed

A userspace tailscaled forwards connections to its tailnet address to the same port on
the host's `127.0.0.1`, where drakkar's loopback-only services listen. Three things stand
in the way, each enough alone (`nix build .#checks.x86_64-linux.tailscale-guest-vm` takes
them away one at a time, and shows the forwarding with none):

1. the unit's `IPAddressDeny`: the kernel drops the daemon's loopback traffic;
2. the system policy (`--syspolicy-file`): shields-up cannot be lowered;
3. `tailscale-guest-enforce`: at every start (the daemon is stopped if it fails), every
   five minutes, and before every `tailscale-guest-nc` connection.

Their file sharing (the peer API) is not covered by shields-up: a device of the same
account in their tailnet may still offer this node a file. Nothing here accepts one.

## When something is off

- `tailscale-guest-enforce` fails: it prints which part. "The system policy is not
  loaded" after a Tailscale update means the new tailscaled rejected a policy key; the
  daemon will not stay up (ExecStartPost), and `journalctl -u tailscale-guest` has the
  line. Fix the key in the feature; do not remove the check.
- `ssh` hangs at connect: `tailscale-guest status` (logged out? key expired? run
  `tailscale-guest up --shields-up --accept-dns=false` again), then `tailscale-guest ping <host>`.
- "permission denied" on the socket: you are not the operator account
  (`features.security.tailscale-guest.operator`, by default the host's user).
- `vposture_unlisted_sockets` names a socket of the `tailscale-guest` user: its WireGuard
  port (UDP 41642), its peer API (TCP, 32768 and up, bound to `lo`) and its momentary
  probe sockets (UDP, 32768 to 60999) are in drakkar's exposure allowlist in `common/fleet.nix`; anything else of that user is a finding.

## Leaving their tailnet, and rollback

```sh
tailscale-guest logout        # the node key is given up; the daemon keeps running, logged out
```

To remove the feature: `features.security.tailscale-guest.enable = lib.mkForce false;`
(or delete the line) and deploy. The units and the commands go. What stays on disk is
`/var/lib/tailscale-guest` (the node key and preferences) and the `tailscale-guest`
account; delete the directory as root to forget the node, and have their admin remove
the device. Your `~/.ssh/config` block is yours to remove.
