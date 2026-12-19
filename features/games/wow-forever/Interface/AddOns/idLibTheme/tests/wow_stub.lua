-- A fake WoW widget world for idLibTheme's specs. No real CreateFrame is
-- needed for the widgets: a spec builds the frame it wants with `world.frame`
-- (or the addon calls `CreateFrame`, which routes to the same factory).
--
-- Every method call on every object is recorded in `obj._calls` as
-- `{ name, arg1, ... }`, so a spec asserts on what was done rather than on
-- internal state. Getters answer nil for what was never set (a getter that
-- answers for things never set certifies bugs instead of catching them), and
-- the fakes refuse what the client refuses: `SetFont` errors on a nil flags
-- argument, exactly as the client does.
--
--   local world = Stub.world{ gradient = "modern"|"alpha"|"none", fontsLoad = true|false }
--   local f = world.frame("Frame")                -- also "Button", "CheckButton", "EditBox", "Slider"
--   world.combat = true; world.fire("PLAYER_REGEN_ENABLED")
local Stub = {}

local unpack = unpack or table.unpack

local function record(obj, name, ...)
  local entry = { name, ... }
  entry.n = select("#", ...)
  obj._calls[#obj._calls + 1] = entry
end

-- All calls named `name` on obj, in order.
function Stub.calls(obj, name)
  local out = {}
  for _, c in ipairs(obj._calls) do
    if c[1] == name then out[#out + 1] = c end
  end
  return out
end

function Stub.called(obj, name) return #Stub.calls(obj, name) > 0 end

-- The last call named `name`, as its argument list.
function Stub.last(obj, name)
  local cs = Stub.calls(obj, name)
  local c = cs[#cs]
  if not c then return nil end
  return { unpack(c, 2, c.n + 1) }
end

local INHERITS = {
  Texture = { Texture = true, Region = true },
  FontString = { FontString = true, Region = true, FontInstance = true },
  Frame = { Frame = true },
  Button = { Button = true, Frame = true },
  CheckButton = { CheckButton = true, Button = true, Frame = true },
  EditBox = { EditBox = true, Frame = true, FontInstance = true },
  Slider = { Slider = true, Frame = true },
  ScrollFrame = { ScrollFrame = true, Frame = true },
  Font = { Font = true, FontInstance = true },
}

function Stub.world(opts)
  opts = opts or {}
  local world = {
    combat = false,
    gradient = opts.gradient or "modern",
    fontsLoad = opts.fontsLoad ~= false,
    setFontAnswers = opts.setFontAnswers or "boolean", -- or "nothing"
    listeners = {},
    created = {},
  }

  local methods = {}

  local function new(kind, fields)
    local obj = fields or {}
    obj._kind = kind
    obj._calls = {}
    obj._state = {}
    world.created[#world.created + 1] = obj
    return setmetatable(obj, {
      __index = function(t, k)
        local m = methods[kind] and methods[kind][k]
        if m == nil then return nil end
        return function(self, ...)
          record(self, k, ...)
          return m(self, ...)
        end
      end,
    })
  end
  world.new = new

  local function region(kind)
    return {
      GetObjectType = function(self) return kind end,
      IsObjectType = function(self, t) return INHERITS[kind][t] == true end,
      Show = function(self) self._state.shown = true end,
      Hide = function(self) self._state.shown = false end,
      SetShown = function(self, v) self._state.shown = v and true or false end,
      IsShown = function(self) return self._state.shown ~= false end,
      SetAlpha = function(self, a) self._state.alpha = a end,
      GetAlpha = function(self) return self._state.alpha or 1 end,
      SetPoint = function(self, ...) end,
      ClearAllPoints = function(self) end,
      SetAllPoints = function(self, ...) end,
      SetSize = function(self, w, h) self._state.width, self._state.height = w, h end,
      SetWidth = function(self, w) self._state.width = w end,
      SetHeight = function(self, h) self._state.height = h end,
      GetParent = function(self) return self._parent end,
    }
  end

  local function extend(base, more)
    local out = {}
    for k, v in pairs(base) do out[k] = v end
    for k, v in pairs(more) do out[k] = v end
    return out
  end

  methods.Texture = extend(region("Texture"), {
    SetTexture = function(self, file) self._state.file = file; self._state.color = nil end,
    GetTexture = function(self) return self._state.file end,
    SetAtlas = function(self, atlas) self._state.atlas = atlas end,
    GetAtlas = function(self) return self._state.atlas end,
    SetColorTexture = function(self, r, g, b, a)
      assert(type(r) == "number" and type(g) == "number" and type(b) == "number",
        "SetColorTexture: bad colour")
      self._state.color = { r, g, b, a or 1 }
    end,
    SetVertexColor = function(self, r, g, b, a)
      assert(type(r) == "number" and type(g) == "number" and type(b) == "number",
        "SetVertexColor: bad colour")
      self._state.vertex = { r, g, b, a or 1 }
    end,
    SetDesaturated = function(self, v) self._state.desaturated = v end,
    SetRotation = function(self, rad) self._state.rotation = rad end,
    SetDrawLayer = function(self, layer, sub) self._state.layer, self._state.sublevel = layer, sub end,
    GetDrawLayer = function(self) return self._state.layer, self._state.sublevel end,
    SetBlendMode = function(self, m) self._state.blend = m end,
  })
  if world.gradient == "modern" then
    methods.Texture.SetGradient = function(self, orient, a, b)
      assert(type(a) == "table" and type(b) == "table", "SetGradient wants colour objects")
      self._state.gradient = { orient, a, b }
    end
  elseif world.gradient == "alpha" then
    methods.Texture.SetGradientAlpha = function(self, orient, ...)
      assert(select("#", ...) == 8, "SetGradientAlpha wants eight numbers")
      self._state.gradient = { orient, ... }
    end
  end

  local fontInstance = {
    SetFont = function(self, path, size, flags)
      if flags == nil then error("bad argument #3 to 'SetFont'", 2) end
      if world.fontsLoad then
        self._state.font = { path, size, flags }
        self._state.fontObject = nil
      end
      if world.setFontAnswers == "nothing" then return end
      return world.fontsLoad
    end,
    GetFont = function(self)
      local f = self._state.font
      if f then return f[1], f[2], f[3] end
      local o = self._state.fontObject
      if o and o._state.font then return unpack(o._state.font) end
      return nil
    end,
    SetFontObject = function(self, obj) self._state.fontObject = obj; self._state.font = nil end,
    GetFontObject = function(self) return self._state.fontObject end,
    SetTextColor = function(self, r, g, b, a)
      assert(type(r) == "number" and type(g) == "number" and type(b) == "number",
        "SetTextColor: bad colour")
      self._state.textColor = { r, g, b, a or 1 }
    end,
    GetTextColor = function(self)
      local c = self._state.textColor
      if c then return unpack(c) end
      return nil
    end,
  }

  methods.FontString = extend(extend(region("FontString"), fontInstance), {
    SetText = function(self, t) self._state.text = t end,
    GetText = function(self) return self._state.text end,
  })
  methods.Font = extend(fontInstance, {
    GetObjectType = function() return "Font" end,
    IsObjectType = function(self, t) return INHERITS.Font[t] == true end,
  })

  local frameBase = extend(region("Frame"), {
    CreateTexture = function(self, name, layer, template, sublevel)
      local tex = new("Texture")
      tex._parent = self
      tex._state.layer, tex._state.sublevel = layer, sublevel
      self._regions[#self._regions + 1] = tex
      return tex
    end,
    CreateFontString = function(self, name, layer, template)
      local fs = new("FontString")
      fs._parent = self
      self._regions[#self._regions + 1] = fs
      return fs
    end,
    GetRegions = function(self) return unpack(self._regions) end,
    GetChildren = function(self) return unpack(self._children) end,
    SetParent = function(self, p) self._parent = p end,
    SetScript = function(self, name, fn) self._scripts[name] = fn end,
    GetScript = function(self, name) return self._scripts[name] end,
    HookScript = function(self, name, fn) end,
    RegisterEvent = function(self, event)
      world.listeners[event] = world.listeners[event] or {}
      table.insert(world.listeners[event], self)
    end,
    UnregisterEvent = function(self, event) end,
    IsProtected = function(self) return self._protected == true end,
    GetID = function(self) return self._id end,
  })

  local function frameKind(kind, more)
    local base = extend(frameBase, more or {})
    base.GetObjectType = function() return kind end
    base.IsObjectType = function(self, t) return INHERITS[kind][t] == true end
    methods[kind] = base
  end

  frameKind("Frame")
  frameKind("ScrollFrame")
  frameKind("Slider", {
    SetThumbTexture = function(self, file)
      local tex = self._state.thumb
      if not tex then
        tex = new("Texture")
        tex._parent = self
        self._regions[#self._regions + 1] = tex
        self._state.thumb = tex
      end
      tex._state.file = file
    end,
    GetThumbTexture = function(self) return self._state.thumb end,
  })

  -- Button texture slots: Set<Slot>Texture makes (or reuses) the slot's
  -- texture; Get<Slot>Texture answers nil until something was set.
  local function slots(names)
    local m = {}
    for _, slot in ipairs(names) do
      local key = "slot" .. slot
      m["Set" .. slot .. "Texture"] = function(self, file, blend)
        local tex = self._state[key]
        if not tex then
          tex = new("Texture")
          tex._parent = self
          self._regions[#self._regions + 1] = tex
          self._state[key] = tex
        end
        tex._state.file = file
        tex._state.blend = blend
      end
      m["Get" .. slot .. "Texture"] = function(self) return self._state[key] end
    end
    return m
  end

  local buttonMethods = extend(slots({ "Normal", "Pushed", "Highlight", "Disabled" }), {
    GetFontString = function(self) return self._fontString end,
    SetFontString = function(self, fs) self._fontString = fs end,
    SetText = function(self, t)
      if not self._fontString then self._fontString = methods.Frame.CreateFontString(self) end
      self._fontString._state.text = t
    end,
    Enable = function(self) self._state.enabled = true end,
    Disable = function(self) self._state.enabled = false end,
  })
  frameKind("Button", buttonMethods)
  frameKind("CheckButton", extend(buttonMethods, slots({ "Checked", "DisabledChecked" })))
  frameKind("EditBox", extend(fontInstance, {
    SetText = function(self, t) self._state.text = t end,
    GetText = function(self) return self._state.text end,
  }))

  -- A frame of `kind`, optionally under `parent`. `fields` become plain
  -- table fields (parentKey children, as a template would make them).
  function world.frame(kind, parent, fields)
    local f = new(kind or "Frame", fields)
    f._regions, f._children, f._scripts = {}, {}, {}
    if parent then
      f._parent = parent
      parent._children[#parent._children + 1] = f
    end
    return f
  end

  -- Gives `f` the BackdropTemplate methods, as plain fields: that is what
  -- `Mixin(frame, BackdropTemplateMixin)` does in the client.
  function world.withBackdrop(f)
    local function rec(name, fn)
      rawset(f, name, function(self, ...)
        record(self, name, ...)
        return fn(self, ...)
      end)
    end
    rec("SetBackdrop", function(self, b) self._state.backdrop = b end)
    rec("SetBackdropColor", function(self, r, g, b, a)
      assert(type(r) == "number", "SetBackdropColor: bad colour")
      self._state.backdropColor = { r, g, b, a or 1 }
    end)
    rec("SetBackdropBorderColor", function(self, r, g, b, a)
      assert(type(r) == "number", "SetBackdropBorderColor: bad colour")
      self._state.backdropBorderColor = { r, g, b, a or 1 }
    end)
    return f
  end

  -- A Texture region of `frame` that the "template" made (not us).
  function world.texture(frame, file)
    local tex = new("Texture")
    tex._parent = frame
    tex._state.file = file
    frame._regions[#frame._regions + 1] = tex
    return tex
  end

  function world.fontObject(name)
    local o = new("Font")
    o._name = name
    o._state.font = { "Fonts\\FRIZQT__.TTF", 12, "" }
    return o
  end

  function world.fire(event, ...)
    for _, f in ipairs(world.listeners[event] or {}) do
      local fn = f._scripts.OnEvent
      if fn then fn(f, event, ...) end
    end
  end

  -- The globals a WoW client gives an addon, for the sandbox.
  function world.globals()
    return {
      CreateFrame = function(kind, name, parent, template)
        local f = world.frame(kind, parent)
        f._name, f._template = name, template
        return f
      end,
      InCombatLockdown = function() return world.combat end,
      CreateColor = function(r, g, b, a) return { r = r, g = g, b = b, a = a } end,
      GameFontHighlight = world.fontObject("GameFontHighlight"),
      GameFontNormal = world.fontObject("GameFontNormal"),
      GameFontHighlightSmall = world.fontObject("GameFontHighlightSmall"),
    }
  end

  return world
end

return Stub
