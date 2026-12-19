-- Theme.lua and the library's shape: TOC, LibStub registration, globals,
-- tokens, typography, surfaces, the accent edge and the idempotence marker.
local L = idLT
local Stub = L.Stub

local function readFile(path)
  local h = assert(io.open(path, "rb"))
  local s = h:read("*a")
  h:close()
  return s
end

local function near(a, b) return math.abs(a - b) < 1e-9 end

describe("idLibTheme: the addon", function()
  it("has the TOC the plan asks for", function()
    local meta = L.tocMeta()
    assert.are.equal("16001", meta["Interface"])
    assert.are.equal("Library", meta["X-Category"])
    assert.is_nil(meta["Dependencies"])
    assert.is_nil(meta["RequiredDeps"])
    local files = L.tocFiles()
    assert.are.equal("LibStub.lua", files[1], "LibStub is embedded and loads first")
    assert.are.equal("Theme.lua", files[2])
    for _, f in ipairs(files) do
      assert.is_truthy(io.open(L.addon .. f, "r"), "TOC names a missing file: " .. f)
    end
    for _, want in ipairs({ "themes/Obsidian.lua", "CombatSafe.lua", "widgets/Button.lua",
      "widgets/Checkbox.lua", "widgets/EditBox.lua", "widgets/Close.lua", "widgets/Tab.lua",
      "widgets/ScrollBar.lua" }) do
      local found = false
      for _, f in ipairs(files) do if f == want then found = true end end
      assert.is_true(found, "TOC misses " .. want)
    end
  end)

  it("registers idLibTheme-1.0 with LibStub, at minor 1", function()
    local s = L.load()
    local lib, minor = s.env.LibStub("idLibTheme-1.0")
    assert.is_table(lib)
    assert.are.equal(1, minor)
    assert.are.equal(lib, s.T)
  end)

  it("writes no global except LibStub's own", function()
    local s = L.load()
    assert.are.same({ "LibStub" }, s.writes)
  end)

  it("stands down without error when the same version is already loaded", function()
    local s = L.load()
    local T = s.T
    for _, file in ipairs(L.tocFiles()) do
      L.run(L.addon .. file, s.env, "idLibTheme", {})
    end
    assert.are.equal(T, s.env.LibStub("idLibTheme-1.0"))
    assert.are.same({ "LibStub" }, s.writes)
  end)

  it("never assigns through _G in its own files", function()
    for _, file in ipairs(L.tocFiles()) do
      if file ~= "LibStub.lua" then
        local src = readFile(L.addon .. file)
        assert.is_nil(src:match("_G%s*%[[^%]]+%]%s*=[^=]"), file .. " assigns _G[...]")
        assert.is_nil(src:match("_G%.[%w_]+%s*=[^=]"), file .. " assigns _G.x")
      end
    end
  end)

  it("is plain Lua, with no MoonScript artifacts", function()
    for _, file in ipairs(L.tocFiles()) do
      if file ~= "LibStub.lua" then
        local src = readFile(L.addon .. file)
        -- `local f` then `f = function`: how moonc compiles a local function.
        for name in src:gmatch("local ([%w_]+)\n") do
          assert.is_nil(src:match("\n%s*" .. name .. " = function"),
            file .. ": MoonScript-style `local " .. name .. "; " .. name .. " = function`")
        end
        assert.is_nil(src:match("_class_0"), file .. " carries a moonc class")
        assert.is_nil(src:match("_base_0"), file .. " carries a moonc class")
      end
    end
  end)
end)

