local R = _G.idUpkeep_UpkeepRules
local SPELL = {
  DEVOTION_AURA = 465,
  RETRIBUTION_AURA = 7294,
  CONCENTRATION_AURA = 19746,
  SHADOW_RESISTANCE_AURA = 19876,
  FROST_RESISTANCE_AURA = 19888,
  FIRE_RESISTANCE_AURA = 19891,
  SANCTITY_AURA = 20218,
  BLESSING_OF_MIGHT = 19740,
  BLESSING_OF_WISDOM = 19742,
  BLESSING_OF_KINGS = 20217,
  GREATER_BLESSING_OF_MIGHT = 25782,
  GREATER_BLESSING_OF_WISDOM = 25894,
  GREATER_BLESSING_OF_KINGS = 25898,
  RIGHTEOUS_FURY = 25780,
  HORN_OF_LORDAERON = 425600
}
local OTHER_AURAS = {
  SPELL.RETRIBUTION_AURA,
  SPELL.CONCENTRATION_AURA,
  SPELL.SHADOW_RESISTANCE_AURA,
  SPELL.FROST_RESISTANCE_AURA,
  SPELL.FIRE_RESISTANCE_AURA,
  SPELL.SANCTITY_AURA
}
local MIGHT_CLASSES = {
  WARRIOR = true,
  ROGUE = true
}
local WISDOM_ONLY_CLASSES = {
  PRIEST = true,
  MAGE = true,
  WARLOCK = true
}
local blessingFor
blessingFor = function(classToken, unitData)
  if MIGHT_CLASSES[classToken] then
    return "might"
  end
  if unitData and unitData.usesMana then
    return "wisdom"
  end
  return "might"
end
-- The blessings worth giving a unit, best first. Blessings of one kind from
-- two paladins do not stack, but different kinds do, so the engine walks this
-- list past whatever another paladin already put on the unit: a warrior with
-- somebody's Kings gets Might, a paladin with somebody's Wisdom gets Kings.
local blessingsFor
blessingsFor = function(classToken, unitData)
  if blessingFor(classToken, unitData) == "might" then
    return {
      "kings",
      "might"
    }
  end
  if WISDOM_ONLY_CLASSES[classToken] then
    return {
      "kings",
      "wisdom"
    }
  end
  return {
    "kings",
    "wisdom",
    "might"
  }
end
-- Righteous Fury only when tanking, which for a paladin means a shield in the
-- off hand. A healer with a shield can cancel it; a two-hander never gets it.
local holdsShield
holdsShield = function(snap)
  local oh = snap and snap.weapon and snap.weapon.oh
  return (oh and oh.isShield) == true
end
R.register("PALADIN", R.classRules({
  role = "hybrid",
  rules = {
    R.selfBuff(SPELL.DEVOTION_AURA, {
      label = "Aura",
      satisfiedBy = OTHER_AURAS
    }),
    R.selfBuff(SPELL.RIGHTEOUS_FURY, {
      when = holdsShield
    }),
    R.selfBuff(SPELL.HORN_OF_LORDAERON, {
      short = true,
      refresh = 30
    }),
    R.choiceBuff({
      label = "Blessing",
      priority = blessingsFor,
      choices = {
        {
          key = "kings",
          spells = SPELL.BLESSING_OF_KINGS,
          satisfiedBy = SPELL.GREATER_BLESSING_OF_KINGS
        },
        {
          key = "might",
          spells = SPELL.BLESSING_OF_MIGHT,
          satisfiedBy = SPELL.GREATER_BLESSING_OF_MIGHT
        },
        {
          key = "wisdom",
          spells = SPELL.BLESSING_OF_WISDOM,
          satisfiedBy = SPELL.GREATER_BLESSING_OF_WISDOM
        }
      }
    })
  }
}))
_G.idUpkeep_UpkeepClassPALADIN = {
  SPELL = SPELL,
  blessingFor = blessingFor,
  blessingsFor = blessingsFor,
  holdsShield = holdsShield
}
return SPELL
