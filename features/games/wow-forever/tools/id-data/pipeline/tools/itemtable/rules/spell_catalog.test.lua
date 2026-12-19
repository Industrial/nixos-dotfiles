-- The spell catalog (rules/spell_catalog.lua): the skill-line model the dbc
-- adapter builds, the one naming rule, the class tie-breaks, junk, Spell.Other
-- and the completeness gate. Rows mirror wago.tools' CSV export for Forever
-- 1.60.1.71037 (SkillLine, SkillLineAbility, SpellName, SpellLevels).
local dbc = dofile("tools/itemtable/sources/dbc.lua")
local validate = dofile("tools/itemtable/validate.lua")
local classify = dofile("tools/itemtable/classify.lua")
local coverage = dofile("tools/itemtable/coverage.lua")
local catalog = dofile("tools/itemtable/rules/spell_catalog.lua")
local junk = dofile("tools/itemtable/junk.lua")

local function line(id, name, category, parent)
  return { ID = tostring(id), DisplayName_lang = name, CategoryID = tostring(category),
           ParentSkillLineID = tostring(parent or 0) }
end

local function tables()
  return {
    item = { }, itemSparse = { }, itemEffect = { }, spellEffect = { },
    spell = {
      { ID = "1", Name_lang = "Word of Recall (OLD)" },
      { ID = "118", Name_lang = "Polymorph" },
      { ID = "196", Name_lang = "One-Handed Axes" },
      { ID = "2018", Name_lang = "Blacksmithing" },
      { ID = "2550", Name_lang = "Cooking" },
      { ID = "5149", Name_lang = "Beast Training" },
      { ID = "6603", Name_lang = "Auto Attack" },
      { ID = "9077", Name_lang = "Leather" },
      { ID = "13819", Name_lang = "Summon Warhorse" },
      { ID = "17443", Name_lang = "Air Bubbles" },
      { ID = "18960", Name_lang = "Teleport: Moonglade" },
      { ID = "20484", Name_lang = "Rebirth" },
      { ID = "20594", Name_lang = "Stoneform" },
      { ID = "17", Name_lang = "Bite" },
      { ID = "3110", Name_lang = "Firebolt" },
      { ID = "668", Name_lang = "Language Common" },
      { ID = "4036", Name_lang = "Engineering" },
      { ID = "10696", Name_lang = "Azure Whelpling" },
      { ID = "33388", Name_lang = "Apprentice Riding" },
      { ID = "400000", Name_lang = "Smelt Testium" },
      { ID = "400001", Name_lang = "Mount of Both" },
      { ID = "400002", Name_lang = "Paladin Mount on a Class Line" },
    },
    skillLine = {
      line(8, "Fire", 7), line(44, "Axes", 6), line(164, "Blacksmithing", 11),
      line(185, "Cooking", 9), line(2939, "Cooking", 9, 185), line(261, "Beast Training", 7),
      line(414, "Leather", 8), line(777, "Mounts", 7), line(778, "Companions", 7),
      line(101, "Dwarven Racial", 9), line(573, "Restoration", 7), line(574, "Balance", 7),
      line(208, "Pet - Wolf", 7), line(188, "Pet - Imp", 7), line(98, "Language: Common", 10),
      line(202, "Engineering", 11), line(762, "Riding", 9), line(2933, "Test Profession [DNT]", 11),
      line(594, "Holy", 7),
    },
    skillLineAbility = {
      { Spell = "118", SkillLine = "8", ClassMask = "0" },
      { Spell = "196", SkillLine = "44", ClassMask = "0" },
      { Spell = "2018", SkillLine = "164", ClassMask = "0" },
      { Spell = "2550", SkillLine = "185", ClassMask = "0" },
      { Spell = "5149", SkillLine = "261", ClassMask = "4" },
      { Spell = "9077", SkillLine = "414", ClassMask = "0" },
      { Spell = "13819", SkillLine = "777", ClassMask = "2" },
      { Spell = "400001", SkillLine = "777", ClassMask = "3" },
      { Spell = "400002", SkillLine = "777", ClassMask = "1024" },
      { Spell = "400002", SkillLine = "594", ClassMask = "0" },
      { Spell = "10696", SkillLine = "778", ClassMask = "0" },
      { Spell = "20594", SkillLine = "101", ClassMask = "0" },
      { Spell = "20484", SkillLine = "573", ClassMask = "0" },
      { Spell = "18960", SkillLine = "574", ClassMask = "0" },
      { Spell = "17", SkillLine = "208", ClassMask = "0" },
      { Spell = "3110", SkillLine = "188", ClassMask = "0" },
      { Spell = "668", SkillLine = "98", ClassMask = "0" },
      { Spell = "4036", SkillLine = "202", ClassMask = "0" },
      { Spell = "33388", SkillLine = "762", ClassMask = "0" },
      { Spell = "400000", SkillLine = "2933", ClassMask = "0" },
      { Spell = "1", SkillLine = "8", ClassMask = "0" },
      -- 1038 Blessing of Salvation: on a paladin line, but the build ships no
      -- SpellName row for it, so it is nowhere.
      { Spell = "1038", SkillLine = "594", ClassMask = "0" },
    },
    spellLevels = {
      { SpellID = "118", BaseLevel = "8" }, { SpellID = "20484", BaseLevel = "20" },
      { SpellID = "18960", BaseLevel = "10" }, { SpellID = "6603", BaseLevel = "0" },
    },
  }
