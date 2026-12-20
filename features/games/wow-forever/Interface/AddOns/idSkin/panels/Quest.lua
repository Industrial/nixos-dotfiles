-- idSkin panels "questlog", "questdialog", "gossip": the quest log, the quest-giver dialog and the
-- gossip (NPC chat) frame. Three keys, so each has its own kill switch.
--
-- Frame names assumed (WoW Forever, Interface 16001), each guarded:
--   QuestLogFrame          the quest log, a UIPanelWindows key. OPie's ActionBook opens the quest
--                          log through it outside the modern client (Libs/ActionBook/
--                          Handlers.lua:1653: gw = MODERN and QuestMapFrame or QuestLogFrame).
--   QuestLogListScrollFrame, QuestLogScrollFrame, QuestLogDetailScrollFrame
--                          its quest list (rows with +/- header toggles) and the detail pane:
--                          left out of the walk; they sit on the panel surface as they are.
--   QuestFrame             the quest-giver dialog (greeting, detail, progress, reward pages).
--   QuestFrameGreetingPanel, QuestFrameDetailPanel, QuestFrameProgressPanel, QuestFrameRewardPanel
--                          its pages; their own chrome regions are stripped.
--   QuestGreetingScrollFrame, QuestDetailScrollFrame, QuestProgressScrollFrame, QuestRewardScrollFrame
--                          the scrolling text and reward lists: left out of the walk.
--   GossipFrame            the gossip frame. Its list is GossipGreetingScrollFrame (older UI) or
--                          GossipFrame.GreetingPanel.ScrollBox (newer): left out of the walk.
--   title                  kit.title on each frame.
--
-- Dark text on a dark surface. These frames print their text dark for a parchment backdrop:
-- Blizzard colours quest text through QuestFrame_SetTextColor / QuestFrame_SetTitleTextColor
-- (the material colours), and the greeting texts named below carry a dark font object. With the
-- chrome stripped that text would vanish into the surface, so each panel post-hooks both setters
-- (S8, hooksecurefunc) and re-colours, in the theme's text colour, only the font strings that sit
-- inside ITS frame (so a panel switched off keeps Blizzard's colours), and colours the named
-- texts at skin time and on every OnShow.
local idSkin = _G.idSkin

local SETTERS = { "QuestFrame_SetTextColor", "QuestFrame_SetTitleTextColor" }

local function existing(names)
  local out = {}
  for _, n in ipairs(names) do
    local f = _G[n]
    if type(f) == "table" then out[#out + 1] = f end
  end
  return out
end

-- Is region somewhere under frame (GetParent chain, capped)?
local function inside(region, frame)
  local cur = region
  for _ = 1, 12 do
    if type(cur) ~= "table" or type(cur.GetParent) ~= "function" then return false end
    local ok, parent = pcall(cur.GetParent, cur)
    if not ok then return false end
    if parent == frame then return true end
    cur = parent
  end
  return false
end

local function lighten(fs, kit)
  if type(fs) == "table" and type(fs.SetTextColor) == "function" then
    fs:SetTextColor(kit.T.rgba("text"))
  end
end

-- The setter post-hooks and the named texts (see the header).
local function readable(frame, kit, texts)
  for _, fn in ipairs(SETTERS) do
    kit.after(fn, function(fs) if inside(fs, frame) then lighten(fs, kit) end end)
  end
  local function named()
    for _, fs in ipairs(existing(texts)) do lighten(fs, kit) end
  end
  named()
  kit.onShow(frame, named)
end

idSkin.Panel{
  key = "questlog",
  frame = "QuestLogFrame",
  skip = function()
    return existing({ "QuestLogListScrollFrame", "QuestLogScrollFrame", "QuestLogDetailScrollFrame" })
  end,
  extras = function(frame, kit)
    readable(frame, kit, { "QuestLogQuestTitle", "QuestLogObjectivesText", "QuestLogQuestDescription" })
    kit.title(frame)
  end,
}

local QUEST_PAGES = { "QuestFrameGreetingPanel", "QuestFrameDetailPanel", "QuestFrameProgressPanel", "QuestFrameRewardPanel" }

idSkin.Panel{
  key = "questdialog",
  frame = "QuestFrame",
  skip = function()
    return existing({ "QuestGreetingScrollFrame", "QuestDetailScrollFrame", "QuestProgressScrollFrame", "QuestRewardScrollFrame" })
  end,
  extras = function(frame, kit)
    for _, page in ipairs(existing(QUEST_PAGES)) do kit.stripChrome(page, nil, frame) end
    readable(frame, kit, {
      "GreetingText", "CurrentQuestsText", "AvailableQuestsText", "QuestProgressTitleText",
      "QuestProgressText", "QuestProgressRequiredItemsText",
    })
    kit.title(frame)
  end,
}

idSkin.Panel{
  key = "gossip",
  frame = "GossipFrame",
  skip = function(frame, kit)
    local out = existing({ "GossipGreetingScrollFrame" })
    local box = kit.child(frame, "GreetingPanel", "ScrollBox")
    if box then out[#out + 1] = box end
    return out
  end,
  extras = function(frame, kit)
    readable(frame, kit, { "GossipGreetingText" })
    kit.title(frame)
  end,
}
