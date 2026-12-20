-- idSkin panel "spellbook": the spellbook, PlayerSpellsFrame on this client, SpellBookFrame on
-- a client without it.
--
-- Frame names assumed (WoW Forever, Interface 16001), each guarded:
--   PlayerSpellsFrame      the panel, made by the load-on-demand addon Blizzard_PlayerSpells.
--                          OPie's ActionBook names it for CI_4E (Libs/ActionBook/Handlers.lua:1826,
--                          gn = "PlayerSpellsFrame") and loads that addon on the modern client
--                          (Handlers.lua:1797-1804, which also shows .SpellBookFrame and
--                          .tabSystem.tabs).
--   PlayerSpellsFrame.tabSystem.tabs
--                          its tabs (TabSystem), hanging below the panel: the walk finds them through
--                          tabSystem.tabs, tabEdge = "TOP"; the selected state is re-applied after
--                          the frame's SetTab and the tab system's SetTabSelected (post-hooks).
--   PlayerSpellsFrame.SpellBookFrame
--                          the spellbook page; its own chrome regions are stripped.
--   SpellBookFrame         the fallback when the client has no Blizzard_PlayerSpells (older UI).
--   SpellBookFrameTabButton1..3
--                          the fallback's bottom tabs (not PanelTemplates tabs): kept out of the
--                          walk and styled as tabs here, selected when tab.bookType equals
--                          SpellBookFrame.bookType; re-applied after SpellBookFrame_Update.
--   title                  kit.title (TitleContainer.TitleText, <Name>TitleText).
--
-- No `addon` field, on purpose: with addon = "Blizzard_PlayerSpells" a client that lacks that
-- addon would wait forever and never skin its SpellBookFrame. Instead the frame function answers
-- nil until PlayerSpellsFrame exists (the panel stays "missing", and the engine retries missing
-- panels on every ADDON_LOADED, Blizzard_PlayerSpells's included), and SpellBookFrame only when
-- the client says it has no Blizzard_PlayerSpells at all.
local idSkin = _G.idSkin

local ADDON = "Blizzard_PlayerSpells"

-- Does the client have the addon (loaded or not)? nil when it cannot tell.
local function hasAddon(name)
  local C = _G.C_AddOns
  local exists = C and C.DoesAddOnExist
  if type(exists) == "function" then
    local ok, v = pcall(exists, name)
    if ok then return v and true or false end
  end
  local info = (C and C.GetAddOnInfo) or _G.GetAddOnInfo
  if type(info) == "function" then
    local ok, v = pcall(info, name)
    if ok then return v ~= nil end
  end
  return nil
end

local function resolve()
  local modern = _G.PlayerSpellsFrame
  if type(modern) == "table" then return modern end
  if hasAddon(ADDON) then return nil end -- not loaded yet: the retry picks it up
  return _G.SpellBookFrame
end

local function bookTabs()
  local out = {}
  for i = 1, 8 do
    local tab = _G["SpellBookFrameTabButton" .. i]
    if type(tab) ~= "table" then break end
    out[#out + 1] = tab
  end
  return out
end

local function legacyTabs(frame, kit)
  local tabs = bookTabs()
  local function apply()
    for _, tab in ipairs(tabs) do
      local on = tab.bookType ~= nil and tab.bookType == frame.bookType
      kit.T.widgets.tab(tab, on, { edge = "TOP" })
    end
  end
  apply()
  kit.after("SpellBookFrame_Update", apply)
end

idSkin.Panel{
  key = "spellbook",
  frame = resolve,
  covers = { "PlayerSpellsFrame", "SpellBookFrame" },
  tabEdge = "TOP",
  skip = function(frame)
    if frame == _G.SpellBookFrame and frame ~= _G.PlayerSpellsFrame then return bookTabs() end
  end,
  extras = function(frame, kit)
    if frame == _G.PlayerSpellsFrame then
      local tabSystem = kit.child(frame, "tabSystem")
      if tabSystem then
        local function apply() kit.tabs(tabSystem) end
        kit.after(frame, "SetTab", apply)
        kit.after(tabSystem, "SetTabSelected", apply)
      end
      local book = kit.child(frame, "SpellBookFrame")
      if book then kit.stripChrome(book, nil, frame) end
    else
      legacyTabs(frame, kit)
    end
    kit.title(frame)
  end,
}
