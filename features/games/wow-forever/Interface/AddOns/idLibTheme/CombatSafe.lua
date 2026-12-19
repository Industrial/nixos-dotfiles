-- T.CombatSafe: frame work that survives combat, as one mechanism rather than
-- a habit. A plain-Lua port of idAutomation's `src/lib/ui/CombatSafe.moon`,
-- plus `run`, the call a skinner actually wants.
--
-- THE RULE THE GAME ACTUALLY ENFORCES:
--
--   Protection flows parent to child (a child of a protected frame is
--   protected) AND an insecure frame that is an ANCESTOR of a protected one
--   cannot be shown, hidden, moved or resized during combat, because doing
--   that would move the protected descendant. A skin touching Blizzard's
--   panels is in that position all the time, so the simple rule for a skinner
--   is: never do the work in combat, park it and replay it when combat ends.
--
-- HOW IT WORKS.
--
--   T.CombatSafe.run(fn, ...)       -- now, or queued until PLAYER_REGEN_ENABLED
--   T.CombatSafe.apply(frame, key, fn)  -- now, unless THIS frame is restricted
--   T.CombatSafe.park(key, fn)      -- queue outright, last write per key wins
--
-- Queued work replays in the order it was first queued. `run` appends every
-- call; `park`/`apply` keep one slot per key, so a fight's worth of layouts
-- collapses to one replay.
--
-- WHY A CLOSURE AND A KEY, rather than recording a method and its arguments:
-- the unit of work is rarely one call. Placing a panel is ClearAllPoints then
-- two SetPoints then Show, and a per-method queue would collapse the two
-- points into one. A closure replays what was meant; the key says which
-- earlier intention it replaces.
--
-- KNOWING WHICH FRAMES ARE RESTRICTED is the one part the client will not
-- answer for us. IsProtected reports protection inherited DOWNWARD, so an
-- addon frame holding a Blizzard frame still answers false. Whoever reparents
-- a foreign frame into its own tree calls `hold`, which marks every ancestor,
-- and `release` when it gives the frame back. IsProtected is still consulted,
-- as a second opinion that costs nothing. (idAutomation keeps the marks as a
-- field on the frame; here they live in a weak-keyed table so a Blizzard
-- frame never carries a key of ours.)
--
-- The event frame that hears PLAYER_REGEN_ENABLED is created the first time
-- work is queued, not at load: an addon that never fights never makes it.

local T, minor = LibStub("idLibTheme-1.0", true)
if not T or minor ~= 1 then return end

local type, pcall, select, setmetatable, tostring = type, pcall, select, setmetatable, tostring
local unpack = unpack

local CombatSafe = T.CombatSafe or {}
T.CombatSafe = CombatSafe

-- Depth cap on a parent walk. A frame chain is a handful deep; anything
-- longer is a cycle, and a cycle here would hang the client.
CombatSafe.MAX_DEPTH = 64

-- Ancestor hold counts. A COUNT, not a flag: two adopted frames in one column
-- means two holds, and the first release must not unmark a column the second
-- still needs.
local holdCounts = setmetatable({}, { __mode = "k" })

-- The parked work, in the order it was first parked, plus the position of
-- each key so a repeat replaces rather than appends.
CombatSafe.queue = {}
CombatSafe.slots = {}

-- True while the game would block a protected write anywhere.
function CombatSafe.locked()
  return type(InCombatLockdown) == "function" and InCombatLockdown() == true
end

-- What the client says about the frame itself. Only ever an additional
-- reason to defer, never the only one: see the header.
function CombatSafe.clientProtected(frame)
  if type(frame) ~= "table" or type(frame.IsProtected) ~= "function" then return false end
  local ok, prot = pcall(frame.IsProtected, frame)
  return ok and prot == true
end

-- Does something protected hang off this frame, by our own reckoning?
function CombatSafe.holds(frame)
  return (holdCounts[frame] or 0) > 0
end

-- Would a show / hide / move / resize of this frame be refused right now?
function CombatSafe.restricted(frame)
  if not CombatSafe.locked() then return false end
  if CombatSafe.holds(frame) then return true end
  return CombatSafe.clientProtected(frame)
