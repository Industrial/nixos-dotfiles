-- Writes the class-spell fixture idOPieRings' tests check curated spell IDs
-- against: every spell on a class skill line (and the mount line), with its
-- name, rank, class, skill line and base level.
--
--   lua class-spells.lua <dbc csv dir> <out.lua>
--
-- Reads SkillLineAbility.csv, SpellName.csv and SpellLevels.csv (and Spell.csv
-- for the rank, and manifest.txt for the build, when present) as fetch.sh
-- downloads them. The output is deterministic: ids sorted, one fixed format,
-- so a re-run on the same tables gives a byte-identical file.
--
-- Class: the class owning the skill line. Mount line 777 spells take the class
-- from SkillLineAbility.ClassMask when it names exactly one class (Summon
-- Warhorse -> PALADIN), else "MOUNT". A spell on several lines keeps a class
-- line over 777, and the lowest class line id among class lines. Spells with no
-- SpellName row (not in this build) are left out.
local dir, out = arg[1], arg[2]
assert(dir and out, "usage: lua class-spells.lua <dbc csv dir> <out.lua>")

local LINES = {
  WARRIOR = { 26, 256, 257 },
  PALADIN = { 594, 267, 184 },
  HUNTER = { 50, 163, 51, 261, 270, 208, 209, 210, 211, 212, 213, 214, 215, 216, 217, 218, 236, 251, 653, 654, 655, 656 },
  ROGUE = { 253, 38, 39, 40, 633 },
  PRIEST = { 56, 613, 78 },
  SHAMAN = { 375, 373, 374 },
  MAGE = { 237, 8, 6 },
  WARLOCK = { 355, 354, 593, 188, 189, 204, 205 },
  DRUID = { 574, 134, 573 },
}
local MOUNT_LINE = 777

-- ClassMask bit (1 << (classID - 1)) -> class token.
local MASK = {
  [1] = "WARRIOR", [2] = "PALADIN", [4] = "HUNTER", [8] = "ROGUE", [16] = "PRIEST",
  [32] = "DEATHKNIGHT", [64] = "SHAMAN", [128] = "MAGE", [256] = "WARLOCK",
  [512] = "MONK", [1024] = "DRUID", [2048] = "DEMONHUNTER", [4096] = "EVOKER",
}

local lineClass = { [MOUNT_LINE] = "MOUNT" }
for class, lines in pairs(LINES) do
  for _, line in ipairs(lines) do lineClass[line] = class end
end

-- RFC 4180: quoted fields may hold commas, doubled quotes and newlines.
local function parse(text)
  local rows, header, field, record, i, n = {}, nil, {}, {}, 1, #text
  local function endField() record[#record + 1] = table.concat(field); field = {} end
  local function endRecord()
    endField()
    if not (#record == 1 and record[1] == "") then
      if not header then
        header = record
      else
        local row = {}
        for k, name in ipairs(header) do row[name] = record[k] end
        rows[#rows + 1] = row
      end
    end
    record = {}
  end
  local quoted = false
  while i <= n do
    local c = text:sub(i, i)
    if quoted then
      if c == '"' then
        if text:sub(i + 1, i + 1) == '"' then field[#field + 1] = '"'; i = i + 1 else quoted = false end
      else
        field[#field + 1] = c
      end
    elseif c == '"' then quoted = true
    elseif c == "," then endField()
    elseif c == "\n" then endRecord()
    elseif c ~= "\r" then field[#field + 1] = c
    end
    i = i + 1
  end
  if #field > 0 or #record > 0 then endRecord() end
  return rows, header
end

local function slurp(path)
  local fh = io.open(path, "r")
  if not fh then return nil end
  local text = fh:read("*a")
  fh:close()
  return text
end

local function read(name, columns, optional)
  local text = slurp(dir .. "/" .. name .. ".csv")
  if not text then
    if optional then return nil end
    error("missing " .. dir .. "/" .. name .. ".csv")
  end
  local rows, header = parse(text)
  local have = {}
  for _, h in ipairs(header or {}) do have[h] = true end
  for _, c in ipairs(columns) do
    if not have[c] then error(name .. ".csv has no column " .. c) end
  end
  return rows
end

local function num(v) return tonumber(v) or 0 end

-- Which spell sits on which line, with which class.
local chosen = {} -- spellID -> { class=, line= }
local function better(new, old)
  if not old then return true end
  local newMount, oldMount = new.line == MOUNT_LINE, old.line == MOUNT_LINE
  if newMount ~= oldMount then return oldMount end
  return new.line < old.line
end
for _, row in ipairs(read("SkillLineAbility", { "SkillLine", "Spell", "ClassMask" })) do
  local line, spell = num(row.SkillLine), num(row.Spell)
  local class = lineClass[line]
  if class and spell > 0 then
    if line == MOUNT_LINE then
      class = MASK[num(row.ClassMask)] or "MOUNT"
    end
    local entry = { class = class, line = line }
    if better(entry, chosen[spell]) then chosen[spell] = entry end
  end
end

local names = {}
for _, row in ipairs(read("SpellName", { "ID", "Name_lang" })) do names[num(row.ID)] = row.Name_lang end

-- BaseLevel of the DifficultyID 0 row, else of the lowest difficulty.
local levels, levelDiff = {}, {}
for _, row in ipairs(read("SpellLevels", { "SpellID", "DifficultyID", "BaseLevel" })) do
  local spell, diff = num(row.SpellID), num(row.DifficultyID)
  if chosen[spell] and (levelDiff[spell] == nil or diff < levelDiff[spell]) then
    levels[spell], levelDiff[spell] = num(row.BaseLevel), diff
  end
end

local ranks = {}
local spellRows = read("Spell", { "ID", "NameSubtext_lang" }, true)
for _, row in ipairs(spellRows or {}) do
  local id = num(row.ID)
  if chosen[id] and row.NameSubtext_lang and row.NameSubtext_lang ~= "" then ranks[id] = row.NameSubtext_lang end
end

local build = "unknown"
local manifest = slurp(dir .. "/manifest.txt")
if manifest then build = manifest:match("^(%S+)") or build end

-- A SkillLineAbility row whose spell has no SpellName row points at a spell this
-- build does not ship (1038 Blessing of Salvation on Forever): leave it out.
local ids, dropped = {}, 0
for id in pairs(chosen) do
  if names[id] then ids[#ids + 1] = id else dropped = dropped + 1 end
end
table.sort(ids)

local function quote(s) return string.format("%q", s) end

local lines = {
  "-- GENERATED by tools/id-data/class-spells.lua from the client tables of build " .. build .. ".",
  "-- Do not edit: run bin/generate-id-data (or class-spells.lua) to refresh it.",
  "return {",
  "  build = " .. quote(build) .. ",",
  "  spells = {",
}
for _, id in ipairs(ids) do
  local e = chosen[id]
  local parts = { "name = " .. quote(names[id]) }
  if ranks[id] then parts[#parts + 1] = "rank = " .. quote(ranks[id]) end
  parts[#parts + 1] = "class = " .. quote(e.class)
  parts[#parts + 1] = "line = " .. e.line
  if levels[id] then parts[#parts + 1] = "level = " .. levels[id] end
  lines[#lines + 1] = "    [" .. id .. "] = { " .. table.concat(parts, ", ") .. " },"
end
lines[#lines + 1] = "  },"
lines[#lines + 1] = "}"

local fh = assert(io.open(out, "w"))
fh:write(table.concat(lines, "\n"), "\n")
fh:close()
io.stderr:write(string.format("class-spells: %d spells (%d without a SpellName row left out), build %s -> %s\n",
  #ids, dropped, build, out))
