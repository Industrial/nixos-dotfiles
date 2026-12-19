-- A fake WoW world for busted: the real idLibItemTable (LibStub, idLibSetTable, the generated
-- data), fake bags (C_Container), InCombatLockdown and CreateFrame with an event pump.
--   local w = Bag.world()                 -- real item data, empty bags, out of combat
--   local w = Bag.world{ lib = false }    -- no LibStub at all
--   w.setBags{ [0] = { 159, 8079 }, [1] = { ... } }   -- ids by bag, slot 1.., size = #ids (+2 free)
--   w.combat = true; w.fire("PLAYER_REGEN_ENABLED")
local here = debug.getinfo(1, "S").source:sub(2):match("(.*/)")
local addons = here .. "../../"
local Bag = {}

local libWorld
-- The real idLibItemTable with its generated data, loaded once per busted run.
function Bag.lib()
  if not libWorld then
    libWorld = setmetatable({}, { __index = _G })
    libWorld._G = libWorld
    for _, rel in ipairs({
      "idLibSetTable/LibStub.lua",
      "idLibSetTable/idLibSetTable.lua",
      "idLibItemTable/idLibItemTable.lua",
      "idLibItemTable/data/manifest.lua",
      "idLibItemTable/data/Consumable.lua",
      "idLibItemTable/data/Tradeskill.lua",
    }) do
      local chunk = assert(loadfile(addons .. rel))
      setfenv(chunk, libWorld)
      chunk()
    end
  end
  return libWorld.LibStub("idLibItemTable-1.0")
end

function Bag.world(opts)
  opts = opts or {}
  local w = { combat = false, bags = {}, frames = {}, slotReads = 0 }
  if opts.lib ~= false then
    Bag.lib()
    w.LibStub = libWorld.LibStub
  end

  function w.setBags(byBag)
    w.bags = {}
    for b, ids in pairs(byBag) do
      local t = { size = #ids + 2 }
      for s, id in ipairs(ids) do t[s] = id end
      w.bags[b] = t
    end
  end

  w.C_Container = {
    GetContainerNumSlots = function(b)
      local t = w.bags[b]
      return t and t.size or 0
    end,
    GetContainerItemID = function(b, s)
      w.slotReads = w.slotReads + 1
      local t = w.bags[b]
      return t and t[s] or nil
    end,
  }
  function w.InCombatLockdown() return w.combat end

  function w.CreateFrame()
    local f = { events = {} }
    function f:RegisterEvent(e) self.events[e] = true end
    function f:SetScript(what, fn) if what == "OnEvent" then self.onEvent = fn end end
    w.frames[#w.frames + 1] = f
    return f
  end
  function w.fire(event, ...)
    for _, f in ipairs(w.frames) do
      if f.events[event] and f.onEvent then f.onEvent(f, event, ...) end
    end
  end
  return w
end

return Bag
