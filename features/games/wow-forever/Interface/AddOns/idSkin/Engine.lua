-- idSkin Engine: the panel catalogue and when each panel gets skinned.
--
--   idSkin.Panel{
--     key    = "character",                        -- unique, used by /idskin off|on
--     frame  = "CharacterFrame" | function() return frame end,
--     addon  = nil | "Blizzard_X",                 -- load-on-demand owner (S7)
--     covers = nil | { "OtherFrameName", ... },    -- extra names /idskin coverage counts as done
--     extras = nil | function(frame, kit) end,     -- panel-specific work after the pipeline
--     tabEdge = nil | "TOP" | "BOTTOM",            -- accent bar side of the panel's own tabs
--     skip   = nil | function(frame, kit) return { frames } end, -- subtrees the walk leaves alone
--   }
--
-- Rules (plan idskin, S4-S11):
--   * a panel is skinned once (T.skinned), never in combat (queued through T.CombatSafe),
--   * load-on-demand panels wait for ADDON_LOADED of their addon (or go at once if loaded),
--   * every panel runs in its own pcall: a failure prints one line and the panel stays as it is,
--   * idSkinDB.disabled[key] is read once at load: /idskin off|on takes effect after /reload.
local idSkin = {}
_G.idSkin = idSkin

idSkin.panels = {}  -- catalogue, in registration order
idSkin.byKey = {}
idSkin.started = false   -- PLAYER_LOGIN seen
idSkin.disabled = {}     -- snapshot of idSkinDB.disabled at load

local LIB = "idLibTheme-1.0"
local PREFIX = "|cff6fb3c9idSkin|r: "

function idSkin.say(text)
  local chat = _G.DEFAULT_CHAT_FRAME
  if chat and chat.AddMessage then
    chat:AddMessage(PREFIX .. text)
  else
    print(PREFIX .. text)
  end
end

-- The theme library, or nil (and one line) when it is missing.
local warnedNoLib = false
function idSkin.theme()
  local stub = _G.LibStub
  local T = stub and stub(LIB, true)
  if not T and not warnedNoLib then
    warnedNoLib = true
    idSkin.say("idLibTheme is not loaded; nothing is skinned.")
  end
  return T
end

---------------------------------------------------------------------------
-- Catalogue
---------------------------------------------------------------------------
local function fail(msg) error("idSkin.Panel: " .. msg, 3) end

