-- Obsidian: the theme, as data.
--
-- A plain-Lua port of idAutomation's `src/domain/themes/Obsidian.moon`; the
-- values must stay identical (tests/parity.test.lua checks every one). Pure
-- configuration: no frames, no logic, no reads of the client, just the values
-- Theme.lua resolves. Swapping the whole look is swapping this file.
--
-- The thesis, so the numbers below have something to answer to: dark, but
-- with a real elevation model, a consistent light source, and an accent that
-- is not the game's own gold. Three rules the values encode:
--
--   1. Three surfaces, not one. Content sits lowest, chrome above it, raised
--      things above that. A panel body and its title bar are different
--      values, so the hierarchy is in the surfaces rather than in the rules.
--
--   2. Light comes from above, always. Every chrome surface carries a 6%
--      white gradient from its top edge. One direction, no exceptions: a
--      second light source is what makes a flat UI look accidental.
--
--   3. The accent marks state and nothing else. Steel cyan on selection, on a
--      live value, and on the one 2px edge strip that says a surface is ours.
--      It is not on idle chrome, dividers or unselected rows.
--
-- Colours are { r, g, b, a } in 0-1, computed from the hex in the design
-- rather than transcribed: the hex is in the comment on each line so the two
-- can be checked against each other.

local T, minor = LibStub("idLibTheme-1.0", true)
if not T or minor ~= 1 then return end -- Theme.lua stood down for a newer copy

-- A colour from a 0-255 triple, which is how the design was specified.
-- Division here rather than hand-rounded decimals, because hand-rounding is
-- where a palette drifts from its spec.
local function rgb(r, g, b, a)
  return { r / 255, g / 255, b / 255, a or 1 }
end

-- White at an alpha. Every highlight, hover and gradient in the theme is
-- white-over-surface rather than a separately chosen grey, so a surface can
-- change value without every state on it needing a new colour.
local function white(a)
  return { 1, 1, 1, a }
end

local FONT_DIR = "Interface\\AddOns\\idLibTheme\\Fonts\\"

