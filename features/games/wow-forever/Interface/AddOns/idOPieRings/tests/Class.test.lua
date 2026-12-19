-- The Class ring: one binding for every character, embedding all nine class rings. OPie syncs a
-- limited ring only for its own class (CustomRings.lua:16-21), and a "ring" slice whose target was
-- never synced has no action and drops out (OPieCore.lua:48-51), so each class keeps one slice.
local CLASSES = {
  Druid = "DRUID", Hunter = "HUNTER", Mage = "MAGE", Paladin = "PALADIN", Priest = "PRIEST",
  Rogue = "ROGUE", Shaman = "SHAMAN", Warlock = "WARLOCK", Warrior = "WARRIOR",
}
local ORDER = { "Druid", "Hunter", "Mage", "Paladin", "Priest", "Rogue", "Shaman", "Warlock", "Warrior" }

describe("Class ring", function()
  local env = idORTest.load({})
  local rings = env.OPie.rings
  local class = rings.idORClass

  it("is registered, listed (not internal), unlimited, v=1, no hotkey", function()
    assert.truthy(class)
    assert.equal("Class", class.name)
    assert.is_nil(class.limit)
    assert.is_nil(class.internal)
    assert.equal(1, class.v)
    assert.is_nil(class.hotkey)
  end)

  it("embeds the nine class rings, alphabetically, as embedded nested rings", function()
    assert.equal(#ORDER, #class)
    for i, key in ipairs(ORDER) do
      local s = class[i]
      assert.equal("ring", s[1])
      assert.equal("idOR" .. key, s[2])
      assert.is_true(s.embed)
      assert.is_nil(s.rotationMode)
    end
  end)

  it("embeds only internal rings limited to their class", function()
    for key, token in pairs(CLASSES) do
      local d = rings["idOR" .. key]
      assert.truthy(d, key)
      assert.is_true(d.internal, key)
      assert.equal(token, d.limit, key)
    end
  end)

  it("keeps exactly the player's own class ring (OPie relevance model)", function()
    local function relevant(d, playerClass) return d.limit == nil or d.limit == playerClass end
    for _, token in pairs(CLASSES) do
      local kept = {}
      for _, s in ipairs(class) do
        if relevant(rings[s[2]], token) then kept[#kept + 1] = rings[s[2]].limit end
      end
      assert.same({ token }, kept)
    end
  end)
end)
