-- T.CombatSafe: run now out of combat; queue in combat; flush, in order, on
-- PLAYER_REGEN_ENABLED.
local L = idLT

describe("CombatSafe.run", function()
  local T, world, CS
  before_each(function()
    local s = L.load()
    T, world = s.T, s.world
    CS = T.CombatSafe
  end)

  it("runs at once, with its arguments, out of combat", function()
    local got
    assert.is_true(CS.run(function(a, b) got = { a, b } end, 1, "two"))
    assert.are.same({ 1, "two" }, got)
    assert.is_false(CS.pending())
    assert.is_nil(CS._eventFrame(), "no listener until something is queued")
  end)

  it("lets an error out of combat reach the caller", function()
    assert.has_error(function() CS.run(function() error("boom") end) end)
  end)

  it("queues during InCombatLockdown and flushes on PLAYER_REGEN_ENABLED, in order", function()
    world.combat = true
    local order = {}
    assert.is_false(CS.run(function(x) order[#order + 1] = x end, "a"))
    assert.is_false(CS.run(function(x, y, z) order[#order + 1] = x .. tostring(y) .. z end, "b", nil, "c"))
    assert.is_false(CS.run(function() order[#order + 1] = "d" end))
    assert.are.same({}, order, "nothing runs in combat")
    assert.is_true(CS.pending())

    local listener = CS._eventFrame()
    assert.is_table(listener)
    assert.is_truthy(world.listeners.PLAYER_REGEN_ENABLED[1] == listener)

    world.combat = false
    world.fire("PLAYER_REGEN_ENABLED")
    assert.are.same({ "a", "bnilc", "d" }, order)
    assert.is_false(CS.pending())
  end)

  it("makes one listener however much is queued", function()
    world.combat = true
    for _ = 1, 5 do CS.run(function() end) end
    assert.are.equal(1, #world.listeners.PLAYER_REGEN_ENABLED)
  end)

  it("one failing entry never stops the rest, and is logged", function()
    local logged = {}
    T.setLogger(function(m) logged[#logged + 1] = m end)
    world.combat = true
    local ran = {}
    CS.run(function() ran[#ran + 1] = 1 end)
    CS.run(function() error("broken skin") end)
    CS.run(function() ran[#ran + 1] = 3 end)
    world.combat = false
    assert.are.equal(2, CS.flush())
    assert.are.same({ 1, 3 }, ran)
    assert.is_truthy(logged[1]:find("broken skin", 1, true))
  end)

  it("work queued while flushing is kept, not dropped", function()
    world.combat = true
    local ran = {}
    CS.run(function()
      ran[#ran + 1] = "outer"
      world.combat = true -- combat starts again mid-flush
      CS.run(function() ran[#ran + 1] = "inner" end)
    end)
    world.combat = false
    world.fire("PLAYER_REGEN_ENABLED")
    assert.are.same({ "outer" }, ran)
    assert.is_true(CS.pending())
    world.combat = false
    world.fire("PLAYER_REGEN_ENABLED")
    assert.are.same({ "outer", "inner" }, ran)
  end)

  it("ignores a non-function", function()
    assert.is_false(CS.run(nil))
    assert.is_false(CS.run("x"))
  end)
end)

describe("CombatSafe keyed work (the idAutomation API)", function()
  local T, world, CS
  before_each(function()
    local s = L.load()
    T, world = s.T, s.world
    CS = T.CombatSafe
  end)

  it("park keeps one slot per key, last write wins, first position kept", function()
    local out = {}
    CS.park("a", function() out[#out + 1] = "a1" end)
    CS.park("b", function() out[#out + 1] = "b" end)
    CS.park("a", function() out[#out + 1] = "a2" end)
    assert.are.equal(2, CS.flush())
    assert.are.same({ "a2", "b" }, out)
  end)

  it("apply runs now unless the frame is restricted", function()
    local root = world.frame("Frame")
    local column = world.frame("Frame", root)
    local ran = 0
    assert.is_true(CS.apply(column, "k", function() ran = ran + 1 end))
    world.combat = true
    assert.is_true(CS.apply(column, "k", function() ran = ran + 1 end), "nothing held: runs")
    CS.hold(column)
    assert.is_true(CS.holds(root), "the hold marks every ancestor")
    assert.is_false(CS.apply(column, "k", function() ran = ran + 1 end))
    assert.are.equal(2, ran)
    world.combat = false
    world.fire("PLAYER_REGEN_ENABLED")
    assert.are.equal(3, ran)
    CS.release(column)
    assert.is_false(CS.holds(root))
  end)

  it("a client-protected frame is restricted in combat", function()
    local f = world.frame("Frame")
    f._protected = true
    assert.is_false(CS.restricted(f))
    world.combat = true
    assert.is_true(CS.restricted(f))
  end)

  it("holds count, so one release keeps a second hold", function()
    local f = world.frame("Frame")
    CS.hold(f)
    CS.hold(f)
    CS.release(f)
    assert.is_true(CS.holds(f))
    CS.release(f)
    assert.is_false(CS.holds(f))
  end)

  it("discard drops the queue without running it", function()
    world.combat = true
    local ran = false
    CS.run(function() ran = true end)
    assert.are.equal(1, CS.discard())
    world.combat = false
    world.fire("PLAYER_REGEN_ENABLED")
    assert.is_false(ran)
  end)

  it("keeps marks off the frame table itself", function()
    local f = world.frame("Frame")
    CS.hold(f)
    for k in pairs(f) do
      assert.is_truthy(k:match("^_"), "hold wrote a field onto the frame: " .. tostring(k))
    end
    assert.is_nil(rawget(f, "_idProtectedHold"))
  end)
end)
