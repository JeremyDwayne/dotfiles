-- The game RuneUI's walk plays in: every ability book, a group of three, a target with debuffs, an action bar, the
-- Metrics window, and players and enemies in view. Returns what the walk changes: damage, the Metrics total,
-- crowd(on), which puts 200 more players in view or takes them away, character(name), which logs out and in as another,
-- and boss(icon), which shows the game's boss bar with that sprite on its first icon, or no boss bar for nil.
--
-- Each book by its enum, and its abilities as "STRUCT icon name".
local BOOKS = {
  NECROMANCY_ABILITY_DISPLAY_LIST = {
    "NECROMANCY_BASIC_ATTACK 30015 Basic<nbsp>Attack", "NECROMANCY_DEATH_TOUCH 30076 Touch of Death",
    "NECROMANCY_SOUL_SAP 30080 Soul Sap", "NECROMANCY_FINGER_OF_DEATH 30077 Finger of Death",
    "NECROMANCY_CONJURE_SKELETON_WARRIOR 34169 Conjure Skeleton Warrior",
    "NECROMANCY_BLOOD_SIPHON 30017 Blood Siphon", "NECROMANCY_CONJURE_PUTRID_ZOMBIE 34173 Conjure Putrid Zombie",
    "NECROMANCY_CONJURE_VENGEFUL_GHOST 34171 Conjure Vengeful Ghost", "NECROMANCY_BLOAT 30016 Bloat",
    "NECROMANCY_SOUL_STRIKE 30082 Soul Strike", "NECROMANCY_SPECTRAL_SCYTHE 30084 Spectral Scythe",
    "NECROMANCY_VOLLEY_OF_SOULS 30088 Volley of Souls",
    "NECROMANCY_CONJURE_PHANTOM_GUARDIAN 34175 Conjure Phantom Guardian",
    "NECROMANCY_CONJURE_UNDEAD_ARMY 32988 Conjure Undead Army", "NECROMANCY_DEATH_SKULLS 30074 Death Skulls",
    "NECROMANCY_LIVING_DEATH 30078 Living Death",
  },
  MAGIC_ABILITY_DISPLAY_LIST = {
    "MAGIC_BASIC_ATTACK 23399 Basic<nbsp>Attack", "MAGIC_SONIC_BOOM 27430 Sonic Wave",
    "MAGIC_DRAGONBREATH 14236 Dragon Breath", "MAGIC_IMPACT 14234 Impact", "MAGIC_COMBUST 23401 Combust",
    "MAGIC_CHAIN 15037 Chain", "MAGIC_CONCENTRATED_BLAST 13309 Concentrated Blast",
    "MAGIC_WILD_MAGIC 14239 Wild Magic", "MAGIC_CHOKE 14237 Asphyxiate", "MAGIC_SMOKE_TENDRILS 17501 Smoke Tendrils",
    "MAGIC_MAGMA_TEMPEST 15033 Magma Tempest (Targeted)", "MAGIC_MAGMA_TEMPEST_REVOLUTION 4378 Magma Tempest",
    "MAGIC_CORRUPTION 19226 Corruption Blast", "MAGIC_OVERLOAD 14242 Omnipower", "MAGIC_SUNSHINE 20183 Sunshine",
    "MAGIC_TSUNAMI 14240 Tsunami", "MAGIC_SURGE 14233 Surge", "MAGIC_CHASTISE 23725 Runic Charge",
    "MAGIC_GOLDEN_TOUCH 1520 Golden Touch", "MAGIC_SANGUINE_OFFERING 19217 Sanguine offering",
  },
  RANGED_ABILITY_DISPLAY_LIST = {
    "RANGED_BASIC_ATTACK 23726 Basic<nbsp>Attack", "RANGED_PIERCING_SHOT 23727 Piercing Shot",
    "RANGED_BINDING_SHOT 14244 Binding Shot", "RANGED_GALESHOT 23731 Galeshot", "RANGED_RICOCHET 23868 Ricochet",
    "RANGED_SNAP_SHOT 23728 Snap Shot", "RANGED_SNIPE 23729 Snipe", "RANGED_BOMBARDMENT 14251 Bombardment",
    "RANGED_RAPID_FIRE 14250 Rapid Fire", "RANGED_SHADOW_TENDRILS 20914 Shadow Tendrils",
    "RANGED_CORRUPTION 17255 Corruption Shot", "RANGED_IMBUE_SHADOWS 23761 Imbue: Shadows",
    "RANGED_HEADSHOT 23730 Deadshot", "RANGED_DEATHS_SWIFTNESS 20185 Death's Swiftness",
    "RANGED_QUIVER_AMMO_SLOT_1 15031 Quiver ammo slot 1", "RANGED_QUIVER_AMMO_SLOT_2 15032 Quiver ammo slot 2",
    "RANGED_ESCAPE 14245 Escape",
  },
  MELEE_ABILITY_DISPLAY_LIST = {
    "MELEE_BASIC_ATTACK 21235 Basic<nbsp>Attack", "ATTACK_SEVER 21237 Adaptive Strike",
    "ATTACK_ADAPTIVE_SWEEP 14211 Rend", "STRENGTH_FURY 14258 Fury", "ATTACK_BACKHAND 14212 Backhand",
    "STRENGTH_PUNISH 14257 Punish", "ATTACK_CHARGE 14208 Barge", "STRENGTH_CHAOS_ROAR 21238 Chaos Roar",
    "ATTACK_BLADED_DIVE 30331 Bladed Dive", "STRENGTH_ASSAULT 14261 Assault", "ATTACK_WHIRLWIND 14215 Hurricane",
    "ATTACK_FLURRY 14214 Flurry", "STRENGTH_DISMEMBER 21239 Dismember", "ATTACK_OVERPOWER 14216 Overpower",
    "STRENGTH_PULVERISE 14266 Pulverise", "STRENGTH_BERSERK 14264 Berserk",
    "ATTACK_METEOR_STRIKE 21363 Meteor Strike", "ATTACK_DIVE 23714 Dive",
  },
  DEFENCE_ABILITY_DISPLAY_LIST = {
    "DEFENCE_FREEDOM 14220 Freedom", "DEFENCE_BASH 14224 Bash", "DEFENCE_TAUNT 14221 Provoke",
    "DEFENCE_ANTICIPATION 14219 Anticipation", "DEFENCE_RESONANCE 14222 Resonance", "DEFENCE_DIVERT 15035 Divert",
    "DEFENCE_PREPARATION 14223 Preparation", "DEFENCE_DEVOTION 21665 Devotion", "DEFENCE_REVENGE 14227 Revenge",
    "DEFENCE_REFLECT 14225 Reflect", "DEFENCE_DEBILITATE 14226 Debilitate", "DEFENCE_HEROISM 14230 Immortality",
    "DEFENCE_RESURGENCE 14229 Rejuvenate", "DEFENCE_BARRICADE 14228 Barricade",
    "DEFENCE_NATURAL_INSTINCT 16549 Natural Instinct", "DEFENCE_STOP_ATTACKING 15036 Cease",
    "DEFENCE_UNSULLIED 1525 Unsullied", "DEFENCE_AGGRESSION 1516 Aggression",
  },
  CONSTITUTION_ABILITY_DISPLAY_LIST = {
    "CONSTITUTION_SACRIFICE 21666 Sacrifice", "CONSTITUTION_SIPHON 18764 Siphon",
    "CONSTITUTION_TUSKA_WRATH 8861 Tuska's Wrath", "CONSTITUTION_STORM_SHARDS 19227 Storm Shards",
    "CONSTITUTION_SHATTER 19228 Shatter", "CONSTITUTION_REPRISAL 799 Reprisal",
    "CONSTITUTION_GUTHIX_BLESSING 16558 Guthix's Blessing", "CONSTITUTION_SURGING_ONSLAUGHT 19289 Onslaught",
    "CONSTITUTION_ICE_ASYLUM 17503 Ice Asylum", "CONSTITUTION_SPECIAL_ATTACK 26105 Weapon Special Attack",
    "CONSTITUTION_ALCHEMICAL_HYDRIX_AMULET 10231 Essence of Finality", "EAT_FOOD 19210 Eat Food",
    "CONSTITUTION_INCITE 14268 Incite", "CONSTITUTION_INGENUITY_OF_THE_HUMANS 1521 Ingenuity of the Humans",
    "CONSTITUTION_DEMON_SLAYER 1517 Demon Slayer", "CONSTITUTION_DRAGON_SLAYER 1518 Dragon Slayer",
    "CONSTITUTION_UNDEAD_SLAYER 1524 Undead Slayer", "CONSTITUTION_LIMITLESS 1522 Limitless",
    "CONSTITUTION_SLAYING 1523 Slayer's Insight", "CONSTITUTION_FEROCIOUS 1519 Kuradal's Favour",
    "CONSTITUTION_VAMPYRE_SLAYER 19212 Vampyre Slayer", "CONSTITUTION_VITAL_DRAIN 19213 Vital Drain",
    "CONSTITUTION_BARB_BALANCED_STANCE 16854 Balanced Stance",
    "CONSTITUTION_BARB_DEFENSIVE_STANCE 16853 Defensive Stance",
    "CONSTITUTION_BARB_AGGRESSIVE_STANCE 16852 Aggressive Stance", "CONSTITUTION_BARB_SHOUT_TOFU 16864 Shout - Tofu",
    "CONSTITUTION_BARB_SHOUT_CRACKERS 16865 Shout - Crackers", "CONSTITUTION_BARB_SHOUT_WORMS 16866 Shout - Worms",
    "CONSTITUTION_BARB_SHOUT_RED 16861 Shout - Red Egg", "CONSTITUTION_BARB_SHOUT_GREEN 16862 Shout - Green Egg",
    "CONSTITUTION_BARB_SHOUT_BLUE 16863 Shout - Blue Egg",
    "CONSTITUTION_BARB_SHOUT_WORMS_POISON 16859 Shout - Poisoned Worms",
    "CONSTITUTION_BARB_SHOUT_TOFU_POISON 16858 Shout - Poisoned Tofu",
    "CONSTITUTION_BARB_SHOUT_MEAT_POISON 16860 Shout - Poisoned Meat",
    "CONSTITUTION_BARB_SHOUT_CONTROLLED 16857 Shout - Balanced Stance",
    "CONSTITUTION_BARB_SHOUT_AGGRESSIVE 16855 Shout - Aggressive Stance",
    "CONSTITUTION_BARB_SHOUT_DEFENSIVE 16856 Shout - Defensive Stance",
  },
  NECROMANCY = {
    "NECROMANCY_BASIC_ATTACK 30015 Basic<nbsp>Attack", "NECROMANCY_DEATH_TOUCH 30076 Touch of Death",
    "NECROMANCY_FINGER_OF_DEATH 30077 Finger of Death",
    "NECROMANCY_CONJURE_SKELETON_WARRIOR 34169 Conjure Skeleton Warrior", "NECROMANCY_SOUL_SAP 30080 Soul Sap",
    "NECROMANCY_SOUL_STRIKE 30082 Soul Strike", "NECROMANCY_TELEPORT_UNDERWORLD_HUB 30715 City of Um Teleport",
    "NECROMANCY_VOLLEY_OF_SOULS 30088 Volley of Souls", "NECROMANCY_LIFE_TRANSFER 30704 Life Transfer",
    "NECROMANCY_CONJURE_PUTRID_ZOMBIE 34173 Conjure Putrid Zombie",
    "NECROMANCY_LESSER_BONE_SHIELD 30697 Lesser Bone Shield",
    "NECROMANCY_CONJURE_VENGEFUL_GHOST 34171 Conjure Vengeful Ghost",
    "NECROMANCY_GREATER_BONE_SHIELD 30628 Greater Bone Shield", "NECROMANCY_BLOAT 30016 Bloat",
    "NECROMANCY_THREADS_OF_FATE 30734 Threads of Fate", "NECROMANCY_BLOOD_SIPHON 30017 Blood Siphon",
    "NECROMANCY_INVOKE_DEATH 30702 Invoke Death", "NECROMANCY_SPECTRAL_SCYTHE 30084 Spectral Scythe",
    "NECROMANCY_DARKNESS 30700 Darkness", "NECROMANCY_DEATH_SKULLS 30074 Death Skulls",
    "NECROMANCY_SPLIT_SOUL 30706 Split Soul", "NECROMANCY_LIVING_DEATH 30078 Living Death",
    "NECROMANCY_INVOKE_LORD_OF_BONES 33147 Invoke Lord of Bones",
    "NECROMANCY_CONJURE_UNDEAD_ARMY 32988 Conjure Undead Army", "NECROMANCY_TELEPORT_UNGAEL 33716 Ungael Teleport",
    "NECROMANCY_CONJURE_PHANTOM_GUARDIAN 34175 Conjure Phantom Guardian",
    "NECROMANCY_INVOKE_ARISEN_FLESH 24805 Invoke Arisen Flesh",
  },
}
-- The abilities with a cooldown var.
local COOLDOWNS = [[
  ATTACK_ADAPTIVE_SWEEP ATTACK_BACKHAND ATTACK_BLADED_DIVE ATTACK_CHARGE ATTACK_FLURRY ATTACK_METEOR_STRIKE
  ATTACK_OVERPOWER ATTACK_SEVER ATTACK_WHIRLWIND CONSTITUTION_DEMON_SLAYER CONSTITUTION_DRAGON_SLAYER
  CONSTITUTION_FEROCIOUS CONSTITUTION_GUTHIX_BLESSING CONSTITUTION_ICE_ASYLUM CONSTITUTION_INGENUITY_OF_THE_HUMANS
  CONSTITUTION_LIMITLESS CONSTITUTION_REPRISAL CONSTITUTION_SACRIFICE CONSTITUTION_SHATTER CONSTITUTION_SIPHON
  CONSTITUTION_SLAYING CONSTITUTION_STORM_SHARDS CONSTITUTION_SURGING_ONSLAUGHT CONSTITUTION_TUSKA_WRATH
  CONSTITUTION_UNDEAD_SLAYER CONSTITUTION_VAMPYRE_SLAYER CONSTITUTION_VITAL_DRAIN DEFENCE_AGGRESSION
  DEFENCE_ANTICIPATION DEFENCE_BARRICADE DEFENCE_BASH DEFENCE_DEBILITATE DEFENCE_DEVOTION DEFENCE_DIVERT
  DEFENCE_FREEDOM DEFENCE_HEROISM DEFENCE_NATURAL_INSTINCT DEFENCE_PREPARATION DEFENCE_REFLECT DEFENCE_RESONANCE
  DEFENCE_RESURGENCE DEFENCE_REVENGE DEFENCE_STOP_ATTACKING DEFENCE_TAUNT DEFENCE_UNSULLIED MAGIC_CHAIN
  MAGIC_CHASTISE MAGIC_CHOKE MAGIC_COMBUST MAGIC_CONCENTRATED_BLAST MAGIC_CORRUPTION MAGIC_DRAGON_BREATH
  MAGIC_GOLDEN_TOUCH MAGIC_IMPACT MAGIC_MAGMA_TEMPEST MAGIC_OVERLOAD MAGIC_SANGUINE_OFFERING MAGIC_SMOKE_TENDRILS
  MAGIC_SONIC_BOOM MAGIC_SUNSHINE MAGIC_SURGE MAGIC_TSUNAMI MAGIC_WILD_MAGIC MELEE_DISMEMBER NECROMANCY_BLOAT
  NECROMANCY_BLOOD_SIPHON NECROMANCY_CONJURE_PHANTOM_GUARDIAN NECROMANCY_CONJURE_PUTRID_ZOMBIE
  NECROMANCY_CONJURE_SKELETON_WARRIOR NECROMANCY_CONJURE_UNDEAD_ARMY NECROMANCY_CONJURE_VENGEFUL_GHOST
  NECROMANCY_DARKNESS NECROMANCY_DEATH_SKULLS NECROMANCY_DEATH_TOUCH NECROMANCY_FINGER_OF_DEATH
  NECROMANCY_INVOKE_ARISEN_FLESH NECROMANCY_INVOKE_DEATH NECROMANCY_INVOKE_LORD_OF_BONES NECROMANCY_LIFE_TRANSFER
  NECROMANCY_LIVING_DEATH NECROMANCY_SOUL_SAP NECROMANCY_SOUL_STRIKE NECROMANCY_SPECTRAL_SCYTHE NECROMANCY_SPLIT_SOUL
  NECROMANCY_THREADS_OF_FATE NECROMANCY_VOLLEY_OF_SOULS RANGED_BINDING_SHOT RANGED_BOMBARDMENT RANGED_CORRUPTION
  RANGED_DEATHS_SWIFTNESS RANGED_ESCAPE RANGED_GALESHOT RANGED_HEADSHOT RANGED_IMBUE_SHADOWS RANGED_PIERCING_SHOT
  RANGED_RAPID_FIRE RANGED_RICOCHET RANGED_SHADOW_TENDRILS RANGED_SNAP_SHOT RANGED_SNIPE STRENGTH_ASSAULT
  STRENGTH_BERSERK STRENGTH_CHAOS_ROAR STRENGTH_FURY STRENGTH_PULVERISE STRENGTH_PUNISH
]]

