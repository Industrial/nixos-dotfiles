# idOPieRings

Default rings for [OPie](https://www.townlong-yak.com/opie/) on WoW Forever: a utility ring per
class, consumables from the bags, the micro menu, travel, mounts and pet commands.

The rings are OPie **default rings** (`OPie.CustomRings:AddDefaultRing`). That means you can edit
them in OPie's ring editor like your own rings, and OPie's "Restore default" brings back the shipped
version. The addon never edits OPie or its saved variables.

Dependencies: OPie, idLibItemTable, idLibSpellTable (and idLibSetTable through them).

## Ring tree

Internal names are `idOR<Key>`; the display name is what OPie shows. Rings marked *nested* are
`internal` sub-rings. OPie draws each as a little sub-ring inside its parent (no rotation mode:
"Remember last rotation"; scroll to rotate it). They are not listed on their own in OPie.

| Ring (display name) | Internal name | Who sees it | Holds |
|---|---|---|---|
| MicroMenu | `idORMicroMenu` | everyone | character, spellbook, talents, quests, group finder, collections, guild, map, social, calendar, options, macros, game menu, legacy panels |
| Consumables | `idORConsumables` | everyone | best food, best water, best potion, best bandage, then the sub-rings below |
| &nbsp;&nbsp;Food, Water, Potions, Elixirs, Bandages, Scrolls, Weapon Buffs | `idORConsumablesFood`, `…Water`, `…Potions`, `…Elixirs`, `…Bandages`, `…Scrolls`, `…WeaponBuffs` | nested | up to 12 bag items of the category, best first |
| Travel | `idORTravel` | everyone | Hearthstone, Astral Recall, Teleport: Moonglade, Teleport: Dalaran, Mage Teleports (nested), Ritual of Summoning |
| Mounts | `idORMounts` | everyone | random favourite mount, class mount and travel spells |
| Pet | `idORPet` | everyone | attack, follow, stay, passive, defensive, aggressive, dismiss; hunter and warlock pet spells |
| **Class** | `idORClass` | everyone | your own class ring below, embedded: one binding on every character |
| Druid | `idORDruid` | DRUID (in Class) | ShapeshiftForms (nested), utility spells |
| &nbsp;&nbsp;ShapeshiftForms | `idORDruidShapeshiftForms` | nested | forms and Prowl |
| Hunter | `idORHunter` | HUNTER (in Class) | Aspects, Pet, Tracking, Traps (all nested), utility spells |
| Mage | `idORMage` | MAGE (in Class) | Teleports, Portals, Conjures (all nested), utility spells |
| Paladin | `idORPaladin` | PALADIN (in Class) | Auras, Blessings (nested), utility spells |
| Priest | `idORPriest` | PRIEST (in Class) | Buffs (nested), utility spells |
| Rogue | `idORRogue` | ROGUE (in Class) | Poisons (nested `idORRoguePoisons`: poisons from the bags), utility spells |
| Shaman | `idORShaman` | SHAMAN (in Class) | Totems (nested: Earth, Fire, Water, Air, each nested), Imbues (nested), utility spells |
| Warlock | `idORWarlock` | WARLOCK (in Class) | Demons, Stones (nested), utility spells |
| Warrior | `idORWarrior` | WARRIOR (in Class) | Stances (nested), utility spells |

The class rings and their sub-rings carry `limit=<CLASS>`, so OPie only loads them for that class.
The nine class rings are `internal` too: the **Class** ring embeds all nine, and on any character
only that class's ring is loaded, so Class shows exactly your class's ring.
The exact slices live in `rings/` (one file per ring group, `rings/classes/<CLASS>.lua` per class).

The Pet ring overlaps the hand-made "Pet Control" ring you may already have. idOPieRings leaves
that ring alone; delete whichever you do not want in OPie.

## Binding keys

There are **no default hotkeys, by design**: OPie applies default bindings silently, and they would
collide with keys you already use. Bind each ring yourself:

1. `/opie` (or Options → AddOns → OPie) → **Ring Bindings**.
2. Pick the ring (for example "Class" or "Consumables") and click its binding to set a key.
   Bind **Class** once: the same key opens the druid ring on a druid, the hunter ring on a hunter.

Nested rings need no binding; open them from their parent's slice.

## What you see

- **Unknown spells hide.** Spell slices use the lowest rank's ID; OPie casts the highest rank you
  know and hides the slice when you know none. A class ring therefore grows as you level.
- **Missing items hide.** Item slices (Hearthstone) show only while the item is in your bags.
- **Consumables follow the bags.** Each consumable slice is an embedded collection (action type
  `idor.bag`) rebuilt from your bags; an empty category shows nothing.
- **Every slice is labelled.** `Labels.lua` wraps OPie's `ActionBook:GetSlotInfo` so a slice with
  no label of its own shows its action's name (spell, item, mount, toy, panel) on the icon, in
  every OPie ring, not only ours. Nested-ring slices carry the target ring's name as `label`. A
  slice's own `label` (opts, or OPie's "Override label") wins. OPie's "Show slice labels" option
  (on by default) still switches them off, globally or per ring. OPie cuts long names to the
  icon's width.

