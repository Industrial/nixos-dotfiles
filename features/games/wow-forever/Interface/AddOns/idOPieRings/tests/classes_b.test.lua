-- rings/classes/{SHAMAN,MAGE,WARLOCK,DRUID}.lua: the leaf-class-rings-b rings, slice for slice.
local T = idORTest
local here = debug.getinfo(1, "S").source:sub(2):match("(.*/)")
local verify = dofile(here .. "verify_spells.lua")

-- Ring name -> { display name, class, internal, slices }. A slice is "spell:<id>:<mnemonic>" or
-- "ring:<nested ring>:<mnemonic>". The order is the plan's (leaf-class-rings-b table).
local SPEC = {
  idORShaman = { "Shaman", "SHAMAN", false, {
    "ring:idORShamanTotems:Totems", "ring:idORShamanImbues:Imbues",
    "spell:2645:GhostWolf", "spell:556:AstralRecall", "spell:2008:AncestralSpirit",
    "spell:546:WaterWalking", "spell:131:WaterBreathing", "spell:6196:FarSight", "spell:370:Purge",
    "spell:526:CurePoison", "spell:2870:CureDisease", "spell:324:LightningShield",
    "spell:408510:WaterShield", "spell:408514:EarthShield",
  } },
  idORShamanTotems = { "Totems", "SHAMAN", true, {
    "ring:idORShamanEarth:Earth", "ring:idORShamanFire:Fire", "ring:idORShamanWater:Water",
    "ring:idORShamanAir:Air", "spell:66842:CallElements", "spell:36936:TotemicRecall",
  } },
  idORShamanEarth = { "Earth", "SHAMAN", true, {
    "spell:2484:Earthbind", "spell:5730:Stoneclaw", "spell:8071:Stoneskin",
    "spell:8075:StrengthEarth", "spell:8143:Tremor",
  } },
  idORShamanFire = { "Fire", "SHAMAN", true, {
    "spell:3599:Searing", "spell:8190:Magma", "spell:8227:Flametongue", "spell:8181:FrostResistance",
  } },
  idORShamanWater = { "Water", "SHAMAN", true, {
    "spell:5394:HealingStream", "spell:5675:ManaSpring", "spell:8166:PoisonCleansing",
    "spell:8170:DiseaseCleansing", "spell:8184:FireResistance", "spell:16190:ManaTide",
  } },
  idORShamanAir = { "Air", "SHAMAN", true, {
    "spell:8177:Grounding", "spell:10595:NatureResistance", "spell:8512:Windfury",
    "spell:8835:GraceAir", "spell:15107:Windwall", "spell:6495:Sentry",
  } },
  idORShamanImbues = { "Imbues", "SHAMAN", true, {
    "spell:8017:Rockbiter", "spell:8024:Flametongue", "spell:8033:Frostbrand", "spell:8232:Windfury",
  } },
  idORMage = { "Mage", "MAGE", false, {
    "ring:idORMageTeleports:Teleports", "ring:idORMagePortals:Portals", "ring:idORMageConjures:Conjures",
    "spell:1459:ArcaneIntellect", "spell:23028:ArcaneBrilliance", "spell:1008:AmplifyMagic",
    "spell:604:DampenMagic", "spell:130:SlowFall", "spell:475:RemoveCurse", "spell:118:Polymorph",
    "spell:1953:Blink", "spell:11958:IceBlock", "spell:12051:Evocation",
  } },
  idORMageTeleports = { "Teleports", "MAGE", true, {
    "spell:3561:Stormwind", "spell:3562:Ironforge", "spell:3565:Darnassus", "spell:3567:Orgrimmar",
    "spell:3563:Undercity", "spell:3566:ThunderBluff", "spell:1297659:Dalaran",
  } },
  idORMagePortals = { "Portals", "MAGE", true, {
    "spell:10059:Stormwind", "spell:11416:Ironforge", "spell:11419:Darnassus", "spell:11417:Orgrimmar",
    "spell:11418:Undercity", "spell:11420:ThunderBluff",
  } },
  idORMageConjures = { "Conjures", "MAGE", true, {
    "spell:587:Food", "spell:5504:Water", "spell:759:Agate", "spell:3552:Jade", "spell:10053:Citrine",
    "spell:10054:Ruby",
  } },
  idORWarlock = { "Warlock", "WARLOCK", false, {
    "ring:idORWarlockDemons:Demons", "ring:idORWarlockStones:Stones",
    "spell:698:Summoning", "spell:5697:UnendingBreath", "spell:132:DetectInvisibility",
    "spell:5500:SenseDemons", "spell:126:EyeKilrogg", "spell:710:Banish", "spell:5782:Fear",
    "spell:5484:HowlTerror", "spell:6789:DeathCoil", "spell:1098:Subjugate", "spell:403789:Metamorphosis",
  } },
  idORWarlockDemons = { "Demons", "WARLOCK", true, {
    "spell:688:Imp", "spell:697:Voidwalker", "spell:712:Succubus", "spell:713:Incubus",
    "spell:691:Felhunter", "spell:1122:Inferno", "spell:18540:RitualDoom", "spell:445459:ExplorerImp",
    "spell:755:HealthFunnel",
  } },
  idORWarlockStones = { "Stones", "WARLOCK", true, {
    "spell:5699:Healthstone", "spell:693:Soulstone", "spell:2362:Spellstone", "spell:6366:Firestone",
  } },
  idORDruid = { "Druid", "DRUID", false, {
    "ring:idORDruidShapeshiftForms:ShapeshiftForms",
    "spell:20484:Rebirth", "spell:437138:Revive", "spell:18960:Moonglade", "spell:29166:Innervate",
    "spell:1126:MarkWild", "spell:21849:GiftWild", "spell:467:Thorns", "spell:2782:RemoveCurse",
    "spell:2893:AbolishPoison", "spell:2637:Hibernate", "spell:2908:SootheAnimal",
    "spell:5225:TrackHumanoids", "spell:22812:Barkskin",
  } },
  idORDruidShapeshiftForms = { "ShapeshiftForms", "DRUID", true, {
    "spell:5487:Bear", "spell:9634:DireBear", "spell:768:Cat", "spell:783:Travel", "spell:1066:Aquatic",
    "spell:24858:Moonkin", "spell:5215:Prowl",
  } },
}

