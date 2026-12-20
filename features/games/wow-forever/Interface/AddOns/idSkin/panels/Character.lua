-- idSkin panel "character": the Character frame and its tab pages.
--
-- Frame names assumed (WoW Forever, Interface 16001). Every one is guarded: a name this client
-- does not have is a no-op, the rest of the panel still skins.
--   CharacterFrame         the panel, a UIPanelWindows key. OPie's ActionBook (Libs/ActionBook/
--                          Handlers.lua:1647) opens it through PaperDollFrame and, outside the
--                          modern client, CharacterFrameTab1.
--   CharacterFrameTab1..N  Blizzard's tabs, hanging BELOW the panel (PanelTemplates: the walk finds
--                          them through CharacterFrame.numTabs). tabEdge = "TOP" puts the accent
--                          bar on the edge that touches the panel; the engine's
--                          PanelTemplates_UpdateTabs hook keeps the selected state current.
--   PaperDollFrame, PetPaperDollFrame, ReputationFrame, SkillFrame, TokenFrame, HonorFrame
--                          the tab pages, children of CharacterFrame where they exist. OPie names
--                          ReputationFrame and TokenFrame (Handlers.lua:1648-1649) but drops both
--                          entries under CI_4E (Handlers.lua:1828-1829), so they may be absent.
--                          Their own chrome texture regions are stripped (the chrome rule).
--   ReputationFrame, SkillFrame, TokenFrame
--                          lists of rows with +/- header toggles and status bars: the walk leaves
--                          them alone (skip), they sit on the panel's surface as they are.
--   CharacterFrame.InsetRight / CharacterFrameInsetRight
--                          the Cataclysm-style right inset (stats); its NineSlice and Bg go.
--   title                  kit.title: TitleContainer.TitleText or CharacterFrameTitleText.
local idSkin = _G.idSkin

local PAGES = { "PaperDollFrame", "PetPaperDollFrame", "ReputationFrame", "SkillFrame", "TokenFrame", "HonorFrame" }
local LISTS = { "ReputationFrame", "SkillFrame", "TokenFrame" }

local function existing(names)
  local out = {}
  for _, n in ipairs(names) do
    local f = _G[n]
    if type(f) == "table" then out[#out + 1] = f end
  end
  return out
end

idSkin.Panel{
  key = "character",
  frame = "CharacterFrame",
  covers = PAGES,
  tabEdge = "TOP",
  skip = function() return existing(LISTS) end,
  extras = function(frame, kit)
    for _, page in ipairs(existing(PAGES)) do kit.stripChrome(page, nil, frame) end
    local inset = kit.child(frame, "InsetRight") or kit.child(_G, "CharacterFrameInsetRight")
    if inset then
      kit.hide(kit.child(inset, "NineSlice"), frame)
      kit.hide(kit.child(inset, "Bg"), frame)
      kit.stripChrome(inset, nil, frame)
    end
    kit.title(frame)
  end,
}
