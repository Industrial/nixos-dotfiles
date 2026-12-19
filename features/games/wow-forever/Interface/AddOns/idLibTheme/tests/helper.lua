-- busted helper: loads idLibTheme into a sandbox, in TOC order, on a fake
-- WoW world (wow_stub.lua).
--   local s = idLT.load()                      -- whole library, fresh LibStub, fresh world
--   local s = idLT.load{ world = { gradient = "alpha", fontsLoad = false } }
--   s.T       the library (LibStub("idLibTheme-1.0"))
--   s.world   the fake world (frames, combat flag, events)
--   s.env     the sandbox the files ran in
--   s.writes  every global the files assigned, in order (names)
--   idLT.Stub the stub module (calls/last/called helpers)
local here = debug.getinfo(1, "S").source:sub(2):match("(.*/)")
local addon = here .. "../"
local Stub = dofile(here .. "wow_stub.lua")

local L = { here = here, addon = addon, Stub = Stub }

-- The TOC's file lines, in order, with / separators.
function L.tocFiles()
  local files = {}
  for line in io.lines(addon .. "idLibTheme.toc") do
    line = line:gsub("\r$", ""):match("^%s*(.-)%s*$")
    if line ~= "" and not line:match("^#") then
      files[#files + 1] = (line:gsub("\\", "/"))
    end
  end
  return files
end

-- The ## Key: value lines of the TOC.
function L.tocMeta()
  local meta = {}
  for line in io.lines(addon .. "idLibTheme.toc") do
    local k, v = line:match("^##%s*([^:]+):%s*(.-)%s*$")
    if k then meta[k] = v end
  end
  return meta
end

-- A sandbox `_G`: reads fall through to the stub world's globals and then to
-- the real Lua globals (string, math, ...); every assignment is recorded.
function L.sandbox(globals)
  local env, writes = {}, {}
  setmetatable(env, {
    __index = function(_, k)
      local v = globals and globals[k]
      if v ~= nil then return v end
      return _G[k]
    end,
    __newindex = function(t, k, v)
      writes[#writes + 1] = k
      rawset(t, k, v)
    end,
  })
  rawset(env, "_G", env)
  return env, writes
end

function L.run(path, env, ...)
  local chunk = assert(loadfile(path))
  setfenv(chunk, env)
  return chunk(...)
end

function L.load(opts)
  opts = opts or {}
  local world = Stub.world(opts.world)
  local env, writes = L.sandbox(world.globals())
  local ns = {}
  for _, file in ipairs(opts.only or L.tocFiles()) do
    L.run(addon .. file, env, "idLibTheme", ns)
  end
  local T = env.LibStub and env.LibStub("idLibTheme-1.0", true)
  return { T = T, world = world, env = env, writes = writes, ns = ns }
end

-- Where idAutomation's compiled theme lives: $IDAUTOMATION_DIR (run.sh sets
-- it to the main checkout's copy when this checkout's submodule is empty),
-- else the sibling addon directory.
function L.idAutomationDir()
  local dir = os.getenv("IDAUTOMATION_DIR")
  if dir and dir ~= "" then return (dir:gsub("/?$", "/")) end
  return addon .. "../idAutomation/"
end

_G.idLT = L
return L