return function(fake)
  local P = config.Param
  local function struct(row)
    local name, icon, title = row:match("^(%S+) (%d+) (.*)$")
    local values = { [P.COMBATV2_ABILITY_NAME] = title, [P.COMBATV2_ABILITY_ICON] = tonumber(icon), [P.COMBATV2_ABILITY_COOLDOWN] = 17 }
    local s = { configName = "COMBATV2_ABILITY_" .. name }
    function s:HasParam(p) return values[p] ~= nil end
    function s:GetParamValue(p) return values[p] end
    return s
  end
  local enums = {}
  for book, rows in pairs(BOOKS) do
    local values = {}
    for i, row in ipairs(rows) do values[i] = { i, struct(row) } end
    enums["COMBATV2_ABILITIES_" .. book] = { values = values }
  end
  rawset(config, "Enum", enums)
  for name in COOLDOWNS:gmatch("%S+") do fake.var("VarPlayer", "COMBATV2_COOLDOWN_" .. name .. "_START", 0) end
  fake.var("VarPlayer", "LIFEPOINTS", 9900)
  fake.var("VarPlayer", "SA_ENERGY", 800)
  fake.var("VarPlayer", "COMBATV2_MAINHAND_STYLE", 37)
  fake.var("VarPlayer", "COMBATV2_BUFF_NECROMANCY_NECROSIS_STACKS", 4)
  fake.var("VarPlayer", "COMBATV2_BUFF_NECROMANCY_RESIDUAL_SOUL_STACKS", 2)
  fake.var("VarPlayer", "LORE_FOLLOWER_LIFEPOINTS", 5000)
  fake.var("VarPlayer", "LORE_FOLLOWER_BASE_LIFEPOINTS", 11000)
  fake.var("VarPlayer", "LORE_SPELL_POINTS", 30)
  -- The item ids the ammo in use is told by.
  for name, item in pairs({ EGWD_BIK_CRITICAL_ARROW = 52299, EGWD_BIK_CRITICAL_ARROW_5 = 52303, DINARROW_WEN = 53060 }) do
    id.Obj[name] = item
  end
  local st = function(c) return c & 0xFFFF end
  local C, I = id.Component, id.Interface
  local function comp(name, cat, dyn, fields)
    local full = C[name]
    fields.visibleGlobal = fields.visibleGlobal == nil and true or fields.visibleGlobal
    return fake.component({ full >> 16, full & 0xFFFF, cat, dyn }, fields)
  end
  fake.player.entity = { displayName = "Oakhelm" }
  fake.var("VarPlayer", "PRAYER_POINTS_VAR", 7000)
  fake.var("VarPlayer", "PRAYER_POINTS", 7000)
  fake.var("VarPlayer", "COMBATV2_OFFHAND_STYLE", 37)
  fake.var("VarPlayer", "COMBATV2_PLAYER_IS_IN_COMBAT", 1)
  fake.var("VarPlayer", "NPCTARGET", 77)
  fake.var("VarClient", "COMBATV2_TARGET_SIDE_PANEL_HEALTH", 80)
  fake.var("VarClient", "WORLDMAP_FOCUS", -1)
  comp("TOPLEVEL_V2_COMBAT_BAR__PLAYER_HEALTH_BAR", 0, 8, { content = "9,900/10,500" })
  comp("TOPLEVEL_V2_COMBAT_BAR__PLAYER_PRAYER_BAR", 0, 8, { content = "700/990" })
  comp("TOPLEVEL_V2_TARGET_INFO__NAME", nil, nil, { content = "Vorago" })
  comp("TOPLEVEL_V2_TARGET_INFO__ENTITY_HEALTH_LEFT", nil, nil, { content = "80,000" })
  for i = 0, 11 do
    comp("TOPLEVEL_V2_TARGET_INFO__GRAPHIC_" .. i, nil, nil, { spriteID = i < 2 and 30000 + i or -1 })
  end
  local bar1 = st(C.TOPLEVEL_V2_COMBAT_BAR__PRAYER_BG_1)
  local icons = { 30076, 30080, 30077, 30016, 30074, 30078, 30017, 32988, 20183, 14236, 20185, 23729, 14264, 14258 }
  local mains = {}
  for i, sprite in ipairs(icons) do
    local base = bar1 + (i - 1) * 13
    mains[i] = fake.component({ I.TOPLEVEL_V2_COMBAT_BAR, base + 2 }, { spriteID = sprite, rgb = i == 4 and 0x333333 or 0xffffff, visibleGlobal = true })
    fake.component({ I.TOPLEVEL_V2_COMBAT_BAR, base }, { alpha = 1, visibleGlobal = true })
    fake.component({ I.TOPLEVEL_V2_COMBAT_BAR, base + 1 }, { alpha = 1, visibleGlobal = true })
    fake.component({ I.TOPLEVEL_V2_COMBAT_BAR, base + 9 }, { content = tostring(i), alpha = 1, visibleGlobal = true })
  end
  fake.component({ I.TOPLEVEL_V2_COMBAT_BAR, 0 }, { alpha = 1, visibleGlobal = true })
  comp("TOPLEVEL_V2_MINIMAP__MINIMAP", nil, nil, { xyGlobal = { x = 1500, y = 10 }, width = 200, height = 200 })
  comp("TOPLEVEL_V2_MINIMAP__CLOCK_TEXT", nil, nil, { content = "22:43" })
  -- A group of three in the game's group window.
  comp("GROUP_CHILD__BUILD_AREA", nil, nil, {})
  comp("GROUP_CHILD__BUILD_AREA", 0, 0, { content = "Oakhelm's group" })
  for r, name in ipairs({ "Oakhelm", "Zuk", "Kerapac" }) do
    local first = (r - 1) * 23
    comp("GROUP_CHILD__BUILD_AREA", 0, first + 1, { content = name })
    comp("GROUP_CHILD__BUILD_AREA", 0, first + 13, { xyGlobal = { x = 20, y = 100 + 30 * r }, width = 24, height = 24 })
    comp("GROUP_CHILD__BUILD_AREA", 0, first + 15, { spriteID = r == 1 and 1000 or -1 })
    comp("GROUP_CHILD__BUILD_AREA", 0, first + 23, { content = (9000 - r * 1000) .. "/10000" })
    comp("GROUP_CHILD__CLICK_AREA", 0, r - 1, { xyGlobal = { x = 20, y = 100 + 30 * r }, width = 200, height = 30 })
  end
  comp("GROUP_CHILD__SCROLLING_AREA", nil, nil, { xyGlobal = { x = 20, y = 90 }, width = 220, height = 300 })
  local metrics = comp("TELEMETRY__TELEMETRY_WINDOW_CONTENT", nil, nil, {})
  local row = comp("TELEMETRY__COMBAT_DRAW_LAYER", nil, nil, {})
  local dmg
  for i, text in ipairs({ "Dmg", "DPM", "0", "0" }) do
    local full = C.TELEMETRY__COMBAT_DRAW_LAYER
    local c = fake.component({ full >> 16, full & 0xFFFF, 0, 5 + i }, { content = text, visibleGlobal = true }, row)
    if i == 3 then dmg = c end
  end
  fake.var("VarPlayer", "TELEMETRY_SHOW_PRECISE_VALUES", 1)
  -- One in view, x tiles east and z north of the player.
  local function entity(uid, name, x, z)
    z = z or 0
    return fake.counted({ uid = uid, displayName = name, isValid = true, facing = 90,
      coordGrid = fake.counted({ x = 3000 + x, z = 3000 + z }),
      position = fake.counted({ x = 5120 + 512 * x, y = 0, z = 5120 + 512 * z }), aabb = fake.counted({ minY = 0, maxY = 900 }),
      config = fake.counted({ attackOpIndex = uid % 2, overlayHeight = 600 }) })
  end
  local players = { entity(1, "Oakhelm", 0), entity(2, "Zuk", 1), entity(3, "Stranger", 3) }
  local crowded = { table.unpack(players) }
  -- Half stand on 12 tiles, as at a bank, and the rest are spread over 121 by 121.
  for i = 1, 100 do
    crowded[#crowded + 1] = entity(1000 + i, "Banker " .. i, i % 4, i % 3)
    crowded[#crowded + 1] = entity(2000 + i, "Passer-by " .. i, i * 37 % 121 - 60, i * 53 % 121 - 60)
  end
  local inView = players
  local npcs = { entity(101, "Vorago", 2), entity(103, "Goblin", 4) }
  _G.PlayerList = { All = function() return inView end, Self = function() return inView[1] end }
  _G.NPCList = { All = function() return npcs end, ByUID = function(u) return u == 77 and { npcs[1] } or {} end }
  _G.Camera = { IsAvailable = function() return true end, GetPosition = function() return { x = 5120, y = 3000, z = 0 } end,
    GetFocusPosition = function() return { x = 5120, y = 0, z = 5120 } end }
  _G.Vector3 = { new = function(x, y, z) return { x = x, y = y, z = z } end }
  _G.ScreenConvert = { Vector3ToScreen = function(v)
    return fake.counted({ x = v.x / 6, y = 600 - v.y / 10 })
  end }
  _G.Plugin = { resources = { ribbon = { loaded = true }, ring = { loaded = true } } }
  _G.Player.GetLevelCapped = function() return 99 end
  -- About as many items as the game has, one in four of them worn.
  rawset(config, "Obj", { FromID = function(i)
    if i % 977 == 0 then return { name = "Grimoire " .. i, interfaceOpNames = { [2] = "Wield" } } end
    if i % 4 == 0 and i < 58000 then return { name = "Worn item " .. i, interfaceOpNames = { "Wear" } } end
    return { name = i % 211 == 0 and "Arrow " .. i or "null", interfaceOpNames = {} }
  end })
  local world = { damage = dmg }
  function world.crowd(on) inView = on and crowded or players end
  function world.character(name)
    fake.fire("GameStateChanged", { newState = GameState.LOBBY })
    fake.player.entity = { displayName = name }
    players[1] = entity(1, name, 0)
    crowded[1] = players[1]
    fake.fire("GameStateChanged", { newState = GameState.GAME })
  end
  function world.boss(icon)
    local struct = icon and { id = 900, HasParam = function() return false end }
    fake.var("VarPlayer", "ACTIVITY_PROGRESS_BAR_ACTIVE_STRUCT", struct)
    fake.var("VarPlayer", "ACTIVITY_PROGRESS_BAR_ACTIVE_PROGRESS", icon and 60000)
    fake.var("VarPlayer", "ACTIVITY_PROGRESS_BAR_ACTIVE_MAX_PROGRESS", icon and 100000)
    fake.var("VarClient", "ACTIVITY_PROGRESS_BAR_ACTIVE_NAME", icon and "Vorago" or "")
    comp("ACTIVITY_BUFF_BAR__BUFF_1", 0, 0, { spriteID = icon or -1 })
    comp("ACTIVITY_BUFF_BAR__BUFF_1", 0, 1, { content = "3" })
  end
  return world
end