end

local function build()
  local doc = dbc.toModel(tables(), { build = "test" })
  local rules = catalog.forDocument(doc)
  return doc, rules, classify.run(doc, rules)
end

local function setsOf(result, id)
  local out = { }
  for name, members in pairs(result.sets) do
    if members[id] ~= nil then
      out[#out + 1] = name
    end
  end
  table.sort(out)
  return out
end

describe("dbc skill-line model", function()
  local doc = dbc.toModel(tables(), { build = "test" })
  local spells = { }
  for _, s in ipairs(doc.spells) do spells[s.id] = s end

  it("reads SkillLine into skillLines {id, name, category, parent}", function()
    local byId = { }
    for _, l in ipairs(doc.skillLines) do byId[l.id] = l end
    assert.are.same({ id = 777, name = "Mounts", category = 7 }, byId[777])
    assert.are.same({ id = 2939, name = "Cooking", category = 9, parent = 185 }, byId[2939])
  end)

  it("lists every spell's lines ascending, and leaves spells on no line without", function()
    assert.are.same({ 594, 777 }, spells[400002].skillLines)
    assert.are.same({ 8 }, spells[118].skillLines)
    assert.is_nil(spells[6603].skillLines)
  end)

  it("validates against the schema", function()
    local ok, problems = validate.validate(doc)
    assert.is_true(ok, problems and problems[1] and problems[1].message)
  end)

  it("rejects a skillLines list that is not integers", function()
    doc.spells[1].skillLines = { "eight" }
    assert.is_false((validate.validate(doc)))
    doc.spells[1].skillLines = nil
  end)
end)

describe("spell catalog naming rule", function()
  it("joins the display name's words, capitalised", function()
    assert.are.equal("CarrionBird", catalog.camel("Carrion Bird"))
    assert.are.equal("BirdOfPrey", catalog.camel("Bird of Prey"))
    assert.are.equal("FirstAid", catalog.camel("First Aid"))
    assert.are.equal("GENERICDND", catalog.camel("GENERIC (DND)"))
  end)

  it("names one set per kind of line", function()
    local L = function(id, name, category) return { id = id, name = name, category = category } end
    assert.are.equal("Spell.Mount", catalog.lineSet(L(777, "Mounts", 7)))
    assert.are.equal("Spell.Companion", catalog.lineSet(L(778, "Companions", 7)))
    assert.are.equal("Spell.Pet.CarrionBird", catalog.lineSet(L(213, "Pet - Carrion Bird", 7), "HUNTER"))
    assert.are.equal("Spell.Class.MAGE.Fire", catalog.lineSet(L(8, "Fire", 7), "MAGE"))
    assert.are.equal("Spell.Profession.Tailoring", catalog.lineSet(L(197, "Tailoring", 11)))
    assert.are.equal("Spell.Profession.FirstAid", catalog.lineSet(L(129, "First Aid", 9), nil, true))
    assert.are.equal("Spell.Racial", catalog.lineSet(L(220, "Racial - Undead", 9)))
    assert.are.equal("Spell.Weapon", catalog.lineSet(L(43, "Swords", 6)))
    assert.are.equal("Spell.Armor", catalog.lineSet(L(293, "Plate Mail", 8)))
    assert.are.equal("Spell.Language", catalog.lineSet(L(98, "Language: Common", 10)))
    assert.are.equal("Spell.Skill.Engraving", catalog.lineSet(L(2851, "Engraving", 7)))
    assert.is_nil(catalog.lineSet(L(2933, "Test Profession [DNT]", 11)))
  end)

  it("gives hunter every category-7 pet line the warlock list does not claim", function()
    local classes = catalog.lineClasses({
      { id = 208, name = "Pet - Wolf", category = 7 }, { id = 188, name = "Pet - Imp", category = 7 },
      { id = 758, name = "Pet - Event - Remote Control", category = 0 },
    })
    assert.are.equal("HUNTER", classes[208])
    assert.are.equal("WARLOCK", classes[188])
    assert.is_nil(classes[758])
    assert.are.equal("WARLOCK", classes[2898]) -- Explorer Imp
  end)
end)

describe("spell catalog sets", function()
  local doc, rules, result = build()

  it("files a class spell under its class and its line, valued by base level", function()
    assert.are.same({ "Spell.All", "Spell.Class.MAGE", "Spell.Class.MAGE.Fire" }, setsOf(result, 118))
    assert.are.equal(8, result.sets["Spell.Class.MAGE"][118])
    assert.are.same({ "Spell.All", "Spell.Class.DRUID", "Spell.Class.DRUID.Restoration" }, setsOf(result, 20484))
    assert.are.equal(20, result.sets["Spell.All"][20484])
  end)

  it("gives a single-class mount line spell to that class (Summon Warhorse)", function()
    assert.are.same({ "Spell.All", "Spell.Class.PALADIN", "Spell.Mount" }, setsOf(result, 13819))
    assert.are.equal(1, result.sets["Spell.Mount"][13819])
  end)

  it("keeps a multi-class mount in Spell.Mount only, and lets a class line win over 777", function()
    assert.are.same({ "Spell.All", "Spell.Mount" }, setsOf(result, 400001))
    assert.are.same({ "Spell.All", "Spell.Class.PALADIN", "Spell.Class.PALADIN.Holy", "Spell.Mount" },
      setsOf(result, 400002))
  end)

  it("files pets by family, and pet lines into their class", function()
    assert.are.same({ "Spell.All", "Spell.Class.HUNTER", "Spell.Pet.Wolf" }, setsOf(result, 17))
    assert.are.same({ "Spell.All", "Spell.Class.WARLOCK", "Spell.Pet.Imp" }, setsOf(result, 3110))
    assert.are.same({ "Spell.All", "Spell.Class.HUNTER", "Spell.Class.HUNTER.BeastTraining" }, setsOf(result, 5149))
  end)

  it("files professions, racials, weapons, armor, languages, companions and the rest", function()
    assert.are.same({ "Spell.All", "Spell.Profession.Blacksmithing" }, setsOf(result, 2018))
    assert.are.same({ "Spell.All", "Spell.Profession.Engineering" }, setsOf(result, 4036))
    assert.are.same({ "Spell.All", "Spell.Profession.Cooking" }, setsOf(result, 2550))
    assert.are.same({ "Spell.All", "Spell.Racial" }, setsOf(result, 20594))
    assert.are.same({ "Spell.All", "Spell.Weapon" }, setsOf(result, 196))
    assert.are.same({ "Spell.All", "Spell.Armor" }, setsOf(result, 9077))
    assert.are.same({ "Spell.All", "Spell.Language" }, setsOf(result, 668))
    assert.are.same({ "Spell.All", "Spell.Companion" }, setsOf(result, 10696))
    assert.are.same({ "Spell.All", "Spell.Skill.Riding" }, setsOf(result, 33388))
  end)

  it("puts spells on no line, or only on a junk line, in Spell.Other", function()
    assert.are.same({ "Spell.All", "Spell.Other" }, setsOf(result, 6603))
    assert.are.equal(1, result.sets["Spell.Other"][6603]) -- base level 0 reads as 1
    assert.are.same({ "Spell.All", "Spell.Other" }, setsOf(result, 17443))
    assert.are.same({ "Spell.All", "Spell.Other" }, setsOf(result, 400000))
  end)

  it("keeps junk in Spell.All at value 0 and out of every other set", function()
    assert.are.same({ "Spell.All" }, setsOf(result, 1))
    assert.are.equal(0, result.sets["Spell.All"][1])
  end)

  it("leaves a spell the build does not ship out of everything (1038)", function()
    assert.are.same({ }, setsOf(result, 1038))
  end)

  it("passes the completeness gate and reports the counts", function()
    local report = coverage.completeness(result, doc, rules)
    assert.are.same({ #doc.spells, #doc.spells, 1, #doc.spells - 1 },
      { report.entities, report.all, report.junk, report.covered })
    assert.is_true((coverage.checkCompleteness("SpellCatalog", report)))
    assert.are.equal(0, coverage.forDomain(result, doc, rules).unclassifiedCount)
  end)
end)

describe("spell catalog completeness gate", function()
  it("fails when a member of Spell.All is in no other set", function()
    local doc, rules, result = build()
    result.sets["Spell.Other"][6603] = nil
    local ok, problems = coverage.checkCompleteness("SpellCatalog", coverage.completeness(result, doc, rules))
    assert.is_false(ok)
    assert.matches("1 in Spell.All and no other set: 6603", problems[1], 1, true)
  end)

  it("fails when a spell is missing from Spell.All", function()
    local doc, rules, result = build()
    result.sets["Spell.All"][118] = nil
    local ok, problems = coverage.checkCompleteness("SpellCatalog", coverage.completeness(result, doc, rules))
    assert.is_false(ok)
    assert.matches("not in Spell.All: 118", problems[1], 1, true)
  end)

  it("fails when junk leaks into another set", function()
    local doc, rules, result = build()
    result.sets["Spell.Other"][1] = 1
    local ok, problems = coverage.checkCompleteness("SpellCatalog", coverage.completeness(result, doc, rules))
    assert.is_false(ok)
    assert.matches("junk in a set besides Spell.All: 1", problems[1], 1, true)
  end)
end)

describe("spell junk rule", function()
  it("is the item rule plus the spell-only markers", function()
    for _, name in ipairs({ "Word of Recall (OLD)", "(Old) Magic Focus", "Visual Effect (DNT)", "Fear (NYI)",
                            "New Magic Missile (Test)", "[DNT] Static Pulse", "Deprecated Solid Shot",
                            "UNUSED Quest - Create Empowered Mojo Bundle", "Wyatt Test" }) do
      assert.is_true(junk.isJunkSpell({ name = name }), name)
    end
  end)

  it("keeps real and hidden spells", function()
    for _, name in ipairs({ "Evade (DND)", "Polymorph", "Holy Light", "Contest of Champions", "Old Tongue" }) do
      assert.is_false(junk.isJunkSpell({ name = name }), name)
    end
  end)
end)

-- The generated data, read back: set names are locked here (SkillLine names
-- can drift between builds; a rename must be a visible spec change).
describe("generated idLibSpellTable SpellCatalog data", function()
  local path = "../../../Interface/AddOns/idLibSpellTable/data/SpellCatalog.lua"
  local data
  local savedLibStub = _G.LibStub
  _G.LibStub = function()
    return { AddData = function(_, _, _, d) data = d end }
  end
  local ok = pcall(dofile, path)
  _G.LibStub = savedLibStub
  if not ok or not data then
    pending("generated data not found at " .. path)
    return
  end
  local function members(set)
    local out = { }
    for entry in (data[set] or ""):gmatch("[^,]+") do
      local id, v = entry:match("^(%d+):?(%d*)$")
      out[tonumber(id)] = tonumber(v) or 1
    end
    return out
  end

  it("has exactly the snapshot set names", function()
    local names = { }
    for name in pairs(data) do names[#names + 1] = name end
    table.sort(names)
    assert.are.same({
      "Spell.All", "Spell.Armor",
      "Spell.Class.DRUID", "Spell.Class.DRUID.Balance", "Spell.Class.DRUID.FeralCombat",
      "Spell.Class.DRUID.Restoration",
      "Spell.Class.HUNTER", "Spell.Class.HUNTER.BeastMastery", "Spell.Class.HUNTER.BeastTraining",
      "Spell.Class.HUNTER.Marksmanship", "Spell.Class.HUNTER.Survival",
      "Spell.Class.MAGE", "Spell.Class.MAGE.Arcane", "Spell.Class.MAGE.Fire", "Spell.Class.MAGE.Frost",
      "Spell.Class.PALADIN", "Spell.Class.PALADIN.Holy", "Spell.Class.PALADIN.Protection",
      "Spell.Class.PALADIN.Retribution",
      "Spell.Class.PRIEST", "Spell.Class.PRIEST.Discipline", "Spell.Class.PRIEST.Holy",
      "Spell.Class.PRIEST.ShadowMagic",
      "Spell.Class.ROGUE", "Spell.Class.ROGUE.Assassination", "Spell.Class.ROGUE.Combat",
      "Spell.Class.ROGUE.Lockpicking", "Spell.Class.ROGUE.Poisons", "Spell.Class.ROGUE.Subtlety",
      "Spell.Class.SHAMAN", "Spell.Class.SHAMAN.ElementalCombat", "Spell.Class.SHAMAN.Enhancement",
      "Spell.Class.SHAMAN.Restoration",
      "Spell.Class.WARLOCK", "Spell.Class.WARLOCK.Affliction", "Spell.Class.WARLOCK.Demonology",
      "Spell.Class.WARLOCK.Destruction", "Spell.Class.WARLOCK.ExplorerImp",
      "Spell.Class.WARRIOR", "Spell.Class.WARRIOR.Arms", "Spell.Class.WARRIOR.Fury",
      "Spell.Class.WARRIOR.Protection",
      "Spell.Companion", "Spell.Language", "Spell.Mount", "Spell.Other",
      "Spell.Pet.Bat", "Spell.Pet.Bear", "Spell.Pet.BirdOfPrey", "Spell.Pet.Boar", "Spell.Pet.CarrionBird",
      "Spell.Pet.Cat", "Spell.Pet.CoreHound", "Spell.Pet.Crab", "Spell.Pet.Crocilisk", "Spell.Pet.Doomguard",
      "Spell.Pet.EventRemoteControl", "Spell.Pet.Felguard", "Spell.Pet.Felhunter", "Spell.Pet.Fox",
      "Spell.Pet.Generic", "Spell.Pet.Gorilla", "Spell.Pet.Hyena", "Spell.Pet.Imp", "Spell.Pet.Infernal",
      "Spell.Pet.Raptor", "Spell.Pet.Scorpid", "Spell.Pet.Spider", "Spell.Pet.Succubus",
      "Spell.Pet.Tallstrider", "Spell.Pet.Turtle", "Spell.Pet.Voidwalker", "Spell.Pet.WindSerpent",
      "Spell.Pet.Wolf",
      "Spell.Profession.Alchemy", "Spell.Profession.Blacksmithing", "Spell.Profession.Cooking",
      "Spell.Profession.Enchanting", "Spell.Profession.Engineering", "Spell.Profession.FirstAid",
      "Spell.Profession.Fishing", "Spell.Profession.Herbalism", "Spell.Profession.Leatherworking",
      "Spell.Profession.Mining", "Spell.Profession.Skinning", "Spell.Profession.Tailoring",
      "Spell.Racial",
      "Spell.Skill.AllSpecializations", "Spell.Skill.AstralPerfectVictory", "Spell.Skill.Comprehension",
      "Spell.Skill.Engraving", "Spell.Skill.GENERICDND", "Spell.Skill.Meditation", "Spell.Skill.Riding",
      "Spell.Skill.Runes", "Spell.Skill.Survival",
      "Spell.Weapon",
    }, names)
  end)

  it("holds the spec's spot checks", function()
    local druid, mage = members("Spell.Class.DRUID"), members("Spell.Class.MAGE")
    assert.is_not_nil(druid[20484]) -- Rebirth
    assert.is_not_nil(druid[437138]) -- Revive
    assert.is_not_nil(druid[18960]) -- Teleport: Moonglade
    assert.is_not_nil(mage[1297659]) -- Teleport: Dalaran
    assert.is_not_nil(members("Spell.Class.PALADIN")[13819]) -- Summon Warhorse, by ClassMask
    assert.is_not_nil(members("Spell.Mount")[13819])
    for name in pairs(data) do
      assert.is_nil(members(name)[1038], name)
    end
  end)

  it("covers every spell of the build", function()
    local all, n = members("Spell.All"), 0
    for _ in pairs(all) do n = n + 1 end
    assert.are.equal(32503, n)
    local other = { }
    for name in pairs(data) do
      if name ~= "Spell.All" then
        for id in pairs(members(name)) do other[id] = true end
      end
    end
    for id, v in pairs(all) do
      assert.is_true(v == 0 or other[id] == true, tostring(id))
      if v == 0 then assert.is_nil(other[id], tostring(id)) end
    end
  end)
end)
