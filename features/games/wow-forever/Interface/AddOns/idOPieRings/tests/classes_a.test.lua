-- Class rings A (Warrior, Paladin, Hunter, Rogue, Priest): the exact slices of every ring, in order,
-- per the plan's ring table (leaf-class-rings-a), and their spells checked against idLibSpellTable.
local T = idORTest
local here = debug.getinfo(1, "S").source:sub(2):match("(.*/)")
local verify = dofile(here .. "verify_spells.lua")

local MAIN_MAX, FAMILY_MAX = 14, 10

-- Each entry: ring key, display name, limit, internal, slices as { actionType, arg, mnemonic }.
local function R(n) return { "ring", "idOR" .. n } end
local function S(id) return { "spell", id } end
local SPEC = {
  { "Warrior", "Warrior", "WARRIOR", nil, {
    { R"WarriorStances", "Stances" }, { S(5242), "BattleShout" }, { S(403215), "CommandingShout" },
    { S(1161), "ChallengingShout" }, { S(5246), "IntimidatingShout" }, { S(871), "ShieldWall" },
    { S(12975), "LastStand" }, { S(20230), "Retaliation" }, { S(1719), "Recklessness" },
    { S(18499), "BerserkerRage" }, { S(2687), "Bloodrage" }, { S(355), "Taunt" } } },
  { "WarriorStances", "Stances", "WARRIOR", true, {
    { S(2457), "BattleStance" }, { S(71), "DefensiveStance" }, { S(2458), "BerserkerStance" } } },
  { "Paladin", "Paladin", "PALADIN", nil, {
    { R"PaladinAuras", "Auras" }, { R"PaladinBlessings", "Blessings" }, { S(7328), "Redemption" },
    { S(633), "LayOnHands" }, { S(19752), "DivineIntervention" }, { S(642), "DivineShield" },
    { S(498), "DivineProtection" }, { S(853), "HammerOfJustice" }, { S(20066), "Repentance" },
    { S(2878), "TurnUndead" }, { S(4987), "Cleanse" }, { S(25780), "RighteousFury" },
    { S(5502), "SenseUndead" } } },
  { "PaladinAuras", "Auras", "PALADIN", true, {
    { S(465), "DevotionAura" }, { S(7294), "RetributionAura" }, { S(19746), "ConcentrationAura" },
    { S(19876), "ShadowResistanceAura" }, { S(19888), "FrostResistanceAura" },
    { S(19891), "FireResistanceAura" } } },
  { "PaladinBlessings", "Blessings", "PALADIN", true, {
    { S(19740), "BlessingOfMight" }, { S(19742), "BlessingOfWisdom" }, { S(20217), "BlessingOfKings" },
    { S(1044), "BlessingOfFreedom" }, { S(1022), "BlessingOfProtection" },
    { S(6940), "BlessingOfSacrifice" }, { S(25782), "GreaterBlessingOfMight" },
    { S(25894), "GreaterBlessingOfWisdom" }, { S(25898), "GreaterBlessingOfKings" } } },
  { "Hunter", "Hunter", "HUNTER", nil, {
    { R"HunterAspects", "Aspects" }, { R"HunterPet", "Pet" }, { R"HunterTracking", "Tracking" },
    { R"HunterTraps", "Traps" }, { S(5384), "FeignDeath" }, { S(781), "Disengage" },
    { S(19263), "Deterrence" }, { S(1543), "Flare" }, { S(1221404), "EnchantedFlare" },
    { S(6197), "EagleEye" }, { S(1513), "ScareBeast" }, { S(19801), "TranquilizingShot" } } },
  { "HunterAspects", "Aspects", "HUNTER", true, {
    { S(13165), "AspectOfTheHawk" }, { S(13163), "AspectOfTheMonkey" }, { S(5118), "AspectOfTheCheetah" },
    { S(13159), "AspectOfThePack" }, { S(13161), "AspectOfTheBeast" }, { S(20043), "AspectOfTheWild" },
    { S(415423), "AspectOfTheViper" }, { S(469145), "AspectOfTheFalcon" }, { S(19506), "TrueshotAura" } } },
  { "HunterPet", "Pet", "HUNTER", true, {
    { S(883), "CallPet" }, { S(2641), "DismissPet" }, { S(982), "RevivePet" }, { S(136), "MendPet" },
    { S(6991), "FeedPet" }, { S(1515), "TameBeast" }, { S(1462), "BeastLore" },
    { S(1002), "EyesOfTheBeast" }, { S(5149), "BeastTraining" }, { S(1293241), "SummonHawk" } } },
  { "HunterTracking", "Tracking", "HUNTER", true, {
    { S(1494), "TrackBeasts" }, { S(19883), "TrackHumanoids" }, { S(19884), "TrackUndead" },
    { S(19885), "TrackHidden" }, { S(19880), "TrackElementals" }, { S(19878), "TrackDemons" },
    { S(19882), "TrackGiants" }, { S(19879), "TrackDragonkin" } } },
  { "HunterTraps", "Traps", "HUNTER", true, {
    { S(1499), "FreezingTrap" }, { S(13809), "FrostTrap" }, { S(13795), "ImmolationTrap" },
    { S(13812), "ExplosiveTrap" } } },
  { "Rogue", "Rogue", "ROGUE", nil, {
    { R"RoguePoisons", "Poisons" }, { S(1784), "Stealth" }, { S(1856), "Vanish" }, { S(2983), "Sprint" },
    { S(5277), "Evasion" }, { S(2070), "Sap" }, { S(2094), "Blind" }, { S(1725), "Distract" },
    { S(921), "PickPocket" }, { S(1804), "PickLock" }, { S(2836), "DetectTraps" },
    { S(1842), "DisarmTrap" } } },
  { "Priest", "Priest", "PRIEST", nil, {
    { R"PriestBuffs", "Buffs" }, { S(2006), "Resurrection" }, { S(15473), "Shadowform" }, { S(586), "Fade" },
    { S(1706), "Levitate" }, { S(605), "MindControl" }, { S(9484), "ShackleUndead" },
    { S(8122), "PsychicScream" }, { S(453), "MindSoothe" }, { S(2096), "MindVision" },
    { S(527), "DispelMagic" }, { S(552), "AbolishDisease" } } },
  { "PriestBuffs", "Buffs", "PRIEST", true, {
    { S(1243), "PowerWordFortitude" }, { S(21562), "PrayerOfFortitude" }, { S(14752), "DivineSpirit" },
    { S(27681), "PrayerOfSpirit" }, { S(976), "ShadowProtection" },
    { S(27683), "PrayerOfShadowProtection" }, { S(588), "InnerFire" }, { S(6346), "FearWard" } } },
}