local Obsidian = {
  name = "Obsidian",
  id = "obsidian",

  colors = {
    -- The three surfaces. Content is LOWEST: a panel body is the darkest
    -- thing on screen, and everything structural sits above it.
    surface = rgb(14, 16, 19),          -- #0E1013  content
    surfaceRaised = rgb(21, 24, 29),    -- #15181D  chrome: bars, heads, rails
    surfaceHigh = rgb(28, 32, 38),      -- #1C2026  raised: open part, buttons
    well = rgb(10, 12, 15),             -- #0A0C0F  recessed: bar tracks, inputs

    -- Rules, in two weights of meaning rather than two weights of line.
    border = rgb(42, 47, 55),           -- #2A2F37  structural: panel and window edges
    divider = rgb(33, 38, 45),          -- #21262D  subdivision: between parts, rows

    -- Type.
    text = rgb(220, 225, 232),          -- #DCE1E8  primary
    textDim = rgb(125, 134, 148),       -- #7D8694  secondary, offline, disabled
    textOnAccent = rgb(7, 19, 26),      -- #07131A  on an accent fill

    -- The accent. One hue, three alphas, and that is the whole state language.
    accent = rgb(111, 179, 201),        -- #6FB3C9
    accentBright = rgb(143, 206, 226),  -- #8FCEE2  text on an accent wash
    accentWash = rgb(111, 179, 201, 0.10),
    accentEdge = rgb(111, 179, 201, 0.85),

    -- States, as white over whatever surface they land on.
    hover = white(0.04),
    hoverStrong = white(0.06),
    topLight = white(0.06),             -- the gradient highlight, one direction
    pressed = rgb(21, 36, 43),          -- #15242B  accent-tinted dark, not flat accent

    -- Semantic, for data rather than chrome.
    good = rgb(79, 180, 119),           -- #4FB477
    warn = rgb(224, 166, 60),           -- #E0A63C
    bad = rgb(212, 99, 95),             -- #D4635F

    -- Item and model tints, carried over because they answer to the game's
    -- own conventions rather than to this theme.
    tintUnusable = { 1, 0.3, 0.3 },
    tintLocked = rgb(89, 96, 107),      -- #59606B  dimmer than textDim
    dim = rgb(0, 0, 0, 0.72),           -- the search-miss scrim
    modelDark = rgb(10, 12, 15),
    modelMid = rgb(44, 50, 59),
    modelLight = rgb(128, 138, 152),
    mapLine = rgb(125, 134, 148, 0.45),
  },

  -- Elevation. A level is a surface value plus whether it is lit.
  elevations = {
    -- 1: content. Unlit, because a page is not a surface facing a light.
    { fill = "surface", lit = false },
    -- 2: chrome. Lit, which is what separates a title bar from its body
    -- without needing a heavier rule between them.
    { fill = "surfaceRaised", lit = true },
    -- 3: raised. Lit, for an open part header or a button face.
    { fill = "surfaceHigh", lit = true },
  },
  -- Top-lighting strength, as a fraction of topLight's alpha at the top edge
  -- falling to zero at the bottom.
  litFalloff = 1.0,

  -- Metrics. Every hardcoded pixel comes from here.
  metrics = {
    -- Rules. Both 1px: the hierarchy is carried by surface value and by
    -- colour, NOT by line weight.
    ruleStructural = 1,
    ruleSubdivision = 1,

    -- The accent's two physical forms.
    accentBar = 2,        -- the selected-row / active-button bar
    accentEdge = 2,       -- the "this surface is ours" strip

    -- Density. Loose on purpose: this theme bets on comfort over information
    -- density, so a roster is readable at a glance rather than packed.
    padding = 11,
    paddingTight = 7,
    -- One step of a tree: a list row indented under the header it belongs to.
    treeIndent = 12,
    rowHeight = 21,
    rowHeaderHeight = 18,
    partHeight = 24,
    panelTitleHeight = 30,
    toolbarHeight = 26,
    barHeight = 28,
    controlSize = 16,
    iconButton = 28,
    railWidth = 36,
    panelWidth = 320,
    panelMinBody = 120,
    fadeSeconds = 0.15,
  },

  -- Typography. Two faces, two weights each. SetFont has no weight argument,
  -- so every weight is a separate shipped file, which is why this is 400/600
  -- rather than 400/500/600/700: two weights carry the hierarchy, and four
  -- would be two more files for a distinction nobody reads at 11px.
  fonts = {
    sans = FONT_DIR .. "Archivo-Regular.ttf",
    sansStrong = FONT_DIR .. "Archivo-SemiBold.ttf",
    mono = FONT_DIR .. "JetBrainsMono-Regular.ttf",
    monoStrong = FONT_DIR .. "JetBrainsMono-Bold.ttf",
  },

  -- Named roles, so a caller asks for "the row font" rather than picking a
  -- face and a size. `track` inserts thin spaces between characters (WoW has
  -- no letter-spacing API), used only on short uppercase labels.
  typography = {
    title = { font = "sansStrong", size = 11, color = "text", upper = true, track = true },
    panelTitle = { font = "sansStrong", size = 11, color = "accent", upper = true, track = true },
    heading = { font = "sansStrong", size = 11, color = "text" },
    body = { font = "sans", size = 12, color = "text" },
    bodyStrong = { font = "sansStrong", size = 12, color = "text" },
    row = { font = "sans", size = 12, color = "text" },
    rowDim = { font = "sans", size = 12, color = "textDim" },
    label = { font = "sans", size = 11, color = "textDim" },
    sectionLabel = { font = "mono", size = 10, color = "textDim", upper = true, track = true },
    data = { font = "mono", size = 11, color = "text" },
    dataStrong = { font = "monoStrong", size = 11, color = "text" },
    dataDim = { font = "mono", size = 10, color = "textDim" },
    small = { font = "sans", size = 10, color = "textDim" },
  },

  -- The one texture file the theme uses: Blizzard's built-in white pixel.
  textures = {
    white = "Interface\\Buttons\\WHITE8x8",
  },
}

T.themes.obsidian = Obsidian

-- The library has exactly one theme today; install it so every colour is
-- defined from the first call. (A theme that is never installed leaves every
-- colour nil, which renders as black on black rather than as an error.)
if not T.active() then T.use(Obsidian) end
