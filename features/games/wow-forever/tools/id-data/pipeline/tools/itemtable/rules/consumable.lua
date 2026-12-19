local M = { }
local FLASK_MIN_DURATION = 3600000 * 2
M.FLASK_MIN_DURATION = FLASK_MIN_DURATION
-- A buff outlasts a minute; a drink's or a sleep potion's 12-30 s regen is a
-- restore, not a buff.
local BUFF_MIN_DURATION = 60000
M.BUFF_MIN_DURATION = BUFF_MIN_DURATION
local STAT_AURAS = {
  APPLY_AURA = true,
  MOD_STAT = true,
  MOD_TOTAL_STAT_PERCENTAGE = true,
  -- Armor elixirs: the adapter names physical-school MOD_RESISTANCE as statType "ARMOR".
  MOD_RESISTANCE = true,
  MOD_RESISTANCE_EXCLUSIVE = true
}
local statAura
statAura = function(ctx, item, stat)
  local pair = ctx.findEffect(item, function(effect)
    return STAT_AURAS[effect.auraType or ""] and effect.statType == stat
  end)
  if not (pair) then
    return nil
  end
  return math.abs(pair.effect.amount or 1), pair.spell
end
-- Use spells some item of `subclass` casts, per classify context.
local spellsOfCache = setmetatable({ }, { __mode = "k" })
local spellsOf = function(ctx, subclass)
  local byCtx = spellsOfCache[ctx] or { }
  spellsOfCache[ctx] = byCtx
  if byCtx[subclass] then
    return byCtx[subclass]
  end
  local subclassOf, out = { }, { }
  for _, it in ipairs(ctx.doc.items or { }) do
    subclassOf[it.id] = it.class == "Consumable" and it.subclass or nil
  end
  for _, fx in ipairs(ctx.doc.itemEffects or { }) do
    if fx.trigger == "use" and subclassOf[fx.itemId] == subclass then
      out[fx.spellId] = true
    end
  end
  byCtx[subclass] = out
  return out
end
-- An item the client files elsewhere still belongs to `subclass` when it
-- shares that subclass's cooldown group or casts the same spell one of its
-- items casts (old fish filed "Other", a bandage filed "Other").
local actsAs = function(ctx, item, subclass)
  if item.subclass == subclass then
    return true
  end
  local cat = ctx.cooldownCategoryOf and ctx.cooldownCategoryOf(item)
  if cat ~= nil and cat == ctx.dominantCategory(subclass) then
    return true
  end
  local spells = ctx.doc and spellsOf(ctx, subclass) or { }
  for _, fx in ipairs(ctx.idx and ctx.idx.effectsByItem[item.id] or { }) do
    if fx.trigger == "use" and spells[fx.spellId] then
      return true
    end
  end
  return false
end
local isFood
isFood = function(ctx, item)
  return actsAs(ctx, item, "Food")
end
local statBuff
statBuff = function(stat, kind)
  return function(ctx, item)
    -- A food's stats are Well Fed, owned by the Consumable.Food.Buff.* sets;
    -- counting them here would offer a fish as a Stamina elixir.
    if isFood(ctx, item) then
      return nil
    end
    local amount, spell = statAura(ctx, item, stat)
    if not (amount) then
      return nil
    end
    local duration = spell.duration or 0
    local isFlask = duration >= FLASK_MIN_DURATION
    if kind == "flask" and not isFlask then
      return nil
    end
    if kind == "self" and isFlask then
      return nil
    end
    -- Under a minute is a combat burst (Mighty Rage Potion's 20 s
    -- Strength), not a buff to keep up. A negative duration is permanent
    -- (Permanent Ground Scorpok Assay).
    if kind == "self" and duration >= 0 and duration < BUFF_MIN_DURATION then
      return nil
    end
    return amount
  end
end
local foodBuff
foodBuff = function(stat)
  return function(ctx, item)
    if not (isFood(ctx, item)) then
      return nil
    end
    local amount = statAura(ctx, item, stat)
    return amount
  end
end
local restores
restores = function(auraType)
  return function(ctx, item)
    local pair = ctx.findEffect(item, function(effect)
      return effect.auraType == auraType
    end)
    if not (pair) then
      return nil
    end
    return math.abs(pair.effect.amount or 1)
  end
end
local instantRestore
instantRestore = function(auraType)
  return function(ctx, item)
    local pair = ctx.findEffect(item, function(effect)
      return effect.auraType == auraType
    end)
    if not (pair) then
      return nil
    end
    return math.abs(pair.effect.amount or 1)
  end
