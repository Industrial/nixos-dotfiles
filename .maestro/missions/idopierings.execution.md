# Execution overlay: idopierings

Mission `pln-mxujbdok-j6k2cu` · spec `.maestro/specs/idopierings.md` · plan `.maestro/missions/idopierings.plan.md`

| Wave | Tasks (slug → tsk) | Parallel? | Blocked by |
|------|--------------------|-----------|------------|
| 0 | leaf-data-model → tsk-mxujbhtw-r814c9 · leaf-addon-scaffold → tsk-mxujbhtw-xp24k9 · leaf-spell-fixture → tsk-mxujbhtw-62c4n6 | yes (3 subagents) | — |
| 1 | leaf-data-sets → tsk-mxujbhtw-7zksb1 · leaf-class-rings-a → tsk-mxujbhtw-jnrkoj · leaf-class-rings-b → tsk-mxujbhtw-222eus | yes (3 subagents) | data-sets: data-model · class-rings-*: addon-scaffold + spell-fixture |
| 2 | leaf-consumables → tsk-mxujbhtw-5tslvb · leaf-generic-rings → tsk-mxujbhtw-whaaxh | yes (2 subagents) | consumables: data-sets + addon-scaffold · generic-rings: class-rings-a + class-rings-b |
| 3 | leaf-live-verify → tsk-mxujbhtw-rlenqs | no (human checkpoint) | waves 0–2 |

Rules: claim with `--skip-worktree`; each leaf is one PR from its own git worktree under `.tmp/`
(dotfiles worktree + PR + auto-merge workflow); never claim wave N+1 before wave N is shipped.
Commit with `git commit --only <paths>` (prek stashes tree-wide). Run `bin/with-devenv` only from the
main checkout.

Deviations:
- 2026-12-19 `maestro plan check` on the `.plan.md` fails with a whole-file YAML multi-document error.
  It is pre-existing and orthogonal: the untouched `software-scouting.plan.md` fails identically.
  The machine-checkable input is `.maestro/missions/idopierings.plan-check.yaml`, the same pattern as
  software-scouting. It parses but needs a task contract, which exists only after claim, so the check
  runs at the wave-0 claim. Until then the plan was self-checked manually against the
  plan-hierarchically Quality Bar.
