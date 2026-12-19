-- bag/Categories.lua: which idLibItemTable sets make up each consumable category, and how a
-- category ranks its items. bag/Collection.lua turns this into the "idor.bag" OPie action type.
--
-- A category is an ordered list of entries. An entry names one set (set=) or every set under a
-- prefix (prefix=, matched against lib:Sets()), the rank group its items get, and how a child is
-- used (use=: "item" by default, "weapon" applies it to the main hand or, with a modifier, the off
-- hand; "lure" applies it to the main hand, the fishing pole). An item in several sets of one
-- category takes the FIRST entry that lists it, so entry order is priority and group is sort rank.
--
-- Ranking (bag.Better): group ascending (conjured groups come first), then the set's value
-- descending (restore amount, tier, stat or skill, per set), then item id ascending. The plan asked
-- for requiredLevel as a tiebreak; required level is not in the runtime data and GetItemInfo is
-- not called in the hot path, so the set value is the primary key and the id the tiebreak.
--
-- Sets are pre-indexed once at load into id -> { {cat, id, group, value, use}, ... }: a rebuild
-- costs one table lookup per bag slot and never calls IterateSet.
local bag = {}
idOR.bag = bag

bag.ACTION = "idor.bag"
bag.DEFAULT_CAP = 12
bag.LIB = "idLibItemTable-1.0"

local ICON = "Interface/Icons/"

bag.CATEGORIES = {
  food = {
    name = "Food", icon = ICON .. "INV_Misc_Food_15",
    sets = {
      { set = "Consumable.Food.Edible.Basic.Conjured", group = 1 },
      -- buff food also restores health, so it is claimed before the plain-food sets (Q2: plain
      -- food first, buff food after, in one ring)
      { prefix = "Consumable.Food.Buff.", group = 3 },
      { set = "Consumable.Food.Edible.Basic.Non-Conjured", group = 2 },
      { set = "Consumable.Drink.Refreshment", group = 2 },
    },
  },
  water = {
    name = "Water", icon = ICON .. "INV_Drink_07",
    sets = {
      { set = "Consumable.Water.Conjured", group = 1 },
      { set = "Consumable.Water.Basic", group = 2 },
      { set = "Consumable.Drink.Refreshment", group = 2 },
    },
  },
  potions = {
    name = "Potions", icon = ICON .. "INV_Potion_54",
    sets = {
      { set = "Consumable.Cooldown.Stone.Health.Warlock", group = 1 },
      { set = "Consumable.Potion.Recovery.Healing.Basic", group = 2 },
      { set = "Consumable.Cooldown.Potion.Health.Basic", group = 2 },
      { set = "Consumable.Potion.Recovery.Rejuvenation", group = 2 },
      { set = "Consumable.Cooldown.Stone.Mana.Mana Stone", group = 3 },
      { set = "Consumable.Potion.Recovery.Mana.Basic", group = 4 },
      { set = "Consumable.Cooldown.Potion.Mana.Basic", group = 4 },
      { set = "Consumable.Potion.Recovery.Rage", group = 5 },
      { set = "Consumable.Potion.Utility", group = 6 },
    },
  },
  elixirs = {
    name = "Elixirs", icon = ICON .. "INV_Potion_25",
    sets = {
      { set = "Consumable.Flask", group = 1 },
      { set = "Consumable.Elixir", group = 2 },
    },
  },
  bandages = {
    name = "Bandages", icon = ICON .. "INV_Misc_Bandage_15",
    sets = {
      { set = "Consumable.Bandage.Basic", group = 1 },
    },
  },
  scrolls = {
    name = "Scrolls", icon = ICON .. "INV_Scroll_03",
    sets = {
      { set = "Consumable.Scroll.Stat", group = 1 },
      { set = "Consumable.Scroll.Rune", group = 2 },
      -- imbue scrolls enchant a weapon (spell effect 360, like poisons)
      { set = "Consumable.Scroll.Imbue", group = 3, use = "weapon" },
    },
  },
  weapon = {
    name = "Weapon Buffs", icon = ICON .. "INV_Stone_SharpeningStone_01",
    sets = {
      { set = "Consumable.Weapon Buff.Stone", group = 1, use = "weapon" },
      { set = "Consumable.Weapon Buff.Oil", group = 2, use = "weapon" },
      { set = "Consumable.Weapon Buff.Poison", group = 3, use = "weapon" },
      { set = "Consumable.Weapon Buff.Lure", group = 4, use = "lure" },
    },
  },
  poisons = {
    name = "Poisons", icon = ICON .. "Ability_Poisons",
    sets = {
      { set = "Consumable.Weapon Buff.Poison", group = 1, use = "weapon" },
    },
  },
}

-- The child macro for a weapon-applied item.
function bag.UseText(use, id)
  if use == "lure" then
    return "/use item:" .. id .. "\n/use 16"
  end
  return "/use item:" .. id .. "\n/use [nomod] 16; 17"
end

-- Sort comparator over index entries.
function bag.Better(a, b)
  if a.group ~= b.group then return a.group < b.group end
  if a.value ~= b.value then return a.value > b.value end
  return a.id < b.id
end

-- The set names an entry stands for, in lib:Sets() order (sorted).
function bag.EntrySets(entry, allSets)
  if entry.set then return { entry.set } end
  local out, p = {}, entry.prefix
  for _, name in ipairs(allSets) do
    if name:sub(1, #p) == p then out[#out + 1] = name end
  end
  return out
end

-- id -> { {cat=, id=, group=, value=, use=}, ... } (at most one entry per category).
function bag.BuildIndex(lib)
  local index = {}
  if not lib then return index end
  local all = lib:Sets()
  for cat, c in pairs(bag.CATEGORIES) do
    local claimed = {}
    for _, e in ipairs(c.sets) do
      for _, set in ipairs(bag.EntrySets(e, all)) do
        for id, value in lib:IterateSet(set) do
          if not claimed[id] then
            claimed[id] = true
            local hits = index[id]
            if not hits then hits = {}; index[id] = hits end
            hits[#hits + 1] = { cat = cat, id = id, group = e.group, value = tonumber(value) or 0, use = e.use or "item" }
          end
        end
      end
    end
  end
  return index
end

local lib = type(LibStub) == "table" and LibStub(bag.LIB, true)
if not lib then
  print("|cff33ff99idOPieRings|r: " .. bag.LIB .. " is missing; consumable rings stay empty.")
end
bag.index = bag.BuildIndex(lib)
