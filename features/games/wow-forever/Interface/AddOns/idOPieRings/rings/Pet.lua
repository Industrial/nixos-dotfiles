-- Pet: pet commands, then the hunter and warlock pet spells (no limit). The petspell commands are
-- OPie's CI_4E tokens (Libs/ActionBook/Handlers.lua:1254-1264: stay, follow, attack, defend, passive,
-- dismiss, and aggressive on CI_4E only); they carry "[petcontrol,@pet,help,novehicleui]" (:1237),
-- so they hide without a pet. Unknown spells hide themselves. Slice mnemonics are permanent (D1).
-- Overlaps the user's hand-made "Pet Control" ring, which stays untouched.
local spell, petcmd = idOR.slice.spell, idOR.slice.petcmd

idOR.Ring({
  key = "Pet", name = "Pet",
  slices = {
    petcmd("attack", "Attack"),
    petcmd("follow", "Follow"),
    petcmd("stay", "Stay"),
    petcmd("passive", "Passive"),
    petcmd("defend", "Defensive"),
    petcmd("aggressive", "Aggressive"),
    petcmd("dismiss", "Dismiss"),
    spell(883, "CallPet"),
    spell(982, "RevivePet"),
    spell(136, "MendPet"),
    spell(6991, "FeedPet"),
    spell(755, "HealthFunnel"),
  },
})
