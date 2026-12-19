-- idSkin Start: loads last (after panels/*.lua) and wires the engine to the client's events.
local idSkin = _G.idSkin

local f = CreateFrame("Frame")
idSkin.eventFrame = f
f:RegisterEvent("ADDON_LOADED")
f:RegisterEvent("PLAYER_LOGIN")
f:SetScript("OnEvent", function(_, event, ...) idSkin.onEvent(event, ...) end)

-- Loaded late (e.g. by hand after login): catch up at once.
if type(_G.IsLoggedIn) == "function" and _G.IsLoggedIn() then
  idSkin.loadDB()
  idSkin.onEvent("PLAYER_LOGIN")
end
