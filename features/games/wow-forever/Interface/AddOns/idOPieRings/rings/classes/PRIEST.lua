-- Priest: utility and crowd control, with the buffs as a little sub-ring (lowest-rank spell IDs;
-- OPie casts the highest known rank and hides unknown spells). Mnemonics are permanent slice
-- tokens (D1).
local spell, ring = idOR.slice.spell, idOR.slice.ring

idOR.Ring({
  key = "Priest", name = "Priest", limit = "PRIEST", internal = true, v = 2,
  slices = {
    ring("PriestBuffs", "Buffs"),
    spell(2006, "Resurrection"),
    spell(15473, "Shadowform"),
    spell(586, "Fade"),
    spell(1706, "Levitate"),
    spell(605, "MindControl"),
    spell(9484, "ShackleUndead"),
    spell(8122, "PsychicScream"),
    spell(453, "MindSoothe"),
    spell(2096, "MindVision"),
    spell(527, "DispelMagic"),
    spell(552, "AbolishDisease"),
  },
})

idOR.Ring({
  key = "PriestBuffs", name = "Buffs", limit = "PRIEST", internal = true,
  slices = {
    spell(1243, "PowerWordFortitude"),
    spell(21562, "PrayerOfFortitude"),
    spell(14752, "DivineSpirit"),
    spell(27681, "PrayerOfSpirit"),
    spell(976, "ShadowProtection"),
    spell(27683, "PrayerOfShadowProtection"),
    spell(588, "InnerFire"),
    spell(6346, "FearWard"),
  },
})