function idSkin.Panel(spec)
  if type(spec) ~= "table" then fail("expects a table") end
  local key = spec.key
  if type(key) ~= "string" or key == "" then fail("key must be a non-empty string") end
  if idSkin.byKey[key] then fail("duplicate key '" .. key .. "'") end
  local f = spec.frame
  if type(f) ~= "string" and type(f) ~= "function" then
    fail("panel '" .. key .. "' needs frame = a global name or a function")
  end
  if f == "" then fail("panel '" .. key .. "' has an empty frame name") end
  if spec.addon ~= nil and type(spec.addon) ~= "string" then fail("panel '" .. key .. "': addon must be a string") end
  if spec.extras ~= nil and type(spec.extras) ~= "function" then fail("panel '" .. key .. "': extras must be a function") end
  if spec.covers ~= nil and type(spec.covers) ~= "table" then fail("panel '" .. key .. "': covers must be a list of names") end
  if spec.tabEdge ~= nil and spec.tabEdge ~= "TOP" and spec.tabEdge ~= "BOTTOM" then
    fail("panel '" .. key .. "': tabEdge must be \"TOP\" or \"BOTTOM\"")
  end
  if spec.skip ~= nil and type(spec.skip) ~= "function" then fail("panel '" .. key .. "': skip must be a function") end
  local panel = {
    key = key, frame = f, addon = spec.addon, extras = spec.extras, covers = spec.covers,
    tabEdge = spec.tabEdge, skip = spec.skip,
    state = "pending", -- pending | queued | skinned | disabled | missing | error
  }
  idSkin.panels[#idSkin.panels + 1] = panel
  idSkin.byKey[key] = panel
  return panel
end

---------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------
function idSkin.addonLoaded(name)
  if not name then return true end
  local C = _G.C_AddOns
  local check = (C and C.IsAddOnLoaded) or _G.IsAddOnLoaded
  if not check then return false end
  local loaded = check(name)
  return loaded and true or false
end

local function inCombat()
  local f = _G.InCombatLockdown
  return f and f() and true or false
end

function idSkin.resolve(panel)
  local f = panel.frame
  if type(f) == "function" then return f() end
  return _G[f]
end

-- The global name a panel stands for (for /idskin coverage), if it can tell.
function idSkin.frameName(panel)
  if type(panel.frame) == "string" then return panel.frame end
  return panel.resolvedName
end

-- One line per panel failure, then nothing more from that panel.
function idSkin.report(panel, err)
  if panel.reported then return end
  panel.reported = true
  idSkin.say(panel.key .. " left stock: " .. tostring(err))
end

---------------------------------------------------------------------------
-- Kit: what a panel's extras may use (S4, S5, S8)
---------------------------------------------------------------------------
-- kit.after(funcName, fn) / kit.after(table, methodName, fn): hooksecurefunc post-hook.
-- kit.onShow(frame, fn): HookScript("OnShow") post-hook.
-- Both run fn through T.CombatSafe and a pcall; they return true when the hook went in.
local function guardedRun(panel, fn, ...)
  local T = idSkin.theme()
  if not T then return end
  T.CombatSafe.run(function(...)
    local ok, err = pcall(fn, ...)
    if not ok then idSkin.report(panel, err) end
  end, ...)
end

function idSkin.newKit(panel, T)
  local P = idSkin.Pipeline
  local kit = { T = T, panel = panel }
  kit.child = P.child
  kit.hide = P.hide
  kit.isChrome = P.isChrome
  kit.stripChrome = P.stripChrome
  kit.surface = function(frame, level) if frame then T.applySurface(frame, level or 1) end end
  kit.accentEdge = function(frame, side) if frame then T.applyAccentEdge(frame, side or "TOP") end end
  kit.walk = function(frame, depth) return P.walk(frame, T, depth or 1, panel) end

  -- kit.title(frame [, role]): the panel's title text in the theme's panelTitle role (font and
  -- colour only; the text is Blizzard's). Looks in the usual places, each guarded:
  -- TitleContainer.TitleText, .TitleText, Header.Text, and the globals <Name>TitleText and
  -- <Name>HeaderText. Returns how many font strings it styled.
  function kit.title(frame, role)
    if type(frame) ~= "table" then return 0 end
    local found = {}
    found[1] = P.child(frame, "TitleContainer", "TitleText")
    found[2] = P.child(frame, "TitleText")
    found[3] = P.child(frame, "Header", "Text")
    local name = P.call(frame, "GetName")
    if type(name) == "string" then
      found[4] = P.child(_G, name .. "TitleText")
      found[5] = P.child(_G, name .. "HeaderText")
    end
    local seen, n = {}, 0
    for i = 1, 5 do
      local fs = found[i]
      if fs and not seen[fs] and P.objectType(fs) == "FontString" then
        seen[fs] = true
        T.applyText(fs, role or "panelTitle")
        n = n + 1
      end
    end
    return n
  end

  -- kit.tabs(owner): re-applies the selected state to the tabs the walk found on owner (for a
  -- re-skin hook on a tab system that does not go through PanelTemplates_UpdateTabs).
  function kit.tabs(owner)
    local list = P.tabsOf(owner)
    if not list then return 0 end
    for _, tab in ipairs(list) do pcall(T.widgets.tab, tab, P.tabSelected(owner, tab)) end
    return #list
  end

  function kit.after(a, b, c)
    local hook = _G.hooksecurefunc
    if not hook then return false end
    if type(a) == "table" then
      if type(b) ~= "string" or type(a[b]) ~= "function" or type(c) ~= "function" then return false end
      hook(a, b, function(...) guardedRun(panel, c, ...) end)
      return true
    end
    if type(a) ~= "string" or type(_G[a]) ~= "function" or type(b) ~= "function" then return false end
    hook(a, function(...) guardedRun(panel, b, ...) end)
    return true
  end

  function kit.onShow(frame, fn)
    if type(frame) ~= "table" or type(frame.HookScript) ~= "function" or type(fn) ~= "function" then
      return false
    end
    frame:HookScript("OnShow", function(f, ...) guardedRun(panel, fn, f, ...) end)
    return true
  end

  return kit
end

---------------------------------------------------------------------------
-- Skinning one panel
---------------------------------------------------------------------------
-- Runs out of combat only. Returns the new state.
function idSkin.skinOne(panel)
  if panel.state == "skinned" or panel.state == "error" or panel.state == "disabled" then
    return panel.state
  end
  local T = idSkin.theme()
  if not T then return panel.state end
  if inCombat() then return idSkin.queue(panel) end
  local ok, res = pcall(function()
    local frame = idSkin.resolve(panel)
    if type(frame) ~= "table" then return "missing" end
    if frame.GetName then
      local okName, name = pcall(frame.GetName, frame)
      if okName and type(name) == "string" then panel.resolvedName = name end
    end
    if T.skinned(frame, "idSkin:" .. panel.key) then
      idSkin.Pipeline.skin(frame, panel, idSkin.newKit(panel, T), T)
    end
    return "skinned"
  end)
  if ok then
    panel.state = res
  else
    panel.state = "error"
    panel.err = res
    idSkin.report(panel, res)
  end
  return panel.state
end

function idSkin.queue(panel)
  if panel.state == "queued" then return "queued" end
  local T = idSkin.theme()
  if not T then return panel.state end
  panel.state = "queued"
  T.CombatSafe.run(function()
    panel.state = "pending"
    idSkin.skinOne(panel)
  end)
  return panel.state
end

-- Every panel whose time has come: not done, not disabled, its addon loaded.
function idSkin.attempt()
  if not idSkin.started then return end
  for _, panel in ipairs(idSkin.panels) do
    if idSkin.disabled[panel.key] then
      panel.state = "disabled"
    elseif (panel.state == "pending" or panel.state == "missing") and idSkin.addonLoaded(panel.addon) then
      idSkin.skinOne(panel)
    end
  end
end

---------------------------------------------------------------------------
-- Events (Start.lua wires these)
---------------------------------------------------------------------------
function idSkin.loadDB()
  local db = _G.idSkinDB
  if type(db) ~= "table" then
    db = {}
    _G.idSkinDB = db
  end
  if type(db.disabled) ~= "table" then db.disabled = {} end
  idSkin.disabled = {}
  for k, v in pairs(db.disabled) do
    if v then idSkin.disabled[k] = true end
  end
  return db
end

function idSkin.onEvent(event, arg1)
  if event == "ADDON_LOADED" then
    if arg1 == "idSkin" then
      idSkin.loadDB()
    else
      idSkin.attempt()
    end
  elseif event == "PLAYER_LOGIN" then
    idSkin.started = true
    idSkin.installTabHook()
    idSkin.attempt()
  end
end

-- Tabs change state on click: one post-hook on PanelTemplates_UpdateTabs re-applies the tab
-- helper for the tabs the walk found on that frame (S8).
function idSkin.installTabHook()
  if idSkin.tabHooked then return end
  local hook = _G.hooksecurefunc
  if not hook or type(_G.PanelTemplates_UpdateTabs) ~= "function" then return end
  idSkin.tabHooked = true
  hook("PanelTemplates_UpdateTabs", function(frame)
    local tabs = idSkin.Pipeline.tabsOf(frame)
    if not tabs then return end
    local T = idSkin.theme()
    if not T then return end
    T.CombatSafe.run(function()
      for _, tab in ipairs(tabs) do
        pcall(T.widgets.tab, tab, idSkin.Pipeline.tabSelected(frame, tab))
      end
    end)
  end)
end
