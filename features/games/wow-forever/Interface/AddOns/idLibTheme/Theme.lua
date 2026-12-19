-- idLibTheme-1.0: the one owner of how an id* addon looks.
--
-- A plain-Lua port of idAutomation's `src/domain/Theme.moon`. Every colour,
-- rule weight, padding, row height and typeface comes from here: a caller asks
-- for a NAMED thing ("the divider colour", "the row font", "the padding") and
-- never for a literal, so the look lives in one place instead of half in a
-- palette and half scattered across every component.
--
-- The theme itself is DATA (`themes/Obsidian.lua`). This file is the
-- behaviour: resolution, derivation, and the apply helpers that turn a token
-- into pixels. A second theme is a second data file and nothing here changes.
--
-- Three things worth knowing before changing it:
--
--   * `rgba` returns four values, not a table. Almost every WoW colour setter
--     wants `r, g, b, a` as separate arguments. `T.color` still returns the
--     table for the cases that genuinely want one.
--
--   * Elevation is a surface value plus a light. `applySurface` paints the
--     fill and, for a lit level, a top-down gradient. One light direction, no
--     exceptions: that is what gives the UI a hierarchy.
--
--   * Fonts are files this library ships. `SetFont` takes a path and has no
--     weight argument, so each weight is its own `.ttf` under `Fonts/`.
--     `applyFont` falls back to the client's own font object if a file will
--     not load, because a missing font renders as NOTHING, not as a
--     substitute, and a panel of invisible text is worse than a panel of
--     Blizzard's font.
--
-- Differences from idAutomation, all on purpose:
--
--   * No globals. The library is `LibStub("idLibTheme-1.0")`; LibStub's own
--     registry is the only global this library touches.
--   * Our textures are remembered in a weak-keyed side table, never as fields
--     on the frame. idSkin hands us Blizzard's own frames, and writing keys
--     onto those tables is exactly the kind of foreign state a restyle should
--     not leave behind.
--   * A frame with no `SetBackdrop` (most Blizzard panels do not inherit
--     BackdropTemplate) gets its 1px border as four textures, so the border is
--     not lost on the frames that need it most. idAutomation only ever painted
--     its own backdrop frames, so it never needed this.
--   * The logger is an optional sink, `T.setLogger(fn)`, rather than a
--     dependency on idAutomation's Logger.
--   * No named Font objects (`CreateFont` makes a global). Text gets its face
--     through `applyFont` on the FontString itself.

local MAJOR, MINOR = "idLibTheme-1.0", 1
local T = LibStub:NewLibrary(MAJOR, MINOR)
if not T then return end -- an equal or newer copy is already loaded

local type, pairs, tostring = type, pairs, tostring
local pcall, setmetatable = pcall, setmetatable
local floor, max, min = math.floor, math.max, math.min
local concat = table.concat

-- First value only: extra returns must never become tonumber's base.
local function tonum(v) return tonumber(v) end

T.MAJOR, T.MINOR = MAJOR, MINOR
T.widgets = T.widgets or {}
T.themes = T.themes or {}

-- U+2009 THIN SPACE. WoW has no letter-spacing API of any kind, and an
-- uppercase label at 11px without tracking reads as cramped, so short labels
-- get thin spaces interleaved. The one typographic fake in the theme, and it
-- is deliberately limited to labels short enough that the cost is nil.
T.THIN_SPACE = "\226\128\137"
T.TRACK_MAX = 28 -- characters; past this, tracking costs more than it buys

-- A font object to fall back to per face when a shipped file will not load.
-- Named per face rather than one global fallback, so a missing mono face can
-- fall back to something else than the sans if the client ever has one.
T.FALLBACK_FONTS = {
  sans = "GameFontHighlight",
  sansStrong = "GameFontNormal",
  mono = "GameFontHighlight",
  monoStrong = "GameFontNormal",
}

-- For a face the table above does not name. Small rather than large: an
-- unknown role is a caller's typo, and a typo should read as slightly wrong
-- text rather than as a heading in the middle of a list.
T.DEFAULT_FALLBACK = "GameFontHighlightSmall"

local active

---------------------------------------------------------------------------
-- Logging
---------------------------------------------------------------------------

local logger

