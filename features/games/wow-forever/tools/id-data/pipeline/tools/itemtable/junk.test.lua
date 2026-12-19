local junk = dofile("tools/itemtable/junk.lua")
local classify = dofile("tools/itemtable/classify.lua")

local function item(id, name, deprecated)
  return { id = id, name = name, class = "Consumable", deprecated = deprecated or false }
end

describe("itemtable junk", function()
  it("is true for the client's deprecated flag, whatever the name", function()
    assert.is_true(junk.isJunk(item(1072, "Full Moonshine", true)))
    assert.is_true(junk.isJunk(item(1119, "Bottled Spirits", true)))
  end)

  it("is true for the names that leak into sets today", function()
    assert.is_true(junk.isJunk(item(1165, "Test Food")))
    assert.is_true(junk.isJunk(item(215126, "UNUSED Flask")))
    assert.is_true(junk.isJunk(item(761, "Deprecated Elwynn Trout")))
  end)

  it("matches every alternative of the name rule", function()
    for _, name in ipairs({
      "Deprecated Thing", "DEPRECATED Thing", "Potion TEST", "TEST", "Potion (TEST)", "Test Potion",
      "Item for Testing", "Old Test (DELETE ME)", "[PH] Elixir", "Flask [DEP]", "[DNT] Scroll",
      "UNUSED Flask", "QA Mana Potion", "Eric Test Potion", "Promotion Test Gift", "Runecarving Test Item",
    }) do
      assert.is_not_nil(junk.nameMatch(name), name)
    end
  end)

  it("is false for real items whose names merely contain the letters", function()
    assert.is_false(junk.isJunk(item(12218, "Monster Omelet")))
    assert.is_false(junk.isJunk(item(4457, "Barbecued Buzzard Wing")))
    assert.is_false(junk.isJunk(item(250351, "Elixir of the Grizzly")))
    for _, name in ipairs({ "Contest Winner Tabard", "TESTAMENT", "Latest Potion", "Tested Brew", "Squall Ale" }) do
      assert.is_nil(junk.nameMatch(name), name)
    end
  end)

  it("is case-sensitive, like the research regex", function()
    assert.is_nil(junk.nameMatch("deprecated brew"))
    assert.is_nil(junk.nameMatch("test potion"))
  end)

  it("tolerates an item without a name", function()
    assert.is_false(junk.isJunk({ id = 1 }))
    assert.is_false(junk.isJunk(nil))
  end)
end)

describe("classify drops junk before set matching", function()
  local doc = {
    items = { item(1, "Good Bread"), item(2, "Test Food"), item(3, "Old Bread", true) },
    itemEffects = {},
    spells = {},
    spellEffects = {},
  }
  local rules = {
    scope = function(it) return it.class == "Consumable" end,
    junk = junk.isJunk,
    junkReason = junk.REASON,
    sets = { ["Consumable.Food"] = { predicate = function() return 1 end } },
    overrides = { [3] = { sets = { "Consumable.Food" } } },
    exclusions = {},
  }

  it("keeps junk out of every set, overrides included, and counts it excluded", function()
    local result = classify.run(doc, rules)
    assert.are.same({ [1] = 1 }, result.sets["Consumable.Food"])
    assert.are.equal(junk.REASON, result.excluded[2])
    assert.are.equal(junk.REASON, result.excluded[3])
    assert.are.equal(0, #result.unclassified)
  end)

  it("applies no junk filter when the rules name none", function()
    local plain = {}
    for k, v in pairs(rules) do plain[k] = v end
    plain.junk = nil
    local result = classify.run(doc, plain)
    assert.is_not_nil(result.sets["Consumable.Food"][2])
  end)
end)

describe("consumable rules carry the junk filter", function()
  it("names a junk predicate that drops deprecated and test items", function()
    local rules = dofile("tools/itemtable/rules/consumable.lua")
    assert.is_function(rules.junk)
    assert.are.equal(junk.REASON, rules.junkReason)
    assert.is_true(rules.junk(item(1165, "Test Food")))
    assert.is_true(rules.junk(item(1072, "Full Moonshine", true)))
    assert.is_false(rules.junk(item(12218, "Monster Omelet")))
  end)
end)
