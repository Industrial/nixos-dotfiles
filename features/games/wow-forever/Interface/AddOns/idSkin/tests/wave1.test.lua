-- Wave 1 (plan idskin, leaf-wave1): Character, Spellbook, Quest log / dialog / gossip, Merchant,
-- Game Menu. Each panel is built as a fake frame shaped like the children its panel file
-- documents, then the whole addon (panels included) runs against it.
local H = idSkinTest

local KEYS = { "character", "spellbook", "questlog", "questdialog", "gossip", "merchant", "gamemenu" }
local FILES = { "panels/Character.lua", "panels/Spellbook.lua", "panels/Quest.lua", "panels/Merchant.lua", "panels/GameMenu.lua" }

local function load(opts)
  opts = opts or {}
  opts.panels = true
  return H.load(opts)
end

-- The shared promises: skinned, surface + accent edge, nothing moved or shown/hidden.
local function assertSkinned(env, key, frame)
  assert.equal("skinned", env.idSkin.byKey[key].state, key)
  assert.same({ frame, 1 }, env.T.called("applySurface", frame)[1].args)
  assert.same({ frame, "TOP" }, env.T.called("applyAccentEdge", frame)[1].args)
  assert.same({}, env.S.layoutCalls())
  for _, m in ipairs({ "Show", "Hide", "SetAlpha", "SetShown", "SetParent" }) do
    assert.same({}, env.S.calls(frame, m), key .. " " .. m)
  end
end

