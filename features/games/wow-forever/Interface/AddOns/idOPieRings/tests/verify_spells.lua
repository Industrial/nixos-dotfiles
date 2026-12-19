-- Checks the spell slices of OPie ring descs against the generated class-spell
-- fixture (tests/fixtures/spells.lua, written by tools/id-data/class-spells.lua).
--
--   local verify = dofile(<this dir> .. "verify_spells.lua")
--   verify.assertClassSpells(ringDescs, opts)
--
-- ringDescs: a list of ring descs ({ name=, limit=, [i]={…} }). A slice is a
-- spell when it is { "spell", id } or { id = <number> }. assertClassSpells
-- errors, naming the ring, slice index, spell id and reason, when a spell id is
-- not in the fixture, or when desc.limit is a class token and the spell belongs
-- to another class (MOUNT spells are accepted for every class).
-- opts.anyClass = true skips the class check (generic rings).
-- opts.fixture overrides the fixture table (tests).
local here = (debug.getinfo(1, "S").source:match("^@(.*[/\\])") or "./")

local CLASSES = {
  WARRIOR = true, PALADIN = true, HUNTER = true, ROGUE = true, PRIEST = true, SHAMAN = true,
  MAGE = true, WARLOCK = true, DRUID = true, DEATHKNIGHT = true, MONK = true,
  DEMONHUNTER = true, EVOKER = true,
}

local fixture
local function loadFixture()
  if not fixture then fixture = dofile(here .. "fixtures/spells.lua") end
  return fixture
end

local function spellOf(slice)
  if type(slice) ~= "table" then return nil end
  if slice[1] == "spell" and type(slice[2]) == "number" then return slice[2] end
  if slice[1] == nil and type(slice.id) == "number" then return slice.id end
  return nil
end

local M = {}

function M.fixture() return loadFixture() end

function M.assertClassSpells(ringDescs, opts)
  opts = opts or {}
  local spells = (opts.fixture or loadFixture()).spells
  local checked = 0
  for r, desc in ipairs(ringDescs) do
    local ring = tostring(desc.name or ("#" .. r))
    local limit = type(desc.limit) == "string" and CLASSES[desc.limit] and desc.limit or nil
    for i, slice in ipairs(desc) do
      local id = spellOf(slice)
      if id then
        local entry = spells[id]
        local reason
        if not entry then
          reason = "not on any class or mount skill line in the fixture"
        elseif limit and not opts.anyClass and entry.class ~= limit and entry.class ~= "MOUNT" then
          reason = string.format("%s is a %s spell, ring is limited to %s", entry.name, entry.class, limit)
        end
        if reason then
          error(string.format("ring %q slice %d spell %d: %s", ring, i, id, reason), 2)
        end
        checked = checked + 1
      end
    end
  end
  return checked
end

return M