-- Installs a sink for the library's diagnostics (font fallbacks, a queued
-- function that errored). `fn(message)`; nil removes it. The library never
-- prints on its own: a theme is cosmetic, and a cosmetic library talking in
-- the chat frame is noise.
function T.setLogger(fn)
  logger = type(fn) == "function" and fn or nil
end

function T.log(message)
  if logger then pcall(logger, tostring(message)) end
end

---------------------------------------------------------------------------
-- Per-frame bookkeeping
---------------------------------------------------------------------------

-- Weak-keyed, so a frame that goes away takes its entry with it. (Real frames
-- are never collected, but the test suite's are, and a strong table would let
-- every spec's frames pile up.)
local parts = setmetatable({}, { __mode = "k" })
local marks = setmetatable({}, { __mode = "k" })

-- The textures this library made for `frame`, by name. Created on first ask.
-- Internal, but exposed for the widget files and for tests.
function T._parts(frame)
  local p = parts[frame]
  if not p then
    p = {}
    parts[frame] = p
  end
  return p
end

-- The idempotence marker: true the first time it is asked about (frame, key),
-- false every time after. A skinner asks before doing one-off work, so a
-- second pass (an OnShow hook, a re-run after combat) never stacks a second
-- set of textures on the same frame.
function T.skinned(frame, key)
  if frame == nil then return false end
  key = key == nil and "" or key
  local seen = marks[frame]
  if not seen then
    seen = {}
    marks[frame] = seen
  end
  if seen[key] then return false end
  seen[key] = true
  return true
end

---------------------------------------------------------------------------
-- Pure helpers
---------------------------------------------------------------------------

-- Interleaves thin spaces, for tracking a short uppercase label.
function T.track(text)
  if type(text) ~= "string" then return text end
  if #text == 0 or #text > T.TRACK_MAX then return text end
  local out = {}
  for i = 1, #text do
    out[i] = text:sub(i, i)
  end
  return concat(out, T.THIN_SPACE)
end

-- A colour table at a different alpha, without touching the original. For
-- the washes a theme did not name.
function T.withAlpha(color, alpha)
  if type(color) ~= "table" then return nil end
  return { color[1], color[2], color[3], tonum(alpha) or color[4] or 1 }
end

-- A colour reference may be a token name or already a table. Accepting both
-- is what lets typography entries name a colour while a caller can still pass
-- a literal for a one-off.
local function resolveColor(theme, ref)
  if type(ref) == "table" then return ref end
  if type(ref) ~= "string" or not theme then return nil end
  return theme.colors[ref]
end

---------------------------------------------------------------------------
-- Installation
---------------------------------------------------------------------------

-- Installs a theme config. Everything below reads whatever is installed, so
-- this is the single switch for the entire look.
function T.use(config)
  if type(config) ~= "table" or type(config.colors) ~= "table" then return false end
  active = config
  return true
end

function T.active() return active end

function T.name() return active and active.name or "none" end

---------------------------------------------------------------------------
-- Colours and metrics
---------------------------------------------------------------------------

-- The colour table for a token. Nil for a name the theme does not have:
-- deliberately not a fallback colour, because a silently substituted grey is
-- a typo that survives review.
function T.color(name)
  if not active then return nil end
  return active.colors[name]
end

-- The same colour as four values. Returns nothing at all for an unknown
-- token, so the setter that follows errors at the point of the mistake rather
-- than painting black.
function T.rgba(name)
  local c = T.color(name)
  if not c then return end
  return c[1], c[2], c[3], c[4] or 1
end

-- A token at a specific alpha.
function T.alpha(name, a)
  local c = T.withAlpha(T.color(name), a)
  if not c then return end
  return c[1], c[2], c[3], c[4]
end

-- A named measurement. `fallback` exists for a caller introducing a metric
-- before the theme names it; without one an unknown metric is nil, which
-- surfaces immediately.
function T.metric(name, fallback)
  if not active or type(active.metrics) ~= "table" then return fallback end
  local value = active.metrics[name]
  if value == nil then return fallback end
  return value
end

---------------------------------------------------------------------------
-- Typography
---------------------------------------------------------------------------

-- A typography role, resolved to everything a caller needs: the file, the
-- size, the colour, and whether the text wants casing or tracking.
function T.role(name)
  if not active or type(active.typography) ~= "table" then return nil end
  local spec = active.typography[name]
  if not spec then return nil end
  return {
    file = active.fonts and active.fonts[spec.font] or nil,
    fontKey = spec.font,
    size = spec.size or 12,
    color = resolveColor(active, spec.color),
    upper = spec.upper == true,
    track = spec.track == true,
    -- Never nil: `SetFont`'s third argument is a string and the client
    -- refuses nil for it ("bad argument #3 to 'SetFont'"). No role in
    -- Obsidian names flags, so this default is what every call sends.
    flags = spec.flags or "",
  }
end

-- The text a role wants shown: uppercased and tracked per the role. Separate
-- from `applyText` so the transformation is testable without a FontString.
function T.label(roleName, text)
  local role = T.role(roleName)
  if not role or type(text) ~= "string" then return text end
  local out = role.upper and text:upper() or text
  if role.track then out = T.track(out) end
  return out
end

-- Puts a role's FACE on anything with a `SetFont` (a FontString, an EditBox,
-- a Font object: they take the same call).
--
-- The return value of `SetFont` is the awkward part. Modern clients answer
-- true/false for "did the file load"; older ones answer nothing. Treating nil
-- as failure would send those clients to Blizzard's font although ours
-- loaded; treating it as success would leave a FontString with NO font, which
-- draws nothing, when the path is wrong. So a nil answer is confirmed against
-- `GetFont`, which reports the path that actually stuck.
--
-- The whole attempt is wrapped: this runs on the construction path of text,
-- and a theme is cosmetic where a frame tree is not. Whatever `SetFont` does,
-- the worst outcome here is Blizzard's font.
--
-- Returns true when the role's own file is now on `target`.
function T.applyFace(target, role)
  if not role or not role.file then return false end
  if type(target.SetFont) ~= "function" then return false end
  local ok, answered = pcall(target.SetFont, target, role.file, role.size, role.flags or "")
  if not ok or answered == false then return false end
  if answered == true then return true end
  if type(target.GetFont) ~= "function" then return true end
  local current = target:GetFont()
  return type(current) == "string" and current:lower() == role.file:lower()