local function lastTab(env, tab)
  local calls = env.T.called("widgets.tab", tab)
  return calls[#calls] and calls[#calls].args
end

local function hidden(obj) return not obj:IsShown() and obj._alpha == 0 end

-- Bottom tabs the PanelTemplates way: <Name>Tab<i>, ids, numTabs, selectedTab.
local function panelTabs(S, frame, name, n, selected)
  local tabs = {}
  for i = 1, n do
    tabs[i] = S.frame{ parent = frame, type = "Button", id = i, name = name .. "Tab" .. i, global = true }
  end
  frame.numTabs, frame.selectedTab = n, selected
  return tabs
end

describe("wave 1 catalogue", function()
  it("registers every wave-1 key once", function()
    local env = load()
    for _, k in ipairs(KEYS) do assert.truthy(env.idSkin.byKey[k], k) end
    assert.equal(#KEYS, #env.idSkin.panels)
  end)

  it("the TOC lists the panel files after the comment and before Start.lua", function()
    local files = H.tocFiles()
    local lines = {}
    for line in io.lines(H.addon .. "idSkin.toc") do lines[#lines + 1] = line:gsub("\r$", "") end
    local comment, first
    for i, l in ipairs(lines) do
      if l:find("^# panels") then comment = i end
      if l == "panels\\Character.lua" then first = i end
    end
    assert.truthy(comment and first and comment < first)
    assert.same({ "Engine.lua", "Pipeline.lua", "Commands.lua" }, { files[1], files[2], files[3] })
    for i, f in ipairs(FILES) do
      assert.equal(f, files[3 + i])
      assert.truthy(io.open(H.addon .. f), f)
    end
    assert.equal("Start.lua", files[#files])
  end)

  it("every panel skins a bare frame of its name without error (missing optional children)", function()
    local env = load{ globals = { C_AddOns = {
      IsAddOnLoaded = function() return false end,
      DoesAddOnExist = function() return false end,
    } } }
    local frames = {}
    for _, name in ipairs({ "CharacterFrame", "SpellBookFrame", "QuestLogFrame", "QuestFrame", "GossipFrame", "MerchantFrame", "GameMenuFrame" }) do
      frames[name] = env.S.frame{ name = name, global = true }
    end
    assert.has_no.errors(function() env.login() end)
    assert.same({}, env.said)
    assertSkinned(env, "character", frames.CharacterFrame)
    assertSkinned(env, "spellbook", frames.SpellBookFrame)
    assertSkinned(env, "questlog", frames.QuestLogFrame)
    assertSkinned(env, "questdialog", frames.QuestFrame)
    assertSkinned(env, "gossip", frames.GossipFrame)
    assertSkinned(env, "merchant", frames.MerchantFrame)
    assertSkinned(env, "gamemenu", frames.GameMenuFrame)
  end)

  it("no frames at all: every panel is missing, nothing errors, nothing is touched", function()
    local env = load()
    assert.has_no.errors(function() env.login() end)
    for _, k in ipairs(KEYS) do assert.equal("missing", env.idSkin.byKey[k].state, k) end
    assert.equal(0, #H.mutations(env))
  end)
end)

describe("engine additions for wave 1", function()
  it("Panel validates tabEdge and skip", function()
    local env = H.load()
    local P = env.idSkin.Panel
    assert.has_error(function() P{ key = "e", frame = "E", tabEdge = "LEFT" } end)
    assert.has_error(function() P{ key = "s", frame = "S", skip = {} } end)
    assert.has_no.errors(function() P{ key = "ok", frame = "OK", tabEdge = "TOP", skip = function() end } end)
  end)

  it("tabEdge reaches the panel's own tabs only, not nested tab bars", function()
    local env = H.load()
    local S = env.S
    local f = S.frame{ name = "TFrame", global = true }
    local own = panelTabs(S, f, "TFrame", 2, 1)
    local inner = S.frame{ parent = f, name = "Inner", global = true }
    local nested = panelTabs(S, inner, "Inner", 1, 1)
    env.idSkin.Panel{ key = "t", frame = "TFrame", tabEdge = "TOP" }
    env.login()
    assert.same({ own[1], true, { edge = "TOP" } }, lastTab(env, own[1]))
    assert.same({ own[2], false, { edge = "TOP" } }, lastTab(env, own[2]))
    assert.same({ nested[1], true }, lastTab(env, nested[1]))
  end)

  it("skip keeps a subtree out of the walk; toggles and page arrows keep their art", function()
    local env = H.load()
    local S = env.S
    local f = S.frame{ name = "KFrame", global = true }
    local list = S.frame{ parent = f }
    local row = S.frame{ parent = list, type = "Button" }
    local plus = S.frame{ parent = f, type = "Button", normal = { file = "Interface\\Buttons\\UI-PlusButton-Up" } }
    local arrow = S.frame{ parent = f, type = "Button", normal = { file = "Interface\\Buttons\\UI-SpellbookIcon-NextPage-Up" } }
    local plain = S.frame{ parent = f, type = "Button" }
    env.idSkin.Panel{ key = "k", frame = "KFrame", skip = function() return { list } end }
    env.login()
    assert.equal(0, #env.T.called("widgets.button", row))
    assert.equal(0, #env.T.called("widgets.button", plus))
    assert.equal(0, #env.T.called("widgets.button", arrow))
    assert.equal(1, #env.T.called("widgets.button", plain))
  end)

  it("kit.title styles the title font strings it finds, once each", function()
    local env = H.load()
    local S = env.S
    local f = S.frame{ name = "NFrame", global = true }
    f.TitleContainer = S.frame{ parent = f }
    local a = S.fontString(f.TitleContainer, { key = "TitleText", name = "NFrameTitleText", global = true })
    local n
    env.idSkin.Panel{ key = "n", frame = "NFrame", extras = function(frame, kit) n = kit.title(frame) end }
    env.login()
    assert.equal(1, n)
    assert.same({ a, "panelTitle" }, env.T.called("applyText", a)[1].args)
  end)
end)

describe("character", function()
  local env, S, f, tabs, pd, rep, repRow, insetR, title
  before_each(function()
    env = load()
    S = env.S
    f = S.frame{ name = "CharacterFrame", global = true }
    tabs = panelTabs(S, f, "CharacterFrame", 3, 1)
    pd = S.frame{ parent = f, name = "PaperDollFrame", global = true }
    pd.chrome = S.texture(pd, { file = "Interface\\PaperDollInfoFrame\\UI-Character-General-TopLeft" })
    pd.slot = S.frame{ parent = pd, type = "Button", name = "CharacterHeadSlot" }
    pd.slot.icon = S.texture(pd.slot, { file = 136516 })
    pd.button = S.frame{ parent = pd, type = "Button" }
    rep = S.frame{ parent = f, name = "ReputationFrame", global = true }
    -- (art named "...Reputation..." would stay: "reputation" is protected content in the chrome rule)
    rep.chrome = S.texture(rep, { file = "Interface\\PaperDollInfoFrame\\UI-Character-General-TopRight" })
    repRow = S.frame{ parent = rep, type = "Button" }
    insetR = S.frame{ parent = f, key = "InsetRight" }
    insetR.nine = S.frame{ parent = insetR, key = "NineSlice" }
    insetR.bg = S.texture(insetR, { key = "Bg", atlas = "ui-frame-inset-background" })
    f.TitleContainer = S.frame{ parent = f }
    title = S.fontString(f.TitleContainer, { key = "TitleText" })
    env.login()
  end)

  it("skins the frame with surface and accent edge, nothing moved", function()
    assertSkinned(env, "character", f)
  end)

  it("styles the bottom tabs with the bar on TOP and the right one selected", function()
    assert.same({ tabs[1], true, { edge = "TOP" } }, lastTab(env, tabs[1]))
    assert.same({ tabs[2], false, { edge = "TOP" } }, lastTab(env, tabs[2]))
    assert.equal(0, #env.T.called("widgets.button", tabs[1]))
    f.selectedTab = 3
    env.PanelTemplates_UpdateTabs(f)
    assert.is_true(lastTab(env, tabs[3])[2])
    assert.is_false(lastTab(env, tabs[1])[2])
  end)

  it("strips the tab pages' chrome, keeps slots, leaves the reputation list alone", function()
    assert.is_true(hidden(pd.chrome))
    assert.is_true(hidden(rep.chrome))
    assert.equal(0, #env.T.called("widgets.button", pd.slot))
    assert.equal(1, #env.T.called("widgets.button", pd.button))
    assert.equal(0, #env.T.called("widgets.button", repRow))
    assert.is_true(pd:IsShown())
    assert.is_true(rep:IsShown())
  end)

  it("hides the right inset's decoration and themes the title", function()
    assert.is_true(hidden(insetR.nine))
    assert.is_true(hidden(insetR.bg))
    assert.same({ title, "panelTitle" }, env.T.called("applyText", title)[1].args)
  end)
end)

describe("spellbook", function()
  local function modernEnv(exists)
    return load{ globals = { C_AddOns = {
      IsAddOnLoaded = function() return false end,
      DoesAddOnExist = function(n) return exists and n == "Blizzard_PlayerSpells" end,
    } } }
  end

  local function playerSpells(S)
    local f = S.frame{ name = "PlayerSpellsFrame", global = true }
    f.SetTab = function() end
    local ts = S.frame{ parent = f, key = "tabSystem" }
    ts.SetTabSelected = function() end
    ts.tabs = {}
    for i = 1, 3 do
      ts.tabs[i] = S.frame{ parent = ts, type = "Button" }
      ts.tabs[i].isSelected = i == 2
    end
    local book = S.frame{ parent = f, key = "SpellBookFrame" }
    book.chrome = S.texture(book, { atlas = "UI-Frame-Metal-EdgeTop" })
    local cat = S.frame{ parent = book, key = "CategoryTabSystem" }
    cat.tabs = { S.frame{ parent = cat, type = "Button" } }
    cat.tabs[1].isSelected = true
    return f, ts, book, cat
  end

  it("waits for Blizzard_PlayerSpells, then skins PlayerSpellsFrame with TOP-edged tabs", function()
    local env = modernEnv(true)
    local legacy = env.S.frame{ name = "SpellBookFrame", global = true }
    env.login()
    assert.equal("missing", env.idSkin.byKey.spellbook.state)
    assert.equal(0, #env.T.called("applySurface", legacy))
    local f, ts, book, cat = playerSpells(env.S)
    env.fire("ADDON_LOADED", "Blizzard_PlayerSpells")
    assertSkinned(env, "spellbook", f)
    assert.same({ ts.tabs[2], true, { edge = "TOP" } }, lastTab(env, ts.tabs[2]))
    assert.same({ ts.tabs[1], false, { edge = "TOP" } }, lastTab(env, ts.tabs[1]))
    assert.same({ cat.tabs[1], true }, lastTab(env, cat.tabs[1]))
    assert.is_true(hidden(book.chrome))
    assert.equal("PlayerSpellsFrame", env.idSkin.frameName(env.idSkin.byKey.spellbook))
  end)

  it("re-applies the tab state after SetTab", function()
    local env = modernEnv(true)
    local f, ts = playerSpells(env.S)
    env.login()
    ts.tabs[2].isSelected, ts.tabs[3].isSelected = false, true
    f:SetTab(3)
    assert.is_true(lastTab(env, ts.tabs[3])[2])
    assert.is_false(lastTab(env, ts.tabs[2])[2])
    ts.tabs[3].isSelected, ts.tabs[1].isSelected = false, true
    ts:SetTabSelected(1)
    assert.is_true(lastTab(env, ts.tabs[1])[2])
  end)

  it("falls back to SpellBookFrame and its book tabs when the client has no Blizzard_PlayerSpells", function()
    local env = modernEnv(false)
    local S = env.S
    local f = S.frame{ name = "SpellBookFrame", global = true }
    f.bookType = "spell"
    local t1 = S.frame{ parent = f, type = "Button", name = "SpellBookFrameTabButton1", global = true }
    local t2 = S.frame{ parent = f, type = "Button", name = "SpellBookFrameTabButton2", global = true }
    t1.bookType, t2.bookType = "spell", "pet"
    rawset(env, "SpellBookFrame_Update", function() end)
    env.login()
    assertSkinned(env, "spellbook", f)
    assert.same({ t1, true, { edge = "TOP" } }, lastTab(env, t1))
    assert.same({ t2, false, { edge = "TOP" } }, lastTab(env, t2))
    assert.equal(0, #env.T.called("widgets.button", t1))
    f.bookType = "pet"
    env.SpellBookFrame_Update()
    assert.is_true(lastTab(env, t2)[2])
    assert.is_false(lastTab(env, t1)[2])
  end)
end)

describe("quest log", function()
  local env, S, f, listRow, abandon, inner, outer, named
  before_each(function()
    env = load()
    S = env.S
    rawset(env, "QuestFrame_SetTextColor", function() end)
    rawset(env, "QuestFrame_SetTitleTextColor", function() end)
    f = S.frame{ name = "QuestLogFrame", global = true }
    f.chrome = S.texture(f, { file = "Interface\\QuestFrame\\UI-QuestLog-TopLeft" })
    local list = S.frame{ parent = f, type = "ScrollFrame", name = "QuestLogListScrollFrame", global = true }
    listRow = S.frame{ parent = list, type = "Button" }
    local detail = S.frame{ parent = f, type = "ScrollFrame", name = "QuestLogDetailScrollFrame", global = true }
    local child = S.frame{ parent = detail }
    inner = S.fontString(child, {})
    named = S.fontString(child, { name = "QuestLogQuestTitle", global = true })
    abandon = S.frame{ parent = f, type = "Button", name = "QuestLogFrameAbandonButton" }
    outer = S.fontString(S.frame{ name = "Elsewhere" }, {})
    env.login()
  end)

  it("skins the frame, flattens its buttons and leaves the list rows alone", function()
    assertSkinned(env, "questlog", f)
    assert.is_true(hidden(f.chrome))
    assert.equal(1, #env.T.called("widgets.button", abandon))
    assert.equal(0, #env.T.called("widgets.button", listRow))
  end)

  it("keeps quest text readable: named texts now, setter colours re-done inside the frame only", function()
    assert.equal(1, #S.calls(named, "SetTextColor"))
    env.QuestFrame_SetTextColor(inner, "Parchment")
    env.QuestFrame_SetTitleTextColor(inner, "Parchment")
    assert.equal(2, #S.calls(inner, "SetTextColor"))
    env.QuestFrame_SetTextColor(outer, "Parchment")
    assert.equal(0, #S.calls(outer, "SetTextColor"))
  end)
end)

describe("quest dialog", function()
  it("strips its pages, skips the scroll text, keeps the greeting readable on every show", function()
    local env = load()
    local S = env.S
    local f = S.frame{ name = "QuestFrame", global = true }
    local page = S.frame{ parent = f, name = "QuestFrameDetailPanel", global = true }
    page.chrome = S.texture(page, { file = "Interface\\QuestFrame\\UI-QuestDetails-TopLeft" })
    local scroll = S.frame{ parent = page, type = "ScrollFrame", name = "QuestDetailScrollFrame", global = true }
    local titleRow = S.frame{ parent = scroll, type = "Button" }
    local accept = S.frame{ parent = page, type = "Button", name = "QuestFrameAcceptButton" }
    local greeting = S.fontString(page, { name = "GreetingText", global = true })
    env.login()
    assertSkinned(env, "questdialog", f)
    assert.is_true(hidden(page.chrome))
    assert.is_true(page:IsShown())
    assert.equal(0, #env.T.called("widgets.button", titleRow))
    assert.equal(1, #env.T.called("widgets.button", accept))
    assert.equal(1, #S.calls(greeting, "SetTextColor"))
    f:Fire("OnShow")
    assert.equal(2, #S.calls(greeting, "SetTextColor"))
    assert.equal(0, #S.calls(f, "SetScript"))
  end)
end)

describe("gossip", function()
  it("skins the frame, skips the option list, flattens goodbye", function()
    local env = load()
    local S = env.S
    local f = S.frame{ name = "GossipFrame", global = true }
    local gp = S.frame{ parent = f, key = "GreetingPanel" }
    local box = S.frame{ parent = gp, key = "ScrollBox" }
    local option = S.frame{ parent = box, type = "Button" }
    local bye = S.frame{ parent = gp, type = "Button", key = "GoodbyeButton" }
    env.login()
    assertSkinned(env, "gossip", f)
    assert.equal(0, #env.T.called("widgets.button", option))
    assert.equal(1, #env.T.called("widgets.button", bye))
  end)
end)

describe("merchant", function()
  local env, S, f, tabs, itemButton, nextPage, money, extra
  before_each(function()
    env = load()
    S = env.S
    f = S.frame{ name = "MerchantFrame", global = true }
    tabs = panelTabs(S, f, "MerchantFrame", 2, 1)
    local slot = S.frame{ parent = f, name = "MerchantItem1" }
    itemButton = S.frame{ parent = slot, type = "Button", name = "MerchantItem1ItemButton" }
    itemButton.icon = S.texture(itemButton, { file = 134400 })
    nextPage = S.frame{ parent = f, type = "Button", name = "MerchantNextPageButton",
      normal = { file = "Interface\\Buttons\\UI-SpellbookIcon-NextPage-Up" } }
    money = S.frame{ parent = f, key = "MoneyInset" }
    money.nine = S.frame{ parent = money, key = "NineSlice" }
    extra = S.frame{ parent = f, name = "MerchantExtraCurrencyInset", global = true }
    extra.bg = S.texture(extra, { key = "Bg", file = 136000 })
    env.login()
  end)

  it("skins the frame, keeps item buttons and page arrows", function()
    assertSkinned(env, "merchant", f)
    assert.equal(0, #env.T.called("widgets.button", itemButton))
    assert.equal(0, #env.T.called("widgets.button", nextPage))
  end)

  it("styles the merchant and buyback tabs, TOP-edged, and follows the selection", function()
    assert.same({ tabs[1], true, { edge = "TOP" } }, lastTab(env, tabs[1]))
    assert.same({ tabs[2], false, { edge = "TOP" } }, lastTab(env, tabs[2]))
    f.selectedTab = 2
    env.PanelTemplates_UpdateTabs(f)
    assert.is_true(lastTab(env, tabs[2])[2])
    assert.is_false(lastTab(env, tabs[1])[2])
  end)

  it("hides the money insets' decoration, keyed or global", function()
    assert.is_true(hidden(money.nine))
    assert.is_true(hidden(extra.bg))
    assert.is_true(money:IsShown())
    assert.is_true(extra:IsShown())
  end)
end)

describe("game menu", function()
  it("flattens its buttons (pooled ones on show), strips the header, themes the header text", function()
    local env = load()
    local S = env.S
    local f = S.frame{ name = "GameMenuFrame", global = true }
    local header = S.frame{ parent = f, key = "Header" }
    header.art = S.texture(header, { file = "Interface\\DialogFrame\\UI-DialogBox-Header" })
    local text = S.fontString(header, { key = "Text" })
    local border = S.frame{ parent = f, key = "Border" }
    local options = S.frame{ parent = f, type = "Button", name = "GameMenuButtonOptions" }
    env.login()
    assertSkinned(env, "gamemenu", f)
    assert.is_true(hidden(header.art))
    assert.is_true(hidden(border))
    assert.is_true(header:IsShown())
    assert.same({ text, "panelTitle" }, env.T.called("applyText", text)[1].args)
    assert.equal(1, #env.T.called("widgets.button", options))
    local pooled = S.frame{ parent = f, type = "Button" }
    f:Fire("OnShow")
    assert.equal(1, #env.T.called("widgets.button", pooled))
    assert.same({}, S.layoutCalls())
  end)

  it("a game menu button pressed in combat is re-walked only after combat", function()
    local env = load()
    local S = env.S
    local f = S.frame{ name = "GameMenuFrame", global = true }
    env.login()
    local pooled = S.frame{ parent = f, type = "Button" }
    env.world.inCombat = true
    f:Fire("OnShow")
    assert.equal(0, #env.T.called("widgets.button", pooled))
    env.regen()
    assert.equal(1, #env.T.called("widgets.button", pooled))
  end)
end)

describe("kill switch", function()
  it("a wave-1 panel switched off stays stock while the others skin", function()
    local env = load{ db = { disabled = { merchant = true } } }
    local m = env.S.frame{ name = "MerchantFrame", global = true }
    local g = env.S.frame{ name = "GameMenuFrame", global = true }
    env.login()
    assert.equal("disabled", env.idSkin.byKey.merchant.state)
    assert.equal(0, #env.T.called("applySurface", m))
    assertSkinned(env, "gamemenu", g)
  end)
end)
