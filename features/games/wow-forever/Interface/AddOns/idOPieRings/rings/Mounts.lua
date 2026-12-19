-- Mounts: the random favourite mount, then every class's mount and travel spell (no limit). Unknown
-- spells hide themselves. {"mount", 0} is the only mount form that works on CI_4E: never a
-- per-mount token. Slice mnemonics are permanent (D1).
local spell, mount = idOR.slice.spell, idOR.slice.mount

idOR.Ring({
  key = "Mounts", name = "Mounts",
  slices = {
    mount(0, "RandomFavourite"),
    spell(13819, "SummonWarhorse"),
    spell(23214, "SummonCharger"),
    spell(5784, "SummonFelsteed"),
    spell(23161, "SummonDreadsteed"),
    spell(783, "TravelForm"),
    spell(1066, "AquaticForm"),
    spell(2645, "GhostWolf"),
    spell(5118, "AspectOfTheCheetah"),
    spell(13159, "AspectOfThePack"),
  },
})
