-- Travel: every way home or to a city, for every class (no limit). Unknown spells and items not in the
-- bags hide themselves, so each class sees only its own. Slice mnemonics are permanent (D1).
--
-- Mage teleports are the nested internal ring "MageTeleports" (limit=MAGE, rings/classes/MAGE.lua),
-- not inline spells. For a non-mage OPie hides that slice by itself (OPie source, read 2026-12-19):
--   1. CustomRings.lua:16-21 RK_IsRelevantRingDescription is false for limit=MAGE on a non-mage, so
--      RK_SyncRing returns at :276 and never reaches :283-288 (CreateActionSlot + PC:SetRing).
--   2. Without PC:SetRing (OPieCore.lua:1952-1955 -> OR_SyncRing :1037-1043) OR_Rings has no entry
--      for "idORMageTeleports", so the "ring" action creator (OPieCore.lua:48-51) returns nil.
--   3. ActionBook.lua:736-742 GetActionSlot then returns nil without an error.
--   4. RK_SyncRing of Travel (CustomRings.lua:294-299) stores e._action = nil, and :311-319 adds only
--      slices with an action to the collection: the slice is left out.
-- tests/generic.test.lua models these steps.
local spell, item, ring = idOR.slice.spell, idOR.slice.item, idOR.slice.ring

idOR.Ring({
  key = "Travel", name = "Travel", v = 2,
  slices = {
    item(6948, "Hearthstone"),
    spell(556, "AstralRecall"),
    spell(18960, "TeleportMoonglade"),
    spell(1297659, "TeleportDalaran"),
    ring("MageTeleports", "MageTeleports"),
    spell(698, "RitualOfSummoning"),
  },
})
