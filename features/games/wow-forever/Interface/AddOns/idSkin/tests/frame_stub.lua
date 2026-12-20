-- Fake WoW frames for the idSkin specs. Every object records the mutating calls made on it,
-- and a shared log records them all, so a spec can assert what was (never) called.
--   local S = FrameStub.new()
--   local f = S.frame{ name = "CharacterFrame", type = "Frame" }
--   local t = S.texture(f, { file = "Interface\\FrameGeneral\\UI-Frame", key = "Bg" })
--   local b = S.frame{ parent = f, type = "Button", id = 1 }
--   S.log  -- { { obj = f, method = "SetPoint", args = {...} }, ... }
local M = {}

M.MUTATING = {
  "SetPoint", "ClearAllPoints", "SetAllPoints", "SetParent", "SetSize", "SetWidth", "SetHeight",
  "SetScale", "Show", "Hide", "SetShown", "SetAlpha", "SetTexture", "SetAtlas", "SetVertexColor",
  "SetFrameStrata", "SetFrameLevel", "EnableMouse", "SetMovable", "SetScript", "HookScript",
}
-- Calls that move, reparent or resize: idSkin must never make these on anything.
M.LAYOUT = {
  SetPoint = true, ClearAllPoints = true, SetAllPoints = true, SetParent = true, SetSize = true,
  SetWidth = true, SetHeight = true, SetScale = true,
}

function M.new()
  local S = { log = {}, objects = {} }

  local function record(obj, method, ...)
    local entry = { obj = obj, method = method, args = { ... } }
    S.log[#S.log + 1] = entry
    obj._calls[#obj._calls + 1] = entry
  end

  local function base(kind, spec)
    local o = {
      _type = kind, _name = spec.name, _shown = spec.shown ~= false, _alpha = 1,
      _calls = {}, _regions = {}, _children = {}, _scripts = {}, _hooks = {},
      _id = spec.id or 0, _forbidden = spec.forbidden,
    }
    S.objects[#S.objects + 1] = o
    for _, m in ipairs(M.MUTATING) do
      o[m] = function(self, ...) record(self, m, ...) end
    end
    function o:GetObjectType() return self._type end
    function o:IsObjectType(t)
      if t == self._type then return true end
      if t == "Button" and self._type == "CheckButton" then return true end
      if t == "Frame" and self._type ~= "Texture" and self._type ~= "FontString" then return true end
      return false
    end
    function o:GetName() return self._name end
    function o:GetParent() return self._parent end
    function o:GetID() return self._id end
    function o:IsShown() return self._shown end
    function o:IsForbidden() return self._forbidden and true or false end
    function o.Show(self) record(self, "Show"); self._shown = true end
    function o.Hide(self) record(self, "Hide"); self._shown = false end
    function o.SetAlpha(self, a) record(self, "SetAlpha", a); self._alpha = a end
    return o
  end

  -- A frame-like object. spec: name, type ("Frame" default), parent, key (parent[key] = it), id,
  -- normal (a texture spec for GetNormalTexture), global (true: S.globals[name] = it).
  function S.frame(spec)
    spec = spec or {}
    local o = base(spec.type or "Frame", spec)
    function o:GetRegions() return unpack(self._regions) end
    function o:GetChildren() return unpack(self._children) end
    function o.HookScript(self, script, fn)
      record(self, "HookScript", script, fn)
      local list = self._hooks[script] or {}
      self._hooks[script] = list
      list[#list + 1] = fn
    end
    function o:RegisterEvent(e) self._events = self._events or {}; self._events[e] = true end
    function o.SetScript(self, script, fn)
      record(self, "SetScript", script, fn)
      self._scripts[script] = fn
    end
    function o:GetScript(script) return self._scripts[script] end
    function o:Fire(script, ...)
      if self._scripts[script] then self._scripts[script](self, ...) end
      for _, fn in ipairs(self._hooks[script] or {}) do fn(self, ...) end
    end
    if spec.normal then
      local t = S.texture(nil, spec.normal)
      function o:GetNormalTexture() return t end
    elseif o._type == "Button" or o._type == "CheckButton" then
      function o:GetNormalTexture() return nil end
    end
    if spec.parent then
      local p = spec.parent
      o._parent = p
      p._children[#p._children + 1] = o
      if spec.key then p[spec.key] = o end
    end
    if spec.global and spec.name then S.globals[spec.name] = o end
    return o
  end

  -- A texture region. spec: file (path or file ID), atlas, name, key (parent[key] = it).
  function S.texture(parent, spec)
    spec = spec or {}
    local o = base("Texture", spec)
    o._file, o._atlas = spec.file, spec.atlas
    function o:GetTexture() return self._file end
    function o:GetAtlas() return self._atlas end
    if parent then
      o._parent = parent
      parent._regions[#parent._regions + 1] = o
      if spec.key then parent[spec.key] = o end
    end
    return o
  end

  -- A font string region. spec: name, key, global. SetTextColor is recorded and kept.
  function S.fontString(parent, spec)
    spec = spec or {}
    local o = base("FontString", spec)
    function o.SetTextColor(self, r, g, b, a)
      record(self, "SetTextColor", r, g, b, a)
      self._color = { r, g, b, a }
    end
    if parent then
      o._parent = parent
      parent._regions[#parent._regions + 1] = o
      if spec.key then parent[spec.key] = o end
    end
    if spec.global and spec.name then S.globals[spec.name] = o end
    return o
  end

  S.globals = {}

  -- Calls of `method` on obj (or anywhere when obj is nil).
  function S.calls(obj, method)
    local out = {}
    for _, e in ipairs(obj and obj._calls or S.log) do
      if method == nil or e.method == method then out[#out + 1] = e end
    end
    return out
  end

  -- Every layout call (move, reparent, resize) made on any object.
  function S.layoutCalls()
    local out = {}
    for _, e in ipairs(S.log) do
      if M.LAYOUT[e.method] then out[#out + 1] = e end
    end
    return out
  end

  return S
end

return M