describe("idLibTheme: tokens", function()
  local T
  before_each(function() T = L.load().T end)

  it("installs Obsidian on load", function()
    assert.are.equal("Obsidian", T.name())
    assert.are.equal(T.themes.obsidian, T.active())
  end)

  it("rgba answers four numbers for a token", function()
    local r, g, b, a = T.rgba("accent")
    assert.is_true(near(r, 111 / 255) and near(g, 179 / 255) and near(b, 201 / 255))
    assert.are.equal(1, a)
    local _, _, _, wa = T.rgba("accentWash")
    assert.are.equal(0.10, wa)
  end)

  it("rgba answers nothing at all for an unknown token", function()
    assert.are.equal(0, select("#", T.rgba("nope")))
  end)

  it("defaults the alpha of a three-value colour to 1", function()
    local _, _, _, a = T.rgba("tintUnusable")
    assert.are.equal(1, a)
  end)

  it("alpha overrides a token's alpha without touching the theme", function()
    local _, _, _, a = T.alpha("accent", 0.25)
    assert.are.equal(0.25, a)
    assert.are.equal(1, T.color("accent")[4])
  end)

  it("metric answers the theme's value, else the fallback, else nil", function()
    assert.are.equal(11, T.metric("padding"))
    assert.are.equal(2, T.metric("accentEdge"))
    assert.are.equal(5, T.metric("nope", 5))
    assert.is_nil(T.metric("nope"))
  end)

  it("elevation clamps rather than answering nil", function()
    assert.are.equal("surface", T.elevation(0).fill)
    assert.are.equal("surfaceRaised", T.elevation(2).fill)
    assert.are.equal("surfaceHigh", T.elevation(9).fill)
  end)
end)

