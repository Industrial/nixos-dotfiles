-- The SPELL CATALOG: every spell the build ships, filed by the skill lines the
-- client puts it on (SkillLineAbility x SkillLine). It is the SpellCatalog
-- domain of idLibSpellTable, beside the use-based Spell domain (rules/spell.lua),
-- which it never changes.
--
-- Comprehensive by construction:
--   Spell.All      every SpellName row of the build. Value: base level or 1;
--                  0 for junk, so "is this a real spell id" still answers.
--   Spell.Other    every non-junk spell no other set holds (NPC, item, quest
--                  and test-harness spells sit on no skill line).
-- and in between one set per kind of line, named by ONE rule (M.lineSet):
--   1. line 777                          -> Spell.Mount
--      line 778                          -> Spell.Companion
--   2. "Pet - <Family>"                  -> Spell.Pet.<Family>
--   3. a class line (M.CLASS_LINES)      -> Spell.Class.<CLASS>.<Line>
--   4. a profession: category 11, or a line that has tier sub-lines
--      (ParentSkillLineID points at it)  -> Spell.Profession.<Line>
--   5. a name holding "Racial"           -> Spell.Racial
--   6. category 6 / 8 / 10               -> Spell.Weapon / Spell.Armor / Spell.Language
--   7. anything else                     -> Spell.Skill.<Line>
-- <Line> and <Family> are the display name's words, capitalised and joined
-- ("Pet - Carrion Bird" -> CarrionBird, "First Aid" -> FirstAid). A line whose
-- name is junk (Test Profession [DNT]) gets no set.
--
-- On top of the line sets, Spell.Class.<CLASS> is the union of that class's
-- lines (its pet lines included), plus the one cross-line rule: a mount-line
-- spell on no class line whose ClassMask names exactly one class is that
-- class's (13819 Summon Warhorse -> PALADIN). A class line always wins over 777.
--
-- Junk (junk.isJunkSpell: the item name rule plus "(OLD)", "(DNT)", "(NYI)",
-- "(Test)") is in Spell.All with value 0 and in no other set.
local junk = dofile("tools/itemtable/junk.lua")
local M = { }

M.ALL = "Spell.All"
M.OTHER = "Spell.Other"
M.MOUNT_LINE = 777
M.COMPANION_LINE = 778

-- The class skill lines, from Forever 1.60.1.71037's SkillLine table. Hunter
-- also owns every category-7 "Pet - <Family>" line the warlock list does not
-- claim (its beast families, whatever a build adds).
M.CLASS_LINES = {
  WARRIOR = { 26, 256, 257 },
  PALADIN = { 594, 267, 184 },
  HUNTER = { 50, 163, 51, 261 },
  ROGUE = { 253, 38, 39, 40, 633 },
  PRIEST = { 56, 613, 78 },
  SHAMAN = { 375, 373, 374 },
  MAGE = { 237, 8, 6 },
  WARLOCK = { 355, 354, 593, 188, 189, 204, 205, 206, 207, 2887, 2898 },
  DRUID = { 574, 134, 573 }
}
M.PET_CLASS = "HUNTER"

local FLAT_CATEGORY = {
  [6] = "Spell.Weapon",
  [8] = "Spell.Armor",
  [10] = "Spell.Language"
}
M.FLAT_CATEGORY = FLAT_CATEGORY
local PROFESSION_CATEGORY = 11
local CLASS_CATEGORY = 7

