-- The item fields the ring and junk work needs: requiredLevel, deprecated and
-- useSpellCategory, and Forever's poison effect (360). Every row mirrors the
-- real one in wago.tools' CSV export for build 1.60.1.71037.
local dbc = dofile("tools/itemtable/sources/dbc.lua")
local validate = dofile("tools/itemtable/validate.lua")

local function tables()
  return {
    item = {
      { ID = "1113", ClassID = "0", SubclassID = "5" }, -- Conjured Bread
      { ID = "1072", ClassID = "0", SubclassID = "5" }, -- Full Moonshine
      { ID = "6947", ClassID = "0", SubclassID = "8" }, -- Instant Poison
      { ID = "12218", ClassID = "0", SubclassID = "5" }, -- Monster Omelet
    },
    itemSparse = {
      { ID = "1113", Display_lang = "Conjured Bread", Flags_0 = "2", RequiredLevel = "5", Stackable = "20" },
      { ID = "1072", Display_lang = "Full Moonshine", Flags_0 = "16", RequiredLevel = "0", Stackable = "20" },
      { ID = "6947", Display_lang = "Instant Poison", Flags_0 = "64", RequiredLevel = "20", Stackable = "20" },
      { ID = "12218", Display_lang = "Monster Omelet", Flags_0 = "0", RequiredLevel = "35", Stackable = "20" },
    },
    spell = {
      { ID = "434", Name_lang = "Food" }, { ID = "8679", Name_lang = "Instant Poison" },
      { ID = "18234", Name_lang = "Food" },
    },
    itemEffect = {
      { ParentItemID = "1113", SpellID = "434", TriggerType = "0", Charges = "-1", SpellCategoryID = "11" },
      { ParentItemID = "6947", SpellID = "8679", TriggerType = "0", Charges = "-1", SpellCategoryID = "0" },
      { ParentItemID = "12218", SpellID = "18234", TriggerType = "0", Charges = "-1", SpellCategoryID = "" },
    },
    spellEffect = {
      { SpellID = "434", EffectIndex = "0", Effect = "6", EffectAura = "84", EffectBasePoints = "61" },
      { SpellID = "8679", EffectIndex = "0", Effect = "360", EffectAura = "0", EffectBasePoints = "1800",
        EffectMiscValue_0 = "323" },
    },
  }
end

local function byId(doc)
  local out = {}
  for _, it in ipairs(doc.items) do out[it.id] = it end
  return out
end

describe("itemtable dbc model: level, deprecated, use category", function()
  local doc = dbc.toModel(tables(), { build = "test" })
  local items = byId(doc)

  it("reads RequiredLevel (Conjured Bread 1113 is level 5)", function()
    assert.are.equal(5, items[1113].requiredLevel)
    assert.are.equal(35, items[12218].requiredLevel)
  end)

  it("gives every item a requiredLevel, 0 when the client has none", function()
    assert.are.equal(0, items[1072].requiredLevel)
    local t = tables()
    t.itemSparse[1].RequiredLevel = nil
    assert.are.equal(0, byId(dbc.toModel(t, { build = "test" }))[1113].requiredLevel)
  end)

  it("reads the deprecated flag, Flags_0 & 0x10 (Full Moonshine 1072)", function()
    assert.is_true(items[1072].deprecated)
    assert.is_false(items[1113].deprecated)
    assert.is_false(items[6947].deprecated)
  end)

  it("keeps conjured beside deprecated (1113 is Flags_0 2)", function()
    assert.is_true(items[1113].conjured)
    assert.is_false(items[1072].conjured)
  end)

  it("reads a signed Flags_0 as the unsigned mask", function()
    local t = tables()
    t.itemSparse[2].Flags_0 = tostring(16 - 2 ^ 32) -- 0x10 printed as a negative int32
    assert.is_true(byId(dbc.toModel(t, { build = "test" }))[1072].deprecated)
  end)

  it("takes useSpellCategory from the use effect's SpellCategoryID, nil when 0 or empty", function()
    assert.are.equal(11, items[1113].useSpellCategory)
    assert.is_nil(items[6947].useSpellCategory)
    assert.is_nil(items[12218].useSpellCategory)
    assert.is_nil(items[1072].useSpellCategory)
  end)

  it("names Effect 360, Instant Poison 6947's temporary weapon enchant", function()
    assert.are.equal("ENCHANT_ITEM_TEMPORARY_2", dbc.EFFECT_NAME[360])
    local found
    for _, se in ipairs(doc.spellEffects) do
      if se.spellId == 8679 then found = se end
    end
    assert.is_not_nil(found)
    assert.are.equal("ENCHANT_ITEM_TEMPORARY_2", found.auraType)
    assert.are.equal("ENCHANT_ITEM_TEMPORARY_2", found.effect)
    assert.are.equal(323, found.miscValue)
  end)

  it("validates against the schema", function()
    local ok, problems = validate.validate(doc)
    assert.is_true(ok, problems and problems[1] and (problems[1].path .. ": " .. problems[1].message))
  end)
end)
