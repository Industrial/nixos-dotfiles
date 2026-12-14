-- A sound on every incoming whisper, on the Master channel so it plays with sound effects off, and with background sound on so it is heard while the game is not focused (an addon cannot see window focus).
SetCVar("Sound_EnableSoundWhenGameIsInBG",1)
local f=CreateFrame("Frame")
f:RegisterEvent("CHAT_MSG_WHISPER")
f:RegisterEvent("CHAT_MSG_BN_WHISPER")
f:SetScript("OnEvent",function()PlaySound(SOUNDKIT.TELL_MESSAGE,"Master")end)
