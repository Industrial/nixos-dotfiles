-- idOR: the single global of idOPieRings. Ring files describe rings; Register.lua (last in the TOC)
-- hands them to OPie.
--
-- Two phases:
--   1. collect: ring files call idOR.Ring(def) and idOR.Extend(key, slices). Everything is validated
--      here, so a bad ring fails at load with error(..., 2) pointing at the ring file.
--   2. register: idOR.RegisterAll() appends the extensions to their rings and calls
--      OPie.CustomRings:AddDefaultRing("idOR"..key, desc) for each ring, in definition order.
--
-- OPie invariants kept here (OPie CustomRings.lua): every desc has v=1 and _u="idOR"..key, so each
-- slice token is "idOR"..key..mnemonic. Tokens are valid ([A-Za-z][A-Za-z0-9_=/]*) and globally unique.
-- No ring and no slice ever sets a hotkey (D12): users bind rings in OPie.
local idOR = {}
_G.idOR = idOR

idOR.PREFIX = "idOR"
idOR.VERSION = 1      -- default desc.v; a ring whose slices or meta change ships its own higher v
idOR.MAX_SLICES = 14  -- utility rings; combat rings should stay at 8 or fewer

local TOKEN = "^[A-Za-z][A-Za-z0-9_=/]*$"
local KEY = "^[A-Za-z][A-Za-z0-9]*$"
local MNEMONIC = "^[A-Za-z]+$"

-- Ring-level fields a def may carry besides key and slices (OPie's default-ring meta fields, minus
-- hotkey and id).
local RING_FIELDS = {
  name = "string", limit = "string", internal = "boolean", caption = "string", icon = "string",
  show = "string", offset = "number", skipSpecs = "string", noOpportunisticCA = "boolean",
  noPersistentCA = "boolean", v = "number",
}
-- Slice fields the builders own; opts may not set them.
local RESERVED_SLICE_FIELDS = { _u = true, sliceToken = true, hotkey = true }

local rings = {}      -- ordered defs: { key=, fields=, slices= }
local byKey = {}      -- key -> def
local extensions = {} -- ordered { key=, slices=, where= }
local tokens = {}     -- token -> "where it was defined"
local registered = false

local function fail(level, fmt, ...)
  error("idOPieRings: " .. string.format(fmt, ...), level + 1)
end

function idOR.RingName(key)
  return idOR.PREFIX .. key
end

-- Slices ------------------------------------------------------------------------------------------

local SLICE = {} -- marker: only builder-made slices are accepted

local function makeSlice(level, actionType, arg, mnemonic, opts)
  if type(mnemonic) ~= "string" or not mnemonic:match(MNEMONIC) then
    fail(level, "%s slice: mnemonic must be ASCII letters, got %s", actionType, tostring(mnemonic))
  end
  local s = { actionType, arg, _u = mnemonic }
  if opts ~= nil then
    if type(opts) ~= "table" then fail(level, "%s slice %s: opts must be a table", actionType, mnemonic) end
    for k, v in pairs(opts) do
      if type(k) ~= "string" then
        fail(level, "%s slice %s: opts keys must be strings", actionType, mnemonic)
      elseif RESERVED_SLICE_FIELDS[k] then
        fail(level, "%s slice %s: opts may not set %s", actionType, mnemonic, k)
      end
      s[k] = v
    end
  end
  return setmetatable(s, SLICE)
end

local function isPositiveInt(v)
  return type(v) == "number" and v > 0 and v % 1 == 0
end

local function nonEmptyString(v)
  return type(v) == "string" and v ~= ""
end

idOR.slice = {}

-- {"spell", spellID}: one lowest-rank ID per ability; OPie casts the highest known rank.
function idOR.slice.spell(id, mnemonic, opts)
  if not isPositiveInt(id) then fail(2, "spell slice %s: id must be a positive integer", tostring(mnemonic)) end
  return makeSlice(3, "spell", id, mnemonic, opts)
end

-- {"item", itemID}: hidden while the bags hold none.
function idOR.slice.item(id, mnemonic, opts)
  if not isPositiveInt(id) then fail(2, "item slice %s: id must be a positive integer", tostring(mnemonic)) end
  return makeSlice(3, "item", id, mnemonic, opts)
end

