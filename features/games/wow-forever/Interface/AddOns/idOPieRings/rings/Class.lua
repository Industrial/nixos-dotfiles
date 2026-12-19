-- Class: one ring, one binding, on every character. It embeds all nine class rings; OPie syncs a
-- class ring only on its own class (limit, CustomRings.lua:16-21), so the other eight slices have
-- no action and drop out (OPieCore.lua:48-51, CustomRings.lua:311-319). What is left is the
-- current class's ring, flattened in, its families shown as little sub-rings.
local ring = idOR.slice.ring

idOR.Ring({
  key = "Class", name = "Class",
  slices = {
    ring("Druid", "Druid", { embed = true }),
    ring("Hunter", "Hunter", { embed = true }),
    ring("Mage", "Mage", { embed = true }),
    ring("Paladin", "Paladin", { embed = true }),
    ring("Priest", "Priest", { embed = true }),
    ring("Rogue", "Rogue", { embed = true }),
    ring("Shaman", "Shaman", { embed = true }),
    ring("Warlock", "Warlock", { embed = true }),
    ring("Warrior", "Warrior", { embed = true }),
  },
})
