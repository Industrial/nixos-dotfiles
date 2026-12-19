local H = idSkinTest

local function joined(lines) return table.concat(lines, "\n") end

describe("/idskin", function()
  it("registers the slash command and prints help for no or unknown arguments", function()
    local env = H.load()
    assert.equal("/idskin", env.SLASH_IDSKIN1)
    assert.is_function(env.SlashCmdList.IDSKIN)
    env.SlashCmdList.IDSKIN("")
    assert.truthy(joined(env.said):find("/idskin coverage"))
    assert.truthy(joined(env.idSkin.Commands.run("what")):find("/idskin list"))
  end)

  it("list shows every panel with its state", function()
    local env = H.load{ db = { disabled = { off = true } } }
    H.panelFrame(env.S, "AFrame")
    H.panelFrame(env.S, "BadFrame")
    H.panelFrame(env.S, "OffFrame")
    local P = env.idSkin.Panel
    P{ key = "a", frame = "AFrame" }
    P{ key = "lod", frame = "LodFrame", addon = "Blizzard_Lod" }
    P{ key = "gone", frame = "GoneFrame" }
    P{ key = "bad", frame = "BadFrame", extras = function() error("x") end }
    P{ key = "off", frame = "OffFrame" }
    P{ key = "fight", frame = function() return nil end }
    env.login()
    local out = joined(env.idSkin.Commands.run("list"))
    assert.truthy(out:find("a %(AFrame%): skinned"))
    assert.truthy(out:find("lod %(LodFrame%): pending %(Blizzard_Lod not loaded%)"))
    assert.truthy(out:find("gone %(GoneFrame%): missing"))
    assert.truthy(out:find("bad %(BadFrame%): error"))
    assert.truthy(out:find("off %(OffFrame%): disabled"))
    assert.truthy(out:find("fight %(function%): missing"))
  end)

  it("list shows queued panels while in combat", function()
    local env = H.load()
    H.panelFrame(env.S, "AFrame")
    env.idSkin.Panel{ key = "a", frame = "AFrame" }
    env.world.inCombat = true
    env.login()
    assert.truthy(joined(env.idSkin.Commands.run("list")):find("a %(AFrame%): queued"))
  end)

  it("off and on set the kill switch in idSkinDB, effective after /reload", function()
    local env = H.load()
    H.panelFrame(env.S, "AFrame")
    env.idSkin.Panel{ key = "a", frame = "AFrame" }
    env.login()
    assert.truthy(joined(env.idSkin.Commands.run("off a")):find("a is off after /reload"))
    assert.is_true(env.idSkinDB.disabled.a)
    assert.equal("skinned", env.idSkin.byKey.a.state) -- this session is unchanged
    assert.truthy(joined(env.idSkin.Commands.run("list")):find("off after /reload"))
    env.idSkin.Commands.run("on a")
    assert.is_nil(env.idSkinDB.disabled.a)
    assert.truthy(joined(env.idSkin.Commands.run("off nope")):find("no panel 'nope'"))
    assert.truthy(joined(env.idSkin.Commands.run("off")):find("which panel"))
  end)

  it("a panel switched off is left alone after the reload", function()
    local env = H.load()
    H.panelFrame(env.S, "AFrame")
    env.idSkin.Panel{ key = "a", frame = "AFrame" }
    env.login()
    env.idSkin.Commands.run("off a")
    local db = env.idSkinDB
    local env2 = H.load{ db = db }
    local p = H.panelFrame(env2.S, "AFrame")
    env2.idSkin.Panel{ key = "a", frame = "AFrame" }
    env2.login()
    assert.equal("disabled", env2.idSkin.byKey.a.state)
    assert.equal(0, #env2.T.called("applySurface", p.frame))
  end)

  it("coverage lists the UIPanelWindows keys and UISpecialFrames names no panel covers", function()
    local env = H.load{
      UIPanelWindows = { CharacterFrame = { area = "left" }, MerchantFrame = {}, TalentFrame = {} },
      UISpecialFrames = { "GameMenuFrame", "StaticPopup1", "CharacterFrame" },
    }
    env.S.frame{ name = "MerchantFrame", global = true }
    env.S.frame{ name = "StaticPopup1", global = true }
    local fnFrame = env.S.frame{ name = "GameMenuFrame" }
    env.idSkin.Panel{ key = "character", frame = "CharacterFrame", covers = { "StaticPopup1" } }
    env.idSkin.Panel{ key = "menu", frame = function() return fnFrame end }
    env.login()
    assert.same({ "MerchantFrame", "TalentFrame" }, env.idSkin.Commands.uncovered())
    local out = env.idSkin.Commands.run("coverage")
    assert.truthy(out[1]:find("2 not covered"))
    assert.equal("  MerchantFrame", out[2])
    assert.equal("  TalentFrame (not loaded)", out[3])
  end)

  it("coverage says so when everything is covered", function()
    local env = H.load{ UIPanelWindows = { AFrame = {} } }
    env.idSkin.Panel{ key = "a", frame = "AFrame" }
    assert.truthy(env.idSkin.Commands.run("coverage")[1]:find("every"))
  end)
end)
