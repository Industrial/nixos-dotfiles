# Fleet deploy principle

## Statement

Deploy NixOS hosts from a **single root flake**. **vdeploy** on each host deploys merged main, health-checked (ADR-0006); **comin** remains only on huginn. `origin/main` is the only source either one activates from. deploy-rs, the earlier push activator, is retired (#256).

## Invariants

1. **One flake, many hosts** — `nixosConfigurations.{drakkar,huginn,mimir,muninn}` at repo root; per-host Disko/hardware stays under `hosts/<name>/`.
2. **One activator per host, one source** — vdeploy (or comin on huginn) activates `origin/main` only. No Colmena hive, no push activator.
3. **Push before deploy** — comin reverts any activation not reachable from `origin/main`. Unpushed experiments go to the `testing-<hostname>` branch, which comin applies with `test` (never written to the bootloader). See ADR-0002.
4. **Operator SSH** — Fleet control uses operator keys + `bin/fleet`; Hermes is not the access plane.
5. **Rollback** — vdeploy rolls back a switch that fails vhealth. The runtime rollback by the operator is `fleet rollback <host>` (vswitch on the host, no vdeploy needed), which marks the generation it left bad so vdeploy waits for a newer commit.

## When to revisit

- Weekly need for Colmena tags or `deployment.keys` per host
- sops-nix / shared secrets platform (separate mission)
