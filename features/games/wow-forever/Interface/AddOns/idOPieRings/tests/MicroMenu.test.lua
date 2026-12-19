local T = idORTest

describe("MicroMenu ring", function()
  it("holds exactly the CI_4E micro-menu panels, in order", function()
    local d = T.load().OPie.rings.idORMicroMenu
    assert.equal("MicroMenu", d.name)
    assert.is_nil(d.limit)
    assert.is_nil(d.internal)
    local keys = {}
    for i, s in ipairs(d) do
      assert.equal("uipanel", s[1])
      keys[i] = s[2]
    end
    assert.same({ "character", "spellbook", "talents", "quests", "groupfinder", "collections", "guild",
      "map", "social", "calendar", "options", "macro", "gamemenu", "legacy" }, keys)
  end)

  it("has no panel removed on Forever", function()
    for _, s in ipairs(T.load().OPie.rings.idORMicroMenu) do
      assert.is_nil(({ reputation = 1, currency = 1, achievements = 1 })[s[2]], s[2])
    end
  end)
end)
