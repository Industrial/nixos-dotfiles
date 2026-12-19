-- T.widgets.checkbox(cb): a CheckButton IS-A Button (the same slots
-- `T.widgets.button` handles) plus its own checked-state slot.
--
-- A port of idAutomation's `src/lib/ui/FlatCheckbox.moon`. The checked
-- texture is flattened too and tinted the accent instead of the stock
-- checkmark, so a checked toggle reads as "this option" in the same colour as
-- everything else that means active or selected.
--
-- Idempotent through `T.widgets.button`'s marker and its own.

local T, minor = LibStub("idLibTheme-1.0", true)
if not T or minor ~= 1 then return end

function T.widgets.checkbox(cb)
  if not cb or not T.skinned(cb, "widgets.checkbox") then return false end
  T.widgets.button(cb)
  T._flatSlot(cb, "Checked", "accent")
  T._flatSlot(cb, "DisabledChecked", "textDim")
  return true
end
