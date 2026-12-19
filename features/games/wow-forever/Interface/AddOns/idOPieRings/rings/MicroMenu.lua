-- MicroMenu: the micro-menu panels OPie can open on WoW Forever (CI_4E). Reputation, currency and
-- achievements are removed on this client (OPie Libs/ActionBook/Handlers.lua, CI_4E branch).
local panel = idOR.slice.panel
idOR.Ring({
  key = "MicroMenu",
  name = "MicroMenu",
  slices = {
    panel("character", "character"),
    panel("spellbook", "spellbook"),
    panel("talents", "talents"),
    panel("quests", "quests"),
    panel("groupfinder", "groupfinder"),
    panel("collections", "collections"),
    panel("guild", "guild"),
    panel("map", "map"),
    panel("social", "social"),
    panel("calendar", "calendar"),
    panel("options", "options"),
    panel("macro", "macro"),
    panel("gamemenu", "gamemenu"),
    panel("legacy", "legacy"),
  },
})
