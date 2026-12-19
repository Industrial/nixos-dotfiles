-- Rogue: utility (lowest-rank spell IDs; OPie casts the highest known rank and hides unknown
-- spells), with the poisons as a little sub-ring. The RoguePoisons ring (a bag collection of the
-- poisons in the bags) is defined in rings/Consumables.lua. Mnemonics are permanent slice tokens (D1).
local spell, ring = idOR.slice.spell, idOR.slice.ring

idOR.Ring({
  key = "Rogue", name = "Rogue", limit = "ROGUE", internal = true, v = 2,
  slices = {
    ring("RoguePoisons", "Poisons"),
    spell(1784, "Stealth"),
    spell(1856, "Vanish"),
    spell(2983, "Sprint"),
    spell(5277, "Evasion"),
    spell(2070, "Sap"),
    spell(2094, "Blind"),
    spell(1725, "Distract"),
    spell(921, "PickPocket"),
    spell(1804, "PickLock"),
    spell(2836, "DetectTraps"),
    spell(1842, "DisarmTrap"),
  },
})