end
-- An instant restore of one power: ENERGIZE's misc is the power type
-- (0 mana, 1 rage, 3 energy), so a rage potion is no mana potion.
local POWER_MANA, POWER_RAGE = 0, 1
local energize
energize = function(power)
  return function(ctx, item)
    local pair = ctx.findEffect(item, function(effect)
      return effect.auraType == "ENERGIZE" and (effect.miscValue or 0) == power
    end)
    if not (pair) then
      return nil
    end
    return math.abs(pair.effect.amount or 1)
  end
end
local potion
potion = function(auraType, power)
  return function(ctx, item)
    if not (item.subclass == "Potion") then
      return nil
    end
    if auraType == "ENERGIZE" then
      return energize(power or POWER_MANA)(ctx, item)
    end
    return instantRestore(auraType)(ctx, item)
  end
end
-- The tier for sets that mix kinds (utility potions, elixirs, weapon buffs):
-- the level the item asks for. Forever's re-issues ask for level 1 whatever
-- their strength (Elemental Sharpening Stone, Swiftness Potion), so at
-- level 1 or none the item level stands in. Never below 1.
local tierOf
tierOf = function(item)
  local level = item.requiredLevel or 0
  if level > 1 then
    return level
  end
  return math.max(1, item.ilvl or 0)
end
-- A weapon buff's tier is its item level: Rough and Coarse stones both ask
-- for level 5 or less, but one is a tier above the other.
local weaponTierOf
weaponTierOf = function(item)
  return math.max(1, item.ilvl or 0, item.requiredLevel or 0)
end
-- Drunk like a potion: filed as one, or on the potion cooldown (Potion of
-- Predatory Senses is filed Elixir). A food on that cooldown (Green Tea
-- Leaf) is the cooldown sets' and no potion.
local isPotion
isPotion = function(ctx, item)
  if item.subclass == "Potion" then
    return true
  end
  if item.subclass == "Food" then
    return false
  end
  local cat = ctx.cooldownCategoryOf(item)
  return cat ~= nil and cat == ctx.potionCategory()
end
-- Effect 38, DISPEL (Jungle Remedy, Purification Potion), which the adapter
-- leaves as the client's number.
local DISPEL = "38"
-- Filed elsewhere but on the elixir cooldown, and no elixir: a scroll
-- (Scroll of Endless Fortitude), a flask, a potion.
local NOT_AN_ELIXIR = { Scroll = true, Flask = true, Potion = true }
-- Lasts two hours or more: a flask, whatever it is filed as.
local isFlask
isFlask = function(ctx, item)
  return ctx.findEffect(item, function(effect, spell)
    return (effect.index or 1) < 100 and (spell.duration or 0) >= FLASK_MIN_DURATION
  end) ~= nil
end
-- Every effect is vocabulary the rules know: no aura, a client number the
-- adapter leaves unnamed on purpose, or a name in UPKEEP_AURAS, OTHER_AURAS
-- or RESTORES. The catch-all sets (utility potions, elixirs, flasks) only
-- take such items, so a NEW name still reaches the gate as unclassified.
local knownVocabulary
knownVocabulary = function(ctx, item)
  return ctx.findEffect(item, function(effect)
    local aura = effect.auraType
    if aura == nil or tonumber(aura) ~= nil then
      return false
    end
    return not (M.UPKEEP_AURAS[aura] or M.OTHER_AURAS[aura] or M.RESTORES[aura])
  end) == nil
end
local STONE_KINDS = { SHARPEN = true, WEIGHT = true }
local OIL_KINDS = { WIZARD_OIL = true, MANA_OIL = true, OIL = true }
local OTHER_KIND = { OTHER = true }
local isConjured
isConjured = function(item)
  return item.conjured == true
end
-- A conjured item that restores instantly and is no potion: the warlock's
-- healthstone (HEAL) or the mage's mana gem (ENERGIZE).
local conjuredStone
conjuredStone = function(auraType)
  return function(ctx, item)
    if not (isConjured(item) and item.subclass ~= "Potion" and item.subclass ~= "Food") then
      return nil
    end
    -- Lily Root is flagged conjured too, but shares the potion cooldown.
    local cat = ctx.cooldownCategoryOf(item)
    if cat ~= nil and cat == ctx.potionCategory() then
      return nil
    end
    return instantRestore(auraType)(ctx, item)
  end
end
-- Not a potion, but shares the potion cooldown and restores instantly
-- (Lily Root, Combat Mana Potion). Conjured or not: Lily Root is both.
local onPotionCooldown
onPotionCooldown = function(auraType)
  return function(ctx, item)
    if item.subclass == "Potion" then
      return nil
    end
    local cat = ctx.cooldownCategoryOf(item)
    if not (cat and cat == ctx.potionCategory()) then
      return nil
    end
    return instantRestore(auraType)(ctx, item)
  end
