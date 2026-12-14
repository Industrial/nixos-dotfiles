-- Asks the server once at login for the time played on this level (with the chat frames not listening, so nothing is printed), counts on from there, and prints the total when the level is finished.
local played,at
local muted={}
local function mute()
  for i=1,NUM_CHAT_WINDOWS or 10 do
    local c=_G["ChatFrame"..i]
    if c and c:IsEventRegistered("TIME_PLAYED_MSG")then muted[c]=true c:UnregisterEvent("TIME_PLAYED_MSG")end
  end
end
local function unmute()
  for c in pairs(muted)do c:RegisterEvent("TIME_PLAYED_MSG")end
  muted={}
end
local f=CreateFrame("Frame")
f:RegisterEvent("PLAYER_LOGIN")
f:RegisterEvent("TIME_PLAYED_MSG")
f:RegisterEvent("PLAYER_LEVEL_UP")
f:SetScript("OnEvent",function(_,event,a,b)
  if event=="PLAYER_LOGIN"then
    mute()
    RequestTimePlayed()
    -- Never leave /played silent if the answer does not come.
    C_Timer.After(10,unmute)
  elseif event=="TIME_PLAYED_MSG"then
    if type(b)=="number"then played,at=b,GetTime()end
    C_Timer.After(0,unmute)
  elseif played then
    print(("Level %d took %s."):format(a-1,SecondsToTime(played+GetTime()-at)))
    played,at=0,GetTime()
  end
end)
