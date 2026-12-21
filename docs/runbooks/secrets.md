# Secrets (sops-nix)

The decision and its known hole are in ADR-0012 (`docs/adr/0012-secrets-sops-nix.md`). In short:

- secrets live encrypted in `secrets/`, as sops JSON;
- each host decrypts its own `secrets/hosts/<host>.json` at activation with its ed25519 ssh host key;
- the operator decrypts everything with `~/.ssh/id_ed25519`.

No age key exists anywhere. huginn holds no secrets.

| File | Who can decrypt it |
|------|--------------------|
| `secrets/hosts/<host>.json` | the operator keys of the sops hosts, and `<host>` |
| `secrets/shared.json` | the operator keys, and every sops host |
| `secrets/operator.json` | the operator keys only; never deployed to a host |

`sops` and `ssh-to-age` come with the devenv. Run them as `bin/with-devenv sops …`.

## Rules

- **Never commit plaintext.**
  - `secrets/sops-config.assay.nix` fails on any value that is not an `ENC[...]` blob.
  - CI's gitleaks job scans every push.
- **Never hand-edit `.sops.yaml`.** It is generated from `common/fleet.nix` by
  `secrets/sops-config.nix`, and the assay suite fails when the two differ.
- **Agent sessions can read the operator key** (ADR-0012, until #353). Do not put a secret in
  `secrets/` that you would not hand to an agent session on an operator machine.

## Read or edit a secret

```bash
bin/with-devenv sops secrets/hosts/muninn.json                       # opens $EDITOR, re-encrypts on save
bin/with-devenv sops decrypt --extract '["canary"]' secrets/hosts/muninn.json   # prints one value
```

To add a value without it ever touching the disk, set it from a pipe:

```bash
openssl rand -hex 32 | bin/with-devenv bash -c 'jq -R . | sops set --value-stdin secrets/hosts/muninn.json "[\"name\"]"'
```

`--value-stdin` reads a JSON value, so `jq -R .` quotes the line as a JSON string (`jq -Rs .`
for a value of several lines, such as a PEM key).

## Secrets for GitHub repositories (`secrets/operator.json`)

Values the operator hands to *other systems*, such as GitHub Actions secrets, live in
`secrets/operator.json`. No host can decrypt it (`secrets/sops-config.assay.nix` checks the rule),
and no feature may use it as a `sopsFile`.

| Key | What | Used by |
|-----|------|---------|
| `crates-io-token` | crates.io API token, scopes **`publish-new` only**, crate pattern **`id_v*`** | the first publish of each `id_v*` crate (#875) |

Why the narrow token: agent sessions can read the operator key (see Rules), so anything here can
leak to an agent. Each `id_v*` crate publishes its updates through crates.io **Trusted Publishing**
(GitHub OIDC, no stored secret), so a token is only needed for a crate's very first upload. A
`publish-new` token limited to `id_v*` can do nothing more than claim unused `id_v*` names. Never put
a token that can update existing crates (id_effect's or voltaic's) here.

Create the file with its first value, read from a hidden prompt, so it never touches the disk
(nushell):

```nu
cd ~/.dotfiles
{crates-io-token: (input -s "crates.io token: ")} | to json | bin/with-devenv sops encrypt --filename-override secrets/operator.json --input-type json --output-type json /dev/stdin | save secrets/operator.json
```

Add or replace a value later with `sops set --value-stdin`, as in [Read or edit a secret](#read-or-edit-a-secret).

Hand a value to a repository; it goes straight from sops into `gh secret set`:

```nu
cd ~/.dotfiles
bin/with-devenv bin/secret-to-github crates-io-token CARGO_REGISTRY_TOKEN Industrial/id_voomkiller
```

After the crate's first release, turn on Trusted Publishing for it on crates.io and delete the
repository secret (`gh secret delete CARGO_REGISTRY_TOKEN --repo …`).

Agents do not run `bin/secret-to-github`. It decrypts a credential, and the operator runs it.

## The operator's password (#341)

The operator's login password hash is `operator-password-hash`. Only the owner sets it, on an
operator machine, so no agent session ever sees the password:

```bash
bin/set-operator-password                 # secrets/shared.json, every sops host
bin/set-operator-password --host muninn   # secrets/hosts/muninn.json, overrides shared on muninn
```

It asks for the password twice without echo (at least 15 characters), hashes it with yescrypt,
and writes the hash with `sops set --value-stdin`. Neither the password nor the hash touches the
disk in plaintext or appears on a command line. It prints only the files it changed. Commit
them and open a PR as usual.

## Use a secret on a host

Declare the secret in the host's configuration, or in the feature that consumes it:

```nix
sops.secrets.my-token = {
  owner = "my-service";   # the consuming service's user
  mode = "0400";
  restartUnits = ["my-service.service"];   # only if the service must pick up a new value
};
```

- The secret appears at `/run/secrets/my-token`, a link into `/run/secrets.d/<generation>/` on a tmpfs. It never appears in the store.
- `config.sops.secrets.my-token.path` is the path to hand to the service.
- Add the name to `sopsSecretsArePinned` in `hosts/fleet.assay.nix`.

Verify on the host without root:

```bash
stat -L -c '%U %a' /run/secrets/my-token    # owner and mode; /run/secrets.d is traversable
realpath /run/secrets/my-token              # /run/secrets.d/<n>/my-token, never /nix/store
systemctl --failed                          # and, on drakkar, systemctl is-active sops-install-secrets
```

Reading the value as the service's user needs that user; the VM tests do it as root
(`runuser`), and a real host's check is the consuming service working.

The canary (`features.security.sops.canary.enable`) is the operator's own secret, so the
operator can check the value without printing it: compare
`sha256sum < /run/secrets/canary` with
`sops decrypt --extract '["canary"]' secrets/hosts/<host>.json | sha256sum`.

## Add a host

1. Read its ed25519 host key **on the host**:
   ```bash
   cat /etc/ssh/ssh_host_ed25519_key.pub
   ```
   Check it against `ssh-keyscan -t ed25519 <host>` and the `known_hosts` entry you already trust.
2. In `common/fleet.nix`, set the host's `hostKey` (type and key, no comment) and its
   `ageRecipient`:
   ```bash
   echo '<hostKey>' | bin/with-devenv ssh-to-age
   ```
3. Regenerate `.sops.yaml`:
   ```bash
   nix eval --json --file secrets/sops-config.nix | jq . > .sops.yaml
   ```
4. Create the host's file. The value goes straight from `openssl` into `sops`:
   ```bash
   printf '{"canary":"%s"}' "$(openssl rand -hex 32)" \
     | bin/with-devenv sops encrypt --filename-override secrets/hosts/<host>.json \
         --input-type json --output-type json /dev/stdin > secrets/hosts/<host>.json
   ```
5. Re-key the shared file for the new host:
   ```bash
   bin/with-devenv sops updatekeys -y secrets/shared.json
   ```
6. Run the gates:
   - `assay run secrets`
   - `nix build .#checks.x86_64-linux.sops-recipients`

## Rotate a host key, or recover after losing one

A reinstalled host, a new disk, or a rotated or lost `/etc/ssh/ssh_host_ed25519_key` all mean
that the host can no longer decrypt its file. Its next activation fails, and vdeploy rolls it back.

1. Get the new public key on the host, as in "Add a host", step 1.
2. Update `hostKey` and `ageRecipient` in `common/fleet.nix`, then regenerate `.sops.yaml`.
3. Re-key that host's file and the shared file. This works with the operator key, which still
   decrypts both:
   ```bash
   bin/with-devenv sops updatekeys -y secrets/hosts/<host>.json secrets/shared.json
   ```
4. If the old private key may have leaked (not merely been lost), **change the secret values
   too**. Whoever holds the old key can read the old commits in git history.
5. Merge. The host decrypts again at the next activation.

## Rotate the operator key

1. Generate the new key and enrol it as the host's `operatorKey` in `common/fleet.nix` (the
   same field `features/fleet/operator-ssh.nix` uses).
2. Regenerate `.sops.yaml`.
3. Run `sops updatekeys -y` on every file under `secrets/`, while the old key still exists.
4. If the old key may have leaked, change every secret value. git history still opens with the
   old key.

## Rotate a secret

Edit the value with `sops <file>` and merge. Consumers with `restartUnits` restart; the
others read the new file at their next start. Old values stay readable in git history to
every past recipient, which is why a leak means a new value rather than a re-encryption.

## Fresh install

At a host's first boot the ed25519 host key does not exist yet when secrets are installed:
sshd generates it later in that boot. So:

1. Install and boot once. The secrets are missing on this boot:
   - on the perl path (muninn, mimir), the `setupSecrets` activation step errors;
   - on the systemd path (drakkar), `sops-install-secrets.service` fails.
2. Re-key for the new host key ("Rotate a host key", above), unless the key was restored from a
   backup.
3. Reboot, or let the next deploy switch the host. From then on the secrets are installed at
   every activation.

The operator's password (#341, ADR-0013) cannot decrypt on that first boot either. The account
is then created with no password: locked (`!`) on the perl path, with no shadow entry under
userborn. Root is locked by declaration, so the console is closed, and the way in is the
operator's ssh key and `NOPASSWD` sudo. So on a fresh install, either:

- set the password at install time, before the first reboot:
  `nixos-enter --root /mnt -c 'passwd tom'` (as `hosts/huginn/INSTALL.md` does); or
- generate the ed25519 host key into `/mnt/etc/ssh/` before `nixos-install`, enrol it
  ("Add a host"), and re-key `secrets/shared.json`, so the secret decrypts at the first boot.

## Turn on the operator's password for a host

Once `operator-password-hash` exists (`bin/set-operator-password`, above), one PR per host,
muninn first, then drakkar, then mimir:

```nix
features.security.sops.operatorPassword.enable = true;   # hosts/<host>/configuration.nix
```

Evaluation refuses it while the secret is missing. Add `operator-password-hash` to the host's
`sopsSecretsArePinned` entry and flip its `operatorPasswordFromSops` entry in
`hosts/fleet.assay.nix`.

- **perl hosts (muninn, mimir):** the hash applies when the account is created. An installed host
  keeps its current password, so nothing changes at the switch.
- **drakkar (userborn):** the sops hash **replaces** the current one at the switch and at every
  activation after it, and a `passwd` there is undone by the next activation. Put the password
  you want on drakkar into the secret.

Verify without root: `stat -L -c '%U %a' /run/secrets-for-users/operator-password-hash` is
`root 400`, `systemctl --failed` is empty, and a console or lock-screen login works with the
expected password. Rollback: set the option back to false. The `/etc/shadow` entry is kept.

## Removing a secret

Switching to a configuration that no longer declares any secret does **not** delete
`/run/secrets`. sops-nix runs only when there is at least one secret to install, so the last
generation's files stay on the tmpfs until the next reboot. Removing one of several secrets does
remove it, because a new generation is installed without it. To get rid of a removed last secret
right away, reboot.

## Verification

- `checks.x86_64-linux.sops-vm-perl` runs muninn's configuration and
  `checks.x86_64-linux.sops-vm-userborn` runs drakkar's, both with the `/etc` overlay. Each covers:
  - a fresh-install first boot;
  - the host key planted as state, then a cold boot that decrypts the canary;
  - owner and mode checked, the operator reads the value and another user is refused;
  - a live switch out and back in.
- `checks.x86_64-linux.operator-password-vm-perl` and `-userborn` do the same for the
  operator's password: an enrolled fresh install, a live switch out and in on an installed
  host, and a host key that no longer decrypts (ADR-0013 has the results).
- CI does not build VM tests. Build them by hand, one at a time.
