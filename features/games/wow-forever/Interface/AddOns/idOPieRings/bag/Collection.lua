-- bag/Collection.lua: the OPie action type "idor.bag"(category, cap), a collection holding the best
-- `cap` items of a category that are in the bags, best first (bag/Categories.lua ranks them).
--
-- Mirrors OPie Bundle/QuestItems.lua: the collection is rebuilt when OPie is about to open it
-- (observer "internal.collection.preopen") and on PLAYER_REGEN_DISABLED, so it is current when a
-- fight starts. Bag events only set a dirty flag (no rebuild per event). In combat lockdown a
-- changed collection is marked pending and never sent; PLAYER_REGEN_ENABLED flushes it.
--
-- One collection exists per (category, cap), created lazily on the first create() (OPie calls it
-- when it syncs a ring holding the slice). Its child tokens are "idORb"..category..cap.."_"..itemID:
-- OPie requires an entry token to belong to one collection only, and the cap-1 "best food" and the
-- cap-12 Food ring may hold the same item.
local bag = idOR.bag
local AB = idOR.ActionBook()
if not AB then
  -- Without OPie at all, Register.lua already says so in one line.
  local CR = type(OPie) == "table" and OPie.CustomRings
  if type(CR) == "table" and type(CR.AddDefaultRing) == "function" then
    print("|cff33ff99idOPieRings|r: OPie ActionBook 2.14 is missing; consumable rings stay empty.")
  end
  return
end

-- Bags 0..5, as QuestItems scans on CI_4E (backpack, four bags, and the slot after them when the
-- client has one); a missing bag has 0 slots.
local LAST_BAG = 5

local cols, colById, colList = {}, {}, {}
local dirty = true
local childSlots = {} -- use..id -> ActionBook slot of the child action

local function childSlot(use, id)
  local key = use .. id
  local aid = childSlots[key]
  if aid == nil then
    if use == "item" then
      aid = AB:GetActionSlot("item", id)
    else
      aid = AB:GetActionSlot("imptext", bag.UseText(use, id))
    end
    childSlots[key] = aid
  end
  return aid
end

-- category -> sorted index entries for the items in the bags. O(bag slots).
local function scan()
  local found, seen, index = {}, {}, bag.index
  for cat in pairs(bag.CATEGORIES) do found[cat] = {} end
  local ns, giid = C_Container.GetContainerNumSlots, C_Container.GetContainerItemID
  for b = 0, LAST_BAG do
    for s = 1, ns(b) or 0 do
      local id = giid(b, s)
      if id and not seen[id] then
        seen[id] = true
        local hits = index[id]
        if hits then
          for i = 1, #hits do
            local h = hits[i]
            local l = found[h.cat]
            l[#l + 1] = h
          end
        end
      end
    end
  end
  for _, l in pairs(found) do table.sort(l, bag.Better) end
  return found
end

local function same(a, b)
  if #a ~= #b then return false end
  for i = 1, #a do
    local t = a[i]
    if t ~= b[i] or a[t] ~= b[t] then return false end
  end
  return true
end

local function flush()
  if InCombatLockdown() then return end
  for _, col in ipairs(colList) do
    if col.pending then
      col.pending = nil
      AB:UpdateActionSlot(col.id, col.current)
    end
  end
end

local function rebuild()
  dirty = false
  local found = scan()
  for _, col in ipairs(colList) do
    local list, t, n = found[col.cat], { __embed = true }, 0
    for i = 1, #list do
      if n >= col.cap then break end
      local h = list[i]
      local aid = childSlot(h.use, h.id)
      if aid then
        local tok = col.prefix .. h.id
        n = n + 1
        t[n], t[tok] = tok, aid
      end
    end
    if not same(t, col.current) then
      col.current, col.pending = t, true
    end
  end
end

local function sync()
  if dirty and #colList > 0 then rebuild() end
  flush()
end

local function create(category, cap)
  if bag.CATEGORIES[category] == nil then return nil end
  if cap == nil then cap = bag.DEFAULT_CAP end
  if type(cap) ~= "number" or cap < 1 or cap % 1 ~= 0 then return nil end
  local key = category .. cap
  local col = cols[key]
  if not col then
    local empty = { __embed = true }
    col = {
      id = AB:CreateActionSlot(nil, nil, "collection", empty),
      cat = category, cap = cap, prefix = "idORb" .. key .. "_", current = empty,
    }
    cols[key], colById[col.id] = col, col
    colList[#colList + 1] = col
    dirty = true
  end
  return col.id
end

local function describe(category)
  local c = bag.CATEGORIES[category]
  if c then
    return "idOPieRings", c.name, c.icon, nil, nil, nil, "collection"
  end
end

AB:RegisterActionType(bag.ACTION, create, describe, 2)
AB:AddObserver("internal.collection.preopen", function(_, _, id)
  if colById[id] then sync() end
end)

local frame = CreateFrame("Frame")
frame:RegisterEvent("BAG_UPDATE_DELAYED")
frame:RegisterEvent("PLAYER_REGEN_DISABLED")
frame:RegisterEvent("PLAYER_REGEN_ENABLED")
frame:SetScript("OnEvent", function(_, event)
  if event == "BAG_UPDATE_DELAYED" then
    dirty = true
  elseif event == "PLAYER_REGEN_DISABLED" then
    sync()
  else
    flush()
  end
end)
