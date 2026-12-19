-- busted helper: loads idOPieRings into a sandbox, in TOC order, with a fake OPie.
--   local env = idORTest.load()                      -- whole addon, stub OPie
--   local env = idORTest.load{ opie = false }        -- no OPie at all
--   local env = idORTest.load{ before = function(env) ... end }  -- runs just before Register.lua
--   local env = idORTest.load{ only = { "Registry.lua" } }       -- just these TOC files
-- env.idOR is the addon global, env.OPie the stub (opie_stub.lua), env.printed the print() lines.
local here = debug.getinfo(1, "S").source:sub(2):match("(.*/)")
local addon = here .. "../"
local Stub = dofile(here .. "opie_stub.lua")

local T = { addon = addon, Stub = Stub }

-- The .lua files the TOC lists, in order, with / separators.
function T.tocFiles()
  local files = {}
  for line in io.lines(addon .. "idOPieRings.toc") do
    line = line:gsub("\r$", ""):match("^%s*(.-)%s*$")
    if line ~= "" and not line:match("^#") then
      files[#files + 1] = (line:gsub("\\", "/"))
    end
  end
  return files
end

-- The ## Key: value lines of the TOC.
function T.tocMeta()
  local meta = {}
  for line in io.lines(addon .. "idOPieRings.toc") do
    local k, v = line:match("^##%s*([^:]+):%s*(.-)%s*$")
    if k then meta[k] = v end
  end
  return meta
end

local function runFile(env, rel)
  local chunk = assert(loadfile(addon .. rel))
  setfenv(chunk, env)
  chunk("idOPieRings", env.ns)
end

function T.load(opts)
  opts = opts or {}
  local env = { ns = {}, printed = {} }
  env._G = env
  env.print = function(...)
    local parts = {}
    for i = 1, select("#", ...) do parts[i] = tostring((select(i, ...))) end
    env.printed[#env.printed + 1] = table.concat(parts, " ")
  end
  if opts.opie ~= false then env.OPie = opts.opie or Stub.new() end
  setmetatable(env, { __index = _G })
  local files = opts.only or T.tocFiles()
  for _, rel in ipairs(files) do
    if rel == "Register.lua" and opts.before then opts.before(env) end
    runFile(env, rel)
  end
  return env
end

-- Every ring the stub received, as { name=, desc= } in registration order.
function T.rings(env)
  local out = {}
  for _, name in ipairs(env.OPie.order) do out[#out + 1] = { name = name, desc = env.OPie.rings[name] } end
  return out
end

_G.idORTest = T
return T