end

-- Puts a role's face and size on a FontString, falling back to the client's
-- own font object when the shipped file will not load. Not defensive padding:
-- `SetFont` with an unreadable path leaves the FontString with NO font, and a
-- FontString with no font draws nothing at all.
function T.applyFont(fontString, roleName)
  if not fontString or type(fontString.SetFont) ~= "function" then return false end
  local role = T.role(roleName)
  if not role then return false end
  if T.applyFace(fontString, role) then return true end
  local fallback = T.FALLBACK_FONTS[role.fontKey] or T.DEFAULT_FALLBACK
  local object = _G[fallback]
  if object and type(fontString.SetFontObject) == "function" then
    fontString:SetFontObject(object)
    T.log("idLibTheme: applyFont fell back to " .. fallback .. " for role " .. tostring(roleName))
    return true
  end
  return false
end

-- Font, colour and casing in one call: what a caller actually wants.
function T.applyText(fontString, roleName, text)
  if not fontString then return false end
  local role = T.role(roleName)
  if not role then return false end
  T.applyFont(fontString, roleName)
  local c = role.color
  if c and type(fontString.SetTextColor) == "function" then
    fontString:SetTextColor(c[1], c[2], c[3], c[4] or 1)
  end
  if text ~= nil and type(fontString.SetText) == "function" then
    fontString:SetText(T.label(roleName, text))
  end
  return true
end

---------------------------------------------------------------------------
-- Surfaces
---------------------------------------------------------------------------

