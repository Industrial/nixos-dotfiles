-- Remembers who the last mail went to (per character) and fills that name into an empty To box when the send tab opens. The name is selected, so typing replaces it.
hooksecurefunc("SendMail",function(name)if type(name)=="string"and name~=""then idMailRecentDB=name end end)
local function hook()
  if not SendMailFrame then return false end
  SendMailFrame:HookScript("OnShow",function()
    local box=SendMailNameEditBox
    if not box or type(idMailRecentDB)~="string"or box:GetText()~=""then return end
    box:SetText(idMailRecentDB)
    box:HighlightText()
  end)
  return true
end
if not hook()then
  local f=CreateFrame("Frame")
  f:RegisterEvent("ADDON_LOADED")
  f:SetScript("OnEvent",function(self)if hook()then self:UnregisterAllEvents()end end)
end
