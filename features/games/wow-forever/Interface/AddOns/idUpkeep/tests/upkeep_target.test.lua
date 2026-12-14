-- The buffs button serves a friendly target first, and never offers a spell
-- that cannot be cast (a passive talent, the Clearcasting proc).
local PATHS = {
  "src.modules.automation.upkeep.Rules",
  "src.modules.automation.upkeep.classes.DRUID",
  "src.modules.automation.upkeep.Engine",
  "src.modules.automation.upkeep.Snapshot"
}
local load = function()
  for _, p in ipairs(PATHS) do
    package.loaded[p] = nil
    require(p)
  end
  return _G.idUpkeep_UpkeepRules, _G.idUpkeep_UpkeepEngine, _G.idUpkeep_UpkeepSnapshot
end
local MOTW, THORNS, OMEN = 1126, 467, 16864
local known = function(name, extra)
  local s = { name = name, known = true, usable = true, noMana = false }
  for k, v in pairs(extra or { }) do
    s[k] = v
  end
  return s
end
local druidSnap = function()
  return {
    class = "DRUID",
    level = 60,
    now = 1000,
    player = { healthPct = 100, manaPct = 100, usesMana = true },
    spells = {
      [MOTW] = known("Mark of the Wild"),
      [THORNS] = known("Thorns"),
      [OMEN] = { name = "Omen of Clarity", known = false }
    },
    units = {
      player = { exists = true, class = "DRUID", usesMana = true, auras = { } }
    },
    pet = { exists = false },
    weapon = { mh = { isWeapon = false }, oh = { isWeapon = false } },
    items = { },
    itemInfo = { }
  }
end
local unit = function(class, auras, extra)
  local ud = { exists = true, class = class, usesMana = false, auras = auras or { } }
  for k, v in pairs(extra or { }) do
    ud[k] = v
  end
  return ud
end
local doSteps = function(Engine, snap, rules, opts)
  local out = { }
  for _, e in ipairs(Engine.explain(snap, rules, opts)) do
    if e.status == "do" then
      out[#out + 1] = tostring(e.step.spell) .. "@" .. tostring(e.step.unit)
    end
  end
  return out
end
describe("Upkeep target", function()
  local Rules, Engine, Snapshot
  before_each(function()
    Rules, Engine, Snapshot = load()
  end)
  it("buffs a friendly target before the player", function()
    local snap = druidSnap()
    snap.units.target = unit("WARRIOR")
    local step = Engine.nextStep(snap, Rules.forClass("DRUID"), { phases = "buffs" })
    assert.are.equal("Mark of the Wild", step.spell)
    assert.are.equal("target", step.unit)
    return assert.are.equal("target", step.phase)
  end)
  it("moves on to the player once the target is covered", function()
    local snap = druidSnap()
    snap.units.target = unit("WARRIOR", { { name = "Mark of the Wild" } })
    local step = Engine.nextStep(snap, Rules.forClass("DRUID"), { phases = "buffs" })
    return assert.are.equal("player", step.unit)
  end)
  it("still buffs the target with party buffing switched off", function()
    local snap = druidSnap()
    snap.units.target = unit("WARRIOR")
    local steps = doSteps(Engine, snap, Rules.forClass("DRUID"), { includeParty = false })
    return assert.are.equal("Mark of the Wild@target", steps[1])
  end)
  it("keeps tank-only buffs for a tank target", function()
    local snap = druidSnap()
    snap.units.target = unit("WARRIOR", { { name = "Mark of the Wild" } }, { tank = true })
    local steps = doSteps(Engine, snap, Rules.forClass("DRUID"))
    return assert.are.equal("Thorns@target", steps[1])
  end)
  it("skips a dead target", function()
    local snap = druidSnap()
    snap.units.target = unit("WARRIOR", { }, { dead = true })
    local step = Engine.nextStep(snap, Rules.forClass("DRUID"))
    return assert.are.equal("player", step.unit)
  end)
  describe("uncastable spells", function()
    local offered = function(snap, name)
      for _, s in ipairs(doSteps(Engine, snap, Rules.forClass("DRUID"))) do
        if s == name .. "@player" then
          return true
        end
      end
      return false
    end
    it("offers Omen of Clarity while it is a castable buff", function()
      local snap = druidSnap()
      snap.spells[OMEN] = known("Omen of Clarity")
      return assert.is_true(offered(snap, "Omen of Clarity"))
    end)
    it("never offers a passive spell", function()
      local snap = druidSnap()
      snap.spells[OMEN] = known("Omen of Clarity", { passive = true })
      return assert.is_false(offered(snap, "Omen of Clarity"))
    end)
    return it("never offers Clearcasting", function()
      local snap = druidSnap()
      snap.spells[OMEN] = known("Clearcasting")
      return assert.is_false(offered(snap, "Clearcasting"))
    end)
  end)
  return describe("Snapshot.readTarget", function()
    local saved = { }
    local NAMES = { "UnitExists", "UnitIsPlayer", "UnitIsUnit", "UnitCanAssist", "UnitClass", "UnitBuff", "C_UnitAuras" }
    local stub = function(over)
      local g = {
        UnitExists = function() return true end,
        UnitIsPlayer = function() return true end,
        UnitIsUnit = function() return false end,
        UnitCanAssist = function() return true end,
        UnitClass = function() return "Warrior", "WARRIOR" end,
        UnitBuff = function(_, i)
          if i == 1 then
            return "Blessing of Kings", nil, nil, nil, nil, nil, 0, nil, nil, nil, 20217
          end
        end
      }
      for k, v in pairs(over or { }) do
        g[k] = v
      end
      for _, n in ipairs(NAMES) do
        rawset(_G, n, g[n])
      end
    end
    before_each(function()
      for _, n in ipairs(NAMES) do
        saved[n] = rawget(_G, n)
      end
    end)
    after_each(function()
      for _, n in ipairs(NAMES) do
        rawset(_G, n, saved[n])
      end
    end)
    it("reads another player we can help, with somebody else's auras marked", function()
      stub()
      local ud = Snapshot.readTarget()
      assert.are.equal("WARRIOR", ud.class)
      assert.are.equal("Blessing of Kings", ud.auras[1].name)
      return assert.is_false(ud.auras[1].fromPlayer)
    end)
    it("ignores no target, an enemy, an NPC and ourselves", function()
      stub({ UnitExists = function() return false end })
      assert.is_nil(Snapshot.readTarget())
      stub({ UnitCanAssist = function() return false end })
      assert.is_nil(Snapshot.readTarget())
      stub({ UnitIsPlayer = function() return false end })
      assert.is_nil(Snapshot.readTarget())
      stub({ UnitIsUnit = function() return true end })
      return assert.is_nil(Snapshot.readTarget())
    end)
  end)
end)
