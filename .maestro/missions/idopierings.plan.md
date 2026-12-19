---
name: idOPieRings — OPie ring pack for WoW Forever
overview: Coded OPie default rings for Forever — bag-tracking consumables, a utility ring per class, micro menu, travel/mount/pet tools — backed by corrected DBC-derived item sets.
maestro:
  mission_id: pln-mxujbdok-j6k2cu
  spec_path: .maestro/specs/idopierings.md
  execution_overlay: .maestro/missions/idopierings.execution.md
todos:
  - id: leaf-data-model
    content: Extend the id-data item model (requiredLevel, deprecated, Effect 360, spell category) and add the junk filter
    status: pending
  - id: leaf-addon-scaffold
    content: Scaffold idOPieRings with the ring registry, OPie stub harness and MicroMenu ring
    status: pending
  - id: leaf-spell-fixture
    content: Generate the DBC class-spell fixture and its verifier
    status: pending
  - id: leaf-data-sets
    content: Fix polluted consumable sets, add ring sets, regenerate idLibItemTable
    status: pending
  - id: leaf-class-rings-a
    content: Ship Warrior, Paladin, Hunter, Rogue, Priest rings
    status: pending
  - id: leaf-class-rings-b
    content: Ship Shaman, Mage, Warlock, Druid rings
    status: pending
  - id: leaf-consumables
    content: Ship the idor.bag collection type and the Consumables ring tree
    status: pending
  - id: leaf-generic-rings
    content: Ship Travel, Mounts and Pet rings
    status: pending
  - id: leaf-live-verify
    content: Live checkpoint, /idor audit trim, README
    status: pending
isProject: false
---

# Plan: idOPieRings

## Sharpened ask

