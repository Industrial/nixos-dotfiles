-- /idor audit (Audit.lua): relevance by class/faction, unknown spells, nested rings OPie lacks, and no
-- errors without OPie, without WoW APIs or in combat.
local T = idORTest

local RELEVANT = { DRUID = true, Alliance = true, ["Leaf-Realm"] = true }

-- A druid with stubbed WoW APIs. opts.known(id) answers IsPlayerSpell; opts.opie as in T.load.
local function druid(opts)
  opts = opts or {}
  local w = T.Bag.world()
  w.SlashCmdList = {}
  local env = T.load({ world = w, opie = opts.opie })
  local chat = {}
  env.DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) chat[#chat + 1] = m end }
  env.UnitClass = function() return "Druid", "DRUID", 11 end
  env.UnitFactionGroup = function() return "Alliance", "Alliance" end
  env.UnitFullName = function() return "Leaf", "Realm" end
  env.IsPlayerSpell = opts.known or function() return true end
  env.C_Spell = { GetSpellName = function(id) return "Spell" .. id end }
  return env, chat
end

local function find(lines, needle)
  for _, l in ipairs(lines) do
    if l:find(needle, 1, true) then return l end
  end
end

-- OPie's GetRingInfo answers only for rings it synced, i.e. relevant ones (CustomRings.lua).
local function relevantOPie()
  local opie = T.Stub.new()
  function opie.GetRingInfo(self, name)
    local d = self.rings[name]
    if d and (d.limit == nil or RELEVANT[d.limit]) then return d.name, name end
  end
  return opie
end

describe("/idor audit", function()
  it("lists the druid's own and the generic rings, never another class's", function()
    local env, chat = druid()
    assert.equal(0, env.idOR.Audit())
    for _, name in ipairs({ "idORDruid]", "idORDruidShapeshiftForms]", "idORConsumables]", "idORMicroMenu]",
      "idORTravel]", "idORMounts]", "idORPet]" }) do
      assert.truthy(find(chat, "[" .. name), name)
    end
    for _, name in ipairs({ "[idORHunter]", "[idORHunterPet]", "[idORRoguePoisons]", "[idORMage]" }) do
      assert.is_nil(find(chat, name), name)
    end
    for _, l in ipairs(chat) do assert.equal("|cff33ff99idOR|r ", l:sub(1, 17)) end
    assert.truthy(find(chat, "Druid [idORDruid]: 14 slices, 0 unknown spells"))
  end)

  it("lists every unknown spell under its ring as id and name", function()
    local env, chat = druid({ known = function(id) return id ~= 20484 and id ~= 5487 end })
    assert.equal(2, env.idOR.Audit())
    assert.truthy(find(chat, "Druid [idORDruid]: 14 slices, 1 unknown spells"))
    assert.truthy(find(chat, "ShapeshiftForms [idORDruidShapeshiftForms]: 7 slices, 1 unknown spells"))
    assert.truthy(find(chat, "  20484 Spell20484"))
    assert.truthy(find(chat, "  5487 Spell5487"))
    assert.truthy(find(chat, "2 unknown spell slices"))
  end)

  it("counts other classes' spells in generic rings without listing them", function()
    local env, chat = druid({ known = function() return false end })
    env.idOR.Audit()
    assert.truthy(find(chat, "Pet [idORPet]: 12 slices, 0 unknown spells (+5 other-class)"))
    assert.is_nil(find(chat, "  883 "))  -- Call Pet (hunter)
    assert.truthy(find(chat, "  18960 Spell18960"))  -- Teleport: Moonglade (druid) in Travel
    assert.truthy(find(chat, "  783 Spell783"))  -- Travel Form in Mounts and ShapeshiftForms
  end)

  it("counts a spell as known when any spell API knows it", function()
    local env, chat = druid({ known = function() return false end })
    env.C_SpellBook = { IsSpellKnown = function() return true end }
    assert.equal(0, env.idOR.Audit())
    assert.truthy(find(chat, "spell check: C_SpellBook.IsSpellKnown/IsPlayerSpell"))
  end)

  it("does not report nested rings limited to another class (Travel's MageTeleports, Class)", function()
    local env, chat = druid({ opie = relevantOPie() })
    env.idOR.Audit()
    assert.truthy(find(chat, "Travel [idORTravel]: 6 slices, 0 unknown spells"))
    assert.is_nil(find(chat, "nested not in OPie"))
    assert.is_nil(find(chat, "GetRingInfo is missing"))
  end)

  it("names a nested ring OPie lacks when it is meant for this character", function()
    local opie = T.Stub.new()
    function opie.GetRingInfo() return nil end
    local env, chat = druid({ opie = opie })
    env.idOR.Audit()
    assert.truthy(find(chat, "nested not in OPie: idORDruidShapeshiftForms"))
    assert.is_nil(find(chat, "idORMageTeleports"))
  end)

  it("skips the nested check without OPie:GetRingInfo and says so", function()
    local env, chat = druid()
    env.idOR.Audit()
    assert.truthy(find(chat, "OPie:GetRingInfo is missing; nested-ring check skipped"))
  end)

  it("does not error without OPie", function()
    local env, chat = druid({ opie = false })
    assert.has_no.errors(function() env.idOR.Audit() end)
    assert.truthy(find(chat, "[idORDruid]"))
  end)

  it("does not error without any WoW API, printing generic rings only", function()
    local env = T.load({ opie = false })
    assert.has_no.errors(function() env.idOR.Audit() end)
    assert.truthy(find(env.printed, "spell check: none (skipped)"))
    assert.truthy(find(env.printed, "[idORTravel]"))
    assert.is_nil(find(env.printed, "[idORDruid]"))
  end)

  it("works in combat lockdown", function()
    local env, chat = druid({ known = function() return false end })
    env.world.combat = true
    assert.truthy(env.idOR.Audit() > 0)
    assert.truthy(find(chat, "  20484 Spell20484"))
  end)

  it("survives a spell API that errors", function()
    local env = druid({ known = function() error("boom") end })
    assert.has_no.errors(function() env.idOR.Audit() end)
  end)
end)

describe("/idor", function()
  it("registers the slash command", function()
    local env = druid()
    assert.equal("/idor", rawget(env, "SLASH_IDOR1"))
    assert.equal(env.idOR.Slash, env.world.SlashCmdList.IDOR)
  end)

  it("runs the audit for 'audit' and prints help otherwise", function()
    local env, chat = druid()
    env.world.SlashCmdList.IDOR("  AUDIT ")
    assert.truthy(find(chat, "[idORDruid]"))
    local n = #chat
    env.world.SlashCmdList.IDOR("")
    assert.truthy(find({ chat[n + 1] }, "/idor audit"))
    assert.is_nil(find(chat, "audit failed"))
  end)

  it("reports an audit failure as a chat line instead of an error", function()
    local env, chat = druid()
    env.idOR.Rings = function() error("broken") end
    assert.has_no.errors(function() env.idOR.Slash("audit") end)
    assert.truthy(find(chat, "audit failed"))
  end)
end)

describe("idOR.Rings", function()
  it("returns copies that do not reach the registry", function()
    local env = druid()
    local a = env.idOR.Rings()
    a[1].slices[1][2] = "changed"
    a[1].name = "changed"
    local b = env.idOR.Rings()
    assert.are_not.equal("changed", b[1].slices[1][2])
    assert.are_not.equal("changed", b[1].name)
  end)

  it("includes extensions after RegisterAll", function()
    local env = druid()
    local byKey = {}
    for _, r in ipairs(env.idOR.Rings()) do byKey[r.key] = r end
    assert.equal(#env.OPie.rings["idORDruid"], #byKey.Druid.slices)
    assert.equal(#env.OPie.rings["idORTravel"], #byKey.Travel.slices)
  end)
end)
