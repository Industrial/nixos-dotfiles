-- Consumables: the best food, water, potion and bandage in the bags, then one sub-ring per category.
-- Every bag slice is an embedded idor.bag collection (bag/Collection.lua), so the rings follow the
-- bags and an empty category shows nothing.
local bagSlice, ring = idOR.slice.bag, idOR.slice.ring
local CAP = idOR.bag.DEFAULT_CAP

-- key, display name, category
local SUB = {
  { "ConsumablesFood", "Food", "food" },
  { "ConsumablesWater", "Water", "water" },
  { "ConsumablesPotions", "Potions", "potions" },
  { "ConsumablesElixirs", "Elixirs", "elixirs" },
  { "ConsumablesBandages", "Bandages", "bandages" },
  { "ConsumablesScrolls", "Scrolls", "scrolls" },
  { "ConsumablesWeaponBuffs", "Weapon Buffs", "weapon" },
}

local slices = {
  bagSlice("food", 1, "BestFood", { embed = true }),
  bagSlice("water", 1, "BestWater", { embed = true }),
  bagSlice("potions", 1, "BestPotion", { embed = true }),
  bagSlice("bandages", 1, "BestBandage", { embed = true }),
}
for _, s in ipairs(SUB) do
  slices[#slices + 1] = ring(s[1], (s[2]:gsub(" ", "")))
end

idOR.Ring({ key = "Consumables", name = "Consumables", v = 2, slices = slices })

for _, s in ipairs(SUB) do
  idOR.Ring({
    key = s[1], name = s[2], internal = true,
    slices = { bagSlice(s[3], CAP, "Items", { embed = true }) },
  })
end

-- Rogue poisons: the Rogue class ring (a class-ring leaf) nests this with
-- idOR.slice.ring("RoguePoisons", "Poisons").
idOR.Ring({
  key = "RoguePoisons", name = "Poisons", limit = "ROGUE", internal = true,
  slices = { bagSlice("poisons", CAP, "Items", { embed = true }) },
})
