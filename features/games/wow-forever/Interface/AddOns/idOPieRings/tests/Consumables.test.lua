-- rings/Consumables.lua: the Consumables tree and the Rogue poisons sub-ring.
local T = idORTest

describe("Consumables ring", function()
  local env = T.load()
  local rings = env.OPie.rings

  it("holds the best food, water, potion and bandage, embedded, then the seven sub-rings", function()
    local d = rings.idORConsumables
    assert.equal("Consumables", d.name)
    assert.is_nil(d.internal)
    assert.is_nil(d.limit)
    local got = {}
    for i, s in ipairs(d) do
      if s[1] == "idor.bag" then
        assert.is_true(s.embed)
        got[i] = s[2] .. ":" .. s[3]
      else
        assert.equal("ring", s[1])
        assert.equal("jump", s.rotationMode)
        got[i] = s[2]
      end
    end
    assert.same({
      "food:1", "water:1", "potions:1", "bandages:1",
      "idORConsumablesFood", "idORConsumablesWater", "idORConsumablesPotions", "idORConsumablesElixirs",
      "idORConsumablesBandages", "idORConsumablesScrolls", "idORConsumablesWeaponBuffs",
    }, got)
  end)

  it("has internal sub-rings with the display names, each one embedded 12-item collection", function()
    local want = {
      idORConsumablesFood = { "Food", "food" },
      idORConsumablesWater = { "Water", "water" },
      idORConsumablesPotions = { "Potions", "potions" },
      idORConsumablesElixirs = { "Elixirs", "elixirs" },
      idORConsumablesBandages = { "Bandages", "bandages" },
      idORConsumablesScrolls = { "Scrolls", "scrolls" },
      idORConsumablesWeaponBuffs = { "Weapon Buffs", "weapon" },
      idORRoguePoisons = { "Poisons", "poisons" },
    }
    for name, w in pairs(want) do
      local d = rings[name]
      assert.truthy(d, name)
      assert.equal(w[1], d.name)
      assert.is_true(d.internal, name)
      assert.equal(1, #d)
      assert.same({ "idor.bag", w[2], 12 }, { d[1][1], d[1][2], d[1][3] })
      assert.is_true(d[1].embed)
    end
  end)

  it("limits the poisons sub-ring to rogues", function()
    assert.equal("ROGUE", rings.idORRoguePoisons.limit)
  end)

  it("uses only categories that exist", function()
    for _, d in pairs(rings) do
      for _, s in ipairs(d) do
        if s[1] == "idor.bag" then assert.truthy(env.idOR.bag.CATEGORIES[s[2]], s[2]) end
      end
    end
  end)

  it("resolves every bag slice to a collection through the ActionBook", function()
    local ab = env.OPie.ab
    for _, d in pairs(rings) do
      for _, s in ipairs(d) do
        if s[1] == "idor.bag" then
          local id = ab:GetActionSlot(s[1], s[2], s[3])
          assert.equal("collection", ab.slots[id].type)
        end
      end
    end
  end)
end)
