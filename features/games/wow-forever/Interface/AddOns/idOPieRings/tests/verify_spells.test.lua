-- verify_spells.lua against the real idLibSpellTable data (build 1.60.1.71037),
-- loaded by the helper: the spec's spot checks, then each failure mode.
local here = (debug.getinfo(1, "S").source:match("^@(.*[/\\])") or "./")
local verify = dofile(here .. "verify_spells.lua")

describe("idLibSpellTable as the helper loads it", function()
  local lib = idORTest.spellTable()

  it("is the real generated data", function()
    assert.are.equal("1.60.1.71037", lib:Manifest().build)
    assert.is_true(lib:Manifest().domains.SpellCatalog.sets > 90)
  end)

  it("is the library the addon sandbox sees", function()
    local env = idORTest.load()
    assert.are.equal(lib, env.LibStub("idLibSpellTable-1.0"))
    assert.is_not_nil(env.LibStub("idLibItemTable-1.0"))
  end)

  it("has the druid spells", function()
    for _, id in ipairs({ 20484, 437138, 18960 }) do -- Rebirth, Revive, Teleport: Moonglade
      assert.is_not_nil(lib:SpellInSet(id, "Spell.Class.DRUID"), id)
    end
  end)

  it("has Teleport: Dalaran as a mage spell", function()
    assert.is_not_nil(lib:SpellInSet(1297659, "Spell.Class.MAGE"))
  end)

  it("has Summon Warhorse as a paladin spell and a mount", function()
    assert.is_not_nil(lib:SpellInSet(13819, "Spell.Class.PALADIN"))
    assert.is_not_nil(lib:SpellInSet(13819, "Spell.Mount"))
  end)

  it("knows nothing of 1038, which the build does not ship", function()
    assert.are.same({}, lib:SetsFor(1038))
  end)
end)

describe("assertClassSpells", function()
  local lib = idORTest.spellTable()

  -- A mount no class owns (a racial or vendor mount).
  local function classlessMount()
    for id in lib:IterateSet("Spell.Mount") do
      local classed = false
      for _, set in ipairs(lib:SetsFor(id)) do
        if set:match("^Spell%.Class%.") then classed = true end
      end
      if not classed then return id end
    end
  end

  it("accepts class spells in both slice shapes and counts only spell slices", function()
    local n = verify.assertClassSpells({
      { name = "Druid", limit = "DRUID", { "spell", 20484 }, { id = 18960 }, { "item", 6948 }, { "ring", "idORX" } },
    })
    assert.are.equal(2, n)
  end)

  it("accepts mount spells on any class ring", function()
    local mount = classlessMount()
    assert.is_number(mount)
    assert.are.equal(1, verify.assertClassSpells({ { name = "Warrior", limit = "WARRIOR", { "spell", mount } } }))
    assert.are.equal(1, verify.assertClassSpells({ { name = "Paladin", limit = "PALADIN", { "spell", 13819 } } }))
  end)

  it("fails on a spell of another class, naming ring, slice, spell and its class", function()
    local ok, err = pcall(verify.assertClassSpells, {
      { name = "Mage", limit = "MAGE", { "spell", 1297659 }, { "spell", 20484 } },
    })
    assert.is_false(ok)
    assert.matches('ring "Mage" slice 2 spell 20484', err, 1, true)
    assert.matches("DRUID", err, 1, true)
  end)

  it("fails on a spell id the build does not ship", function()
    local ok, err = pcall(verify.assertClassSpells, { { name = "Paladin", limit = "PALADIN", { id = 1038 } } })
    assert.is_false(ok)
    assert.matches('ring "Paladin" slice 1 spell 1038', err, 1, true)
    assert.matches("not in Spell.All", err, 1, true)
  end)

  it("fails on a junk spell even with anyClass", function()
    assert.are.equal(0, lib:SpellInSet(1, "Spell.All")) -- Word of Recall (OLD)
    local ok, err = pcall(verify.assertClassSpells, { { name = "Travel", { "spell", 1 } } }, { anyClass = true })
    assert.is_false(ok)
    assert.matches("junk", err, 1, true)
  end)

  it("accepts any class with opts.anyClass but still requires the id", function()
    local rings = { { name = "Travel", limit = "MAGE", { "spell", 20484 }, { "spell", 1297659 } } }
    assert.are.equal(2, verify.assertClassSpells(rings, { anyClass = true }))
    assert.has_error(function()
      verify.assertClassSpells({ { name = "Travel", { "spell", 1038 } } }, { anyClass = true })
    end)
  end)

  it("skips the class check when limit is not a class token", function()
    assert.are.equal(1, verify.assertClassSpells({ { name = "Misc", limit = "Alliance", { "spell", 20484 } } }))
  end)
end)
