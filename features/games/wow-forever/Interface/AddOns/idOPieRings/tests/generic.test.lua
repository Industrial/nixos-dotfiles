-- Generic rings (Travel, Mounts, Pet): the exact slices of each, in order (leaf-generic-rings), their
-- spells checked class-agnostically, the 12-slice cap, no {{mount:*}} token anywhere under rings/,
-- and a model of how OPie hides the nested MageTeleports slice from non-mages.
local T = idORTest
local here = debug.getinfo(1, "S").source:sub(2):match("(.*/)")
local verify = dofile(here .. "verify_spells.lua")

local CAP = 12

local SPEC = {
  { "Travel", "Travel", {
    { "item", 6948, "Hearthstone" }, { "spell", 556, "AstralRecall" },
    { "spell", 18960, "TeleportMoonglade" }, { "spell", 1297659, "TeleportDalaran" },
    { "ring", "idORMageTeleports", "MageTeleports" }, { "spell", 698, "RitualOfSummoning" } } },
  { "Mounts", "Mounts", {
    { "mount", 0, "RandomFavourite" }, { "spell", 13819, "SummonWarhorse" },
    { "spell", 23214, "SummonCharger" }, { "spell", 5784, "SummonFelsteed" },
    { "spell", 23161, "SummonDreadsteed" }, { "spell", 783, "TravelForm" },
    { "spell", 1066, "AquaticForm" }, { "spell", 2645, "GhostWolf" },
    { "spell", 5118, "AspectOfTheCheetah" }, { "spell", 13159, "AspectOfThePack" } } },
  { "Pet", "Pet", {
    { "petspell", "attack", "Attack" }, { "petspell", "follow", "Follow" },
    { "petspell", "stay", "Stay" }, { "petspell", "passive", "Passive" },
    { "petspell", "defend", "Defensive" }, { "petspell", "aggressive", "Aggressive" },
    { "petspell", "dismiss", "Dismiss" }, { "spell", 883, "CallPet" }, { "spell", 982, "RevivePet" },
    { "spell", 136, "MendPet" }, { "spell", 6991, "FeedPet" }, { "spell", 755, "HealthFunnel" } } },
}

-- OPie's petspell command tokens on CI_4E (Libs/ActionBook/Handlers.lua:1254-1264).
local PET_COMMANDS = { stay = true, follow = true, attack = true, defend = true, passive = true,
  dismiss = true, move = true, assist = true, aggressive = true }