end
local weaponBuff
weaponBuff = function(discriminator)
  return function(ctx, item)
    local pair = ctx.findEffect(item, function(effect)
      return effect.auraType == "ENCHANT_HELD_ITEM"
    end)
    if not (pair) then
      return nil
    end
    if not (discriminator(pair.effect, item)) then
      return nil
    end
    return math.abs(pair.effect.amount or 1)
  end
end
-- A weapon enchant by any effect (54 or 360) of one of `kinds`.
local enchantOf
enchantOf = function(ctx, item, kinds)
  return ctx.findEffect(item, function(effect)
    return (effect.auraType == "ENCHANT_HELD_ITEM" or effect.auraType == "ENCHANT_ITEM_TEMPORARY_2")
      and kinds[effect.enchantKind or "OTHER"] == true
  end)
end
-- SEATED RESTORES: eating is aura 84 and drinking aura 85 (both named here
-- PERIODIC_*), on the use spell or one trigger down (index < 200; Well Fed
-- ticks are 200+). A meal or drink lasts under a minute, is no potion,
-- elixir, flask or scroll (Dreamless Sleep, Mageblood, Minor Evocation), and
-- shares no foreign cooldown: none, the eating one or the drinking one, never
-- the potion's (Green Tea Leaf) or the healthstone's (Razorlash Root).
local NOT_A_MEAL = { Potion = true, Elixir = true, Flask = true, Scroll = true }
-- What else a meal's own spell may carry below the Well Fed band: restores,
-- the trigger scaffolding (no aura, or a periodic trigger 23/42/226/227 the
-- adapter leaves unnamed), a dummy (4), and the Spirit or Stamina a juice or
-- berry gives while seated. Anything else (max health, attack power, haste:
-- Scroll of Overwhelming Power) makes it no meal.
local RESTORES_SEATED = { PERIODIC_HEAL = true, PERIODIC_ENERGIZE = true }
local MEAL_SCAFFOLD = { ["4"] = true, ["23"] = true, ["42"] = true, ["226"] = true, ["227"] = true, MOD_STAT = true }
local drinkCategoryCache = setmetatable({ }, { __mode = "k" })
-- The drinking cooldown: the one most Food-filed mana-only drinks share.
local drinkCategory
drinkCategory = function(ctx)
  if drinkCategoryCache[ctx] ~= nil then
    return drinkCategoryCache[ctx] or nil
  end
  local counts, best, bestN = { }, nil, 0
  for _, it in ipairs(ctx.doc.items or { }) do
    if it.class == "Consumable" and it.subclass == "Food" then
      local cat = ctx.cooldownCategoryOf(it)
      local mana = ctx.findEffect(it, function(e) return e.auraType == "PERIODIC_ENERGIZE" end)
      local health = ctx.findEffect(it, function(e) return e.auraType == "PERIODIC_HEAL" end)
      if cat and mana and not health then
        counts[cat] = (counts[cat] or 0) + 1
        if counts[cat] > bestN then
          best, bestN = cat, counts[cat]
        end
      end
    end
  end
  drinkCategoryCache[ctx] = best or false
  return best
end
local seatedRestore
seatedRestore = function(ctx, item, auraType)
  if NOT_A_MEAL[item.subclass or ""] then
    return nil
  end
  local cat = ctx.cooldownCategoryOf(item)
  if cat ~= nil and cat ~= ctx.dominantCategory("Food") and cat ~= drinkCategory(ctx) then
    return nil
  end
  local pair = ctx.findEffect(item, function(effect)
    return effect.auraType == auraType and (effect.index or 1) < 200
  end)
  if not pair or (pair.spell.duration or 0) >= BUFF_MIN_DURATION then
    return nil
  end
  local foreign = ctx.findEffect(item, function(effect)
    if (effect.index or 1) >= 200 then
      return false
    end
    local aura = effect.auraType
    return not (aura == nil or RESTORES_SEATED[aura] or MEAL_SCAFFOLD[aura])
  end)
  if foreign then
    return nil
  end
  return math.abs(pair.effect.amount or 1)