-- "Pet - Carrion Bird" -> "CarrionBird"; "GENERIC (DND)" -> "GENERICDND".
M.camel = function(name)
  local parts = { }
  for word in tostring(name or ""):gmatch("[%w]+") do
    parts[#parts + 1] = word:sub(1, 1):upper() .. word:sub(2)
  end
  return table.concat(parts)
end

-- lineId -> class token, for the class lines and the hunter pet lines.
M.lineClasses = function(skillLines)
  local out = { }
  for class, lines in pairs(M.CLASS_LINES) do
    for _, id in ipairs(lines) do
      out[id] = class
    end
  end
  for _, line in ipairs(skillLines or { }) do
    if not out[line.id] and line.category == CLASS_CATEGORY and line.name:find("^Pet %- ") then
      out[line.id] = M.PET_CLASS
    end
  end
  return out
end

-- The set a skill line's spells go to (the rule in the header), or nil for a
-- junk line. `hasChildren` is true when some line names it as its parent.
M.lineSet = function(line, class, hasChildren)
  local name = line.name or ""
  if junk.nameMatch(name) then
    return nil
  end
  if line.id == M.MOUNT_LINE then
    return "Spell.Mount"
  end
  if line.id == M.COMPANION_LINE then
    return "Spell.Companion"
  end
  local family = name:match("^Pet %- (.+)$")
  if family then
    return "Spell.Pet." .. M.camel(family)
  end
  if class then
    return ("Spell.Class.%s.%s"):format(class, M.camel(name))
  end
  if line.category == PROFESSION_CATEGORY or hasChildren then
    return "Spell.Profession." .. M.camel(name)
  end
  if name:find("Racial") then
    return "Spell.Racial"
  end
  if FLAT_CATEGORY[line.category] then
    return FLAT_CATEGORY[line.category]
  end
  return "Spell.Skill." .. M.camel(name)
end

M.isJunk = function(spell)
  return junk.isJunkSpell(spell)
end

-- spellId -> { [setName] = value }, every spell of the document filed.
M.assign = function(doc)
  local skillLines = doc.skillLines or { }
  local lineById, hasChildren = { }, { }
  for _, line in ipairs(skillLines) do
    lineById[line.id] = line
    if line.parent then
      hasChildren[line.parent] = true
    end
  end
  local lineClass = M.lineClasses(skillLines)
  local setOfLine = { }
  local function lineSetOf(id)
    if setOfLine[id] == nil then
      local line = lineById[id] or { id = id, name = "", category = 0 }
      if not lineById[id] and id ~= M.MOUNT_LINE and id ~= M.COMPANION_LINE then
        line.name = "Line" .. id
      end
      setOfLine[id] = M.lineSet(line, lineClass[id], hasChildren[id] == true) or false
    end
    return setOfLine[id] or nil
  end

  local level = { }
  for _, row in ipairs(doc.spellLevels or { }) do
    level[row.spellId] = row.learnLevel
  end
  local maskClasses = { }
  for _, row in ipairs(doc.spellClass or { }) do
    if M.CLASS_LINES[row.classFile] and not row.specId then
      local list = maskClasses[row.spellId] or { }
      list[#list + 1] = row.classFile
      maskClasses[row.spellId] = list
    end
  end

  local out = { }
  for _, spell in ipairs(doc.spells or { }) do
    local sets = { }
    out[spell.id] = sets
    local value = level[spell.id]
    if not (value and value > 0) then
      value = 1
    end
    if M.isJunk(spell) then
      sets[M.ALL] = 0
    else
      sets[M.ALL] = value
      local onClassLine, onMountLine, filed = false, false, false
      for _, id in ipairs(spell.skillLines or { }) do
        local name = lineSetOf(id)
        if name then
          filed = true
          sets[name] = value
        end
        local class = lineClass[id]
        if class then
          onClassLine, filed = true, true
          sets["Spell.Class." .. class] = value
        end
        if id == M.MOUNT_LINE then
          onMountLine = true
        end
      end
      if onMountLine and not onClassLine then
        local classes = maskClasses[spell.id]
        if classes and #classes == 1 then
          sets["Spell.Class." .. classes[1]] = value
        end
      end
      if not filed then
        sets[M.OTHER] = value
      end
    end
  end
  return out
end

M.forDocument = function(doc)
  local assigned = M.assign(doc)
  local names = { }
  for _, sets in pairs(assigned) do
    for name in pairs(sets) do
      names[name] = true
    end
  end
  local sets = { }
  for name in pairs(names) do
    sets[name] = {
      predicate = function(_ctx, spell)
        local mine = assigned[spell.id]
        return mine and mine[name] or nil
      end
    }
  end
  return {
    entities = function(d)
      return d.spells or { }
    end,
    scope = function(_spell)
      return true
    end,
    sets = sets,
    exclusions = { },
    overrides = { },
    gate = "zero",
    all = M.ALL
  }
end

return M
