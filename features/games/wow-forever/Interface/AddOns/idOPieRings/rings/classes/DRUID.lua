-- Druid: shapeshift forms, then utility. Spell IDs are the lowest rank (OPie casts the highest
-- known); unknown spells hide.
-- Slice mnemonics are permanent (they are OPie slice tokens): never rename one.
local spell, ring = idOR.slice.spell, idOR.slice.ring
local LIMIT = "DRUID"

local function spells(list)
  local out = {}
  for i, s in ipairs(list) do out[i] = spell(s[1], s[2]) end
  return out
end

local main = { ring("DruidShapeshiftForms", "ShapeshiftForms") }
for _, s in ipairs(spells({
  { 20484, "Rebirth" },
  { 437138, "Revive" },
  { 18960, "Moonglade" },
  { 29166, "Innervate" },
  { 1126, "MarkWild" },
  { 21849, "GiftWild" },
  { 467, "Thorns" },
  { 2782, "RemoveCurse" },
  { 2893, "AbolishPoison" },
  { 2637, "Hibernate" },
  { 2908, "SootheAnimal" },
  { 5225, "TrackHumanoids" },
  { 22812, "Barkskin" },
})) do main[#main + 1] = s end
idOR.Ring({ key = "Druid", name = "Druid", limit = LIMIT, internal = true, v = 2, slices = main })

idOR.Ring({
  key = "DruidShapeshiftForms", name = "ShapeshiftForms", limit = LIMIT, internal = true,
  slices = spells({
    { 5487, "Bear" },
    { 9634, "DireBear" },
    { 768, "Cat" },
    { 783, "Travel" },
    { 1066, "Aquatic" },
    { 24858, "Moonkin" },
    { 5215, "Prowl" },
  }),
})
