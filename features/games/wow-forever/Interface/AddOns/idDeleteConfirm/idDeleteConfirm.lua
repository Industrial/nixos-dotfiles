-- Fills the confirmation word into the "type DELETE" box when destroying a good item. The button still has to be clicked.
local WHICH={DELETE_GOOD_ITEM=true,DELETE_GOOD_QUEST_ITEM=true}
hooksecurefunc("StaticPopup_Show",function(which)
  if not WHICH[which]then return end
  local d=StaticPopup_FindVisible(which)
  if not d then return end
  local box=(d.GetEditBox and d:GetEditBox())or d.editBox or d.EditBox
  if box then box:SetText(DELETE_ITEM_CONFIRM_STRING)end
end)
