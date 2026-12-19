-- Paladin: utility and cooldowns, with auras and blessings as little sub-rings (lowest-rank spell
-- IDs; OPie casts the highest known rank and hides unknown spells). Mnemonics are permanent slice
-- tokens (D1). Salvation, Light, Sanctuary and Sanctity Aura are absent from this build.
local spell, ring = idOR.slice.spell, idOR.slice.ring

idOR.Ring({
  key = "Paladin", name = "Paladin", limit = "PALADIN", internal = true, v = 2,
  slices = {
    ring("PaladinAuras", "Auras"),
    ring("PaladinBlessings", "Blessings"),
    spell(7328, "Redemption"),
    spell(633, "LayOnHands"),
    spell(19752, "DivineIntervention"),
    spell(642, "DivineShield"),
    spell(498, "DivineProtection"),
    spell(853, "HammerOfJustice"),
    spell(20066, "Repentance"),
    spell(2878, "TurnUndead"),
    spell(4987, "Cleanse"),
    spell(25780, "RighteousFury"),
    spell(5502, "SenseUndead"),
  },
})

idOR.Ring({
  key = "PaladinAuras", name = "Auras", limit = "PALADIN", internal = true,
  slices = {
    spell(465, "DevotionAura"),
    spell(7294, "RetributionAura"),
    spell(19746, "ConcentrationAura"),
    spell(19876, "ShadowResistanceAura"),
    spell(19888, "FrostResistanceAura"),
    spell(19891, "FireResistanceAura"),
  },
})

idOR.Ring({
  key = "PaladinBlessings", name = "Blessings", limit = "PALADIN", internal = true,
  slices = {
    spell(19740, "BlessingOfMight"),
    spell(19742, "BlessingOfWisdom"),
    spell(20217, "BlessingOfKings"),
    spell(1044, "BlessingOfFreedom"),
    spell(1022, "BlessingOfProtection"),
    spell(6940, "BlessingOfSacrifice"),
    spell(25782, "GreaterBlessingOfMight"),
    spell(25894, "GreaterBlessingOfWisdom"),
    spell(25898, "GreaterBlessingOfKings"),
  },
})
