-- Shaman: totems (the one depth-2 tree: Totems > Earth/Fire/Water/Air), weapon imbues, then
-- utility. Spell IDs are the lowest rank (OPie casts the highest known); unknown spells hide.
-- Slice mnemonics are permanent (they are OPie slice tokens): never rename one.
local spell, ring = idOR.slice.spell, idOR.slice.ring
local LIMIT = "SHAMAN"

local function spells(list)
  local out = {}
  for i, s in ipairs(list) do out[i] = spell(s[1], s[2]) end
  return out
end

local main = { ring("ShamanTotems", "Totems"), ring("ShamanImbues", "Imbues") }
for _, s in ipairs(spells({
  { 2645, "GhostWolf" },
  { 556, "AstralRecall" },
  { 2008, "AncestralSpirit" },
  { 546, "WaterWalking" },
  { 131, "WaterBreathing" },
  { 6196, "FarSight" },
  { 370, "Purge" },
  { 526, "CurePoison" },
  { 2870, "CureDisease" },
  { 324, "LightningShield" },
  { 408510, "WaterShield" },
  { 408514, "EarthShield" },
})) do main[#main + 1] = s end
idOR.Ring({ key = "Shaman", name = "Shaman", limit = LIMIT, internal = true, v = 2, slices = main })

local totems = {
  ring("ShamanEarth", "Earth"), ring("ShamanFire", "Fire"),
  ring("ShamanWater", "Water"), ring("ShamanAir", "Air"),
}
for _, s in ipairs(spells({
  { 66842, "CallElements" },
  { 36936, "TotemicRecall" },
})) do totems[#totems + 1] = s end
idOR.Ring({ key = "ShamanTotems", name = "Totems", limit = LIMIT, internal = true, v = 2, slices = totems })

-- Totem elements are game knowledge: the DBC has no element field.
idOR.Ring({
  key = "ShamanEarth", name = "Earth", limit = LIMIT, internal = true,
  slices = spells({
    { 2484, "Earthbind" },
    { 5730, "Stoneclaw" },
    { 8071, "Stoneskin" },
    { 8075, "StrengthEarth" },
    { 8143, "Tremor" },
  }),
})
idOR.Ring({
  key = "ShamanFire", name = "Fire", limit = LIMIT, internal = true,
  slices = spells({
    { 3599, "Searing" },
    { 8190, "Magma" },
    { 8227, "Flametongue" },
    { 8181, "FrostResistance" },
  }),
})
idOR.Ring({
  key = "ShamanWater", name = "Water", limit = LIMIT, internal = true,
  slices = spells({
    { 5394, "HealingStream" },
    { 5675, "ManaSpring" },
    { 8166, "PoisonCleansing" },
    { 8170, "DiseaseCleansing" },
    { 8184, "FireResistance" },
    { 16190, "ManaTide" },
  }),
})
idOR.Ring({
  key = "ShamanAir", name = "Air", limit = LIMIT, internal = true,
  slices = spells({
    { 8177, "Grounding" },
    { 10595, "NatureResistance" },
    { 8512, "Windfury" },
    { 8835, "GraceAir" },
    { 15107, "Windwall" },
    { 6495, "Sentry" },
  }),
})

idOR.Ring({
  key = "ShamanImbues", name = "Imbues", limit = LIMIT, internal = true,
  slices = spells({
    { 8017, "Rockbiter" },
    { 8024, "Flametongue" },
    { 8033, "Frostbrand" },
    { 8232, "Windfury" },
  }),
})
