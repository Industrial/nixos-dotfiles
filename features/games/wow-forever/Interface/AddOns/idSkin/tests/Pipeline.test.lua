local H = idSkinTest

local function loaded()
  local env = H.load()
  return env, env.idSkin.Pipeline
end

local function index(calls, pred)
  for i, c in ipairs(calls) do
    if pred(c) then return i end
  end
end

describe("Pipeline.isChrome", function()
  local env, P, S
  before_each(function()
    env, P = loaded()
    S = env.S
  end)

  it("hides Blizzard chrome files and atlases", function()
    local f = S.frame{}
    assert.is_true(P.isChrome(S.texture(f, { file = "Interface\\FrameGeneral\\UI-Frame-Metal" })))
    assert.is_true(P.isChrome(S.texture(f, { file = "Interface\\DialogFrame\\UI-DialogBox-Background" })))
    assert.is_true(P.isChrome(S.texture(f, { file = "Interface\\PaperDollInfoFrame\\UI-Character-General-TopLeft" })))
    assert.is_true(P.isChrome(S.texture(f, { file = "Interface/QuestFrame/UI-QuestLog-BotRight-Bg.blp" })))
    assert.is_true(P.isChrome(S.texture(f, { atlas = "UI-Frame-Metal-CornerTopLeft" })))
    assert.is_true(P.isChrome(S.texture(f, { atlas = "ui-frame-inset-background" })))
  end)

  it("never hides icons, portraits, item or spell art, maps, numeric IDs, flat or our textures", function()
    local f = S.frame{}
    local keep = {
      { file = "Interface\\Icons\\INV_Misc_QuestionMark" },
      { file = "Interface\\CharacterFrame\\TempPortrait" },
      { file = "Interface\\FrameGeneral\\UI-Frame-Portrait" },
      { file = "Interface\\PaperDollInfoFrame\\UI-PaperDoll-Slot-Head" },
      { file = "Interface\\WorldMap\\Azeroth\\Azeroth1" },
      { file = "Interface\\SpellBook\\Spellbook-Icon" },
      { file = 136243 },
      { file = "Interface\\Buttons\\WHITE8X8" },
      { file = "Interface\\AddOns\\idLibTheme\\Media\\Frame-TopLeft" },
      { file = "Interface\\Buttons\\UI-Panel-Button-Up" },
      { atlas = "ClassIcon-Warrior" },
      { atlas = "UI-Frame-Portrait-Ring" },
      { atlas = "auctionhouse-itemicon-border" },
      {},
    }
    for _, spec in ipairs(keep) do
      assert.is_false(P.isChrome(S.texture(f, spec)), tostring(spec.file or spec.atlas))
    end
    assert.is_false(P.isChrome(S.texture(f, { name = "CharacterFramePortrait", file = "Interface\\FrameGeneral\\UI-Frame-Metal" })))
    assert.is_false(P.isChrome(S.frame{}))
  end)

  it("respects the protected set", function()
    local f = S.frame{}
    local t = S.texture(f, { file = "Interface\\FrameGeneral\\UI-Frame-Metal" })
    assert.is_false(P.isChrome(t, { [t] = true }))
  end)
end)