-- A model of what OPie shows of ring `name` to a player of class `class` (OPie source, see
-- rings/Travel.lua): a ring is synced only when its limit is nil or the player's class
-- (CustomRings.lua:16-21, :276); a "ring" slice resolves only to a synced ring (OPieCore.lua:48-51,
-- ActionBook.lua:736-742); a slice with no action is left out (CustomRings.lua:294-319).
-- Returns the visible slice mnemonics, or nil when the ring itself is not synced.
local function visible(rings, name, class)
  local d = rings[name]
  if not (d and (d.limit == nil or d.limit == class)) then return nil end
  local out = {}
  for _, s in ipairs(d) do
    local action = true
    if s[1] == "ring" then action = visible(rings, s[2], class) ~= nil end
    if action then out[#out + 1] = s._u end
  end
  return out
end

-- Every .lua file under rings/, relative to the addon dir.
local function ringFiles()
  local out = {}
  for _, f in ipairs(T.tocFiles()) do
    if f:match("^rings/.*%.lua$") then out[#out + 1] = f end
  end
  local p = io.popen('find "' .. T.addon .. 'rings" -name "*.lua" -type f')
  if p then
    local seen = {}
    for _, f in ipairs(out) do seen[f] = true end
    for line in p:lines() do
      local rel = line:sub(#T.addon + 1):gsub("^/+", "")
      if not seen[rel] then out[#out + 1] = rel end
    end
    p:close()
  end
  return out
end

describe("generic rings", function()
  local env = T.load()
  local rings = env.OPie.rings

  for _, spec in ipairs(SPEC) do
    local key, name, want = spec[1], spec[2], spec[3]
    describe(key, function()
      local d = rings["idOR" .. key]

      it("is registered with its name, no limit, not internal, no hotkey", function()
        assert.truthy(d, "idOR" .. key .. " is not registered")
        assert.equal(name, d.name)
        assert.is_nil(d.limit)
        assert.is_nil(d.internal)
        assert.is_nil(d.hotkey)
        assert.is_nil(d.show)
      end)

      it("has exactly the planned slices, in order", function()
        local got = {}
        for i, s in ipairs(d) do got[i] = { s[1], s[2], s._u } end
        assert.same(want, got)
      end)

      it("has at most " .. CAP .. " slices", function()
        assert.truthy(#d <= CAP, key .. " has " .. #d)
      end)
    end)
  end

  it("passes assertClassSpells in its class-agnostic mode", function()
    local descs, n = {}, 0
    for _, spec in ipairs(SPEC) do
      descs[#descs + 1] = rings["idOR" .. spec[1]]
      for _, w in ipairs(spec[3]) do if w[1] == "spell" then n = n + 1 end end
    end
    assert.equal(n, verify.assertClassSpells(descs, { anyClass = true }))
  end)

  it("uses only OPie's CI_4E pet command tokens", function()
    for i, s in ipairs(rings.idORPet) do
      if s[1] == "petspell" then assert.is_true(PET_COMMANDS[s[2]], "Pet[" .. i .. "] " .. tostring(s[2])) end
    end
  end)

  it("nests MageTeleports, an internal ring limited to MAGE, as a jump slice", function()
    local nested = rings.idORMageTeleports
    assert.equal("MAGE", nested.limit)
    assert.is_true(nested.internal)
    assert.equal("jump", rings.idORTravel[5].rotationMode)
  end)

  describe("OPie visibility model", function()
    it("hides the Mage Teleports slice from a non-mage", function()
      for _, class in ipairs({ "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "WARLOCK", "DRUID" }) do
        assert.same({ "Hearthstone", "AstralRecall", "TeleportMoonglade", "TeleportDalaran", "RitualOfSummoning" },
          visible(rings, "idORTravel", class), class)
      end
    end)

    it("shows it to a mage", function()
      local v = visible(rings, "idORTravel", "MAGE")
      assert.equal(6, #v)
      assert.equal("MageTeleports", v[5])
    end)

    it("never syncs a limited ring for another class", function()
      assert.is_nil(visible(rings, "idORMageTeleports", "WARRIOR"))
      assert.is_table(visible(rings, "idORMageTeleports", "MAGE"))
    end)
  end)

  it("is loaded from the TOC with the other non-class rings, before the class rings", function()
    local files, pos = T.tocFiles(), {}
    for i, f in ipairs(files) do pos[f] = i end
    local firstClass = math.huge
    for i, f in ipairs(files) do
      if f:match("^rings/classes/") then firstClass = math.min(firstClass, i) end
    end
    for _, f in ipairs({ "rings/Travel.lua", "rings/Mounts.lua", "rings/Pet.lua" }) do
      assert.truthy(pos[f], f .. " is not in the TOC")
      assert.truthy(pos[f] > pos["rings/Consumables.lua"] and pos[f] < firstClass, f)
    end
  end)

  it("has no {{mount:*}} token in any file under rings/ (grep gate)", function()
    local files = ringFiles()
    assert.truthy(#files >= 3)
    local needle = "{{" .. "mount:"
    for _, rel in ipairs(files) do
      local fh = assert(io.open(T.addon .. rel, "r"), rel)
      local text = fh:read("*a")
      fh:close()
      assert.is_nil(text:find(needle, 1, true), rel .. " contains " .. needle)
    end
  end)
end)
