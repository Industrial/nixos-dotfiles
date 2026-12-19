-- Junk: items the client still ships but no player can use. Either the client
-- flags them deprecated (ItemSparse Flags_0 & 0x10, the model's `deprecated`),
-- or the name marks a test, placeholder or retired item.
--
-- The name rule is the regex
--   ^Deprecated|^DEPRECATED|\bTEST\b|^Test |\(TEST\)|Testing|Test \(DELETE|
--   \[PH\]|\[DEP\]|\[DNT\]|UNUSED|^QA|Eric Test|Promotion Test|Runecarving Test
-- (case-sensitive), spelled as Lua patterns: Lua has no alternation, and \b
-- becomes a frontier (%f). "Monster Omelet", "Buzzard Wing" and "Elixir of the
-- Grizzly" must not match: hence case-sensitive TEST and whole-word only.
local M = { }

M.NAME_PATTERNS = {
  "^Deprecated",
  "^DEPRECATED",
  "%f[%w]TEST%f[%W]",
  "^Test ",
  "%(TEST%)",
  "Testing",
  "Test %(DELETE",
  "%[PH%]",
  "%[DEP%]",
  "%[DNT%]",
  "UNUSED",
  "^QA",
  "Eric Test",
  "Promotion Test",
  "Runecarving Test"
}

M.REASON = "junk: deprecated, test or placeholder item"

-- The pattern a name matches, or nil.
M.nameMatch = function(name)
  if type(name) ~= "string" then
    return nil
  end
  for _, pattern in ipairs(M.NAME_PATTERNS) do
    if name:find(pattern) then
      return pattern
    end
  end
  return nil
end

-- SPELLS go by the same name rule plus the markers only spell names carry:
-- "Word of Recall (OLD)", "Visual Effect (DNT)", "Fear (NYI)",
-- "New Magic Missile (Test)", "Wyatt Test". "(DND)" (do not display) is NOT junk: Evade
-- and the weapon-specialisation riders are real, hidden spells.
M.SPELL_NAME_PATTERNS = {
  "%(OLD%)",
  "%(Old%)",
  "%(DNT%)",
  "%(NYI%)",
  "%(Test%)",
  "%f[%w]Test%f[%W]"
}

M.SPELL_REASON = "junk: retired, test or placeholder spell"

-- The pattern a spell name matches (item rule first), or nil.
M.spellNameMatch = function(name)
  local hit = M.nameMatch(name)
  if hit or type(name) ~= "string" then
    return hit
  end
  for _, pattern in ipairs(M.SPELL_NAME_PATTERNS) do
    if name:find(pattern) then
      return pattern
    end
  end
  return nil
end

-- true when a spell is junk: it stays in Spell.All (value 0) and nowhere else.
M.isJunkSpell = function(spell)
  return spell ~= nil and M.spellNameMatch(spell.name) ~= nil
end

-- true when no set should ever hold the item.
M.isJunk = function(item)
  if item == nil then
    return false
  end
  if item.deprecated == true then
    return true
  end
  return M.nameMatch(item.name) ~= nil
end

return M
