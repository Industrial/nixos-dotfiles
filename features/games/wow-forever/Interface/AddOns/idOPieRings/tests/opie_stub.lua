-- A fake OPie for busted: CustomRings:AddDefaultRing with the asserts the real one makes
-- (OPie CustomRings.lua: name/desc types, loadLock, name exists, slice token valid and globally
-- unique), and ActionBook:compatible returning a recorder.
local Stub = {}

local TOKEN = "^[A-Za-z][A-Za-z0-9_=/]*$"

local function deepcopy(v)
  if type(v) ~= "table" then return v end
  local c = {}
  for k, x in pairs(v) do c[k] = deepcopy(x) end
  return c
end

-- A table whose every method appends { method, args... } to self.calls.
local function recorder()
  local r = { calls = {} }
  return setmetatable(r, { __index = function(t, k)
    local f = function(self, ...)
      t.calls[#t.calls + 1] = { k, ... }
      return true
    end
    rawset(t, k, f)
    return f
  end })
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
  opie.ab = recorder()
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
