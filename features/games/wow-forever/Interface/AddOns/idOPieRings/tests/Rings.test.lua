-- Invariants every registered ring keeps (later ring files are covered without new tests).
local T = idORTest
local TOKEN = "^[A-Za-z][A-Za-z0-9_=/]*$"

describe("every registered ring", function()
  local env = T.load()
  local rings = T.rings(env)

  it("registers at least one ring", function()
    assert.truthy(#rings > 0)
  end)

  local seen = {}
  -- Rings whose slices or meta changed after first release ship v=2 (2026-12-19: nested family
  -- rings became little sub-rings, class rings internal). Bump deliberately; never reuse tokens.
  local V2 = {}
  for _, k in ipairs({ "Consumables", "Travel", "ShamanTotems", "Druid", "Hunter", "Mage", "Paladin",
    "Priest", "Rogue", "Shaman", "Warlock", "Warrior" }) do V2["idOR" .. k] = true end

  for _, r in ipairs(rings) do
    local name, d = r.name, r.desc
    describe(name, function()
      it("is idOR-prefixed, has its pinned v, _u = its name, no hotkey", function()
        assert.truthy(name:match("^idOR%u"), name)
        assert.equal(V2[name] and 2 or 1, d.v, name .. " v")
        assert.equal(name, d._u)
        assert.is_nil(d.hotkey)
        assert.equal("string", type(d.name))
      end)

      it("has 1..idOR.MAX_SLICES slices and no holes", function()
        assert.truthy(#d >= 1 and #d <= env.idOR.MAX_SLICES, name .. " has " .. #d .. " slices")
        assert.equal(#d, table.maxn(d))
      end)

      it("has valid, globally unique slice tokens and no slice hotkey", function()
        for i, s in ipairs(d) do
          local token = d._u .. s._u
          assert.truthy(token:match(TOKEN), token)
          assert.is_nil(seen[token], "duplicate token " .. token)
          seen[token] = true
          assert.is_nil(s.hotkey, name .. "[" .. i .. "]")
          assert.equal("string", type(s[1]))
          assert.is_not_nil(s[2])
        end
      end)

      it("nests only registered internal rings", function()
        for _, s in ipairs(d) do
          if s[1] == "ring" then
            local target = env.OPie.rings[s[2]]
            assert.truthy(target, name .. " nests unknown ring " .. tostring(s[2]))
            assert.is_true(target.internal, s[2] .. " should be internal")
            assert.is_nil(s.rotationMode)
          end
        end
      end)
    end)
  end
end)
