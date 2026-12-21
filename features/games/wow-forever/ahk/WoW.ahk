; WoW Forever hotkeys (AutoHotkey v1.1). bin/link-wow-forever links this folder
; into the Battle.net Wine prefix as C:\Program Files\AutoHotkey\Scripts. Launch
; it from Lutris in that same prefix and runner, so it shares WoW's wineserver;
; a Wine process outside that session cannot see or send keys to WoW.
;
; Keep to one key press = one action: Blizzard allows remapping, not automation.
#NoEnv
#SingleInstance Force
#Persistent
SendMode Input
SetTitleMatchMode 2

TrayTip, AutoHotkey, WoW.ahk loaded (Ctrl+Alt+S pauses`, Ctrl+Alt+R reloads`, Ctrl+Alt+Q quits), 5

; Script control: works anywhere, and keeps working while suspended
; (Suspend as a hotkey's first line, or Suspend Permit, exempts it).
^!s::
    Suspend, Toggle
    TrayTip, AutoHotkey, % A_IsSuspended ? "WoW.ahk paused" : "WoW.ahk active", 2
return
^!r::
    Suspend, Permit
    Reload
return
^!q::
    Suspend, Permit
    ExitApp
return

#IfWinActive World of Warcraft
; Test hotkey: Ctrl+Alt+T shows a message box while WoW has focus.
^!t::MsgBox, 64, AutoHotkey, AutoHotkey can see WoW.

; Hold W: send 1, W, R every 100 ms until W is released. $ stops the hotkey
; triggering itself when it sends w. Lowercase on purpose: "W" would send Shift+W.
$w::
    While GetKeyState("w", "P")
    {
        Send, 1wr
        Sleep, 100
    }
return
#IfWinActive
