-- A fake OPie for busted: CustomRings:AddDefaultRing with the asserts the real one makes
-- (OPie CustomRings.lua: name/desc types, loadLock, name exists, slice token valid and globally
-- unique), and ActionBook:compatible returning a fake ActionBook (below).
local Stub = {}

local TOKEN = "^[A-Za-z][A-Za-z0-9_=/]*$"

local function deepcopy(v)
  if type(v) ~= "table" then return v end
  local c = {}
  for k, x in pairs(v) do c[k] = deepcopy(x) end
  return c
end

-- A fake ActionBook (the object compatible(2,14) returns) with the real signatures and asserts of
-- OPie Libs/ActionBook/ActionBook.lua (RegisterActionType, CreateActionSlot, UpdateActionSlot,
-- GetActionSlot, AddObserver, NotifyObservers) and the collection entry checks of
-- updateHandlers.collection (token format, allocated action, token owned by one collection).
-- Every call is also appended to ab.calls as { method, args... }.
local BUILTIN = { item = true, spell = true, imptext = true, macrotext = true, ring = true, uipanel = true,
  petspell = true, mount = true }

local function newActionBook()
  local ab = { calls = {}, types = {}, slots = {}, observers = {}, updates = {} }
  local nextId, builtinSlots, tokenOwner = 42, {}, {}
  local function rec(name, ...) ab.calls[#ab.calls + 1] = { name, ... } end
  local function alloc(kind, info)
    local id = nextId
    nextId = id + 1
    ab.slots[id] = { type = kind, info = info }
    return id
  end
  local function setCollection(id, list)
    if type(list) ~= "table" then return false, "Expected table specifying collection actions" end
    local copy = { __embed = list.__embed }
    for i = 1, #list do
      local tok = list[i]
      if type(tok) ~= "string" or not tok:match(TOKEN) then
        return false, "Collection entry #" .. i .. ": improper entry token format (" .. tostring(tok) .. ")"
      elseif ab.slots[list[tok]] == nil then
        return false, "Collection entry #" .. i .. ": unallocated action id"
      elseif tokenOwner[tok] and tokenOwner[tok] ~= id then
        return false, "Collection entry #" .. i .. ": entry token not globally unique (" .. tok .. ")"
      elseif copy[tok] then
        return false, "Collection entry #" .. i .. ": entry token not locally unique (" .. tok .. ")"
      end
      copy[i], copy[tok] = tok, list[tok]
    end
    for i = 1, #copy do tokenOwner[copy[i]] = id end
    ab.slots[id].collection = copy
    return true
  end

  function ab:RegisterActionType(actionType, create, describe, numArgs, useListDescribe)
    rec("RegisterActionType", actionType, create, describe, numArgs, useListDescribe)
    assert(type(actionType) == "string" and type(create) == "function" and type(describe) == "function"
      and type(numArgs) == "number" and numArgs >= 0 and numArgs % 1 == 0
      and (useListDescribe == nil or type(useListDescribe) == "boolean"),
      'Syntax: ActionBook:RegisterActionType("actionType", createFunc, describeFunc, numArgs, useListDescribe?)')
    assert(not ab.types[actionType] and not BUILTIN[actionType], "Identifier is already registered")
    ab.types[actionType] = { create = create, describe = describe, numArgs = numArgs }
  end

  function ab:CreateActionSlot(infoFunc, infoArg, implType, ...)
    rec("CreateActionSlot", infoFunc, infoArg, implType, ...)
    assert(type(implType) == "string" and (infoFunc == nil or type(infoFunc) == "function"),
      'Syntax: slot = ActionBook:CreateAction(infoFunc, infoArg, "implType", ...)')
    assert(implType == "collection", "stub: only collection slots are creatable")
    local id = alloc(implType, infoArg)
    assert(setCollection(id, (...)))
    return id
  end

  function ab:UpdateActionSlot(id, ...)
    rec("UpdateActionSlot", id, ...)
    assert(type(id) == "number", "Syntax: ActionBook:UpdateActionSlot(slot, ...)")
    local s = assert(ab.slots[id], "Action does not exist")
    assert(s.type == "collection", "Action type is not updatable")
    assert(setCollection(id, (...)))
    ab.updates[#ab.updates + 1] = id
  end

  function ab:GetActionSlot(actionType, ...)
    rec("GetActionSlot", actionType, ...)
    local t = ab.types[actionType]
    if t then
      local args = { ... }
      return t.create(unpack(args, 1, t.numArgs))
    end
    assert(BUILTIN[actionType], 'Syntax: actionId = ActionBook:GetActionSlot(actionTable or "actionType", ...)')
    local key = actionType
    for i = 1, select("#", ...) do key = key .. "\0" .. tostring((select(i, ...))) end
    local id = builtinSlots[key]
    if not id then
      id = alloc(actionType, { ... })
      builtinSlots[key] = id
    end
    return id
  end

  function ab:AddObserver(ident, callback, selfarg)
    rec("AddObserver", ident, callback, selfarg)
    assert(type(ident) == "string" and type(callback) == "function",
      'Syntax: ActionBook:AddObserver("identifier", callbackFunc, callbackSelfArg)')
    assert(ident == "*" or ident == "internal.collection.preopen" or ab.types[ident], "Identifier is not registered")
    ab.observers[ident] = ab.observers[ident] or {}
    ab.observers[ident][callback] = selfarg == nil and true or selfarg
  end

  function ab:NotifyObservers(ident, data)
    rec("NotifyObservers", ident, data)
    assert(type(ident) == "string", 'Syntax: ActionBook:NotifyObservers("identifier"[, data])')
    for _, key in ipairs(ident == "*" and { "*" } or { ident, "*" }) do
      for cb, selfarg in pairs(ab.observers[key] or {}) do cb(selfarg, ident, data) end
    end
  end

  -- ActionBook:GetSlotInfo(id, cndLock): the slot's hint. ab.hints[id] is a list of the values to
  -- return (with n = the count), set by the test.
  ab.hints = {}
  function ab:GetSlotInfo(id, cndLock)
    assert(type(id) == "number" and (cndLock == nil or type(cndLock) == "string"),
      'Syntax: usable, state, icon, caption, ... = ActionBook:GetSlotInfo(slot, "cndLockState"?)')
    local h = ab.hints[id]
    if h then return unpack(h, 1, h.n or #h) end
  end

  -- Test helpers (not OPie API) ------------------------------------------------------------------

  -- What OPie does before it shows a collection.
  function ab:open(id) self:NotifyObservers("internal.collection.preopen", id) end

  -- A collection's entries as { {token=, type=, arg=}, ... }.
  function ab:contents(id)
    local out, c = {}, assert(self.slots[id] and self.slots[id].collection, "not a collection")
    for i, tok in ipairs(c) do
      local child = self.slots[c[tok]]
      out[i] = { token = tok, type = child.type, arg = child.info and child.info[1] }
    end
    return out
  end

  -- How many UpdateActionSlot calls were made.
  function ab:updateCount() return #self.updates end
  return ab
end

function Stub.new()
  local opie = { rings = {}, order = {}, tokens = {}, loadLock = 0 }
  local CR = {}
  function CR.AddDefaultRing(self, name, desc)
    assert(self == CR, "AddDefaultRing must be called with ':'")
    assert(type(name) == "string" and type(desc) == "table", 'Syntax: RK:AddDefaultRing("name", descTable)')
    assert(opie.loadLock == 0, "AddDefaultRing: locked; call before PLAYER_LOGIN")
    assert(opie.rings[name] == nil, "A ring with this name already exists")
    local uprefix = type(desc._u) == "string" and desc._u
    local mine = {}
    for i = 1, #desc do
      local v = desc[i]
      local token = v.sliceToken or uprefix and type(v._u) == "string" and (uprefix .. v._u)
      assert(type(token) == "string" and token:match(TOKEN) and not mine[token] and not opie.tokens[token],
        string.format("desc[%d].sliceToken value is missing, invalid, or not [globally] unique (got %s)", i, tostring(token)))
      mine[token] = true
    end
    for t in pairs(mine) do opie.tokens[t] = name end
    opie.rings[name] = deepcopy(desc)
    opie.order[#opie.order + 1] = name
  end
  opie.CustomRings = CR

  local AB = { compatibleCalls = {} }
  opie.ab = newActionBook()
  function AB.compatible(self, major, minor)
    AB.compatibleCalls[#AB.compatibleCalls + 1] = { major, minor }
    return opie.ab
  end
  opie.ActionBook = AB

  -- Simulates PLAYER_LOGIN: OPie locks default-ring registration.
  function opie.login() opie.loadLock = 2 end
  return opie
end

return Stub
