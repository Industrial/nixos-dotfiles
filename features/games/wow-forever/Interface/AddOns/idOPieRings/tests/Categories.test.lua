-- bag/Categories.lua against the real generated idLibItemTable data.
local T = idORTest

describe("bag categories", function()
  local env = T.load()
  local bag = env.idOR.bag
  local lib = T.Bag.lib()
  local all, exists = lib:Sets(), {}
  for _, name in ipairs(all) do exists[name] = true end

  it("lists only sets that exist in the generated data, and every prefix matches a set", function()
    for cat, c in pairs(bag.CATEGORIES) do
      assert.truthy(#c.sets > 0, cat)
      for _, e in ipairs(c.sets) do
        if e.set then
          assert.truthy(exists[e.set], cat .. ": no set " .. e.set)
        else
          assert.truthy(#bag.EntrySets(e, all) > 0, cat .. ": no set under " .. tostring(e.prefix))
        end
        assert.truthy(e.group and e.group >= 1, cat)
        assert.truthy(e.use == nil or e.use == "weapon" or e.use == "lure", cat)
      end
    end
  end)

  it("has the plan's categories with display names", function()
    local names = {}
    for cat, c in pairs(bag.CATEGORIES) do
      assert.truthy(cat:match("^[a-z]+$"), cat)
      names[cat] = c.name
    end
    assert.same({
      food = "Food", water = "Water", potions = "Potions", elixirs = "Elixirs", bandages = "Bandages",
      scrolls = "Scrolls", weapon = "Weapon Buffs", poisons = "Poisons",
    }, names)
  end)

  it("expands Food.Buff.* to every buff-food set", function()
    local food = bag.CATEGORIES.food.sets
    local buff = bag.EntrySets(food[2], all)
    assert.truthy(#buff >= 7, #buff)
    for _, s in ipairs(buff) do assert.truthy(s:match("^Consumable%.Food%.Buff%."), s) end
  end)

  it("indexes an item once per category, claimed by the first entry that lists it", function()
    local function hit(id, cat)
      for _, h in ipairs(bag.index[id] or {}) do
        if h.cat == cat then return h end
      end
    end
    -- refreshment: water value (mana) from Water.Basic, food value from Non-Conjured
    local w, f = hit(19301, "water"), hit(19301, "food")
    assert.same({ 2, 735 }, { w.group, w.value })
    assert.equal(2, f.group)
    -- buff food that also restores health ranks with buff food
    assert.equal(3, hit(3665, "food").group)
    -- conjured food that is also buff food stays conjured
    assert.equal(1, hit(268912, "food").group)
    -- mana gems are potions; weapon buffs and imbue scrolls are applied to a weapon, lures to the pole
    assert.equal(3, hit(5513, "potions").group)
    assert.equal("weapon", hit(2862, "weapon").use)
    assert.equal("weapon", hit(274947, "scrolls").use)
    assert.equal("lure", hit(6529, "weapon").use)
    assert.equal("weapon", hit(2892, "poisons").use)
    for _, hits in pairs(bag.index) do
      local seen = {}
      for _, h in ipairs(hits) do
        assert.is_nil(seen[h.cat])
        seen[h.cat] = true
      end
    end
  end)

  it("ranks by group, then value descending, then id ascending", function()
    local function e(id, group, value) return { id = id, group = group, value = value } end
    local l = { e(5, 2, 10), e(4, 1, 1), e(3, 2, 20), e(2, 2, 10) }
    table.sort(l, bag.Better)
    local ids = {}
    for i, x in ipairs(l) do ids[i] = x.id end
    assert.same({ 4, 3, 2, 5 }, ids)
  end)

  it("builds weapon macros: main hand or, with a modifier, off hand; lures on the main hand", function()
    assert.equal("/use item:2862\n/use [nomod] 16; 17", bag.UseText("weapon", 2862))
    assert.equal("/use item:6529\n/use 16", bag.UseText("lure", 6529))
  end)

  it("indexes nothing and says so when idLibItemTable is missing", function()
    local e2 = T.load{ world = T.Bag.world{ lib = false } }
    assert.same({}, e2.idOR.bag.index)
    assert.truthy(e2.printed[1]:match("idLibItemTable%-1%.0 is missing"), e2.printed[1])
  end)
end)
