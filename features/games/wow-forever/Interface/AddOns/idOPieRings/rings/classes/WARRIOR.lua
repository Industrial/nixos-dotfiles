-- Warrior: shouts and cooldowns, with the stances as a little sub-ring (lowest-rank spell IDs; OPie
-- casts the highest known rank and hides unknown spells). Mnemonics are permanent slice tokens (D1).
local spell, ring = idOR.slice.spell, idOR.slice.ring

idOR.Ring({
  key = "Warrior", name = "Warrior", limit = "WARRIOR", internal = true, v = 2,
  slices = {
    ring("WarriorStances", "Stances"),
    spell(5242, "BattleShout"),
    spell(403215, "CommandingShout"),
    spell(1161, "ChallengingShout"),
    spell(5246, "IntimidatingShout"),
    spell(871, "ShieldWall"),
    spell(12975, "LastStand"),
    spell(20230, "Retaliation"),
    spell(1719, "Recklessness"),
    spell(18499, "BerserkerRage"),
    spell(2687, "Bloodrage"),
    spell(355, "Taunt"),
  },
})

idOR.Ring({
  key = "WarriorStances", name = "Stances", limit = "WARRIOR", internal = true,
  slices = {
    spell(2457, "BattleStance"),
    spell(71, "DefensiveStance"),
    spell(2458, "BerserkerStance"),
  },
})