-- The elevation record for a level: which surface colour, and whether it is
-- lit. Clamped rather than nil, because an off-by-one in a caller should
-- render as the nearest surface and not as an unpainted frame.
function T.elevation(level)
  if not active or type(active.elevations) ~= "table" then return nil end
  local levels = active.elevations
  if #levels == 0 then return nil end
  local index = max(min(floor(tonum(level) or 1), #levels), 1)
  return levels[index]
end

local function white()
  return active and active.textures and active.textures.white
end

-- A texture of ours on `frame`, made once and remembered under `name`.
local function ownTexture(frame, name, layer, sublevel)
  local p = T._parts(frame)
  local tex = p[name]
  if not tex then
    tex = frame:CreateTexture(nil, layer, nil, sublevel)
    p[name] = tex
  end
  return tex, p
end

-- The 1px border as four textures, for a frame with no backdrop.
local function textureBorder(frame, show, r, g, b, a)
  local p = T._parts(frame)
  if not show then
    if p.border then
      for _, tex in pairs(p.border) do tex:Hide() end
    end
    return
  end
  local size = T.metric("ruleStructural", 1)
  if not p.border then
    local edges = {}
    for _, side in pairs({ "TOP", "BOTTOM", "LEFT", "RIGHT" }) do
      edges[side] = frame:CreateTexture(nil, "BORDER", nil, 7)
    end
    edges.TOP:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
    edges.TOP:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, 0)
    edges.BOTTOM:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, 0)
    edges.BOTTOM:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
    edges.LEFT:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
    edges.LEFT:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, 0)
    edges.RIGHT:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, 0)
    edges.RIGHT:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
    p.border = edges
  end
  local e = p.border
  e.TOP:SetHeight(size)
  e.BOTTOM:SetHeight(size)
  e.LEFT:SetWidth(size)
  e.RIGHT:SetWidth(size)
  for _, tex in pairs(e) do
    tex:SetColorTexture(r, g, b, a)
    tex:Show()
  end
end

-- Paints a frame as a surface at `level` (1 content, 2 chrome, 3 raised): the
-- fill, the 1px border, and for a lit level a top-down white gradient.
--
-- One light direction for every surface. That is the whole elevation model:
-- with no light, a title bar and its body are the same value and the only
-- thing separating them is a rule, which is why nothing reads as primary.
--
-- `opts` (all optional): `border = false` (no edge), `borderToken` (default
-- "border"), `lit = false` (no light even on a lit level), `backdrop = false`
-- (paint textures even when the frame has `SetBackdrop`).
function T.applySurface(frame, level, opts)
  if not frame then return false end
  opts = opts or {}
  local elevation = T.elevation(level or 1)
  if not elevation then return false end
  local fill = T.color(elevation.fill)
  if not fill then return false end
  local br, bg, bb, ba = T.rgba(opts.borderToken or "border")
  local wantBorder = opts.border ~= false

  if type(frame.SetBackdrop) == "function" and opts.backdrop ~= false then
    -- `edgeFile` stays nil for `border = false`. (idAutomation once wrote
    -- `opts.border == false and nil or white`, which can never be nil: the
    -- `and nil` arm is falsy, so the `or` won and an edge was always drawn.)
    local edgeFile = nil
    if wantBorder then edgeFile = white() end
    frame:SetBackdrop({
      bgFile = white(),
      edgeFile = edgeFile,
      edgeSize = T.metric("ruleStructural", 1),
      insets = { left = 1, right = 1, top = 1, bottom = 1 },
    })
    frame:SetBackdropColor(fill[1], fill[2], fill[3], fill[4] or 1)
    if wantBorder and type(frame.SetBackdropBorderColor) == "function" then
      frame:SetBackdropBorderColor(br, bg, bb, ba)
    end
  elseif type(frame.CreateTexture) == "function" then
    -- No backdrop: the fill as a texture at the very bottom of the frame's
    -- art, so anything left of the stock art still draws above it. Kept, so a
    -- re-theme repaints rather than stacking.
    local tex = ownTexture(frame, "fill", "BACKGROUND", -8)
    tex:SetAllPoints(frame)
    tex:SetColorTexture(fill[1], fill[2], fill[3], fill[4] or 1)
    tex:Show()
    textureBorder(frame, wantBorder, br, bg, bb, ba)
  else
    return false
  end

  if not elevation.lit or opts.lit == false then
    local light = T._parts(frame).light
    if light then light:Hide() end
    return true
  end
  return T.applyTopLight(frame)
end

-- The gradient that gives a surface its light, 1px inside the border. Kept,
-- so calling this twice relights rather than stacking a second gradient.
function T.applyTopLight(frame)
  if not frame or type(frame.CreateTexture) ~= "function" then return false end
  local light = T.color("topLight")
  if not light then return false end
  local p = T._parts(frame)
  local tex = p.light
  if not tex then
    tex = frame:CreateTexture(nil, "BACKGROUND", nil, -7)
    tex:SetPoint("TOPLEFT", frame, "TOPLEFT", 1, -1)
    tex:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -1, -1)
    tex:SetPoint("BOTTOM", frame, "BOTTOM", 0, 1)
    p.light = tex
  end
  tex:Show()
  return T.applyGradient(tex, T.withAlpha(light, light[4] or 0.06), T.withAlpha(light, 0))
