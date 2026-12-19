-- Warlock: demons, stones, then utility. Spell IDs are the lowest rank (OPie casts the highest
-- known); unknown spells hide.
-- Slice mnemonics are permanent (they are OPie slice tokens): never rename one.
local spell, ring = idOR.slice.spell, idOR.slice.ring
local LIMIT = "WARLOCK"

local function spells(list)
  local out = {}
  for i, s in ipairs(list) do out[i] = spell(s[1], s[2]) end
  return out
end

local main = { ring("WarlockDemons", "Demons"), ring("WarlockStones", "Stones") }
for _, s in ipairs(spells({
  { 698, "Summoning" },
  { 5697, "UnendingBreath" },
  { 132, "DetectInvisibility" },
  { 5500, "SenseDemons" },
  { 126, "EyeKilrogg" },
  { 710, "Banish" },
  { 5782, "Fear" },
  { 5484, "HowlTerror" },
  { 6789, "DeathCoil" },
  { 1098, "Subjugate" },
  { 403789, "Metamorphosis" },
})) do main[#main + 1] = s end
idOR.Ring({ key = "Warlock", name = "Warlock", limit = LIMIT, internal = true, v = 2, slices = main })

idOR.Ring({
  key = "WarlockDemons", name = "Demons", limit = LIMIT, internal = true,
  slices = spells({
    { 688, "Imp" },
    { 697, "Voidwalker" },
    { 712, "Succubus" },
    { 713, "Incubus" },
    { 691, "Felhunter" },
    { 1122, "Inferno" },
    { 18540, "RitualDoom" },
    { 445459, "ExplorerImp" },
    { 755, "HealthFunnel" },
  }),
})
idOR.Ring({
  key = "WarlockStones", name = "Stones", limit = LIMIT, internal = true,
  slices = spells({
    { 5699, "Healthstone" },
    { 693, "Soulstone" },
    { 2362, "Spellstone" },
    { 6366, "Firestone" },
  }),
})
