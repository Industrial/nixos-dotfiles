-- /idskin dump <key>: read-only diagnostics of the art left on a panel, saved to idSkinDB.dump.
local H = idSkinTest

describe("/idskin dump", function()
  local function setup()
    local env = H.load{ db = { disabled = {} } }
    local p = H.panelFrame(env.S, "DumpFrame")
    env.idSkin.Panel{ key = "dumpme", frame = "DumpFrame" }
    env.login()
    return env, p
  end

  it("lists every texture with its atlas and file, and saves the lines to idSkinDB.dump", function()
    local env = setup()
    local reply = env.idSkin.Commands.run("dump dumpme")
    assert.truthy(reply[1]:find("saved to idSkinDB.dump.dumpme", 1, true))
    local lines = env._G.idSkinDB.dump.dumpme
    assert.truthy(#lines > 3)
    local all = table.concat(lines, "\n")
    assert.truthy(all:find("atlas=UI-Frame-Metal-CornerTopLeft", 1, true))
    assert.truthy(all:find("tex=136243", 1, true))
  end)

  it("answers for an unknown key and a frame that does not exist yet", function()
    local env = setup()
    assert.truthy(env.idSkin.Commands.run("dump nope")[1]:find("no panel 'nope'", 1, true))
    env.idSkin.Panel{ key = "later", frame = function() return nil end }
    assert.truthy(env.idSkin.Commands.run("dump later")[1]:find("has no frame yet", 1, true))
  end)

  it("changes nothing on the panel", function()
    local env, p = setup()
    local before = #env.S.layoutCalls()
    env.idSkin.Commands.run("dump dumpme")
    assert.equal(before, #env.S.layoutCalls())
    assert.truthy(p.icon)
  end)
end)
