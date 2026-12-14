-- The XP bar reads "(total - gained) / last gain = repetitions left": how many more gains like the last one finish the level. The text is always shown (CVar xpBarText), on the stock bar and on Bartender4's copy of it. The last gain is kept per character (idXPTextDB), so the line is complete right after login.
local prevXP,prevMax
local hooked={}
local function text()
  local xp,max=UnitXP("player"),UnitXPMax("player")
  local last=idXPTextDB
  if type(last)=="number"and last>0 then
    return("(%d - %d) / %d = %d"):format(max,xp,last,math.ceil((max-xp)/last))
  end
  return("(%d - %d) / ? = ?"):format(max,xp)
end
local function refresh()
  for bar in pairs(hooked)do bar:SetBarText(text())end
  if MainMenuBarExpText then MainMenuBarExpText:SetText(text())MainMenuBarExpText:Show()end
end
-- The bar writes its own text in UpdateCurrentText (on every change and on hover): write ours right after.
local function hook(bar)
  if not bar or hooked[bar]or not bar.UpdateCurrentText or not bar.SetBarText then return end
  hooked[bar]=true
  hooksecurefunc(bar,"UpdateCurrentText",function(self)self:SetBarText(text())end)
  if bar.UpdateTextVisibility then bar:UpdateTextVisibility()end
end
local function scanManager(manager,index)
  if not manager or type(manager.barContainers)~="table"then return end
  for _,container in pairs(manager.barContainers)do
    if type(container.bars)=="table"then hook(container.bars[index])end
  end
end
-- Bartender4 builds its bars when it is enabled, so this runs again later; hooking is once per bar.
local function scan()
  local enum=StatusTrackingBarInfo and StatusTrackingBarInfo.BarsEnum
  if enum and enum.Experience then
    scanManager(StatusTrackingBarManager,enum.Experience)
    scanManager(BT4StatusTrackingBarManager,enum.Experience)
  end
  refresh()
end
-- Clients with the old XP bar: its text goes through TextStatusBar_UpdateTextString.
if MainMenuExpBar and TextStatusBar_UpdateTextString then
  hooksecurefunc("TextStatusBar_UpdateTextString",function(bar)
    if bar==MainMenuExpBar and MainMenuBarExpText then MainMenuBarExpText:SetText(text())MainMenuBarExpText:Show()end
  end)
end
local f=CreateFrame("Frame")
f:RegisterEvent("PLAYER_ENTERING_WORLD")
f:RegisterEvent("PLAYER_XP_UPDATE")
f:SetScript("OnEvent",function(_,event)
  local xp,max=UnitXP("player"),UnitXPMax("player")
  if event=="PLAYER_ENTERING_WORLD"then
    SetCVar("xpBarText",1)
    C_Timer.After(2,scan)
  elseif prevXP then
    -- A level up in between: what was left of the old level plus what is in the new one.
    local gain=max~=prevMax and(prevMax-prevXP)+xp or xp-prevXP
    if gain>0 then idXPTextDB=gain end
  end
  prevXP,prevMax=xp,max
  scan()
end)
