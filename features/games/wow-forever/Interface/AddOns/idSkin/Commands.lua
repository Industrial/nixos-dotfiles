-- idSkin Commands: /idskin help | list | off <key> | on <key> | coverage | dump <key>.
local idSkin = _G.idSkin
local C = {}
idSkin.Commands = C

local HELP = {
  "/idskin list - every panel and its state (skinned, pending, queued, disabled, missing, error)",
  "/idskin off <key> - leave that panel stock (after /reload)",
  "/idskin on <key> - skin that panel again (after /reload)",
  "/idskin coverage - Blizzard panels this client has that no catalogue entry covers",
  "/idskin dump <key> - every texture under that panel (atlas, file, size, shown); saved to idSkinDB.dump, /reload to write it",
}

-- Diagnostics: what art is still on a panel. Base API only, every call guarded; read-only.
local DUMP_DEPTH, DUMP_MAX = 4, 600

local function call(obj, method, ...)
  local fn = obj and obj[method]
  if type(fn) ~= "function" then return nil end
  local ok, a, b = pcall(fn, obj, ...)
  if ok then return a, b end
end

local function label(obj)
  return call(obj, "GetDebugName") or call(obj, "GetName") or call(obj, "GetParentKey") or tostring(obj)
end

local function textureLine(path, region)
  local atlas = call(region, "GetAtlas")
  local tex = call(region, "GetTexture") or call(region, "GetTextureFileID")
  local w, h = call(region, "GetWidth"), call(region, "GetHeight")
  local shown = call(region, "IsShown")
  local alpha = call(region, "GetAlpha")
  local layer = call(region, "GetDrawLayer")
  return string.format("%s | atlas=%s tex=%s size=%dx%d shown=%s alpha=%.2f layer=%s",
    path, tostring(atlas), tostring(tex), math.floor(tonumber(w) or 0), math.floor(tonumber(h) or 0),
    tostring(shown), tonumber(alpha) or -1, tostring(layer))
end

function C.dump(key)
  local panel = idSkin.byKey[key or ""]
  if not panel then return { "dump: no panel '" .. tostring(key) .. "'. /idskin list shows the keys." } end
  local frame = idSkin.resolve(panel)
  if not frame then return { "dump: " .. key .. " has no frame yet (open it first)." } end
  local out = { "dump " .. key .. " (" .. tostring(label(frame)) .. "), state " .. tostring(panel.state) }
  local function visit(obj, path, depth)
    if #out >= DUMP_MAX then return end
    local regions = {}
    if type(obj.GetRegions) == "function" then
      local ok, r = pcall(function() return { obj:GetRegions() } end)
      regions = ok and r or {}
    end
    for _, region in ipairs(regions) do
      if #out >= DUMP_MAX then break end
      if call(region, "GetObjectType") == "Texture" then
        out[#out + 1] = textureLine(path .. "/" .. tostring(call(region, "GetParentKey") or call(region, "GetName") or "?"), region)
      end
    end
    if depth >= DUMP_DEPTH or type(obj.GetChildren) ~= "function" then return end
    local ok, kids = pcall(function() return { obj:GetChildren() } end)
    for _, child in ipairs(ok and kids or {}) do
      visit(child, path .. "/" .. tostring(call(child, "GetParentKey") or call(child, "GetName") or call(child, "GetObjectType") or "?"), depth + 1)
    end
  end
  visit(frame, tostring(label(frame)), 0)
  if #out >= DUMP_MAX then out[#out + 1] = "(cut at " .. DUMP_MAX .. " lines)" end
  local db = _G.idSkinDB
  if type(db) == "table" then
    db.dump = db.dump or {}
    db.dump[key] = out
  end
  return { "dump " .. key .. ": " .. (#out - 1) .. " textures saved to idSkinDB.dump." .. key .. " - /reload to write them to disk." }
end

local function stateText(panel)
  if idSkin.disabled[panel.key] then return "disabled" end
  local s = panel.state
  if s == "pending" and panel.addon and not idSkin.addonLoaded(panel.addon) then
    return "pending (" .. panel.addon .. " not loaded)"
  end
  if s == "error" then return "error: " .. tostring(panel.err) end
  return s
end

function C.list()
  local out = {}
  if #idSkin.panels == 0 then
    out[1] = "no panels in the catalogue."
    return out
  end
  for _, panel in ipairs(idSkin.panels) do
    local line = panel.key .. " (" .. (idSkin.frameName(panel) or "function") .. "): " .. stateText(panel)
    local want = _G.idSkinDB and _G.idSkinDB.disabled and _G.idSkinDB.disabled[panel.key]
    if (want and true or false) ~= (idSkin.disabled[panel.key] and true or false) then
      line = line .. (want and " - off after /reload" or " - on after /reload")
    end
    out[#out + 1] = line
  end
  return out
end

function C.toggle(key, off)
  if not key or key == "" then return { "which panel? /idskin list shows the keys." } end
  if not idSkin.byKey[key] then return { "no panel '" .. key .. "'. /idskin list shows the keys." } end
  local db = _G.idSkinDB
  if type(db) ~= "table" then db = idSkin.loadDB() end
  if type(db.disabled) ~= "table" then db.disabled = {} end
  db.disabled[key] = off and true or nil
  return { key .. (off and " is off" or " is on") .. " after /reload." }
end

-- Every catalogue frame name (string frames, resolved function frames, covers lists).
function C.covered()
  local set = {}
  for _, panel in ipairs(idSkin.panels) do
    local name = idSkin.frameName(panel)
    if name then set[name] = true end
    if panel.covers then
      for _, n in ipairs(panel.covers) do set[n] = true end
    end
  end
  return set
end

-- UIPanelWindows keys and UISpecialFrames names that the catalogue does not cover, sorted.
function C.uncovered()
  local seen = {}
  local wins = _G.UIPanelWindows
  if type(wins) == "table" then
    for name in pairs(wins) do
      if type(name) == "string" then seen[name] = true end
    end
  end
  local special = _G.UISpecialFrames
  if type(special) == "table" then
    for _, name in ipairs(special) do
      if type(name) == "string" then seen[name] = true end
    end
  end
  local covered = C.covered()
  local out = {}
  for name in pairs(seen) do
    if not covered[name] then out[#out + 1] = name end
  end
  table.sort(out)
  return out
end

function C.coverage()
  local names = C.uncovered()
  if #names == 0 then return { "coverage: every UIPanelWindows / UISpecialFrames frame is covered." } end
  local out = { "coverage: " .. #names .. " not covered (UIPanelWindows + UISpecialFrames):" }
  for _, name in ipairs(names) do
    out[#out + 1] = "  " .. name .. (_G[name] == nil and " (not loaded)" or "")
  end
  return out
end

function C.run(msg)
  local cmd, rest = tostring(msg or ""):match("^%s*(%S*)%s*(.-)%s*$")
  cmd = (cmd or ""):lower()
  if cmd == "list" then return C.list() end
  if cmd == "off" then return C.toggle(rest, true) end
  if cmd == "on" then return C.toggle(rest, false) end
  if cmd == "coverage" then return C.coverage() end
  if cmd == "dump" then return C.dump(rest) end
  return HELP
end

function C.handle(msg)
  for _, line in ipairs(C.run(msg)) do idSkin.say(line) end
end

_G.SLASH_IDSKIN1 = "/idskin"
if type(_G.SlashCmdList) == "table" then _G.SlashCmdList.IDSKIN = C.handle end
