local T = idORTest

-- The whole addon on the stub; ab.hints[id] is what the stub's GetSlotInfo returns for slot id.
local function hint(env, id, ...)
  env.OPie.ab.hints[id] = { n = select("#", ...), ... }
  local AB = env.OPie.ActionBook:compatible(2, 54)
  return AB:GetSlotInfo(id)
end

local function pack(...) return { n = select("#", ...), ... } end

local function spellHint(caption, stext)
  -- usable, state, icon, caption, count, cdLeft, cdLength, tipFunc, tipArg, ext, stext
  return true, 0, "icon", caption, 1, 0, 0, "tipFunc", 20484, nil, stext
end

describe("Labels.lua: every OPie slice is labelled with its action's name", function()
  it("fills the label from the caption when the hint has none", function()
    local env = T.load()
    local r = pack(hint(env, 1, true, 0, "icon", "Rebirth", 1, 0, 0, "tipFunc", 20484))
    assert.equal(11, r.n)
    assert.equal("Rebirth", r[11])
    assert.same({ true, 0, "icon", "Rebirth", 1, 0, 0, "tipFunc", 20484 }, { unpack(r, 1, 9) })
    assert.is_nil(r[10])
  end)

  it("keeps a label the hint already has (macro #label)", function()
    local env = T.load()
    local r = pack(hint(env, 1, spellHint("Rebirth", "Res")))
    assert.equal("Res", r[11])
    assert.equal("Rebirth", r[4])
  end)

  it("keeps values past the label", function()
    local env = T.load()
    local r = pack(hint(env, 1, true, 0, "icon", "Hearthstone", 1, 0, 0, nil, nil, nil, nil, "extra"))
    assert.equal(12, r.n)
    assert.equal("Hearthstone", r[11])
    assert.equal("extra", r[12])
  end)

  it("passes an empty hint through unchanged", function()
    local env = T.load()
    assert.equal(0, pack(hint(env, 99)).n)
    assert.equal(0, select("#", env.OPie.ActionBook:compatible(2, 54):GetSlotInfo(98)))
  end)

  it("skips captions that are not names", function()
    local env = T.load()
    for _, caption in ipairs({ "", "item:6948", "6948" }) do
      local r = pack(hint(env, 1, spellHint(caption)))
      assert.is_nil(r[11], caption)
    end
    local r = pack(hint(env, 1, spellHint(6948)))
    assert.is_nil(r[11])
    assert.equal(11, r.n)
  end)

  it("never touches a secret caption or label (Forever SECRETS)", function()
    local world = T.Bag.world()
    local secret = setmetatable({}, { __eq = function() error("compared a secret") end })
    world.issecretvalue = function(v) return v == "SECRET" or rawequal(v, secret) end
    local env = T.load{ world = world }
    assert.is_nil(pack(hint(env, 1, spellHint("SECRET")))[11])
    assert.equal(secret, pack(hint(env, 1, spellHint("Rebirth", secret)))[11])
  end)

  it("leaves OPie alone when the ActionBook has no GetSlotInfo", function()
    local opie = T.Stub.new()
    opie.ab.GetSlotInfo = nil
    local env = T.load{ opie = opie }
    assert.is_nil(env.OPie.ab.GetSlotInfo)
  end)
end)

describe("Registry: nested-ring slices are labelled with the target ring's name", function()
  local function registry()
    return T.load{ only = { "Registry.lua" } }
  end

  it("names a ring slice after its target, and an explicit label wins", function()
    local env = registry()
    local idOR = env.idOR
    idOR.Ring{ key = "Top", slices = {
      idOR.slice.ring("Sub", "Sub"),
      idOR.slice.ring("Sub", "Other", { label = "Mine" }),
      idOR.slice.spell(1126, "Mark"),
    } }
    idOR.Ring{ key = "Sub", name = "Little Ring", internal = true, slices = { idOR.slice.spell(768, "Cat") } }
    idOR.RegisterAll()
    local d = env.OPie.rings.idORTop
    assert.equal("Little Ring", d[1].label)
    assert.equal("Mine", d[2].label)
    assert.is_nil(d[3].label)
  end)

  it("labels every nested-ring slice in the shipped rings", function()
    local env = T.load()
    local n = 0
    for _, r in ipairs(T.rings(env)) do
      for i, s in ipairs(r.desc) do
        if s[1] == "ring" then
          n = n + 1
          assert.equal("string", type(s.label), r.name .. "[" .. i .. "]")
          assert.equal(env.OPie.rings[s[2]].name, s.label, r.name .. "[" .. i .. "]")
        end
      end
    end
    assert.truthy(n > 0)
  end)
end)