end
-- AURA BUFFS, verified against Forever 1.60.1.71037 (tools/id-data). A
-- buff of `auraType` on the item's own use spell (index < 100: not a
-- triggered restore or Well Fed tick), split flask / self by duration like
-- statBuff. Food never counts: its stats are Well Fed, which the food sets own.
local auraBuff = function(auraType, kind, miscTest)
  return function(ctx, item)
    if isFood(ctx, item) then
      return nil
    end
    local pair = ctx.findEffect(item, function(effect)
      return effect.auraType == auraType and (effect.index or 1) < 100
        and (miscTest == nil or miscTest(effect.miscValue))
    end)
    if not pair or (pair.spell.duration or 0) < BUFF_MIN_DURATION then
      return nil
    end
    local isFlask = (pair.spell.duration or 0) >= FLASK_MIN_DURATION
    if kind == "flask" and not isFlask then
      return nil
    end
    if kind == "self" and isFlask then
      return nil
    end
    return math.abs(pair.effect.amount or 1)
  end
end
-- Well Fed: a buff the food's periodic trigger applies (index >= 200).
local wellFed = function(auraType, miscTest)
  return function(ctx, item)
    if not isFood(ctx, item) then
      return nil
    end
    local pair = ctx.findEffect(item, function(effect)
      return effect.auraType == auraType and (effect.index or 1) >= 200
        and (miscTest == nil or miscTest(effect.miscValue))
    end)
    return pair and math.abs(pair.effect.amount or 1) or nil
  end
end
-- MOD_DAMAGE_DONE's misc is a school mask: 126 is every magic school, a
-- single bit is one school (4 fire, 16 frost, 32 shadow).
local ALL_MAGIC = function(mask) return mask == 126 or mask == 127 end
local SCHOOL = function(bit) return function(mask) return mask == bit end end
-- Effects an upkeep consumable is made of. An item carrying any of these is
-- never excluded as out of scope: it either matches a set or blocks the gate.
M.UPKEEP_AURAS = {
  PERIODIC_HEAL = true, PERIODIC_ENERGIZE = true, HEAL = true, ENERGIZE = true,
  MOD_STAT = true, MOD_TOTAL_STAT_PERCENTAGE = true, APPLY_AURA = true,
  MOD_ATTACK_POWER = true, MOD_RANGED_ATTACK_POWER = true, MOD_DAMAGE_DONE = true,
  MOD_RESISTANCE = true, MOD_HEALTH_REGEN_IN_COMBAT = true, MOD_INCREASE_HEALTH = true,
  OBS_MOD_HEALTH = true, OBS_MOD_POWER = true, MOD_RESISTANCE_EXCLUSIVE = true,
  MOD_MAX_POWER = true
}
-- Named effects known to have no upkeep set. A raw client number is an aura
-- the adapter deliberately leaves unnamed; a NAME outside both lists is new
-- vocabulary the rules have never seen, so it is never excluded.
M.OTHER_AURAS = {
  PERIODIC_DAMAGE = true, SCHOOL_ABSORB = true, CREATE_ITEM = true, SUMMON = true,
  MOD_SHAPESHIFT = true, MOD_STEALTH = true, TRACK_CREATURES = true, TRACK_RESOURCES = true,
  TRACK_STEALTHED = true, FEIGN_DEATH = true, MOUNTED = true,
  ENCHANT_HELD_ITEM = true, ENCHANT_ITEM_TEMPORARY_2 = true
}
-- Restores in the client's own units: instant, periodic, or a percentage.
local RESTORES = {
  HEAL = true, ENERGIZE = true, PERIODIC_HEAL = true, PERIODIC_ENERGIZE = true,
  OBS_MOD_HEALTH = true, OBS_MOD_POWER = true
}
M.RESTORES = RESTORES
local TRACKED_SCHOOL = { [4] = true, [16] = true, [32] = true, [126] = true, [127] = true }
-- A buff whose kind no upkeep set holds: Spirit, every resistance but armor,
-- max health outside a flask, in-combat health regen, Holy/Nature/physical
-- damage, a stamina flask, or anything shorter than a buff (combat potions).
local untrackedBuff
untrackedBuff = function(effect, spell)
  local aura, duration = effect.auraType, (spell and spell.duration) or 0
  if RESTORES[aura or ""] then
    return false
  end
  if duration < BUFF_MIN_DURATION and M.UPKEEP_AURAS[aura or ""] then
    return true
  end
  local isFlask = duration >= FLASK_MIN_DURATION
  if aura == "MOD_STAT" or aura == "MOD_TOTAL_STAT_PERCENTAGE" then
    return effect.statType == "SPIRIT" or effect.statType == "ALL" or (effect.statType == "STAMINA" and isFlask)
  end
  if aura == "MOD_RESISTANCE" or aura == "MOD_RESISTANCE_EXCLUSIVE" then
    return effect.statType ~= "ARMOR"
  end
  if aura == "MOD_INCREASE_HEALTH" then
    return not isFlask
  end
  if aura == "MOD_HEALTH_REGEN_IN_COMBAT" then
    return true
  end
  if aura == "MOD_DAMAGE_DONE" then
    return not TRACKED_SCHOOL[effect.miscValue or -1]
  end
  return false
