-- Hunter: utility, with aspects, pet, tracking and traps as little sub-rings (lowest-rank spell
-- IDs; OPie casts the highest known rank and hides unknown spells). Mnemonics are permanent slice
-- tokens (D1).
local spell, ring = idOR.slice.spell, idOR.slice.ring

idOR.Ring({
  key = "Hunter", name = "Hunter", limit = "HUNTER", internal = true, v = 2,
  slices = {
    ring("HunterAspects", "Aspects"),
    ring("HunterPet", "Pet"),
    ring("HunterTracking", "Tracking"),
    ring("HunterTraps", "Traps"),
    spell(5384, "FeignDeath"),
    spell(781, "Disengage"),
    spell(19263, "Deterrence"),
    spell(1543, "Flare"),
    spell(1221404, "EnchantedFlare"),
    spell(6197, "EagleEye"),
    spell(1513, "ScareBeast"),
    spell(19801, "TranquilizingShot"),
  },
})

idOR.Ring({
  key = "HunterAspects", name = "Aspects", limit = "HUNTER", internal = true,
  slices = {
    spell(13165, "AspectOfTheHawk"),
    spell(13163, "AspectOfTheMonkey"),
    spell(5118, "AspectOfTheCheetah"),
    spell(13159, "AspectOfThePack"),
    spell(13161, "AspectOfTheBeast"),
    spell(20043, "AspectOfTheWild"),
    spell(415423, "AspectOfTheViper"),
    spell(469145, "AspectOfTheFalcon"),
    spell(19506, "TrueshotAura"),
  },
})

idOR.Ring({
  key = "HunterPet", name = "Pet", limit = "HUNTER", internal = true,
  slices = {
    spell(883, "CallPet"),
    spell(2641, "DismissPet"),
    spell(982, "RevivePet"),
    spell(136, "MendPet"),
    spell(6991, "FeedPet"),
    spell(1515, "TameBeast"),
    spell(1462, "BeastLore"),
    spell(1002, "EyesOfTheBeast"),
    spell(5149, "BeastTraining"),
    spell(1293241, "SummonHawk"),
  },
})

idOR.Ring({
  key = "HunterTracking", name = "Tracking", limit = "HUNTER", internal = true,
  slices = {
    spell(1494, "TrackBeasts"),
    spell(19883, "TrackHumanoids"),
    spell(19884, "TrackUndead"),
    spell(19885, "TrackHidden"),
    spell(19880, "TrackElementals"),
    spell(19878, "TrackDemons"),
    spell(19882, "TrackGiants"),
    spell(19879, "TrackDragonkin"),
  },
})

idOR.Ring({
  key = "HunterTraps", name = "Traps", limit = "HUNTER", internal = true,
  slices = {
    spell(1499, "FreezingTrap"),
    spell(13809, "FrostTrap"),
    spell(13795, "ImmolationTrap"),
    spell(13812, "ExplosiveTrap"),
  },
})
