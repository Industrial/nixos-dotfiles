-- bag/Collection.lua: the idor.bag action type over fake bags and the fake ActionBook.
local T = idORTest

-- A loaded addon plus helpers: col(cat, cap) creates the collection as OPie would; ids(id) opens it
-- and returns the item ids it holds.
local function setup(bags)
  local env = T.load()
  local ab, world = env.OPie.ab, env.world
  world.setBags(bags or {})
  local h = { env = env, ab = ab, world = world }
  function h.col(cat, cap) return ab:GetActionSlot("idor.bag", cat, cap) end
  function h.entries(id)
    return ab:contents(id)
  end
  function h.ids(id, noOpen)
    if not noOpen then ab:open(id) end
    local out = {}
    for i, e in ipairs(ab:contents(id)) do
      out[i] = e.type == "item" and e.arg or tonumber(e.arg:match("^/use item:(%d+)"))
    end
    return out
  end
  return h
end

describe("idor.bag action type", function()
  it("is registered with ActionBook 2.14 and two arguments", function()
    local h = setup()
    local t = h.ab.types["idor.bag"]
    assert.truthy(t)
    assert.equal(2, t.numArgs)
    assert.same({ "idOPieRings", "Water", "Interface/Icons/INV_Drink_07", nil, nil, nil, "collection" },
      { t.describe("water", 12) })
    assert.is_nil(t.describe("nope", 12))
  end)

  it("returns one collection per (category, cap), and nil for an unknown category or bad cap", function()
    local h = setup()
    local a, b, c = h.col("food", 12), h.col("food", 12), h.col("food", 1)
    assert.equal(a, b)
    assert.are_not.equal(a, c)
    assert.equal("collection", h.ab.slots[a].type)
    assert.equal(a, h.col("food", nil)) -- no cap: the default, 12
    assert.is_nil(h.col("nope", 12))
    assert.is_nil(h.col("food", 0))
    assert.is_nil(h.col("food", 1.5))
  end)

  it("creates no collection before OPie asks for one", function()
    local h = setup()
    for _, call in ipairs(h.ab.calls) do assert.are_not.equal("CreateActionSlot", call[1]) end
  end)
end)

describe("idor.bag ordering", function()
  it("puts conjured water before higher-value bought water", function()
    -- 5350 Conjured Water (42) vs 8766 Morning Glory Dew (489)
    local h = setup{ [0] = { 8766, 5350 } }
    assert.same({ 5350, 8766 }, h.ids(h.col("water", 12)))
    assert.same({ 5350 }, h.ids(h.col("water", 1)))
  end)

  it("sorts by value descending, then item id", function()
    -- 159 (42), 1179 (104), 8766 (489), 249865 (42)
    local h = setup{ [0] = { 159, 249865 }, [2] = { 1179, 8766 } }
    assert.same({ 8766, 1179, 159, 249865 }, h.ids(h.col("water", 12)))
  end)

  it("shows a refreshment in both Food and Water", function()
    local h = setup{ [0] = { 19301 } }
    assert.same({ 19301 }, h.ids(h.col("food", 12)))
    assert.same({ 19301 }, h.ids(h.col("water", 12)))
    assert.same({ 19301 }, h.ids(h.col("food", 1)))
  end)

  it("orders food conjured, then plain food by value, then buff food", function()
    -- 1113 conjured (58), 117 (17), 2287 (58), 3665 buff food
    local h = setup{ [0] = { 3665, 117, 1113, 2287 } }
    assert.same({ 1113, 2287, 117, 3665 }, h.ids(h.col("food", 12)))
  end)

  it("ranks healthstones, then healing, mana gems, mana, rage, utility potions", function()
    -- 1450 utility, 13442 rage, 2455 mana potion, 5513 mana gem, 118 healing potion, 5512 healthstone
    local h = setup{ [0] = { 1450, 13442, 2455, 5513, 118, 5512 } }
    assert.same({ 5512, 118, 5513, 2455, 13442, 1450 }, h.ids(h.col("potions", 12)))
  end)

  it("lists each item once however many stacks the bags hold", function()
    local h = setup{ [0] = { 8766, 8766 }, [1] = { 8766 } }
    assert.same({ 8766 }, h.ids(h.col("water", 12)))
  end)

  it("ignores items in no category and items of other categories", function()
    local h = setup{ [0] = { 6948, 1251, 8766 } } -- hearthstone, linen bandage, water
    assert.same({ 1251 }, h.ids(h.col("bandages", 12)))
    assert.same({ 8766 }, h.ids(h.col("water", 12)))
  end)
end)

