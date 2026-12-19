-- The consumable sets idOPieRings and idUpkeep read: the rules on probes, and
-- the GENERATED data (idLibItemTable/data/Consumable.lua) as a witness that a
-- regeneration kept what the rules promise for build 1.60.1.71037.
local classify = dofile("tools/itemtable/classify.lua")
local rules = dofile("tools/itemtable/rules/consumable.lua")
local DATA = "../../../Interface/AddOns/idLibItemTable/data/Consumable.lua"

-- One probe consumable; `effects` are spell effect rows for its use spell.
local probe = function(item, effects, duration, extraDoc)
  local doc = dofile("tools/itemtable/fixtures.lua")
  item.id, item.class, item.name = 90300, "Consumable", item.name or "FIXTURE Probe"
  doc.items[#doc.items + 1] = item
  doc.spells[#doc.spells + 1] = { id = 91300, name = "FIXTURE Probe", duration = duration }
  doc.itemEffects[#doc.itemEffects + 1] = { itemId = 90300, spellId = 91300, trigger = "use", cooldownCategory = item.category }
  for i, e in ipairs(effects) do
    e.spellId, e.index = 91300, e.index or i
    doc.spellEffects[#doc.spellEffects + 1] = e
  end
  if extraDoc then extraDoc(doc) end
  local r = classify.run(doc, rules)
  local inSets = { }
  for name, members in pairs(r.sets) do
    if members[90300] then inSets[#inSets + 1] = name end
  end
  table.sort(inSets)
  return inSets, r
end

describe("consumable sets on probes", function()
  it("files a rage potion as rage, never as mana", function()
    local sets = probe({ subclass = "Potion" }, { { auraType = "ENERGIZE", miscValue = 1, amount = 300 } })
    assert.are.same({ "Consumable.Potion.Recovery.Rage" }, sets)
  end)
  it("files a rejuvenation potion as healing, mana and rejuvenation", function()
    local sets = probe({ subclass = "Potion" }, {
      { auraType = "ENERGIZE", miscValue = 0, amount = 120 }, { auraType = "HEAL", amount = 120 } })
    assert.are.same({ "Consumable.Potion.Recovery.Healing.Basic", "Consumable.Potion.Recovery.Mana.Basic",
                      "Consumable.Potion.Recovery.Rejuvenation" }, sets)
  end)
  it("keeps a sleep potion (aura 85 on a Potion) out of water; it is a utility potion", function()
    local sets = probe({ subclass = "Potion" }, {
      { auraType = "12" }, { auraType = "PERIODIC_HEAL", amount = 300 }, { auraType = "PERIODIC_ENERGIZE", amount = 300 } }, 12000)
    assert.are.same({ "Consumable.Potion.Utility" }, sets)
  end)
  it("keeps a 30-minute mana regen scroll out of water", function()
    local sets = probe({ subclass = "Other" }, { { auraType = "PERIODIC_ENERGIZE", amount = 8 } }, 1800000)
    for _, name in ipairs(sets) do assert.are_not.equal("Consumable.Water.Basic", name) end
  end)
  it("keeps a drink that buffs max health out of water (Scroll of Overwhelming Power)", function()
    local sets = probe({ subclass = "Other" }, {
      { auraType = "MOD_INCREASE_HEALTH", amount = 300, index = 101 }, { auraType = "PERIODIC_ENERGIZE", amount = 10, index = 102 } })
    for _, name in ipairs(sets) do assert.are_not.equal("Consumable.Water.Basic", name) end
  end)
  it("files a ration (eat and drink one trigger down) as refreshment and water", function()
    local sets = probe({ subclass = "Other" }, {
      { index = 1 }, { auraType = "PERIODIC_HEAL", amount = 358, index = 101 },
      { index = 2 }, { auraType = "PERIODIC_ENERGIZE", amount = 735, index = 111 } })
    assert.are.same({ "Consumable.Drink.Refreshment", "Consumable.Water.Basic" }, sets)
  end)
  it("lets a drink on a foreign cooldown (the healthstone's) be no water", function()
    local sets = probe({ subclass = "Other", category = 77 }, {
      { auraType = "PERIODIC_HEAL", amount = 60 }, { auraType = "PERIODIC_ENERGIZE", amount = 60 } }, 10000)
    assert.are.same({ }, sets)
  end)
  it("files an Effect 360 poison and a lure by their enchant kind", function()
    assert.are.same({ "Consumable.Weapon Buff.Poison" }, (probe({ subclass = "Other", requiredLevel = 20 },
      { { auraType = "ENCHANT_ITEM_TEMPORARY_2", enchantKind = "POISON", amount = 1800 } })))
    local sets, r = probe({ subclass = "Other" }, { { auraType = "ENCHANT_HELD_ITEM", enchantKind = "LURE", amount = 75 } })
    assert.are.same({ "Consumable.Weapon Buff.Lure" }, sets)
    assert.are.equal(75, r.sets["Consumable.Weapon Buff.Lure"][90300])
  end)
  it("takes a stone the enchant does not name by the item's own name", function()
    local sets = probe({ subclass = "Other", name = "FIXTURE Elemental Sharpening Stone", ilvl = 60 },
      { { auraType = "ENCHANT_HELD_ITEM", enchantKind = "OTHER", amount = 0 } })
    assert.are.same({ "Consumable.Weapon Buff.Stone" }, sets)
  end)
  it("splits elixir from flask by the two-hour line", function()
    assert.are.same({ "Consumable.Buff.Agility.Self", "Consumable.Elixir" },
      (probe({ subclass = "Elixir" }, { { auraType = "MOD_STAT", statType = "AGILITY", amount = 8 } }, 3600000)))
    local flask = probe({ subclass = "Flask" }, { { auraType = "MOD_INCREASE_HEALTH", amount = 1200 } }, 7200000)
    assert.are.same({ "Consumable.Buff.Health.Flask", "Consumable.Flask" }, flask)
  end)
  it("leaves a potion with a NEW aura name unclassified, not utility", function()
    local sets, r = probe({ subclass = "Potion" }, { { auraType = "SOMETHING_NEW" } }, 10000)
    assert.are.same({ }, sets)
    assert.are.same({ 90300 }, r.unclassified)
  end)
end)

describe("generated consumable data (build 1.60.1.71037)", function()
  local data
  setup(function()
    local captured
    local saved = _G.LibStub
    _G.LibStub = function() return { AddData = function(_, _, _, sets) captured = sets end } end
    dofile(DATA)
    _G.LibStub = saved
    data = { }
    for name, encoded in pairs(captured) do
      data[name] = { }
      for id, value in encoded:gmatch("(%d+):?([^,]*)") do data[name][tonumber(id)] = tonumber(value) or 1 end
    end
  end)
  local has = function(set, ids)
    local missing = { }
    for _, id in ipairs(ids) do
      if not (data[set] and data[set][id]) then missing[#missing + 1] = id end
    end
    assert.are.same({ }, missing, set .. " lacks these")
  end
  local lacks = function(set, ids)
    local present = { }
    for _, id in ipairs(ids) do
      if data[set] and data[set][id] then present[#present + 1] = id end
    end
    assert.are.same({ }, present, set .. " should not hold these")
  end

  it("keeps elixirs, sleep potions, scrolls and foreign cooldowns out of Water.Basic", function()
    lacks("Consumable.Water.Basic", { 20007, 250336, 250339, 250340, 250341, 211953, 228227, 213564, 12190, 20002, 1401 })
  end)
  it("keeps rage out of Mana.Basic and a 20 s burst out of Strength.Self", function()
    lacks("Consumable.Potion.Recovery.Mana.Basic", { 5631, 5633, 13442 })
    lacks("Consumable.Buff.Strength.Self", { 13442 })
    has("Consumable.Potion.Recovery.Rage", { 5631, 5633, 13442 })
    has("Consumable.Potion.Recovery.Rejuvenation", { 2456, 18253, 9144, 274935 })
  end)
  it("has the mage's food and water in the conjured sets", function()
    has("Consumable.Water.Conjured", { 5350, 2288, 2136, 3772, 8077, 8078, 8079 })
    has("Consumable.Food.Edible.Basic.Conjured", { 1113, 1114, 1487, 5349, 8075, 8076, 22895 })
  end)
  it("lands the misfiled (subclass Other) foods and drinks in a food or water set", function()
    local stray = { }
    for _, id in ipairs({ 5845, 6458, 11950, 13813, 19318, 23161, 23175, 206177, 232436, 232438,
                          238637, 238638, 238639, 240945, 251917 }) do
      if not (data["Consumable.Food.Edible.Basic.Non-Conjured"][id] or data["Consumable.Water.Basic"][id]) then
        stray[#stray + 1] = id
      end
    end
    assert.are.same({ }, stray)
  end)
  it("holds the new sets' anchor items", function()
    has("Consumable.Drink.Refreshment", { 3448, 13724, 19301, 20031, 262433, 23176, 19060, 19061, 19062,
                                          20062, 20063, 20064, 20222, 20227, 272053, 272055 })
    has("Consumable.Potion.Utility", { 2459, 5634, 20008, 6048, 4623, 9172, 3387, 9030, 13462, 2633, 6372,
                                       250932, 250949 })
    has("Consumable.Weapon Buff.Poison", { 6947, 2892, 3775, 5237, 10918, 217345, 226374 })
    has("Consumable.Weapon Buff.Lure", { 6529, 6530, 6532, 6533, 6811, 7307, 268880, 291005 })
    has("Consumable.Weapon Buff.Stone", { 2862, 3239, 18262, 23122, 287980 })
    has("Consumable.Weapon Buff.Oil", { 20744, 20745, 23123, 3824, 3829 })
    has("Consumable.Scroll.Imbue", { 274947, 277503 })
    has("Consumable.Scroll.Rune", { 211780, 281018 })
    has("Consumable.Scroll.Stat", { 954, 10310, 3013, 10305 })
    has("Consumable.Flask", { 13510, 13506, 274273 })
    lacks("Consumable.Weapon Buff.Poison", { 8681, 212559 })
  end)
  it("sizes every new set within 30% of the DBC research estimate", function()
    local ESTIMATE = {
      ["Consumable.Drink.Refreshment"] = 21, ["Consumable.Potion.Recovery.Rage"] = 3,
      ["Consumable.Potion.Recovery.Rejuvenation"] = 4, ["Consumable.Potion.Utility"] = 66,
      ["Consumable.Elixir"] = 80, ["Consumable.Flask"] = 9, ["Consumable.Scroll.Stat"] = 24,
      ["Consumable.Scroll.Rune"] = 17, ["Consumable.Scroll.Imbue"] = 16,
      ["Consumable.Weapon Buff.Stone"] = 14, ["Consumable.Weapon Buff.Oil"] = 10,
      ["Consumable.Weapon Buff.Poison"] = 25, ["Consumable.Weapon Buff.Lure"] = 8,
    }
    local names, off = { }, { }
    for name in pairs(ESTIMATE) do names[#names + 1] = name end
    table.sort(names)
    for _, name in ipairs(names) do
      local n = 0
      for _ in pairs(data[name] or { }) do n = n + 1 end
      print(("  %-42s %3d (estimate %d)"):format(name, n, ESTIMATE[name]))
      if math.abs(n - ESTIMATE[name]) > 0.3 * ESTIMATE[name] then off[#off + 1] = name end
    end
    assert.are.same({ }, off)
  end)
end)
