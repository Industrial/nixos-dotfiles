-- /idor audit: for the current character, one chat line per idOR ring this character can see (the
-- same relevance rule as OPie CustomRings.lua RK_IsRelevantRingDescription: limit nil, the class
-- token, the faction or "Name-Realm"), then one line per spell slice whose spell is not known.
-- Nested ring slices whose target OPie has not registered for this character are named on the ring
-- line (OPie:GetRingInfo, public API in OPieCore.lua).
--
-- Read-only: it touches no secure frame and no saved data, so it is safe in combat, and every WoW
-- API is looked up and type-checked at call time. Chat output only (no SavedVariables).
local idOR = idOR
local TAG = "|cff33ff99idOR|r"

local function say(text)
  local f = DEFAULT_CHAT_FRAME
  if type(f) == "table" and type(f.AddMessage) == "function" then
    f:AddMessage(TAG .. " " .. text)
  else
    print(TAG .. " " .. text)
  end
end

-- A WoW API function by dotted path ("C_Spell.GetSpellName"), or nil.
local function api(path)
  local v = _G
  for part in path:gmatch("[^.]+") do
    if type(v) ~= "table" then return nil end
    v = v[part]
  end
  return type(v) == "function" and v or nil
end

local function call(fn, ...)
  if not fn then return nil end
  local ok, a, b, c = pcall(fn, ...)
  if ok then return a, b, c end
  return nil
end

-- The character as OPie sees it: class token, faction, "Name-Realm".
local function player()
  local _, class = call(api("UnitClass"), "player")
  local faction = call(api("UnitFactionGroup"), "player")
  local name, realm = call(api("UnitFullName"), "player")
  local plain = call(api("UnitNameUnmodified"), "player") or call(api("UnitName"), "player") or name
  if not realm or realm == "" then realm = call(api("GetRealmName")) end
  return {
    class = class, faction = faction,
    full = plain and realm and (plain .. "-" .. realm:gsub("%s", "")) or nil,
  }
end

local function relevant(ring, who)
  local l = ring.limit
  return l == nil or l == who.class or l == who.faction or l == who.full
end

-- The spell-known checks this client has, as { {name, fn}, ... }. A spell counts as known when any
-- of them says so (lowest-rank IDs: different APIs answer differently for ranks).
local KNOWN_APIS = { "C_SpellBook.IsSpellKnown", "IsPlayerSpell", "IsSpellKnown" }

local function knownChecks()
  local out = {}
  for _, path in ipairs(KNOWN_APIS) do
    local fn = api(path)
    if fn then out[#out + 1] = { path, fn } end
  end
  return out
end

local function isKnown(checks, id)
  for _, c in ipairs(checks) do
    if call(c[2], id) then return true end
  end
  return false
end

local function spellName(id)
  local n = call(api("C_Spell.GetSpellName"), id)
  if type(n) ~= "string" then n = call(api("GetSpellInfo"), id) end
  return type(n) == "string" and n or "?"
end

-- function(spellID) -> true when idLibSpellTable puts the spell in another class's Spell.Class.<X>
-- set and not in this class's. Generic rings (no limit) hold every class's spells; those are counted
-- but not listed, so the list is what this character could learn. nil without the library.
local CLASSES = { "DRUID", "HUNTER", "MAGE", "PALADIN", "PRIEST", "ROGUE", "SHAMAN", "WARLOCK", "WARRIOR" }

local function otherClassCheck(class)
  local LS = LibStub
  local lib = (type(LS) == "table" or type(LS) == "function") and call(LS, "idLibSpellTable-1.0", true)
  if type(lib) ~= "table" or type(lib.SpellInSet) ~= "function" or not class then return nil end
  local function inSet(id, c) return call(lib.SpellInSet, lib, id, "Spell.Class." .. c) ~= nil end
  return function(id)
    if inSet(id, class) then return false end
    for _, c in ipairs(CLASSES) do
      if c ~= class and inSet(id, c) then return true end
    end
    return false
  end
end

-- function(ringName) -> true/false, or nil when OPie has no public GetRingInfo.
local function ringCheck()
  local O = OPie
  if type(O) ~= "table" or type(O.GetRingInfo) ~= "function" then return nil end
  return function(name)
    local ok, info = pcall(O.GetRingInfo, O, name)
    return ok and info ~= nil
  end
end

-- Runs the audit and returns the number of unknown spell slices it listed (for tests).
function idOR.Audit()
  local who = player()
  local checks = knownChecks()
  local registeredInOPie = ringCheck()
  local otherClass = otherClassCheck(who.class)
  local apis = {}
  for i, c in ipairs(checks) do apis[i] = c[1] end
  say(string.format("audit %s %s %s; spell check: %s", tostring(who.full or "?"), tostring(who.class or "?"),
    tostring(who.faction or "?"), #apis > 0 and table.concat(apis, "/") or "none (skipped)"))
  if not registeredInOPie then say("OPie:GetRingInfo is missing; nested-ring check skipped") end

  local total, rings, all, byName = 0, 0, idOR.Rings(), {}
  for _, r in ipairs(all) do byName[idOR.RingName(r.key)] = r end
  for _, r in ipairs(all) do
    if relevant(r, who) then
      rings = rings + 1
      local unknown, missing, others = {}, {}, 0
      for _, s in ipairs(r.slices) do
        if s[1] == "spell" and #checks > 0 and not isKnown(checks, s[2]) then
          if r.limit == nil and otherClass and otherClass(s[2]) then
            others = others + 1
          else
            unknown[#unknown + 1] = s[2]
          end
        elseif s[1] == "ring" and registeredInOPie and not registeredInOPie(s[2]) then
          -- A nested ring limited to another class (Class embeds all nine; Travel nests
          -- MageTeleports) is expected to be absent; only a relevant one is a finding.
          local target = byName[s[2]]
          if not target or relevant(target, who) then missing[#missing + 1] = s[2] end
        end
      end
      total = total + #unknown
      local line = string.format("%s [%s]: %d slices, %d unknown spells", r.name, idOR.RingName(r.key), #r.slices,
        #unknown)
      if others > 0 then line = line .. string.format(" (+%d other-class)", others) end
      if #missing > 0 then line = line .. "; nested not in OPie: " .. table.concat(missing, ", ") end
      say(line)
      for _, id in ipairs(unknown) do say(string.format("  %d %s", id, spellName(id))) end
    end
  end
  say(string.format("%d rings, %d unknown spell slices", rings, total))
  return total
end

local HELP = {
  "/idor audit - per ring for this character: slices, unknown spells (id name), nested rings OPie lacks",
  "/idor - this help. Bind the rings in OPie (/opie); idOPieRings sets no hotkeys.",
}

function idOR.Slash(msg)
  local cmd = type(msg) == "string" and msg:match("^%s*(%S*)"):lower() or ""
  if cmd == "audit" then
    local ok, err = pcall(idOR.Audit)
    if not ok then say("audit failed: " .. tostring(err)) end
  else
    for _, l in ipairs(HELP) do say(l) end
  end
end

if type(SlashCmdList) == "table" then
  SLASH_IDOR1 = "/idor"
  SlashCmdList.IDOR = idOR.Slash
end
