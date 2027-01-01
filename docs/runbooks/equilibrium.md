# equilibrium on drakkar

[equilibrium](https://github.com/Industrial/equilibrium) keeps a network of repositories on
each other's latest releases. Every 30 minutes it reads the repositories it is given, works
out from their manifests (Cargo, Nix flakes, npm/bun, uv) which depends on which, and moves
each dependee to its dependencies' newest release: a tracking issue and a pull request per
update, an LLM agent session (Claude Code) on a pull request whose CI is red, and a release
of each repository after its own merged work.

It runs on drakkar (`features.nix.equilibrium`, `hosts/drakkar/configuration.nix`) over
Industrial/id_effect, Industrial/voltaic, Industrial/id_vassay and Industrial/equilibrium (the
last with `voltaic-driver` and `voltaic-diag` ignored: Voltaic 2.0.0 is not pursued).

## The units

| Unit | Runs as | Does |
|------|---------|------|
| `equilibrium-token` | `equilibrium-token` (group `equilibrium`) | `vci-token --wide` (Industrial/id_vci): reads the vbump GitHub App's private key through systemd `LoadCredential`, finds the app's installation through Industrial/equilibrium, and every 30 minutes mints an installation token for **every repository the app is installed on**, with the app's own permissions. Writes `/run/equilibrium-token/token` (0440, `equilibrium-token:equilibrium`). |
| `equilibrium` | the operator (`settings.username`) | `equilibrium watch --config <generated equilibrium.toml>`. The TOML's `[github] token_file` is the token above, re-read at every gh and git call; the unit joins group `equilibrium` to read it. The agent (`claude -p`) uses the operator's Claude Code login, because the unit has the operator's HOME and PATH, but not the operator's settings: it runs with its own (no user/project hooks, plugins or MCP servers; edits and Bash allowed; commit, push and gh writes denied; the module's `agentSettings`). Cache: `/var/cache/equilibrium` (deleting it loses nothing). |

The key never reaches the operator: it is root-only on disk (sops, `/run/secrets/vbump-app-key`)
and only `equilibrium-token` gets a copy, in its credentials directory. The operator's
interactive shell is not in group `equilibrium`, so it cannot read the token either.

**No key, no service.** While `vbump-app-key` is missing from
`secrets/hosts/drakkar.json`, neither unit is defined, and the evaluation warns:
`features.nix.equilibrium is on but has no GitHub App key …`. This is the state on merge.

## The operator's one-time steps

An agent does none of these.

1. **The vbump GitHub App's permissions and installation.** GitHub → Settings → Developer
   settings → GitHub Apps → `vbump-nixos-dotfiles` (App ID 5886494) → **Permissions & events**,
   Repository permissions:
   - Contents, Pull requests, Issues: **Read and write**;
   - Checks, Actions, Metadata: **Read-only**.

   Save, then accept the new permissions on the installation (GitHub asks the account owner
   to approve a permission change). Then **Install App** → Industrial → **All repositories**
   (or **Only select repositories** with every repository equilibrium manages, plus
   Industrial/equilibrium, through which the installation is found). The token is
   installation-wide, so whatever the app is installed on, equilibrium can write to.

   The same app also serves vbump and vci (docs/runbooks/updates.md §6–7); widening its
   installation widens what *their* tokens could reach only where they ask for it: both
   narrow theirs to Industrial/nixos-dotfiles.

2. **A private key into drakkar's secrets.** On the app's page, **Private keys** →
   **Generate a private key** (a third key, revocable on its own). Then, on an operator
   machine, in the repository:

   ```bash
   bin/with-devenv bash -c 'set -o pipefail; jq -Rs . < "$1" \
     | sops set --value-stdin secrets/hosts/drakkar.json "[\"vbump-app-key\"]"' \
     _ ~/Downloads/vbump-nixos-dotfiles.*.private-key.pem \
     && shred -u ~/Downloads/vbump-nixos-dotfiles.*.private-key.pem
   ```

   `sops set --value-stdin` reads a JSON value, so `jq -Rs .` turns the PEM into one JSON
   string first; a raw PEM is refused with `Value for --set is not valid JSON`.

   Commit `secrets/hosts/drakkar.json` in a PR (docs/runbooks/secrets.md). Only the key's
   name is plaintext; that is how the evaluation knows the key exists and turns the units on.

3. **Merge, and vdeploy applies it.** drakkar converges to origin/main
   (docs/runbooks/fleet-deploy.md): sops-nix decrypts the key to
   `/run/secrets/vbump-app-key` (root, 0400), and both units start.

4. **Claude Code logged in as the operator on drakkar.** `claude` in the operator's shell
   must already be logged in (`claude /status`); the agent sessions use that login.

5. **Health probe** (no root needed except the last line):

   ```bash
   systemctl status equilibrium equilibrium-token
   journalctl -u equilibrium -n 50 --no-pager     # a summary line per pass
   journalctl -u equilibrium-token -n 5 --no-pager # "wrote /run/equilibrium-token/token (installation …, expires …)"
   sudo test -s /run/equilibrium-token/token && echo token present
   ```

## Rotate, stop, roll back

- **Rotate the key:** generate a new key, replace the value with the `sops set` command
  above, merge; `equilibrium-token` restarts with it (sops `restartUnits`). Then delete the
  old key on the app's page.
- **Stop for now:** `sudo systemctl stop equilibrium` (the next deploy starts it again).
- **Roll back:** `features.nix.equilibrium.enable = lib.mkForce false;` in
  `hosts/drakkar/configuration.nix`. Open issues and pull requests stay on GitHub;
  `/var/cache/equilibrium` can be removed.
- **Revoke all access:** uninstall the app from the repositories, or delete the key.
