-- Slice labels everywhere. OPie draws a short label on each slice icon ("Show slice labels",
-- ShowShortLabels, on by default; OPie UI/RingView.lua:617-618) from the slice's own `label`, else
-- from the 11th value of the action's hint. Only macro hints fill that value
-- (Libs/ActionBook/Rewire.lua:878-890), so spells, items, mounts, toys and panels show nothing.
--
-- This wraps ActionBook:GetSlotInfo, the call OPie makes for every slice's hint (OPieCore.lua:1891),
-- and fills an empty 11th value with the hint's caption: the action's name. It reaches every ring
-- in OPie, ours and everyone else's. A slice `label` still wins: RingView reads tokenLabel[tok]
-- before the hint. Nested-ring slices are hinted by OPieCore itself, not through GetSlotInfo;
-- Registry.lua labels ours with the target ring's name.
--
-- Not an OPie API: if GetSlotInfo is missing the hook does nothing and OPie runs unchanged.
local issecret = type(issecretvalue) == "function" and issecretvalue or function() return false end

local function labelOf(caption)
  if issecret(caption) or type(caption) ~= "string" or caption == "" then return nil end
  -- An item not in the client cache is captioned by its identifier ("item:6948", "6948").
  if caption:match("^item:") or caption:match("^%d+$") then return nil end
  return caption
end

-- usable, state, icon, caption, count, cdLeft, cdLength, tipFunc, tipArg, ext, label, ...
local function withLabel(label, a, b, c, d, e, f, g, h, i, j, _, ...)
  return a, b, c, d, e, f, g, h, i, j, label, ...
end

-- A hint's values with the label filled in from the caption when the hint has none.
local function relabel(...)
  local stext = (select(11, ...))
  if issecret(stext) or stext ~= nil then return ... end
  local label = labelOf((select(4, ...)))
  if label == nil then return ... end
  return withLabel(label, ...)
end
idOR.relabel = relabel

local AB = idOR.ActionBook()
local GetSlotInfo = AB and AB.GetSlotInfo
if type(GetSlotInfo) == "function" then
  function AB.GetSlotInfo(self, ...)
    return relabel(GetSlotInfo(self, ...))
  end
end