describe("idLibTheme: typography", function()
  local T, world
  before_each(function()
    local s = L.load()
    T, world = s.T, s.world
  end)

  it("track interleaves U+2009 on short text only", function()
    assert.are.equal("A\226\128\137B\226\128\137C", T.track("ABC"))
    assert.are.equal("", T.track(""))
    local long = string.rep("x", 29)
    assert.are.equal(long, T.track(long))
    assert.are.equal(7, T.track(7))
  end)

  it("label uppercases and tracks per the role", function()
    assert.are.equal(T.track("SOCIAL"), T.label("panelTitle", "Social"))
    assert.are.equal("Social", T.label("body", "Social"))
    assert.are.equal("Social", T.label("nope", "Social"))
  end)

  it("role resolves file, size, colour and never-nil flags", function()
    local role = T.role("data")
    assert.are.equal("Interface\\AddOns\\idLibTheme\\Fonts\\JetBrainsMono-Regular.ttf", role.file)
    assert.are.equal(11, role.size)
    assert.are.equal(T.color("text"), role.color)
    assert.are.equal("", role.flags)
  end)

  it("applyFont puts the shipped face on a FontString", function()
    local fs = world.frame("Frame"):CreateFontString()
    assert.is_true(T.applyFont(fs, "heading"))
    local path, size, flags = fs:GetFont()
    assert.are.equal(T.role("heading").file, path)
    assert.are.equal(11, size)
    assert.are.equal("", flags)
  end)

  it("applyFont confirms a silent SetFont through GetFont", function()
    world.setFontAnswers = "nothing"
    local fs = world.frame("Frame"):CreateFontString()
    assert.is_true(T.applyFont(fs, "body"))
    assert.are.equal(T.role("body").file, (fs:GetFont()))
    assert.is_nil(fs:GetFontObject())
  end)

  it("a font that will not load never leaves text invisible", function()
    -- The client draws NOTHING for a FontString whose SetFont failed. The
    -- fallback must leave a font on it: Blizzard's object for the face.
    world.fontsLoad = false
    local logged = {}
    T.setLogger(function(m) logged[#logged + 1] = m end)
    for roleName, spec in pairs(T.active().typography) do
      local fs = world.frame("Frame"):CreateFontString()
      assert.is_true(T.applyFont(fs, roleName), roleName)
      assert.is_string((fs:GetFont()), roleName .. " has no font at all")
      local want = T.FALLBACK_FONTS[spec.font]
      assert.are.equal(want, fs:GetFontObject()._name, roleName)
    end
    assert.is_truthy(logged[1]:find("fell back", 1, true))
  end)

  it("a SetFont that throws falls back too", function()
    local fs = world.frame("Frame"):CreateFontString()
    rawset(fs, "SetFont", function() error("bad font") end)
    assert.is_true(T.applyFont(fs, "row"))
    assert.are.equal("GameFontHighlight", fs:GetFontObject()._name)
  end)

  it("applyFont refuses an unknown role and a non-font target", function()
    local fs = world.frame("Frame"):CreateFontString()
    assert.is_false(T.applyFont(fs, "nope"))
    assert.is_false(T.applyFont({}, "row"))
    assert.is_false(T.applyFont(nil, "row"))
  end)

  it("applyText sets face, colour and the role's casing", function()
    local fs = world.frame("Frame"):CreateFontString()
    assert.is_true(T.applyText(fs, "panelTitle", "Social"))
    assert.are.same({ T.rgba("accent") }, { fs:GetTextColor() })
    assert.are.equal(T.track("SOCIAL"), fs:GetText())
    assert.are.equal(T.role("panelTitle").file, (fs:GetFont()))
  end)

  it("applyText without text leaves the text alone", function()
    local fs = world.frame("Frame"):CreateFontString()
    fs:SetText("keep")
    T.applyText(fs, "body")
    assert.are.equal("keep", fs:GetText())
  end)

  it("setLogger(nil) silences, and a throwing sink never escapes", function()
    world.fontsLoad = false
    T.setLogger(function() error("sink broke") end)
    local fs = world.frame("Frame"):CreateFontString()
    assert.has_no.errors(function() T.applyFont(fs, "row") end)
    T.setLogger(nil)
    assert.has_no.errors(function() T.applyFont(fs, "row") end)
  end)
end)

describe("idLibTheme: surfaces", function()
  local function ours(T, frame) return T._parts(frame) end

  it("paints a backdrop frame: white fill, 1px white edge, border colour", function()
    local s = L.load()
    local T, world = s.T, s.world
    local f = world.withBackdrop(world.frame("Frame"))
    assert.is_true(T.applySurface(f, 1))
    local b = f._state.backdrop
    assert.are.equal("Interface\\Buttons\\WHITE8x8", b.bgFile)
    assert.are.equal("Interface\\Buttons\\WHITE8x8", b.edgeFile)
    assert.are.equal(1, b.edgeSize)
    assert.are.same(T.color("surface"), f._state.backdropColor)
    assert.are.same(T.color("border"), f._state.backdropBorderColor)
    assert.is_nil(ours(T, f).light, "level 1 is unlit")
  end)

  it("border = false really drops the edge", function()
    local s = L.load()
    local f = s.world.withBackdrop(s.world.frame("Frame"))
    s.T.applySurface(f, 2, { border = false })
    assert.is_nil(f._state.backdrop.edgeFile)
    assert.is_false(Stub.called(f, "SetBackdropBorderColor"))
  end)

  it("paints a frame with no backdrop as textures: fill, four border edges", function()
    local s = L.load()
    local T, world = s.T, s.world
    local f = world.frame("Frame")
    assert.is_true(T.applySurface(f, 1))
    local p = ours(T, f)
    assert.are.same(T.color("surface"), p.fill._state.color)
    assert.are.equal("BACKGROUND", p.fill._state.layer)
    assert.are.equal(-8, p.fill._state.sublevel)
    for _, side in ipairs({ "TOP", "BOTTOM", "LEFT", "RIGHT" }) do
      assert.are.same(T.color("border"), p.border[side]._state.color)
    end
  end)

  it("lights levels 2 and 3 from the top, with SetGradient and colour objects", function()
    local s = L.load({ world = { gradient = "modern" } })
    local T, world = s.T, s.world
    local f = world.frame("Frame")
    T.applySurface(f, 2)
    local light = ours(T, f).light
    local g = light._state.gradient
    assert.are.equal("VERTICAL", g[1])
    assert.are.equal(0, g[2].a, "bottom fades to nothing")
    assert.are.equal(0.06, g[3].a, "top is the 6% light")
  end)

  it("falls back to SetGradientAlpha with eight numbers", function()
    local s = L.load({ world = { gradient = "alpha" } })
    local f = s.world.frame("Frame")
    s.T.applySurface(f, 3)
    local g = s.T._parts(f).light._state.gradient
    assert.are.equal("VERTICAL", g[1])
    assert.are.equal(9, #g)
    assert.are.equal(0, g[5])
    assert.are.equal(0.06, g[9])
  end)

  it("falls back to a flat top colour when neither gradient API exists", function()
    local s = L.load({ world = { gradient = "none" } })
    local f = s.world.frame("Frame")
    assert.is_true(s.T.applySurface(f, 2))
    local light = s.T._parts(f).light
    assert.is_nil(light._state.gradient)
    assert.are.same({ 1, 1, 1, 0.06 }, light._state.color)
  end)

  it("repaints rather than stacking on a second call", function()
    local s = L.load()
    local f = s.world.frame("Frame")
    s.T.applySurface(f, 2)
    local n = #f._regions
    s.T.applySurface(f, 3)
    s.T.applySurface(f, 1)
    assert.are.equal(n, #f._regions)
    assert.is_false(s.T._parts(f).light._state.shown, "going unlit hides the light")
  end)

  it("never moves, sizes or reparents the frame it paints", function()
    local s = L.load()
    local f = s.world.frame("Frame")
    s.T.applySurface(f, 2)
    s.T.applyAccentEdge(f, "TOP")
    for _, name in ipairs({ "SetPoint", "SetAllPoints", "ClearAllPoints", "SetSize", "SetWidth",
      "SetHeight", "SetParent", "Show", "Hide", "SetShown" }) do
      assert.is_false(Stub.called(f, name), "frame got " .. name)
    end
  end)

  it("answers false for nothing to paint", function()
    local s = L.load()
    assert.is_false(s.T.applySurface(nil, 1))
    assert.is_false(s.T.applySurface({}, 1))
  end)
end)

describe("idLibTheme: the accent edge", function()
  it("is one 2px accentEdge strip, moved rather than duplicated", function()
    local s = L.load()
    local T, f = s.T, s.world.frame("Frame")
    local tex = T.applyAccentEdge(f, "TOP")
    assert.are.equal(2, tex._state.height)
    assert.are.same(T.color("accentEdge"), tex._state.color)
    local n = #f._regions
    assert.are.equal(tex, T.applyAccentEdge(f, "LEFT"))
    assert.are.equal(n, #f._regions)
    assert.are.equal(2, tex._state.width)
    local pts = Stub.calls(tex, "SetPoint")
    assert.are.equal("TOPLEFT", pts[#pts - 1][2])
    assert.are.equal("BOTTOMLEFT", pts[#pts][2])
  end)

  it("handles every side", function()
    local s = L.load()
    for _, side in ipairs({ "TOP", "BOTTOM", "LEFT", "RIGHT" }) do
      local tex = s.T.applyAccentEdge(s.world.frame("Frame"), side)
      assert.is_table(tex, side)
    end
  end)
end)

describe("idLibTheme: skinned", function()
  it("is true the first time for (frame, key), false after", function()
    local s = L.load()
    local T, f, g = s.T, s.world.frame("Frame"), s.world.frame("Frame")
    assert.is_true(T.skinned(f, "panel"))
    assert.is_false(T.skinned(f, "panel"))
    assert.is_true(T.skinned(f, "other"))
    assert.is_true(T.skinned(g, "panel"))
    assert.is_false(T.skinned(nil, "panel"))
  end)

  it("holds its frames weakly", function()
    local s = L.load()
    local T = s.T
    local weak = setmetatable({}, { __mode = "k" })
    do
      local f = {}
      T.skinned(f, "panel")
      T._parts(f).x = true
      weak[f] = true
    end
    s.world.created = {}
    collectgarbage("collect")
    collectgarbage("collect")
    assert.is_nil(next(weak), "the frame should have been collected")
  end)
end)