Ship `idOPieRings`, an OPie companion addon for WoW Forever (Interface 16001, OPie's `CI_4E` path) that
registers **editable default rings** in code:

- **Consumables**, with the sub-rings Food, Water, Potions, Elixirs, Bandages, Scrolls and Weapon Buffs.
  Each sub-ring is computed from the bags, sorted best-first and capped.
- **A ring per class** holding its utility spells, with sub-rings for its families (forms, stances,
  auras, aspects, totems, teleports, demons and so on).
- **MicroMenu.**
- **Generic tools:** Travel, Mounts and Pet.

All of it is grounded in build 1.60.1.71037 data and proven by busted suites.

## Reconnaissance digest

| Finding | Source | Implication |
|---|---|---|
| OPie's class, travel, hearth and spec rings are MODERN-only; on Forever only Target Markers, Trade Skills, Quest Items, World Markers and Minimap Tracking exist | `OPie/Bundle/Editable.lua:7-81`, `Bundle/Tracking.lua:56` | This is the gap to fill. Do not duplicate those five rings. |
| `AddDefaultRing(name, desc)` must run before PLAYER_LOGIN and asserts the name is new | `CustomRings.lua:646-650` | Register at file load. Use distinctive `idOR*` names; the user's hand-made empty rings `onsumables`/`MicroMenu` are left alone. |
| Default-ring descs are rebuilt at every login unless edited; edited rings merge by `sliceToken` on a `v` bump; shipping without `v` re-adds deleted slices later | `CustomRings.lua:401-436, 489, 580-597` | Ship `v=1` from day one. Tokens are stable and never reused. Bump `v` only on slice changes. |
| Every slice needs a valid, globally unique token `^[A-Za-z][A-Za-z0-9_=/]*$`, or OPie asserts | `CustomRings.lua:467-477`, `ActionBook.lua:729-733` | The registry builds tokens `idOR<ring><slice>` and a test enforces uniqueness across all rings. |
| `limit` takes a class token (UnitClass 3rd return), faction, or `First-Last` on CI_4E | `CustomRings.lua:16-21, 565`; `OPieCore.lua:43` | Class rings use `limit="DRUID"` etc. |
| Spell slices hide when not castable; classic lax-rank casts the highest known rank | `Handlers.lua:369-395` | Ship one lowest-rank ID per ability. SoD-era IDs that are not learnable simply stay hidden. |
| Item slices hide at count 0 (flag 1 forces them shown) | `Handlers.lua:541-549` | Static item slices are safe, but a 200-item food ring re-runs 200 `create()` calls per sync. Use a bag collection instead (D2). |
| Third-party addons can register action types and collections via `OPie.ActionBook:compatible(2,14)` → `RegisterActionType`, `CreateActionSlot("collection")`, `UpdateActionSlot`, `AddObserver("internal.collection.preopen")`; writes in lockdown are queued until PLAYER_REGEN_ENABLED | `ActionBook.lua:276-294, 789-878`; `QuestItems.lua:292-416` | `idor.bag` follows the QuestItems pattern: rebuild on preopen and PLAYER_REGEN_DISABLED, mark pending in combat. |
| `uipanel` keys usable on CI_4E: character, spellbook, talents, quests, groupfinder, collections, guild, map, social, calendar, options, macro, gamemenu, legacy. Reputation, currency and achievements are removed. | `Handlers.lua:1646-1872, 1825-1829` | MicroMenu has 14 slices. |
| `{{mount:*}}` is a no-op on CI_4E; `{"mount",0}` (random favourite) works; `extrabutton`, `zoneability`, `specset`, `housing` and `opie.ext` are dead | `Imp.lua:293-295`, `Handlers.lua:226-234, 1084, 1118`, `SpecSet.lua:2` | The Mounts ring uses `{"mount",0}` plus class mount spells. |
| Non-secure conditionals (`have:`, `buff:`, …) are false in combat unless `+`-prefixed; `SECRETS` is on | `Kindred.lua:260-271`; `Handlers.lua:6` | Avoid aura or `have:` `show=` in combat rings. Visibility comes from spell and item castability. |
| A DBC catalogue of class skill lines and per-class utility and form spells was built from SkillLineAbility × SpellName × SpellEffect(aura 36) | `.tmp/dbc-raw/*.csv` (1.60.1.71037) | Spell IDs are in the leaf tables below. Revive 437138 exists. Flight Form, Salvation/Light/Sanctuary blessings, Fire Nova Totem and Tranquil Air are absent. |
| The id-data pipeline is plain Lua, gated by coverage. Sets polluted: Water.Basic (elixirs/scrolls/sleep), Mana.Basic (rage), Strength.Self (Mighty Rage), deprecated/test leaks. Poisons are missed (Effect 360). No requiredLevel or deprecated in the model. | `tools/id-data/pipeline/tools/itemtable/rules/consumable.lua:122-129, 438-454, 583`; `dbc.lua:299-307, 544-553`; `generate.lua:84-90` | Fix the model and sets first (wave 0–1). idUpkeep consumes these sets, so its suite is a mandatory gate. |
| Consumer API: `LibStub("idLibItemTable-1.0"):IterateSet(set)` returns pairs with id→value, in hash order | `idLibSetTable.lua:113-142` | The collection sorts itself. |
| Best-pick ranking already exists: conjured, then tier, then value, then stack, then id | `idUpkeep/upkeep/Rules.lua:370-388` | Reuse the ordering (copy, not cross-addon require). |
| busted runs via `nix shell nixpkgs#lua5_1 nixpkgs#lua51Packages.busted` (verified 2026-12-19, busted 2.3.0); CI does not run addon suites | session probe; `.github/workflows/ci.yml` | Gates are `agent-claimed-locally`, plus the CI format jobs. |
| The linker symlinks every `Interface/AddOns/id*` into `~/Games/wow-addons` | `bin/link-wow-forever:124-142` | No linker change is needed. |
| Radial UX: at most 8 slices for combat rings (OPie guide; Kurtenbach & Buxton breadth 8 / depth 2) | townlong-yak guide; Autodesk paper | Combat-facing rings should have 8 or fewer visible slices; utility rings up to 12–14; one nesting level via `jump`. |

`B` below means `nix shell nixpkgs#lua5_1 nixpkgs#lua51Packages.busted -c busted`.

## Decision log (locked)

| # | Decision | Why |
|---|---|---|
| D1 | All rings go through `AddDefaultRing` at file load, `v=1`, with internal names `idOR<Key>`. Display names are the ones the user asked for ("Consumables", "Food", "Druid", "ShapeshiftForms", "MicroMenu", …). | The user can edit them and restore defaults, and they upgrade safely. No collision with the user's existing `onsumables`/`MicroMenu`. |
| D2 | Consumable sub-rings are **one embedded `idor.bag` collection slice each**, not static ID lists | Cost is O(bag slots) instead of O(all items) per sync. It sorts best-first, caps at 12, and needs no per-item tokens in saved data. |
| D3 | Class rings are static spell IDs (lowest rank) with `limit=<CLASS>`. Sub-rings are `internal=true`, nested with `rotationMode="jump"`. | Unknown spells hide themselves, and jump slices give one level of nesting (UX research). |
| D4 | Caps: collections 12; utility rings ≤14. Combat families (forms, stances, aspects, auras, totem elements) are naturally ≤8. | Radial menu error rates. |
| D5 | **No default hotkeys** in v1. Display only. | `UseDefaultBindings` applies defaults silently; the user already binds ALT-W and ALT-G. See Q1. |
| D6 | Families: Druid→ShapeshiftForms; Warrior→Stances; Paladin→Auras, Blessings; Hunter→Aspects, Pet, Tracking, Traps; Shaman→Totems (Earth, Fire, Water, Air), Imbues; Mage→Teleports, Portals, Conjures; Warlock→Demons, Stones; Priest→Buffs; Rogue→Poisons (embedded `idor.bag weapon` filtered to poisons) | Matches the user's Druid example and keeps each ring small. |
| D7 | Items come from the **existing id-data pipeline**, extended and corrected, never from hand-written ID lists | One source of truth, shared with idUpkeep, and regenerable per build. |
| D8 | Spell IDs are hand-curated in Lua data files but **verified** against a committed DBC-derived fixture | Curation is needed (utility is a judgement call); verification stops typos and spells from the wrong class. |
| D9 | Lua, not Voltaic/id_effect | The WoW client runs only Lua. Every existing `id*` addon is Lua. This is the documented exception to the Voltaic rule. |
| D10 | OPie and its SavedVariables are never edited. The user's two hand-made empty rings are removed by the user in OPie's UI (leaf-live-verify). | OPie is third-party with all rights reserved; the client rewrites SavedVariables at logout. |
| D11 | Risk class is **medium**. Maestro derived it; the plan proposed low, and an agent may not lower a derived class (Rule 1). | Client-side addon and build-time data, no host or service change. Source: the `maestro plan check` risk-class-too-low finding, 2026-12-19. |
| D12 | No default hotkeys, ever. Users bind rings in OPie. | User ruling, 2026-12-19 (Q1). |

## Architecture

```mermaid
flowchart TB
  subgraph build["build time (dotfiles)"]
    DBC[(wago.tools DBC 1.60.1.71037)] --> PIPE[tools/id-data pipeline<br/>dbc.lua · rules/consumable.lua]
    PIPE --> LIT[idLibItemTable/data/*.lua]
    DBC --> FIX[tools/id-data/class-spells.lua] --> FXT[idOPieRings/tests/fixtures/spells.lua]
  end
  subgraph client["WoW Forever client"]
    LIT --> CAT[idOPieRings/bag/Categories.lua]
    CAT --> COL[bag/Collection.lua<br/>action type idor.bag]
    REG[Registry.lua<br/>idOR.Ring / tokens / v=1] --> CR[OPie.CustomRings:AddDefaultRing]
    RINGS[rings/*.lua<br/>MicroMenu · classes/* · Consumables · Travel · Mounts · Pet] --> REG
    COL --> AB[OPie.ActionBook:compatible 2,14]
    CR --> OPIE[OPie ring UI]
    AB --> OPIE
  end
  FXT -. busted .-> RINGS
```

```mermaid
sequenceDiagram
  participant WoW
  participant OPie
  participant idOR as idOPieRings
  WoW->>OPie: load OPie (ADDON_LOADED)
  WoW->>idOR: load (Dependencies: OPie, idLibItemTable)
  idOR->>OPie: ActionBook:RegisterActionType("idor.bag")
  idOR->>OPie: CustomRings:AddDefaultRing(idOR*, desc) ×N
  WoW->>OPie: PLAYER_LOGIN → LOGIN/POST-LOGIN (loadLock 0→2)
  OPie->>OPie: merge saved edits (v/vm/dropTokens), sync rings
  Note over OPie,idOR: ring open → preopen observer → idor.bag rebuild (out of combat)
```

## Hierarchy

```
Epic: idOPieRings
├── P1 Foundations                        (wave 0, parallel)
│   ├── leaf-data-model        id-data model + junk filter
│   ├── leaf-addon-scaffold    addon, registry, harness, MicroMenu
│   └── leaf-spell-fixture     DBC → spells fixture + verifier
├── P2 Content                            (wave 1, parallel)
│   ├── leaf-data-sets         corrected + new item sets
│   ├── leaf-class-rings-a     Warrior Paladin Hunter Rogue Priest
│   └── leaf-class-rings-b     Shaman Mage Warlock Druid
├── P3 Dynamic + generic                  (wave 2, parallel)
│   ├── leaf-consumables       idor.bag + Consumables tree (+ Rogue Poisons slice)
│   └── leaf-generic-rings     Travel, Mounts, Pet
└── P4 Live                               (wave 3)
    └── leaf-live-verify       human checkpoint, /idor audit trim, README
```

---

## P1 — Foundations (wave 0)

### leaf-data-model · `tsk-mxujbhtw-r814c9` · wave 0 · parallel group A

**Context.** Ring ordering needs required level, and the junk filter needs the deprecated flag. Poisons
are invisible because Effect 360 is unnamed. Potion, elixir, food and drink are told apart by spell
category. The current model (`pipeline/tools/itemtable/dbc.lua:544-553`) keeps only id, name, class,
subclass, quality, ilvl, stackable and conjured. Without this leaf, leaf-data-sets cannot be written.
Target: the model carries `requiredLevel`, `deprecated` (ItemSparse Flags_0 & 0x10) and `useSpellCategory`.
`EFFECT_NAME` names 360. A `junk(item)` predicate excludes items from every set. Depends on nothing.

**Acceptance criteria**
1. `schema/model.schema.json` and `dbc.lua` emit `requiredLevel` (int ≥ 0), `deprecated` (bool) and `useSpellCategory` (int or nil) for every item. A spec asserts 1113 (Conjured Bread) requiredLevel 5 (DBC value) and 1072 deprecated=true.
2. `EFFECT_NAME[360]` is set (the name used by the rules, e.g. `"ENCHANT_ITEM_TEMPORARY_2"`), and spec 8681 (Instant Poison) has a temporary-enchant use effect.
3. `junk(item)` is true for the deprecated flag or the name regex `^Deprecated|^DEPRECATED|\bTEST\b|^Test |\(TEST\)|Testing|Test \(DELETE|\[PH\]|\[DEP\]|\[DNT\]|UNUSED|^QA|Eric Test|Promotion Test|Runecarving Test`. It is **false** for 12218 Monster Omelet, 4457 Buzzard Wing and 250351 Elixir of the Grizzly (negative cases).
4. `classify.lua` drops junk before set matching. 1165, 2462, 215126, 8543, 1267, 1268, 2071 and 3773 appear in no set after regeneration.
5. Existing pipeline specs pass, and `generate.lua`'s coverage gate still passes (junk counts as excluded, not unclassified).

**Files.** Modify: `features/games/wow-forever/tools/id-data/pipeline/tools/itemtable/dbc.lua`,
`.../classify.lua`, `.../schema/model.schema.json`, `.../rules/consumable.lua` (junk only).
Create: `.../junk.lua`, `.../junk.test.lua`, `.../dbc.model.test.lua`, `features/games/wow-forever/tools/id-data/pipeline/run-tests.sh`
(a `cd pipeline && busted -p '%.test%.lua' tools` wrapper; none exists today).

**Gates**

| Gate | Command | Pass | Witness |
|---|---|---|---|
| Unit | `cd features/games/wow-forever/tools/id-data/pipeline && B -p '%.test%.lua' tools` | 0 failures | agent-claimed-locally |
| Regenerate | `ID_LUA=$(nix build --print-out-paths nixpkgs#lua5_1)/bin/lua features/games/wow-forever/bin/generate-id-data 1.60.1.71037` | exit 0, coverage gate passes | agent-claimed-locally |
| Format | biome/taplo/yamlfmt on changed non-Lua files (memory: CI format) | clean | witnessed-by-ci |
| Maestro | `maestro task verify tsk-mxujbhtw-r814c9` → verdict | PASS | witnessed-by-maestro |

**Notes.** Generated `idLibItemTable/data/*.lua` changes ride in this PR; the junk drop is intended.
Do not hand-edit generated files (`manifest.lua` header). Keep the Lua 5.1 subset (the client is 5.1).
**Risks.** Low. idUpkeep picks change only by losing junk items. Rollback: revert the PR.

### leaf-addon-scaffold · `tsk-mxujbhtw-xp24k9` · wave 0 · parallel group A

**Context.** Every ring leaf needs one registration path that enforces the OPie invariants (tokens, `v`,
name prefix, no nil holes), plus a harness that proves them without a client. MicroMenu is the smallest
real ring, so it ships here to prove the path end to end. Current state: nothing exists. Target: a loadable
addon with `idOR.Ring`, `idOR.spell/item/ring/panel/petcmd/mount/imp` slice builders, and a busted OPie stub.
Depends on nothing.

**Acceptance criteria**
1. `idOPieRings.toc` has `## Interface: 16001`, `## Dependencies: OPie, idLibItemTable`, a `## Title`, and `## Notes`. Files load in order: Registry, bag/*, rings/*.
2. `idOR.Ring{key=, name=, limit=, internal=, slices={…}}` calls `OPie.CustomRings:AddDefaultRing("idOR"..key, desc)` with `v=1`, `_u="idOR"..key`, and each slice `_u` taken from its builder's mnemonic.
   It **errors at load** (`error(…, 2)`) when:
   - a token is invalid or duplicated anywhere in the addon;
   - a key is reused;
   - a slice is nil.
3. If `OPie.CustomRings.AddDefaultRing` is missing, the addon prints one chat line and registers nothing (no Lua error).
4. The `MicroMenu` ring (display name "MicroMenu") contains `{"uipanel",k}` for exactly: character, spellbook, talents, quests, groupfinder, collections, guild, map, social, calendar, options, macro, gamemenu, legacy.
5. The stub records descs and implements the token regex, uniqueness and the `loadLock` assert. Specs cover the happy path, a duplicate token, an invalid token, a duplicate key and a missing OPie.
6. `tests/run.sh` runs the suite through `nix shell … busted` from any cwd.

**Files.** Create under `features/games/wow-forever/Interface/AddOns/idOPieRings/`:
```
idOPieRings.toc
Registry.lua              -- idOR namespace, Ring(), slice builders, token checks
rings/MicroMenu.lua
tests/run.sh
tests/helper.lua          -- loads TOC file list in order into a sandbox _G
tests/opie_stub.lua       -- OPie.CustomRings / OPie.ActionBook fakes
tests/Registry.test.lua
tests/MicroMenu.test.lua
```
Public API: `idOR.Ring(def)` and `idOR.slice.{spell,item,ring,panel,petcmd,mount,imp,bag}(arg, mnemonic, opts)`.

**Diagram.**
```mermaid
stateDiagram-v2
  [*] --> Validate: idOR.Ring(def)
  Validate --> Error: bad/dup token · dup key · nil slice
  Validate --> Build: ok
  Build --> Register: desc{v=1,_u,name,limit,internal,slices}
  Register --> [*]: AddDefaultRing("idOR"..key)
  Error --> [*]: error(level 2) at load
```

**Gates.** Unit `features/games/wow-forever/Interface/AddOns/idOPieRings/tests/run.sh` (0 failures, agent-claimed-locally);
luacheck optional (not in the repo, so skipped); Maestro verify and verdict.
**Notes.** Follow the idUpkeep TOC and `tests/` layout. Token mnemonics are ASCII letters only. Keep the
`idOR` global as the only global.
**Risks.** OPie API drift: guard with `OPie.ActionBook:compatible(2,14)` and the `AddDefaultRing` presence
check. Rollback: delete the addon directory.

### leaf-spell-fixture · `tsk-mxujbhtw-62c4n6` · wave 0 · parallel group A

**Context.** D8: curated spell IDs must be machine-verified. The class skill lines are known (Warrior
26/256/257; Paladin 594/267/184; Hunter 50/163/51 plus pet lines; Rogue 253/38/39/40/633; Priest 56/613/78;
Shaman 375/373/374; Mage 237/8/6; Warlock 355/354/593/188/189/204/205; Druid 574/134/573; mounts 777). Target:
a generator writes `tests/fixtures/spells.lua` = `{[id]={name=,rank=,class=,level=}}` for every spell on
those lines, plus a verifier helper. Depends on nothing.

**Acceptance criteria**
1. `features/games/wow-forever/tools/id-data/class-spells.lua <dbc-dir> <out>` (Lua 5.1) reads SkillLineAbility, SpellName and SpellLevels CSVs and emits the fixture deterministically (sorted keys, so a re-run gives a byte-identical file).
2. Fixture spot checks: 20484 Rebirth (DRUID), 437138 Revive (DRUID), 18960 Teleport: Moonglade (DRUID), 1297659 Teleport: Dalaran (MAGE), 13819 Summon Warhorse (line 777, class PALADIN derived from class mask, else `MOUNT`), 1038 absent.
3. `tests/verify_spells.lua` exports `assertClassSpells(ringDefs)`. It fails naming the ring, slice and spell when a spell ID is missing or belongs to another class. It accepts `MOUNT` for class mount spells.
4. `generate-id-data` calls the generator, so a build bump refreshes the fixture.

**Files.** Create `features/games/wow-forever/tools/id-data/class-spells.lua`,
`.../idOPieRings/tests/fixtures/spells.lua` (generated, with a `GENERATED` header), `.../idOPieRings/tests/verify_spells.lua`,
`.../idOPieRings/tests/verify_spells.test.lua`. Modify `features/games/wow-forever/bin/generate-id-data` (one step).
**Gates.** Unit `idOPieRings/tests/run.sh` (if the scaffold is not merged yet, run `B` on the new test file directly);
determinism: run the generator twice and `cmp` the outputs; Maestro verify and verdict.
**Notes.** The scaffold leaf owns `tests/run.sh`; this leaf adds only files that do not overlap with it. Read
the CSV with a quoted-field-aware splitter (names contain commas).
**Risks.** `.tmp/dbc-raw` is gitignored, so the fixture is the committed artifact. Rollback: revert.

## P2 — Content (wave 1)

```mermaid
flowchart LR
  S[leaf-addon-scaffold] --> A[leaf-class-rings-a]
  F[leaf-spell-fixture] --> A
  S --> B[leaf-class-rings-b]
  F --> B
  M[leaf-data-model] --> D[leaf-data-sets]
```

### leaf-data-sets · `tsk-mxujbhtw-7zksb1` · wave 1 · parallel group B

**Context.** Four sets are wrong today, and the rings need sets that do not exist. This depends on
leaf-data-model. Target: corrected and new sets in `rules/consumable.lua`, then regenerate.

**Acceptance criteria**
1. Fixes:
   - Water.Basic requires aura 85 on a use spell with duration < 60 s and subclass ∉ {Potion, Elixir, Scroll}. 20007, 250336, 250339-41, 211953, 228227, 213564, 12190, 20002 and 1401 are absent.
   - Mana.Basic requires Effect 30 with misc 0. 5631, 5633 and 13442 are absent.
   - Strength.Self requires a duration ≥ 60 s. Mighty Rage Potion 13442 is absent.
2. New sets, each with a value as the ranking key:
   - `Consumable.Drink.Refreshment` (aura 84 and 85: 3448, 13724, 19301, 20031, 19060-2, …)
   - `Consumable.Potion.Recovery.Rage` (5631, 5633, 13442) and `.Rejuvenation` (2456, 18253, 9144, 274935)
   - `Consumable.Potion.Utility` (Swiftness, Free Action, Living Action, Protection, Stoneshield, Invisibility, Limited Invulnerability, Restorative, Purification, Forever combat potions 250932-49)
   - `Consumable.Elixir` (subclass 2, not junk) and `Consumable.Flask` (duration ≥ 2 h)
   - `Consumable.Scroll.Stat` (24 ids), `.Rune`, `.Imbue`
   - `Consumable.Weapon Buff.Stone`, `.Oil`, `.Poison` (Effect 360, the 20 classic poisons plus SoD), `.Lure` (6529, 6530, 6532, 6533, 6811, 7307, 268880, 291005)
3. The mage water and food IDs (5350, 2288, 2136, 3772, 8077-9; 1113, 1114, 1487, 5349, 8075, 8076, 22895) are in Water.Conjured and Food.Edible.Basic.Conjured.
4. Misfiled subclass-8 foods and drinks (5845, 6458, 11950, 13813, 19318, 23161, 23175, …) land in a Food or Water set.
5. The `rules.test.lua` idUpkeep set-name check passes, and **idUpkeep's full suite passes** (`idUpkeep/tests/run.sh` with busted from nix shell).
6. Generated set sizes are within the research estimates, ±30%. The test prints sizes.

**Files.** Modify `.../pipeline/tools/itemtable/rules/consumable.lua` and its tests. Regenerate
`idLibItemTable/data/Consumable.lua` and `manifest.lua`. If idUpkeep's set names change, modify the idUpkeep
consumers (`upkeep/Rules.lua:389-406`); prefer not renaming.

**Gates.** Pipeline unit (`B`), regenerate (exit 0, coverage passes), idUpkeep suite (0 failures), Maestro verify and verdict.
**Notes.** Classify by effect, never by subclass alone. Sets may overlap: a refreshment is in Drink.Refreshment
and is unioned into both rings by Categories, not duplicated in data.
**Risks.** Medium for idUpkeep behaviour: it should pick better items, never worse. The idUpkeep differential
test (`upkeep_Consumables.differential.test.lua`) is the witness. Rollback: revert and regenerate.

### leaf-class-rings-a · `tsk-mxujbhtw-jnrkoj` · wave 1 · parallel group B

**Context.** Five class rings. This depends on leaf-addon-scaffold and leaf-spell-fixture. Each file is
`rings/classes/<CLASS>.lua` and calls `idOR.Ring` for the main ring and its families. IDs are lowest rank
from the DBC catalogue.

| Ring (display) | limit | Slices (spell IDs) |
|---|---|---|
| **Warrior** | WARRIOR | Stances▸, Battle Shout 5242, Commanding Shout 403215, Challenging Shout 1161, Intimidating Shout 5246, Shield Wall 871, Last Stand 12975, Retaliation 20230, Recklessness 1719, Berserker Rage 18499, Bloodrage 2687, Taunt 355 |
| Stances (internal) | WARRIOR | Battle 2457, Defensive 71, Berserker 2458 |
| **Paladin** | PALADIN | Auras▸, Blessings▸, Redemption 7328, Lay on Hands 633, Divine Intervention 19752, Divine Shield 642, Divine Protection 498, Hammer of Justice 853, Repentance 20066, Turn Undead 2878, Cleanse 4987, Righteous Fury 25780, Sense Undead 5502 |
| Auras (internal) | PALADIN | Devotion 465, Retribution 7294, Concentration 19746, Shadow Res 19876, Frost Res 19888, Fire Res 19891 |
| Blessings (internal) | PALADIN | Might 19740, Wisdom 19742, Kings 20217, Freedom 1044, Protection 1022, Sacrifice 6940, Greater Might 25782, Greater Wisdom 25894, Greater Kings 25898 |
| **Hunter** | HUNTER | Aspects▸, Pet▸, Tracking▸, Traps▸, Feign Death 5384, Disengage 781, Deterrence 19263, Flare 1543, Enchanted Flare 1221404, Eagle Eye 6197, Scare Beast 1513, Tranquilizing Shot 19801 |
| Aspects (internal) | HUNTER | Hawk 13165, Monkey 13163, Cheetah 5118, Pack 13159, Beast 13161, Wild 20043, Viper 415423, Falcon 469145, Trueshot Aura 19506 |
| Pet (internal) | HUNTER | Call Pet 883, Dismiss Pet 2641, Revive Pet 982, Mend Pet 136, Feed Pet 6991, Tame Beast 1515, Beast Lore 1462, Eyes of the Beast 1002, Beast Training 5149, Summon Hawk 1293241 |
| Tracking (internal) | HUNTER | Beasts 1494, Humanoids 19883, Undead 19884, Hidden 19885, Elementals 19880, Demons 19878, Giants 19882, Dragonkin 19879 |
| Traps (internal) | HUNTER | Freezing 1499, Frost 13809, Immolation 13795, Explosive 13812 |
| **Rogue** | ROGUE | Stealth 1784, Vanish 1856, Sprint 2983, Evasion 5277, Sap 2070, Blind 2094, Distract 1725, Pick Pocket 921, Pick Lock 1804, Detect Traps 2836, Disarm Trap 1842 (the Poisons▸ slice is added by leaf-consumables) |
| **Priest** | PRIEST | Buffs▸, Resurrection 2006, Shadowform 15473, Fade 586, Levitate 1706, Mind Control 605, Shackle Undead 9484, Psychic Scream 8122, Mind Soothe 453, Mind Vision 2096, Dispel Magic 527, Abolish Disease 552 |
| Buffs (internal) | PRIEST | PW: Fortitude 1243, Prayer of Fortitude 21562, Divine Spirit 14752, Prayer of Spirit 27681, Shadow Protection 976, Prayer of Shadow Protection 27683, Inner Fire 588, Fear Ward 6346 |

**Acceptance criteria**
1. Every ring above is registered with exactly those slices, in that order (Registry spec snapshot).
2. `assertClassSpells` passes for all five files (every ID in the fixture, correct class).
3. Rings with a family render the family as a `{"ring","idOR<Key>",rotationMode="jump"}` slice in first position. Family rings are `internal=true`.
4. No ring exceeds 14 slices, and family rings have ≤ 10.
5. No Warrior or Paladin ring has a `show=` that uses a non-secure conditional.

**Files.** Create `idOPieRings/rings/classes/{WARRIOR,PALADIN,HUNTER,ROGUE,PRIEST}.lua` and
`tests/classes_a.test.lua`. Modify `idOPieRings.toc` (append files).
**Gates.** Unit `tests/run.sh`; Maestro verify and verdict.
**Notes.** Keep slice mnemonics stable forever (D1). Spells absent from the build stay out: Salvation, Light,
Sanctuary, Sanctity Aura. Do not use `[known:]` (unverified on CI_4E).
**Risks.** SoD-era IDs may never be learnable and are hidden, so the cost is nil. Trim happens in leaf-live-verify.
Rollback: revert.

### leaf-class-rings-b · `tsk-mxujbhtw-222eus` · wave 1 · parallel group B

**Context.** Same shape as leaf-class-rings-a, for the remaining four classes.

| Ring (display) | limit | Slices |
|---|---|---|
| **Shaman** | SHAMAN | Totems▸, Imbues▸, Ghost Wolf 2645, Astral Recall 556, Ancestral Spirit 2008, Water Walking 546, Water Breathing 131, Far Sight 6196, Purge 370, Cure Poison 526, Cure Disease 2870, Lightning Shield 324, Water Shield 408510, Earth Shield 408514 |
| Totems (internal) | SHAMAN | Earth▸, Fire▸, Water▸, Air▸, Call of the Elements 66842, Totemic Recall 36936 |
| Earth (internal) | SHAMAN | Earthbind 2484, Stoneclaw 5730, Stoneskin 8071, Strength of Earth 8075, Tremor 8143 |
| Fire (internal) | SHAMAN | Searing 3599, Magma 8190, Flametongue 8227, Frost Resistance 8181 |
| Water (internal) | SHAMAN | Healing Stream 5394, Mana Spring 5675, Poison Cleansing 8166, Disease Cleansing 8170, Fire Resistance 8184, Mana Tide 16190 |
| Air (internal) | SHAMAN | Grounding 8177, Nature Resistance 10595, Windfury 8512, Grace of Air 8835, Windwall 15107, Sentry 6495 |
| Imbues (internal) | SHAMAN | Rockbiter 8017, Flametongue 8024, Frostbrand 8033, Windfury 8232 |
| **Mage** | MAGE | Teleports▸, Portals▸, Conjures▸, Arcane Intellect 1459, Arcane Brilliance 23028, Amplify Magic 1008, Dampen Magic 604, Slow Fall 130, Remove Lesser Curse 475, Polymorph 118, Blink 1953, Ice Block 11958, Evocation 12051 |
| Teleports (internal) | MAGE | Stormwind 3561, Ironforge 3562, Darnassus 3565, Orgrimmar 3567, Undercity 3563, Thunder Bluff 3566, Dalaran 1297659 |
| Portals (internal) | MAGE | Stormwind 10059, Ironforge 11416, Darnassus 11419, Orgrimmar 11417, Undercity 11418, Thunder Bluff 11420 |
| Conjures (internal) | MAGE | Conjure Food 587, Conjure Water 5504, Mana Agate 759, Mana Jade 3552, Mana Citrine 10053, Mana Ruby 10054 |
| **Warlock** | WARLOCK | Demons▸, Stones▸, Ritual of Summoning 698, Unending Breath 5697, Detect Invisibility 132, Sense Demons 5500, Eye of Kilrogg 126, Banish 710, Fear 5782, Howl of Terror 5484, Death Coil 6789, Subjugate Demon 1098, Metamorphosis 403789 |
| Demons (internal) | WARLOCK | Imp 688, Voidwalker 697, Succubus 712, Incubus 713, Felhunter 691, Inferno 1122, Ritual of Doom 18540, Explorer Imp 445459, Health Funnel 755 |
| Stones (internal) | WARLOCK | Create Healthstone 5699, Soulstone 693, Spellstone 2362, Firestone 6366 |
| **Druid** | DRUID | ShapeshiftForms▸, Rebirth 20484, Revive 437138, Teleport: Moonglade 18960, Innervate 29166, Mark of the Wild 1126, Gift of the Wild 21849, Thorns 467, Remove Curse 2782, Abolish Poison 2893, Hibernate 2637, Soothe Animal 2908, Track Humanoids 5225, Barkskin 22812 |
| ShapeshiftForms (internal) | DRUID | Bear 5487, Dire Bear 9634, Cat 768, Travel 783, Aquatic 1066, Moonkin 24858, Prowl 5215 |

**Acceptance criteria.** The same five criteria as leaf-class-rings-a. In addition:
1. Shaman Totems nests one more level: Totems ▸ Earth/Fire/Water/Air. This is the one allowed depth-2 tree, chosen because the elements are fixed and few.
2. The element of each totem is asserted by name in the test, with a comment that it comes from game knowledge (the DBC has no element field).
3. Mage teleport and portal slices carry no faction `show=`: wrong-faction spells are unknown and hidden.

**Files.** Create `rings/classes/{SHAMAN,MAGE,WARLOCK,DRUID}.lua` and `tests/classes_b.test.lua`. Modify the TOC.
**Gates.** The same as leaf-class-rings-a.
**Risks.** TOC edits overlap with leaf-class-rings-a. Resolve by appending the class files in alphabetical
order, which gives a trivial rebase. Rollback: revert.

## P3 — Dynamic and generic (wave 2)

### leaf-consumables · `tsk-mxujbhtw-5tslvb` · wave 2 · parallel group C

**Context.** This is the user's headline ring. It depends on leaf-data-sets and leaf-addon-scaffold.
Target: an OPie action type `idor.bag(category, cap)` returning a collection rebuilt from the bags, plus the
Consumables tree.

**Acceptance criteria**
1. `bag/Categories.lua` maps each category to a set list and a rank. Only sets that exist in `lib:Sets()` may be listed (test).

   | Category | Sets |
   |---|---|
   | food | Food.Edible.Basic(.Conjured) ∪ Food.Buff.* ∪ Drink.Refreshment |
   | water | Water.Basic ∪ Water.Conjured ∪ Drink.Refreshment |
   | potions | Potion.Recovery.{Healing,Mana,Rejuvenation,Rage} ∪ Cooldown.Stone.Health.Warlock ∪ mana gems ∪ Potion.Utility |
   | elixirs | Elixir ∪ Flask |
   | bandages | Bandage.Basic |
   | scrolls | Scroll.* |
   | weapon | Weapon Buff.* |
   | poisons | Weapon Buff.Poison |

2. `bag/Collection.lua` registers `idor.bag` via `OPie.ActionBook:compatible(2,14):RegisterActionType`.
   - **create(category, cap):** returns one collection per (category, cap).
   - **Rebuild triggers:** on `internal.collection.preopen` and PLAYER_REGEN_DISABLED, it scans bags 0..4 with `C_Container`, keeps items in the category, and sorts.
   - **Sort order:** conjured first, then the plain-restore family before the buff family (food only), then value descending, then requiredLevel descending, then id ascending.
   - **Contents:** the first `cap` items (default 12), each child from `AB:GetActionSlot("item", id)` with token `idORb<category><id>`.
   - **In lockdown:** sets `pending` and never calls UpdateActionSlot; it flushes on PLAYER_REGEN_ENABLED.
3. Weapon-buff children are `imptext` `"/use item:<id>\n/use [nomod] 16; 17"` (main hand, or off hand with a modifier). Lures use `/use 16` as well (the fishing pole).
4. Rings:
   - **Consumables** (display "Consumables"): best Food `{"idor.bag","food",1}`, best Water, best Potion, best Bandage, then Food▸, Water▸, Potions▸, Elixirs▸, Bandages▸, Scrolls▸, Weapon Buffs▸ (jump).
   - **Sub-rings:** each is one embedded `{"idor.bag",<cat>,12,embed=true}`, `internal=true`.
   - **Rogue:** gains a Poisons▸ slice through `idOR.Extend("Rogue", …)`, which is applied before registration, so the registry needs a two-phase register: collect at file load, register at the end of the TOC.
5. Busted specs with a fake bag (`C_Container.GetContainerNumSlots/GetContainerItemID`) cover:
   - ordering: conjured water beats a higher-value bought water; refreshment appears in both Food and Water;
   - the cap;
   - an empty bag gives an empty collection, which OPie hides;
   - lockdown deferral: `InCombatLockdown()`=true means no UpdateActionSlot call until PLAYER_REGEN_ENABLED.
6. The Lua cost per rebuild is O(bag slots), with no `IterateSet` in the hot path (sets are pre-indexed into `id→{cat,value,level}` once at load).

**Diagram.**
```mermaid
stateDiagram-v2
  [*] --> Clean
  Clean --> Dirty: BAG_UPDATE_DELAYED
  Dirty --> Rebuild: preopen / PLAYER_REGEN_DISABLED (not in lockdown)
  Dirty --> Pending: preopen while InCombatLockdown
  Pending --> Rebuild: PLAYER_REGEN_ENABLED
  Rebuild --> Clean: AB:UpdateActionSlot(col, tokens)
```

**Files.** Create `idOPieRings/bag/{Categories,Collection}.lua`, `rings/Consumables.lua`,
`tests/{Collection,Consumables}.test.lua`, `tests/bag_stub.lua`. Modify `Registry.lua` (two-phase
register and `idOR.Extend`), `rings/classes/ROGUE.lua` (nothing; the extension lives in Consumables.lua),
and `idOPieRings.toc`.
**Gates.** Unit `tests/run.sh`; Maestro verify and verdict.
**Notes.** Mirror `OPie/Bundle/QuestItems.lua:292-416` (preopen observer, pendingChanges). No item
`show=` conditionals (`have:` is non-secure).
**Risks.**
- A collection created before OPie's loadLock 2: create lazily on the first `create()` call.
- Bag events storm: dirty-flag only, no rebuild in the event handler.

Rollback: revert. The Consumables ring disappears and the other rings are unaffected.

### leaf-generic-rings · `tsk-mxujbhtw-whaaxh` · wave 2 · parallel group C

**Context.** "Good generic tools" for every class. This depends on both class leaves, because it reuses
their family rings (Mage Teleports, Druid forms) by reference instead of duplicating IDs.

**Acceptance criteria**
1. **Travel** (no limit): Hearthstone `{"item",6948}`, Astral Recall 556, Teleport: Moonglade 18960, Teleport: Dalaran 1297659, Mage Teleports▸ (`{"ring","idORMageTeleports"}`, hidden for non-mages because the internal ring has `limit=MAGE`; the test proves that a limited nested ring yields no slice), and Ritual of Summoning 698.
2. **Mounts** (no limit): random favourite `{"mount",0}`, Summon Warhorse 13819, Summon Charger 23214, Summon Felsteed 5784, Summon Dreadsteed 23161, Travel Form 783, Aquatic Form 1066, Ghost Wolf 2645, Aspect of the Cheetah 5118, Aspect of the Pack 13159.
3. **Pet** (no limit): `petspell` attack, follow, stay, passive, defend, aggressive, dismiss, plus Call Pet 883, Revive Pet 982, Mend Pet 136, Feed Pet 6991 and Health Funnel 755. OPie's `[petcontrol]` gating hides the commands without a pet.
4. Each generic ring is ≤ 12 slices, every spell passes `assertClassSpells` in its class-agnostic mode (ID exists and is a class or MOUNT spell), and no `{{mount:*}}` token appears anywhere (grep test).

**Files.** Create `rings/{Travel,Mounts,Pet}.lua` and `tests/generic.test.lua`. Modify the TOC.
**Gates.** Unit; a grep gate `! grep -rn '{{mount:' idOPieRings/rings` (exit 0); Maestro verify and verdict.
**Notes.** The user's hand-made "Pet Control" ring (macros SIC and pet) is untouched. Mention the overlap
in the README.
**Risks.** Whether OPie hides a nested ring whose `limit` excludes the player is unverified in the client.
Fallback: give the slice `show="[me:<none>]"`, or move the teleport IDs inline for mages only. Decide from
the stub plus the CustomRings.lua:16-21 reading and record the decision. Rollback: revert.

## P4 — Live (wave 3)

### leaf-live-verify · `tsk-mxujbhtw-rlenqs` · wave 3 · sequential, human checkpoint

**Context.** Agents cannot run the client (spec non-goal). SoD-era IDs and `known:`/nested-limit behaviour
need a live answer. Depends on waves 0–2.

**Acceptance criteria**
1. `/idor audit` prints, for the current character, every shipped spell slice whose ID is not known (`IsPlayerSpell`/`IsSpellKnown`) together with its ring. It also prints the count of visible slices per ring.
2. Human checkpoint (Tom), on one character per class available, plus the hunter Derpnschmerp:
   - every ring opens;
   - no Lua errors (BugSack);
   - Consumables shows the bag items best-first;
   - eating, drinking and using a potion from the ring works;
   - the MicroMenu panels open.
   Results are recorded as `maestro_evidence_record` notes with witness `agent-claimed-and-not-reproducible`.
3. The audit output is used to delete IDs that are unlearnable on Forever. A `v` bump to 2 is applied only to rings whose slices changed, and the bump is tested.
4. The user deletes their empty hand-made "Consumables" (`onsumables`) and "Micro Menu" rings in OPie's UI. This is noted as a human step; no SavedVariables are edited.
5. `idOPieRings/README.md` covers ring tree, how to bind keys in OPie, data regeneration (`generate-id-data`), the token and `v` rules, and known limits (no `{{mount:*}}`, combat deferral). `features/games/wow-forever/README.md` lists the addon.

**Files.** Modify `Registry.lua` (slash command) and the ring files (trim). Create `idOPieRings/README.md`.
Modify `features/games/wow-forever/README.md`.
**Gates.** Unit; human checkpoint evidence; Maestro verify and verdict.
**Risks.** Trimming with a wrong `v` re-adds deleted slices; the registry test asserts that `v` changes only
on touched rings. Rollback: revert the trim PR.

---

## Dependency graph

```mermaid
flowchart TD
  subgraph W0["wave 0 — 3 parallel"]
    DM[leaf-data-model]; SC[leaf-addon-scaffold]; SF[leaf-spell-fixture]
  end
  subgraph W1["wave 1 — 3 parallel"]
    DS[leaf-data-sets]; CA[leaf-class-rings-a]; CB[leaf-class-rings-b]
  end
  subgraph W2["wave 2 — 2 parallel"]
    CO[leaf-consumables]; GR[leaf-generic-rings]
  end
  LV[leaf-live-verify · wave 3 · human]
  DM --> DS --> CO
  SC --> CA & CB & CO
  SF --> CA & CB
  CA & CB --> GR
  CO & GR --> LV
```

## Recommended order
1. **Wave 0:** data-model, scaffold and fixture are independent foundations, dispatched as 3 subagents in one message.
2. **Wave 1:** data-sets needs the model; both class leaves need the registry and the fixture. 3 subagents.
3. **Wave 2:** consumables needs the corrected sets; generic-rings reuses the class family rings. 2 subagents.
4. **Wave 3:** live checkpoint and trim. The parent session runs it with Tom.

## Total quality gate
```
nix shell nixpkgs#lua5_1 nixpkgs#lua51Packages.busted -c sh -c '
  cd features/games/wow-forever/tools/id-data/pipeline && busted -p "%.test%.lua" tools' &&
features/games/wow-forever/Interface/AddOns/idOPieRings/tests/run.sh &&
features/games/wow-forever/Interface/AddOns/idUpkeep/tests/run.sh   # with busted from nix shell
```
Plus CI's format and gitleaks jobs on each PR, and `maestro task verify` → `maestro_verdict_request` per leaf.

## Maestro tool coverage
| Tool | Use |
|---|---|
| setup_check, handoff_list, task_list | ran in Phase 0 (ok; no relevant open handoffs or claims) |
| mission_from_spec, mission_decompose, mission_show | ran: `pln-mxujbdok-j6k2cu`, 9 tasks |
| task_claim (`--skip-worktree`), contract_show/amend, evidence_record, policy_check, verdict_request/show, task_ship | EXECUTE, per leaf |
| task_split | only if consumables proves too large (split Collection vs rings) |
| handoff_emit/pickup | automatic on claim and ship; N/A otherwise |
| principle_promote | N/A |
| mission_new, task_from_spec | N/A (the heavy path used from_spec) |
| task_block/abandon, mission_cancel | only on failure |

## Out of scope / deferred
- **Default keybinds:** open question Q1.
- **Profession rings:** OPie Trade Skills covers these.
- **Equipment sets:** `opie.eqset2` covers these.
- **Toys and companions:** a `toy` ring is possible later.
- **Class reagent rings:** class 5/15 items were not surveyed.
- **Holiday food:** percent-restore items stay excluded.
- **Per-spec ring variants:** `[spec:]` is native-only on CI_4E.

## Open questions (non-blocking; defaults apply)
- **Q1 Hotkeys.** The default is none. The proposal if wanted: Consumables `ALT-C`, the class ring `ALT-E`, MicroMenu `ALT-M`, Travel `ALT-H`, Mounts `ALT-Z`. These do not collide with the user's ALT-W and ALT-G or OPie's ALT-R/T/Q/F/Y.
- **Q2 Food ring.** The default is plain restore food first, buff food after, in one ring. The alternative is a separate "Buff Food" sub-ring.
- **Q3 Extras.** Scrolls and Weapon Buffs sub-rings, and the Travel, Mounts and Pet rings, go beyond the literal ask. They are included by default as the "generic tools".