describe("class rings A", function()
  local env = T.load()
  local rings = env.OPie.rings

  local function desc(ringKey) return rings["idOR" .. ringKey] end

  for _, spec in ipairs(SPEC) do
    local ringKey, name, limit, internal, want = spec[1], spec[2], spec[3], spec[4], spec[5]
    describe(ringKey, function()
      it("is registered with its name, limit and internal flag", function()
        local d = desc(ringKey)
        assert.truthy(d, "idOR" .. ringKey .. " is not registered")
        assert.equal(name, d.name)
        assert.equal(limit, d.limit)
        -- every class ring is internal: the Class ring is the one the user binds (2026-12-19);
        -- the spec column still marks family rings, for the slice caps below.
        assert.is_true(d.internal)
        assert.is_nil(d.show)
        assert.is_nil(d.hotkey)
      end)

      it("has exactly the planned slices, in order", function()
        local got, exp = {}, {}
        for i, s in ipairs(desc(ringKey)) do got[i] = { s[1], s[2], s._u } end
        for i, w in ipairs(want) do exp[i] = { w[1][1], w[1][2], w[2] } end
        assert.same(exp, got)
      end)

      it("keeps the slice caps", function()
        assert.truthy(#desc(ringKey) <= (internal and FAMILY_MAX or MAIN_MAX))
      end)

      it("puts family rings first, as little sub-rings (no rotationMode) of internal rings", function()
        local d, seenSpell = desc(ringKey), false
        for i, s in ipairs(d) do
          assert.is_nil(s.show, ringKey .. "[" .. i .. "] has show=")
          if s[1] == "ring" then
            assert.is_false(seenSpell, ringKey .. "[" .. i .. "]: family ring after a spell")
            assert.is_nil(s.rotationMode)
            assert.is_true(rings[s[2]].internal)
          else
            seenSpell = true
          end
        end
      end)
    end)
  end

  it("passes assertClassSpells for every spell slice", function()
    local descs = {}
    for _, spec in ipairs(SPEC) do descs[#descs + 1] = desc(spec[1]) end
    local n = 0
    for _, spec in ipairs(SPEC) do
      for _, w in ipairs(spec[5]) do if w[1][1] == "spell" then n = n + 1 end end
    end
    assert.equal(n, verify.assertClassSpells(descs))
  end)

  it("is loaded from the TOC, class files alphabetical before Register.lua", function()
    local files, classes = T.tocFiles(), {}
    for i, f in ipairs(files) do
      local c = f:match("^rings/classes/(%u+)%.lua$")
      if c then classes[#classes + 1] = { c, i } end
    end
    for i = 2, #classes do assert.truthy(classes[i - 1][1] < classes[i][1]) end
    assert.equal("Register.lua", files[#files])
    for _, c in ipairs({ "HUNTER", "PALADIN", "PRIEST", "ROGUE", "WARRIOR" }) do
      local found = false
      for _, e in ipairs(classes) do found = found or e[1] == c end
      assert.is_true(found, c .. ".lua is not in the TOC")
    end
  end)
end)
