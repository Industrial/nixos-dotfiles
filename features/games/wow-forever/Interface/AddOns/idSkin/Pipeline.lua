-- idSkin Pipeline: what skinning one panel does, in this order (plan idskin, leaf-skin-core AC 3):
--   1. stripChrome on the frame and on its guarded standard children (Inset, TitleContainer,
--      PortraitContainer): hide the Blizzard chrome texture regions (rule below).
--   2. guarded hides of the known chrome keys: NineSlice, Bg, TitleBg, Inset.NineSlice, Inset.Bg,
--      TopTileStreaks, and PortraitContainer's frame art (never the portrait itself).
--   3. T.applySurface(frame, 1); T.applySurface(TitleContainer, 2) if present;
--      T.applyAccentEdge(frame, "TOP").
--   4. walk GetChildren() to depth 6, giving buttons, check buttons, edit boxes, tabs, close
--      buttons and scroll bars the T.widgets helpers. Icon and item buttons are left alone.
--   5. panel.extras(frame, kit).
-- Panel options the pipeline reads (wave 1): panel.tabEdge ("TOP" for Blizzard's tabs that hang
-- below the panel) goes to the panel's own tabs, i.e. its direct children and those of its
-- tabSystem; nested tab bars keep the helper's default. panel.skip(frame, kit) returns frames
-- whose subtrees the walk leaves alone (list rows with +/- toggles and the like).
--
-- S4: nothing here moves, reparents, resizes, shows or hides the panel frame. Hide/SetAlpha go
-- only to texture regions and to decoration children (NineSlice and the like).
-- S5: base widget API only; every keyed access is guarded, so a renamed or missing piece is a
-- no-op ("partly stock"), never an error.
--
-- THE CHROME RULE (isChrome). A region is chrome, and gets hidden, only if ALL hold:
--   a. it is a Texture (GetObjectType() == "Texture");
--   b. it is not protected content: not the frame's portrait/icon keys, and its global name
--      (if any) does not contain "icon", "portrait" or "item";
--   c. its art is known Blizzard chrome:
--      - an atlas (GetAtlas) that matches CHROME_ATLAS and none of CONTENT, or
--      - a file path (GetTexture returning a string) under Interface\ but not Interface\AddOns\,
--        matching none of CONTENT, and either inside a CHROME_DIRS directory or a "*Frame\"
--        directory with a panel-piece file name (PIECE: -TopLeft, -Bottom, -Bg, -Border, ...).
--   Anything else stays: numeric file IDs (unknown art), colour-only textures, WHITE8X8 (flat,
--   ours or Blizzard's), icons, portraits, item and spell art, maps, models.
-- The rule is applied to the panel frame's own regions and its standard children only, never
-- to the regions of the walked widgets (the widget helpers own those).
local idSkin = _G.idSkin
local P = {}
idSkin.Pipeline = P

P.MAX_DEPTH = 6

local CONTENT = {
  "icon", "portrait", "item", "spell", "class", "talent", "achievement", "minimap", "worldmap",
  "model", "emblem", "currency", "reputation", "quality", "glow",
}
local CHROME_ATLAS = {
  "^ui%-frame", "^uiframe", "^ui%-panel", "^ui%-dialog", "^ui%-background", "^ui%-tooltip",
  "nineslice", "^ui%-hud%-.*frame", "^.*%-frame%-.*corner", "^.*%-frame%-.*edge",
  "^.*%-frame%-.*background",
}
local CHROME_DIRS = {
  "^interface/framegeneral/", "^interface/dialogframe/", "^interface/tooltips/",
}
local PIECE = {
  "%-topleft$", "%-topright$", "%-bottomleft$", "%-bottomright$", "%-top$", "%-bottom$",
  "%-left$", "%-right$", "%-middle$", "%-bg$", "%-background$", "%-border$", "%-frame$",
  "%-tile$", "%-corner$",
}
-- Button art that IS the button: expand/collapse toggles and page arrows. Flattening these
-- would leave a blank square where the +/- or the arrow was, so such buttons keep their look.
local TOGGLE = {
  "plusbutton", "minusbutton", "nextpage", "prevpage", "arrow", "expand", "collapse",
}
P.CONTENT, P.CHROME_ATLAS, P.CHROME_DIRS, P.PIECE = CONTENT, CHROME_ATLAS, CHROME_DIRS, PIECE
P.TOGGLE = TOGGLE

local function any(s, patterns)
  for _, p in ipairs(patterns) do
    if s:find(p) then return true end
  end
  return false
end

local function call(obj, method, ...)
  if type(obj) ~= "table" then return nil end
  local f = obj[method]
  if type(f) ~= "function" then return nil end
  local ok, a, b, c = pcall(f, obj, ...)
  if ok then return a, b, c end
  return nil
end
P.call = call

local function objectType(obj) return call(obj, "GetObjectType") end
P.objectType = objectType

-- Guarded keyed lookup: P.child(frame, "Inset", "NineSlice") is frame.Inset.NineSlice or nil.
function P.child(root, ...)
  local cur = root
  for i = 1, select("#", ...) do
    if type(cur) ~= "table" then return nil end
    cur = cur[(select(i, ...))]
  end
  if type(cur) ~= "table" then return nil end
  return cur
end

-- Hide a texture region or a decoration child. Never the panel frame (S4): pass it as `panel`.
function P.hide(obj, panelFrame)
  if type(obj) ~= "table" or obj == panelFrame then return false end
  if type(obj.Hide) ~= "function" then return false end
  call(obj, "SetAlpha", 0)
  call(obj, "Hide")
  return true
end

-- Content a frame names on purpose: these are never chrome.
local CONTENT_KEYS = { "portrait", "Portrait", "icon", "Icon", "IconTexture" }
local function protectedSet(...)
  local set = {}
  for i = 1, select("#", ...) do
    local owner = select(i, ...)
    if type(owner) == "table" then
      for _, k in ipairs(CONTENT_KEYS) do
        local v = owner[k]
        if type(v) == "table" then set[v] = true end
      end
    end
  end
  return set
end

local function normPath(path)
  return (path:gsub("\\", "/"):lower())
end

-- The chrome rule (see the header). `protected` is an optional set of regions never to hide.
function P.isChrome(region, protected)
  if objectType(region) ~= "Texture" then return false end
  if protected and protected[region] then return false end
  local name = call(region, "GetName")
  if type(name) == "string" then
    local n = name:lower()
    if n:find("icon") or n:find("portrait") or n:find("item") then return false end
  end
  local atlas = call(region, "GetAtlas")
  if type(atlas) == "string" and atlas ~= "" then
    local a = atlas:lower()
    return any(a, CHROME_ATLAS) and not any(a, CONTENT)
  end
  local file = call(region, "GetTexture")
  if type(file) ~= "string" or file == "" then return false end
  local f = normPath(file)
  if not f:find("^interface/") or f:find("^interface/addons/") then return false end
  if f:find("white8x8") or any(f, CONTENT) then return false end
  if any(f, CHROME_DIRS) then return true end
  local dir, base = f:match("^interface/([^/]+)/([^/]+)$")
  if not dir or not dir:find("frame$") then return false end
  base = base:gsub("%.%w+$", "")
  return any(base, PIECE)
end

-- Hide the chrome texture regions of `obj` (its own regions only). Returns the count hidden.
function P.stripChrome(obj, protected, panelFrame)
  if type(obj) ~= "table" or type(obj.GetRegions) ~= "function" then return 0 end
  local ok, regions = pcall(function() return { obj:GetRegions() } end)
  if not ok then return 0 end
  protected = protected or protectedSet(obj)
  local n = 0
  for _, r in ipairs(regions) do
    if P.isChrome(r, protected) and P.hide(r, panelFrame) then n = n + 1 end
  end
  return n
end

-- Known chrome keys (S5: each guarded).
P.KNOWN = {
  { "NineSlice" }, { "Bg" }, { "TitleBg" }, { "Inset", "NineSlice" }, { "Inset", "Bg" },
  { "TopTileStreaks" },
}
-- PortraitContainer's frame art (the ring / mask), never its .portrait.
P.PORTRAIT_ART = { "CircleMask", "PortraitRing", "PortraitRingQuality", "PortraitRingCover" }

function P.hideKnown(frame)
  for _, path in ipairs(P.KNOWN) do
    P.hide(P.child(frame, unpack(path)), frame)
  end
  local pc = P.child(frame, "PortraitContainer")
  if pc then
    for _, k in ipairs(P.PORTRAIT_ART) do P.hide(P.child(pc, k), frame) end
  end
end

---------------------------------------------------------------------------
-- Child walk
---------------------------------------------------------------------------
local tabsByFrame = setmetatable({}, { __mode = "k" })

function P.tabsOf(frame) return tabsByFrame[frame] end

local function listed(list, btn)
  if type(list) ~= "table" then return false end
  for _, t in pairs(list) do
    if t == btn then return true end
  end
  return false
end

-- A tab is a Button its parent lists as one: a TabSystem's parent.tabs contains it, or it has
-- an ID and PanelTemplates conventions name it (parent.Tabs contains it, or
-- _G[parentName .. "Tab" .. id] is it with parent.numTabs set).
function P.isTab(parent, btn)
  if type(parent) ~= "table" then return false end
  if listed(parent.tabs, btn) then return true end
  local id = call(btn, "GetID")
  if type(id) ~= "number" or id < 1 then return false end
  if listed(parent.Tabs, btn) then return true end
  if type(parent.numTabs) == "number" then
    local pname = call(parent, "GetName")
    if type(pname) == "string" and _G[pname .. "Tab" .. id] == btn then return true end
  end
  return false
end

function P.tabSelected(parent, btn)
  -- TabSystem buttons say it themselves (TabSystemButtonMixin keeps isSelected).
  if type(btn) == "table" and type(parent) == "table" and listed(parent.tabs, btn)
    and type(btn.isSelected) == "boolean" then
    return btn.isSelected
  end
  local id = call(btn, "GetID")
  local sel
  if type(_G.PanelTemplates_GetSelectedTab) == "function" then
    local ok, v = pcall(_G.PanelTemplates_GetSelectedTab, parent)
    if ok then sel = v end
  end
  if sel == nil and type(parent) == "table" then sel = parent.selectedTab end
  return sel ~= nil and sel == id
end

local function isClose(parent, btn)
  if type(parent) == "table" and (parent.CloseButton == btn or parent.closeButton == btn) then return true end
  local name = call(btn, "GetName")
  return type(name) == "string" and name:find("CloseButton$") ~= nil
end

local function isContentTexture(tex)
  if type(tex) ~= "table" then return false end
  local atlas = call(tex, "GetAtlas")
  local file = call(tex, "GetTexture")
  local s = (type(atlas) == "string" and atlas ~= "" and atlas) or (type(file) == "string" and file) or nil
  if not s then return false end
  s = s:lower()
  return any(s, CONTENT) or any(s, TOGGLE)
end

-- Icon and item buttons keep their look: a keyed icon, or icon art on the normal texture.
function P.isIconButton(btn)
  for _, k in ipairs({ "icon", "Icon", "IconTexture" }) do
    if type(btn[k]) == "table" then return true end
  end
  local name = call(btn, "GetName")
  if type(name) == "string" and (type(_G[name .. "IconTexture"]) == "table" or type(_G[name .. "Icon"]) == "table") then
    return true
  end
  return isContentTexture(call(btn, "GetNormalTexture"))
end

local function isScrollBar(obj, kind)
  if kind == "Slider" then return true end
  if obj.Track and obj.Back and obj.Forward then return true end
  local name = call(obj, "GetName")
  return type(name) == "string" and name:find("ScrollBar$") ~= nil
end

local CONTAINERS = { Frame = true, ScrollFrame = true }

-- Walk the children of `root` (depth 1 = its direct children). Returns the tabs found.
-- `ownTabs` marks a root whose tabs are the panel's own (depth 1, or the panel's tabSystem).
function P.walk(root, T, depth, panel, skip, found, ownTabs)
  depth = depth or 1
  found = found or {}
  if depth == 1 then ownTabs = true end
  if depth > P.MAX_DEPTH or type(root) ~= "table" or type(root.GetChildren) ~= "function" then
    return found
  end
  local ok, kids = pcall(function() return { root:GetChildren() } end)
  if not ok then return found end
  local W = T.widgets
  for _, child in ipairs(kids) do
    if type(child) == "table" and not (skip and skip[child]) and not call(child, "IsForbidden") then
      local kind = objectType(child)
      if kind == "CheckButton" then
        W.checkbox(child)
      elseif kind == "Button" then
        if isClose(root, child) then
          W.close(child)
        elseif P.isTab(root, child) then
          local edge = ownTabs and type(panel) == "table" and panel.tabEdge or nil
          W.tab(child, P.tabSelected(root, child), edge and { edge = edge } or nil)
          local list = tabsByFrame[root] or {}
          tabsByFrame[root] = list
          list[#list + 1] = child
          found[#found + 1] = child
        elseif not P.isIconButton(child) then
          W.button(child)
        end
      elseif kind == "EditBox" then
        W.editbox(child)
      elseif kind and isScrollBar(child, kind) then
        W.scrollbar(child)
      elseif kind and CONTAINERS[kind] then
        P.walk(child, T, depth + 1, panel, skip, found, depth == 1 and root.tabSystem == child)
      end
    end
  end
  return found
end

---------------------------------------------------------------------------
-- The whole pipeline
---------------------------------------------------------------------------
function P.skin(frame, panel, kit, T)
  -- 1. chrome regions of the frame and its standard children
  local protected = protectedSet(frame, P.child(frame, "PortraitContainer"))
  P.stripChrome(frame, protected, frame)
  for _, k in ipairs({ "Inset", "TitleContainer", "PortraitContainer" }) do
    local c = P.child(frame, k)
    if c then P.stripChrome(c, protected, frame) end
  end
  -- 2. known chrome keys
  P.hideKnown(frame)
  -- 3. surfaces and the accent edge
  T.applySurface(frame, 1)
  local title = P.child(frame, "TitleContainer")
  if title then T.applySurface(title, 2) end
  T.applyAccentEdge(frame, "TOP")
  -- 4. widgets (the decoration we hid is not walked)
  local skip = {}
  for _, path in ipairs(P.KNOWN) do
    local d = P.child(frame, unpack(path))
    if d then skip[d] = true end
  end
  if panel and panel.skip then
    for _, s in ipairs(panel.skip(frame, kit) or {}) do
      if type(s) == "table" then skip[s] = true end
    end
  end
  P.walk(frame, T, 1, panel, skip)
  -- 5. panel-specific work
  if panel and panel.extras then panel.extras(frame, kit) end
end
