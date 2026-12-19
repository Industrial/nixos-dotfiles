-- The flat widget helpers, on stub widgets.
local L = idLT
local Stub = L.Stub

local WHITE = "Interface\\Buttons\\WHITE8x8"

-- What a skinner must never do to a FRAME (S4): only its texture regions
-- and our own decoration may change.
local FRAME_WRITES = { "SetPoint", "SetAllPoints", "ClearAllPoints", "SetSize", "SetWidth",
  "SetHeight", "SetParent", "Show", "Hide", "SetShown", "SetScript", "SetAlpha" }

local function assertUntouched(frame)
  for _, name in ipairs(FRAME_WRITES) do
    assert.is_false(Stub.called(frame, name), frame._kind .. " got " .. name)
  end
end

local function names(obj)
  local seen, out = {}, {}
  for _, c in ipairs(obj._calls) do
    if not seen[c[1]] then
      seen[c[1]] = true
      out[#out + 1] = c[1]
    end
  end
  table.sort(out)
  return out
end

describe("widgets.button", function()
  local T, world
  before_each(function()
    local s = L.load()
    T, world = s.T, s.world
  end)

  it("re-textures through the base Button slots only", function()
    local btn = world.frame("Button")
    btn:SetNormalTexture("Interface\\Buttons\\UI-Panel-Button-Up")
    btn:SetText("Okay")
    btn._calls = {}
    assert.is_true(T.widgets.button(btn))
    for _, name in ipairs(names(btn)) do
      assert.is_truthy(name:match("^[SG]et%a+Texture$") or name == "GetFontString",
        "button got " .. name)
    end
    assertUntouched(btn)
  end)

  it("paints each state flat, from the theme", function()
    local btn = world.frame("Button")
    T.widgets.button(btn)
    local slots = {
      Normal = "surfaceHigh", Pushed = "pressed", Highlight = "hoverStrong", Disabled = "surface",
    }
    for slot, token in pairs(slots) do
      local tex = btn["Get" .. slot .. "Texture"](btn)
      assert.are.equal(WHITE, tex._state.file, slot)
      assert.are.same({ T.rgba(token) }, tex._state.vertex, slot)
    end
    assert.are.equal("ADD", btn:GetHighlightTexture()._state.blend)
  end)

  it("puts the heading face on the label", function()
    local btn = world.frame("Button")
    btn:SetText("Okay")
    T.widgets.button(btn)
    assert.are.equal(T.role("heading").file, (btn:GetFontString():GetFont()))
  end)

  it("is idempotent", function()
    local btn = world.frame("Button")
    T.widgets.button(btn)
    btn._calls = {}
    assert.is_false(T.widgets.button(btn))
    assert.are.same({}, btn._calls)
  end)

  it("is a no-op on a button-less object", function()
    assert.is_false(T.widgets.button(nil))
    assert.has_no.errors(function() T.widgets.button({}) end)
  end)
end)

describe("widgets.checkbox", function()
  it("flattens the checked slot to the accent, on top of the button look", function()
    local s = L.load()
    local T, cb = s.T, s.world.frame("CheckButton")
    assert.is_true(T.widgets.checkbox(cb))
    assert.are.same({ T.rgba("accent") }, cb:GetCheckedTexture()._state.vertex)
    assert.are.same({ T.rgba("surfaceHigh") }, cb:GetNormalTexture()._state.vertex)
    assert.are.same({ T.rgba("textDim") }, cb:GetDisabledCheckedTexture()._state.vertex)
    assertUntouched(cb)
    cb._calls = {}
    assert.is_false(T.widgets.checkbox(cb))
    assert.are.same({}, cb._calls)
  end)
end)

describe("widgets.editbox", function()
  local T, world
  before_each(function()
    local s = L.load()
    T, world = s.T, s.world
  end)

  it("hides Left/Middle/Right when they exist and adds a flat backing", function()
    local eb = world.frame("EditBox")
    local left, mid, right = world.texture(eb), world.texture(eb), world.texture(eb)
    rawset(eb, "Left", left)
    rawset(eb, "Middle", mid)
    rawset(eb, "Right", right)
    assert.is_true(T.widgets.editbox(eb))
    for _, r in ipairs({ left, mid, right }) do
      assert.is_true(Stub.called(r, "Hide"))
    end
    local flat = T._parts(eb).editFill
    assert.are.same({ T.rgba("surfaceHigh") }, flat._state.color)
    assert.are.equal("BACKGROUND", flat._state.layer)
    assert.are.equal(T.role("body").file, (eb:GetFont()))
    assertUntouched(eb)
  end)

  it("is a silent no-op for regions that are missing or not regions", function()
    local eb = world.frame("EditBox")
    rawset(eb, "Middle", "not a region")
    rawset(eb, "Right", { Hide = 5 })
    assert.has_no.errors(function() T.widgets.editbox(eb) end)
    assert.is_table(T._parts(eb).editFill)
  end)

  it("is idempotent", function()
    local eb = world.frame("EditBox")
    T.widgets.editbox(eb)
    local n = #eb._regions
    eb._calls = {}
    assert.is_false(T.widgets.editbox(eb))
    assert.are.equal(n, #eb._regions)
    assert.are.same({}, eb._calls)
  end)

  it("never sets the box's scripts", function()
    local eb = world.frame("EditBox")
    T.widgets.editbox(eb)
    assert.is_false(Stub.called(eb, "SetScript"))
  end)
end)

describe("widgets.tab", function()
  local T, world
  before_each(function()
    local s = L.load()
    T, world = s.T, s.world
  end)

  local function tab()
    local t = world.frame("Button")
    t:SetText("Skills")
    t._calls = {}
    return t
  end

  it("shows the selected state: accent wash, 2px accent bar, accent label", function()
    local t = tab()
    assert.is_true(T.widgets.tab(t, true))
    local p = T._parts(t)
    assert.is_true(p.tabWash._state.shown)
    assert.are.same({ T.rgba("accentWash") }, p.tabWash._state.color)
    assert.is_true(p.tabBar._state.shown)
    assert.are.same({ T.rgba("accent") }, p.tabBar._state.color)
    assert.are.equal(2, p.tabBar._state.height)
    assert.are.equal("BOTTOMLEFT", Stub.calls(p.tabBar, "SetPoint")[1][2])
    assert.are.same({ T.rgba("accent") }, { t:GetFontString():GetTextColor() })
    assert.are.equal(0, t:GetHighlightTexture()._state.alpha, "no hover on the selected tab")
  end)

  it("shows the idle state: no wash, no bar, plain label, hover on", function()
    local t = tab()
    T.widgets.tab(t, false)
    local p = T._parts(t)
    assert.is_false(p.tabWash._state.shown)
    assert.is_false(p.tabBar._state.shown)
    assert.are.same({ T.rgba("text") }, { t:GetFontString():GetTextColor() })
    assert.are.equal(1, t:GetHighlightTexture()._state.alpha)
    assert.is_table(T._parts(t).light, "an idle tab is lit chrome")
  end)

  it("re-applies state on every call (true, false, true) but flattens once", function()
    -- idSkin post-hooks PanelTemplates_UpdateTabs and calls tab() on every
    -- update, so the state must follow each call, including back to idle.
    local t = tab()
    T.widgets.tab(t, true)
    local n = #t._regions
    local slotSets = #Stub.calls(t, "SetHighlightTexture")
    local p = T._parts(t)

    T.widgets.tab(t, false)
    assert.is_false(p.tabWash._state.shown)
    assert.is_false(p.tabBar._state.shown)
    assert.are.same({ T.rgba("text") }, { t:GetFontString():GetTextColor() })
    assert.are.equal(1, t:GetHighlightTexture()._state.alpha)

    T.widgets.tab(t, true)
    assert.is_true(p.tabWash._state.shown)
    assert.is_true(p.tabBar._state.shown)
    assert.are.same({ T.rgba("accent") }, { t:GetFontString():GetTextColor() })
    assert.are.equal(0, t:GetHighlightTexture()._state.alpha)

    assert.are.equal(n, #t._regions, "no textures added after the first call")
    assert.are.equal(slotSets, #Stub.calls(t, "SetHighlightTexture"), "slots flattened once")
  end)

  it("puts the bar on the top edge when asked", function()
    local t = tab()
    T.widgets.tab(t, true, { edge = "TOP" })
    assert.are.equal("TOPLEFT", Stub.calls(T._parts(t).tabBar, "SetPoint")[1][2])
  end)

  it("finds a .Text label when the button has no font string", function()
    local t = world.frame("Button")
    local fs = t:CreateFontString()
    rawset(t, "Text", fs)
    T.widgets.tab(t, true)
    assert.are.same({ T.rgba("accent") }, { fs:GetTextColor() })
  end)

  it("never moves or resizes the tab", function()
    local t = tab()
    T.widgets.tab(t, true)
    T.widgets.tab(t, false)
    assertUntouched(t)
  end)
end)

describe("widgets.close", function()
  it("keeps the button and draws a flat X of two rotated lines", function()
    local s = L.load()
    local T, world = s.T, s.world
    local btn = world.frame("Button")
    btn:SetNormalTexture("Interface\\Buttons\\UI-Panel-MinimizeButton-Up")
    btn._calls = {}
    assert.is_true(T.widgets.close(btn))
    local normal = btn:GetNormalTexture()
    assert.are.equal(WHITE, normal._state.file)
    assert.are.equal(0, normal._state.vertex[4], "stock art is gone")
    assert.are.equal("ADD", btn:GetHighlightTexture()._state.blend)
    local p = T._parts(btn)
    assert.is_true(math.abs(p.closeA._state.rotation - math.pi / 4) < 1e-9)
    assert.is_true(math.abs(p.closeB._state.rotation + math.pi / 4) < 1e-9)
    assert.are.same({ T.rgba("textDim") }, p.closeA._state.color)
    assertUntouched(btn)
    local n = #btn._regions
    assert.is_false(T.widgets.close(btn))
    assert.are.equal(n, #btn._regions)
  end)
end)

describe("widgets.scrollbar", function()
  local T, world
  before_each(function()
    local s = L.load()
    T, world = s.T, s.world
  end)

  it("flattens a classic Slider bar: track art hidden, thumb flat, arrows tinted", function()
    local bar = world.frame("Slider")
    local track = world.texture(bar, "Interface\\Buttons\\UI-ScrollBar-Track")
    bar:SetThumbTexture("Interface\\Buttons\\UI-ScrollBar-Knob")
    local up, down = world.frame("Button", bar), world.frame("Button", bar)
    up:SetNormalTexture("Interface\\Buttons\\UI-ScrollBar-ScrollUpButton-Up")
    down:SetNormalTexture("Interface\\Buttons\\UI-ScrollBar-ScrollDownButton-Up")
    down:SetHighlightTexture("Interface\\Buttons\\UI-ScrollBar-ScrollDownButton-Highlight")
    assert.is_true(T.widgets.scrollbar(bar))

    assert.is_true(Stub.called(track, "Hide"))
    local thumb = bar:GetThumbTexture()
    assert.is_false(Stub.called(thumb, "Hide"))
    assert.are.equal(WHITE, thumb._state.file)
    assert.are.same({ T.alpha("textDim", 0.5) }, thumb._state.vertex)
    assert.are.same({ T.rgba("well") }, T._parts(bar).scrollWell._state.color)
    for _, b in ipairs({ up, down }) do
      local n = b:GetNormalTexture()
      assert.is_true(n._state.desaturated)
      assert.are.same({ T.rgba("textDim") }, n._state.vertex)
      assert.is_true(n._state.file:find("ScrollBar", 1, true) ~= nil, "the arrow glyph stays")
      assertUntouched(b)
    end
    assert.are.same({ T.rgba("hoverStrong") }, down:GetHighlightTexture()._state.vertex)
    assertUntouched(bar)
  end)

  it("flattens a modern ScrollBar through guarded Track and Thumb", function()
    local bar = world.frame("Frame")
    local trackFrame = world.frame("Frame", bar)
    local thumb = world.frame("Button", trackFrame)
    local thumbArt = world.texture(thumb, "atlas-thumb")
    local trackArt = world.texture(trackFrame, "atlas-track")
    local back = world.frame("Button", bar)
    back:SetNormalTexture("atlas-back")
    rawset(bar, "Track", trackFrame)
    rawset(trackFrame, "Thumb", thumb)
    assert.is_true(T.widgets.scrollbar(bar))
    assert.is_true(Stub.called(trackArt, "Hide"))
    assert.is_true(Stub.called(thumbArt, "Hide"))
    assert.are.same({ T.alpha("textDim", 0.5) }, T._parts(thumb).scrollThumb._state.color)
    assert.is_true(back:GetNormalTexture()._state.desaturated)
    for _, f in ipairs({ bar, trackFrame, thumb, back }) do assertUntouched(f) end
  end)

  it("tolerates every piece missing", function()
    local bar = world.frame("Frame")
    rawset(bar, "Track", "nonsense")
    assert.has_no.errors(function() T.widgets.scrollbar(bar) end)
    assert.has_no.errors(function() T.widgets.scrollbar(world.frame("Slider")) end)
  end)

  it("is idempotent", function()
    local bar = world.frame("Slider")
    bar:SetThumbTexture("knob")
    T.widgets.scrollbar(bar)
    local n = #bar._regions
    assert.is_false(T.widgets.scrollbar(bar))
    assert.are.equal(n, #bar._regions)
  end)
end)