### Consumables ordering

Each category ranks its items by, in order:

1. the rank group of the set the item came from (lower first);
2. the set's value, highest first (restore amount, tier, stat or skill);
3. the item ID, lowest first.

The groups put conjured items first, then:

- **Food:** conjured, plain food and refreshments, then buff food.
- **Water:** conjured, then the rest.
- **Potions:** healthstones, healing and rejuvenation potions, mana stones, mana potions, rage,
  utility potions.
- **Elixirs:** flasks, then elixirs.
- **Scrolls:** stat scrolls, runes, weapon imbues.
- **Weapon Buffs:** sharpening/weight stones, oils, poisons, fishing lures.

An item in several sets of one category takes the first set that lists it. Each sub-ring shows at
most 12 items; the "best" slices on the Consumables ring are the top item of food, water, potions
and bandages. Weapon buffs go on the main hand; hold a modifier to apply them to the off hand. Lures
go on the main hand (the fishing pole).

### Combat

OPie cannot change a ring in combat lockdown. Bag changes mark the collections dirty; they are
rebuilt just before a ring opens and when combat starts. A change that happens during combat is
held back and applied as soon as combat ends.

## `/idor audit`

`/idor audit` prints, for the character you are logged in on, one line per ring that character can
see:

```
idOR Druid [idORDruid]: 14 slices, 2 unknown spells
idOR   20484 Rebirth
idOR   2893 Abolish Poison
idOR Travel [idORTravel]: 6 slices, 1 unknown spells (+2 other-class); nested not in OPie: idORMageTeleports
```

- "unknown spells" are spell slices whose spell this character does not know (checked with
  `C_SpellBook.IsSpellKnown`, `IsPlayerSpell` and `IsSpellKnown`, whichever the client has; any
  "yes" counts). Each is listed as `id name` under its ring.
- In the generic rings (no class limit) spells of other classes are only counted ("other-class",
  from idLibSpellTable's `Spell.Class.<CLASS>` sets), not listed.
- "nested not in OPie" names nested rings OPie has not loaded for this character
  (`OPie:GetRingInfo`); for a non-mage the Mage Teleports slice of Travel is expected there.

It is read-only and safe in combat. Output goes to the chat frame only (no saved variables); copy it
from the chat log, or enable `/chatlog` and read `Logs/WoWChatLog.txt`. `/idor` alone prints help.

The audit drives the trim of spells that are not learnable on Forever: run it on a high-level
character of each class and remove IDs that stay unknown.

## Data sources

Items and spells come from the generated id libraries, never from hand-written lists in the bag
code:

- **idLibItemTable** (`Consumable.*` sets) feeds the consumable categories (`bag/Categories.lua`).
- **idLibSpellTable** (`Spell.All`, `Spell.Class.<CLASS>`, …) verifies the curated spell IDs in
  `rings/` at test time and tells `/idor audit` which class a spell belongs to.

Both are generated from the client's own tables by `bin/generate-id-data` (run from
`features/games/wow-forever`; see the script header). Regenerate after a client build changes, then
run the tests.

## Maintainers

- **Tests:** `tests/run.sh` (busted under Lua 5.1, via `nix shell`). They load the addon in TOC
  order against an OPie stub and check every ring's invariants, tokens, class spells and the audit.
- **Ring files** call `idOR.Ring{ key=, name=, limit=, internal=, slices={…} }` with slices from
  the `idOR.slice.*` builders; `Register.lua`, last in the TOC, hands them to OPie. `Audit.lua`
  comes right before it.
- **Slice tokens are permanent.** Each slice's token is `idOR<Key><mnemonic>`. OPie stores your
  edits against these tokens, so never rename a mnemonic or a ring key, and never reuse a token for a
  different slice, even after deleting the original.
- **`v` is the ring's version** (`idOR.VERSION` = 1 by default; a ring def may set `v = N`).
  Bump it only for rings whose slices or meta changed (added, removed, changed, `internal`).
  2026-12-19: the class rings, ShamanTotems, Consumables and Travel moved to `v = 2` (sub-rings
  became little rings, class rings internal); `tests/Rings.test.lua` pins every ring's `v`. When the shipped `v` is higher than the saved copy's, OPie
  merges the shipped ring into a ring you edited (`BUP.UpgradeBundledRing` in OPie's
  CustomRings.lua): new tokens are inserted unless you deleted them, removed ones go unless you
  changed them. Without a bump, users who saved the ring never see the change; a reused token is
  matched to the old slice and patches it instead of adding a new one.
- **No hotkeys**, ever: the registry rejects a `hotkey` field on rings and slices.

## Known limits

- `{{mount:*}}` tokens do nothing on Forever's client, so the Mounts ring uses the random favourite
  mount plus class mount spells. A test greps `rings/` to keep them out.
- Nested class-limited rings are hidden for other classes: the Mage Teleports slice in Travel only
  shows on a mage, because OPie never loads `idORMageTeleports` for anyone else.
- Some lowest-rank or season-era spell IDs may not be learnable on Forever. They are harmless (the
  slice hides) and are trimmed from `/idor audit` results.
