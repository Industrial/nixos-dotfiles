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
| `tailscale/apply.sh` | fetch / diff / validate / apply / rollback against the Tailscale API. |
| `tailscale/lockout-check.sh` | Probes ssh, vdeploy, vpush, vcache, NFS, scrapes, dashboards and the relay from every online host. |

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
OAuth clients. Don't pass it on the command line. Export it in the shell that runs the
script:

```sh
export TS_OAUTH_ID=… TS_OAUTH_SECRET=…    # or TS_API_KEY=…
bin/with-devenv bash tailscale/apply.sh diff       # dry run: live policy vs the file
bin/with-devenv bash tailscale/apply.sh validate   # Tailscale parses it and runs its tests
bin/with-devenv bash tailscale/apply.sh apply --yes
```

Run `apply --yes` as tom on drakkar. It stops at the first step that fails:

1. Checks that `policy.hujson` matches what `render.sh` produces.
2. Saves the live policy and its ETag as `.tmp/tailnet/live-<time>.hujson`. **If it can't
   save the live policy, it doesn't apply.**
3. Has Tailscale validate the file and run its tests.
4. Runs `lockout-check.sh`. It must pass before anything changes.
5. Posts the file with `If-Match` on the saved ETag. If the policy was edited in the
   console in between, Tailscale refuses the post.
6. Runs `lockout-check.sh` again. If it fails, the script posts the saved policy back
   straight away and runs the check once more.

The rollback goes through the Tailscale API over the internet, not over the tailnet. A
policy that cuts ssh between the hosts therefore doesn't cut the rollback path.

## Rolling back

- From the script: `bash tailscale/apply.sh rollback .tmp/tailnet/live-<time>.hujson`,
  using the copy saved by the apply. Or roll back to `tailscale/rollback.hujson`, which
  allows everything and can't lock anyone out.
- From the admin console, under Access controls, then the JSON editor: paste
  `tailscale/rollback.hujson`. This works from any browser, with no host and no tailnet
  involved.
- In the repo: revert the commit and render again. The next apply puts the previous file
  back.

## Emergency console edits

An emergency edit in the admin console **must be followed by a PR** that puts the same
change into `tailscale/policy.nix`, or reverts it. Until that PR lands, the console and
the repo disagree, and the next `apply` would overwrite the console edit. Run
`apply.sh diff` before every apply to see what the console has that the repo doesn't.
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
- `lockout-check.sh` reaches hosts by tailnet IP and checks each host key against its
  name (`HostKeyAlias`). A host that has never connected to another host by name fails
  its ssh probe until `ssh <name> true` has run once.
