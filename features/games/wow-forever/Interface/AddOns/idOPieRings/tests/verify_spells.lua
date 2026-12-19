-- Checks the spell slices of OPie ring descs against the real, generated
-- idLibSpellTable data (its SpellCatalog sets), loaded by the busted helper
-- (idORTest.spellTable()).
--
--   local verify = dofile(<this dir> .. "verify_spells.lua")
--   verify.assertClassSpells(ringDescs, opts)  -> number of spell slices checked
--
-- ringDescs: a list of ring descs ({ name=, limit=, [i]={…} }). A slice is a
-- spell when it is { "spell", id } or { id = <number> }; other slices are
-- skipped. assertClassSpells errors, naming the ring, slice index, spell id
-- and reason, when
--   * the id is not a spell of the build (not in Spell.All, or junk there:
--     value 0), or
--   * desc.limit is a class token and the spell is neither in
--     Spell.Class.<limit> nor in Spell.Mount (mounts suit every class).
-- opts.anyClass = true skips the class check (generic rings).
-- opts.lib overrides the library (tests); default idORTest.spellTable().
local CLASSES = {
  WARRIOR = true, PALADIN = true, HUNTER = true, ROGUE = true, PRIEST = true, SHAMAN = true,
  MAGE = true, WARLOCK = true, DRUID = true, DEATHKNIGHT = true, MONK = true,
  DEMONHUNTER = true, EVOKER = true,
}

local function spellOf(slice)
  if type(slice) ~= "table" then return nil end
  if slice[1] == "spell" and type(slice[2]) == "number" then return slice[2] end
  if slice[1] == nil and type(slice.id) == "number" then return slice.id end
  return nil
end

local M = {}

-- The idLibSpellTable-1.0 the checks read.
function M.lib()
  return assert(_G.idORTest, "verify_spells needs the busted helper (tests/helper.lua)").spellTable()
end

-- The class sets holding a spell ("DRUID", ...), sorted; for error messages.
local function classesOf(lib, id)
  local out = {}
  for _, set in ipairs(lib:SetsFor(id)) do
    local class = set:match("^Spell%.Class%.(%u+)$")
    if class then out[#out + 1] = class end
  end
  return #out > 0 and table.concat(out, "/") or "no class's"
end

function M.assertClassSpells(ringDescs, opts)
  opts = opts or {}
  local lib = opts.lib or M.lib()
  local checked = 0
  for r, desc in ipairs(ringDescs) do
    local ring = tostring(desc.name or ("#" .. r))
    local limit = type(desc.limit) == "string" and CLASSES[desc.limit] and desc.limit or nil
    for i, slice in ipairs(desc) do
      local id = spellOf(slice)
      if id then
        local all = lib:SpellInSet(id, "Spell.All")
        local reason
        if all == nil then
          reason = "not a spell of this build (not in Spell.All)"
        elseif all == 0 then
          reason = "a junk spell (Spell.All value 0: test, retired or placeholder)"
        elseif limit and not opts.anyClass and not lib:SpellInSet(id, "Spell.Class." .. limit)
            and not lib:SpellInSet(id, "Spell.Mount") then
          reason = string.format("is a %s spell, not in Spell.Class.%s or Spell.Mount; ring is limited to %s",
            classesOf(lib, id), limit, limit)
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