-- {"ring", "idOR"..key}: a nested family ring, shown by OPie as a little sub-ring ("Remember last
-- rotation"; no rotationMode). Pass opts.embed=true to flatten its slices instead. Define the
-- target with internal=true.
function idOR.slice.ring(key, mnemonic, opts)
  if type(key) ~= "string" or not key:match(KEY) then
    fail(2, "ring slice %s: key must match %s", tostring(mnemonic), KEY)
  end
  local s = makeSlice(3, "ring", idOR.RingName(key), mnemonic, opts)
  return s
end

-- {"uipanel", panelKey}: character, spellbook, talents, quests, ... (OPie Handlers.lua panels).
function idOR.slice.panel(key, mnemonic, opts)
  if not nonEmptyString(key) then fail(2, "panel slice %s: key must be a string", tostring(mnemonic)) end
  return makeSlice(3, "uipanel", key, mnemonic, opts)
end

-- {"petspell", cmd}: attack, follow, stay, passive, defend, aggressive (CI_4E), dismiss, ...
function idOR.slice.petcmd(cmd, mnemonic, opts)
  if not nonEmptyString(cmd) then fail(2, "petcmd slice %s: cmd must be a string", tostring(mnemonic)) end
  return makeSlice(3, "petspell", cmd, mnemonic, opts)
end

-- {"mount", id}: 0 is the random favourite mount (the only mount form that works on CI_4E).
function idOR.slice.mount(id, mnemonic, opts)
  if not (id == 0 or isPositiveInt(id)) then
    fail(2, "mount slice %s: id must be 0 or a positive integer", tostring(mnemonic))
  end
  return makeSlice(3, "mount", id, mnemonic, opts)
end

-- {"imptext", text}: an OPie macro text.
function idOR.slice.imp(text, mnemonic, opts)
  if not nonEmptyString(text) then fail(2, "imp slice %s: text must be a string", tostring(mnemonic)) end
  return makeSlice(3, "imptext", text, mnemonic, opts)
end

-- {actionType, arg}: an action type registered by this addon (e.g. "idor.bag").
function idOR.slice.custom(actionType, arg, mnemonic, opts)
  if not nonEmptyString(actionType) then fail(2, "custom slice %s: actionType must be a string", tostring(mnemonic)) end
  if arg == nil then fail(2, "custom slice %s: arg is nil", tostring(mnemonic)) end
  return makeSlice(3, actionType, arg, mnemonic, opts)
end

-- {"idor.bag", category, cap}: a collection of the best `cap` bag items of a category (bag/).
function idOR.slice.bag(category, cap, mnemonic, opts)
  if type(category) ~= "string" or not category:match("^[a-z]+$") then
    fail(2, "bag slice %s: category must be lowercase ASCII letters", tostring(mnemonic))
  end
  if not isPositiveInt(cap) then fail(2, "bag slice %s: cap must be a positive integer", tostring(mnemonic)) end
  local s = makeSlice(3, "idor.bag", category, mnemonic, opts)
  s[3] = cap
  return s
end

-- Collect -----------------------------------------------------------------------------------------

local function where(level)
  local info = debug and debug.getinfo and debug.getinfo(level + 1, "Sl")
  return info and (tostring(info.short_src) .. ":" .. tostring(info.currentline)) or "?"
end

-- Validates a slice list for ring `key` and reserves its tokens. `level` is the caller's level.
local function checkSlices(level, key, slices, what)
  if type(slices) ~= "table" then fail(level + 1, "%s %s: slices must be a table", what, key) end
  local n = table.maxn(slices)
  if n == 0 then fail(level + 1, "%s %s: no slices", what, key) end
  local loc, mine = where(level + 1), {}
  for i = 1, n do
    local s = slices[i]
    if s == nil then fail(level + 1, "%s %s: slice %d is nil", what, key, i) end
    if getmetatable(s) ~= SLICE then
      fail(level + 1, "%s %s: slice %d was not made by an idOR.slice builder", what, key, i)
    end
    local token = idOR.RingName(key) .. s._u
    if not token:match(TOKEN) then fail(level + 1, "%s %s: invalid token %s", what, key, token) end
    if mine[token] or tokens[token] then
      fail(level + 1, "%s %s: duplicate token %s (first defined at %s)", what, key, token, mine[token] or tokens[token])
    end
    mine[token] = loc
  end
  for t, l in pairs(mine) do tokens[t] = l end
end

local function copySlices(slices)
  local out = {}
  for i = 1, table.maxn(slices) do out[i] = slices[i] end
  return out
end

-- idOR.Ring{ key=, name=, limit=, internal=, slices={...} }
--   key:      ASCII letters/digits; the OPie ring is "idOR"..key and its token prefix too.
--   name:     display name (defaults to key).
--   limit:    class token ("DRUID"), faction, or "First-Last".
--   internal: true for family sub-rings reached through idOR.slice.ring.
function idOR.Ring(def)
  if registered then fail(2, "idOR.Ring after RegisterAll") end
  if type(def) ~= "table" then fail(2, "idOR.Ring: def must be a table") end
  local key = def.key
  if type(key) ~= "string" or not key:match(KEY) then
    fail(2, "idOR.Ring: key must match %s, got %s", KEY, tostring(key))
  end
  if byKey[key] then fail(2, "idOR.Ring: key %s is already defined", key) end
  local fields = {}
  for k, v in pairs(def) do
    if k ~= "key" and k ~= "slices" then
      local want = RING_FIELDS[k]
      if k == "hotkey" then fail(2, "ring %s: no hotkeys (users bind rings in OPie)", key) end
      if not want then fail(2, "ring %s: unknown field %s", key, tostring(k)) end
      if type(v) ~= want then fail(2, "ring %s: %s must be a %s", key, k, want) end
      fields[k] = v
    end
  end
  if fields.name == nil then fields.name = key end
  if fields.v ~= nil and (fields.v < 1 or fields.v % 1 ~= 0) then
    fail(2, "ring %s: v must be a whole number >= 1", key)
  end
  checkSlices(2, key, def.slices, "ring")
  local r = { key = key, fields = fields, slices = copySlices(def.slices) }
  rings[#rings + 1], byKey[key] = r, r
  return idOR.RingName(key)
end

-- idOR.Extend(key, slices): append slices to ring `key` (defined in any file) at RegisterAll.
-- Tokens are "idOR"..key..mnemonic like the ring's own.
function idOR.Extend(key, slices)
  if registered then fail(2, "idOR.Extend after RegisterAll") end
  if type(key) ~= "string" or not key:match(KEY) then
    fail(2, "idOR.Extend: key must match %s, got %s", KEY, tostring(key))
  end
  checkSlices(2, key, slices, "extension of")
  extensions[#extensions + 1] = { key = key, slices = copySlices(slices), where = where(2) }
end

-- Register ----------------------------------------------------------------------------------------

-- The label OPie draws on a nested-ring slice: the target ring's display name. OPie hints a ring
-- slice itself (OPieCore.lua GetOpenRingSliceAction, the "jump" branch), so Labels.lua cannot name
-- it; a label in the desc reaches the ring view through ORI:SetDisplayOptions (CustomRings.lua:303).
local function ringSliceLabel(s)
  if s[1] ~= "ring" or type(s[2]) ~= "string" then return nil end
  local target = byKey[s[2]:sub(#idOR.PREFIX + 1)]
  return target and s[2] == idOR.RingName(target.key) and target.fields.name or nil
end

local function buildDesc(r)
  local desc = { v = r.fields.v or idOR.VERSION, _u = idOR.RingName(r.key) }
  for k, v in pairs(r.fields) do desc[k] = v end
  for i, s in ipairs(r.slices) do
    local c = {}
    for k, v in pairs(s) do c[k] = v end
    if c.label == nil then c.label = ringSliceLabel(s) end
    desc[i] = c
  end
  return desc
end

-- Applies extensions and registers every ring. Returns the number registered, or false when OPie's
-- CustomRings API is missing (one chat line, nothing registered, no error).
function idOR.RegisterAll()
  if registered then fail(2, "idOR.RegisterAll called twice") end
  registered = true
  for _, e in ipairs(extensions) do
    local r = byKey[e.key]
    if not r then fail(2, "idOR.Extend at %s: no ring with key %s", e.where, e.key) end
    for _, s in ipairs(e.slices) do r.slices[#r.slices + 1] = s end
  end
  local CR = type(OPie) == "table" and OPie.CustomRings
  if not (type(CR) == "table" and type(CR.AddDefaultRing) == "function") then
    print("|cff33ff99idOPieRings|r: OPie.CustomRings:AddDefaultRing is missing; no rings registered.")
    return false
  end
  for _, r in ipairs(rings) do
    CR:AddDefaultRing(idOR.RingName(r.key), buildDesc(r))
  end
  return #rings
end

-- OPie's ActionBook at the API level this addon was written against, or nil.
function idOR.ActionBook()
  local AB = type(OPie) == "table" and OPie.ActionBook
  return type(AB) == "table" and type(AB.compatible) == "function" and AB:compatible(2, 14) or nil
end

-- A read-only view of the collected rings, in definition order (after RegisterAll it includes the
-- extensions): { { key=, name=, limit=, internal=, slices = { {actionType, arg, ..., _u=}, ... } }, ... }.
-- Everything is a copy, so nothing a caller does reaches the registry or OPie. Used by /idor audit.
function idOR.Rings()
  local out = {}
  for i, r in ipairs(rings) do
    local slices = {}
    for j, s in ipairs(r.slices) do
      local c = {}
      for k, v in pairs(s) do c[k] = v end
      slices[j] = c
    end
    out[i] = {
      key = r.key, name = r.fields.name, limit = r.fields.limit, internal = r.fields.internal == true,
      slices = slices,
    }
  end
  return out
end
