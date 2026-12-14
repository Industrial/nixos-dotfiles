-- Solo, nobody else can want the item: confirm the "this item will bind to you" loot prompt. In a party or raid the prompt stays.
local f=CreateFrame("Frame")
f:RegisterEvent("LOOT_BIND_CONFIRM")
f:SetScript("OnEvent",function(_,_,slot)
  if IsInGroup()or not slot then return end
  ConfirmLootSlot(slot)
  StaticPopup_Hide("LOOT_BIND")
  C_Timer.After(0,function()StaticPopup_Hide("LOOT_BIND")end)
end)
