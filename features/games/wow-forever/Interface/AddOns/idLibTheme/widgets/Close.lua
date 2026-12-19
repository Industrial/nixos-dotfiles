-- T.widgets.close(btn): restyles an EXISTING close button (Blizzard's
-- UIPanelCloseButton and its kin) as a flat "X".
--
-- Derived from idAutomation's `src/lib/ui/CloseButton.moon`, which BUILDS its
-- own button. A skinner must not replace Blizzard's (its click handler, its
-- position and its place in the frame's keyboard and combat handling are
-- Blizzard's), so this keeps the button and changes only what it draws:
--
--   * the stock art in the Normal/Pushed/Disabled slots is swapped for the
--     flat white texture at alpha 0 (Normal, Disabled) or the pressed tint
--     (Pushed), through the base Button API only;
--   * the hover is the same ADD-blended white as every other button;
--   * the X itself is two of our own WHITE8X8 line textures rotated by +-45
--     degrees (`Texture:SetRotation`, guarded), not an image asset, in the
--     neutral textDim: a close button is chrome, not state.
--
-- Idempotent: the second call for the same button does nothing.

local T, minor = LibStub("idLibTheme-1.0", true)
if not T or minor ~= 1 then return end

local type, pi = type, math.pi

T.widgets.CLOSE_LINE_LENGTH = 12
T.widgets.CLOSE_LINE_THICKNESS = 2

local QUARTER_TURN = pi / 4

local function line(btn, rotation)
  local tex = btn:CreateTexture(nil, "OVERLAY")
  tex:SetColorTexture(T.rgba("textDim"))
  tex:SetSize(T.widgets.CLOSE_LINE_LENGTH, T.widgets.CLOSE_LINE_THICKNESS)
  tex:SetPoint("CENTER", btn, "CENTER", 0, 0)
  if type(tex.SetRotation) == "function" then tex:SetRotation(rotation) end
  return tex
end

function T.widgets.close(btn)
  if not btn or not T.skinned(btn, "widgets.close") then return false end
  T._flatSlot(btn, "Normal", "surfaceHigh", nil, 0)
  T._flatSlot(btn, "Pushed", "pressed")
  T._flatSlot(btn, "Highlight", "hoverStrong", "ADD")
  T._flatSlot(btn, "Disabled", "surfaceHigh", nil, 0)
  if type(btn.CreateTexture) == "function" then
    local p = T._parts(btn)
    p.closeA = p.closeA or line(btn, QUARTER_TURN)
    p.closeB = p.closeB or line(btn, -QUARTER_TURN)
  end
  return true
end