describe("Pipeline.skin", function()
  local env, P, S, T, p
  before_each(function()
    env, P = loaded()
    S, T = env.S, env.T
    p = H.panelFrame(S, "TestFrame")
    P.skin(p.frame, { key = "test" }, {}, T)
  end)

  it("hides chrome regions of the frame and its standard children", function()
    for _, k in ipairs({ "chromeFile", "chromePiece", "chromeAtlas", "titleChrome", "InsetBg" }) do
      assert.is_false(p[k]:IsShown(), k)
      assert.equal(0, p[k]._alpha, k)
    end
  end)

  it("keeps icons, portraits, flat, our and unknown textures", function()
    for _, k in ipairs({ "icon", "fileId", "flat", "ours", "colour", "portraitKeyed", "portrait" }) do
      assert.is_true(p[k]:IsShown(), k)
      assert.equal(0, #S.calls(p[k], "Hide"), k)
    end
  end)

  it("hides the known chrome keys", function()
    for _, k in ipairs({ "NineSlice", "Bg", "InsetNine", "ring" }) do
      assert.is_false(p[k]:IsShown(), k)
    end
  end)

  it("never moves, reparents, resizes, shows or hides the panel frame", function()
    assert.same({}, S.layoutCalls())
    assert.same({}, S.calls(p.frame, "Show"))
    assert.same({}, S.calls(p.frame, "Hide"))
    assert.same({}, S.calls(p.frame, "SetAlpha"))
    assert.same({}, S.calls(p.frame, "SetShown"))
  end)

  it("lays surfaces: frame level 1, title level 2, then the TOP accent edge", function()
    assert.same({ p.frame, 1 }, T.called("applySurface", p.frame)[1].args)
    assert.same({ p.TitleContainer, 2 }, T.called("applySurface", p.TitleContainer)[1].args)
    assert.same({ p.frame, "TOP" }, T.called("applyAccentEdge", p.frame)[1].args)
  end)

  it("gives every widget its helper and leaves icon and item buttons alone", function()
    assert.equal(1, #T.called("widgets.close", p.close))
    assert.equal(1, #T.called("widgets.button", p.button))
    assert.equal(1, #T.called("widgets.checkbox", p.check))
    assert.equal(1, #T.called("widgets.editbox", p.edit))
    assert.equal(1, #T.called("widgets.scrollbar", p.scrollSlider))
    assert.equal(1, #T.called("widgets.scrollbar", p.scrollBar))
    assert.equal(1, #T.called("widgets.button", p.nestedButton))
    assert.equal(0, #T.called("widgets.button", p.iconButton))
    assert.equal(0, #T.called("widgets.button", p.itemButton))
    assert.equal(0, #T.called("widgets.button", p.close))
    assert.equal(0, #T.called("widgets.button", p.tab1))
  end)

  it("skins tabs by PanelTemplates membership with the selected state", function()
    assert.same({ p.tab1, false }, T.called("widgets.tab", p.tab1)[1].args)
    assert.same({ p.tab2, true }, T.called("widgets.tab", p.tab2)[1].args)
    assert.same({ p.tab1, p.tab2 }, P.tabsOf(p.frame))
  end)

  it("strips, then surfaces, then walks, then runs extras", function()
    local env2, P2 = loaded()
    local q = H.panelFrame(env2.S, "OrderFrame")
    local T2 = env2.T
    local strippedBeforeSurface
    local surface0 = T2.applySurface
    T2.applySurface = function(frame, level)
      if strippedBeforeSurface == nil then
        strippedBeforeSurface = not q.chromeFile:IsShown() and not q.NineSlice:IsShown()
      end
      return surface0(frame, level)
    end
    local extrasAt
    P2.skin(q.frame, { key = "o", extras = function() extrasAt = #T2.calls end }, {}, T2)
    assert.is_true(strippedBeforeSurface)
    local surface = index(T2.calls, function(c) return c.fn == "applySurface" end)
    local edge = index(T2.calls, function(c) return c.fn == "applyAccentEdge" end)
    local widget = index(T2.calls, function(c) return c.fn:find("^widgets%.") end)
    assert.is_true(surface < edge and edge < widget and widget <= extrasAt)
  end)
end)

describe("Pipeline guards", function()
  it("a bare frame with none of the standard pieces skins without error", function()
    local env, P = loaded()
    local f = env.S.frame{ name = "Bare" }
    assert.has_no.errors(function() P.skin(f, { key = "bare" }, {}, env.T) end)
    assert.equal(1, #env.T.called("applySurface"))
    assert.equal(1, #env.T.called("applySurface", f))
    assert.equal(1, #env.T.called("applyAccentEdge", f))
  end)

  it("odd shapes do not error: non-table keys, objects without methods, throwing getters", function()
    local env, P = loaded()
    local S = env.S
    local f = S.frame{ name = "Odd" }
    f.NineSlice = "not a frame"
    f.Inset = { Bg = 5 }
    f.TitleContainer = {}
    f.PortraitContainer = { CircleMask = {} }
    f.Tabs = "nope"
    local bad = S.frame{ parent = f, type = "Button", id = 1 }
    bad.GetName = function() error("boom") end
    S.texture(f, { file = "Interface\\FrameGeneral\\X" }).GetAtlas = function() error("boom") end
    assert.has_no.errors(function() P.skin(f, { key = "odd" }, {}, env.T) end)
  end)

  it("stops the walk at depth 6", function()
    local env, P = loaded()
    local S = env.S
    local root = S.frame{}
    local cur, buttons = root, {}
    for d = 1, 8 do
      buttons[d] = S.frame{ parent = cur, type = "Button" }
      cur = S.frame{ parent = cur }
    end
    P.walk(root, env.T, 1)
    for d = 1, 6 do assert.equal(1, #env.T.called("widgets.button", buttons[d]), "depth " .. d) end
    assert.equal(0, #env.T.called("widgets.button", buttons[7]))
    assert.equal(0, #env.T.called("widgets.button", buttons[8]))
  end)

  it("skips forbidden children", function()
    local env, P = loaded()
    local root = env.S.frame{}
    local b = env.S.frame{ parent = root, type = "Button", forbidden = true }
    P.walk(root, env.T, 1)
    assert.equal(0, #env.T.called("widgets.button", b))
  end)
end)