local MAIN = { "idORShaman", "idORMage", "idORWarlock", "idORDruid" }

local function sliceString(s)
  return s[1] .. ":" .. tostring(s[2]) .. ":" .. tostring(s._u)
end

describe("class rings b (Shaman, Mage, Warlock, Druid)", function()
  local env = T.load()
  local rings = env.OPie.rings

  for name, want in pairs(SPEC) do
    it(name .. " has the planned name, limit, internal flag and slices, in order", function()
      local d = rings[name]
      assert.truthy(d, name .. " is not registered")
      assert.equal(want[1], d.name)
      assert.equal(want[2], d.limit)
      -- every class ring is internal: the Class ring is the one the user binds (2026-12-19);
      -- want[3] still marks family rings, for the slice caps.
      assert.is_true(d.internal)
      local got = {}
      for i, s in ipairs(d) do got[i] = sliceString(s) end
      assert.same(want[4], got)
    end)
  end

  it("every spell is a spell of the build and of the ring's class", function()
    local descs = {}
    for name in pairs(SPEC) do descs[#descs + 1] = rings[name] end
    local n = verify.assertClassSpells(descs)
    local want = 0
    for _, w in pairs(SPEC) do
      for _, s in ipairs(w[4]) do if s:match("^spell:") then want = want + 1 end end
    end
    assert.equal(want, n)
  end)

  it("puts family ring slices first, nested as little sub-rings (no rotationMode) of internal rings", function()
    for name in pairs(SPEC) do
      local d, seenSpell = rings[name], false
      for i, s in ipairs(d) do
        if s[1] == "ring" then
          assert.is_false(seenSpell, name .. " slice " .. i .. " is a family after a spell")
          assert.is_nil(s.rotationMode)
          assert.is_true(rings[s[2]].internal, s[2])
        else
          assert.equal("spell", s[1])
          seenSpell = true
        end
      end
    end
  end)

  it("keeps main rings at 14 slices or fewer and family rings at 10 or fewer", function()
    for name, w in pairs(SPEC) do
      assert.truthy(#rings[name] <= (w[3] and 10 or 14), name .. " has " .. #rings[name])
    end
  end)

  it("nests only Shaman Totems two deep: Totems > Earth, Fire, Water, Air", function()
    local function depth(name)
      local deepest = 0
      for _, s in ipairs(rings[name]) do
        if s[1] == "ring" then deepest = math.max(deepest, 1 + depth(s[2])) end
      end
      return deepest
    end
    assert.equal(2, depth("idORShaman"))
    for _, name in ipairs({ "idORMage", "idORWarlock", "idORDruid" }) do assert.equal(1, depth(name)) end
    for _, el in ipairs({ "Earth", "Fire", "Water", "Air" }) do
      assert.equal(0, depth("idORShaman" .. el))
    end
  end)

  it("files each totem under its element", function()
    -- Totem elements are game knowledge (the totem's own tooltip and action bar slot), not data:
    -- the DBC has no element field, so they are asserted here by name.
    local ELEMENT = {
      Earthbind = "Earth", Stoneclaw = "Earth", Stoneskin = "Earth", StrengthEarth = "Earth",
      Tremor = "Earth",
      Searing = "Fire", Magma = "Fire", Flametongue = "Fire", FrostResistance = "Fire",
      HealingStream = "Water", ManaSpring = "Water", PoisonCleansing = "Water",
      DiseaseCleansing = "Water", FireResistance = "Water", ManaTide = "Water",
      Grounding = "Air", NatureResistance = "Air", Windfury = "Air", GraceAir = "Air",
      Windwall = "Air", Sentry = "Air",
    }
    local seen = 0
    for _, el in ipairs({ "Earth", "Fire", "Water", "Air" }) do
      for _, s in ipairs(rings["idORShaman" .. el]) do
        assert.equal(ELEMENT[s._u], el, s._u .. " is not a " .. el .. " totem")
        seen = seen + 1
      end
    end
    local total = 0
    for _ in pairs(ELEMENT) do total = total + 1 end
    assert.equal(total, seen)
  end)

  it("gives Mage teleports and portals no faction show=", function()
    for _, name in ipairs({ "idORMageTeleports", "idORMagePortals" }) do
      assert.is_nil(rings[name].show, name)
      for _, s in ipairs(rings[name]) do assert.is_nil(s.show, name .. " " .. s._u) end
    end
  end)

  it("sets no show= and no hotkey on any of these rings or their slices", function()
    for name in pairs(SPEC) do
      assert.is_nil(rings[name].show, name)
      assert.is_nil(rings[name].hotkey, name)
      for _, s in ipairs(rings[name]) do
        assert.is_nil(s.show, name .. " " .. s._u)
        assert.is_nil(s.hotkey, name .. " " .. s._u)
      end
    end
  end)

  it("registers the four main rings", function()
    for _, name in ipairs(MAIN) do assert.truthy(rings[name], name) end
  end)
end)