describe("idor.bag contents", function()
  it("caps the collection", function()
    local water = {}
    for id in T.Bag.lib():IterateSet("Consumable.Water.Basic") do water[#water + 1] = id end
    assert.truthy(#water > 14)
    local h = setup{ [0] = water }
    local all = h.ids(h.col("water", 12))
    assert.equal(12, #all)
    assert.equal(3, #h.ids(h.col("water", 3)))
    assert.same({ all[1] }, h.ids(h.col("water", 1)))
  end)

  it("is an empty collection, with no update, for empty bags", function()
    local h = setup()
    local id = h.col("food", 12)
    assert.same({}, h.ids(id))
    assert.equal(0, h.ab:updateCount())
    assert.is_true(h.ab.slots[id].collection.__embed)
  end)

  it("empties when the items leave the bags", function()
    local h = setup{ [0] = { 8766 } }
    local id = h.col("water", 12)
    assert.same({ 8766 }, h.ids(id))
    h.world.setBags{}
    h.world.fire("BAG_UPDATE_DELAYED")
    assert.same({}, h.ids(id))
  end)

  it("uses tokens idORb<category><cap>_<item>, unique across collections", function()
    local h = setup{ [0] = { 19301 } }
    local f12, f1, w12 = h.col("food", 12), h.col("food", 1), h.col("water", 12)
    h.ab:open(f12)
    assert.equal("idORbfood12_19301", h.entries(f12)[1].token)
    assert.equal("idORbfood1_19301", h.entries(f1)[1].token)
    assert.equal("idORbwater12_19301", h.entries(w12)[1].token)
  end)

  it("makes item children for food and macro children for weapon buffs and lures", function()
    local h = setup{ [0] = { 2862, 6529, 2892 } }
    local wb = h.col("weapon", 12)
    h.ab:open(wb)
    assert.same({
      { token = "idORbweapon12_2862", type = "imptext", arg = "/use item:2862\n/use [nomod] 16; 17" }, -- gitleaks:allow (OPie slice token, not a key)
      { token = "idORbweapon12_2892", type = "imptext", arg = "/use item:2892\n/use [nomod] 16; 17" }, -- gitleaks:allow (OPie slice token, not a key)
      { token = "idORbweapon12_6529", type = "imptext", arg = "/use item:6529\n/use 16" }, -- gitleaks:allow (OPie slice token, not a key)
    }, h.entries(wb))
    local p = h.col("poisons", 12)
    assert.same({ 2892 }, h.ids(p))
    local w = setup{ [0] = { 8766 } }
    local wid = w.col("water", 12)
    w.ab:open(wid)
    assert.same({ { token = "idORbwater12_8766", type = "item", arg = 8766 } }, w.entries(wid)) -- gitleaks:allow (OPie slice token, not a key)
  end)
end)

describe("idor.bag rebuilds", function()
  it("rebuilds only after a bag change (dirty flag, no rebuild in the event)", function()
    local h = setup{ [0] = { 8766 } }
    local id = h.col("water", 12)
    assert.same({ 8766 }, h.ids(id))
    local reads = h.world.slotReads
    h.world.setBags{ [0] = { 159 } }
    assert.same({ 8766 }, h.ids(id)) -- no event, no rescan
    assert.equal(reads, h.world.slotReads)
    h.world.fire("BAG_UPDATE_DELAYED")
    assert.equal(reads, h.world.slotReads) -- the event only marks dirty
    assert.same({ 159 }, h.ids(id))
  end)

  it("reads each bag slot once per rebuild and never iterates sets", function()
    local h = setup{ [0] = { 8766, 159 }, [1] = { 117 } }
    local lib = T.Bag.lib()
    local iterate, calls = lib.IterateSet, 0
    lib.IterateSet = function(...) calls = calls + 1; return iterate(...) end
    local ok, err = pcall(function()
      h.col("water", 12); h.col("food", 12); h.col("food", 1)
      h.ab:open(h.col("water", 12))
    end)
    lib.IterateSet = iterate
    assert(ok, err)
    assert.equal(0, calls)
    assert.equal((2 + 2) + (1 + 2), h.world.slotReads) -- slots of bags 0 and 1 (setBags adds 2 free)
  end)

  it("ignores preopen of collections that are not its own", function()
    local h = setup{ [0] = { 8766 } }
    h.col("water", 12)
    h.ab:open(9999)
    assert.equal(0, h.world.slotReads)
  end)

  it("rebuilds on PLAYER_REGEN_DISABLED", function()
    local h = setup{ [0] = { 8766 } }
    local id = h.col("water", 12)
    h.world.fire("PLAYER_REGEN_DISABLED")
    assert.equal(1, h.ab:updateCount())
    assert.same({ 8766 }, h.ids(id, true))
  end)

  it("defers UpdateActionSlot in combat lockdown until PLAYER_REGEN_ENABLED", function()
    local h = setup{ [0] = { 8766 } }
    local id = h.col("water", 12)
    h.world.combat = true
    h.ab:open(id)
    h.world.fire("BAG_UPDATE_DELAYED")
    h.ab:open(id)
    h.world.fire("PLAYER_REGEN_DISABLED")
    for _, call in ipairs(h.ab.calls) do assert.are_not.equal("UpdateActionSlot", call[1]) end
    assert.same({}, h.ids(id, true))
    h.world.combat = false
    h.world.fire("PLAYER_REGEN_ENABLED")
    assert.equal(1, h.ab:updateCount())
    assert.same({ 8766 }, h.ids(id, true))
  end)

  it("sends no update when a rebuild changes nothing", function()
    local h = setup{ [0] = { 8766 } }
    local id = h.col("water", 12)
    h.ab:open(id)
    h.world.fire("BAG_UPDATE_DELAYED")
    h.ab:open(id)
    h.world.fire("PLAYER_REGEN_ENABLED")
    assert.equal(1, h.ab:updateCount())
  end)
end)

describe("idor.bag without OPie's ActionBook", function()
  it("loads, registers nothing and stays silent when OPie is missing", function()
    local env = T.load{ opie = false }
    assert.equal(1, #env.printed) -- Register.lua's line only
  end)

  it("says so in one line when OPie lacks the ActionBook", function()
    local opie = T.Stub.new()
    opie.ActionBook = nil
    local env = T.load{ opie = opie }
    assert.equal(1, #env.printed)
    assert.truthy(env.printed[1]:match("ActionBook 2%.14 is missing"))
  end)
end)
