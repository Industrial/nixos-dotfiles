-- T.widgets.tab(tabButton, selected [, opts]): a flat tab, and its state.
--
-- Derived from idAutomation's `src/lib/ui/FlatTabs.moon` and the
-- SelectableRow treatment it uses: the selected tab carries the accent wash
-- background, a 2px accent bar and an accent label; an unselected one is a
-- lit chrome surface with a hover tint and a plain label. That selected-state
-- rule is the one part of the old style that survived the restyle, because a
-- highlight alone (no bar, no label tint) reads as unfinished.
--
-- Call it once to skin the tab and again whenever selection changes: the
-- one-off textures are made the first time only (`T.skinned`), the state is
-- applied on every call. Blizzard's own tab code re-applies font objects when
-- it selects a tab, so a skinner re-calls this from a post-hook (for example
-- on `PanelTemplates_UpdateTabs`) rather than fighting it.
--
-- `opts.edge` puts the bar on "BOTTOM" (the default, as FlatTabs does) or
-- "TOP" (for Blizzard's tabs that hang below their panel, where the edge that
-- touches the panel is the top one). Read on the first call only.

local T, minor = LibStub("idLibTheme-1.0", true)
if not T or minor ~= 1 then return end

local rawget, type = rawget, type

local function label(tab)
  local fs = T._label(tab)
  if fs then return fs end
  -- Blizzard's tab templates also keep the label as `.Text`; guarded.
  fs = rawget(tab, "Text")
  if type(fs) == "table" and type(fs.SetTextColor) == "function" then return fs end
  return nil
end

local function build(tab, opts)
  local p = T._parts(tab)
  T.applySurface(tab, 2, { backdrop = false })
  T._flatSlot(tab, "Highlight", "hover", "ADD")

  local wash = tab:CreateTexture(nil, "BACKGROUND", nil, -6)
  wash:SetAllPoints(tab)
  wash:SetColorTexture(T.rgba("accentWash"))
  p.tabWash = wash

  local bar = tab:CreateTexture(nil, "OVERLAY")
  if opts.edge == "TOP" then
    bar:SetPoint("TOPLEFT", tab, "TOPLEFT", 0, 0)
    bar:SetPoint("TOPRIGHT", tab, "TOPRIGHT", 0, 0)
  else
    bar:SetPoint("BOTTOMLEFT", tab, "BOTTOMLEFT", 0, 0)
    bar:SetPoint("BOTTOMRIGHT", tab, "BOTTOMRIGHT", 0, 0)
  end
  bar:SetHeight(T.metric("accentBar", 2))
  bar:SetColorTexture(T.rgba("accent"))
  p.tabBar = bar
end

function T.widgets.tab(tab, selected, opts)
  if not tab or type(tab.CreateTexture) ~= "function" then return false end
  if T.skinned(tab, "widgets.tab") then build(tab, opts or {}) end
  local p = T._parts(tab)
  local on = selected == true
  p.tabWash:SetShown(on)
  p.tabBar:SetShown(on)
  -- Hover only while NOT selected: the selected tab already says where you
  -- are, and a hover on top of it muddies the wash.
  local hl = type(tab.GetHighlightTexture) == "function" and tab:GetHighlightTexture() or nil
  if hl and type(hl.SetAlpha) == "function" then hl:SetAlpha(on and 0 or 1) end
  local fs = label(tab)
  if fs then
    T.applyFont(fs, "heading")
    fs:SetTextColor(T.rgba(on and "accent" or "text"))
  end
  return true
end
