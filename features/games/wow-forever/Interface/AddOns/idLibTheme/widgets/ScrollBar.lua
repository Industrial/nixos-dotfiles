-- T.widgets.scrollbar(frame): flattens a Blizzard scroll bar, conservatively.
--
-- New here (idAutomation draws its own ScrollingContainer and never had to
-- restyle a stock bar). Two shapes exist and both are handled through the
-- base widget API plus guarded keys, never by assuming a template's region
-- names:
--
--   * the classic UIPanelScrollBarTemplate: a Slider. Its thumb comes from
--     `Slider:GetThumbTexture()`; its up/down arrows are its child Buttons
--     (`GetChildren`, filtered by `IsObjectType("Button")`).
--   * the modern ScrollBar (MinimalScrollBar and kin): a Frame with a guarded
--     `.Track` whose guarded `.Thumb` is a Button; its arrows are its child
--     Buttons, found the same way.
--
-- Exactly what it touches:
--
--   * adds ONE flat backing texture of ours (`well`, recessed) behind the
--     bar;
--   * hides the bar's own Texture REGIONS (the track art) except the thumb:
--     `Hide` on texture regions only, never on a frame;
--   * the thumb: a texture thumb is re-pointed at WHITE8X8 and tinted; a
--     Button thumb gets its texture regions hidden and one flat fill of ours;
--   * each arrow Button keeps its own glyph (flattening it to a block would
--     lose the arrow) but is desaturated and tinted textDim through
--     `Get*Texture` and `SetDesaturated`/`SetVertexColor`, all guarded.
--
-- It never moves, resizes, reparents, shows or hides a frame, and never sets
-- a script, so the bar's behaviour stays Blizzard's. Idempotent.

local T, minor = LibStub("idLibTheme-1.0", true)
if not T or minor ~= 1 then return end

local rawget, type, pcall, ipairs = rawget, type, pcall, ipairs

-- The thumb's colour: the dim text at half strength. Idle chrome, so not the
-- accent; light enough to find on the recessed track.
local THUMB_TOKEN, THUMB_ALPHA = "textDim", 0.5

local function isType(obj, kind)
  if type(obj) ~= "table" or type(obj.IsObjectType) ~= "function" then return false end
  local ok, yes = pcall(obj.IsObjectType, obj, kind)
  return ok and yes == true
end

-- A guarded keyed child: a table that answers to `kind`, else nil.
local function child(frame, key, kind)
  local c = rawget(frame, key)
  if isType(c, kind) then return c end
  return nil
end

-- Hides every Texture region of `frame` except `keep`.
local function hideTextures(frame, keep)
  if type(frame.GetRegions) ~= "function" then return end
  local regions = { frame:GetRegions() }
  for i = 1, #regions do
    local r = regions[i]
    if r ~= keep and isType(r, "Texture") and type(r.Hide) == "function" then r:Hide() end
  end
end

-- Our backing, painted under everything the bar draws. Made after the hide
-- pass, so it is never one of the regions hidden.
local function backing(frame, name, token, alpha)
  if type(frame.CreateTexture) ~= "function" then return nil end
  local p = T._parts(frame)
  local tex = p[name]
  if not tex then
    tex = frame:CreateTexture(nil, "BACKGROUND", nil, -8)
    tex:SetAllPoints(frame)
    p[name] = tex
  end
  if alpha then
    tex:SetColorTexture(T.alpha(token, alpha))
  else
    tex:SetColorTexture(T.rgba(token))
  end
  return tex
end

local function slotTexture(btn, slot)
  local get = btn["Get" .. slot .. "Texture"]
  if type(get) ~= "function" then return nil end
  return get(btn)
end

local function tintArrow(btn)
  local r, g, b = T.rgba("textDim")
  for _, slot in ipairs({ "Normal", "Pushed", "Disabled" }) do
    local tex = slotTexture(btn, slot)
    if tex then
      if type(tex.SetDesaturated) == "function" then tex:SetDesaturated(true) end
      if type(tex.SetVertexColor) == "function" then
        tex:SetVertexColor(r, g, b, slot == "Disabled" and 0.4 or 1)
      end
    end
  end
  local hl = slotTexture(btn, "Highlight")
  if hl and type(hl.SetVertexColor) == "function" then
    hl:SetVertexColor(T.rgba("hoverStrong"))
  end
end

local function arrows(frame, thumbButton)
  if type(frame.GetChildren) ~= "function" then return end
  local kids = { frame:GetChildren() }
  for i = 1, #kids do
    local k = kids[i]
    if k ~= thumbButton and isType(k, "Button") then tintArrow(k) end
  end
end

function T.widgets.scrollbar(frame)
  if not frame or not T.skinned(frame, "widgets.scrollbar") then return false end

  local thumbTex = type(frame.GetThumbTexture) == "function" and frame:GetThumbTexture() or nil
  if thumbTex then
    -- Classic Slider.
    hideTextures(frame, thumbTex)
    backing(frame, "scrollWell", "well")
    if type(thumbTex.SetTexture) == "function" then
      thumbTex:SetTexture(T.active().textures.white)
    end
    if type(thumbTex.SetVertexColor) == "function" then
      thumbTex:SetVertexColor(T.alpha(THUMB_TOKEN, THUMB_ALPHA))
    end
    arrows(frame, nil)
    return true
  end

  -- Modern ScrollBar: the bar's and the track's own art goes.
  hideTextures(frame, nil)
  backing(frame, "scrollWell", "well")
  local track = child(frame, "Track", "Frame")
  local thumb = track and child(track, "Thumb", "Button") or nil
  if track then hideTextures(track, nil) end
  if thumb then
    hideTextures(thumb, nil)
    backing(thumb, "scrollThumb", THUMB_TOKEN, THUMB_ALPHA)
  end
  arrows(frame, thumb)
  return true
end
