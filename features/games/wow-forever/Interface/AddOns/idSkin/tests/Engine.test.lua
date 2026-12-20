local H = idSkinTest

local function said(env, pattern)
  local n = 0
  for _, line in ipairs(env.said) do
    if line:find(pattern) then n = n + 1 end
  end
  return n
end

describe("idSkin.toc", function()
  it("declares the interface, the theme dependency and the saved variables", function()
    local meta = H.tocMeta()
    assert.equal("16001", meta.Interface)
    assert.equal("idLibTheme", meta.Dependencies)
    assert.equal("idSkinDB", meta.SavedVariables)
  end)

  it("loads Engine, Pipeline, Commands first and Start last", function()
    local files = H.tocFiles()
    assert.same({ "Engine.lua", "Pipeline.lua", "Commands.lua" }, { files[1], files[2], files[3] })
    assert.equal("Start.lua", files[#files])
    for i = 4, #files - 1 do assert.truthy(files[i]:find("^panels/"), files[i]) end
  end)
end)

describe("idSkin.Panel", function()
  it("registers catalogue entries in order", function()
    local env = H.load()
    env.idSkin.Panel{ key = "a", frame = "AFrame" }
    env.idSkin.Panel{ key = "b", frame = function() end, addon = "Blizzard_B" }
    assert.equal(2, #env.idSkin.panels)
    assert.equal("b", env.idSkin.panels[2].key)
    assert.equal("pending", env.idSkin.byKey.a.state)
  end)

  it("errors at load on a duplicate key, a missing frame spec or bad fields", function()
    local env = H.load()
    local P = env.idSkin.Panel
    P{ key = "a", frame = "AFrame" }
    assert.has_error(function() P{ key = "a", frame = "Other" } end)
    assert.has_error(function() P{ key = "nf" } end)
    assert.has_error(function() P{ key = "empty", frame = "" } end)
    assert.has_error(function() P{ frame = "X" } end)
    assert.has_error(function() P{ key = "x", frame = 5 } end)
    assert.has_error(function() P{ key = "y", frame = "Y", extras = "nope" } end)
    assert.has_error(function() P{ key = "z", frame = "Z", addon = 1 } end)
    assert.has_error(function() P("str") end)
  end)
end)

describe("Engine scheduling", function()
  it("skins nothing before PLAYER_LOGIN and each ready panel at login", function()
    local env = H.load()
    local p = H.panelFrame(env.S, "AFrame")
    env.idSkin.Panel{ key = "a", frame = "AFrame" }
    env.fire("ADDON_LOADED", "idSkin")
    assert.equal(0, #env.T.called("applySurface"))
    env.fire("PLAYER_LOGIN")
    assert.equal("skinned", env.idSkin.byKey.a.state)
    assert.equal(1, #env.T.called("applySurface", p.frame))
    assert.same({}, env.S.layoutCalls())
    assert.same({}, env.S.calls(p.frame, "Hide"))
    assert.same({}, env.S.calls(p.frame, "Show"))
  end)

  it("resolves function frames", function()
    local env = H.load()
    local f = env.S.frame{ name = "FnFrame" }
    env.idSkin.Panel{ key = "fn", frame = function() return f end }
    env.login()
    assert.equal("skinned", env.idSkin.byKey.fn.state)
    assert.equal("FnFrame", env.idSkin.frameName(env.idSkin.byKey.fn))
  end)

  it("marks a panel whose frame does not exist as missing, and retries it later", function()
    local env = H.load()
    env.idSkin.Panel{ key = "late", frame = "LateFrame" }
    env.login()
    assert.equal("missing", env.idSkin.byKey.late.state)
    env.S.frame{ name = "LateFrame", global = true }
    env.fire("ADDON_LOADED", "SomethingElse")
    assert.equal("skinned", env.idSkin.byKey.late.state)
  end)

  it("defers in combat and flushes on PLAYER_REGEN_ENABLED", function()
    local env = H.load()
    local p = H.panelFrame(env.S, "AFrame")
    env.idSkin.Panel{ key = "a", frame = "AFrame" }
    env.world.inCombat = true
    env.login()
    assert.equal("queued", env.idSkin.byKey.a.state)
    assert.equal(0, #env.T.called("applySurface"))
    assert.equal(0, #H.mutations(env))
    env.fire("ADDON_LOADED", "Other") -- a second attempt does not queue it twice
    assert.equal(1, env.T.CombatSafe.pending())
    env.regen()
    assert.equal("skinned", env.idSkin.byKey.a.state)
    assert.equal(1, #env.T.called("applySurface", p.frame))
  end)

  it("waits for a load-on-demand addon, then skins on its ADDON_LOADED", function()
    local env = H.load()
    env.idSkin.Panel{ key = "lod", frame = "LodFrame", addon = "Blizzard_Lod" }
    env.login()
    assert.equal("pending", env.idSkin.byKey.lod.state)
    local p = H.panelFrame(env.S, "LodFrame")
    env.fire("ADDON_LOADED", "Blizzard_Lod")
    assert.equal("skinned", env.idSkin.byKey.lod.state)
    assert.equal(1, #env.T.called("applySurface", p.frame))
  end)

  it("skins a load-on-demand panel at login when its addon is already loaded", function()
    local env = H.load{ loaded = { "Blizzard_Lod" } }
    H.panelFrame(env.S, "LodFrame")
    env.idSkin.Panel{ key = "lod", frame = "LodFrame", addon = "Blizzard_Lod" }
    env.login()
    assert.equal("skinned", env.idSkin.byKey.lod.state)
  end)

  it("skins each panel once (idempotent across events and repeated attempts)", function()
    local env = H.load()
    local p = H.panelFrame(env.S, "AFrame")
    env.idSkin.Panel{ key = "a", frame = "AFrame" }
    env.login()
    env.fire("ADDON_LOADED", "X")
    env.fire("PLAYER_LOGIN")
    env.idSkin.byKey.a.state = "pending" -- even a forced retry is a no-op on the same frame
    env.idSkin.attempt()
    assert.equal(1, #env.T.called("applySurface", p.frame))
    assert.equal(1, #env.T.called("widgets.button", p.button))
  end)

  it("isolates errors: a throwing panel stays stock-marked, prints one line, the others skin", function()
    local env = H.load()
    local a = H.panelFrame(env.S, "AFrame")
    H.panelFrame(env.S, "BadFrame")
    local c = H.panelFrame(env.S, "CFrame")
    env.idSkin.Panel{ key = "a", frame = "AFrame" }
    env.idSkin.Panel{ key = "bad", frame = "BadFrame", extras = function() error("kaput") end }
    env.idSkin.Panel{ key = "c", frame = "CFrame" }
    env.login()
    assert.equal("skinned", env.idSkin.byKey.a.state)
    assert.equal("error", env.idSkin.byKey.bad.state)
    assert.equal("skinned", env.idSkin.byKey.c.state)
    assert.equal(1, #env.T.called("applySurface", a.frame))
    assert.equal(1, #env.T.called("applySurface", c.frame))
    assert.equal(1, said(env, "bad left stock: .*kaput"))
    env.fire("ADDON_LOADED", "X")
    assert.equal(1, said(env, "kaput"))
  end)

  it("honours the kill switch read from idSkinDB.disabled at load", function()
    local env = H.load{ db = { disabled = { a = true } } }
    local a = H.panelFrame(env.S, "AFrame")
    local b = H.panelFrame(env.S, "BFrame")
    env.idSkin.Panel{ key = "a", frame = "AFrame" }
    env.idSkin.Panel{ key = "b", frame = "BFrame" }
    env.login()
    assert.equal("disabled", env.idSkin.byKey.a.state)
    assert.equal(0, #env.T.called("applySurface", a.frame))
    assert.equal(0, #env.S.calls(a.chromeFile))
    assert.equal(1, #env.T.called("applySurface", b.frame))
  end)

  it("creates idSkinDB when there is none", function()
    local env = H.load()
    env.login()
    assert.same({ disabled = {} }, env.idSkinDB)
  end)

  it("does nothing, with one line, when idLibTheme is missing", function()
    local env = H.load{ theme = false }
    H.panelFrame(env.S, "AFrame")
    env.idSkin.Panel{ key = "a", frame = "AFrame" }
    assert.has_no.errors(function() env.login() end)
    assert.equal("pending", env.idSkin.byKey.a.state)
    assert.equal(0, #H.mutations(env))
    assert.equal(1, said(env, "idLibTheme is not loaded"))
  end)

  it("catches up at once when loaded after login", function()
    local env = H.load{ only = { "Engine.lua", "Pipeline.lua", "Commands.lua" } }
    local p = H.panelFrame(env.S, "AFrame")
    env.idSkin.Panel{ key = "a", frame = "AFrame" }
    env.world.loggedIn = true
    local chunk = assert(loadfile(H.addon .. "Start.lua"))
    setfenv(chunk, env)
    chunk("idSkin", {})
    assert.equal(1, #env.T.called("applySurface", p.frame))
  end)
end)

describe("kit", function()
  local function kitFor(env, extras)
    H.panelFrame(env.S, "AFrame")
    env.idSkin.Panel{ key = "a", frame = "AFrame", extras = extras }
  end

  it("passes the frame and a kit with the pipeline primitives to extras", function()
    local env = H.load()
    local got
    kitFor(env, function(frame, kit) got = { frame = frame, kit = kit } end)
    env.login()
    assert.equal(env.S.globals.AFrame, got.frame)
    for _, k in ipairs({ "T", "child", "hide", "isChrome", "stripChrome", "surface", "accentEdge", "walk", "after", "onShow", "title", "tabs" }) do
      assert.truthy(got.kit[k], k)
    end
    assert.equal(env.T, got.kit.T)
  end)

  it("kit.after post-hooks a global through hooksecurefunc, combat-safe and pcall-guarded", function()
    local env = H.load()
    local seen = {}
    rawset(env, "SomeUpdate", function(x) seen[#seen + 1] = "orig " .. x; return "ret" end)
    local ok
    kitFor(env, function(_, kit)
      ok = kit.after("SomeUpdate", function(x) seen[#seen + 1] = "hook " .. x end)
      assert.is_false(kit.after("NoSuchFunction", function() end))
    end)
    env.login()
    assert.is_true(ok)
    assert.equal("ret", env.SomeUpdate(1))
    assert.same({ "orig 1", "hook 1" }, seen)
    env.world.inCombat = true
    env.SomeUpdate(2)
    assert.same({ "orig 1", "hook 1", "orig 2" }, seen)
    env.regen()
    assert.same({ "orig 1", "hook 1", "orig 2", "hook 2" }, seen)
  end)

  it("kit.after on a table method, and a throwing hook reports once without breaking the original", function()
    local env = H.load()
    local obj = { Update = function() return 7 end }
    kitFor(env, function(_, kit) kit.after(obj, "Update", function() error("hookfail") end) end)
    env.login()
    assert.equal(7, obj.Update())
    assert.equal(7, obj.Update())
    assert.equal(1, said(env, "a left stock: .*hookfail"))
  end)

  it("kit.onShow hooks OnShow through HookScript, never SetScript", function()
    local env = H.load()
    local shown = 0
    local frame
    kitFor(env, function(f, kit)
      frame = f
      assert.is_true(kit.onShow(f, function(g) assert.equal(f, g); shown = shown + 1 end))
      assert.is_false(kit.onShow({}, function() end))
    end)
    env.login()
    frame:Fire("OnShow")
    assert.equal(1, shown)
    assert.equal(0, #env.S.calls(frame, "SetScript"))
  end)

  it("re-applies tab state after PanelTemplates_UpdateTabs", function()
    local env = H.load()
    local p = H.panelFrame(env.S, "AFrame")
    env.idSkin.Panel{ key = "a", frame = "AFrame" }
    env.login()
    p.frame.selectedTab = 1
    env.PanelTemplates_UpdateTabs(p.frame)
    local calls = env.T.called("widgets.tab", p.tab1)
    assert.equal(2, #calls)
    assert.same({ p.tab1, true }, calls[2].args)
  end)
end)