end

-- Walks up from `frame`, adding `delta` to every ancestor's hold count. Up,
-- not down: the restriction is on the ancestors, and one walk at adoption
-- time pays for every write after it.
local function walk(frame, delta)
  local current, depth = frame, 0
  while type(current) == "table" and depth < CombatSafe.MAX_DEPTH do
    local count = (holdCounts[current] or 0) + delta
    holdCounts[current] = count > 0 and count or nil
    if type(current.GetParent) ~= "function" then break end
    local ok, parent = pcall(current.GetParent, current)
    if not ok then break end
    current = parent
    depth = depth + 1
  end
  return frame
end

-- Declares that something protected now hangs off `frame`. Call it after the
-- reparent, with the frame it was parented INTO.
function CombatSafe.hold(frame) return walk(frame, 1) end

-- ...and when it is handed back.
function CombatSafe.release(frame) return walk(frame, -1) end

local eventFrame

-- The PLAYER_REGEN_ENABLED listener, made on first need.
local function listen()
  if eventFrame or type(CreateFrame) ~= "function" then return end
  eventFrame = CreateFrame("Frame")
  eventFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
  eventFrame:SetScript("OnEvent", function() CombatSafe.flush() end)
end

local function enqueue(entry, key)
  listen()
  local slot = key ~= nil and CombatSafe.slots[key] or nil
  if slot then
    CombatSafe.queue[slot] = entry
  else
    local n = #CombatSafe.queue + 1
    CombatSafe.queue[n] = entry
    if key ~= nil then CombatSafe.slots[key] = n end
  end
end

-- Runs `fn(...)` now when out of combat, else queues it for
-- PLAYER_REGEN_ENABLED. Every queued call replays, in the order queued.
-- Returns true when it ran now, false when queued. Run now, `fn` is called
-- plainly, so its error reaches the caller (who owns the pcall, e.g. idSkin's
-- one-pcall-per-panel); replayed later, each entry is wrapped in flush.
function CombatSafe.run(fn, ...)
  if type(fn) ~= "function" then return false end
  if not CombatSafe.locked() then
    fn(...)
    return true
  end
  enqueue({ fn = fn, n = select("#", ...), ... })
  return false
end

-- Parks `fn` under `key` unconditionally, for a caller that has already
-- decided. Returns true when it was parked.
function CombatSafe.park(key, fn)
  if key == nil or type(fn) ~= "function" then return false end
  enqueue({ fn = fn, n = 0 }, key)
  return true
end

-- Runs `fn` now, or parks it under `key` until combat ends.
-- Returns true when it ran.
function CombatSafe.apply(frame, key, fn)
  if type(fn) ~= "function" then return false end
  if not CombatSafe.restricted(frame) then
    fn()
    return true
  end
  CombatSafe.park(key, fn)
  return false
end

-- Is anything waiting?
function CombatSafe.pending() return #CombatSafe.queue > 0 end

-- Runs everything parked, oldest intention first, and empties the queue.
--
-- Emptied BEFORE the closures run, not after: a closure may itself call
-- `run` or `apply`, and re-parking into a queue that is about to be cleared
-- would drop the new work on the floor. One failing entry never stops the
-- rest. Returns the number of entries that ran without error.
function CombatSafe.flush()
  local work = CombatSafe.queue
  CombatSafe.queue = {}
  CombatSafe.slots = {}
  local ran = 0
  for i = 1, #work do
    local entry = work[i]
    local ok, err = pcall(entry.fn, unpack(entry, 1, entry.n))
    if ok then
      ran = ran + 1
    else
      T.log("idLibTheme: CombatSafe.flush: " .. tostring(err))
    end
  end
  return ran
end

-- Throws the queue away without running it. Returns how many were dropped.
function CombatSafe.discard()
  local dropped = #CombatSafe.queue
  CombatSafe.queue = {}
  CombatSafe.slots = {}
  return dropped
end

-- Internal, for tests: the listener frame, if one was made.
function CombatSafe._eventFrame() return eventFrame end
