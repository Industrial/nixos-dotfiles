-- T.widgets.button(btn): flattens a Button's art down to flat colour.
--
-- A port of idAutomation's `src/lib/ui/FlatButton.moon`. It goes through the
-- base Button widget's own Normal/Pushed/Highlight/Disabled texture slots
-- (`Set*Texture` / `Get*Texture`, which every Button has whatever template it
-- inherits) and never through template-internal region names, so it works
-- regardless of how this client's template names its sub-textures. That is
-- the style guide's "flatten via base widget API" rule; region names such as
-- `Left`/`Middle`/`Right` are the caller's business, behind guards.
--
-- The label is a FontString the TEMPLATE created, so there is no
-- CreateFontString call to name a role at; the role goes on after the fact
-- through `GetFontString`. A button is chrome the player acts on, so it gets
-- the sans at heading weight rather than the row face: a button whose text is
-- identical to the list beside it does not read as pressable.
--
-- Idempotent: the second call for the same button does nothing.

local T, minor = LibStub("idLibTheme-1.0", true)
if not T or minor ~= 1 then return end

T.widgets.BUTTON_LABEL_ROLE = "heading"

function T.widgets.button(btn)
  if not btn or not T.skinned(btn, "widgets.button") then return false end
  T._flatSlot(btn, "Normal", "surfaceHigh")
  T._flatSlot(btn, "Pushed", "pressed")
  -- ADD-blended white at a low alpha: the hover state every interactive
  -- element must have.
  T._flatSlot(btn, "Highlight", "hoverStrong", "ADD")
  -- Disabled sinks to the content surface: recessed, so it reads as "not
  -- now" without a colour of its own.
  T._flatSlot(btn, "Disabled", "surface")
  local label = T._label(btn)
  if label then T.applyFont(label, T.widgets.BUTTON_LABEL_ROLE) end
  return true
end
