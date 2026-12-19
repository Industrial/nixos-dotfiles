-- Mage: teleports, portals, conjures, then utility. Spell IDs are the lowest rank (OPie casts the
-- highest known); unknown spells hide. Teleports and portals carry no faction show=: the other
-- faction's spells are unknown and hidden anyway.
-- Slice mnemonics are permanent (they are OPie slice tokens): never rename one.
-- "MageTeleports" is also nested by the generic Travel ring: keep the key.
local spell, ring = idOR.slice.spell, idOR.slice.ring
local LIMIT = "MAGE"

local function spells(list)
  local out = {}
  for i, s in ipairs(list) do out[i] = spell(s[1], s[2]) end
  return out
end

local main = {
  ring("MageTeleports", "Teleports"), ring("MagePortals", "Portals"), ring("MageConjures", "Conjures"),
}
for _, s in ipairs(spells({
  { 1459, "ArcaneIntellect" },
  { 23028, "ArcaneBrilliance" },
  { 1008, "AmplifyMagic" },
  { 604, "DampenMagic" },
  { 130, "SlowFall" },
  { 475, "RemoveCurse" },
  { 118, "Polymorph" },
  { 1953, "Blink" },
  { 11958, "IceBlock" },
  { 12051, "Evocation" },
})) do main[#main + 1] = s end
idOR.Ring({ key = "Mage", name = "Mage", limit = LIMIT, internal = true, v = 2, slices = main })

idOR.Ring({
  key = "MageTeleports", name = "Teleports", limit = LIMIT, internal = true,
  slices = spells({
    { 3561, "Stormwind" },
    { 3562, "Ironforge" },
    { 3565, "Darnassus" },
    { 3567, "Orgrimmar" },
    { 3563, "Undercity" },
    { 3566, "ThunderBluff" },
    { 1297659, "Dalaran" },
  }),
})
idOR.Ring({
  key = "MagePortals", name = "Portals", limit = LIMIT, internal = true,
  slices = spells({
    { 10059, "Stormwind" },
    { 11416, "Ironforge" },
    { 11419, "Darnassus" },
    { 11417, "Orgrimmar" },
    { 11418, "Undercity" },
    { 11420, "ThunderBluff" },
  }),
})
idOR.Ring({
  key = "MageConjures", name = "Conjures", limit = LIMIT, internal = true,
  slices = spells({
    { 587, "Food" },
    { 5504, "Water" },
    { 759, "Agate" },
    { 3552, "Jade" },
    { 10053, "Citrine" },
    { 10054, "Ruby" },
  }),
})
