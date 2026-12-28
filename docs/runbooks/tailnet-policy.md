# Tailnet policy (#352)

The Tailscale policy for the fleet lives in this repo. The host firewalls trust
`tailscale0` (`features/security/tailscale`), so this policy is the only control between
fleet nodes.

| File | What it is |
|---|---|
| `tailscale/policy.nix` | The policy, generated from `common/fleet.nix` (roles, tailnet addresses). Edit this file. |
| `tailscale/policy.hujson` | The rendered policy, the file Tailscale reads. It is generated, so don't edit it by hand. |
| `tailscale/flows.nix` | Flows measured on the hosts. The policy must keep every one of them. |
| `tailscale/evaluate.nix` | Offline evaluator: runs the policy's `tests` in CI without a credential. |
| `tailscale/rollback.hujson` | The allow-all policy. It matches what was measured live on 2026-12-01. |
| `tailscale/facts.nix` | The fleet facts the lockout check needs (cache, monitoring hosts, tablets, NFS clients, relay, server), from `common/fleet.nix`. |
| `vtailnet` ([Industrial/id_vtailnet](https://github.com/Industrial/id_vtailnet), #657) | fetch / diff / validate / check / apply / rollback. `check` probes ssh, vdeploy, vpush, vcache, NFS, scrapes, dashboards and the relay from every online host. Installed on drakkar by `features/fleet/vtailnet.nix`, with the deployed revision's policy and facts. |

## Changing the policy

1. Edit `tailscale/policy.nix`, or `common/fleet.nix` if a host fact changed. If you
   measured a new flow, add it to `tailscale/flows.nix` first.
2. Run `bin/with-devenv bash tailscale/render.sh` to rewrite `policy.hujson`.
3. Run `bin/with-devenv assay run tailscale` to run the suites. They check:
   - the HuJSON is exactly what `render.sh` produces;
   - the policy's own `tests` pass;
   - every measured flow is allowed over IPv4 and IPv6;
   - `tag:agent` reaches nothing;
   - a tablet reaches no ssh or admin port on mimir;
   - the ports match the modules that open them.
4. Open a PR. Merging it does **not** apply the policy (see "Applying").

## Applying

This needs a credential that can write the policy file: an OAuth client with the
`policy_file` scope, or an API key. Create it in the admin console under Settings, then
OAuth clients. Don't pass it on the command line. Export it in the shell that runs
`vtailnet`:

```sh
export TS_OAUTH_ID=… TS_OAUTH_SECRET=…    # or TS_API_KEY=…
vtailnet check          # the lockout check alone, no credential needed
vtailnet diff           # dry run: live policy vs the file
vtailnet validate       # Tailscale parses it and runs its tests
vtailnet apply --yes
```

The installed `vtailnet` applies the policy of the revision drakkar runs, which CI has
checked against `render.sh` (`tailscale/policy.assay.nix`). To apply from a checkout
instead, pass `--policy tailscale/policy.hujson` (and run `render.sh --check` first).

Run `apply --yes` as tom on drakkar. It stops at the first step that fails:

1. Saves the live policy and its ETag as `~/.local/state/vtailnet/live-<time>.hujson`
   (directory 0700, files 0600). **If it can't save the live policy, it doesn't apply.**
2. Has Tailscale validate the file and run its tests.
3. Runs the lockout check. It must pass before anything changes.
4. Posts the file with `If-Match` on the saved ETag. If the policy was edited in the
   console in between, Tailscale refuses the post.
5. Waits `--settle` seconds (default 15) for the policy to reach the nodes, then runs
   the lockout check again. If it fails, it posts the saved policy back straight away
   (retried every 5 s, up to 12 times), waits again and runs the check once more.

The rollback goes through the Tailscale API over the internet, not over the tailnet. A
policy that cuts ssh between the hosts therefore doesn't cut the rollback path.

## Rolling back

- From the tool: `vtailnet rollback ~/.local/state/vtailnet/live-<time>.hujson`, using
  the copy saved by the apply (it saves the policy it replaces first). Or roll back to
  `tailscale/rollback.hujson`, which allows everything and can't lock anyone out.
- From the admin console, under Access controls, then the JSON editor: paste
  `tailscale/rollback.hujson`. This works from any browser, with no host and no tailnet
  involved.
- In the repo: revert the commit and render again. The next apply puts the previous file
  back.

## Emergency console edits

An emergency edit in the admin console **must be followed by a PR** that puts the same
change into `tailscale/policy.nix`, or reverts it. Until that PR lands, the console and
the repo disagree, and the next `apply` would overwrite the console edit. Run
`vtailnet diff` before every apply to see what the console has that the repo doesn't.
(Drift detection, a scheduled diff that opens an issue, is a follow-up.)

## Model and caveats

- Rules name hosts by their tailnet addresses (the `hosts` aliases, IPv4 and IPv6), not
  by tag. No node was tagged on 2026-12-01, and a rule written by tag would match
  nothing until the nodes are tagged. Addresses stay the same when a node is tagged, so
  the rules keep working afterwards.
- `tagOwners` defines `tag:agent`, `tag:desktop`, `tag:laptop`, `tag:server` and
  `tag:tablet`. No rule names a tag, so a tagged agent microVM (#353) reaches nothing.
- Devices outside `common/fleet.nix`, such as a phone, get no access until the policy
  names them. On 2026-12-01 the tailnet had only the four fleet hosts.
- huginn was offline when the flows were measured. Its rules come from the tree, and it
  gets no ssh or dashboards on mimir or muninn (AC 2).
- `vtailnet check` reaches hosts by tailnet IP and checks each host key against its
  name (`HostKeyAlias`). A host that has never connected to another host by name fails
  its ssh probe until `ssh <name> true` has run once. It logs in to each other online
  host once (a fresh login, no ControlMaster), runs that host's probes there, and runs
  the hosts at once; a host it cannot log in to fails all its probes.

## The bash scripts (retired)

`tailscale/apply.sh` and `tailscale/lockout-check.sh` (#352) were replaced by
`vtailnet` (#657), which runs the same probes in the same order and was compared against
them line for line on the live fleet. The one way back is `git revert` of the commit that
retired them; it puts both scripts back unchanged.
