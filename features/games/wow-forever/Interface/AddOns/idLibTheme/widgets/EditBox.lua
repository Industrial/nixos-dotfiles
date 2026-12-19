-- T.widgets.editbox(eb): a flat text input, from a stock one.
--
-- A port of the single-line half of idAutomation's
-- `src/lib/ui/FlatEditBox.moon`. InputBoxTemplate's bevelled art comes from
-- named sub-regions rather than a backdrop, so it cannot be reskinned through
-- SetBackdrop. Per the style guide's additive-and-defensive rule we hide the
-- ones that exist under their standard names (`Left`, `Middle`, `Right`),
-- every one guarded, so on a client that names them differently these are
-- no-ops and the box keeps its stock edges instead of erroring, and draw a
-- flat panel of our own underneath.
--
-- The typed text gets the theme's body face: an EditBox is a FontInstance of
-- its own, so without this the value the player is looking at is the one
-- piece of text the theme never reaches.
--
-- Unlike idAutomation's version this never sets scripts: the box belongs to
-- Blizzard (or another addon), and its handlers are theirs.
--
-- Idempotent: the second call for the same box does nothing.

local T, minor = LibStub("idLibTheme-1.0", true)
if not T or minor ~= 1 then return end

local rawget, type = rawget, type

T.widgets.EDITBOX_REGIONS = { "Left", "Middle", "Right" }

function T.widgets.editbox(eb)
  if not eb or not T.skinned(eb, "widgets.editbox") then return false end
  -- `rawget`, not `eb.Left`: a parentKey child is a plain field of the frame
  -- table, and rawget never mistakes a widget METHOD for a region.
  for _, key in ipairs(T.widgets.EDITBOX_REGIONS) do
    local region = rawget(eb, key)
    if type(region) == "table" and type(region.Hide) == "function" then
      region:Hide()
    end
  end
  if type(eb.CreateTexture) == "function" then
    local p = T._parts(eb)
    local flat = p.editFill
    if not flat then
      flat = eb:CreateTexture(nil, "BACKGROUND", nil, -8)
      -- A little outside the box, as InputBoxTemplate's art is: the text
      -- inset stays where the template put it.
      flat:SetPoint("TOPLEFT", eb, "TOPLEFT", -4, 3)
      flat:SetPoint("BOTTOMRIGHT", eb, "BOTTOMRIGHT", 4, -3)
      p.editFill = flat
    end
    flat:SetColorTexture(T.rgba("surfaceHigh"))
  end
  T.applyFont(eb, "body")
  return true
end
