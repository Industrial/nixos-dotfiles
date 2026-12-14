-- Tints an action button's icon red while its action is out of range of the target. Covers the stock bars and Bartender4 (BT4Button1-180, LibActionButton); buttons are looked up by name each pass, so bars created late are picked up.
local PREFIX={"ActionButton","MultiBarBottomLeftButton","MultiBarBottomRightButton","MultiBarRightButton","MultiBarLeftButton","MultiBar5Button","MultiBar6Button","MultiBar7Button"}
local NAMES={}
for _,p in ipairs(PREFIX)do for i=1,12 do NAMES[#NAMES+1]=p..i end end
for i=1,180 do NAMES[#NAMES+1]="BT4Button"..i end
local red={}
local secret=issecretvalue or function()return false end
-- The action slot: LibActionButton keeps it in _state_action (only for type "action"), the stock buttons in .action.
local function slot(b)
  local a
  if b._state_type~=nil then a=b._state_type=="action"and b._state_action else a=b.action end
  return type(a)=="number"and a or nil
end
-- Back in range: the colour the button would have had (usable, out of mana, unusable).
local function restore(b,a)
  local usable,noMana=true,false
  if a then usable,noMana=IsUsableAction(a)end
  if secret(usable)or secret(noMana)or usable then b.icon:SetVertexColor(1,1,1)
  elseif noMana then b.icon:SetVertexColor(.5,.5,1)
  else b.icon:SetVertexColor(.4,.4,.4)end
end
C_Timer.NewTicker(.1,function()
  for i=1,#NAMES do
    local b=_G[NAMES[i]]
    if b and b.icon and b:IsVisible()then
      local a=slot(b)
      local r=a and IsActionInRange(a)
      if a and not secret(r)and r==false then
        red[b]=true
        b.icon:SetVertexColor(.8,.1,.1)
      elseif red[b]then
        red[b]=nil
        restore(b,a)
      end
    end
  end
end)
