-- idSkin panel "gamemenu": the Escape menu.
--
-- Frame names assumed (WoW Forever, Interface 16001), each guarded:
--   GameMenuFrame          the panel. OPie's ActionBook opens and closes it as GameMenuFrame
--                          (Libs/ActionBook/Handlers.lua:1665, 1669).
--   its buttons            children of GameMenuFrame: named GameMenuButton* on the older UI, made
--                          from a pool when the menu opens on the newer one. The walk flattens the
--                          ones that exist at login; an OnShow post-hook walks again, so pooled
--                          buttons are flattened too (the button helper is idempotent).
--   GameMenuFrame.Header   the title plate (DialogHeaderTemplate): its chrome regions are
--                          stripped and its text (Header.Text or GameMenuFrameHeaderText) goes
--                          into the panelTitle role. The text itself stays Blizzard's.
--   GameMenuFrame.Border   the dialog border (DialogBorderTemplate): hidden, it is decoration.
local idSkin = _G.idSkin

idSkin.Panel{
  key = "gamemenu",
  frame = "GameMenuFrame",
  extras = function(frame, kit)
    local header = kit.child(frame, "Header")
    if header then kit.stripChrome(header, nil, frame) end
    kit.hide(kit.child(frame, "Border"), frame)
    kit.title(frame)
    kit.onShow(frame, function(f) kit.walk(f) end)
  end,
}
