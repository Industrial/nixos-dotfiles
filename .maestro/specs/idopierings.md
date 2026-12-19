---
title: idOPieRings — OPie ring pack for WoW Forever
slug: idopierings
mode: heavy
work_type: new-spec
risk_class: medium
version: 1
acceptance_criteria:
  - "A new addon features/games/wow-forever/Interface/AddOns/idOPieRings (Interface 16001, Dependencies: OPie, idLibItemTable) loads on WoW Forever with no Lua error and registers every ring through OPie.CustomRings:AddDefaultRing before PLAYER_LOGIN, each with v=1, an idOR-prefixed internal name, and globally unique sliceTokens matching ^[A-Za-z][A-Za-z0-9_=/]*$"
  - "Consumables ring with sub-rings Food (incl. conjured mage food), Water (incl. conjured mage water), Potions, Elixirs (incl. flasks), Bandages, plus Scrolls and Weapon Buffs; each sub-ring shows only items in the player's bags, best item first (conjured, then restore/buff value, then required level), capped at 12 slices, and updates after a bag change out of combat"
  - "One class ring per class (Warrior, Paladin, Hunter, Rogue, Priest, Shaman, Mage, Warlock, Druid), limit=<CLASS>, holding that class's utility spells, with sub-rings where the class has a family (Druid ShapeshiftForms, Warrior Stances, Paladin Auras + Blessings, Hunter Aspects + Pet + Tracking + Traps, Shaman Totems with Earth/Fire/Water/Air, Mage Teleports + Portals + Conjures, Warlock Demons + Stones); spells the character does not know are hidden by OPie"
  - "Every spell ID shipped exists in build 1.60.1.71037 SpellName and belongs to that class's skill lines (or the mount line 777), proven by a busted test against a committed DBC-derived fixture"
  - "A MicroMenu ring of OPie uipanel slices for every panel OPie supports on CI_4E (character, spellbook, talents, quests, groupfinder, collections, guild, map, social, calendar, options, macro, gamemenu, legacy)"
  - "Generic tool rings: Travel (hearthstone + class teleport/recall spells, faction-correct), Mounts (random favourite + class mount spells + travel forms), Pet (generic pet commands for any pet class)"
  - "idLibItemTable sets are corrected (Water.Basic without elixirs/scrolls/sleep potions, Mana.Basic without Rage potions, Strength.Self without Mighty Rage Potion, no deprecated/test items) and extended (Drink.Refreshment, Potion.Recovery.Rage/Rejuvenation, Potion.Utility, Elixir, Flask, Scroll, Weapon Buff stone/oil/poison/lure); idUpkeep's busted suite still passes"
  - "busted suites for idOPieRings and the id-data pipeline pass via `nix shell nixpkgs#lua5_1 nixpkgs#lua51Packages.busted -c …`"
non_goals:
  - "Modifying OPie itself (third-party, all rights reserved) or its SavedVariables files"
  - "Duplicating OPie's built-in rings that already work on Forever: Target Markers, World Markers, Trade Skills, Quest Items, Minimap Tracking"
  - "{{mount:ground}}/{{mount:air}} macro tokens (no-op on Forever); extrabutton, zoneability, specset, housing slices (not on CI_4E)"
  - "Per-character or per-spec ring customisation UI of our own; users edit rings in OPie's editor"
  - "Outfitter/equipment-set rings (opie.eqset2 already covers equipment sets)"
  - "Live in-game verification by an agent; it is a human checkpoint"
dependencies: []
sources:
  - "/home/tom/Games/wow-addons/OPie (8.10.6a): CustomRings.lua:16-21,246-264,328-343,401-436,467-477,553-597,646-657; Libs/ActionBook/ActionBook.lua:276-294,729-819,896-902; Handlers.lua:369-426,541-561,1646-1872; Bundle/QuestItems.lua:292-416; Bundle/Editable.lua:7-81"
  - "townlong-yak OPie guide, macros, extended-conditionals and slice-token pages; 8.10 release notes"
  - "DBC build 1.60.1.71037 (.tmp/dbc-raw: SpellName, SkillLineAbility, SpellEffect, Item, ItemSparse, ItemEffect)"
  - "features/games/wow-forever/tools/id-data/pipeline/tools/itemtable/rules/consumable.lua; idUpkeep upkeep/Rules.lua:370-406"
---

# idOPieRings — OPie ring pack for WoW Forever

OPie's own class and travel rings are MODERN-only (`Bundle/Editable.lua:81` returns before them), so on
Forever a player gets markers, trade skills and quest items and nothing else. idOPieRings fills that gap
with coded default rings: consumables that track the bags, a utility ring per class, a micro menu and
generic travel, mount and pet rings. Rings are registered as OPie *defaults*: they appear on every
character, stay editable in OPie's editor, and "Restore defaults" brings them back.

See `.maestro/missions/idopierings.plan.md` for the hierarchical plan.
