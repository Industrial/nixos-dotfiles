-- An NPC with exactly one gossip option and no quests to give or take: pick the option. Hold Shift while talking to read the window instead.
local f=CreateFrame("Frame")
f:RegisterEvent("GOSSIP_SHOW")
f:SetScript("OnEvent",function()
  if IsShiftKeyDown()then return end
  local G=C_GossipInfo
  if G and G.GetOptions then
    if (G.GetNumActiveQuests()or 0)+(G.GetNumAvailableQuests()or 0)>0 then return end
    local o=G.GetOptions()
    if type(o)~="table"or #o~=1 then return end
    if o[1].gossipOptionID then G.SelectOption(o[1].gossipOptionID)
    elseif G.SelectOptionByIndex then G.SelectOptionByIndex(o[1].orderIndex or 1)end
  elseif GetNumGossipOptions then
    if GetNumGossipActiveQuests()+GetNumGossipAvailableQuests()>0 or GetNumGossipOptions()~=1 then return end
    SelectGossipOption(1)
  end
end)
