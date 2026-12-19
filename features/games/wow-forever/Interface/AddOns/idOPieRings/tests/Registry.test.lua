local T = idORTest

-- Loads Registry.lua alone (no rings, no Register.lua) into a fresh sandbox.
local function registry(opie)
  return T.load{ only = { "Registry.lua" }, opie = opie }
end

describe("idOPieRings.toc", function()
  it("targets Forever and depends on OPie, idLibItemTable and idLibSpellTable", function()
    local meta = T.tocMeta()
    assert.equal("16001", meta["Interface"])
    assert.equal("OPie, idLibItemTable, idLibSpellTable", meta["Dependencies"])
    assert.truthy(meta["Title"])
    assert.truthy(meta["Notes"])
  end)

  it("loads Registry, then Labels, rings in between, Audit.lua then Register.lua last", function()
    local files = T.tocFiles()
    assert.equal("Registry.lua", files[1])
    assert.equal("Labels.lua", files[2])
    assert.equal("Register.lua", files[#files])
    assert.equal("Audit.lua", files[#files - 1])
    for i = 3, #files - 2 do
      assert.truthy(files[i]:match("^bag/") or files[i]:match("^rings/"), files[i])
    end
  end)

  it("sets no global but idOR", function()
    local env = T.load()
    local globals = {}
    for k in pairs(env) do
      if k ~= "ns" and k ~= "printed" and k ~= "_G" and k ~= "print" and k ~= "OPie" and k ~= "world" then globals[#globals + 1] = k end
    end
    assert.same({ "idOR" }, globals)
  end)
end)

describe("idOR.Ring", function()
  it("registers a desc with v=1, _u, fields and builder tokens", function()
    local env = registry()
    local idOR = env.idOR
    idOR.Ring{ key = "Test", name = "Testing", limit = "DRUID", slices = {
      idOR.slice.spell(1126, "Mark", { show = "[nocombat]" }),
      idOR.slice.item(6948, "Hearth"),
      idOR.slice.ring("TestSub", "Sub"),
      idOR.slice.panel("map", "Map"),
      idOR.slice.petcmd("attack", "Attack"),
      idOR.slice.mount(0, "Fav"),
      idOR.slice.imp("/sit", "Sit"),
      idOR.slice.custom("idor.bag", "food", "Food"),
    } }
    idOR.Ring{ key = "TestSub", internal = true, slices = { idOR.slice.spell(768, "Cat") } }
    assert.equal(2, idOR.RegisterAll())
    local d = env.OPie.rings.idORTest
    assert.same({ "idORTest", "idORTestSub" }, env.OPie.order)
    assert.equal(1, d.v)
    assert.equal("idORTest", d._u)
    assert.equal("Testing", d.name)
    assert.equal("DRUID", d.limit)
    assert.is_nil(d.hotkey)
    assert.same({ "spell", 1126, _u = "Mark", show = "[nocombat]" }, d[1])
    assert.same({ "item", 6948, _u = "Hearth" }, d[2])
    assert.same({ "ring", "idORTestSub", _u = "Sub", label = "TestSub" }, d[3])
    assert.same({ "uipanel", "map", _u = "Map" }, d[4])
    assert.same({ "petspell", "attack", _u = "Attack" }, d[5])
    assert.same({ "mount", 0, _u = "Fav" }, d[6])
    assert.same({ "imptext", "/sit", _u = "Sit" }, d[7])
    assert.same({ "idor.bag", "food", _u = "Food" }, d[8])
    local sub = env.OPie.rings.idORTestSub
    assert.equal("TestSub", sub.name)
    assert.is_true(sub.internal)
  end)

  it("hands OPie copies, so OPie's mutations do not reach the registry", function()
    -- Real OPie writes sliceToken into the desc it is given (RK_SanitizeDescription).
    local opie = T.Stub.new()
    local add = opie.CustomRings.AddDefaultRing
    opie.CustomRings.AddDefaultRing = function(self, name, desc)
      add(opie.CustomRings, name, desc)
      desc[1].sliceToken, desc.v = "mutated", 99
    end
    local env = registry(opie)
    local s = env.idOR.slice.spell(1, "A")
    env.idOR.Ring{ key = "C", slices = { s } }
    env.idOR.RegisterAll()
    assert.is_nil(s.sliceToken)
    assert.equal(1, opie.rings.idORC.v)
  end)

  it("errors on an invalid token", function()
    local idOR = registry().idOR
    assert.has_error(function() idOR.slice.spell(1, "bad token") end)
    assert.has_error(function() idOR.slice.spell(1, "a1") end)
    assert.has_error(function() idOR.slice.spell(1, "") end)
    assert.has_error(function() idOR.slice.spell(1, nil) end)
    assert.has_error(function() idOR.Ring{ key = "1abc", slices = { idOR.slice.spell(1, "A") } } end)
    assert.has_error(function() idOR.Ring{ key = "a_b", slices = { idOR.slice.spell(1, "A") } } end)
  end)

  it("errors on a duplicate token within a ring", function()
    local idOR = registry().idOR
    assert.has_error(function()
      idOR.Ring{ key = "D", slices = { idOR.slice.spell(1, "A"), idOR.slice.spell(2, "A") } }
    end, nil)
  end)

  it("errors on a duplicate token across rings", function()
    local idOR = registry().idOR
    idOR.Ring{ key = "AB", slices = { idOR.slice.spell(1, "c") } }
    -- "A".."Bc" spells the same token as "AB".."c".
    local ok, err = pcall(idOR.Ring, { key = "A", slices = { idOR.slice.spell(2, "Bc") } })
    assert.is_false(ok)
    assert.truthy(tostring(err):match("duplicate token idORABc"), err)
  end)

  it("errors on a duplicate key", function()
    local idOR = registry().idOR
    idOR.Ring{ key = "K", slices = { idOR.slice.spell(1, "A") } }
    local ok, err = pcall(idOR.Ring, { key = "K", slices = { idOR.slice.spell(1, "B") } })
    assert.is_false(ok)
    assert.truthy(tostring(err):match("key K is already defined"), err)
  end)

  it("errors on a nil slice", function()
    local idOR = registry().idOR
    local missing
    local ok, err = pcall(idOR.Ring, { key = "N", slices = { idOR.slice.spell(1, "A"), missing, idOR.slice.spell(2, "B") } })
    assert.is_false(ok)
    assert.truthy(tostring(err):match("slice 2 is nil"), err)
  end)

  it("errors on hand-made slices, empty rings, hotkeys and unknown fields", function()
    local idOR = registry().idOR
    assert.has_error(function() idOR.Ring{ key = "H", slices = { { "spell", 1, _u = "A" } } } end)
    assert.has_error(function() idOR.Ring{ key = "E", slices = {} } end)
    assert.has_error(function() idOR.Ring{ key = "E" } end)
    assert.has_error(function() idOR.Ring{ key = "Z", hotkey = "ALT-Z", slices = { idOR.slice.spell(1, "A") } } end)
    assert.has_error(function() idOR.Ring{ key = "Z", colour = 1, slices = { idOR.slice.spell(1, "A") } } end)
    assert.has_error(function() idOR.slice.spell(1, "A", { hotkey = "ALT-Q" }) end)
    assert.has_error(function() idOR.slice.spell(1, "A", { _u = "B" }) end)
    assert.has_error(function() idOR.slice.spell(1, "A", { sliceToken = "x" }) end)
    assert.has_error(function() idOR.slice.spell(0, "A") end)
    assert.has_error(function() idOR.slice.item("6948", "A") end)
    assert.has_error(function() idOR.slice.ring("Bad Key", "A") end)
    assert.has_error(function() idOR.slice.mount(-1, "A") end)
    assert.has_error(function() idOR.slice.custom("x", nil, "A") end)
    assert.has_error(function() idOR.slice.bag("Food", 1, "A") end)
    assert.has_error(function() idOR.slice.bag("food", 0, "A") end)
    assert.has_error(function() idOR.slice.bag("food", "12", "A") end)
  end)

  it("builds idor.bag slices with category, cap and opts", function()
    local s = registry().idOR.slice.bag("water", 12, "Items", { embed = true })
    assert.equal("idor.bag", s[1])
    assert.equal("water", s[2])
    assert.equal(12, s[3])
    assert.is_true(s.embed)
    assert.equal("Items", s._u)
  end)

  it("reports the error at the caller's line (error level 2)", function()
    local idOR = registry().idOR
    local ok, err = pcall(function() idOR.Ring{ key = "K", slices = {} } end)
    assert.is_false(ok)
    assert.truthy(tostring(err):match("Registry%.test%.lua:%d+:"), err)
  end)
end)

describe("idOR.Extend", function()
  it("appends slices to a ring defined in any file, with that ring's token prefix", function()
    local env = registry()
    local idOR = env.idOR
    idOR.Extend("Rogue", { idOR.slice.custom("idor.bag", "poison", "Poisons") })
    idOR.Ring{ key = "Rogue", limit = "ROGUE", slices = { idOR.slice.spell(1784, "Stealth") } }
    idOR.RegisterAll()
    local d = env.OPie.rings.idORRogue
    assert.equal(2, #d)
    assert.equal("Stealth", d[1]._u)
    assert.same({ "idor.bag", "poison", _u = "Poisons" }, d[2])
  end)

  it("errors when the token clashes with the ring's own", function()
    local idOR = registry().idOR
    idOR.Ring{ key = "R", slices = { idOR.slice.spell(1, "A") } }
    assert.has_error(function() idOR.Extend("R", { idOR.slice.spell(2, "A") }) end)
  end)

  it("errors at RegisterAll when the ring does not exist", function()
    local idOR = registry().idOR
    idOR.Extend("Nope", { idOR.slice.spell(1, "A") })
    local ok, err = pcall(idOR.RegisterAll)
    assert.is_false(ok)
    assert.truthy(tostring(err):match("no ring with key Nope"), err)
  end)
end)

describe("idOR.RegisterAll", function()
  it("prints one line and registers nothing when OPie is missing", function()
    local env = T.load{ opie = false }
    assert.equal(1, #env.printed)
    assert.truthy(env.printed[1]:match("AddDefaultRing is missing"))
  end)

  it("prints one line when CustomRings lacks AddDefaultRing", function()
    local env = T.load{ opie = { CustomRings = {} } }
    assert.equal(1, #env.printed)
  end)

  it("is silent when OPie is there", function()
    assert.same({}, T.load().printed)
  end)

  it("may run only once, and closes Ring and Extend", function()
    local idOR = T.load().idOR
    assert.has_error(function() idOR.RegisterAll() end)
    assert.has_error(function() idOR.Ring{ key = "Late", slices = { idOR.slice.spell(1, "A") } } end)
    assert.has_error(function() idOR.Extend("MicroMenu", { idOR.slice.spell(1, "A") }) end)
  end)

  it("propagates OPie's loadLock assert (registering after PLAYER_LOGIN)", function()
    local opie = T.Stub.new()
    opie.login()
    assert.has_error(function() T.load{ opie = opie } end)
  end)
end)

describe("idOR.ActionBook", function()
  it("asks OPie for ActionBook 2.14", function()
    local env = registry()
    local ab = env.idOR.ActionBook()
    assert.equal(env.OPie.ab, ab)
    assert.same({ { 2, 14 } }, env.OPie.ActionBook.compatibleCalls)
    local create, describe = function() end, function() end
    ab:RegisterActionType("idor.x", create, describe, 1)
    assert.same({ { "RegisterActionType", "idor.x", create, describe, 1 } }, ab.calls)
    assert.has_error(function() ab:RegisterActionType("idor.y", 1) end)
  end)

  it("is nil without OPie", function()
    assert.is_nil(T.load{ opie = false }.idOR.ActionBook())
  end)
end)
