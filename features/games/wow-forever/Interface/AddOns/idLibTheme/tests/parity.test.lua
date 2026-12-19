-- Parity with idAutomation: its compiled Obsidian theme and ours must agree on
-- every colour, metric, elevation and typography role, and on every font
-- once the directory is rewritten. idAutomation is a separate repo that keeps
-- its own copy until it adopts this library; this spec is what catches drift
-- in the meantime. Also guards the shipped fonts, which nothing else reads.
local L = idLT

local OUR_DIR = "Interface\\AddOns\\idLibTheme\\Fonts\\"
local THEIR_DIR = "Interface\\AddOns\\idAutomation\\Fonts\\"

-- idAutomation's Obsidian.lua, run in a stub _G of its own. It reads no
-- globals and publishes itself as _G.idAddon_ThemeObsidian (and returns it);
-- the stub catches that write so nothing leaks into busted's globals.
local function theirs()
  local path = L.idAutomationDir() .. "src/domain/themes/Obsidian.lua"
  local h = io.open(path, "r")
  assert(h, "idAutomation's compiled theme is missing: " .. path
    .. " (run tests/run.sh, or set IDAUTOMATION_DIR)")
  h:close()
  local env = setmetatable({}, { __index = _G })
  env._G = env
  local returned = L.run(path, env)
  local published = rawget(env, "idAddon_ThemeObsidian")
  assert.are.equal(returned, published)
  return returned
end

local function keys(t)
  local out = {}
  for k in pairs(t) do out[#out + 1] = k end
  table.sort(out)
  return out
end

describe("parity with idAutomation's Obsidian", function()
  local ours, their
  before_each(function()
    ours = L.load().T.themes.obsidian
    their = theirs()
  end)

  it("names the same theme", function()
    assert.are.equal(their.name, ours.name)
    assert.are.equal(their.id, ours.id)
  end)

  it("has exactly the same colours", function()
    assert.are.same(keys(their.colors), keys(ours.colors))
    for name, c in pairs(their.colors) do
      assert.are.same(c, ours.colors[name], "colour " .. name)
    end
  end)

  it("has exactly the same metrics", function()
    assert.are.same(their.metrics, ours.metrics)
  end)

  it("has the same elevations and light", function()
    assert.are.same(their.elevations, ours.elevations)
    assert.are.equal(their.litFalloff, ours.litFalloff)
  end)

  it("has the same typography roles", function()
    assert.are.same(their.typography, ours.typography)
  end)

  it("ships the same fonts, under idLibTheme's directory", function()
    assert.are.same(keys(their.fonts), keys(ours.fonts))
    for face, path in pairs(their.fonts) do
      assert.are.equal(THEIR_DIR, path:sub(1, #THEIR_DIR), face)
      assert.are.equal(OUR_DIR .. path:sub(#THEIR_DIR + 1), ours.fonts[face], face)
    end
  end)

  it("uses the same textures", function()
    assert.are.same(their.textures, ours.textures)
  end)
end)

describe("shipped fonts", function()
  local function bytes(path)
    local h = io.open(path, "rb")
    if not h then return nil end
    local s = h:read("*a")
    h:close()
    return s
  end

  local function onDisk(gamePath)
    return L.addon .. "Fonts/" .. gamePath:match("([^\\]+)$")
  end

  it("every font the theme names is present, TrueType, and identical to idAutomation's", function()
    local T = L.load().T
    for face, gamePath in pairs(T.themes.obsidian.fonts) do
      local mine = bytes(onDisk(gamePath))
      assert.is_truthy(mine and #mine > 0, face .. " is missing")
      -- 0x00010000 is the TrueType version tag; 'true' the older Apple one.
      -- 'OTTO' (CFF) does not render in WoW, so it is not accepted.
      local magic = mine:sub(1, 4)
      assert.is_true(magic == "\0\1\0\0" or magic == "true", face .. " is not a TrueType")
      local name = gamePath:match("([^\\]+)$")
      local original = bytes(L.idAutomationDir() .. "Fonts/" .. name)
      assert.is_truthy(original, "idAutomation's " .. name .. " is missing")
      assert.is_true(mine == original, name .. " differs from idAutomation's")
    end
  end)

  it("both OFL licences travel with the fonts, byte-identical", function()
    for _, name in ipairs({ "LICENSE-Archivo-OFL.txt", "LICENSE-JetBrainsMono-OFL.txt" }) do
      local mine = bytes(L.addon .. "Fonts/" .. name)
      assert.is_truthy(mine and #mine > 1000, "missing or truncated licence: " .. name)
      assert.is_true(mine == bytes(L.idAutomationDir() .. "Fonts/" .. name), name .. " differs")
    end
  end)
end)
