-- busted helper: loads idSkin into a sandbox, in TOC order, against a recording idLibTheme stub.
--   local env = idSkinTest.load()                 -- the engine (TOC order, panels/*.lua left out)
--   local env = idSkinTest.load{ panels = true }  -- the whole TOC, the catalogue included
--   local env = idSkinTest.load{ theme = false }  -- no idLibTheme registered
--   local env = idSkinTest.load{ db = { disabled = { x = true } } }
-- env.idSkin is the addon, env.S the frame stub (frame_stub.lua), env.T the theme stub,
-- env.T.calls the theme calls in order ({ fn = "applySurface", args = {...} }),
-- env.said the chat lines, env.world the mutable world (inCombat, loaded addons).
--   env.fire(event, ...)     -- an event through Start.lua's frame
--   env.regen()              -- leave combat: env.world.inCombat = false + PLAYER_REGEN_ENABLED flush
local here = debug.getinfo(1, "S").source:sub(2):match("(.*/)")
local addon = here .. "../"
local FrameStub = dofile(here .. "frame_stub.lua")

local H = { addon = addon, FrameStub = FrameStub }

function H.tocFiles()
  local files = {}
  for line in io.lines(addon .. "idSkin.toc") do
    line = line:gsub("\r$", ""):match("^%s*(.-)%s*$")
    if line ~= "" and not line:match("^#") then files[#files + 1] = (line:gsub("\\", "/")) end
  end
  return files
end

function H.tocMeta()
  local meta = {}
  for line in io.lines(addon .. "idSkin.toc") do
    local k, v = line:match("^##%s*([^:]+):%s*(.-)%s*$")
    if k then meta[k] = v end
  end
  return meta
end

-- A recorder implementing every function of the frozen idLibTheme-1.0 API.
function H.themeStub(world)
  local T = { calls = {} }
  local function rec(fn, ...) T.calls[#T.calls + 1] = { fn = fn, args = { ... } } end
  function T.rgba(token) rec("rgba", token); return 0.1, 0.1, 0.1, 1 end
  function T.metric(name) rec("metric", name); return 1 end
  function T.applySurface(frame, level) rec("applySurface", frame, level) end
  function T.applyAccentEdge(frame, side) rec("applyAccentEdge", frame, side) end
  function T.applyFont(fs, role) rec("applyFont", fs, role) end
  function T.applyText(fs, role, text) rec("applyText", fs, role, text) end
  function T.track(text) rec("track", text); return text end
  T.widgets = {}
  for _, w in ipairs({ "button", "checkbox", "editbox", "close", "tab", "scrollbar" }) do
    T.widgets[w] = function(...) rec("widgets." .. w, ...) end
  end
  local marks = setmetatable({}, { __mode = "k" })
  function T.skinned(frame, key)
    rec("skinned", frame, key)
    marks[frame] = marks[frame] or {}
    if marks[frame][key] then return false end
    marks[frame][key] = true
    return true
  end
  local queue = {}
  T.CombatSafe = {}
  function T.CombatSafe.run(fn, ...)
    if world.inCombat then
      queue[#queue + 1] = { fn = fn, n = select("#", ...), args = { ... } }
    else
      fn(...)
    end
  end
  function T.CombatSafe.flush()
    local q = queue
    queue = {}
    for _, e in ipairs(q) do e.fn(unpack(e.args, 1, e.n)) end
  end
  function T.CombatSafe.pending() return #queue end
  -- Calls of fn (optionally only those whose first argument is obj).
  function T.called(fn, obj)
    local out = {}
    for _, c in ipairs(T.calls) do
      if c.fn == fn and (obj == nil or c.args[1] == obj) then out[#out + 1] = c end
    end
    return out
  end
  return T
end

-- Post-hook semantics of hooksecurefunc on the sandbox's tables.
local function makeHooksecurefunc(env)
  return function(a, b, c)
    local tbl, name, fn = env, a, b
    if type(a) == "table" then tbl, name, fn = a, b, c end
    local orig = assert(tbl[name], "hooksecurefunc: no " .. tostring(name))
    tbl[name] = function(...)
      local r = { orig(...) }
      fn(...)
      return unpack(r)
    end
  end
end

function H.load(opts)
  opts = opts or {}
  local S = FrameStub.new()
  local world = { inCombat = false, loaded = {}, loggedIn = false }
  for _, a in ipairs(opts.loaded or {}) do world.loaded[a] = true end
  local env = { said = {}, S = S, world = world }
  env._G = env
  env.T = opts.theme ~= false and H.themeStub(world) or nil
  local libs = { ["idLibTheme-1.0"] = env.T }
  env.LibStub = function(name, silent)
    local lib = libs[name]
    if not lib and not silent then error("Cannot find a library instance of " .. tostring(name)) end
    return lib
  end
  env.print = function(...)
    local parts = {}
    for i = 1, select("#", ...) do parts[i] = tostring((select(i, ...))) end
    env.said[#env.said + 1] = table.concat(parts, " ")
  end
  env.DEFAULT_CHAT_FRAME = { AddMessage = function(_, text) env.said[#env.said + 1] = text end }
  env.InCombatLockdown = function() return world.inCombat end
  env.C_AddOns = { IsAddOnLoaded = function(name) return world.loaded[name] == true end }
  env.IsLoggedIn = function() return world.loggedIn end
  env.hooksecurefunc = makeHooksecurefunc(env)
  env.SlashCmdList = {}
  env.UIPanelWindows = opts.UIPanelWindows or {}
  env.UISpecialFrames = opts.UISpecialFrames or {}
  env.idSkinDB = opts.db
  env.CreateFrame = function(kind, name)
    return S.frame{ type = kind, name = name }
  end
  env.PanelTemplates_UpdateTabs = function() end
  for k, v in pairs(opts.globals or {}) do env[k] = v end
  setmetatable(env, { __index = function(_, k)
    local v = S.globals[k]
    if v ~= nil then return v end
    return _G[k]
  end })
  local files = opts.only
  if not files then
    files = {}
    for _, rel in ipairs(H.tocFiles()) do
      if opts.panels or not rel:find("^panels/") then files[#files + 1] = rel end
    end
  end
  for _, rel in ipairs(files) do
    local chunk = assert(loadfile(addon .. rel))
    setfenv(chunk, env)
    chunk("idSkin", {})
  end
  env.idSkin = rawget(env, "idSkin")
  env.fire = function(event, ...)
    if event == "ADDON_LOADED" then world.loaded[(...)] = true end
    env.idSkin.eventFrame:Fire("OnEvent", event, ...)
  end
  env.regen = function()
    world.inCombat = false
    env.T.CombatSafe.flush()
  end
  -- The usual start: idSkin's own ADDON_LOADED, then PLAYER_LOGIN.
  env.login = function()
    env.fire("ADDON_LOADED", "idSkin")
    env.fire("PLAYER_LOGIN")
  end
  return env
end

-- Every recorded mutating call except Start.lua's own event frame wiring.
function H.mutations(env)
  local out = {}
  for _, e in ipairs(env.S.log) do
    if e.obj ~= env.idSkin.eventFrame then out[#out + 1] = e end
  end
  return out
end

-- A panel frame shaped like ButtonFrameTemplate / PortraitFrameTemplate, with the pieces named.
function H.panelFrame(S, name)
  local f = S.frame{ name = name or "TestFrame", global = true }
  local p = { frame = f }
  p.chromeFile = S.texture(f, { file = "Interface\\FrameGeneral\\UI-Frame-Metal" })
  p.chromePiece = S.texture(f, { file = "Interface\\PaperDollInfoFrame\\UI-Character-General-TopLeft" })
  p.chromeAtlas = S.texture(f, { atlas = "UI-Frame-Metal-CornerTopLeft" })
  p.icon = S.texture(f, { file = "Interface\\Icons\\INV_Misc_QuestionMark" })
  p.fileId = S.texture(f, { file = 136243 })
  p.flat = S.texture(f, { file = "Interface\\Buttons\\WHITE8X8" })
  p.ours = S.texture(f, { file = "Interface\\AddOns\\idLibTheme\\Media\\Edge-Frame" })
  p.colour = S.texture(f, {})
  p.portraitKeyed = S.texture(f, { file = "Interface\\FrameGeneral\\UI-Frame-Portrait", key = "portrait" })
  p.NineSlice = S.frame{ parent = f, key = "NineSlice" }
  p.Bg = S.texture(f, { key = "Bg", file = 136000 })
  p.Inset = S.frame{ parent = f, key = "Inset" }
  p.InsetNine = S.frame{ parent = p.Inset, key = "NineSlice" }
  p.InsetBg = S.texture(p.Inset, { key = "Bg", atlas = "ui-frame-inset-background" })
  p.TitleContainer = S.frame{ parent = f, key = "TitleContainer" }
  p.titleChrome = S.texture(p.TitleContainer, { atlas = "UI-Frame-TitleBar" })
  p.PortraitContainer = S.frame{ parent = f, key = "PortraitContainer" }
  p.portrait = S.texture(p.PortraitContainer, { key = "portrait", file = "Interface\\FrameGeneral\\UI-Frame-Portrait" })
  p.ring = S.texture(p.PortraitContainer, { key = "CircleMask", file = 130871 })
  p.close = S.frame{ parent = f, type = "Button", key = "CloseButton", name = name and (name .. "CloseButton") }
  p.button = S.frame{ parent = f, type = "Button" }
  p.check = S.frame{ parent = f, type = "CheckButton" }
  p.edit = S.frame{ parent = f, type = "EditBox" }
  p.iconButton = S.frame{ parent = f, type = "Button", normal = { file = "Interface\\Icons\\Spell_Nature_Bloodlust" } }
  p.itemButton = S.frame{ parent = f, type = "Button" }
  p.itemButton.icon = S.texture(p.itemButton, { file = 134400 })
  p.scrollSlider = S.frame{ parent = f, type = "Slider" }
  p.box = S.frame{ parent = f }
  p.scrollBar = S.frame{ parent = p.box, name = "TestScrollBar" }
  p.nestedButton = S.frame{ parent = p.box, type = "Button" }
  f.Tabs = {}
  f.numTabs = 2
  p.tab1 = S.frame{ parent = f, type = "Button", id = 1 }
  p.tab2 = S.frame{ parent = f, type = "Button", id = 2 }
  f.Tabs[1], f.Tabs[2] = p.tab1, p.tab2
  f.selectedTab = 2
  return p
end

_G.idSkinTest = H
return H
