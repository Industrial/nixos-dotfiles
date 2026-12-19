-- The class-spell fixture and its verifier (tests/verify_spells.lua).
local here = (debug.getinfo(1, "S").source:match("^@(.*[/\\])") or "./")
local verify = dofile(here .. "verify_spells.lua")
local spells = verify.fixture().spells

describe("class-spell fixture", function()
  it("names the build it came from", function()
    assert.is_string(verify.fixture().build)
    assert.is_not.equal("unknown", verify.fixture().build)
  end)

  it("has the druid spells", function()
    assert.same({ "Rebirth", "DRUID" }, { spells[20484].name, spells[20484].class })
    assert.same({ "Revive", "DRUID" }, { spells[437138].name, spells[437138].class })
    assert.same({ "Teleport: Moonglade", "DRUID" }, { spells[18960].name, spells[18960].class })
  end)

  it("has the mage portal to Dalaran", function()
    assert.same({ "Teleport: Dalaran", "MAGE" }, { spells[1297659].name, spells[1297659].class })
  end)

  it("has Summon Warhorse as a paladin or mount spell", function()
    local e = spells[13819]
    assert.is_table(e)
    assert.equal("Summon Warhorse", e.name)
    assert.is_true(e.class == "PALADIN" or e.class == "MOUNT")
  end)

  it("leaves out spells this build does not ship", function()
    assert.is_nil(spells[1038])
  end)
end)

describe("assertClassSpells", function()
  it("accepts class spells in both slice shapes and counts them", function()
    local n = verify.assertClassSpells({
      { name = "Druid", limit = "DRUID", { "spell", 20484 }, { id = 18960 }, { "item", 6948 } },
    })
    assert.equal(2, n)
  end)

  it("accepts mount spells on any class ring", function()
    local mountId
    for id, e in pairs(spells) do
      if e.class == "MOUNT" then mountId = id; break end
    end
    assert.is_number(mountId)
    assert.equal(1, verify.assertClassSpells({ { name = "Warrior", limit = "WARRIOR", { "spell", mountId } } }))
  end)

  it("fails on a spell of another class, naming ring, slice and spell", function()
    local ok, err = pcall(verify.assertClassSpells, {
      { name = "Mage", limit = "MAGE", { "spell", 1297659 }, { "spell", 20484 } },
    })
    assert.is_false(ok)
    assert.matches('ring "Mage" slice 2 spell 20484', err, 1, true)
    assert.matches("DRUID", err, 1, true)
  end)

  it("fails on a spell id missing from the fixture", function()
    local ok, err = pcall(verify.assertClassSpells, { { name = "Paladin", limit = "PALADIN", { id = 1038 } } })
    assert.is_false(ok)
    assert.matches('ring "Paladin" slice 1 spell 1038', err, 1, true)
    assert.matches("not on any class", err, 1, true)
  end)

  it("accepts any class with opts.anyClass but still requires the id", function()
    local rings = { { name = "Travel", limit = "MAGE", { "spell", 20484 }, { "spell", 1297659 } } }
    assert.equal(2, verify.assertClassSpells(rings, { anyClass = true }))
    assert.has_error(function()
      verify.assertClassSpells({ { name = "Travel", { "spell", 1038 } } }, { anyClass = true })
    end)
  end)

  it("skips the class check when limit is not a class token", function()
    assert.equal(1, verify.assertClassSpells({ { name = "Misc", limit = "Alliance", { "spell", 20484 } } }))
  end)
end)