end

-- A vertical gradient on a texture, through whichever API this client has.
--
-- Three generations exist and which one a flavour ships genuinely varies:
-- `SetGradient` taking colour objects is current, `SetGradientAlpha` taking
-- eight numbers is older, and a client with neither gets the flat top colour,
-- which loses the lighting but never loses the surface.
function T.applyGradient(texture, topColor, bottomColor)
  if not texture or not topColor or not bottomColor then return false end
  local w = white()
  if w and type(texture.SetTexture) == "function" then texture:SetTexture(w) end

  local createColor = CreateColor
  if type(texture.SetGradient) == "function" and type(createColor) == "function" then
    local ok = pcall(texture.SetGradient, texture, "VERTICAL",
      createColor(bottomColor[1], bottomColor[2], bottomColor[3], bottomColor[4] or 1),
      createColor(topColor[1], topColor[2], topColor[3], topColor[4] or 1))
    if ok then return true end
  end

  if type(texture.SetGradientAlpha) == "function" then
    local ok = pcall(texture.SetGradientAlpha, texture, "VERTICAL",
      bottomColor[1], bottomColor[2], bottomColor[3], bottomColor[4] or 1,
      topColor[1], topColor[2], topColor[3], topColor[4] or 1)
    if ok then return true end
  end

  -- Neither: flat, at the lit edge's colour. The surface still reads; only
  -- the light is lost.
  if type(texture.SetColorTexture) == "function" then
    texture:SetColorTexture(topColor[1], topColor[2], topColor[3], topColor[4] or 1)
    return true
  end
  return false
end

---------------------------------------------------------------------------
-- The accent's physical form
---------------------------------------------------------------------------

-- The 2px strip that says a surface is ours. The one place the accent
-- appears on something that is not a state, and because it is one call it
-- cannot drift into being on everything. One strip per frame: a second call
-- moves it rather than adding another.
function T.applyAccentEdge(frame, side)
  if not frame or type(frame.CreateTexture) ~= "function" then return nil end
  local tex = ownTexture(frame, "accentEdge", "OVERLAY", 7)
  local thickness = T.metric("accentEdge", 2)
  tex:ClearAllPoints()
  if side == "BOTTOM" then
    tex:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, 0)
    tex:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
    tex:SetHeight(thickness)
  elseif side == "LEFT" then
    tex:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
    tex:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, 0)
    tex:SetWidth(thickness)
  elseif side == "RIGHT" then
    tex:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, 0)
    tex:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
    tex:SetWidth(thickness)
  else
    tex:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
    tex:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, 0)
    tex:SetHeight(thickness)
  end
  tex:SetColorTexture(T.rgba("accentEdge"))
  tex:Show()
  return tex
end

---------------------------------------------------------------------------
-- Shared by the widget files
---------------------------------------------------------------------------

-- Points a Button texture slot at the flat white texture and tints it, using
-- only the base Button API (`Set<Slot>Texture` / `Get<Slot>Texture`), which
-- every Button has whatever template it inherits. A missing slot is a no-op.
-- `token` names the colour; `blend` (e.g. "ADD") and `alpha` (overrides the
-- token's) are optional. A token, not r, g, b, a: four values in the middle of
-- an argument list would be cut to one by Lua.
function T._flatSlot(btn, slot, token, blend, alpha)
  local set, get = btn["Set" .. slot .. "Texture"], btn["Get" .. slot .. "Texture"]
  if type(set) ~= "function" then return nil end
  if blend then set(btn, white(), blend) else set(btn, white()) end
  local tex = type(get) == "function" and get(btn) or nil
  if tex and type(tex.SetVertexColor) == "function" then
    if alpha ~= nil then
      tex:SetVertexColor(T.alpha(token, alpha))
    else
      tex:SetVertexColor(T.rgba(token))
    end
  end
  return tex
end

-- A Button's own label, through the base API (`GetFontString`).
function T._label(btn)
  if type(btn.GetFontString) ~= "function" then return nil end
  local ok, fs = pcall(btn.GetFontString, btn)
  if ok then return fs end
  return nil
end
