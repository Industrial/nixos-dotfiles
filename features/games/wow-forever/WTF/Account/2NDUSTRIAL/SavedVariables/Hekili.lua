
HekiliDB = {
["namespaces"] = {
},
["profileKeys"] = {
["Banknspank Saladfingers"] = "Default",
["Derpnschmerp Gorkndork"] = "Default",
["Derpnschmerp Tanknspank"] = "Default",
},
["profiles"] = {
["Default"] = {
["displays"] = {
["Interrupts"] = {
["y"] = -85,
},
["Cooldowns"] = {
["y"] = -140,
},
["Primary"] = {
["y"] = -30,
},
["AOE"] = {
["y"] = -85,
},
["Defensives"] = {
["y"] = -85,
},
},
["specChoice"] = {
["Derpnschmerp-"] = {
["last"] = 1,
},
["Banknspank-"] = {
},
},
["specs"] = {
[100031] = {
["settings"] = {
["healing_potion_health"] = 25,
["healthstone_health"] = 30,
["deterrence_health"] = 35,
},
},
[100081] = {
["settings"] = {
["healing_potion_health"] = 25,
["ice_block_health"] = 15,
["healthstone_health"] = 30,
},
},
[100022] = {
["settings"] = {
["stoneform_health"] = 50,
["healthstone_health"] = 30,
["healing_potion_health"] = 25,
["divine_shield_health"] = 20,
["lay_on_hands_health"] = 15,
},
},
[100032] = {
["settings"] = {
["healing_potion_health"] = 25,
["healthstone_health"] = 30,
["deterrence_health"] = 35,
},
},
},
["notifications"] = {
["y"] = 150,
},
["packs"] = {
["Frost (wowsims.com)"] = {
["builtIn"] = true,
["date"] = 20261123000,
["author"] = "Hekili (Forever)",
["desc"] = "Frost (wowsims.com): the wowsims/forever default APL for Frost (ui/specs/mage/dps/apls/frost.apl.json), translated to this addon's keys. Data: wowsims/forever (MIT, https://github.com/wowsims/forever) at ab0f00e4fc83.",
["lists"] = {
["aoe"] = {
{
["enabled"] = true,
["action"] = "cone_of_cold",
["criteria"] = "buff.fingers_of_frost.stack>=1",
["focus"] = 1,
},
{
["enabled"] = true,
["action"] = "ice_lance",
["criteria"] = "buff.fingers_of_frost.stack>=1",
["focus"] = 1,
},
{
["use_off_gcd"] = 1,
["action"] = "cold_snap",
["criteria"] = "(!action.cone_of_cold.known||cooldown.cone_of_cold.remains>=5)",
["enabled"] = true,
},
{
["enabled"] = true,
["action"] = "ice_barrier",
["criteria"] = "!buff.ice_barrier.up",
["focus"] = 2,
},
{
["enabled"] = true,
["action"] = "blizzard",
},
},
["default"] = {
{
["enabled"] = true,
["action"] = "ice_block",
["criteria"] = "health.known&health.pct<=settings.ice_block_health",
},
{
["use_off_gcd"] = 1,
["action"] = "healthstone",
["criteria"] = "health.known&health.pct<=settings.healthstone_health",
["enabled"] = true,
},
{
["use_off_gcd"] = 1,
["action"] = "healing_potion",
["criteria"] = "health.known&health.pct<=settings.healing_potion_health",
["enabled"] = true,
},
{
["enabled"] = true,
["action"] = "call_action_list",
["criteria"] = "mana.pct_lo<=5",
["list_name"] = "mana_tools",
},
{
["use_off_gcd"] = 1,
["action"] = "eureka",
["criteria"] = "buff.fingers_of_frost.up",
["enabled"] = true,
},
{
["use_off_gcd"] = 1,
["action"] = "blood_fury",
["criteria"] = "buff.fingers_of_frost.up",
["enabled"] = true,
},
{
["use_off_gcd"] = 1,
["action"] = "berserking",
["criteria"] = "buff.fingers_of_frost.up",
["enabled"] = true,
},
{
["use_off_gcd"] = 1,
["action"] = "robe_of_the_archmage",
["criteria"] = "buff.fingers_of_frost.up",
["enabled"] = true,
},
{
["use_off_gcd"] = 1,
["action"] = "use_items",
["criteria"] = "buff.fingers_of_frost.up",
["enabled"] = true,
},
{
["use_off_gcd"] = 1,
["action"] = "mana_gem",
["criteria"] = "buff.fingers_of_frost.up",
["enabled"] = true,
},
{
["enabled"] = true,
["action"] = "call_action_list",
["criteria"] = "active_enemies>=3",
["list_name"] = "aoe",
},
{
["use_off_gcd"] = 1,
["action"] = "cold_snap",
["criteria"] = "(!action.cone_of_cold.known||cooldown.cone_of_cold.remains>=7)",
["enabled"] = true,
},
{
["enabled"] = true,
["action"] = "cone_of_cold",
["criteria"] = "debuff.winters_chill.stack=5",
["focus"] = 1,
},
{
["enabled"] = true,
["action"] = "ice_lance",
["criteria"] = "(buff.fingers_of_frost.stack=1&(!action.frostbolt.known||action.frostbolt.executing))",
["focus"] = 1,
},
{
["enabled"] = true,
["action"] = "ice_barrier",
["criteria"] = "buff.frigid_power.remains<=3",
["focus"] = 2,
},
{
["enabled"] = true,
["action"] = "frostbolt",
},
},
["mana_tools"] = {
{
["enabled"] = true,
["action"] = "read_ley_line",
},
{
["interrupt_if"] = "mana.pct_lo>=99",
["action"] = "evocation",
["enabled"] = true,
},
},
["precombat"] = {
{
["enabled"] = true,
["action"] = "ice_barrier",
["criteria"] = "!buff.ice_barrier.up",
},
{
["enabled"] = true,
["action"] = "frostbolt",
},
},
},
["version"] = 20261123000,
["profile"] = "actions.precombat=ice_barrier,if=!buff.ice_barrier.up\nactions.precombat+=/frostbolt\nactions=ice_block,if=health.known&health.pct<=settings.ice_block_health\nactions+=/healthstone,use_off_gcd=1,if=health.known&health.pct<=settings.healthstone_health\nactions+=/healing_potion,use_off_gcd=1,if=health.known&health.pct<=settings.healing_potion_health\nactions+=/call_action_list,name=mana_tools,if=mana.pct_lo<=5\nactions+=/eureka,use_off_gcd=1,if=buff.fingers_of_frost.up\nactions+=/blood_fury,use_off_gcd=1,if=buff.fingers_of_frost.up\nactions+=/berserking,use_off_gcd=1,if=buff.fingers_of_frost.up\nactions+=/robe_of_the_archmage,use_off_gcd=1,if=buff.fingers_of_frost.up\nactions+=/use_items,use_off_gcd=1,if=buff.fingers_of_frost.up\nactions+=/mana_gem,use_off_gcd=1,if=buff.fingers_of_frost.up\nactions+=/call_action_list,name=aoe,if=active_enemies>=3\nactions+=/cold_snap,use_off_gcd=1,if=(!action.cone_of_cold.known|cooldown.cone_of_cold.remains>=7)\nactions+=/cone_of_cold,focus=1,if=debuff.winters_chill.stack=5\nactions+=/ice_lance,focus=1,if=(buff.fingers_of_frost.stack=1&(!action.frostbolt.known|action.frostbolt.executing))\nactions+=/ice_barrier,focus=2,if=buff.frigid_power.remains<=3\nactions+=/frostbolt\nactions.mana_tools=read_ley_line\nactions.mana_tools+=/evocation,interrupt_if=mana.pct_lo>=99\nactions.aoe=cone_of_cold,focus=1,if=buff.fingers_of_frost.stack>=1\nactions.aoe+=/ice_lance,focus=1,if=buff.fingers_of_frost.stack>=1\nactions.aoe+=/cold_snap,use_off_gcd=1,if=(!action.cone_of_cold.known|cooldown.cone_of_cold.remains>=5)\nactions.aoe+=/ice_barrier,focus=2,if=!buff.ice_barrier.up\nactions.aoe+=/blizzard\n",
["spec"] = 100083,
},
["Fire (wowsims.com)"] = {
["builtIn"] = true,
["date"] = 20261123000,
["author"] = "Hekili (Forever)",
["desc"] = "Fire (wowsims.com): the wowsims/forever default APL for Fire (ui/specs/mage/dps/apls/deepFire.apl.json), translated to this addon's keys. Data: wowsims/forever (MIT, https://github.com/wowsims/forever) at ab0f00e4fc83.",
["lists"] = {
["evocation"] = {
{
["enabled"] = true,
["action"] = "read_ley_line",
["criteria"] = "(!buff.energized.up&action.read_ley_line.known)",
},
{
["interrupt_if"] = "mana.pct_lo>=99",
["action"] = "evocation",
["criteria"] = "((action.read_ley_line.known&prev.1.read_ley_line)||(!action.read_ley_line.known&(!buff.energized.up&action.read_ley_line.known)))&!buff.energized.up",
["enabled"] = true,
},
{
["interrupt_if"] = "mana.pct_lo>=99",
["action"] = "evocation",
["criteria"] = "(!action.read_ley_line.known||(action.read_ley_line.known&!cooldown.read_ley_line.ready)||buff.energized.up)",
["enabled"] = true,
},
},
["default"] = {
{
["enabled"] = true,
["action"] = "ice_block",
["criteria"] = "health.known&health.pct<=settings.ice_block_health",
},
{
["use_off_gcd"] = 1,
["action"] = "healthstone",
["criteria"] = "health.known&health.pct<=settings.healthstone_health",
["enabled"] = true,
},
{
["use_off_gcd"] = 1,
["action"] = "healing_potion",
["criteria"] = "health.known&health.pct<=settings.healing_potion_health",
["enabled"] = true,
},
{
["enabled"] = true,
["action"] = "call_action_list",
["criteria"] = "(!action.pyroblast.known||mana.lo<action.pyroblast.cost)",
["list_name"] = "evocation",
},
{
["enabled"] = true,
["action"] = "pyroblast",
["criteria"] = "(buff.heating_up.stack=3&!action.pyroblast.executing)",
["focus"] = 1,
},
{
["enabled"] = true,
["action"] = "fire_blast",
},
{
["enabled"] = true,
["action"] = "scorch",
["criteria"] = "((debuff.fire_vulnerability.stack<5||debuff.fire_vulnerability.remains<5)&(debuff.fire_vulnerability.stack<4||!action.scorch.executing))",
["focus"] = 2,
},
{
["use_off_gcd"] = 1,
["action"] = "eureka",
["criteria"] = "debuff.fire_vulnerability.stack=5",
["enabled"] = true,
},
{
["use_off_gcd"] = 1,
["action"] = "blood_fury",
["criteria"] = "debuff.fire_vulnerability.stack=5",
["enabled"] = true,
},
{
["use_off_gcd"] = 1,
["action"] = "berserking",
["criteria"] = "debuff.fire_vulnerability.stack=5",
["enabled"] = true,
},
{
["use_off_gcd"] = 1,
["action"] = "robe_of_the_archmage",
["criteria"] = "debuff.fire_vulnerability.stack=5",
["enabled"] = true,
},
{
["use_off_gcd"] = 1,
["action"] = "use_items",
["criteria"] = "debuff.fire_vulnerability.stack=5",
["enabled"] = true,
},
{
["use_off_gcd"] = 1,
["action"] = "combustion",
["criteria"] = "debuff.fire_vulnerability.stack=5",
["enabled"] = true,
},
{
["use_off_gcd"] = 1,
["action"] = "mana_gem",
["criteria"] = "debuff.fire_vulnerability.stack=5",
["enabled"] = true,
},
{
["enabled"] = true,
["action"] = "arcane_blast",
["criteria"] = "((!buff.arcane_blast.up||buff.arcane_blast.remains<action.arcane_blast.cast)&!action.arcane_blast.executing)",
},
{
["enabled"] = true,
["action"] = "arcane_missiles",
["criteria"] = "buff.missile_barrage.up",
["focus"] = 1,
},
{
["enabled"] = true,
["action"] = "fireball",
["criteria"] = "(!action.fire_blast.known||cooldown.fire_blast.remains>=action.fireball.cast)",
},
{
["enabled"] = true,
["action"] = "scorch",
},
},
["precombat"] = {
{
["enabled"] = true,
["action"] = "pyroblast",
},
},
},
["version"] = 20261123000,
["profile"] = "actions.precombat=pyroblast\nactions=ice_block,if=health.known&health.pct<=settings.ice_block_health\nactions+=/healthstone,use_off_gcd=1,if=health.known&health.pct<=settings.healthstone_health\nactions+=/healing_potion,use_off_gcd=1,if=health.known&health.pct<=settings.healing_potion_health\nactions+=/call_action_list,name=evocation,if=(!action.pyroblast.known|mana.lo<action.pyroblast.cost)\nactions+=/pyroblast,focus=1,if=(buff.heating_up.stack=3&!action.pyroblast.executing)\nactions+=/fire_blast\nactions+=/scorch,focus=2,if=((debuff.fire_vulnerability.stack<5|debuff.fire_vulnerability.remains<5)&(debuff.fire_vulnerability.stack<4|!action.scorch.executing))\nactions+=/eureka,use_off_gcd=1,if=debuff.fire_vulnerability.stack=5\nactions+=/blood_fury,use_off_gcd=1,if=debuff.fire_vulnerability.stack=5\nactions+=/berserking,use_off_gcd=1,if=debuff.fire_vulnerability.stack=5\nactions+=/robe_of_the_archmage,use_off_gcd=1,if=debuff.fire_vulnerability.stack=5\nactions+=/use_items,use_off_gcd=1,if=debuff.fire_vulnerability.stack=5\nactions+=/combustion,use_off_gcd=1,if=debuff.fire_vulnerability.stack=5\nactions+=/mana_gem,use_off_gcd=1,if=debuff.fire_vulnerability.stack=5\nactions+=/arcane_blast,if=((!buff.arcane_blast.up|buff.arcane_blast.remains<action.arcane_blast.cast)&!action.arcane_blast.executing)\nactions+=/arcane_missiles,focus=1,if=buff.missile_barrage.up\nactions+=/fireball,if=(!action.fire_blast.known|cooldown.fire_blast.remains>=action.fireball.cast)\nactions+=/scorch\nactions.evocation=read_ley_line,if=(!buff.energized.up&action.read_ley_line.known)\nactions.evocation+=/evocation,interrupt_if=mana.pct_lo>=99,if=((action.read_ley_line.known&prev.1.read_ley_line)|(!action.read_ley_line.known&(!buff.energized.up&action.read_ley_line.known)))&!buff.energized.up\nactions.evocation+=/evocation,interrupt_if=mana.pct_lo>=99,if=(!action.read_ley_line.known|(action.read_ley_line.known&!cooldown.read_ley_line.ready)|buff.energized.up)\n",
["spec"] = 100082,
},
["Arcane (wowsims.com)"] = {
["builtIn"] = true,
["date"] = 20261123000,
["author"] = "Hekili (Forever)",
["desc"] = "Arcane (wowsims.com): the wowsims/forever default APL for Arcane (ui/specs/mage/dps/apls/arcane.apl.json), translated to this addon's keys. Data: wowsims/forever (MIT, https://github.com/wowsims/forever) at ab0f00e4fc83.",
["lists"] = {
["evocation"] = {
{
["enabled"] = true,
["action"] = "read_ley_line",
["criteria"] = "(!buff.energized.up&action.read_ley_line.known)",
},
{
["interrupt_if"] = "mana.pct_lo>=99",
["action"] = "evocation",
["criteria"] = "((action.read_ley_line.known&prev.1.read_ley_line)||(!action.read_ley_line.known&(!buff.energized.up&action.read_ley_line.known)))&!buff.energized.up",
["enabled"] = true,
},
{
["interrupt_if"] = "mana.pct_lo>=99",
["action"] = "evocation",
["criteria"] = "(!action.read_ley_line.known||(action.read_ley_line.known&!cooldown.read_ley_line.ready)||buff.energized.up)",
["enabled"] = true,
},
},
["default"] = {
{
["enabled"] = true,
["action"] = "ice_block",
["criteria"] = "health.known&health.pct<=settings.ice_block_health",
},
{
["use_off_gcd"] = 1,
["action"] = "healthstone",
["criteria"] = "health.known&health.pct<=settings.healthstone_health",
["enabled"] = true,
},
{
["use_off_gcd"] = 1,
["action"] = "healing_potion",
["criteria"] = "health.known&health.pct<=settings.healing_potion_health",
["enabled"] = true,
},
{
["enabled"] = true,
["action"] = "call_action_list",
["criteria"] = "mana.pct_lo<=10",
["list_name"] = "evocation",
},
{
["use_off_gcd"] = 1,
["action"] = "eureka",
["criteria"] = "(buff.missile_barrage.up||(action.arcane_wrath.known&cooldown.arcane_wrath.ready))",
["enabled"] = true,
},
{
["use_off_gcd"] = 1,
["action"] = "blood_fury",
["criteria"] = "(buff.missile_barrage.up||(action.arcane_wrath.known&cooldown.arcane_wrath.ready))",
["enabled"] = true,
},
{
["use_off_gcd"] = 1,
["action"] = "berserking",
["criteria"] = "(buff.missile_barrage.up||(action.arcane_wrath.known&cooldown.arcane_wrath.ready))",
["enabled"] = true,
},
{
["use_off_gcd"] = 1,
["action"] = "robe_of_the_archmage",
["criteria"] = "(buff.missile_barrage.up||(action.arcane_wrath.known&cooldown.arcane_wrath.ready))",
["enabled"] = true,
},
{
["use_off_gcd"] = 1,
["action"] = "use_items",
["criteria"] = "(buff.missile_barrage.up||(action.arcane_wrath.known&cooldown.arcane_wrath.ready))",
["enabled"] = true,
},
{
["use_off_gcd"] = 1,
["action"] = "arcane_power",
["criteria"] = "(buff.missile_barrage.up||(action.arcane_wrath.known&cooldown.arcane_wrath.ready))",
["enabled"] = true,
},
{
["use_off_gcd"] = 1,
["action"] = "mana_gem",
["criteria"] = "(buff.missile_barrage.up||(action.arcane_wrath.known&cooldown.arcane_wrath.ready))",
["enabled"] = true,
},
{
["enabled"] = true,
["action"] = "arcane_missiles",
["criteria"] = "buff.missile_barrage.up",
["focus"] = 1,
},
{
["use_off_gcd"] = 1,
["action"] = "presence_of_mind",
["criteria"] = "(!action.arcane_wrath.known||cooldown.arcane_wrath.ready)",
["enabled"] = true,
},
{
["enabled"] = true,
["action"] = "arcane_wrath",
["criteria"] = "((action.presence_of_mind.known&prev.1.presence_of_mind)||(!action.presence_of_mind.known&(!action.arcane_wrath.known||cooldown.arcane_wrath.ready)))&(!action.arcane_wrath.known||cooldown.arcane_wrath.ready)",
},
{
["enabled"] = true,
["action"] = "arcane_wrath",
},
{
["enabled"] = true,
["action"] = "fire_blast",
},
{
["enabled"] = true,
["action"] = "arcane_blast",
},
{
["enabled"] = true,
["action"] = "frostbolt",
["criteria"] = "!talent.arcane_instability.enabled",
},
},
["precombat"] = {
{
["enabled"] = true,
["action"] = "read_ley_line",
},
{
["enabled"] = true,
["action"] = "arcane_wrath",
},
},
},
["version"] = 20261123000,
["profile"] = "actions.precombat=read_ley_line\nactions.precombat+=/arcane_wrath\nactions=ice_block,if=health.known&health.pct<=settings.ice_block_health\nactions+=/healthstone,use_off_gcd=1,if=health.known&health.pct<=settings.healthstone_health\nactions+=/healing_potion,use_off_gcd=1,if=health.known&health.pct<=settings.healing_potion_health\nactions+=/call_action_list,name=evocation,if=mana.pct_lo<=10\nactions+=/eureka,use_off_gcd=1,if=(buff.missile_barrage.up|(action.arcane_wrath.known&cooldown.arcane_wrath.ready))\nactions+=/blood_fury,use_off_gcd=1,if=(buff.missile_barrage.up|(action.arcane_wrath.known&cooldown.arcane_wrath.ready))\nactions+=/berserking,use_off_gcd=1,if=(buff.missile_barrage.up|(action.arcane_wrath.known&cooldown.arcane_wrath.ready))\nactions+=/robe_of_the_archmage,use_off_gcd=1,if=(buff.missile_barrage.up|(action.arcane_wrath.known&cooldown.arcane_wrath.ready))\nactions+=/use_items,use_off_gcd=1,if=(buff.missile_barrage.up|(action.arcane_wrath.known&cooldown.arcane_wrath.ready))\nactions+=/arcane_power,use_off_gcd=1,if=(buff.missile_barrage.up|(action.arcane_wrath.known&cooldown.arcane_wrath.ready))\nactions+=/mana_gem,use_off_gcd=1,if=(buff.missile_barrage.up|(action.arcane_wrath.known&cooldown.arcane_wrath.ready))\nactions+=/arcane_missiles,focus=1,if=buff.missile_barrage.up\nactions+=/presence_of_mind,use_off_gcd=1,if=(!action.arcane_wrath.known|cooldown.arcane_wrath.ready)\nactions+=/arcane_wrath,if=((action.presence_of_mind.known&prev.1.presence_of_mind)|(!action.presence_of_mind.known&(!action.arcane_wrath.known|cooldown.arcane_wrath.ready)))&(!action.arcane_wrath.known|cooldown.arcane_wrath.ready)\nactions+=/arcane_wrath\nactions+=/fire_blast\nactions+=/arcane_blast\nactions+=/frostbolt,if=!talent.arcane_instability.enabled\nactions.evocation=read_ley_line,if=(!buff.energized.up&action.read_ley_line.known)\nactions.evocation+=/evocation,interrupt_if=mana.pct_lo>=99,if=((action.read_ley_line.known&prev.1.read_ley_line)|(!action.read_ley_line.known&(!buff.energized.up&action.read_ley_line.known)))&!buff.energized.up\nactions.evocation+=/evocation,interrupt_if=mana.pct_lo>=99,if=(!action.read_ley_line.known|(action.read_ley_line.known&!cooldown.read_ley_line.ready)|buff.energized.up)\n",
["spec"] = 100081,
},
["Beast Mastery Turret (wowsims.com)"] = {
["builtIn"] = true,
["date"] = 20261123001,
["author"] = "Hekili (Forever)",
["desc"] = "Beast Mastery Turret (wowsims.com): the wowsims/forever default APL for Beast Mastery Turret (ui/specs/hunter/dps/builds/bm.siml), translated to this addon's keys. Data: wowsims/forever (MIT, https://github.com/wowsims/forever) at ab0f00e4fc83.",
["profile"] = "actions.precombat=call_pet,if=!pet_out&!pet.dead&!talent.lone_wolf.enabled\nactions.precombat+=/revive_pet,if=pet.dead\nactions.precombat+=/hunters_mark,if=!debuff.hunters_mark.up\nactions.precombat+=/aspect_of_the_hawk,if=!buff.aspect_of_the_hawk.up\nactions=call_pet,if=!pet_out&!pet.dead&!talent.lone_wolf.enabled\nactions+=/revive_pet,if=pet.dead\nactions+=/deterrence,use_off_gcd=1,if=health.known&health.pct<=settings.deterrence_health\nactions+=/healthstone,use_off_gcd=1,if=health.known&health.pct<=settings.healthstone_health\nactions+=/healing_potion,use_off_gcd=1,if=health.known&health.pct<=settings.healing_potion_health\nactions+=/elunes_light,use_off_gcd=1,if=time>=5\nactions+=/blood_fury,use_off_gcd=1,if=time>=5\nactions+=/berserking,use_off_gcd=1,if=time>=5\nactions+=/bestial_wrath,use_off_gcd=1,if=time>=5\nactions+=/rapid_fire,use_off_gcd=1,if=time>=5\nactions+=/demonic_rune,use_off_gcd=1,if=time>=5\nactions+=/major_mana_potion,use_off_gcd=1,if=time>=5\nactions+=/hunters_mark,focus=2,if=!debuff.hunters_mark.up\nactions+=/serpent_sting,focus=1,if=!debuff.serpent_sting.up\nactions+=/summon_hawk,if=window.hha.next.summon_hawk\nactions+=/arcane_shot,if=window.hha.next.arcane_shot\nactions+=/aimed_shot\nactions+=/arcane_shot,if=!action.summon_hawk.known&target.outside8\n",
["version"] = 20261123001,
["lists"] = {
["default"] = {
{
["enabled"] = true,
["action"] = "call_pet",
["criteria"] = "!pet_out&!pet.dead&!talent.lone_wolf.enabled",
},
{
["enabled"] = true,
["action"] = "revive_pet",
["criteria"] = "pet.dead",
},
{
["use_off_gcd"] = 1,
["enabled"] = true,
["criteria"] = "health.known&health.pct<=settings.deterrence_health",
["action"] = "deterrence",
},
{
["use_off_gcd"] = 1,
["enabled"] = true,
["criteria"] = "health.known&health.pct<=settings.healthstone_health",
["action"] = "healthstone",
},
{
["use_off_gcd"] = 1,
["enabled"] = true,
["criteria"] = "health.known&health.pct<=settings.healing_potion_health",
["action"] = "healing_potion",
},
{
["use_off_gcd"] = 1,
["enabled"] = true,
["criteria"] = "time>=5",
["action"] = "elunes_light",
},
{
["use_off_gcd"] = 1,
["enabled"] = true,
["criteria"] = "time>=5",
["action"] = "blood_fury",
},
{
["use_off_gcd"] = 1,
["enabled"] = true,
["criteria"] = "time>=5",
["action"] = "berserking",
},
{
["use_off_gcd"] = 1,
["enabled"] = true,
["criteria"] = "time>=5",
["action"] = "bestial_wrath",
},
{
["use_off_gcd"] = 1,
["enabled"] = true,
["criteria"] = "time>=5",
["action"] = "rapid_fire",
},
{
["use_off_gcd"] = 1,
["enabled"] = true,
["criteria"] = "time>=5",
["action"] = "demonic_rune",
},
{
["use_off_gcd"] = 1,
["enabled"] = true,
["criteria"] = "time>=5",
["action"] = "major_mana_potion",
},
{
["enabled"] = true,
["criteria"] = "!debuff.hunters_mark.up",
["action"] = "hunters_mark",
["focus"] = 2,
},
{
["enabled"] = true,
["criteria"] = "!debuff.serpent_sting.up",
["action"] = "serpent_sting",
["focus"] = 1,
},
{
["enabled"] = true,
["action"] = "summon_hawk",
["criteria"] = "window.hha.next.summon_hawk",
},
{
["enabled"] = true,
["action"] = "arcane_shot",
["criteria"] = "window.hha.next.arcane_shot",
},
{
["enabled"] = true,
["action"] = "aimed_shot",
},
{
["enabled"] = true,
["action"] = "arcane_shot",
["criteria"] = "!action.summon_hawk.known&target.outside8",
},
},
["precombat"] = {
{
["enabled"] = true,
["action"] = "call_pet",
["criteria"] = "!pet_out&!pet.dead&!talent.lone_wolf.enabled",
},
{
["enabled"] = true,
["action"] = "revive_pet",
["criteria"] = "pet.dead",
},
{
["enabled"] = true,
["action"] = "hunters_mark",
["criteria"] = "!debuff.hunters_mark.up",
},
{
["enabled"] = true,
["action"] = "aspect_of_the_hawk",
["criteria"] = "!buff.aspect_of_the_hawk.up",
},
},
},
["spec"] = 100031,
},
["Holy Shock (wowsims.com)"] = {
["builtIn"] = true,
["date"] = 20261123000,
["author"] = "Hekili (Forever)",
["desc"] = "Holy Shock (wowsims.com): the wowsims/forever default APL for Holy Shock (ui/specs/paladin/retribution/apls/holy_shock.apl.siml), translated to this addon's keys. Data: wowsims/forever (MIT, https://github.com/wowsims/forever) at ab0f00e4fc83.",
["lists"] = {
["cast_selected_seal"] = {
{
["enabled"] = true,
["action"] = "seal_of_righteousness",
["focus"] = 2,
},
},
["default"] = {
{
["enabled"] = true,
["action"] = "divine_shield",
["criteria"] = "health.known&health.pct<=settings.divine_shield_health",
},
{
["enabled"] = true,
["action"] = "lay_on_hands",
["criteria"] = "health.known&health.pct<=settings.lay_on_hands_health&(!action.divine_shield.known||!buff.divine_shield.up)",
},
{
["use_off_gcd"] = 1,
["action"] = "healthstone",
["criteria"] = "health.known&health.pct<=settings.healthstone_health",
["enabled"] = true,
},
{
["use_off_gcd"] = 1,
["action"] = "healing_potion",
["criteria"] = "health.known&health.pct<=settings.healing_potion_health",
["enabled"] = true,
},
{
["use_off_gcd"] = 1,
["action"] = "judgement",
["enabled"] = true,
},
{
["enabled"] = true,
["action"] = "consecration",
["focus"] = 2,
},
{
["enabled"] = true,
["action"] = "call_action_list",
["criteria"] = "((action.seal_of_righteousness.known&!buff.seal_of_righteousness.up)||((!action.seal_of_righteousness.known||buff.seal_of_righteousness.remains<=10)&(!action.seal_of_righteousness.known||(!action.consecration.known||cooldown.consecration.remains>=action.seal_of_righteousness.gcd))&(!action.seal_of_righteousness.known||(!action.holy_shock.known||cooldown.holy_shock.remains>=action.seal_of_righteousness.gcd))&(!action.seal_of_righteousness.known||(!action.holy_strike.known||cooldown.holy_strike.remains>=action.seal_of_righteousness.gcd))))",
["list_name"] = "cast_selected_seal",
},
{
["enabled"] = true,
["action"] = "holy_strike",
},
{
["use_off_gcd"] = 1,
["action"] = "divine_favor",
["criteria"] = "(!action.holy_shock.known||cooldown.holy_shock.ready)",
["enabled"] = true,
},
{
["enabled"] = true,
["action"] = "holy_shock",
},
{
["enabled"] = true,
["action"] = "hammer_of_wrath",
["criteria"] = "(action.hammer_of_wrath.cast=0||mainhand_remains>mainhand_speed-0.2)",
["focus"] = 1,
},
{
["enabled"] = true,
["action"] = "exorcism",
},
},
["precombat"] = {
{
["enabled"] = true,
["action"] = "call_action_list",
["list_name"] = "activate_assigned_aura",
},
{
["enabled"] = true,
["action"] = "call_action_list",
["list_name"] = "cast_assigned_judgement",
},
},
["cast_assigned_judgement"] = {
{
["enabled"] = true,
["action"] = "seal_of_the_crusader",
["criteria"] = "!buff.seal_of_the_crusader.up",
},
},
["activate_assigned_aura"] = {
{
["enabled"] = true,
["action"] = "retribution_aura",
["criteria"] = "!buff.retribution_aura.up",
},
},
},
["version"] = 20261123000,
["profile"] = "actions.precombat=call_action_list,name=activate_assigned_aura\nactions.precombat+=/call_action_list,name=cast_assigned_judgement\nactions=divine_shield,if=health.known&health.pct<=settings.divine_shield_health\nactions+=/lay_on_hands,if=health.known&health.pct<=settings.lay_on_hands_health&(!action.divine_shield.known|!buff.divine_shield.up)\nactions+=/healthstone,use_off_gcd=1,if=health.known&health.pct<=settings.healthstone_health\nactions+=/healing_potion,use_off_gcd=1,if=health.known&health.pct<=settings.healing_potion_health\nactions+=/judgement,use_off_gcd=1\nactions+=/consecration,focus=2\nactions+=/call_action_list,name=cast_selected_seal,if=((action.seal_of_righteousness.known&!buff.seal_of_righteousness.up)|((!action.seal_of_righteousness.known|buff.seal_of_righteousness.remains<=10)&(!action.seal_of_righteousness.known|(!action.consecration.known|cooldown.consecration.remains>=action.seal_of_righteousness.gcd))&(!action.seal_of_righteousness.known|(!action.holy_shock.known|cooldown.holy_shock.remains>=action.seal_of_righteousness.gcd))&(!action.seal_of_righteousness.known|(!action.holy_strike.known|cooldown.holy_strike.remains>=action.seal_of_righteousness.gcd))))\nactions+=/holy_strike\nactions+=/divine_favor,use_off_gcd=1,if=(!action.holy_shock.known|cooldown.holy_shock.ready)\nactions+=/holy_shock\nactions+=/hammer_of_wrath,focus=1,if=(action.hammer_of_wrath.cast=0|mainhand_remains>mainhand_speed-0.2)\nactions+=/exorcism\nactions.activate_assigned_aura=retribution_aura,if=!buff.retribution_aura.up\nactions.cast_assigned_judgement=seal_of_the_crusader,if=!buff.seal_of_the_crusader.up\nactions.cast_selected_seal=seal_of_righteousness,focus=2\n",
["spec"] = 100023,
},
["Survival Turret (wowsims.com)"] = {
["builtIn"] = true,
["date"] = 20261123001,
["author"] = "Hekili (Forever)",
["desc"] = "Survival Turret (wowsims.com): the wowsims/forever default APL for Survival Turret (ui/specs/hunter/dps/builds/sv.siml), translated to this addon's keys. Data: wowsims/forever (MIT, https://github.com/wowsims/forever) at ab0f00e4fc83.",
["profile"] = "actions.precombat=call_pet,if=!pet_out&!pet.dead&!talent.lone_wolf.enabled\nactions.precombat+=/revive_pet,if=pet.dead\nactions.precombat+=/hunters_mark,if=!debuff.hunters_mark.up\nactions.precombat+=/aspect_of_the_hawk,if=!buff.aspect_of_the_hawk.up\nactions.precombat+=/sniper_shot\nactions=call_pet,if=!pet_out&!pet.dead&!talent.lone_wolf.enabled\nactions+=/revive_pet,if=pet.dead\nactions+=/deterrence,use_off_gcd=1,if=health.known&health.pct<=settings.deterrence_health\nactions+=/healthstone,use_off_gcd=1,if=health.known&health.pct<=settings.healthstone_health\nactions+=/healing_potion,use_off_gcd=1,if=health.known&health.pct<=settings.healing_potion_health\nactions+=/elunes_light,use_off_gcd=1,if=time>=5\nactions+=/blood_fury,use_off_gcd=1,if=time>=5\nactions+=/berserking,use_off_gcd=1,if=time>=5\nactions+=/rapid_fire,use_off_gcd=1,if=time>=5\nactions+=/demonic_rune,use_off_gcd=1,if=time>=5\nactions+=/major_mana_potion,use_off_gcd=1,if=time>=5\nactions+=/hunters_mark,focus=2,if=!debuff.hunters_mark.up\nactions+=/serpent_sting,focus=1,if=!debuff.serpent_sting.up\nactions+=/arcane_shot\nactions+=/aimed_shot\nactions+=/sniper_shot\n",
["version"] = 20261123001,
["lists"] = {
["default"] = {
{
["enabled"] = true,
["action"] = "call_pet",
["criteria"] = "!pet_out&!pet.dead&!talent.lone_wolf.enabled",
},
{
["enabled"] = true,
["action"] = "revive_pet",
["criteria"] = "pet.dead",
},
{
["use_off_gcd"] = 1,
["enabled"] = true,
["criteria"] = "health.known&health.pct<=settings.deterrence_health",
["action"] = "deterrence",
},
{
["use_off_gcd"] = 1,
["enabled"] = true,
["criteria"] = "health.known&health.pct<=settings.healthstone_health",
["action"] = "healthstone",
},
{
["use_off_gcd"] = 1,
["enabled"] = true,
["criteria"] = "health.known&health.pct<=settings.healing_potion_health",
["action"] = "healing_potion",
},
{
["use_off_gcd"] = 1,
["enabled"] = true,
["criteria"] = "time>=5",
["action"] = "elunes_light",
},
{
["use_off_gcd"] = 1,
["enabled"] = true,
["criteria"] = "time>=5",
["action"] = "blood_fury",
},
{
["use_off_gcd"] = 1,
["enabled"] = true,
["criteria"] = "time>=5",
["action"] = "berserking",
},
{
["use_off_gcd"] = 1,
["enabled"] = true,
["criteria"] = "time>=5",
["action"] = "rapid_fire",
},
{
["use_off_gcd"] = 1,
["enabled"] = true,
["criteria"] = "time>=5",
["action"] = "demonic_rune",
},
{
["use_off_gcd"] = 1,
["enabled"] = true,
["criteria"] = "time>=5",
["action"] = "major_mana_potion",
},
{
["enabled"] = true,
["criteria"] = "!debuff.hunters_mark.up",
["action"] = "hunters_mark",
["focus"] = 2,
},
{
["enabled"] = true,
["criteria"] = "!debuff.serpent_sting.up",
["action"] = "serpent_sting",
["focus"] = 1,
},
{
["enabled"] = true,
["action"] = "arcane_shot",
},
{
["enabled"] = true,
["action"] = "aimed_shot",
},
{
["enabled"] = true,
["action"] = "sniper_shot",
},
},
["precombat"] = {
{
["enabled"] = true,
["action"] = "call_pet",
["criteria"] = "!pet_out&!pet.dead&!talent.lone_wolf.enabled",
},
{
["enabled"] = true,
["action"] = "revive_pet",
["criteria"] = "pet.dead",
},
{
["enabled"] = true,
["action"] = "hunters_mark",
["criteria"] = "!debuff.hunters_mark.up",
},
{
["enabled"] = true,
["action"] = "aspect_of_the_hawk",
["criteria"] = "!buff.aspect_of_the_hawk.up",
},
{
["enabled"] = true,
["action"] = "sniper_shot",
},
},
},
["spec"] = 100033,
},
["Survival (wowsims.com)"] = {
["builtIn"] = true,
["date"] = 20261123001,
["author"] = "Hekili (Forever)",
["desc"] = "Survival (wowsims.com): the wowsims/forever default APL for Survival (ui/specs/hunter/dps/builds/sv_weave.siml), translated to this addon's keys. Data: wowsims/forever (MIT, https://github.com/wowsims/forever) at ab0f00e4fc83.",
["profile"] = "actions.precombat=call_pet,if=!pet_out&!pet.dead&!talent.lone_wolf.enabled\nactions.precombat+=/revive_pet,if=pet.dead\nactions.precombat+=/hunters_mark,if=!debuff.hunters_mark.up\nactions.precombat+=/aspect_of_the_hawk,if=!buff.aspect_of_the_hawk.up\nactions=call_pet,if=!pet_out&!pet.dead&!talent.lone_wolf.enabled\nactions+=/revive_pet,if=pet.dead\nactions+=/deterrence,use_off_gcd=1,if=health.known&health.pct<=settings.deterrence_health\nactions+=/healthstone,use_off_gcd=1,if=health.known&health.pct<=settings.healthstone_health\nactions+=/healing_potion,use_off_gcd=1,if=health.known&health.pct<=settings.healing_potion_health\nactions+=/rapid_fire,use_off_gcd=1,if=target.outside5&time>=5\nactions+=/elunes_light,use_off_gcd=1,if=time>=5&target.outside5\nactions+=/blood_fury,use_off_gcd=1,if=time>=5&target.outside5\nactions+=/berserking,use_off_gcd=1,if=time>=5&target.outside5\nactions+=/demonic_rune,use_off_gcd=1,if=time>=5&target.outside5\nactions+=/major_mana_potion,use_off_gcd=1,if=time>=5&target.outside5\nactions+=/hunters_mark,focus=2,if=!debuff.hunters_mark.up\nactions+=/raptor_strike,use_off_gcd=1,focus=1,if=target.within5\nactions+=/strider_kick,if=target.within5\nactions+=/mongoose_bite,if=target.within5\nactions+=/immolation_trap,if=target.within5\nactions+=/wing_clip,if=(!action.strider_kick.known|(action.strider_kick.known&cooldown.strider_kick.remains>1.5))&target.within5\nactions+=/serpent_sting,focus=1,if=!debuff.serpent_sting.up&target.outside8\nactions+=/arcane_shot,if=target.outside8\nactions+=/multi_shot,if=target.outside8\nactions+=/rapid_fire,use_off_gcd=1,if=toggle.movement&(mainhand_remains<mainhand_speed-time&(!((!action.arcane_shot.known|action.arcane_shot.in_range)&((ranged_remains<=0|ranged_remains>=(ranged_speed-(ranged_speed-ranged_remains)))|ranged_remains>ranged_speed-0))))&time>=5\nactions+=/elunes_light,use_off_gcd=1,if=time>=5&toggle.movement&(mainhand_remains<mainhand_speed-time&(!((!action.arcane_shot.known|action.arcane_shot.in_range)&((ranged_remains<=0|ranged_remains>=(ranged_speed-(ranged_speed-ranged_remains)))|ranged_remains>ranged_speed-0))))\nactions+=/blood_fury,use_off_gcd=1,if=time>=5&toggle.movement&(mainhand_remains<mainhand_speed-time&(!((!action.arcane_shot.known|action.arcane_shot.in_range)&((ranged_remains<=0|ranged_remains>=(ranged_speed-(ranged_speed-ranged_remains)))|ranged_remains>ranged_speed-0))))\nactions+=/berserking,use_off_gcd=1,if=time>=5&toggle.movement&(mainhand_remains<mainhand_speed-time&(!((!action.arcane_shot.known|action.arcane_shot.in_range)&((ranged_remains<=0|ranged_remains>=(ranged_speed-(ranged_speed-ranged_remains)))|ranged_remains>ranged_speed-0))))\nactions+=/demonic_rune,use_off_gcd=1,if=time>=5&toggle.movement&(mainhand_remains<mainhand_speed-time&(!((!action.arcane_shot.known|action.arcane_shot.in_range)&((ranged_remains<=0|ranged_remains>=(ranged_speed-(ranged_speed-ranged_remains)))|ranged_remains>ranged_speed-0))))\nactions+=/major_mana_potion,use_off_gcd=1,if=time>=5&toggle.movement&(mainhand_remains<mainhand_speed-time&(!((!action.arcane_shot.known|action.arcane_shot.in_range)&((ranged_remains<=0|ranged_remains>=(ranged_speed-(ranged_speed-ranged_remains)))|ranged_remains>ranged_speed-0))))\nactions+=/serpent_sting,focus=1,if=!debuff.serpent_sting.up&toggle.movement&(mainhand_remains<mainhand_speed-time&(!((!action.arcane_shot.known|action.arcane_shot.in_range)&((ranged_remains<=0|ranged_remains>=(ranged_speed-(ranged_speed-ranged_remains)))|ranged_remains>ranged_speed-0))))\nactions+=/arcane_shot,if=toggle.movement&(mainhand_remains<mainhand_speed-time&(!((!action.arcane_shot.known|action.arcane_shot.in_range)&((ranged_remains<=0|ranged_remains>=(ranged_speed-(ranged_speed-ranged_remains)))|ranged_remains>ranged_speed-0))))\nactions+=/multi_shot,if=toggle.movement&(mainhand_remains<mainhand_speed-time&(!((!action.arcane_shot.known|action.arcane_shot.in_range)&((ranged_remains<=0|ranged_remains>=(ranged_speed-(ranged_speed-ranged_remains)))|ranged_remains>ranged_speed-0))))\nactions+=/rapid_fire,use_off_gcd=1,if=toggle.movement&!(ranged_remains>=ranged_speed-(mainhand_speed-mainhand_remains))&time>=5\nactions+=/elunes_light,use_off_gcd=1,if=time>=5&toggle.movement&!(ranged_remains>=ranged_speed-(mainhand_speed-mainhand_remains))\nactions+=/blood_fury,use_off_gcd=1,if=time>=5&toggle.movement&!(ranged_remains>=ranged_speed-(mainhand_speed-mainhand_remains))\nactions+=/berserking,use_off_gcd=1,if=time>=5&toggle.movement&!(ranged_remains>=ranged_speed-(mainhand_speed-mainhand_remains))\nactions+=/demonic_rune,use_off_gcd=1,if=time>=5&toggle.movement&!(ranged_remains>=ranged_speed-(mainhand_speed-mainhand_remains))\nactions+=/major_mana_potion,use_off_gcd=1,if=time>=5&toggle.movement&!(ranged_remains>=ranged_speed-(mainhand_speed-mainhand_remains))\nactions+=/serpent_sting,focus=1,if=!debuff.serpent_sting.up&toggle.movement&!(ranged_remains>=ranged_speed-(mainhand_speed-mainhand_remains))\nactions+=/arcane_shot,if=toggle.movement&!(ranged_remains>=ranged_speed-(mainhand_speed-mainhand_remains))\nactions+=/multi_shot,if=toggle.movement&!(ranged_remains>=ranged_speed-(mainhand_speed-mainhand_remains))\nactions+=/raptor_strike,use_off_gcd=1,focus=1,if=toggle.movement&ranged_remains>=ranged_speed-(mainhand_speed-mainhand_remains)\nactions+=/strider_kick,if=toggle.movement&ranged_remains>=ranged_speed-(mainhand_speed-mainhand_remains)\nactions+=/mongoose_bite,if=toggle.movement&ranged_remains>=ranged_speed-(mainhand_speed-mainhand_remains)\nactions+=/immolation_trap,if=toggle.movement&ranged_remains>=ranged_speed-(mainhand_speed-mainhand_remains)\nactions+=/wing_clip,if=(!action.strider_kick.known|(action.strider_kick.known&cooldown.strider_kick.remains>1.5))&toggle.movement&ranged_remains>=ranged_speed-(mainhand_speed-mainhand_remains)\n",
["version"] = 20261123001,
["lists"] = {
["default"] = {
{
["enabled"] = true,
["action"] = "call_pet",
["criteria"] = "!pet_out&!pet.dead&!talent.lone_wolf.enabled",
},
{
["enabled"] = true,
["action"] = "revive_pet",
["criteria"] = "pet.dead",
},
{
["use_off_gcd"] = 1,
["enabled"] = true,
["criteria"] = "health.known&health.pct<=settings.deterrence_health",
["action"] = "deterrence",
},
{
["use_off_gcd"] = 1,
["enabled"] = true,
["criteria"] = "health.known&health.pct<=settings.healthstone_health",
["action"] = "healthstone",
},
{
["use_off_gcd"] = 1,
["enabled"] = true,
["criteria"] = "health.known&health.pct<=settings.healing_potion_health",
["action"] = "healing_potion",
},
{
["use_off_gcd"] = 1,
["enabled"] = true,
["criteria"] = "target.outside5&time>=5",
["action"] = "rapid_fire",
},
{
["use_off_gcd"] = 1,
["enabled"] = true,
["criteria"] = "time>=5&target.outside5",
["action"] = "elunes_light",
},
{
["use_off_gcd"] = 1,
["enabled"] = true,
["criteria"] = "time>=5&target.outside5",
["action"] = "blood_fury",
},
{
["use_off_gcd"] = 1,
["enabled"] = true,
["criteria"] = "time>=5&target.outside5",
["action"] = "berserking",
},
{
["use_off_gcd"] = 1,
["enabled"] = true,
["criteria"] = "time>=5&target.outside5",
["action"] = "demonic_rune",
},
{
["use_off_gcd"] = 1,
["enabled"] = true,
["criteria"] = "time>=5&target.outside5",
["action"] = "major_mana_potion",
},
{
["enabled"] = true,
["criteria"] = "!debuff.hunters_mark.up",
["action"] = "hunters_mark",
["focus"] = 2,
},
{
["enabled"] = true,
["criteria"] = "target.within5",
["focus"] = 1,
["use_off_gcd"] = 1,
["action"] = "raptor_strike",
},
{
["enabled"] = true,
["action"] = "strider_kick",
["criteria"] = "target.within5",
},
{
["enabled"] = true,
["action"] = "mongoose_bite",
["criteria"] = "target.within5",
},
{
["enabled"] = true,
["action"] = "immolation_trap",
["criteria"] = "target.within5",
},
{
["enabled"] = true,
["action"] = "wing_clip",
["criteria"] = "(!action.strider_kick.known||(action.strider_kick.known&cooldown.strider_kick.remains>1.5))&target.within5",
},
{
["enabled"] = true,
["criteria"] = "!debuff.serpent_sting.up&target.outside8",
["action"] = "serpent_sting",
["focus"] = 1,
},
{
["enabled"] = true,
["action"] = "arcane_shot",
["criteria"] = "target.outside8",
},
{
["enabled"] = true,
["action"] = "multi_shot",
["criteria"] = "target.outside8",
},
{
["use_off_gcd"] = 1,
["enabled"] = true,
["criteria"] = "toggle.movement&(mainhand_remains<mainhand_speed-time&(!((!action.arcane_shot.known||action.arcane_shot.in_range)&((ranged_remains<=0||ranged_remains>=(ranged_speed-(ranged_speed-ranged_remains)))||ranged_remains>ranged_speed-0))))&time>=5",
["action"] = "rapid_fire",
},
{
["use_off_gcd"] = 1,
["enabled"] = true,
["criteria"] = "time>=5&toggle.movement&(mainhand_remains<mainhand_speed-time&(!((!action.arcane_shot.known||action.arcane_shot.in_range)&((ranged_remains<=0||ranged_remains>=(ranged_speed-(ranged_speed-ranged_remains)))||ranged_remains>ranged_speed-0))))",
["action"] = "elunes_light",
},
{
["use_off_gcd"] = 1,
["enabled"] = true,
["criteria"] = "time>=5&toggle.movement&(mainhand_remains<mainhand_speed-time&(!((!action.arcane_shot.known||action.arcane_shot.in_range)&((ranged_remains<=0||ranged_remains>=(ranged_speed-(ranged_speed-ranged_remains)))||ranged_remains>ranged_speed-0))))",
["action"] = "blood_fury",
},
{
["use_off_gcd"] = 1,
["enabled"] = true,
["criteria"] = "time>=5&toggle.movement&(mainhand_remains<mainhand_speed-time&(!((!action.arcane_shot.known||action.arcane_shot.in_range)&((ranged_remains<=0||ranged_remains>=(ranged_speed-(ranged_speed-ranged_remains)))||ranged_remains>ranged_speed-0))))",
["action"] = "berserking",
},
{
["use_off_gcd"] = 1,
["enabled"] = true,
["criteria"] = "time>=5&toggle.movement&(mainhand_remains<mainhand_speed-time&(!((!action.arcane_shot.known||action.arcane_shot.in_range)&((ranged_remains<=0||ranged_remains>=(ranged_speed-(ranged_speed-ranged_remains)))||ranged_remains>ranged_speed-0))))",
["action"] = "demonic_rune",
},
{
["use_off_gcd"] = 1,
["enabled"] = true,
["criteria"] = "time>=5&toggle.movement&(mainhand_remains<mainhand_speed-time&(!((!action.arcane_shot.known||action.arcane_shot.in_range)&((ranged_remains<=0||ranged_remains>=(ranged_speed-(ranged_speed-ranged_remains)))||ranged_remains>ranged_speed-0))))",
["action"] = "major_mana_potion",
},
{
["enabled"] = true,
["criteria"] = "!debuff.serpent_sting.up&toggle.movement&(mainhand_remains<mainhand_speed-time&(!((!action.arcane_shot.known||action.arcane_shot.in_range)&((ranged_remains<=0||ranged_remains>=(ranged_speed-(ranged_speed-ranged_remains)))||ranged_remains>ranged_speed-0))))",
["action"] = "serpent_sting",
["focus"] = 1,
},
{
["enabled"] = true,
["action"] = "arcane_shot",
["criteria"] = "toggle.movement&(mainhand_remains<mainhand_speed-time&(!((!action.arcane_shot.known||action.arcane_shot.in_range)&((ranged_remains<=0||ranged_remains>=(ranged_speed-(ranged_speed-ranged_remains)))||ranged_remains>ranged_speed-0))))",
},
{
["enabled"] = true,
["action"] = "multi_shot",
["criteria"] = "toggle.movement&(mainhand_remains<mainhand_speed-time&(!((!action.arcane_shot.known||action.arcane_shot.in_range)&((ranged_remains<=0||ranged_remains>=(ranged_speed-(ranged_speed-ranged_remains)))||ranged_remains>ranged_speed-0))))",
},
{
["use_off_gcd"] = 1,
["enabled"] = true,
["criteria"] = "toggle.movement&!(ranged_remains>=ranged_speed-(mainhand_speed-mainhand_remains))&time>=5",
["action"] = "rapid_fire",
},
{
["use_off_gcd"] = 1,
["enabled"] = true,
["criteria"] = "time>=5&toggle.movement&!(ranged_remains>=ranged_speed-(mainhand_speed-mainhand_remains))",
["action"] = "elunes_light",
},
{
["use_off_gcd"] = 1,
["enabled"] = true,
["criteria"] = "time>=5&toggle.movement&!(ranged_remains>=ranged_speed-(mainhand_speed-mainhand_remains))",
["action"] = "blood_fury",
},
{
["use_off_gcd"] = 1,
["enabled"] = true,
["criteria"] = "time>=5&toggle.movement&!(ranged_remains>=ranged_speed-(mainhand_speed-mainhand_remains))",
["action"] = "berserking",
},
{
["use_off_gcd"] = 1,
["enabled"] = true,
["criteria"] = "time>=5&toggle.movement&!(ranged_remains>=ranged_speed-(mainhand_speed-mainhand_remains))",
["action"] = "demonic_rune",
},
{
["use_off_gcd"] = 1,
["enabled"] = true,
["criteria"] = "time>=5&toggle.movement&!(ranged_remains>=ranged_speed-(mainhand_speed-mainhand_remains))",
["action"] = "major_mana_potion",
},
{
["enabled"] = true,
["criteria"] = "!debuff.serpent_sting.up&toggle.movement&!(ranged_remains>=ranged_speed-(mainhand_speed-mainhand_remains))",
["action"] = "serpent_sting",
["focus"] = 1,
},
{
["enabled"] = true,
["action"] = "arcane_shot",
["criteria"] = "toggle.movement&!(ranged_remains>=ranged_speed-(mainhand_speed-mainhand_remains))",
},
{
["enabled"] = true,
["action"] = "multi_shot",
["criteria"] = "toggle.movement&!(ranged_remains>=ranged_speed-(mainhand_speed-mainhand_remains))",
},
{
["enabled"] = true,
["criteria"] = "toggle.movement&ranged_remains>=ranged_speed-(mainhand_speed-mainhand_remains)",
["focus"] = 1,
["use_off_gcd"] = 1,
["action"] = "raptor_strike",
},
{
["enabled"] = true,
["action"] = "strider_kick",
["criteria"] = "toggle.movement&ranged_remains>=ranged_speed-(mainhand_speed-mainhand_remains)",
},
{
["enabled"] = true,
["action"] = "mongoose_bite",
["criteria"] = "toggle.movement&ranged_remains>=ranged_speed-(mainhand_speed-mainhand_remains)",
},
{
["enabled"] = true,
["action"] = "immolation_trap",
["criteria"] = "toggle.movement&ranged_remains>=ranged_speed-(mainhand_speed-mainhand_remains)",
},
{
["enabled"] = true,
["action"] = "wing_clip",
["criteria"] = "(!action.strider_kick.known||(action.strider_kick.known&cooldown.strider_kick.remains>1.5))&toggle.movement&ranged_remains>=ranged_speed-(mainhand_speed-mainhand_remains)",
},
},
["precombat"] = {
{
["enabled"] = true,
["action"] = "call_pet",
["criteria"] = "!pet_out&!pet.dead&!talent.lone_wolf.enabled",
},
{
["enabled"] = true,
["action"] = "revive_pet",
["criteria"] = "pet.dead",
},
{
["enabled"] = true,
["action"] = "hunters_mark",
["criteria"] = "!debuff.hunters_mark.up",
},
{
["enabled"] = true,
["action"] = "aspect_of_the_hawk",
["criteria"] = "!buff.aspect_of_the_hawk.up",
},
},
},
["spec"] = 100033,
},
["Frostfire (wowsims.com)"] = {
["builtIn"] = true,
["date"] = 20261123000,
["author"] = "Hekili (Forever)",
["desc"] = "Frostfire (wowsims.com): the wowsims/forever default APL for Frostfire (ui/specs/mage/dps/apls/ffb.apl.json), translated to this addon's keys. Data: wowsims/forever (MIT, https://github.com/wowsims/forever) at ab0f00e4fc83.",
["lists"] = {
["evocation"] = {
{
["enabled"] = true,
["action"] = "read_ley_line",
["criteria"] = "(!buff.energized.up&action.read_ley_line.known)",
},
{
["enabled"] = true,
["action"] = "evocation",
["focus"] = 2,
["interrupt_if"] = "mana.pct_lo>=99",
["criteria"] = "((action.read_ley_line.known&prev.1.read_ley_line)||(!action.read_ley_line.known&(!buff.energized.up&action.read_ley_line.known)))&!buff.energized.up",
},
{
["enabled"] = true,
["action"] = "evocation",
["focus"] = 2,
["interrupt_if"] = "mana.pct_lo>=99",
["criteria"] = "(!action.read_ley_line.known||(action.read_ley_line.known&!cooldown.read_ley_line.ready)||buff.energized.up)",
},
},
["default"] = {
{
["enabled"] = true,
["action"] = "ice_block",
["criteria"] = "health.known&health.pct<=settings.ice_block_health",
},
{
["use_off_gcd"] = 1,
["action"] = "healthstone",
["criteria"] = "health.known&health.pct<=settings.healthstone_health",
["enabled"] = true,
},
{
["use_off_gcd"] = 1,
["action"] = "healing_potion",
["criteria"] = "health.known&health.pct<=settings.healing_potion_health",
["enabled"] = true,
},
{
["enabled"] = true,
["action"] = "call_action_list",
["criteria"] = "(!action.pyroblast.known||mana.lo<action.pyroblast.cost)",
["list_name"] = "evocation",
},
{
["enabled"] = true,
["action"] = "scorch",
["criteria"] = "((debuff.fire_vulnerability.stack<5||debuff.fire_vulnerability.remains<5)&(debuff.fire_vulnerability.stack<4||!action.scorch.executing))",
["focus"] = 2,
},
{
["use_off_gcd"] = 1,
["action"] = "eureka",
["criteria"] = "debuff.fire_vulnerability.stack=5",
["enabled"] = true,
},
{
["use_off_gcd"] = 1,
["action"] = "blood_fury",
["criteria"] = "debuff.fire_vulnerability.stack=5",
["enabled"] = true,
},
{
["use_off_gcd"] = 1,
["action"] = "berserking",
["criteria"] = "debuff.fire_vulnerability.stack=5",
["enabled"] = true,
},
{
["use_off_gcd"] = 1,
["action"] = "robe_of_the_archmage",
["criteria"] = "debuff.fire_vulnerability.stack=5",
["enabled"] = true,
},
{
["use_off_gcd"] = 1,
["action"] = "use_items",
["criteria"] = "debuff.fire_vulnerability.stack=5",
["enabled"] = true,
},
{
["use_off_gcd"] = 1,
["action"] = "mana_gem",
["criteria"] = "debuff.fire_vulnerability.stack=5",
["enabled"] = true,
},
{
["enabled"] = true,
["action"] = "pyroblast",
["criteria"] = "(buff.heating_up.stack=3&!action.pyroblast.executing)",
["focus"] = 1,
},
{
["enabled"] = true,
["action"] = "fire_blast",
["criteria"] = "buff.fingers_of_frost.stack<2",
["focus"] = 1,
},
{
["enabled"] = true,
["action"] = "frostfire_bolt",
},
{
["enabled"] = true,
["action"] = "fireball",
["criteria"] = "!action.frostfire_bolt.known",
},
},
["precombat"] = {
{
["enabled"] = true,
["action"] = "pyroblast",
},
},
},
["version"] = 20261123000,
["profile"] = "actions.precombat=pyroblast\nactions=ice_block,if=health.known&health.pct<=settings.ice_block_health\nactions+=/healthstone,use_off_gcd=1,if=health.known&health.pct<=settings.healthstone_health\nactions+=/healing_potion,use_off_gcd=1,if=health.known&health.pct<=settings.healing_potion_health\nactions+=/call_action_list,name=evocation,if=(!action.pyroblast.known|mana.lo<action.pyroblast.cost)\nactions+=/scorch,focus=2,if=((debuff.fire_vulnerability.stack<5|debuff.fire_vulnerability.remains<5)&(debuff.fire_vulnerability.stack<4|!action.scorch.executing))\nactions+=/eureka,use_off_gcd=1,if=debuff.fire_vulnerability.stack=5\nactions+=/blood_fury,use_off_gcd=1,if=debuff.fire_vulnerability.stack=5\nactions+=/berserking,use_off_gcd=1,if=debuff.fire_vulnerability.stack=5\nactions+=/robe_of_the_archmage,use_off_gcd=1,if=debuff.fire_vulnerability.stack=5\nactions+=/use_items,use_off_gcd=1,if=debuff.fire_vulnerability.stack=5\nactions+=/mana_gem,use_off_gcd=1,if=debuff.fire_vulnerability.stack=5\nactions+=/pyroblast,focus=1,if=(buff.heating_up.stack=3&!action.pyroblast.executing)\nactions+=/fire_blast,focus=1,if=buff.fingers_of_frost.stack<2\nactions+=/frostfire_bolt\nactions+=/fireball,if=!action.frostfire_bolt.known\nactions.evocation=read_ley_line,if=(!buff.energized.up&action.read_ley_line.known)\nactions.evocation+=/evocation,focus=2,interrupt_if=mana.pct_lo>=99,if=((action.read_ley_line.known&prev.1.read_ley_line)|(!action.read_ley_line.known&(!buff.energized.up&action.read_ley_line.known)))&!buff.energized.up\nactions.evocation+=/evocation,focus=2,interrupt_if=mana.pct_lo>=99,if=(!action.read_ley_line.known|(action.read_ley_line.known&!cooldown.read_ley_line.ready)|buff.energized.up)\n",
["spec"] = 100082,
},
["Marksmanship Turret (wowsims.com)"] = {
["builtIn"] = true,
["date"] = 20261123001,
["author"] = "Hekili (Forever)",
["desc"] = "Marksmanship Turret (wowsims.com): the wowsims/forever default APL for Marksmanship Turret (ui/specs/hunter/dps/builds/mm.siml), translated to this addon's keys. Data: wowsims/forever (MIT, https://github.com/wowsims/forever) at ab0f00e4fc83.",
["profile"] = "actions.precombat=call_pet,if=!pet_out&!pet.dead&!talent.lone_wolf.enabled\nactions.precombat+=/revive_pet,if=pet.dead\nactions.precombat+=/hunters_mark,if=!debuff.hunters_mark.up\nactions.precombat+=/aspect_of_the_hawk,if=!buff.aspect_of_the_hawk.up\nactions.precombat+=/sniper_shot\nactions=call_pet,if=!pet_out&!pet.dead&!talent.lone_wolf.enabled\nactions+=/revive_pet,if=pet.dead\nactions+=/deterrence,use_off_gcd=1,if=health.known&health.pct<=settings.deterrence_health\nactions+=/healthstone,use_off_gcd=1,if=health.known&health.pct<=settings.healthstone_health\nactions+=/healing_potion,use_off_gcd=1,if=health.known&health.pct<=settings.healing_potion_health\nactions+=/elunes_light,use_off_gcd=1,if=time>=5\nactions+=/blood_fury,use_off_gcd=1,if=time>=5\nactions+=/berserking,use_off_gcd=1,if=time>=5\nactions+=/rapid_fire,use_off_gcd=1,if=time>=5\nactions+=/demonic_rune,use_off_gcd=1,if=time>=5\nactions+=/major_mana_potion,use_off_gcd=1,if=time>=5\nactions+=/hunters_mark,focus=2,if=!debuff.hunters_mark.up\nactions+=/serpent_sting,focus=1,if=!debuff.serpent_sting.up\nactions+=/arcane_shot\nactions+=/aimed_shot\nactions+=/sniper_shot\n",
["version"] = 20261123001,
["lists"] = {
["default"] = {
{
["enabled"] = true,
["action"] = "call_pet",
["criteria"] = "!pet_out&!pet.dead&!talent.lone_wolf.enabled",
},
{
["enabled"] = true,
["action"] = "revive_pet",
["criteria"] = "pet.dead",
},
{
["use_off_gcd"] = 1,
["enabled"] = true,
["criteria"] = "health.known&health.pct<=settings.deterrence_health",
["action"] = "deterrence",
},
{
["use_off_gcd"] = 1,
["enabled"] = true,
["criteria"] = "health.known&health.pct<=settings.healthstone_health",
["action"] = "healthstone",
},
{
["use_off_gcd"] = 1,
["enabled"] = true,
["criteria"] = "health.known&health.pct<=settings.healing_potion_health",
["action"] = "healing_potion",
},
{
["use_off_gcd"] = 1,
["enabled"] = true,
["criteria"] = "time>=5",
["action"] = "elunes_light",
},
{
["use_off_gcd"] = 1,
["enabled"] = true,
["criteria"] = "time>=5",
["action"] = "blood_fury",
},
{
["use_off_gcd"] = 1,
["enabled"] = true,
["criteria"] = "time>=5",
["action"] = "berserking",
},
{
["use_off_gcd"] = 1,
["enabled"] = true,
["criteria"] = "time>=5",
["action"] = "rapid_fire",
},
{
["use_off_gcd"] = 1,
["enabled"] = true,
["criteria"] = "time>=5",
["action"] = "demonic_rune",
},
{
["use_off_gcd"] = 1,
["enabled"] = true,
["criteria"] = "time>=5",
["action"] = "major_mana_potion",
},
{
["enabled"] = true,
["criteria"] = "!debuff.hunters_mark.up",
["action"] = "hunters_mark",
["focus"] = 2,
},
{
["enabled"] = true,
["criteria"] = "!debuff.serpent_sting.up",
["action"] = "serpent_sting",
["focus"] = 1,
},
{
["enabled"] = true,
["action"] = "arcane_shot",
},
{
["enabled"] = true,
["action"] = "aimed_shot",
},
{
["enabled"] = true,
["action"] = "sniper_shot",
},
},
["precombat"] = {
{
["enabled"] = true,
["action"] = "call_pet",
["criteria"] = "!pet_out&!pet.dead&!talent.lone_wolf.enabled",
},
{
["enabled"] = true,
["action"] = "revive_pet",
["criteria"] = "pet.dead",
},
{
["enabled"] = true,
["action"] = "hunters_mark",
["criteria"] = "!debuff.hunters_mark.up",
},
{
["enabled"] = true,
["action"] = "aspect_of_the_hawk",
["criteria"] = "!buff.aspect_of_the_hawk.up",
},
{
["enabled"] = true,
["action"] = "sniper_shot",
},
},
},
["spec"] = 100032,
},
["Retribution (wowsims.com)"] = {
["builtIn"] = true,
["date"] = 20261123000,
["author"] = "Hekili (Forever)",
["desc"] = "Retribution (wowsims.com): the wowsims/forever default APL for Retribution (ui/specs/paladin/retribution/apls/default.apl.siml), translated to this addon's keys. Data: wowsims/forever (MIT, https://github.com/wowsims/forever) at ab0f00e4fc83.",
["lists"] = {
["move_to_melee"] = {
{
["use_off_gcd"] = 1,
["action"] = "judgement",
["criteria"] = "window.move1.next.judgement&(toggle.movement&window.move1.up||action.judgement.in_range)",
["enabled"] = true,
},
{
["enabled"] = true,
["action"] = "seal_of_command",
["criteria"] = "window.move1.next.seal_of_command&talent.twist_of_light.enabled",
["focus"] = 1,
},
{
["use_off_gcd"] = 1,
["action"] = "judgement",
["criteria"] = "window.move2.next.judgement&(toggle.movement&window.move2.up||action.judgement.in_range)",
["enabled"] = true,
},
{
["enabled"] = true,
["action"] = "seal_of_righteousness",
["criteria"] = "window.move2.next.seal_of_righteousness&talent.twist_of_light.enabled",
["focus"] = 1,
},
},
["exorcism"] = {
{
["enabled"] = true,
["action"] = "exorcism",
["criteria"] = "(mainhand_remains>1.5&mana.pct_lo>=10&(!action.judgement.known||!cooldown.judgement.ready)&(!action.holy_strike.known||!cooldown.holy_strike.ready))",
},
},
["default"] = {
{
["enabled"] = true,
["action"] = "divine_shield",
["criteria"] = "health.known&health.pct<=settings.divine_shield_health",
},
{
["enabled"] = true,
["action"] = "lay_on_hands",
["criteria"] = "health.known&health.pct<=settings.lay_on_hands_health&(!action.divine_shield.known||!buff.divine_shield.up)",
},
{
["use_off_gcd"] = 1,
["action"] = "healthstone",
["criteria"] = "health.known&health.pct<=settings.healthstone_health",
["enabled"] = true,
},
{
["use_off_gcd"] = 1,
["action"] = "healing_potion",
["criteria"] = "health.known&health.pct<=settings.healing_potion_health",
["enabled"] = true,
},
{
["enabled"] = true,
["action"] = "call_action_list",
["criteria"] = "(!action.holy_strike.known||!action.holy_strike.in_range)",
["list_name"] = "move_to_melee",
},
{
["use_off_gcd"] = 1,
["action"] = "judgement",
["criteria"] = "(mainhand_remains<=mainhand_speed-0.1&mainhand_remains>=0.1)&(toggle.movement&(window.move1.up||window.move2.up)||(!action.holy_strike.known||action.holy_strike.in_range)||!window.move1.up&!window.move2.up)",
["enabled"] = true,
},
{
["use_off_gcd"] = 1,
["action"] = "use_items",
["criteria"] = "time>=0&(toggle.movement&(window.move1.up||window.move2.up)||(!action.holy_strike.known||action.holy_strike.in_range)||!window.move1.up&!window.move2.up)",
["enabled"] = true,
},
{
["enabled"] = true,
["action"] = "hammer_of_wrath",
["criteria"] = "(action.hammer_of_wrath.cast=0||mainhand_remains>mainhand_speed-0.2)&(toggle.movement&(window.move1.up||window.move2.up)||(!action.holy_strike.known||action.holy_strike.in_range)||!window.move1.up&!window.move2.up)",
["focus"] = 1,
},
{
["enabled"] = true,
["action"] = "holy_strike",
["criteria"] = "((mainhand_remains<=mainhand_speed-0.1&mainhand_remains>=0.1)&(!action.judgement.known||!cooldown.judgement.ready)&(!action.judgement.known||cooldown.judgement.remains<=(cooldown.judgement.duration-0)))&(toggle.movement&(window.move1.up||window.move2.up)||(!action.holy_strike.known||action.holy_strike.in_range)||!window.move1.up&!window.move2.up)",
},
{
["enabled"] = true,
["action"] = "seal_of_command",
["criteria"] = "talent.twist_of_light.enabled&talent.seal_of_command.enabled&!buff.seal_of_command.up&(!action.seal_of_righteousness.known||!buff.seal_of_righteousness.up)&(!seal_up||(action.judgement.known&cooldown.judgement.remains>0))",
},
{
["enabled"] = true,
["action"] = "seal_of_command",
["criteria"] = "talent.twist_of_light.enabled&((!buff.seal_of_command.up||(buff.seal_of_command.up&buff.seal_of_command.remains<=mainhand_remains))&(!talent.twist_of_light.enabled||(!buff.seal_of_command.up&buff.echo_of_righteousness.stack>=1))&(!action.judgement.known||cooldown.judgement.remains<=(cooldown.judgement.duration-0)))&(toggle.movement&(window.move1.up||window.move2.up)||(!action.holy_strike.known||action.holy_strike.in_range)||!window.move1.up&!window.move2.up)",
["focus"] = 1,
},
{
["enabled"] = true,
["action"] = "seal_of_righteousness",
["criteria"] = "talent.twist_of_light.enabled&((!talent.seal_of_command.enabled||talent.twist_of_light.enabled)&(!buff.seal_of_righteousness.up||(buff.seal_of_righteousness.up&buff.seal_of_righteousness.remains<=mainhand_remains))&(!talent.twist_of_light.enabled||!talent.seal_of_command.enabled||(!buff.seal_of_righteousness.up&buff.echo_of_command.stack=3))&(!action.judgement.known||cooldown.judgement.remains<=(cooldown.judgement.duration-0)))&(toggle.movement&(window.move1.up||window.move2.up)||(!action.holy_strike.known||action.holy_strike.in_range)||!window.move1.up&!window.move2.up)",
["focus"] = 1,
},
{
["enabled"] = true,
["action"] = "call_action_list",
["criteria"] = "(toggle.movement&(window.move1.up||window.move2.up)||(!action.holy_strike.known||action.holy_strike.in_range)||!window.move1.up&!window.move2.up)",
["list_name"] = "consecration",
},
{
["enabled"] = true,
["action"] = "call_action_list",
["criteria"] = "(toggle.movement&(window.move1.up||window.move2.up)||(!action.holy_strike.known||action.holy_strike.in_range)||!window.move1.up&!window.move2.up)",
["list_name"] = "exorcism",
},
{
["enabled"] = true,
["action"] = "seal_of_command",
["criteria"] = "!talent.twist_of_light.enabled&!buff.seal_of_command.up",
["focus"] = 2,
},
{
["enabled"] = true,
["action"] = "seal_of_righteousness",
["criteria"] = "!action.seal_of_command.known&buff.seal_of_righteousness.remains<gcd.max*2",
["focus"] = 2,
},
},
["precombat"] = {
{
["enabled"] = true,
["action"] = "call_action_list",
["list_name"] = "activate_assigned_aura",
},
{
["enabled"] = true,
["action"] = "call_action_list",
["list_name"] = "cast_assigned_judgement",
},
},
["cast_assigned_judgement"] = {
{
["enabled"] = true,
["action"] = "seal_of_the_crusader",
["criteria"] = "!buff.seal_of_the_crusader.up",
},
},
["activate_assigned_aura"] = {
{
["enabled"] = true,
["action"] = "retribution_aura",
["criteria"] = "!buff.retribution_aura.up",
},
},
["consecration"] = {
{
["enabled"] = true,
["action"] = "consecration",
["criteria"] = "(mainhand_remains>1.5&mana.pct_lo>=10&(!action.judgement.known||!cooldown.judgement.ready)&(!action.holy_strike.known||!cooldown.holy_strike.ready))",
["focus"] = 2,
},
},
},
["version"] = 20261123000,
["profile"] = "actions.precombat=call_action_list,name=activate_assigned_aura\nactions.precombat+=/call_action_list,name=cast_assigned_judgement\nactions=divine_shield,if=health.known&health.pct<=settings.divine_shield_health\nactions+=/lay_on_hands,if=health.known&health.pct<=settings.lay_on_hands_health&(!action.divine_shield.known|!buff.divine_shield.up)\nactions+=/healthstone,use_off_gcd=1,if=health.known&health.pct<=settings.healthstone_health\nactions+=/healing_potion,use_off_gcd=1,if=health.known&health.pct<=settings.healing_potion_health\nactions+=/call_action_list,name=move_to_melee,if=(!action.holy_strike.known|!action.holy_strike.in_range)\nactions+=/judgement,use_off_gcd=1,if=(mainhand_remains<=mainhand_speed-0.1&mainhand_remains>=0.1)&(toggle.movement&(window.move1.up|window.move2.up)|(!action.holy_strike.known|action.holy_strike.in_range)|!window.move1.up&!window.move2.up)\nactions+=/use_items,use_off_gcd=1,if=time>=0&(toggle.movement&(window.move1.up|window.move2.up)|(!action.holy_strike.known|action.holy_strike.in_range)|!window.move1.up&!window.move2.up)\nactions+=/hammer_of_wrath,focus=1,if=(action.hammer_of_wrath.cast=0|mainhand_remains>mainhand_speed-0.2)&(toggle.movement&(window.move1.up|window.move2.up)|(!action.holy_strike.known|action.holy_strike.in_range)|!window.move1.up&!window.move2.up)\nactions+=/holy_strike,if=((mainhand_remains<=mainhand_speed-0.1&mainhand_remains>=0.1)&(!action.judgement.known|!cooldown.judgement.ready)&(!action.judgement.known|cooldown.judgement.remains<=(cooldown.judgement.duration-0)))&(toggle.movement&(window.move1.up|window.move2.up)|(!action.holy_strike.known|action.holy_strike.in_range)|!window.move1.up&!window.move2.up)\nactions+=/seal_of_command,if=talent.twist_of_light.enabled&talent.seal_of_command.enabled&!buff.seal_of_command.up&(!action.seal_of_righteousness.known|!buff.seal_of_righteousness.up)&(!seal_up|(action.judgement.known&cooldown.judgement.remains>0))\nactions+=/seal_of_command,focus=1,if=talent.twist_of_light.enabled&((!buff.seal_of_command.up|(buff.seal_of_command.up&buff.seal_of_command.remains<=mainhand_remains))&(!talent.twist_of_light.enabled|(!buff.seal_of_command.up&buff.echo_of_righteousness.stack>=1))&(!action.judgement.known|cooldown.judgement.remains<=(cooldown.judgement.duration-0)))&(toggle.movement&(window.move1.up|window.move2.up)|(!action.holy_strike.known|action.holy_strike.in_range)|!window.move1.up&!window.move2.up)\nactions+=/seal_of_righteousness,focus=1,if=talent.twist_of_light.enabled&((!talent.seal_of_command.enabled|talent.twist_of_light.enabled)&(!buff.seal_of_righteousness.up|(buff.seal_of_righteousness.up&buff.seal_of_righteousness.remains<=mainhand_remains))&(!talent.twist_of_light.enabled|!talent.seal_of_command.enabled|(!buff.seal_of_righteousness.up&buff.echo_of_command.stack=3))&(!action.judgement.known|cooldown.judgement.remains<=(cooldown.judgement.duration-0)))&(toggle.movement&(window.move1.up|window.move2.up)|(!action.holy_strike.known|action.holy_strike.in_range)|!window.move1.up&!window.move2.up)\nactions+=/call_action_list,name=consecration,if=(toggle.movement&(window.move1.up|window.move2.up)|(!action.holy_strike.known|action.holy_strike.in_range)|!window.move1.up&!window.move2.up)\nactions+=/call_action_list,name=exorcism,if=(toggle.movement&(window.move1.up|window.move2.up)|(!action.holy_strike.known|action.holy_strike.in_range)|!window.move1.up&!window.move2.up)\nactions+=/seal_of_command,focus=2,if=!talent.twist_of_light.enabled&!buff.seal_of_command.up\nactions+=/seal_of_righteousness,focus=2,if=!action.seal_of_command.known&buff.seal_of_righteousness.remains<gcd.max*2\nactions.activate_assigned_aura=retribution_aura,if=!buff.retribution_aura.up\nactions.cast_assigned_judgement=seal_of_the_crusader,if=!buff.seal_of_the_crusader.up\nactions.move_to_melee=judgement,use_off_gcd=1,if=window.move1.next.judgement&(toggle.movement&window.move1.up|action.judgement.in_range)\nactions.move_to_melee+=/seal_of_command,focus=1,if=window.move1.next.seal_of_command&talent.twist_of_light.enabled\nactions.move_to_melee+=/judgement,use_off_gcd=1,if=window.move2.next.judgement&(toggle.movement&window.move2.up|action.judgement.in_range)\nactions.move_to_melee+=/seal_of_righteousness,focus=1,if=window.move2.next.seal_of_righteousness&talent.twist_of_light.enabled\nactions.exorcism=exorcism,if=(mainhand_remains>1.5&mana.pct_lo>=10&(!action.judgement.known|!cooldown.judgement.ready)&(!action.holy_strike.known|!cooldown.holy_strike.ready))\nactions.consecration=consecration,focus=2,if=(mainhand_remains>1.5&mana.pct_lo>=10&(!action.judgement.known|!cooldown.judgement.ready)&(!action.holy_strike.known|!cooldown.holy_strike.ready))\n",
["spec"] = 100023,
},
["Survival Melee (wowsims.com)"] = {
["builtIn"] = true,
["date"] = 20261123001,
["author"] = "Hekili (Forever)",
["desc"] = "Survival Melee (wowsims.com): the wowsims/forever default APL for Survival Melee (ui/specs/hunter/dps/builds/sv_melee.siml), translated to this addon's keys. Data: wowsims/forever (MIT, https://github.com/wowsims/forever) at ab0f00e4fc83.",
["profile"] = "actions.precombat=call_pet,if=!pet_out&!pet.dead&!talent.lone_wolf.enabled\nactions.precombat+=/revive_pet,if=pet.dead\nactions.precombat+=/hunters_mark,if=!debuff.hunters_mark.up\nactions.precombat+=/aspect_of_the_beast,if=!buff.aspect_of_the_beast.up\nactions=call_pet,if=!pet_out&!pet.dead&!talent.lone_wolf.enabled\nactions+=/revive_pet,if=pet.dead\nactions+=/deterrence,use_off_gcd=1,if=health.known&health.pct<=settings.deterrence_health\nactions+=/healthstone,use_off_gcd=1,if=health.known&health.pct<=settings.healthstone_health\nactions+=/healing_potion,use_off_gcd=1,if=health.known&health.pct<=settings.healing_potion_health\nactions+=/elunes_light,use_off_gcd=1,if=time>=5\nactions+=/blood_fury,use_off_gcd=1,if=time>=5\nactions+=/berserking,use_off_gcd=1,if=time>=5\nactions+=/demonic_rune,use_off_gcd=1,if=time>=5\nactions+=/rapid_fire,use_off_gcd=1,if=time>=5\nactions+=/major_mana_potion,use_off_gcd=1,if=time>=5\nactions+=/raptor_strike,use_off_gcd=1,focus=1,if=target.within5\nactions+=/hunters_mark,focus=2,if=!debuff.hunters_mark.up\nactions+=/call_action_list,name=walk_in,if=toggle.movement&((!action.strider_kick.known|buff.strider_kick.up)&(!action.serpent_sting.known|!debuff.serpent_sting.up)&mana.pct_lo>30)\nactions+=/raptor_strike,use_off_gcd=1,focus=1,if=toggle.movement&(target.outside5&(!((!action.arcane_shot.known|action.arcane_shot.in_range)&((ranged_remains<=0|ranged_remains>=(ranged_speed-(ranged_speed-ranged_remains)))|ranged_remains>ranged_speed-0))))\nactions+=/mongoose_bite,if=toggle.movement&(target.outside5&(!((!action.arcane_shot.known|action.arcane_shot.in_range)&((ranged_remains<=0|ranged_remains>=(ranged_speed-(ranged_speed-ranged_remains)))|ranged_remains>ranged_speed-0))))\nactions+=/strider_kick,if=toggle.movement&(target.outside5&(!((!action.arcane_shot.known|action.arcane_shot.in_range)&((ranged_remains<=0|ranged_remains>=(ranged_speed-(ranged_speed-ranged_remains)))|ranged_remains>ranged_speed-0))))\nactions+=/wing_clip,if=toggle.movement&(target.outside5&(!((!action.arcane_shot.known|action.arcane_shot.in_range)&((ranged_remains<=0|ranged_remains>=(ranged_speed-(ranged_speed-ranged_remains)))|ranged_remains>ranged_speed-0))))\nactions+=/call_action_list,name=walk_in,if=target.outside5\nactions+=/immolation_trap\nactions+=/mongoose_bite,if=target.within5\nactions+=/strider_kick,if=target.within5\nactions+=/summon_hawk\nactions+=/wing_clip,if=target.within5\nactions.walk_in=serpent_sting,focus=1,if=!debuff.serpent_sting.up\nactions.walk_in+=/arcane_shot\nactions.walk_in+=/multi_shot\n",
["version"] = 20261123001,
["lists"] = {
["default"] = {
{
["enabled"] = true,
["action"] = "call_pet",
["criteria"] = "!pet_out&!pet.dead&!talent.lone_wolf.enabled",
},
{
["enabled"] = true,
["action"] = "revive_pet",
["criteria"] = "pet.dead",
},
{
["use_off_gcd"] = 1,
["enabled"] = true,
["criteria"] = "health.known&health.pct<=settings.deterrence_health",
["action"] = "deterrence",
},
{
["use_off_gcd"] = 1,
["enabled"] = true,
["criteria"] = "health.known&health.pct<=settings.healthstone_health",
["action"] = "healthstone",
},
{
["use_off_gcd"] = 1,
["enabled"] = true,
["criteria"] = "health.known&health.pct<=settings.healing_potion_health",
["action"] = "healing_potion",
},
{
["use_off_gcd"] = 1,
["enabled"] = true,
["criteria"] = "time>=5",
["action"] = "elunes_light",
},
{
["use_off_gcd"] = 1,
["enabled"] = true,
["criteria"] = "time>=5",
["action"] = "blood_fury",
},
{
["use_off_gcd"] = 1,
["enabled"] = true,
["criteria"] = "time>=5",
["action"] = "berserking",
},
{
["use_off_gcd"] = 1,
["enabled"] = true,
["criteria"] = "time>=5",
["action"] = "demonic_rune",
},
{
["use_off_gcd"] = 1,
["enabled"] = true,
["criteria"] = "time>=5",
["action"] = "rapid_fire",
},
{
["use_off_gcd"] = 1,
["enabled"] = true,
["criteria"] = "time>=5",
["action"] = "major_mana_potion",
},
{
["enabled"] = true,
["criteria"] = "target.within5",
["focus"] = 1,
["use_off_gcd"] = 1,
["action"] = "raptor_strike",
},
{
["enabled"] = true,
["criteria"] = "!debuff.hunters_mark.up",
["action"] = "hunters_mark",
["focus"] = 2,
},
{
["enabled"] = true,
["criteria"] = "toggle.movement&((!action.strider_kick.known||buff.strider_kick.up)&(!action.serpent_sting.known||!debuff.serpent_sting.up)&mana.pct_lo>30)",
["action"] = "call_action_list",
["list_name"] = "walk_in",
},
{
["enabled"] = true,
["criteria"] = "toggle.movement&(target.outside5&(!((!action.arcane_shot.known||action.arcane_shot.in_range)&((ranged_remains<=0||ranged_remains>=(ranged_speed-(ranged_speed-ranged_remains)))||ranged_remains>ranged_speed-0))))",
["focus"] = 1,
["use_off_gcd"] = 1,
["action"] = "raptor_strike",
},
{
["enabled"] = true,
["action"] = "mongoose_bite",
["criteria"] = "toggle.movement&(target.outside5&(!((!action.arcane_shot.known||action.arcane_shot.in_range)&((ranged_remains<=0||ranged_remains>=(ranged_speed-(ranged_speed-ranged_remains)))||ranged_remains>ranged_speed-0))))",
},
{
["enabled"] = true,
["action"] = "strider_kick",
["criteria"] = "toggle.movement&(target.outside5&(!((!action.arcane_shot.known||action.arcane_shot.in_range)&((ranged_remains<=0||ranged_remains>=(ranged_speed-(ranged_speed-ranged_remains)))||ranged_remains>ranged_speed-0))))",
},
{
["enabled"] = true,
["action"] = "wing_clip",
["criteria"] = "toggle.movement&(target.outside5&(!((!action.arcane_shot.known||action.arcane_shot.in_range)&((ranged_remains<=0||ranged_remains>=(ranged_speed-(ranged_speed-ranged_remains)))||ranged_remains>ranged_speed-0))))",
},
{
["enabled"] = true,
["criteria"] = "target.outside5",
["action"] = "call_action_list",
["list_name"] = "walk_in",
},
{
["enabled"] = true,
["action"] = "immolation_trap",
},
{
["enabled"] = true,
["action"] = "mongoose_bite",
["criteria"] = "target.within5",
},
{
["enabled"] = true,
["action"] = "strider_kick",
["criteria"] = "target.within5",
},
{
["enabled"] = true,
["action"] = "summon_hawk",
},
{
["enabled"] = true,
["action"] = "wing_clip",
["criteria"] = "target.within5",
},
},
["walk_in"] = {
{
["enabled"] = true,
["criteria"] = "!debuff.serpent_sting.up",
["action"] = "serpent_sting",
["focus"] = 1,
},
{
["enabled"] = true,
["action"] = "arcane_shot",
},
{
["enabled"] = true,
["action"] = "multi_shot",
},
},
["precombat"] = {
{
["enabled"] = true,
["action"] = "call_pet",
["criteria"] = "!pet_out&!pet.dead&!talent.lone_wolf.enabled",
},
{
["enabled"] = true,
["action"] = "revive_pet",
["criteria"] = "pet.dead",
},
{
["enabled"] = true,
["action"] = "hunters_mark",
["criteria"] = "!debuff.hunters_mark.up",
},
{
["enabled"] = true,
["action"] = "aspect_of_the_beast",
["criteria"] = "!buff.aspect_of_the_beast.up",
},
},
},
["spec"] = 100033,
},
["Protection (wowsims.com)"] = {
["builtIn"] = true,
["date"] = 20261124002,
["author"] = "Hekili (Forever)",
["desc"] = "Protection (wowsims.com): the wowsims/forever default APL for Protection (ui/specs/paladin/protection/apls/default.apl.siml), translated to this addon's keys. Data: wowsims/forever (MIT, https://github.com/wowsims/forever) at ab0f00e4fc83.",
["lists"] = {
["default"] = {
{
["enabled"] = true,
["action"] = "divine_shield",
["criteria"] = "health.known&health.pct<=settings.divine_shield_health",
},
{
["enabled"] = true,
["action"] = "lay_on_hands",
["criteria"] = "health.known&health.pct<=settings.lay_on_hands_health&(!action.divine_shield.known||!buff.divine_shield.up)",
},
{
["enabled"] = true,
["action"] = "stoneform",
["criteria"] = "health.known&health.pct<=settings.stoneform_health&(!action.divine_shield.known||!buff.divine_shield.up)",
},
{
["use_off_gcd"] = 1,
["action"] = "healthstone",
["criteria"] = "health.known&health.pct<=settings.healthstone_health",
["enabled"] = true,
},
{
["use_off_gcd"] = 1,
["action"] = "healing_potion",
["criteria"] = "health.known&health.pct<=settings.healing_potion_health",
["enabled"] = true,
},
{
["use_off_gcd"] = 1,
["action"] = "templars_bulwark",
["enabled"] = true,
},
{
["use_off_gcd"] = 1,
["action"] = "judgement",
["enabled"] = true,
},
{
["use_off_gcd"] = 1,
["action"] = "swift_judgement",
["criteria"] = "(!action.judgement.known||cooldown.judgement.remains<=(cooldown.judgement.duration-0))",
["enabled"] = true,
},
{
["enabled"] = true,
["action"] = "seal_of_fury",
["criteria"] = "(buff.seal_of_fury.remains<mainhand_remains&!buff.seal_of_fury.up)",
["focus"] = 2,
},
{
["enabled"] = true,
["action"] = "consecration",
},
{
["enabled"] = true,
["action"] = "holy_shock",
["criteria"] = "(!talent.consecrated_ground.enabled||debuff.consecrated_ground.up)",
},
{
["enabled"] = true,
["action"] = "holy_shield",
["focus"] = 2,
},
{
["enabled"] = true,
["action"] = "holy_strike",
},
{
["enabled"] = true,
["action"] = "exorcism",
},
},
["precombat"] = {
{
["enabled"] = true,
["action"] = "righteous_fury",
["criteria"] = "!buff.righteous_fury.up",
},
{
["enabled"] = true,
["action"] = "retribution_aura",
["criteria"] = "!buff.retribution_aura.up",
},
{
["enabled"] = true,
["action"] = "seal_of_the_crusader",
["criteria"] = "!buff.seal_of_the_crusader.up",
},
},
},
["version"] = 20261124002,
["profile"] = "actions.precombat=righteous_fury,if=!buff.righteous_fury.up\nactions.precombat+=/retribution_aura,if=!buff.retribution_aura.up\nactions.precombat+=/seal_of_the_crusader,if=!buff.seal_of_the_crusader.up\nactions=divine_shield,if=health.known&health.pct<=settings.divine_shield_health\nactions+=/lay_on_hands,if=health.known&health.pct<=settings.lay_on_hands_health&(!action.divine_shield.known|!buff.divine_shield.up)\nactions+=/stoneform,if=health.known&health.pct<=settings.stoneform_health&(!action.divine_shield.known|!buff.divine_shield.up)\nactions+=/healthstone,use_off_gcd=1,if=health.known&health.pct<=settings.healthstone_health\nactions+=/healing_potion,use_off_gcd=1,if=health.known&health.pct<=settings.healing_potion_health\nactions+=/templars_bulwark,use_off_gcd=1\nactions+=/judgement,use_off_gcd=1\nactions+=/swift_judgement,use_off_gcd=1,if=(!action.judgement.known|cooldown.judgement.remains<=(cooldown.judgement.duration-0))\nactions+=/seal_of_fury,focus=2,if=(buff.seal_of_fury.remains<mainhand_remains&!buff.seal_of_fury.up)\nactions+=/consecration\nactions+=/holy_shock,if=(!talent.consecrated_ground.enabled|debuff.consecrated_ground.up)\nactions+=/holy_shield,focus=2\nactions+=/holy_strike\nactions+=/exorcism\n",
["spec"] = 100022,
},
},
["specMigrated"] = {
["MAGE"] = true,
["HUNTER"] = true,
["PALADIN"] = true,
},
},
},
}