end
local knownIrrelevant
knownIrrelevant = function(effect)
  local aura = effect.auraType
  if aura == nil or tonumber(aura) ~= nil then
    return true
  end
  if M.UPKEEP_AURAS[aura] then
    return false
  end
  if aura == "ENCHANT_HELD_ITEM" then
    return (effect.enchantKind or "OTHER") == "OTHER"
  end
  return M.OTHER_AURAS[aura] == true
end
local unsupported
unsupported = function(reason)
  return {
    unsupported = reason
  }
end
M.scope = function(item)
  return item.class == "Consumable"
end
-- Deprecated, test and placeholder items are in no set (classify.lua drops
-- them before set matching).
local junk = dofile("tools/itemtable/junk.lua")
M.junk = junk.isJunk
M.junkReason = junk.REASON
M.sets = {
  ["Consumable.Buff.Agility.Flask"] = {
    predicate = statBuff("AGILITY", "flask")
  },
  ["Consumable.Buff.Agility.Self"] = {
    predicate = statBuff("AGILITY", "self")
  },
  ["Consumable.Buff.Intellect.Flask"] = {
    predicate = statBuff("INTELLECT", "flask")
  },
  ["Consumable.Buff.Intellect.Self"] = {
    predicate = statBuff("INTELLECT", "self")
  },
  ["Consumable.Buff.Strength.Flask"] = {
    predicate = statBuff("STRENGTH", "flask")
  },
  ["Consumable.Buff.Strength.Self"] = {
    predicate = statBuff("STRENGTH", "self")
  },
  ["Consumable.Buff.Stamina.Self"] = {
    predicate = statBuff("STAMINA", "self")
  },
  ["Consumable.Buff.Health.Flask"] = {
    predicate = auraBuff("MOD_INCREASE_HEALTH", "flask")
  },
  ["Consumable.Buff.Regen Mana.Flask"] = {
    predicate = function(ctx, item)
      return auraBuff("PERIODIC_ENERGIZE", "flask")(ctx, item)
        or auraBuff("MOD_MAX_POWER", "flask", function(misc) return (misc or 0) == 0 end)(ctx, item)
    end
  },
  ["Consumable.Buff.Regen Mana.Self"] = {
    predicate = auraBuff("PERIODIC_ENERGIZE", "self")
  },
  ["Consumable.Buff.Armor.Self"] = {
    predicate = statBuff("ARMOR", "self")
  },
  ["Consumable.Buff.Agility.Target"] = unsupported("model has no targeting data"),
  ["Consumable.Buff.Armor.Target"] = unsupported("model has no targeting data"),
  ["Consumable.Buff.Intellect.Target"] = unsupported("model has no targeting data"),
  ["Consumable.Buff.Stamina.Target"] = unsupported("model has no targeting data"),
  ["Consumable.Buff.Strength.Target"] = unsupported("model has no targeting data"),
  ["Consumable.Buff.Attack Power.Flask"] = {
    predicate = auraBuff("MOD_ATTACK_POWER", "flask")
  },
  ["Consumable.Buff.Attack Power.Self"] = {
    predicate = auraBuff("MOD_ATTACK_POWER", "self")
  },
  ["Consumable.Buff.Spell Damage.Flask"] = {
    predicate = auraBuff("MOD_DAMAGE_DONE", "flask", ALL_MAGIC)
  },
  ["Consumable.Buff.Spell Damage.Self"] = {
    predicate = auraBuff("MOD_DAMAGE_DONE", "self", ALL_MAGIC)
  },
  ["Consumable.Buff.Fire Power"] = {
    predicate = auraBuff("MOD_DAMAGE_DONE", nil, SCHOOL(4))
  },
  ["Consumable.Buff.Frost Power"] = {
    predicate = auraBuff("MOD_DAMAGE_DONE", nil, SCHOOL(16))
  },
  ["Consumable.Buff.Shadow Power"] = {
    predicate = auraBuff("MOD_DAMAGE_DONE", nil, SCHOOL(32))
  },
  ["Consumable.Food.Buff.Agility"] = {
    predicate = foodBuff("AGILITY")
  },
  ["Consumable.Food.Buff.Intellect"] = {
    predicate = foodBuff("INTELLECT")
  },
  ["Consumable.Food.Buff.Spirit"] = {
    predicate = foodBuff("SPIRIT")
  },
  ["Consumable.Food.Buff.Stamina"] = {
    predicate = foodBuff("STAMINA")
  },
  ["Consumable.Food.Buff.Strength"] = {
    predicate = foodBuff("STRENGTH")
  },
  ["Consumable.Food.Buff.Attack Power"] = {
    predicate = wellFed("MOD_ATTACK_POWER")
  },
  ["Consumable.Food.Buff.Spell Damage"] = {
    predicate = wellFed("MOD_DAMAGE_DONE", ALL_MAGIC)
  },
  ["Consumable.Food.Buff.HP Regen"] = {
    predicate = wellFed("MOD_HEALTH_REGEN_IN_COMBAT")
  },
  -- Aura 85 restores mana while seated (the drink) AND is the mp5 Well Fed
  -- buff; the band (>= 200) is what tells them apart.
  ["Consumable.Food.Buff.Mana Regen"] = {
    predicate = wellFed("PERIODIC_ENERGIZE")
  },
  ["Consumable.Food.Edible.Basic.Conjured"] = {
    predicate = function(ctx, item)
      if not (isFood(ctx, item)) then
        return nil
      end
      if not (isConjured(item)) then
        return nil
      end
      return restores("PERIODIC_HEAL")(ctx, item)
    end
  },
  ["Consumable.Food.Edible.Basic.Non-Conjured"] = {
    predicate = function(ctx, item)
      if not (isFood(ctx, item)) then
        return nil
      end
      if isConjured(item) then
        return nil
      end
      return restores("PERIODIC_HEAL")(ctx, item)
    end
  },
  ["Consumable.Water.Conjured"] = {
    predicate = function(ctx, item)
      if not (isConjured(item)) then
        return nil
      end
      return seatedRestore(ctx, item, "PERIODIC_ENERGIZE")
    end
  },
  ["Consumable.Water.Basic"] = {
    predicate = function(ctx, item)
      if isConjured(item) then
        return nil
      end
      return seatedRestore(ctx, item, "PERIODIC_ENERGIZE")
    end
  },
  -- Eats and drinks at once (rations, manna biscuits, Senggin Root). Also in
  -- the food and water sets; this one is for whoever wants both bars back.
  -- Value: the health restored.
  ["Consumable.Drink.Refreshment"] = {
    predicate = function(ctx, item)
      if not (seatedRestore(ctx, item, "PERIODIC_ENERGIZE")) then
        return nil
      end
      return seatedRestore(ctx, item, "PERIODIC_HEAL")
    end
  },
  ["Consumable.Potion.Recovery.Healing.Basic"] = {
    predicate = potion("HEAL")
  },
  ["Consumable.Potion.Recovery.Mana.Basic"] = {
    predicate = potion("ENERGIZE", POWER_MANA)
  },
  ["Consumable.Potion.Recovery.Rage"] = {
    predicate = potion("ENERGIZE", POWER_RAGE)
  },
  -- Health and mana in one gulp (Rejuvenation, Wildvine). Also in the healing
  -- and mana sets. Value: the health restored.
  ["Consumable.Potion.Recovery.Rejuvenation"] = {
    predicate = function(ctx, item)
      if not (potion("ENERGIZE", POWER_MANA)(ctx, item)) then
        return nil
      end
      return potion("HEAL")(ctx, item)
    end
  },
  -- Every potion that restores nothing at once: speed, free action,
  -- protection, invisibility, invulnerability, cures (Effect 38), Forever's
  -- combat potions, Dreamless Sleep. Value: the tier.
  ["Consumable.Potion.Utility"] = {
    predicate = function(ctx, item)
      if not (isPotion(ctx, item) and knownVocabulary(ctx, item)) then
        return nil
      end
      if ctx.findEffect(item, function(effect)
        return effect.auraType == "HEAL" or effect.auraType == "ENERGIZE"
      end) then
        return nil
      end
      if not (ctx.findEffect(item, function(effect)
        return effect.auraType ~= nil or effect.effect == DISPEL
      end)) then
        return nil
      end
      return tierOf(item)
    end
  },
  -- Battle and guardian elixirs, draughts included; flasks are their own.
  -- Value: the tier.
  ["Consumable.Elixir"] = {
    predicate = function(ctx, item)
      -- On the potion cooldown it is a potion, whatever it is filed as
      -- (Potion of Predatory Senses): Potion.Utility holds it.
      if not (actsAs(ctx, item, "Elixir")) or NOT_AN_ELIXIR[item.subclass or ""] or isPotion(ctx, item) then
        return nil
      end
      if ctx.hasNoEffect(item) or isFlask(ctx, item) or not knownVocabulary(ctx, item) then
        return nil
      end
      return tierOf(item)
    end
  },
  ["Consumable.Flask"] = {
    predicate = function(ctx, item)
      if not (knownVocabulary(ctx, item)) then
        return nil
      end
      if item.subclass == "Flask" or (actsAs(ctx, item, "Elixir") and isFlask(ctx, item)) then
        return tierOf(item)
      end
      return nil
    end
  },
  -- Scroll of Agility/Intellect/Protection/Spirit/Stamina/Strength I-IV.
  -- Value: the stat or armor given.
  ["Consumable.Scroll.Stat"] = {
    predicate = function(ctx, item)
      if item.subclass ~= "Scroll" or ctx.findEffect(item, function(e) return e.auraType == "SUMMON" end) then
        return nil
      end
      local pair = ctx.findEffect(item, function(effect, spell)
        return (effect.index or 1) < 100 and (spell.duration or 0) >= BUFF_MIN_DURATION
          and (effect.auraType == "MOD_STAT" or (STAT_AURAS[effect.auraType or ""] and effect.statType == "ARMOR"))
      end)
      return pair and math.abs(pair.effect.amount or 1) or nil
    end
  },
  -- A mage's rune scroll ("Scroll: KWYJIBO"), read with Comprehension: the
  -- item has no use of its own, so its subclass and name are all there is.
  ["Consumable.Scroll.Rune"] = {
    predicate = function(ctx, item)
      if item.subclass == "Scroll" and ctx.hasNoEffect(item) and (item.name or ""):match("^Scroll: ") then
        return 1
      end
      return nil
    end
  },
  -- Scroll of Imbue ...: a temporary weapon enchant (Effect 360) read off a
  -- scroll. Value: the tier.
  ["Consumable.Scroll.Imbue"] = {
    predicate = function(ctx, item)
      if item.subclass == "Scroll" and ctx.findEffect(item, function(e) return e.auraType == "ENCHANT_ITEM_TEMPORARY_2" end) then
        return weaponTierOf(item)
      end
      return nil
    end
  },
  ["Consumable.Bandage.Basic"] = {
    predicate = function(ctx, item)
      if not (actsAs(ctx, item, "Bandage")) then
        return nil
      end
      local amount = instantRestore("HEAL")(ctx, item)
      return amount or restores("PERIODIC_HEAL")(ctx, item)
    end
  },
  ["Consumable.Cooldown.Potion.Health.Basic"] = {
    predicate = onPotionCooldown("HEAL")
  },
  ["Consumable.Cooldown.Potion.Mana.Basic"] = {
    predicate = onPotionCooldown("ENERGIZE")
  },
  ["Consumable.Cooldown.Stone.Health.Warlock"] = {
    predicate = conjuredStone("HEAL")
  },
  ["Consumable.Cooldown.Stone.Mana.Mana Stone"] = {
    predicate = conjuredStone("ENERGIZE")
  },
  ["Consumable.Weapon Buff.Stone.Sharpening Stone"] = {
    predicate = weaponBuff(function(effect)
      return effect.enchantKind == "SHARPEN"
    end)
  },
  ["Consumable.Weapon Buff.Stone.Weight Stone"] = {
    predicate = weaponBuff(function(effect)
      return effect.enchantKind == "WEIGHT"
    end)
  },
  ["Consumable.Weapon Buff.Oil.Wizard"] = {
    predicate = weaponBuff(function(effect)
      return effect.enchantKind == "WIZARD_OIL"
    end)
  },
  ["Consumable.Weapon Buff.Oil.Mana"] = {
    predicate = weaponBuff(function(effect)
      return effect.enchantKind == "MANA_OIL"
    end)
  },
  -- Every stone and every oil, whatever it adds. The enchant names the
  -- plain ones; a special stone's enchant is its bonus ("Critical +2%",
  -- "+100 Attack Power vs Undead"), so the item's own name says what it is.
  -- Value: the tier.
  ["Consumable.Weapon Buff.Stone"] = {
    predicate = function(ctx, item)
      if enchantOf(ctx, item, STONE_KINDS) then
        return weaponTierOf(item)
      end
      local name = item.name or ""
      if enchantOf(ctx, item, OTHER_KIND) and (name:match("Sharpening Stone$") or name:match("Weightstone$")) then
        return weaponTierOf(item)
      end
      return nil
    end
  },
  ["Consumable.Weapon Buff.Oil"] = {
    predicate = function(ctx, item)
      if enchantOf(ctx, item, OIL_KINDS) then
        return weaponTierOf(item)
      end
      if enchantOf(ctx, item, OTHER_KIND) and (item.name or ""):match(" Oil$") then
        return weaponTierOf(item)
      end
      return nil
    end
  },
  -- Rogue poisons, Effect 360 (classic) or 54 (Sebacious, Numbing, Atrophic).
  -- Value: the tier.
  ["Consumable.Weapon Buff.Poison"] = {
    predicate = function(ctx, item)
      if enchantOf(ctx, item, { POISON = true }) then
        return weaponTierOf(item)
      end
      return nil
    end
  },
  -- Fishing lures on the rod. Value: the fishing skill added.
  ["Consumable.Weapon Buff.Lure"] = {
    predicate = function(ctx, item)
      local pair = enchantOf(ctx, item, { LURE = true })
      return pair and math.max(1, pair.effect.amount or 0) or nil
    end
  }
}
M.exclusions = {
  {
    reason = "no use effect: nothing to classify",
    match = function(ctx, item)
      return ctx.hasNoEffect(item)
    end
  },
  {
    reason = "use effect has no recognised aura",
    match = function(ctx, item)
      return #ctx.effectsOf(item) == 0
    end
  },
  -- SCOPE: the sets above are what idUpkeep and idOPieRings ask for (food,
  -- water, potions, bandages, stones, elixirs/flasks, scrolls, weapon stones,
  -- oils, poisons and lures). The categories
  -- below have no set because nothing consumes them; each is excluded by what
  -- the item DOES, never by its id. An item with any upkeep-relevant effect
  -- is never excluded by these, so a real miss still blocks the gate; the
  -- last three name the upkeep-shaped kinds that have no set, one by one.
  {
    reason = "gear or weapon enchant with no set (engraving runes, shield coatings)",
    match = function(ctx, item)
      return ctx.findEffect(item, function(effect)
        return effect.auraType == "ENCHANT_HELD_ITEM" and (effect.enchantKind or "OTHER") == "OTHER"
      end) ~= nil and ctx.findEffect(item, function(effect)
        return M.UPKEEP_AURAS[effect.auraType or ""] == true
      end) == nil
    end
  },
  {
    reason = "permanent item enhancement (armor kits, weapon chains, scopes)",
    match = function(ctx, item)
      return item.subclass == "Item Enhancement"
    end
  },
  {
    reason = "explosive or engineering device",
    match = function(ctx, item)
      return item.subclass == "Explosives"
    end
  },
  {
    reason = "use effect neither restores, buffs a stat nor enchants a weapon",
    match = function(ctx, item)
      return ctx.findEffect(item, function(effect)
        return not knownIrrelevant(effect)
      end) == nil
    end
  },
  {
    reason = "buff of a kind no upkeep set holds (Spirit, resistances, Fortitude, Troll's Blood, Holy/Nature damage, stamina flasks, combat potions)",
    match = function(ctx, item)
      local sawBuff = false
      local other = ctx.findEffect(item, function(effect, spell)
        if untrackedBuff(effect, spell) then
          sawBuff = true
          return false
        end
        return not knownIrrelevant(effect)
      end)
      return sawBuff and other == nil
    end
  },
  {
    reason = "restores a percentage, which no amount-ranked set can hold (Harvest Festival food, candy)",
    match = function(ctx, item)
      local sawPercent = false
      local other = ctx.findEffect(item, function(effect, spell)
        if effect.auraType == "OBS_MOD_HEALTH" or effect.auraType == "OBS_MOD_POWER" then
          sawPercent = true
          return false
        end
        return not (knownIrrelevant(effect) or untrackedBuff(effect, spell))
      end)
      return sawPercent and other == nil
    end
  },
  {
    reason = "restore that is no food, drink, bandage, potion or conjured stone (Whipper Root, Night Dragon's Breath, Thistle Tea, Restoring Balm)",
    match = function(ctx, item)
      if isConjured(item) or item.subclass == "Potion" or actsAs(ctx, item, "Bandage") then
        return false
      end
      local cat = ctx.cooldownCategoryOf(item)
      if cat ~= nil and cat == ctx.potionCategory() then
        return false
      end
      return ctx.findEffect(item, function(effect)
        -- Eating and drinking are periodic: those stay the food sets' to
        -- claim. An instant restore filed as Food is not a meal.
        if effect.auraType == "PERIODIC_HEAL" or effect.auraType == "PERIODIC_ENERGIZE" then
          return not isFood(ctx, item)
        end
        return RESTORES[effect.auraType or ""] == true
      end) ~= nil
    end
  }
}
M.overrides = { }
return M
