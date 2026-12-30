-- Path of Building
--
-- Module: Calc Setup
-- Initialises the environment for calculations.
--
---@class Calcs
local calcs = require("Modules.CalcBase")

local pairs = pairs
local ipairs = ipairs
local t_insert = table.insert
local t_remove = table.remove
local m_min = math.min
local m_max = math.max

local tempTable1 = { }
local gemSocketColours = { "R", "G", "B" }

local function getMatchingSocketQuality(env, groupCfg, gemInstance, socketIndex)
	local item = groupCfg.slotName and env.player.itemList[groupCfg.slotName]
	local sockets = item and item.sockets
	if not sockets then
		return 0
	elseif sockets.colourAlwaysMatches then
		return data.misc.MatchingSocketQualityBonus
	end
	local grantedEffect = gemInstance.grantedEffect or (gemInstance.gemData and gemInstance.gemData.grantedEffect)
	local gemColour = grantedEffect and grantedEffect.color and gemSocketColours[grantedEffect.color]
	local socket = socketIndex and sockets[socketIndex]
	return gemColour and socket and socket.color == gemColour and data.misc.MatchingSocketQualityBonus or 0
end

-- Initialise modifier database with stats and conditions common to all actors
function calcs.initModDB(env, modDB)
	modDB:NewMod("FireResistMax", "BASE", data.characterConstants["base_maximum_all_resistances_%"], "Base")
	modDB:NewMod("ColdResistMax", "BASE", data.characterConstants["base_maximum_all_resistances_%"], "Base")
	modDB:NewMod("LightningResistMax", "BASE", data.characterConstants["base_maximum_all_resistances_%"], "Base")
	modDB:NewMod("ChaosResistMax", "BASE", data.characterConstants["base_maximum_all_resistances_%"], "Base")
	modDB:NewMod("TotemFireResistMax", "BASE", data.characterConstants["base_maximum_all_resistances_%"], "Base")
	modDB:NewMod("TotemColdResistMax", "BASE", data.characterConstants["base_maximum_all_resistances_%"], "Base")
	modDB:NewMod("TotemLightningResistMax", "BASE", data.characterConstants["base_maximum_all_resistances_%"], "Base")
	modDB:NewMod("TotemChaosResistMax", "BASE", data.characterConstants["base_maximum_all_resistances_%"], "Base")
	modDB:NewMod("BlockChanceMax", "BASE", data.characterConstants["maximum_block_%"], "Base")
	modDB:NewMod("SpellBlockChanceMax", "BASE", data.characterConstants["base_maximum_spell_block_%"], "Base")
	modDB:NewMod("SpellDodgeChanceMax", "BASE", 75, "Base")
	modDB:NewMod("ChargeDuration", "BASE", 10, "Base")
	modDB:NewMod("PowerChargesMax", "BASE", data.characterConstants["max_power_charges"], "Base")
	modDB:NewMod("FrenzyChargesMax", "BASE", data.characterConstants["max_frenzy_charges"], "Base")
	modDB:NewMod("EnduranceChargesMax", "BASE", data.characterConstants["max_endurance_charges"], "Base")
	modDB:NewMod("SiphoningChargesMax", "BASE", 0, "Base")
	modDB:NewMod("ChallengerChargesMax", "BASE", 0, "Base")
	modDB:NewMod("BlitzChargesMax", "BASE", 0, "Base")
	modDB:NewMod("InspirationChargesMax", "BASE", data.characterConstants["maximum_righteous_charges"], "Base")
	modDB:NewMod("CrabBarriersMax", "BASE", 0, "Base")
	modDB:NewMod("BrutalChargesMax", "BASE", 0, "Base")
	modDB:NewMod("BrineChargesMax", "BASE", 0, "Base")
	modDB:NewMod("PhysicalDamageGainAsCold", "BASE", data.characterConstants["physical_damage_%_to_add_as_cold_per_brine_charge"], "Base", { type = "Multiplier", var = "BrineCharge" })
	modDB:NewMod("PhysicalDamageGainAsLightning", "BASE", data.characterConstants["physical_damage_%_to_add_as_lightning_per_brine_charge"], "Base", { type = "Multiplier", var = "BrineCharge" })
	modDB:NewMod("AbsorptionChargesMax", "BASE", 0, "Base")
	modDB:NewMod("AfflictionChargesMax", "BASE", 0, "Base")
	modDB:NewMod("BloodChargesMax", "BASE", data.characterConstants["maximum_blood_scythe_charges"], "Base")
	modDB:NewMod("MaxLifeLeechRate", "BASE", data.characterConstants["maximum_life_leech_rate_%_per_minute"] / 60, "Base")
	modDB:NewMod("MaxManaLeechRate", "BASE", data.characterConstants["maximum_mana_leech_rate_%_per_minute"] / 60, "Base")
	modDB:NewMod("ImpaleStacksMax", "BASE", data.characterConstants["impaled_debuff_number_of_reflected_hits"], "Base")
	modDB:NewMod("SoulEaterMax", "BASE", data.characterConstants["soul_eater_maximum_stacks"], "Base")
	modDB:NewMod("BleedStacksMax", "BASE", 1, "Base")
	modDB:NewMod("MaxEnergyShieldLeechRate", "BASE", 10, "Base")
	modDB:NewMod("MaxLifeLeechInstance", "BASE", data.characterConstants["maximum_life_leech_amount_per_leech_%_max_life"] , "Base")
	modDB:NewMod("MaxManaLeechInstance", "BASE", data.characterConstants["maximum_mana_leech_amount_per_leech_%_max_mana"], "Base")
	modDB:NewMod("MaxEnergyShieldLeechInstance", "BASE", data.characterConstants["maximum_energy_shield_leech_amount_per_leech_%_max_energy_shield"], "Base")
	modDB:NewMod("TrapThrowingTime", "BASE", 0.6, "Base")
	modDB:NewMod("MineLayingTime", "BASE", 0.3, "Base")
	modDB:NewMod("WarcryCastTime", "BASE", 0.8, "Base")
	modDB:NewMod("TotemPlacementTime", "BASE", 0.6, "Base")
	modDB:NewMod("BallistaPlacementTime", "BASE", 0.5, "Base")
	modDB:NewMod("ActiveTotemLimit", "BASE", data.characterConstants["base_number_of_totems_allowed"], "Base")
	modDB:NewMod("ShockStacksMax", "BASE", 1, "Base")
	modDB:NewMod("ScorchStacksMax", "BASE", 1, "Base")
	modDB:NewMod("MovementSpeed", "INC", -30, "Base", { type = "Condition", var = "Maimed" })
	modDB:NewMod("DamageTaken", "INC", 10, "Base", ModFlag.Attack, { type = "Condition", var = "Intimidated"})
	modDB:NewMod("DamageTaken", "INC", 10, "Base", ModFlag.Attack, { type = "Condition", var = "Intimidated", neg = true}, { type = "Condition", var = "Party:Intimidated"})
	modDB:NewMod("DamageTaken", "INC", 10, "Base", ModFlag.Spell, { type = "Condition", var = "Unnerved"})
	modDB:NewMod("DamageTaken", "INC", 10, "Base", ModFlag.Spell, { type = "Condition", var = "Unnerved", neg = true}, { type = "Condition", var = "Party:Unnerved"})
	modDB:NewMod("Damage", "MORE", -10, "Base", { type = "Condition", var = "Debilitated"}, { type = "GlobalEffect", effectName = "Debilitated", effectType = "Debuff"})
	modDB:NewMod("MovementSpeed", "MORE", -20, "Base", { type = "Condition", var = "Debilitated"}, { type = "GlobalEffect", effectName = "Debilitated", effectType = "Debuff"})
	modDB:NewMod("Damage", "MORE", -10, "Base", { type = "Condition", var = "MalignantMadness"}, { type = "GlobalEffect", effectName = "Malignant Madness", effectType = "Debuff"})
	modDB:NewMod("ActionSpeed", "INC", -10, "Base", { type = "Condition", var = "MalignantMadness"}, { type = "GlobalEffect", effectName = "Malignant Madness", effectType = "Debuff"})
	modDB:NewMod("Condition:Burning", "FLAG", true, "Base", { type = "IgnoreCond" }, { type = "Condition", var = "Ignited" })
	modDB:NewMod("Condition:Poisoned", "FLAG", true, "Base", { type = "IgnoreCond" }, { type = "MultiplierThreshold", var = "PoisonStack", threshold = 1 })
	modDB:NewMod("Blind", "FLAG", true, "Base", { type = "Condition", var = "Blinded" })
	modDB:NewMod("Chill", "FLAG", true, "Base", { type = "Condition", var = "Chilled" })
	modDB:NewMod("Freeze", "FLAG", true, "Base", { type = "Condition", var = "Frozen" })
	modDB:NewMod("Fortify", "FLAG", true, "Base", { type = "Condition", var = "Fortify" })
	modDB:NewMod("Fortified", "FLAG", true, "Base", { type = "Condition", var = "Fortified" })
	modDB:NewMod("Excommunicated", "FLAG", true, "Base", { type = "Condition", var = "Excommunicated" })
	modDB:NewMod("Fanaticism", "FLAG", true, "Base", { type = "Condition", var = "Fanaticism" })
	modDB:NewMod("Onslaught", "FLAG", true, "Base", { type = "Condition", var = "Onslaught" })
	modDB:NewMod("UnholyMight", "FLAG", true, "Base", { type = "Condition", var = "UnholyMight" })
	modDB:NewMod("ChaoticMight", "FLAG", true, "Base", { type = "Condition", var = "ChaoticMight" })
	modDB:NewMod("Tailwind", "FLAG", true, "Base", { type = "Condition", var = "Tailwind" })
	modDB:NewMod("Adrenaline", "FLAG", true, "Base", { type = "Condition", var = "Adrenaline" })
	modDB:NewMod("AccelerationShrine", "FLAG", true, "Base", { type = "Condition", var = "AccelerationShrine" })
	modDB:NewMod("BrutalShrine", "FLAG", true, "Base", { type = "Condition", var = "BrutalShrine" })
	modDB:NewMod("DiamondShrine", "FLAG", true, "Base", { type = "Condition", var = "DiamondShrine" })
	modDB:NewMod("DivineShrine", "FLAG", true, "Base", { type = "Condition", var = "DivineShrine" })
	modDB:NewMod("EchoingShrine", "FLAG", true, "Base", { type = "Condition", var = "EchoingShrine" })
	modDB:NewMod("GloomShrine", "FLAG", true, "Base", { type = "Condition", var = "GloomShrine" })
	modDB:NewMod("GreaterFreezingShrine", "FLAG", true, "Base", { type = "Condition", var = "GreaterFreezingShrine" })
	modDB:NewMod("GreaterShockingShrine", "FLAG", true, "Base", { type = "Condition", var = "GreaterShockingShrine" })
	modDB:NewMod("GreaterSkeletalShrine", "FLAG", true, "Base", { type = "Condition", var = "GreaterSkeletalShrine" })
	modDB:NewMod("ImpenetrableShrine", "FLAG", true, "Base", { type = "Condition", var = "ImpenetrableShrine" })
	modDB:NewMod("MassiveShrine", "FLAG", true, "Base", { type = "Condition", var = "MassiveShrine" })
	modDB:NewMod("ReplenishingShrine", "FLAG", true, "Base", { type = "Condition", var = "ReplenishingShrine" })
	modDB:NewMod("ResistanceShrine", "FLAG", true, "Base", { type = "Condition", var = "ResistanceShrine" })
	modDB:NewMod("ResonatingShrine", "FLAG", true, "Base", { type = "Condition", var = "ResonatingShrine" })
	modDB:NewMod("LesserAccelerationShrine", "FLAG", true, "Base", { type = "Condition", var = "LesserAccelerationShrine" }, { type = "Condition", var = "AccelerationShrine", neg = true })
	modDB:NewMod("LesserBrutalShrine", "FLAG", true, "Base", { type = "Condition", var = "LesserBrutalShrine" }, { type = "Condition", var = "BrutalShrine", neg = true })
	modDB:NewMod("LesserImpenetrableShrine", "FLAG", true, "Base", { type = "Condition", var = "LesserImpenetrableShrine" }, { type = "Condition", var = "ImpenetrableShrine", neg = true })
	modDB:NewMod("LesserMassiveShrine", "FLAG", true, "Base", { type = "Condition", var = "LesserMassiveShrine" }, { type = "Condition", var = "MassiveShrine", neg = true })
	modDB:NewMod("LesserReplenishingShrine", "FLAG", true, "Base", { type = "Condition", var = "LesserReplenishingShrine" }, { type = "Condition", var = "ReplenishingShrine", neg = true })
	modDB:NewMod("LesserResistanceShrine", "FLAG", true, "Base", { type = "Condition", var = "LesserResistanceShrine" }, { type = "Condition", var = "ResistanceShrine", neg = true })
	modDB:NewMod("BloodShrineOfRats", "FLAG", true, "Base", { type = "Condition", var = "BloodShrineOfRats" })
	modDB:NewMod("BloodShrineOfLocusts", "FLAG", true, "Base", { type = "Condition", var = "BloodShrineOfLocusts" })
	modDB:NewMod("BloodShrineOfToads", "FLAG", true, "Base", { type = "Condition", var = "BloodShrineOfToads" })
	modDB:NewMod("BloodShrineOfCrows", "FLAG", true, "Base", { type = "Condition", var = "BloodShrineOfCrows" })
	modDB:NewMod("BloodShrineOfBats", "FLAG", true, "Base", { type = "Condition", var = "BloodShrineOfBats" })
	modDB:NewMod("AlchemistsGenius", "FLAG", true, "Base", { type = "Condition", var = "AlchemistsGenius" })
	modDB:NewMod("LuckyHits", "FLAG", true, "Base", { type = "Condition", var = "LuckyHits" })
	modDB:NewMod("Convergence", "FLAG", true, "Base", { type = "Condition", var = "Convergence" })
	modDB:NewMod("PhysicalDamageReduction", "BASE", -15, "Base", { type = "Condition", var = "Crushed" })
	modDB:NewMod("CritChanceCap", "BASE", 100, "Base")
	modDB.conditions["Buffed"] = env.mode_buffs
	modDB.conditions["Combat"] = env.mode_combat
	modDB.conditions["Effective"] = env.mode_effective
end

local function hasDynamicDivisor(db)
	if db then
		for _, mods in pairs(db.mods) do
			for _, mod in ipairs(mods) do
				for _, tag in ipairs(mod) do
					if tag.divVar then
						return true
					end
				end
			end
		end
	end
end

-- Replacing a modifier changes its bucket. Dynamic divisors also write into
-- individual tags, which cannot be shared between successive candidates.
function calcs.canShareBaseMods(player, enemy, minion)
	return not (hasDynamicDivisor(player) or hasDynamicDivisor(enemy) or hasDynamicDivisor(minion))
end

local allocationCountStats = {
	allocatedNotableCount = "Multiplier:AllocatedNotable",
	allocatedKeystoneCount = "Multiplier:AllocatedKeystone",
	allocatedMasteryCount = "Multiplier:AllocatedMastery",
	allocatedMasteryTypeCount = "Multiplier:AllocatedMasteryType",
}

function calcs.getAllocatedNodeCounts(spec)
	return {
		allocatedNotableCount = spec.allocatedNotableCount,
		allocatedKeystoneCount = spec.allocatedKeystoneCount,
		allocatedMasteryCount = spec.allocatedMasteryCount,
		allocatedMasteryTypeCount = spec.allocatedMasteryTypeCount,
		allocatedMasteryTypes = copyTable(spec.allocatedMasteryTypes),
		allocatedTattooTypes = copyTable(spec.allocatedTattooTypes),
	}
end

-- Shared by real allocation overrides and the non-mutating relevance probe.
function calcs.updateAllocatedNodeCounts(counts, node, delta)
	if node.type == "Mastery" then
		counts.allocatedMasteryCount = counts.allocatedMasteryCount + delta
		local previous = counts.allocatedMasteryTypes[node.name] or 0
		local current = previous + delta
		counts.allocatedMasteryTypes[node.name] = current
		if previous == 0 and current > 0 then
			counts.allocatedMasteryTypeCount = counts.allocatedMasteryTypeCount + 1
		elseif previous > 0 and current == 0 then
			counts.allocatedMasteryTypeCount = counts.allocatedMasteryTypeCount - 1
		end
	elseif node.type == "Notable" then
		counts.allocatedNotableCount = counts.allocatedNotableCount + delta
	elseif node.type == "Keystone" then
		counts.allocatedKeystoneCount = counts.allocatedKeystoneCount + delta
	end
	if node.isTattoo and node.overrideType then
		local previous = counts.allocatedTattooTypes[node.overrideType]
		if previous or delta > 0 then
			counts.allocatedTattooTypes[node.overrideType] = (previous or 0) + delta
		end
	end
end

function calcs.addAllocatedNodeCountMods(modDB, counts)
	for field, stat in pairs(allocationCountStats) do
		local count = counts[field]
		if count and count > 0 then
			modDB:NewMod(stat, "BASE", count)
		end
	end
	local lifeMastery = counts.allocatedMasteryTypes["Life Mastery"]
	if lifeMastery and lifeMastery > 0 then
		modDB:NewMod("Multiplier:AllocatedLifeMastery", "BASE", lifeMastery)
	end
	for tattooType, count in pairs(counts.allocatedTattooTypes) do
		modDB.multipliers[tattooType] = count
	end
end

-- Probe native contributions without exposing live node or radius-jewel state.
function calcs.probeNodeContribution(env, node)
	if type(node) ~= "table" or not node.id or not node.modList then
		return nil
	end
	for _, rad in pairs(env.radiusJewelList) do
		if rad.nodes[node.id] then
			return nil
		end
	end
	if env.extraRadiusNodeList[node.id] then
		return nil
	end
	-- Only grantedSkills is written outside radius processing. Keep it
	-- private and read the rest of the node through the original table.
	local probe = setmetatable({ grantedSkills = { } }, { __index = node })
	local probeEnv = { radiusJewelList = { }, allocNodes = { [node.id] = probe } }
	local mods, explode = calcs.buildModListForNode(probeEnv, probe)
	if node.type ~= "Normal" or node.isTattoo then
		local counts = {
			allocatedNotableCount = 0, allocatedKeystoneCount = 0,
			allocatedMasteryCount = 0, allocatedMasteryTypeCount = 0,
			allocatedMasteryTypes = { }, allocatedTattooTypes = { },
		}
		calcs.updateAllocatedNodeCounts(counts, node, 1)
		calcs.addAllocatedNodeCountMods(mods, counts)
		for tattooType, count in pairs(counts.allocatedTattooTypes) do
			mods:NewMod("Multiplier:" .. tattooType, "BASE", count)
		end
	end
	return mods, next(probe.grantedSkills) ~= nil, explode ~= nil
end

-- Temporary stores must observe absent queries without acquiring a semantic parent.
function calcs.newModList(env)
	return calcs.createModList(nil, env.queryObserver)
end

-- Persistent item lists are read through a local view during observation only.
function calcs.observedModList(env, modList)
	if env.queryObserver then
		return calcs.createModList(modList, env.queryObserver)
	end
	return modList
end

---@param reuse table|nil A ModList to recycle instead of allocating. Only safe when the caller discards the result.
function calcs.buildModListForNode(env, node, reuse)
	local modList
	if reuse then
		-- Reset the scratch list so non-MAIN calculations can reuse it for each node
		modList = reuse
		for i = #modList, 1, -1 do
			modList[i] = nil
		end
		modList.multipliers = wipeTable(modList.multipliers)
		modList.conditions = wipeTable(modList.conditions)
		modList.actor = wipeTable(modList.actor)
		modList.parent = false
	else
		modList = calcs.newModList(env)
	end
	if node.type == "Keystone" then
		modList:AddMod(node.keystoneMod)
	else
		modList:AddList(node.modList)
	end

	-- Run first pass radius jewels
	for i = 1, #env.radiusJewelList do
		local rad = env.radiusJewelList[i]
		if rad.type == "Other" then
			local radNode = rad.nodes[node.id]
			if radNode and radNode.type ~= "Mastery" then
				rad.func(node, modList, rad.data)
			end
		end
	end

	-- prefilter the modlist so that every :Flag() call does not have to go through the entire mod list
	local hasNoEffect, hasAllocNoEffect, hasScale, hasOtherEffect, hasExtraSkill, hasExplode
	for i = 1, #modList do
		local name = modList[i].name
		if name == "PassiveSkillHasNoEffect" then
			hasNoEffect = true
		elseif name == "AllocatedPassiveSkillHasNoEffect" then
			hasAllocNoEffect = true
		elseif name == "PassiveSkillEffect" then
			hasScale = true
		elseif name == "PassiveSkillHasOtherEffect" then
			hasOtherEffect = true
		elseif name == "ExtraSkill" then
			hasExtraSkill = true
		elseif name == "CanExplode" then
			hasExplode = true
		end
	end

	if (hasNoEffect and modList:Flag(nil, "PassiveSkillHasNoEffect")) or (env.allocNodes[node.id] and (hasAllocNoEffect and modList:Flag(nil, "AllocatedPassiveSkillHasNoEffect"))) then
		wipeTable(modList)
		modList.queryObserver = env.queryObserver or false
		hasScale = false
		hasOtherEffect = nil
		hasExtraSkill = nil
		hasExplode = nil
	end

	-- Apply effect scaling
	if hasScale then
		local scale = calcLib.mod(modList, nil, "PassiveSkillEffect")
		if scale ~= 1 then
			local scaledList = calcs.newModList(env)
			scaledList:ScaleAddList(modList, scale)
			modList = scaledList
		end
	end

	-- Run second pass radius jewels
	local rescan = false
	for i = 1, #env.radiusJewelList do
		local rad = env.radiusJewelList[i]
		if rad.nodes[node.id] and rad.nodes[node.id].type ~= "Mastery" and (rad.type == "Threshold" or (rad.type == "Self" and env.allocNodes[node.id]) or (rad.type == "SelfUnalloc" and not env.allocNodes[node.id])) then
			rad.func(node, modList, rad.data)
			rescan = true
			hasOtherEffect = nil
			hasExtraSkill = nil
			hasExplode = nil
		end
	end

	if rescan then
		for i = 1, #modList do
			local name = modList[i].name
			if name == "PassiveSkillHasOtherEffect" then
				hasOtherEffect = true
			elseif name == "ExtraSkill" then
				hasExtraSkill = true
			elseif name == "CanExplode" then
				hasExplode = true
			end
		end
	end

	if hasOtherEffect and modList:Flag(nil, "PassiveSkillHasOtherEffect") then
		local newMods = modList:List(nil, "NodeModifier")
		for i = 1, #newMods do
			local mod = newMods[i].mod
			if i == 1 then
				wipeTable(modList)
				modList.queryObserver = env.queryObserver or false
				hasExtraSkill = nil
				hasExplode = nil
			end
			if mod.name == "ExtraSkill" then
				hasExtraSkill = true
			elseif mod.name == "CanExplode" then
				hasExplode = true
			end
			modList:AddMod(mod)
		end
	end

	node.grantedSkills = wipeTable(node.grantedSkills)
	if hasExtraSkill then
		local list = modList:List(nil, "ExtraSkill")
		for i = 1, #list do
			local skill = list[i]
			if skill.name ~= "Unknown" then
				t_insert(node.grantedSkills, {
					skillId = skill.skillId,
					level = skill.level,
					source = "Tree:" .. node.id
				})
			end
		end
	end

	if hasExplode then
		return modList, modList:Flag(nil, "CanExplode") and node
	else
		return modList
	end
end

-- Keep the direct merge in sync with the checks in buildModListForNode.
local specialNodeMods = {
	PassiveSkillHasNoEffect = true,
	AllocatedPassiveSkillHasNoEffect = true,
	PassiveSkillEffect = true,
	PassiveSkillHasOtherEffect = true,
	ExtraSkill = true,
	CanExplode = true,
}

local function getDirectNodeScale(env, node)
	local mods = node.modList
	if node.type == "Keystone" or not mods then
		return
	end
	for i = 1, #env.radiusJewelList do
		if env.radiusJewelList[i].nodes[node.id] then
			return
		end
	end
	local inc = 0
	for i = 1, #mods do
		local mod = mods[i]
		if specialNodeMods[mod.name] then
			-- Only unconditional increases can be summed without a temporary
			-- store. Leave tags, flags and multiplicative scaling to calcLib.mod.
			if mod.name ~= "PassiveSkillEffect" or mod.type ~= "INC" or mod[1] or mod.flags ~= 0 or mod.keywordFlags ~= 0 then
				return
			end
			inc = inc + mod.value
		end
	end
	return 1 + inc / 100
end

-- A report repeatedly scales the same allocated passives. Only share plain
-- numeric records. Tags and nested values may be updated during evaluation.
local function addScaledPassive(env, dest, node, scale)
	local cache = env.reportCache
	if not cache or scale == 1 or env.spec.allocNodes[node.id] ~= node then
		dest:ScaleAddList(node.modList, scale)
		return
	end
	cache.scaledPassives = cache.scaledPassives or { }
	local scaled = cache.scaledPassives[node.modList]
	if not scaled or scaled.scale ~= scale then
		for _, mod in ipairs(node.modList) do
			if mod[1] or type(mod.value) ~= "number" then
				dest:ScaleAddList(node.modList, scale)
				return
			end
		end
		scaled = calcs.createModList()
		scaled.scale = scale
		scaled:ScaleAddList(node.modList, scale)
		cache.scaledPassives[node.modList] = scaled
	end
	dest:AddList(scaled)
end

-- Build list of modifiers from the listed tree nodes
function calcs.buildModListForNodeList(env, nodeList, finishJewels)
	-- Initialise radius jewels
	for _, rad in pairs(env.radiusJewelList) do
		wipeTable(rad.data)
		rad.data.modSource = "Tree:"..rad.nodeId
	end

	-- Add node modifiers
	local modList = calcs.newModList(env)
	local explodeSources = {}
	-- Outside MAIN mode the per-node list is merged into modList and then
	-- dropped, so a single list can be recycled for every node instead of
	-- allocating one each time.
	local scratch = env.mode ~= "MAIN" and calcs.newModList(env) or nil
	local observer = env.queryObserver
	if observer then
		observer.inPassive = true
	end
	for _, node in pairs(nodeList) do
		local scale = scratch and not env.queryObserver and getDirectNodeScale(env, node)
		if scale then
			-- Merge into the aggregate directly. Keep the node's list
			-- independent and discard skills left over from previous calculations.
			node.grantedSkills = wipeTable(node.grantedSkills)
			addScaledPassive(env, modList, node, scale)
		else
			local nodeModList, explode = calcs.buildModListForNode(env, node, scratch)
			t_insert(explodeSources, explode)
			modList:AddList(nodeModList)
			if env.mode == "MAIN" then
				node.finalModList = nodeModList
			end
		end
	end

	if finishJewels then
		-- Process extra radius nodes; these are unallocated nodes near conversion or threshold jewels that need to be processed
		for _, node in pairs(env.extraRadiusNodeList) do
			local nodeModList = calcs.buildModListForNode(env, node, scratch)
			if env.mode == "MAIN" then
				node.finalModList = nodeModList
			end
		end
		if observer then
			observer.inPassive = nil
		end

		-- Finalise radius jewels
		for _, rad in pairs(env.radiusJewelList) do
			rad.func(nil, modList, rad.data)
			if env.mode == "MAIN" then
				if not rad.item.jewelRadiusData then
					rad.item.jewelRadiusData = { }
				end
				rad.item.jewelRadiusData[rad.nodeId] = rad.data
			end
		end
	end
	if observer then
		observer.inPassive = nil
	end

	return modList, explodeSources
end

function wipeEnv(env, accelerate)
	-- Always wipe the below as we will be pushing in the modifiers,
	-- multipliers and conditions for player and enemy DBs via `parent`
	-- extensions of those DBs later which allow us to do a table-pointer
	-- link and save time on having to do a copyTable() function.
	wipeTable(env.modDB.mods)
	wipeTable(env.modDB.conditions)
	wipeTable(env.modDB.multipliers)
	wipeTable(env.enemyDB.mods)
	wipeTable(env.enemyDB.conditions)
	wipeTable(env.enemyDB.multipliers)
	if env.minion then
		wipeTable(env.minion.modDB.mods)
		wipeTable(env.minion.modDB.conditions)
		wipeTable(env.minion.modDB.multipliers)
	end

	if accelerate.everything then
		return
	end

	-- Passive tree node allocations
	-- Also in a further pass tracks Legion influenced mods
	if not accelerate.nodeAlloc then
		wipeTable(env.allocNodes)
		-- Usually states: `Allocates <NAME>` (e.g., amulet anointment)
		wipeTable(env.grantedPassives)
		wipeTable(env.grantedSkillsNodes)
	end

	if not accelerate.requirementsItems then
		-- Item-related tables
		wipeTable(env.itemModDB.mods)
		wipeTable(env.itemModDB.conditions)
		wipeTable(env.itemModDB.multipliers)
		-- 1) Jewels and Jewel-Radius related node modifications
		-- 2) Player items
		-- 3) Granted Skill from items (e.g., Curse on Hit rings)
		-- 4) Flasks and Tinctures
		wipeTable(env.radiusJewelList)
		wipeTable(env.extraRadiusNodeList)
		wipeTable(env.player.itemList)
		wipeTable(env.grantedSkillsItems)
		wipeTable(env.flasks)
		wipeTable(env.tinctures)

		-- Special / Unique Items that have their own ModDB()
		if env.aegisModList then
			wipeTable(env.aegisModList)
		end
		if env.theIronMass then
			wipeTable(env.theIronMass)
		end
		if env.weaponModList1 then
			wipeTable(env.weaponModList1)
		end

		-- Requirements from Items (Str, Dex, Int)
		wipeTable(env.requirementsTableItems)
	end

	-- Requirements from Gems (Str, Dex, Int)
	if not accelerate.requirementsGems then
		wipeTable(env.requirementsTableGems)
	end

	if not accelerate.skills then
		-- Player Active Skills generation
		wipeTable(env.player.activeSkillList)

		-- Enhances Active Skills with skill ModFlags, KeywordFlags
		-- and modifiers that affect skill scaling (e.g., global buffs/effects)
		wipeTable(env.auxSkillList)
	end
end

-- GemProperty may be shared across groups when it only depends on the slot.
-- SocketProperty can add new player modifiers during this pass.
local function hasOnlySlotProperties(db)
	while db do
		if not db.mods or db.mods.SocketProperty then
			return false
		end
		local properties = db.mods.GemProperty
		if properties then
			for _, mod in ipairs(properties) do
				for _, tag in ipairs(mod) do
					if tag.type ~= "SocketedIn" or tag.keyword or tag.socketColor or tag.sockets or tag.globalLimit then
						return false
					end
				end
			end
		end
		db = db.parent
	end
	return true
end

local function matchesGem(gem, keyword, matches)
	if not matches or not keyword then
		return calcLib.gemIsType(gem, keyword, true)
	end
	local match = matches[keyword]
	if match == nil then
		match = not not calcLib.gemIsType(gem, keyword, true)
		matches[keyword] = match
	end
	return match
end

local function applyGemMods(effect, modList, matches, trackSources)
	for _, mod in ipairs(modList) do
		local match = true
		local value = mod.value
		if value.keywordList then
			for _, keyword in ipairs(value.keywordList) do
				if not matchesGem(effect.gemData, keyword, matches) then
					match = false
					break
				end
			end
		elseif not matchesGem(effect.gemData, value.keyword, matches) then
			match = false
		end
		if match then
			effect[value.key] = (effect[value.key] or 0) + value.value
			if trackSources then
				local sourceType = "Global"
				for _, tag in ipairs(mod.mod) do
					if tag.type == "SocketedIn" then
						sourceType = "Item"
						break
					end
				end
				-- Keep separate totals for the gem tooltip and source categories for Calcs.
				if value.key == "level" or value.key == "quality" then
					local property = sourceType:lower() .. value.key:gsub("^%l", string.upper)
					effect[property] = (effect[property] or 0) + value.value
				end
				effect.gemPropertyInfo = effect.gemPropertyInfo or {}
				t_insert(effect.gemPropertyInfo, { mod = mod.mod, value = value, sourceType = sourceType })
			end
		end
	end
end

local function applySocketedGemMods(env, effect, groupCfg, gemIndex, processedSockets, skillPrep, slotProperties)
	local gemInstance = effect.srcInstance
	local item = env.player.itemList[groupCfg.slotName]
	local socket = item and item.sockets and item.sockets[gemIndex]
	-- Snapshot the counts before this gem. The group keeps accumulating colours
	-- while each effect retains its own socket configuration.
	local cfg = {
		slotName = groupCfg.slotName,
		propertyModList = groupCfg.propertyModList,
		intelligenceGems = groupCfg.intelligenceGems,
		dexterityGems = groupCfg.dexterityGems,
		strengthGems = groupCfg.strengthGems,
		socketNum = gemIndex,
		socketColor = socket and socket.color,
	}
	local matches
	local gem = effect.gemData
	if skillPrep and env.data.gems[gem.id] == gem then
		matches = skillPrep.gemTypes[gem]
		if not matches then
			matches = { }
			skillPrep.gemTypes[gem] = matches
		end
	end
	local properties = socket and not slotProperties and env.modDB:Tabulate("LIST", cfg, "GemProperty") or groupCfg.propertyModList
	applyGemMods(effect, properties, matches, not env.reportCache)
	if env.requirementsTableGems then
		gemInstance.reqOverride = effect.req
	end
	if not processedSockets[gemInstance] then
		processedSockets[gemInstance] = true
		if not slotProperties then
			-- SocketProperty looks at the gem with the physical socket colour omitted.
			local colour = cfg.socketColor
			cfg.socketColor = nil
			cfg.skillGem = gemInstance.gemData
			for _, value in ipairs(env.modDB:List(cfg, "SocketProperty")) do
				env.player.modDB:AddMod(modLib.setSource(value.value, item and item.name or groupCfg.slotName or ""))
			end
			cfg.skillGem = nil
			cfg.socketColor = colour
		end
		local tags = gemInstance.gemData.tags
		groupCfg.intelligenceGems = (groupCfg.intelligenceGems or 0) + (tags.intelligence and 1 or 0)
		groupCfg.dexterityGems = (groupCfg.dexterityGems or 0) + (tags.dexterity and 1 or 0)
		groupCfg.strengthGems = (groupCfg.strengthGems or 0) + (tags.strength and 1 or 0)
	end
	effect.gemCfg = cfg
end

local function addDisplaySupports(groups, group, slot, excludeSource)
	for _, other in ipairs(groups) do
		if other.slot and other.slot == slot and (not excludeSource or other.source ~= excludeSource) then
			for _, gem in ipairs(other.gemList) do
				if gem.gemData and gem.gemData.grantedEffect and gem.gemData.grantedEffect.support then
					t_insert(group.displayGemList, gem)
				end
			end
		end
	end
end

local function addBestSupport(supportEffect, appliedSupportList, mode)
	local add = true
	for index, otherSupport in ipairs(appliedSupportList) do
		-- Check if there's another better support already present
		if supportEffect.grantedEffect.id == otherSupport.grantedEffect.id then
			add = false
			if supportEffect.level > otherSupport.level or (supportEffect.level == otherSupport.level and supportEffect.quality > otherSupport.quality) then
				if mode == "MAIN" then
					otherSupport.superseded = true
				end
				appliedSupportList[index] = supportEffect
			else
				supportEffect.superseded = true
			end
			break
		elseif supportEffect.grantedEffect.plusVersionOf == otherSupport.grantedEffect.id then
			add = false
			if mode == "MAIN" then
				otherSupport.superseded = true
			end
			appliedSupportList[index] = supportEffect
		elseif otherSupport.grantedEffect.plusVersionOf == supportEffect.grantedEffect.id then
			add = false
			supportEffect.superseded = true
		end
	end
	if add then
		t_insert(appliedSupportList, supportEffect)
	end
end

-- Passive overrides can change which item occupies a slot. The sockets and
-- enabled, non-generated gems of that item stay fixed within one report.
local function countSocketedGems(env, slotName, item)
	local cache = env.reportCache
	if cache then
		cache.sockets = cache.sockets or { }
		local counts = cache.sockets[slotName]
		if counts and counts.item == item then
			return counts.filled, counts.colours, counts.active, counts.empty, counts.overflow
		end
	end
	local empty = { R = 0, G = 0, B = 0, W = 0 }
	local capacity = 0
	local socketedGems = { }
	-- Loop through socket groups to calculate number of socketed gems
	for _, socketGroup in ipairs(env.build.skillsTab.socketGroupList) do
		if not socketGroup.source and socketGroup.enabled and socketGroup.slot == slotName and socketGroup.gemList then
			for _, gem in ipairs(socketGroup.gemList) do
				if gem.gemData and gem.enabled then
					t_insert(socketedGems, gem)
				end
			end
		end
	end
	for i, socket in ipairs(item.sockets) do
		-- Check socket color to ignore abyssal sockets
		if socket.color == 'R' or socket.color == 'B' or socket.color == 'G' or socket.color == 'W' then
			capacity = capacity + 1
			-- loop through sockets indexes that are greater than number of socketed gems
			if i > #socketedGems then
				empty[socket.color] = empty[socket.color] + 1
			end
		end
	end
	local colours = { R = 0, G = 0, B = 0 }
	local socketedSkillGems = 0
	-- Only gems that fit in the item's sockets contribute to multipliers
	local filled = math.min(capacity, #socketedGems)
	for i = 1, filled do
		local tags = socketedGems[i].gemData.tags
		if tags and not tags.support then
			socketedSkillGems = socketedSkillGems + 1
		end
		if tags and tags.strength then
			colours.R = colours.R + 1
		end
		if tags and tags.dexterity then
			colours.G = colours.G + 1
		end
		if tags and tags.intelligence then
			colours.B = colours.B + 1
		end
	end
	local overflow = #socketedGems > capacity
	if cache then
		cache.sockets[slotName] = { item = item, filled = filled, colours = colours, active = socketedSkillGems, empty = empty, overflow = overflow }
	end
	return filled, colours, socketedSkillGems, empty, overflow
end

---@alias CalcEnvMode "MAIN"|"CALCS"|"EFFECTIVE"|"COMBAT"|"BUFFED"|"CALCULATOR"
-- Initialise environment:
-- 1. Initialises the player and enemy modifier databases
-- 2. Merges modifiers for all items
-- 3. Builds a list of jewels with radius functions
-- 4. Merges modifiers for all allocated passive nodes
-- 5. Builds a list of active skills and their supports (calcs.createActiveSkill)
-- 6. Builds modifier lists for all active skills (calcs.buildActiveSkillModList)
---@param build Build
---@param mode CalcEnvMode
---@param override CalcOverride?
---@param specEnv any?
---@return Env
---@return ModDB? cachedPlayerDB
---@return ModDB? cachedEnemyDB
---@return ModDB? cachedMinionDB
function calcs.initEnv(build, mode, override, specEnv, queryObserver)
	-- accelerator variables
	local cachedPlayerDB = specEnv and specEnv.cachedPlayerDB or nil
	local cachedEnemyDB = specEnv and specEnv.cachedEnemyDB or nil
	local cachedMinionDB = specEnv and specEnv.cachedMinionDB or nil
	local useBaseSnapshotAsParent = specEnv and specEnv.useBaseSnapshotAsParent
	local env = specEnv and specEnv.env or nil
	local accelerate = specEnv and specEnv.accelerate or { }

	-- environment variables
	local override = override or { }
	local modDB = nil
	local enemyDB = nil
	local classStats = nil

	if not env then
		---@class Env
		---@field minion Actor?
		env = { queryObserver = queryObserver }
		-- A Power Report owns this cache for one traversal. Observed calculations
		-- must still read every dependency, including absent modifiers.
		local cache = specEnv and specEnv.reportCache
		if cache and not queryObserver and mode == "CALCULATOR" and (override.addNodes or override.removeNodes) then
			for key in pairs(override) do
				if key ~= "addNodes" and key ~= "removeNodes" then
					cache = nil
					break
				end
			end
			if cache then
				if cache.build ~= build or cache.spec ~= build.spec or cache.revision ~= build.outputRevision then
					wipeTable(cache)
					cache.build, cache.spec, cache.revision = build, build.spec, build.outputRevision
				end
				env.reportCache = cache
			end
		elseif specEnv and specEnv.costCache and mode == "CALCULATOR" and not queryObserver and not next(override) then
			-- MAIN checks several skills against the same unmodified build.
			-- These probes consume costs only and share no state with reports.
			env.reportCache = specEnv.costCache
		end
		env.build = build
		env.data = build.data
		env.configInput = build.configTab.input
		env.configPlaceholder = build.configTab.placeholder
		env.calcsInput = build.calcsTab.input
		env.mode = mode
		env.buildBreakdown = mode == "MAIN" or mode == "CALCS"
		env.spec = override.spec or build.spec
		env.override = override
		env.classId = env.spec.curClassId

		modDB = calcs.createModDB(nil, env.queryObserver)
		env.modDB = modDB
		enemyDB = calcs.createModDB(nil, env.queryObserver)
		env.enemyDB = enemyDB
		env.itemModDB = calcs.createModDB(nil, env.queryObserver)

		env.enemyLevel = build.configTab.enemyLevel or m_min(data.misc.MaxEnemyLevel, build.characterLevel)

		-- Create player/enemy actors
		env.player = {
			modDB = env.modDB,
			level = build.characterLevel,
		}
		env.modDB.actor = env.player
		env.enemy = {
			modDB = env.enemyDB,
			level = env.enemyLevel,
		}
		enemyDB.actor = env.enemy
		env.player.enemy = env.enemy
		env.enemy.enemy = env.player
		enemyDB.actor.player = env.player
		env.modDB.actor.player = env.player

		-- Private power and cost calculations consume no requirement warnings or breakdowns.
		if not env.reportCache then
			env.requirementsTableItems = { }
			env.requirementsTableGems = { }
		end

		-- Prepare item, skill, flask tables
		env.radiusJewelList = wipeTable(env.radiusJewelList)
		env.extraRadiusNodeList = wipeTable(env.extraRadiusNodeList)
		env.player.itemList = { }
		env.grantedSkills = { }
		env.grantedSkillsNodes = { }
		env.grantedSkillsItems = { }
		env.explodeSources = { }
		env.itemWarnings = { }
		env.flasks = { }
		env.tinctures = { }

		-- tree based
		env.grantedPassives = { }

		-- skill-related
		env.player.activeSkillList = { }
		env.auxSkillList = { }
	--elseif accelerate.everything then
	--	local minionDB = nil
	--	env.modDB.parent, env.enemyDB.parent, minionDB = specCopy(env)
	--	if minionDB then
	--		env.minion.modDB.parent = minionDB
	--	end
	--	wipeEnv(env, accelerate)
	else
		wipeEnv(env, accelerate)
		modDB = env.modDB
		enemyDB = env.enemyDB
	end

	-- Set buff mode
	local buffMode
	if mode == "CALCS" then
		buffMode = env.calcsInput.misc_buffMode
	else
		buffMode = "EFFECTIVE"
	end
	if buffMode == "EFFECTIVE" then
		env.mode_buffs = true
		env.mode_combat = true
		env.mode_effective = true
	elseif buffMode == "COMBAT" then
		env.mode_buffs = true
		env.mode_combat = true
		env.mode_effective = false
	elseif buffMode == "BUFFED" then
		env.mode_buffs = true
		env.mode_combat = false
		env.mode_effective = false
	else
		env.mode_buffs = false
		env.mode_combat = false
		env.mode_effective = false
	end
	classStats = env.spec.tree.characterData and env.spec.tree.characterData[env.classId] or env.spec.tree.classes[env.classId]

	-- A batch of single-pass calculations starts from identical base stats.
	-- Keep the usual flat lookup order and give each actor independent buckets,
	-- multipliers and conditions. Full DPS uses a separate parent-based setup.
	local reuseBase = specEnv and specEnv.reuseBase and not queryObserver
		and env.spec == build.spec and mode == "CALCULATOR"
	local base = reuseBase and specEnv.base
	if base and base.build == build and base.revision == build.outputRevision and base.spec == env.spec then
		mergeDB(modDB, base.player)
		mergeDB(enemyDB, base.enemy)
	elseif not cachedPlayerDB then
		-- Initialise modifier database with base values
		for _, stat in pairs({"Str","Dex","Int"}) do
			modDB:NewMod(stat, "BASE", classStats["base_"..stat:lower()], "Base")
		end
		modDB.multipliers["Level"] = m_max(1, m_min(100, build.characterLevel))
		calcs.initModDB(env, modDB)
		modDB:NewMod("Life", "BASE", data.characterConstants["life_per_level"], "Base", { type = "Multiplier", var = "Level", base = 38 })
		modDB:NewMod("Mana", "BASE", data.characterConstants["mana_per_level"], "Base", { type = "Multiplier", var = "Level", base = 34 })
		modDB:NewMod("ManaRegen", "BASE", env.data.misc.ManaRegenBase, "Base", { type = "PerStat", stat = "Mana", div = 1 })
		modDB:NewMod("Devotion", "BASE", 0, "Base")
		modDB:NewMod("Evasion", "BASE", data.characterConstants["base_evasion_rating"], "Base")
		modDB:NewMod("Accuracy", "BASE", data.characterConstants["accuracy_rating_per_level"], "Base", { type = "Multiplier", var = "Level", base = -data.characterConstants["accuracy_rating_per_level"] })
		modDB:NewMod("CritMultiplier", "BASE", data.characterConstants["base_critical_strike_multiplier"] - 100, "Base")
		modDB:NewMod("DotMultiplier", "BASE", data.characterConstants["critical_ailment_dot_multiplier_+"], "Base", { type = "Condition", var = "CriticalStrike" })
		modDB:NewMod("FireResist", "BASE", env.configInput.resistancePenalty or -60, "Base")
		modDB:NewMod("ColdResist", "BASE", env.configInput.resistancePenalty or -60, "Base")
		modDB:NewMod("LightningResist", "BASE", env.configInput.resistancePenalty or -60, "Base")
		modDB:NewMod("ChaosResist", "BASE", env.configInput.resistancePenalty or -60, "Base")
		modDB:NewMod("TotemFireResist", "BASE", 40, "Base")
		modDB:NewMod("TotemColdResist", "BASE", 40, "Base")
		modDB:NewMod("TotemLightningResist", "BASE", 40, "Base")
		modDB:NewMod("TotemChaosResist", "BASE", 20, "Base")
		modDB:NewMod("CritChance", "INC", data.characterConstants["critical_strike_chance_+%_per_power_charge"], "Base", { type = "Multiplier", var = "PowerCharge" })
		modDB:NewMod("Speed", "INC", data.characterConstants["base_attack_speed_+%_per_frenzy_charge"], "Base", ModFlag.Attack, { type = "Multiplier", var = "FrenzyCharge" })
		modDB:NewMod("Speed", "INC", data.characterConstants["base_cast_speed_+%_per_frenzy_charge"], "Base", ModFlag.Cast, { type = "Multiplier", var = "FrenzyCharge" })
		modDB:NewMod("Damage", "MORE", data.characterConstants["object_inherent_damage_+%_final_per_frenzy_charge"], "Base", { type = "Multiplier", var = "FrenzyCharge" })
		modDB:NewMod("PhysicalDamageReduction", "BASE", data.characterConstants["physical_damage_reduction_%_per_endurance_charge"], "Base", { type = "Multiplier", var = "EnduranceCharge" })
		modDB:NewMod("ElementalDamageReduction", "BASE", data.characterConstants["elemental_damage_reduction_%_per_endurance_charge"], "Base", { type = "Multiplier", var = "EnduranceCharge" })
		modDB:NewMod("MaximumRage", "BASE", data.characterConstants["maximum_rage"], "Base")
		modDB:NewMod("Multiplier:GaleForce", "BASE", 0, "Base")
		modDB:NewMod("MaximumGaleForce", "BASE", 10, "Base")
		modDB:NewMod("MaximumFortification", "BASE", data.characterConstants["base_max_fortification"], "Base")
		modDB:NewMod("MaximumValour", "BASE", 50, "Base")
		modDB:NewMod("Multiplier:IntensityLimit", "BASE", 3, "Base")
		modDB:NewMod("Damage", "INC", data.characterConstants["damage_+%_per_10_rampage_stacks"], "Base", { type = "Multiplier", var = "Rampage", limit = data.characterConstants["max_rampage_stacks"] / 20, div = 20 })
		modDB:NewMod("MovementSpeed", "INC", data.characterConstants["movement_velocity_+%_per_10_rampage_stacks"], "Base", { type = "Multiplier", var = "Rampage", limit = data.characterConstants["max_rampage_stacks"] / 20, div = 20 })
		modDB:NewMod("ActiveTrapLimit", "BASE", data.characterConstants["base_number_of_traps_allowed"], "Base")
		modDB:NewMod("ActiveMineLimit", "BASE", data.characterConstants["base_number_of_remote_mines_allowed"], "Base")
		modDB:NewMod("MineThrowCount", "BASE", 1, "Base")
		modDB:NewMod("TrapThrowCount", "BASE", 1, "Base")
		modDB:NewMod("ActiveBrandLimit", "BASE", 3, "Base")
		modDB:NewMod("EnemyCurseLimit", "BASE", 1, "Base")
		modDB:NewMod("SocketedCursesHexLimitValue", "BASE", 1, "Base")
		modDB:NewMod("ProjectileCount", "BASE", 1, "Base")
		modDB:NewMod("Speed", "MORE", data.characterConstants["dual_wield_inherent_attack_speed_+%_final"], "Base", ModFlag.Attack, { type = "Condition", var = "DualWielding" }, { type = "Condition", var = "DoubledInherentDualWieldingSpeed", neg = true })
		modDB:NewMod("Speed", "MORE", 2 * data.characterConstants["dual_wield_inherent_attack_speed_+%_final"], "Base", ModFlag.Attack, { type = "Condition", var = "DualWielding" }, { type = "Condition", var = "DoubledInherentDualWieldingSpeed"})
		modDB:NewMod("BlockChance", "BASE", data.characterConstants["inherent_block_while_dual_wielding_%"], "Base", { type = "Condition", var = "DualWielding" }, { type = "Condition", var = "NoInherentBlock", neg = true}, { type = "Condition", var = "DoubledInherentDualWieldingBlock", neg = true})
		modDB:NewMod("BlockChance", "BASE", 2 * data.characterConstants["inherent_block_while_dual_wielding_%"], "Base", { type = "Condition", var = "DualWielding" }, { type = "Condition", var = "NoInherentBlock", neg = true}, { type = "Condition", var = "DoubledInherentDualWieldingBlock"})
		modDB:NewMod("Damage", "MORE", 200, "Base", 0, KeywordFlag.Bleed, { type = "ActorCondition", actor = "enemy", var = "Moving" }, { type = "Condition", var = "NoExtraBleedDamageToMovingEnemy", neg = true })
		modDB:NewMod("Condition:BloodStance", "FLAG", true, "Base", { type = "Condition", var = "SandStance", neg = true })
		modDB:NewMod("Condition:PrideMinEffect", "FLAG", true, "Base", { type = "Condition", var = "PrideMaxEffect", neg = true })
		modDB:NewMod("PerBrutalTripleDamageChance", "BASE", data.characterConstants["chance_to_deal_triple_damage_%_per_brutal_charge"], "Base")
		modDB:NewMod("PerAfflictionAilmentDamage", "BASE", data.characterConstants["ailment_damage_+%_final_per_affliction_charge"], "Base")
		modDB:NewMod("PerAfflictionNonDamageEffect", "BASE", data.characterConstants["non_damaging_ailment_effect_+%_final_per_affliction_charge"], "Base")
		modDB:NewMod("PerAbsorptionElementalEnergyShieldRecoup", "BASE", data.characterConstants["elemental_damage_taken_goes_to_energy_shield_over_4_seconds_%_per_absorption_charge"], "Base")
		modDB:NewMod("TinctureLimit", "BASE", 1, "Base")
		modDB:NewMod("ManaDegenPercentTincture", "BASE", 1, "Base", { type = "Multiplier", var = "EffectiveManaBurnStacks" })
		modDB:NewMod("LifeDegenPercentTincture", "BASE", 1, "Base", { type = "Multiplier", var = "WeepingWoundsStacks" })
		modDB:NewMod("PresenceRadius", "BASE", data.characterConstants["base_presence_radius"], "Base")

		-- Add bandit mods
		if env.configInput.bandit == "Alira" then
			modDB:NewMod("ElementalResist", "BASE", 15, "Bandit")
		elseif env.configInput.bandit == "Kraityn" then
			modDB:NewMod("MovementSpeed", "INC", 8, "Bandit")
		elseif env.configInput.bandit == "Oak" then
			modDB:NewMod("Life", "BASE", 40, "Bandit")
		else
			modDB:NewMod("ExtraPoints", "BASE", 1, "Bandit")
		end

		-- Add Pantheon mods
		local parser = modLib.parseMod
		-- Major Gods
		if env.configInput.pantheonMajorGod ~= "None" then
			local majorGod = env.data.pantheons[env.configInput.pantheonMajorGod]
			pantheon.applySoulMod(modDB, parser, majorGod)
		end
		-- Minor Gods
		if env.configInput.pantheonMinorGod ~= "None" then
			local minorGod = env.data.pantheons[env.configInput.pantheonMinorGod]
			pantheon.applySoulMod(modDB, parser, minorGod)
		end

		-- Initialise enemy modifier database
		calcs.initModDB(env, enemyDB)
		enemyDB:NewMod("Accuracy", "BASE", env.data.monsterAccuracyTable[env.enemyLevel], "Base")
		enemyDB:NewMod("Condition:AgainstDamageOverTime", "FLAG", true, "Base", ModFlag.Dot, { type = "ActorCondition", actor = "player", var = "Combat" })

		-- Add mods from the config tab
		env.modDB:AddList(build.configTab.modList)
		env.enemyDB:AddList(build.configTab.enemyModList)

		-- Add mods from the party tab
		env.enemyDB:AddList(build.partyTab.enemyModList)

		if reuseBase then
			if calcs.canShareBaseMods(modDB, enemyDB) then
				local player, enemy = specCopy(env)
				specEnv.base = { build = build, revision = build.outputRevision, spec = env.spec, player = player, enemy = enemy }
			else
				specEnv.reuseBase = false
			end
		end
		if useBaseSnapshotAsParent or not (specEnv and specEnv.skipBaseSnapshot) then
			cachedPlayerDB, cachedEnemyDB, cachedMinionDB = specCopy(env)
		end
		if useBaseSnapshotAsParent then
			-- Full DPS uses the base modifiers as parents when starting a pass.
			wipeEnv(env, { everything = true })
		end
	end
	if useBaseSnapshotAsParent or (specEnv and specEnv.cachedPlayerDB) then
		env.modDB.parent = cachedPlayerDB
		env.enemyDB.parent = cachedEnemyDB
		if cachedMinionDB and env.minion then
			env.minion.modDB.parent = cachedMinionDB
		end
	end

	if override.conditions then
		for _, flag in ipairs(override.conditions) do
			modDB.conditions[flag] = true
		end
	end

	if not accelerate.nodeAlloc then
		-- Full DPS can reuse the allocation for later skills. Keep its counts
		-- alongside the candidate nodes, including additions and removals.
		local allocatedCounts = calcs.getAllocatedNodeCounts(env.spec)
		env.allocatedNodeCounts = allocatedCounts
		-- Build list of passive nodes
		local nodes
		if override.addNodes or override.removeNodes then
			nodes = { }
			if override.addNodes then
				for node in pairs(override.addNodes) do
					nodes[node.id] = node
					calcs.updateAllocatedNodeCounts(allocatedCounts, node, 1)
				end
			end
			for _, node in pairs(env.spec.allocNodes) do
				if not override.removeNodes or not override.removeNodes[node] then
					nodes[node.id] = node
				elseif override.removeNodes[node] then
					calcs.updateAllocatedNodeCounts(allocatedCounts, node, -1)
				end
			end
		else
			nodes = copyTable(env.spec.allocNodes, true)
		end
		if env.queryObserver then
			env.queryObserver:ObserveNodes(nodes)
		end
		env.allocNodes = nodes
		-- Only the item setup and the granted passives read this list.
		if not accelerate.requirementsItems then
			env.initialNodeModDB = calcs.buildModListForNodeList(env, env.allocNodes, true)
			modLib.mergeKeystones(env, env.initialNodeModDB)
		end
	end

	calcs.addAllocatedNodeCountMods(modDB, env.allocatedNodeCounts)

	-- Build and merge item modifiers, and create list of radius jewels
	if not accelerate.requirementsItems then
		local items = {}
		local jewelLimits = {}
		local corruptedJewelEffect = {} -- from The Adorned, by rarity
		for _, slot in ipairs(build.itemsTab.orderedSlots) do
			local slotName = slot.slotName
			if slotName == "Graft 1" or slotName == "Graft 2" then
				if not build.spec.treeVersion:find("3_27") then
					goto continue
				end
			elseif (slotName == "Head" or slotName == "Body" or slotName == "Arm" or slotName == "Leg") and not env.spec.treeVersion:find("3_30") then
				goto continue
			end
			-- ignore item in Ring 3 if The Unseen Hand is not allocated
			if slotName == "Ring 3" and not env.initialNodeModDB:Flag(nil, "AdditionalRingSlot") then
				goto continue
			end
			local item
			if slotName == override.repSlotName then
				item = override.repItem
			elseif override.repItem and override.repSlotName:match("^Weapon 1") and slotName:match("^Weapon 2") and
			(override.repItem.base.type == "Staff" or override.repItem.base.type == "Two Handed Sword" or override.repItem.base.type == "Two Handed Axe" or override.repItem.base.type == "Two Handed Mace"
			or (override.repItem.base.type == "Bow" and item and item.base.type ~= "Quiver")) then
				goto continue
			elseif slot.nodeId and override.spec then
				item = build.itemsTab.items[env.spec.jewels[slot.nodeId]]
			else
				item = build.itemsTab.items[slot.selItemId]
			end
			if item and item.grantedSkills then
				-- Find skills granted by this item
				for _, skill in ipairs(item.grantedSkills) do
					local skillData = env.data.skills[skill.skillId]
					local grantedSkill = copyTable(skill)
					grantedSkill.nameSpec = skillData and skillData.name or nil
					grantedSkill.sourceItem = item
					grantedSkill.slotName = slotName
					t_insert(env.grantedSkillsItems, grantedSkill)
				end
			end
			if item and item.baseModList and calcs.observedModList(env, item.baseModList):Flag(nil, "CanExplode") then
				t_insert(env.explodeSources, item)
			end
			if slot.weaponSet and slot.weaponSet ~= (build.itemsTab.activeItemSet.useSecondWeaponSet and 2 or 1) then
				goto continue
			end
			if slot.weaponSet == 2 and build.itemsTab.activeItemSet.useSecondWeaponSet then
				slotName = slotName:gsub(" Swap","")
			end
			if slot.nodeId then
				-- Slot is a jewel socket, check if socket is allocated
				if not env.allocNodes[slot.nodeId] then
					goto continue
				elseif item then
					if item.jewelData then
						item.jewelData.limitDisabled = nil
					end
					if item and item.type == "Jewel" and item.name:match("The Adorned, Crimson Jewel") then
						if item.jewelData.corruptedMagicJewelIncEffect then
							corruptedJewelEffect.MAGIC = item.jewelData.corruptedMagicJewelIncEffect / 100
						end
						if item.jewelData.corruptedRareJewelIncEffect then
							corruptedJewelEffect.RARE = item.jewelData.corruptedRareJewelIncEffect / 100
						end
					end
					if item.limit and not env.configInput.ignoreJewelLimits then
						local limitKey = item.base.subType == "Timeless" and "Historic" or item.title
						if jewelLimits[limitKey] and jewelLimits[limitKey] >= item.limit then
							if item.jewelData then
								item.jewelData.limitDisabled = true
							end
							env.itemWarnings.jewelLimitWarning = env.itemWarnings.jewelLimitWarning or { }
							t_insert(env.itemWarnings.jewelLimitWarning, limitKey)
							goto continue
						else
							jewelLimits[limitKey] = (jewelLimits[limitKey] or 0) + 1
						end
					end
					if item and ( item.jewelRadiusIndex or (override and override.extraJewelFuncs and #override.extraJewelFuncs > 0) ) then
						-- Jewel has a radius, add it to the list
						local funcList = (item.jewelData and item.jewelData.funcList) or { { type = "Self", func = function(node, out, data)
							-- Default function just tallies all stats in radius
							if node then
								for _, stat in pairs({"Str","Dex","Int"}) do
									data[stat] = (data[stat] or 0) + out:Sum("BASE", nil, stat)
								end
							end
						end } }
						for _, func in ipairs(funcList) do
							local node = env.spec.nodes[slot.nodeId]
							t_insert(env.radiusJewelList, {
								nodes = node.nodesInRadius and node.nodesInRadius[item.jewelRadiusIndex] or { },
								func = func.func,
								type = func.type,
								item = item,
								nodeId = slot.nodeId,
								attributes = node.attributesInRadius and node.attributesInRadius[item.jewelRadiusIndex] or { },
								data = { }
							})
							if func.type ~= "Self" and node.nodesInRadius then
								-- Add nearby unallocated nodes to the extra node list
								for nodeId, node in pairs(node.nodesInRadius[item.jewelRadiusIndex]) do
									if not env.allocNodes[nodeId] then
										env.extraRadiusNodeList[nodeId] = env.spec.nodes[nodeId]
									end
								end
							end
						end
						for _, funcData in ipairs(override and override.extraJewelFuncs and override.extraJewelFuncs:List({item = item}, "ExtraJewelFunc") or {}) do
							local node = env.spec.nodes[slot.nodeId]
							local radius
							for index, data in pairs(data.jewelRadius) do
								if funcData.radius == data.label then
									radius = index
									break
								end
							end
							t_insert(env.radiusJewelList, {
								nodes = node.nodesInRadius and node.nodesInRadius[radius] or { },
								func = funcData.func,
								type = funcData.type,
								item = item,
								nodeId = slot.nodeId,
								attributes = node.attributesInRadius and node.attributesInRadius[radius] or { },
								data = { }
							})
							if funcData.type ~= "Self" and node.nodesInRadius then
								-- Add nearby unallocated nodes to the extra node list
								for nodeId, node in pairs(node.nodesInRadius[radius]) do
									if not env.allocNodes[nodeId] then
										env.extraRadiusNodeList[nodeId] = env.spec.nodes[nodeId]
									end
								end
							end
						end
					end
				end
			end
			if item and item.type == "Flask" and item.base.subType == "Life" and item.flaskData then
				-- Keep highest life flask recovery even if this slot is later disabled (e.g. Poisonous Concoction).
				env.itemModDB.multipliers["LifeFlaskRecovery"] = m_max(env.itemModDB.multipliers["LifeFlaskRecovery"] or 0, item.flaskData.lifeTotal or 0)
			end
			items[slotName] = item
			::continue::
		end

		if not env.configInput.ignoreItemDisablers then
			local itemDisabled = {}
			local itemDisablers = {}
			-- First check tree nodes for disabled items.  This will break if there's ever an anointable node that disables items
			for _, mod in ipairs(env.initialNodeModDB:Tabulate("Flag", { source = "Tree" }, "CanNotUseItem")) do
				mod = mod.mod
				-- checks if it disables another slot
				for _, tag in ipairs(mod) do
					if tag.type == "DisablesItem" then
						if tag.excludeItemType and items[tag.slotName] and items[tag.slotName].type == tag.excludeItemType then
							break
						end
						itemDisablers[mod.source] = tag.slotName
						itemDisabled[tag.slotName] = mod.source
						break
					end
				end
			end
			for _, slot in ipairs(build.itemsTab.orderedSlots) do
				local slotName = slot.slotName
				if items[slotName] then
					local srcList = items[slotName].modList or items[slotName].slotModList[slot.slotNum]
					for _, mod in ipairs(srcList) do
						-- checks if it disables another slot
						for _, tag in ipairs(mod) do
							if tag.type == "DisablesItem" then
								-- e.g. Tincture in Flask 5 while using a Micro-Distillery Belt
								if tag.excludeItemType and items[tag.slotName] and items[tag.slotName].type == tag.excludeItemType then
									break
								end
								itemDisablers[slotName] = tag.slotName
								itemDisabled[tag.slotName] = slotName
								break
							end
						end
					end
				end
			end
			local visited = {}
			local trueDisabled = {}
			for slot in pairs(itemDisablers) do
				if not visited[slot] then
					-- find chain start
					local curChain = { slot = true }
					while itemDisabled[slot] do
						slot = itemDisabled[slot]
						if curChain[slot] then break end -- detect cycles
						curChain[slot] = true
					end

					-- step through the chain of disabled items, disabling every other one
					repeat
						visited[slot] = true
						slot = itemDisablers[slot]
						if not slot then break end
						visited[slot] = true
						trueDisabled[slot] = true
						slot = itemDisablers[slot]
					until(not slot or visited[slot])
				end
			end
			for slot in pairs(trueDisabled) do
				items[slot] = nil
			end
		end

		for _, slot in ipairs(build.itemsTab.orderedSlots) do
			local item = items[slot.slotName]
			local missingAnoints = build.itemsTab:getMissingAnointCount(item)
			if missingAnoints > 0 then
				local slotLabel = slot.label
				if missingAnoints > 1 then
					slotLabel = slotLabel .. " (" .. missingAnoints .. " missing)"
				end
				env.itemWarnings.missingAnointWarning = env.itemWarnings.missingAnointWarning or { }
				t_insert(env.itemWarnings.missingAnointWarning, slotLabel)
			end
		end

		-- Wickerman slots follow ordinary equipment. Collect their bonus modifiers
		-- before scaling gloves/boots so the result does not depend on slot order.
		-- Glove/boot bonus scaling must include Custom Modifiers and Wickerman items as well as passive nodes.
		local equipmentBonusModDB = calcs.createModDB(env.initialNodeModDB, env.queryObserver)
		equipmentBonusModDB:AddList(build.configTab.modList)
		for _, item in pairs(items) do
			if item.type == "Viscera" then
				for _, mod in ipairs(item.modList or { }) do
					if mod.name == "EffectOfBonusesFromGloves" or mod.name == "EffectOfBonusesFromBoots" then
						equipmentBonusModDB:AddMod(mod)
					end
				end
			end
		end

		env.itemSlotIndex = { }
		-- Track which flask slot (1-5) each flask is in, for adjacency checks
		env.flaskSlotMap = { }
		env.flaskSlotOccupied = { }
		for _, slot in ipairs(build.itemsTab.orderedSlots) do
			local slotName = slot.slotName
			local item = items[slotName]
			if item then
				env.itemSlotIndex[item] = tonumber(slotName:match("%d+")) or 0
			end
			if item and item.type == "Flask" then
				env.itemModDB.conditions["Have"..item.baseName:gsub("%s+", "")] = true
				if slot.active then
					env.flasks[item] = true
				end
				local flaskNum = tonumber(slotName:match("Flask (%d+)"))
				if flaskNum then
					env.flaskSlotMap[item] = flaskNum
					env.flaskSlotOccupied[flaskNum] = true
				end
				if item.base.subType == "Life" then
					local highestCharges = env.itemModDB.multipliers["LifeFlaskCharges"] or 0
					if item.flaskData.chargesMax > highestCharges then
						env.itemModDB.multipliers["LifeFlaskCharges"] = item.flaskData.chargesMax
					end
				end
				item = nil
			elseif item and item.type == "Tincture" then
				if slot.active then
					env.tinctures[item] = true
				end
				item = nil
			end
			local scale = 1
			if item and item.type == "Jewel" and item.base.subType == "Abyss" and slot.parentSlot then
				-- Check if the item in the parent slot has enough Abyssal Sockets
				local parentItem = env.player.itemList[slot.parentSlot.slotName]
				if not parentItem or parentItem.abyssalSocketCount < slot.slotNum then
					item = nil
				else
					scale = parentItem.socketedJewelEffectModifier
				end
			end
			if slot.nodeId and item and item.type == "Jewel" and item.jewelData and item.jewelData.jewelIncEffectFromClassStart then
				local node = env.spec.nodes[slot.nodeId]
				if node and node.distanceToClassStart then
					scale = scale + node.distanceToClassStart * (item.jewelData.jewelIncEffectFromClassStart / 100)
				end
			end
			if item then
				env.player.itemList[slotName] = item
				-- Merge mods for this item
				local srcList = item.modList or (item.slotModList and item.slotModList[slot.slotNum]) or {}
				if env.requirementsTableItems and item.requirements and not accelerate.requirementsItems then
					t_insert(env.requirementsTableItems, {
						source = "Item",
						sourceItem = item,
						sourceSlot = slotName,
						Str = item.requirements.strMod,
						Dex = item.requirements.dexMod,
						Int = item.requirements.intMod,
					})
				end
				if item.type == "Jewel" and item.base.subType == "Abyss" then
					-- Update Abyss Jewel conditions/multipliers
					local cond = "Have"..item.baseName:gsub(" ","")
					local mult = item.baseName:gsub(" ","")
					if not env.itemModDB.conditions[cond] then
						env.itemModDB.conditions[cond] = true
						env.itemModDB.multipliers["AbyssJewelType"] = (env.itemModDB.multipliers["AbyssJewelType"] or 0) + 1
					end
					if slot.parentSlot then
						env.itemModDB.conditions[cond.."In"..slot.parentSlot.slotName] = true
						env.itemModDB.multipliers[mult.."In"..slot.parentSlot.slotName] = (env.itemModDB.multipliers[mult.."In"..slot.parentSlot.slotName] or 0) + 1
					end
					env.itemModDB.multipliers["AbyssJewel"] = (env.itemModDB.multipliers["AbyssJewel"] or 0) + 1
					if item.rarity == "NORMAL" then env.itemModDB.multipliers["NormalAbyssJewels"] = (env.itemModDB.multipliers["NormalAbyssJewels"] or 0) + 1 end
					if item.rarity == "MAGIC" then env.itemModDB.multipliers["MagicAbyssJewels"] = (env.itemModDB.multipliers["MagicAbyssJewels"] or 0) + 1 end
					if item.rarity == "RARE" then env.itemModDB.multipliers["RareAbyssJewels"] = (env.itemModDB.multipliers["RareAbyssJewels"] or 0) + 1 end
					if item.rarity == "UNIQUE" or item.rarity == "RELIC" then env.itemModDB.multipliers["UniqueAbyssJewels"] = (env.itemModDB.multipliers["UniqueAbyssJewels"] or 0) + 1 end
					env.itemModDB.multipliers[item.baseName:gsub(" ","")] = (env.itemModDB.multipliers[item.baseName:gsub(" ","")] or 0) + 1
				end
				if item.type == "Shield" and env.allocNodes[45175] and env.allocNodes[45175].dn == "Necromantic Aegis" then
					-- Special handling for Necromantic Aegis
					env.aegisModList = calcs.newModList(env)
					for _, mod in ipairs(srcList) do
						-- Filter out mods that apply to socketed gems, or which add supports
						local add = true
						for _, tag in ipairs(mod) do
							if tag.type == "SocketedIn" then
								add = false
								break
							end
						end
						if add then
							env.aegisModList:ScaleAddMod(mod, scale)
						else
							env.itemModDB:ScaleAddMod(mod, scale)
						end
					end
				elseif (slotName == "Weapon 1" or slotName == "Weapon 2") and modDB.conditions["AffectedByEnergyBlade"] then
					local previousItem = env.player.itemList[slotName]
					local type = previousItem and previousItem.weaponData and previousItem.weaponData[1].type
					local info = env.data.weaponTypeInfo[type]
					if info and type ~= "Bow" then
						local name = info.oneHand and "Energy Blade One Handed" or "Energy Blade Two Handed"
						local item = new("Item"):Item()
						item.name = name
						item.base = data.itemBases[name]
						item.baseName = name
						item.classRequirementModLines = { }
						item.buffModLines = { }
						item.enchantModLines = { }
						item.scourgeModLines = { }
						item.implicitModLines = { }
						item.explicitModLines = { }
						item.crucibleModLines = { }
						item.quality = 0
						item.rarity = "NORMAL"
						if item.baseName.implicit then
							local implicitIndex = 1
							for line in item.baseName.implicit:gmatch("[^\n]+") do
								local modList, extra = modLib.parseMod(line)
								t_insert(item.implicitModLines, { line = line, extra = extra, modList = modList or { }, modTags = item.baseName.implicitModTypes and item.baseName.implicitModTypes[implicitIndex] or { } })
								implicitIndex = implicitIndex + 1
							end
						end
						item:NormaliseQuality()
						item:BuildAndParseRaw()
						item.sockets = previousItem.sockets
						item.abyssalSocketCount = previousItem.abyssalSocketCount
						env.player.itemList[slotName] = item
					else
						env.itemModDB:ScaleAddList(srcList, scale)
					end
				elseif slotName == "Weapon 1" and item.name == "The Iron Mass, Gladius" then
					-- Special handling for The Iron Mass
					env.theIronMass = calcs.newModList(env)
					for _, mod in ipairs(srcList) do
						-- Filter out mods that apply to socketed gems, or which add supports
						local add = true
						for _, tag in ipairs(mod) do
							if tag.type == "SocketedIn" then
								add = false
								break
							end
						end
						if add then
							env.theIronMass:ScaleAddMod(mod, scale)
						end
						-- Add all the stats to player as well
						env.itemModDB:ScaleAddMod(mod, scale)
					end
				elseif slotName == "Weapon 1" and item.grantedSkills[1] and item.grantedSkills[1].skillId == "UniqueAnimateWeapon" then
					-- Special handling for The Dancing Dervish
					env.weaponModList1 = calcs.newModList(env)
					for _, mod in ipairs(srcList) do
						-- Filter out mods that apply to socketed gems, or which add supports
						local add = true
						for _, tag in ipairs(mod) do
							if tag.type == "SocketedIn" then
								add = false
								break
							end
						end
						if add then
							env.weaponModList1:ScaleAddMod(mod, scale)
						else
							env.itemModDB:ScaleAddMod(mod, scale)
						end
					end
				elseif item.name:match("Kalandra's Touch") then
					local otherRing = items[(slotName == "Ring 1" and "Ring 2") or (slotName == "Ring 2" and "Ring 1")]
					if otherRing and not otherRing.name:match("Kalandra's Touch") then
						for _, mod in ipairs(otherRing.modList or otherRing.slotModList[slot.slotNum] or {}) do
							-- Filter out SocketedIn type mods
							for _, tag in ipairs(mod) do
								if tag.type == "SocketedIn" then
									goto skip_mod
								end
							end

							local modCopy = copyTable(mod)
							modLib.setSource(modCopy, item.modSource)
							env.itemModDB:ScaleAddMod(modCopy, scale)

							::skip_mod::
						end
						-- Adjust multipliers based on other ring
						for mult, property in pairs({["CorruptedItem"] = "corrupted", ["ShaperItem"] = "shaper", ["ElderItem"] = "elder", ["WarlordItem"] = "adjudicator", ["HunterItem"] = "basilisk", ["CrusaderItem"] = "crusader", ["RedeemerItem"] = "eyrie"}) do
							if otherRing[property] then
								env.itemModDB.multipliers[mult] = (env.itemModDB.multipliers[mult] or 0) + 1
								env.itemModDB.multipliers["Non"..mult] = (env.itemModDB.multipliers["Non"..mult] or 0) - 1
							end
						end
						if otherRing.elder or otherRing.shaper then
							env.itemModDB.multipliers.ShaperOrElderItem = (env.itemModDB.multipliers.ShaperOrElderItem or 0) + 1
						end
						-- Esh of the Storm, Tul of the Blizzard
						local otherRingKey = otherRing.baseName:gsub(" ", "").."Equipped"
						if otherRingKey then
							env.itemModDB.multipliers[otherRingKey] = (env.itemModDB.multipliers[otherRingKey] or 0) + 1
						end
					end
					-- Only ExtraSkill implicit mods work (none should but this is likely an in game bug)
					for _, mod in ipairs(srcList) do
						if mod.name == "ExtraSkill" then
							env.itemModDB:ScaleAddMod(mod, scale)
						end
					end
				elseif item.type == "Quiver" and (items["Weapon 1"] and items["Weapon 1"].name:match("Widowhail") or env.initialNodeModDB:Sum("INC", nil, "EffectOfBonusesFromQuiver") > 0) then
					local widowHailMod= (1 + (items["Weapon 1"] and calcs.observedModList(env, items["Weapon 1"].baseModList):Sum("INC", nil, "EffectOfBonusesFromQuiver") + env.initialNodeModDB:Sum("INC", nil, "EffectOfBonusesFromQuiver") or 100) / 100)
					scale = scale * widowHailMod
					env.itemModDB:NewMod("WidowHailMultiplier", "BASE", widowHailMod, "Widowhail")
					local combinedList = calcs.newModList(env)
					for _, mod in ipairs(srcList) do
						combinedList:MergeMod(mod)
					end
					env.itemModDB:ScaleAddList(combinedList, scale)
				elseif corruptedJewelEffect[item.rarity] and item.type == "Jewel" and item.corrupted and slot.nodeId and item.base.subType ~= "Charm" and not env.spec.nodes[slot.nodeId].containJewelSocket then
					scale = scale + corruptedJewelEffect[item.rarity]
					local combinedList = calcs.newModList(env)
					for _, mod in ipairs(srcList) do
						combinedList:MergeMod(mod)
					end	
					env.itemModDB:ScaleAddList(combinedList, scale)
				-- Apply increased/reduced bonuses from equipped gloves from Custom Modifiers and Wickerman items, as well as passives.
				elseif item.type == "Gloves" and calcLib.mod(equipmentBonusModDB, nil, "EffectOfBonusesFromGloves") ~=1 then
					scale = calcLib.mod(equipmentBonusModDB, nil, "EffectOfBonusesFromGloves") - 1
					local combinedList = calcs.newModList(env)
					for _, mod in ipairs(srcList) do
						combinedList:MergeMod(mod)
					end
					local scaledList = calcs.newModList(env)
					scaledList:ScaleAddList(combinedList, scale)
					for _, mod in ipairs(scaledList) do
						combinedList:MergeMod(mod, true)
					end
					env.itemModDB:AddList(combinedList)
				-- Apply increased/reduced bonuses from equipped boots from Custom Modifiers and Wickerman items, as well as passives.
				elseif item.type == "Boots" and calcLib.mod(equipmentBonusModDB, nil, "EffectOfBonusesFromBoots") ~= 1 then
					scale = calcLib.mod(equipmentBonusModDB, nil, "EffectOfBonusesFromBoots") - 1
					local combinedList = calcs.newModList(env)
					for _, mod in ipairs(srcList) do
						combinedList:MergeMod(mod)
					end
					local scaledList = calcs.newModList(env)
					scaledList:ScaleAddList(combinedList, scale)
					for _, mod in ipairs(scaledList) do
						combinedList:MergeMod(mod, true)
					end
					env.itemModDB:AddList(combinedList)
				else
					env.itemModDB:ScaleAddList(srcList, scale)
				end
				-- set conditions on restricted items
				if item.classRestriction then
					env.itemModDB.conditions[item.title:gsub(" ", "")] = item.classRestriction
				end
				if item.type ~= "Jewel" and item.type ~= "Flask" and item.type ~= "Tincture" and item.type ~= "Graft"
				and item.type ~= "Viscera" then
					-- Update item counts
					local key
					if item.rarity == "UNIQUE" or item.rarity == "RELIC" then
						if item.foulborn then
							env.itemModDB.multipliers["FoulbornUniqueItem"] = (env.itemModDB.multipliers["FoulbornUniqueItem"] or 0) + 1
						end
						key = "UniqueItem"
					elseif item.rarity == "RARE" then
						key = "RareItem"
					elseif item.rarity == "MAGIC" then
						key = "MagicItem"
					else
						key = "NormalItem"
					end
					env.itemModDB.multipliers[key] = (env.itemModDB.multipliers[key] or 0) + 1
					env.itemModDB.conditions[key .. "In" .. slotName] = true
					for mult, property in pairs({["CorruptedItem"] = "corrupted", ["ShaperItem"] = "shaper", ["ElderItem"] = "elder", ["WarlordItem"] = "adjudicator", ["HunterItem"] = "basilisk", ["CrusaderItem"] = "crusader", ["RedeemerItem"] = "eyrie"}) do
						if item[property] then
							env.itemModDB.multipliers[mult] = (env.itemModDB.multipliers[mult] or 0) + 1
						else
							env.itemModDB.multipliers["Non"..mult] = (env.itemModDB.multipliers["Non"..mult] or 0) + 1
						end
					end
					if item.shaper or item.elder then
						env.itemModDB.multipliers.ShaperOrElderItem = (env.itemModDB.multipliers.ShaperOrElderItem or 0) + 1
					end
					env.itemModDB.multipliers[item.type:gsub(" ", ""):gsub(".+Handed", "").."Item"] = (env.itemModDB.multipliers[item.type:gsub(" ", ""):gsub(".+Handed", "").."Item"] or 0) + 1
					-- base ring count, e.g. Cryonic, Synaptic for Breachlord Esh of the Storm, Tul of the Blizzard
					if item.type == "Ring" then
						local key = item.baseName:gsub(" ", "").."Equipped"
						env.itemModDB.multipliers[key] = (env.itemModDB.multipliers[key] or 0) + 1
					end
					local filled, colours, active, empty, overflow = countSocketedGems(env, slotName, item)
					env.itemModDB.multipliers["SocketedGemsIn" .. slotName] = filled
					env.itemModDB.multipliers["SocketedRedGemsIn" .. slotName] = colours.R
					env.itemModDB.multipliers["SocketedGreenGemsIn" .. slotName] = colours.G
					env.itemModDB.multipliers["SocketedBlueGemsIn" .. slotName] = colours.B
					env.itemModDB.multipliers["SocketedSkillGemsIn" .. slotName] = active
					env.itemModDB.multipliers["EmptySocketIn" .. slotName] = empty.R + empty.G + empty.B + empty.W
					env.itemModDB.multipliers.EmptyRedSocketsInAnySlot = (env.itemModDB.multipliers.EmptyRedSocketsInAnySlot or 0) + empty.R
					env.itemModDB.multipliers.EmptyGreenSocketsInAnySlot = (env.itemModDB.multipliers.EmptyGreenSocketsInAnySlot or 0) + empty.G
					env.itemModDB.multipliers.EmptyBlueSocketsInAnySlot = (env.itemModDB.multipliers.EmptyBlueSocketsInAnySlot or 0) + empty.B
					env.itemModDB.multipliers.EmptyWhiteSocketsInAnySlot = (env.itemModDB.multipliers.EmptyWhiteSocketsInAnySlot or 0) + empty.W
					-- Warn if socketed gems over socket limit
					if overflow then
						env.itemWarnings.socketLimitWarning = env.itemWarnings.socketLimitWarning or { }
						t_insert(env.itemWarnings.socketLimitWarning, slotName)
					end
				end
			end
		end
		-- Override empty socket calculation if set in config
		env.itemModDB.multipliers.EmptyRedSocketsInAnySlot = (env.configInput.overrideEmptyRedSockets or env.itemModDB.multipliers.EmptyRedSocketsInAnySlot)
		env.itemModDB.multipliers.EmptyGreenSocketsInAnySlot = (env.configInput.overrideEmptyGreenSockets or env.itemModDB.multipliers.EmptyGreenSocketsInAnySlot)
		env.itemModDB.multipliers.EmptyBlueSocketsInAnySlot = (env.configInput.overrideEmptyBlueSockets or env.itemModDB.multipliers.EmptyBlueSocketsInAnySlot)
		env.itemModDB.multipliers.EmptyWhiteSocketsInAnySlot = (env.configInput.overrideEmptyWhiteSockets or env.itemModDB.multipliers.EmptyWhiteSocketsInAnySlot)
		if override.toggleFlask then
			if env.flasks[override.toggleFlask] then
				env.flasks[override.toggleFlask] = nil
			else
				env.flasks[override.toggleFlask] = true
			end
		end
		if override.toggleTincture then
			if env.tinctures[override.toggleTincture] then
				env.tinctures[override.toggleTincture] = nil
			else
				env.tinctures[override.toggleTincture] = true
			end
		end
	end

	-- Merge env.itemModDB with env.ModDB
	mergeDB(env.modDB, env.itemModDB)

	-- Add granted passives (e.g., amulet anoints or Putrid Seed passives)
	if not accelerate.nodeAlloc then
		for _, passive in pairs(tableConcat(env.modDB:List(nil, "GrantedPassive"), env.initialNodeModDB:List(nil, "GrantedPassive"))) do
			local node = env.spec.tree.notableMap[passive] or env.spec.tree.ascendancyMap[passive]
			local specNode = node and env.spec.nodes[node.id] -- use the conquered node data, if available
			node = node or build.latestTree.ascendancyMap[passive]
			if node and (not override.removeNodes or not override.removeNodes[node.id]) then
				env.allocNodes[node.id] = specNode or node
				env.grantedPassives[node.id] = true
				env.extraRadiusNodeList[node.id] = nil
			end
		end
	end

	-- Add granted ascendancy node (e.g., Forbidden Flame/Flesh combo)
	local matchedName = { }
	for _, ascTbl in pairs(env.modDB:List(nil, "GrantedAscendancyNode")) do
		local name = ascTbl.name
		if matchedName[name] and matchedName[name].side ~= ascTbl.side and matchedName[name].matched == false then
			matchedName[name].matched = true
			local node = env.spec.tree.ascendancyMap[name] or build.latestTree.ascendancyMap[name]
			if node and (not override.removeNodes or not override.removeNodes[node.id]) then
				if env.itemModDB.conditions["ForbiddenFlesh"] == env.spec.curClassName and env.itemModDB.conditions["ForbiddenFlame"] == env.spec.curClassName then
					env.allocNodes[node.id] = node
					env.grantedPassives[node.id] = true
				end
			end
		else
			matchedName[name] = { side = ascTbl.side, matched = false }
		end
	end

	-- Merge modifiers for allocated passives
	do
		-- The next Full DPS skill has the same passives and radius jewels.
		local passives = accelerate.nodeAlloc and accelerate.requirementsItems and env.mergedPassives
		if not passives then
			passives = { }
			passives.modList, passives.explodeSources = calcs.buildModListForNodeList(env, env.allocNodes, true)
			env.mergedPassives = passives
		end
		env.modDB:AddList(passives.modList)
		env.explodeSources = tableConcat(passives.explodeSources, env.explodeSources)
	end
	-- Only a real radius function needs a second setup pass. Kept items already have it.
	if not accelerate.nodeAlloc and not accelerate.requirementsItems and not override.extraJewelFuncs then
		local extra = env.modDB:Tabulate("LIST", nil, "ExtraJewelFunc")
		if extra[1] then
			-- Keep the first pass's actor out of the caller's override.
			override = copyTable(override, true)
			override.extraJewelFuncs = calcs.newModList(env)
			override.extraJewelFuncs.actor = env.player
			for _, mod in ipairs(extra) do
				override.extraJewelFuncs:AddMod(mod.mod)
			end
			return calcs.initEnv(build, mode, override, specEnv, queryObserver)
		end
	end

	-- Find skills granted by tree nodes
	if not accelerate.nodeAlloc then
		for _, node in pairs(env.allocNodes) do
			for _, skill in ipairs(node.grantedSkills) do
				local grantedSkill = copyTable(skill)
				grantedSkill.sourceNode = node
				t_insert(env.grantedSkillsNodes, grantedSkill)
			end
		end
	end

	-- Merge Granted Skills Tables
	env.grantedSkills = tableConcat(env.grantedSkillsNodes, env.grantedSkillsItems)
	-- Create skill groups for influence-gated curses entered in Custom Modifiers, just like item-granted curses.
	for _, skill in ipairs(calcs.observedModList(env, build.configTab.modList):List(nil, "ExtraSkill")) do
		if skill.itemRequirement and env.data.skills[skill.skillId] then
			local grantedSkill = copyTable(skill)
			grantedSkill.source = "Config"
			grantedSkill.nameSpec = env.data.skills[skill.skillId].name
			t_insert(env.grantedSkills, grantedSkill)
		end
	end
	-- Only grant these curses while enough items of the required influence are equipped.
	for index = #env.grantedSkills, 1, -1 do
		local requirement = env.grantedSkills[index].itemRequirement
		if requirement and env.itemModDB:GetMultiplier(requirement.multiplier) < requirement.count then
			t_remove(env.grantedSkills, index)
		end
	end

	if not accelerate.skills then
		if env.mode == "MAIN" then
			local function getNormalizedSkillLevel(grantedSkill)
				-- Levels in socketGroup.gemList[1].level are normalized
				-- grantedSkill.level is not causing group match miss which causes all things that rely on group order to fail
				local normalizedGrantedSkill = {
					grantedEffect = data.skills[grantedSkill.skillId],
					level = grantedSkill.level
				}
				calcLib.validateGemLevel(normalizedGrantedSkill)
				return normalizedGrantedSkill.level
			end

			-- Process extra skills granted by items or tree nodes
			local markList = wipeTable(tempTable1)
			for _, grantedSkill in ipairs(env.grantedSkills) do
				-- Check if a matching group already exists
				local group
				for index, socketGroup in pairs(build.skillsTab.socketGroupList) do
					if socketGroup.source == grantedSkill.source and socketGroup.slot == grantedSkill.slotName then
						if socketGroup.gemList[1] and socketGroup.gemList[1].skillId == grantedSkill.skillId and (socketGroup.gemList[1].level == grantedSkill.level or socketGroup.gemList[1].level == getNormalizedSkillLevel(grantedSkill)) then
							group = socketGroup
							markList[socketGroup] = true
							break
						end
					end
				end
				if not group then
					-- Create a new group for this skill
					group = { label = "", enabled = true, gemList = { }, source = grantedSkill.source, slot = grantedSkill.slotName }
					t_insert(build.skillsTab.socketGroupList, group)
					markList[group] = true
				end

				-- Update the group
				group.sourceItem = grantedSkill.sourceItem
				group.sourceNode = grantedSkill.sourceNode
				local activeGemInstance = group.gemList[1] or {
					skillId = grantedSkill.skillId,
					nameSpec = grantedSkill.nameSpec,
					quality = 0,
					enabled = true,
				}
				activeGemInstance.fromItem = grantedSkill.sourceItem ~= nil
				activeGemInstance.gemId = nil
				activeGemInstance.level = grantedSkill.level
				activeGemInstance.enableGlobal1 = true
				activeGemInstance.noSupports = grantedSkill.noSupports
				group.noSupports = grantedSkill.noSupports
				activeGemInstance.triggered = grantedSkill.triggered
				activeGemInstance.triggerChance = grantedSkill.triggerChance
				wipeTable(group.gemList)
				t_insert(group.gemList, activeGemInstance)
				build.skillsTab:ProcessSocketGroup(group)
			end

			if #env.explodeSources ~= 0 then
				-- Check if a matching group already exists
				local group
				for _, socketGroup in pairs(build.skillsTab.socketGroupList) do
					if socketGroup.source == "Explode" then
						group = socketGroup
						break
					end
				end
				if not group then
					-- Create a new group for this skill
					group = { label = "On Kill Monster Explosion", enabled = true, gemList = { }, source = "Explode", noSupports = true }
					t_insert(build.skillsTab.socketGroupList, group)
				end
				-- Update the group
				group.explodeSources = env.explodeSources
				local gemsBySource = { }
				for _, gem in ipairs(group.gemList) do
					if gem.explodeSource then
						gemsBySource[gem.explodeSource.modSource or gem.explodeSource.id] = gem
					end
				end
				wipeTable(group.gemList)
				for _, explodeSource in ipairs(env.explodeSources) do
					local activeGemInstance
					if gemsBySource[explodeSource.modSource or explodeSource.id] then
						activeGemInstance = gemsBySource[explodeSource.modSource or explodeSource.id]
					else
						activeGemInstance = {
							skillId = "EnemyExplode",
							quality = 0,
							enabled = true,
							level = 1,
							triggered = true,
							explodeSource = explodeSource,
						}
					end
					t_insert(group.gemList, activeGemInstance)
				end
				markList[group] = true
				build.skillsTab:ProcessSocketGroup(group)
			end

			-- Remove any socket groups that no longer have a matching item
			local i = 1
			while build.skillsTab.socketGroupList[i] do
				local socketGroup = build.skillsTab.socketGroupList[i]
				if socketGroup.source and not markList[socketGroup] then
					t_remove(build.skillsTab.socketGroupList, i)
					if build.skillsTab.displayGroup == socketGroup then
						build.skillsTab.displayGroup = nil
					end
				else
					i = i + 1
				end
			end
		end

		-- Get the weapon data tables for the equipped weapons
		env.player.weaponData1 = env.player.itemList["Weapon 1"] and env.player.itemList["Weapon 1"].weaponData and env.player.itemList["Weapon 1"].weaponData[1] or copyTable(env.data.unarmedWeaponData[env.classId])
		-- Hide of the Vendigo: Can Attack as though using a Claw while main hand is empty
		if not env.player.itemList["Weapon 1"] and env.modDB:Flag(nil, "CanAttackAsClawUnarmed") then
			env.player.weaponData1.asThoughUsing = { Claw = true }
		end
		if env.player.weaponData1.countsAsDualWielding then
			env.player.weaponData2 = env.player.itemList["Weapon 1"].weaponData[2]
		elseif not env.player.itemList["Weapon 2"] then
			-- Hollow Palm Technique
			if (not env.player.itemList["Weapon 1"]) and (not env.player.itemList["Gloves"]) and env.modDB.mods.Keystone then
				for _, keystone in ipairs(env.modDB.mods.Keystone) do
					if keystone.value == "Hollow Palm Technique" then
						env.player.weaponData2 = copyTable(env.data.unarmedWeaponData[env.classId])
						break
					end
				end
			end
			env.player.weaponData2 = env.player.weaponData2 or { }
		else
			env.player.weaponData2 = env.player.itemList["Weapon 2"].weaponData and env.player.itemList["Weapon 2"].weaponData[2] or { }
		end

		-- Determine main skill group
		if env.mode == "CALCS" then
			env.calcsInput.skill_number = m_min(m_max(#build.skillsTab.socketGroupList, 1), env.calcsInput.skill_number or 1)
			env.mainSocketGroup = env.calcsInput.skill_number
		else
			build.mainSocketGroup = m_min(m_max(#build.skillsTab.socketGroupList, 1), build.mainSocketGroup or 1)
			env.mainSocketGroup = build.mainSocketGroup
		end

		-- Only immutable game data can outlive a candidate. Resolve the current
		-- modifier buckets, socket colours and gem instances on every pass.
		local skillPrep
		if env.reportCache and not env.queryObserver and mode == "CALCULATOR" then
			skillPrep = env.reportCache.skillPrep
			if not skillPrep then
				skillPrep = { gemTypes = { }, stats = { } }
				env.reportCache.skillPrep = skillPrep
			end
		end
		-- Slot-only lookups are also safe for ordinary comparisons without a report cache.
		-- Observed passes still need to record each socket dependency.
		local slotProperties = mode == "CALCULATOR" and not env.queryObserver
			and (env.reportCache or override.addNodes or override.removeNodes) and hasOnlySlotProperties(env.modDB) and { }

		-- Process supports and put them into the correct buckets
		env.crossLinkedSupportGroups = {}
		for _, mod in ipairs(env.modDB:Tabulate("LIST", nil, "LinkedSupport")) do
			env.crossLinkedSupportGroups[mod.mod.sourceSlot] = env.crossLinkedSupportGroups[mod.mod.sourceSlot] or {}
			t_insert(env.crossLinkedSupportGroups[mod.mod.sourceSlot], mod.value.targetSlotName)
		end

		local supportLists = { }
		local cfgByGroup = { }
		local processedSockets = {}
		local socketIndexByGem = {}
		local slotSocketedCounts = {}
		for _, group in ipairs(build.skillsTab.socketGroupList) do
			if group.slot then
				local socketOffset = slotSocketedCounts[group.slot] or 0
				for gemIndex, gemInstance in ipairs(group.gemList) do
					socketIndexByGem[gemInstance] = socketOffset + gemIndex
				end
				slotSocketedCounts[group.slot] = socketOffset + #group.gemList
			end
		end
		-- granted effects normally refer to the global tables in data.skills,
		-- which means that modifying them will do so permanently until the
		-- client is restarted. this avoids that by mapping from the original
		-- table to a modified table.
		---@type table<table, table>
		local fromItemReplacements = {}
		-- Process support gems adding them to applicable support lists
		for index, group in ipairs(build.skillsTab.socketGroupList) do
			local slot = group.slot and build.itemsTab.slots[group.slot]
			group.slotEnabled = not slot or not slot.weaponSet or slot.weaponSet == (build.itemsTab.activeItemSet.useSecondWeaponSet and 2 or 1)
			-- if group is main skill or group is enabled 
			if index == env.mainSocketGroup or (group.enabled and group.slotEnabled) then
				local isTreeSkill = not group.slot and group.source and group.source:lower():find("tree")
				local slotName = group.slot and group.slot:gsub(" Swap", "") or (isTreeSkill and "Passive Tree") or nil
				-- Groups can share a slot but still have separate gem counts and sockets.
				local groupCfg = { slotName = slotName }
				groupCfg.propertyModList = slotProperties and slotProperties[slotName or false]
					or env.modDB:Tabulate("LIST", groupCfg, "GemProperty")
				if slotProperties then
					slotProperties[slotName or false] = groupCfg.propertyModList
				end
				cfgByGroup[group] = groupCfg
				-- Supports are also looked up by slot for item skills and cross-linked groups.
				local targetList = { }
				if slotName then
					supportLists[slotName] = supportLists[slotName] or {}
					supportLists[slotName][group] = targetList
				else
					supportLists[group] = targetList
				end

				local function addExtraSupports(value, grantedEffect, level)
					local grantedEffect = grantedEffect or env.data.skills[value.skillId]
					-- Some skill gems share the same name as support gems, e.g. Barrage.
					-- Since a support gem is expected here, if the first lookup returns a skill, then
					-- prepending "Support" to the skillId will find the support version of the gem.
					if value and grantedEffect and not grantedEffect.support then
						grantedEffect = env.data.skills["Support"..value.skillId]
					end
					if value and grantedEffect then -- Only item ExtraSupport gems should be flagged as fromItem. Imbued gems do not pass this check
						if not fromItemReplacements[grantedEffect] then
							local taggedGrantedEffect = copyTable(grantedEffect, true)
							taggedGrantedEffect.fromItem = true
							fromItemReplacements[grantedEffect] = taggedGrantedEffect
						end
						grantedEffect = fromItemReplacements[grantedEffect]
					end
					if grantedEffect then
						addBestSupport({
							grantedEffect = grantedEffect,
							gemData = env.data.gems[env.data.gemForBaseName[grantedEffect.name:lower()] or env.data.gemForBaseName[(grantedEffect.name .. " Support"):lower()]],
							level = level or value.level,
							appliesToGrantedSkills = value and value.appliesToGrantedSkills,
							quality = 0,
							enabled = true,
						}, targetList, env.mode)
					end
				end

				-- Add extra supports from the item this group is socketed in
				for _, value in ipairs(env.modDB:List(groupCfg, "ExtraSupport")) do
					if not group.source or value.appliesToGrantedSkills then
						addExtraSupports(value)
					end
				end
				-- if the slot has an imbued support, add it as an ExtraSupport
				if build.skillsTab.imbuedSupportBySlot and build.skillsTab.imbuedSupportBySlot[slotName] and group.imbuedSupport then
					local imbuedSupport = build.skillsTab.imbuedSupportBySlot[slotName]
					addExtraSupports(nil, imbuedSupport, 1)
					local imbuedGemData = env.data.gems[env.data.gemForSkill[imbuedSupport]]
					if imbuedGemData and imbuedGemData.secondaryGrantedEffect and imbuedGemData.secondaryGrantedEffect.support then
						addExtraSupports(nil, imbuedGemData.secondaryGrantedEffect, 1)
					end
				end

				local socketedSupportsDisabled = env.modDB:Flag(groupCfg, "SocketedSupportGemsHaveNoEffect")
				for gemIndex, gemInstance in ipairs(group.gemList) do
					-- Add support gems from this group
					if env.mode == "MAIN" then
						gemInstance.displayEffect = nil
						gemInstance.supportEffect = nil
					end
					if gemInstance.enabled then
						local function processGrantedEffect(grantedEffect)
							if not grantedEffect or not grantedEffect.support then
								return
							end
							local socketQuality = getMatchingSocketQuality(env, groupCfg, gemInstance, socketIndexByGem[gemInstance])
							local actualQuality = gemInstance.quality + socketQuality
							local supportEffect = {
								grantedEffect = grantedEffect,
								level = gemInstance.level,
								quality = actualQuality,
								globalQuality = 0,
								itemQuality = 0,
								supportQuality = 0,
								socketQuality = socketQuality,
								srcInstance = gemInstance,
								gemData = gemInstance.gemData,
								superseded = false,
								isSupporting = { },
							}
							if env.mode == "MAIN" then
								gemInstance.displayEffect = supportEffect
								gemInstance.supportEffect = supportEffect
							end
							if gemInstance.gemData then
								applySocketedGemMods(env, supportEffect, groupCfg, gemIndex, processedSockets, skillPrep, slotProperties)
							end
							-- Validate support gem level in case there is no active skill (and no full calculation)
							calcLib.validateGemLevel(supportEffect)

							if not socketedSupportsDisabled
							-- support parts of skill gems are still allowed as
							-- the above only affects support gems.
							or (gemInstance.gemData and not gemInstance.gemData.grantedEffect.support) then
								addBestSupport(supportEffect, targetList, env.mode)
							end
						end
						if gemInstance.gemData then
							processGrantedEffect(gemInstance.gemData.grantedEffect)
							processGrantedEffect(gemInstance.gemData.secondaryGrantedEffect)
						else
							processGrantedEffect(gemInstance.grantedEffect)
						end
					end
				end
			end
		end

		-- Process active skills adding the applicable supports
		local skillsByGroup = { }
		for index, group in ipairs(build.skillsTab.socketGroupList) do
			if index == env.mainSocketGroup or (group.enabled and group.slotEnabled) then
				local groupCfg = cfgByGroup[group]
				local slotName = groupCfg.slotName
				local socketGroupSkillList = { }
				skillsByGroup[group] = socketGroupSkillList
				local slotHasActiveSkill = false

				-- Create active skills
				for gemIndex, gemInstance in ipairs(group.gemList) do
					if gemInstance.enabled and (gemInstance.gemData or gemInstance.grantedEffect) then
						local grantedEffectList = gemInstance.gemData and gemInstance.gemData.grantedEffectList or { gemInstance.grantedEffect }
						local gemSkill
						for index, grantedEffect in ipairs(grantedEffectList) do
							if not grantedEffect.support and not grantedEffect.unsupported and (not grantedEffect.hasGlobalEffect or gemInstance["enableGlobal"..index]) then
								slotHasActiveSkill = true
								local socketQuality = getMatchingSocketQuality(env, groupCfg, gemInstance, socketIndexByGem[gemInstance])
								local actualQuality = gemInstance.quality + socketQuality
								local activeEffect = {
									grantedEffect = grantedEffect,
									level = gemInstance.level,
									quality = actualQuality,
									globalQuality = 0,
									itemQuality = 0,
									supportQuality = 0,
									socketQuality = socketQuality,
									srcInstance = gemInstance,
									gemData = gemInstance.gemData,
								}
								if gemInstance.gemData then
									applySocketedGemMods(env, activeEffect, groupCfg, gemIndex, processedSockets, skillPrep, slotProperties)
								end
								if env.mode == "MAIN" then
									gemInstance.displayEffect = activeEffect
								end
								local appliedSupportList = {}
								if not group.noSupports then
									appliedSupportList = copyTable(supportLists[group] or supportLists[slotName][group], true)
									-- Private calculations must still link supports, but do not rebuild live tooltips.
									if not env.reportCache then
										group.displayGemList = copyTable(group.gemList, true)
									end
									-- if skill granted by unique item, go through all support groups in slot
									if group.source then 
										if supportLists[slotName] then
											if not env.reportCache then
												addDisplaySupports(build.skillsTab.socketGroupList, group, group.slot, group.source)
											end
											for _, supportGroup in pairs(supportLists[slotName]) do
												for _, supportEffect in ipairs(supportGroup) do
													addBestSupport(supportEffect, appliedSupportList, env.mode)
												end
											end
										end
									end
									-- then add supports from crossLinked socketGroups
									for crossLinkedSupportSlot, crossLinkedSupportGroup in pairs(env.crossLinkedSupportGroups) do
										for _, crossLinkedSupportedSlot in ipairs(crossLinkedSupportGroup) do
											if crossLinkedSupportedSlot == slotName and supportLists[crossLinkedSupportSlot] then
												if not env.reportCache then
													addDisplaySupports(build.skillsTab.socketGroupList, group, crossLinkedSupportSlot)
												end
												for _, supportGroup in pairs(supportLists[crossLinkedSupportSlot]) do
													for _, supportEffect in ipairs(supportGroup) do
														addBestSupport(supportEffect, appliedSupportList, env.mode)
													end
												end
											end
										end
									end
								end
								local activeSkill = calcs.createActiveSkill(activeEffect, appliedSupportList, env.player, group)
								if gemInstance.gemData then
									activeSkill.slotName = groupCfg.slotName
								end
								gemSkill = gemSkill or activeSkill
								t_insert(socketGroupSkillList, activeSkill)
								t_insert(env.player.activeSkillList, activeSkill)
							end
						end
						if env.requirementsTableGems and gemInstance.gemData and not accelerate.requirementsGems then
							t_insert(env.requirementsTableGems, {
								source = "Gem",
								sourceGem = gemInstance,
								Str = gemInstance.reqOverride or gemInstance.reqStr,
								Dex = gemInstance.reqOverride or gemInstance.reqDex,
								Int = gemInstance.reqOverride or gemInstance.reqInt,
								sourceSkill = gemSkill,
							})
						end
					end
				end
				
				if not env.reportCache and not slotHasActiveSkill and group.displayGemList then
					group.displayGemList = nil
				end
			end
		end

		-- Process calculated active skill lists
		for index, group in ipairs(build.skillsTab.socketGroupList) do
			local socketGroupSkillList = skillsByGroup[group] or { }
			if index == env.mainSocketGroup or (group.enabled and group.slotEnabled) then
				local groupCfg = cfgByGroup[group]
				for _, value in ipairs(env.modDB:List(groupCfg, "GroupProperty")) do
					env.player.modDB:AddMod(modLib.setSource(value.value, groupCfg.slotName or ""))
				end

				if index == env.mainSocketGroup and #socketGroupSkillList > 0 then
					-- Select the main skill from this socket group
					local activeSkillIndex
					if env.mode == "CALCS" then
						group.mainActiveSkillCalcs = m_min(#socketGroupSkillList, group.mainActiveSkillCalcs or 1)
						activeSkillIndex = group.mainActiveSkillCalcs
					else
						activeSkillIndex = m_min(#socketGroupSkillList, group.mainActiveSkill or 1)
						if env.mode == "MAIN" then
							group.mainActiveSkill = activeSkillIndex
						end
					end
					env.player.mainSkill = socketGroupSkillList[activeSkillIndex]
				end
			end

			if env.mode == "MAIN" then
				-- Create display label for the socket group if the user didn't specify one
				if group.label and group.label:match("%S") then
					group.displayLabel = group.label
				else
					group.displayLabel = nil
					for _, gemInstance in ipairs(group.gemList) do
						local grantedEffect = gemInstance.gemData and gemInstance.gemData.grantedEffect or gemInstance.grantedEffect
						if grantedEffect and not grantedEffect.support and gemInstance.enabled then
							group.displayLabel = (group.displayLabel and group.displayLabel..", " or "") .. grantedEffect.name
						end
					end
					group.displayLabel = group.displayLabel or "<No active skills>"
				end

				-- Save the active skill list for display in the socket group tooltip
				group.displaySkillList = socketGroupSkillList
			elseif env.mode == "CALCS" then
				group.displaySkillListCalcs = socketGroupSkillList
			end

			-- Check for enabled energy blade to see if we need to regenerate everything.
			if not modDB.conditions["AffectedByEnergyBlade"] and group.enabled and group.slotEnabled then
				for _, gemInstance in ipairs(group.gemList) do
					local grantedEffect = gemInstance.gemData and gemInstance.gemData.grantedEffect or gemInstance.grantedEffect
					if grantedEffect and not grantedEffect.support and gemInstance.enabled and grantedEffect.name == "Energy Blade" then
						override.conditions = override.conditions or { }
						t_insert(override.conditions, "AffectedByEnergyBlade")
						return calcs.initEnv(build, mode, override, specEnv, queryObserver)
					end
				end
			end
		end

		if not env.player.mainSkill then
			-- Add a default main skill if none are specified
			local defaultEffect = {
				grantedEffect = env.data.skills.Melee,
				level = 1,
				quality = 0,
				enabled = true,
			}
			env.player.mainSkill = calcs.createActiveSkill(defaultEffect, { }, env.player)
			t_insert(env.player.activeSkillList, env.player.mainSkill)
		end

		-- Build skill modifier lists
		for _, activeSkill in pairs(env.player.activeSkillList) do
			calcs.buildActiveSkillModList(env, activeSkill, skillPrep and skillPrep.stats)
		end
	else
		-- Wipe skillData and readd required data the rest of the data will be added by the rest of code this stops iterative calculations on skillData not being reset
		for _, activeSkill in pairs(env.player.activeSkillList) do
			local skillData = copyTable(activeSkill.skillData, true)
			activeSkill.skillData = { }
			for _, value in ipairs(env.modDB:List(activeSkill.skillCfg, "SkillData")) do
				activeSkill.skillData[value.key] = value.value
			end
			for _, value in ipairs(activeSkill.skillModList:List(activeSkill.skillCfg, "SkillData")) do
				activeSkill.skillData[value.key] = value.value
			end
			-- These mods were modified with special expressions in buildActiveSkillModList() use old one to avoid more calculations
			activeSkill.skillData.manaReservationPercent = skillData.manaReservationPercent
			activeSkill.skillData.cooldown = skillData.cooldown
			activeSkill.skillData.storedUses = skillData.storedUses
			activeSkill.skillData.CritChance = skillData.CritChance
			activeSkill.skillData.attackTime = skillData.attackTime
			activeSkill.skillData.attackSpeedMultiplier = skillData.attackSpeedMultiplier
			activeSkill.skillData.soulPreventionDuration = activeSkill.soulPreventionDuration
			activeSkill.skillData.totemLevel = skillData.totemLevel
			activeSkill.skillData.damageEffectiveness = skillData.damageEffectiveness
			activeSkill.skillData.stagesMax = skillData.stagesMax
			activeSkill.skillData.manaReservationPercent = skillData.manaReservationPercent
		end
	end

	if env.requirementsTableItems then
		env.requirementsTable = tableConcat(env.requirementsTableItems, env.requirementsTableGems)
	end

	return env, cachedPlayerDB, cachedEnemyDB, cachedMinionDB
end

-- Tells an observer which lookups belong to the setup.
local initEnv = calcs.initEnv
function calcs.initEnv(build, mode, override, specEnv, queryObserver)
	if not queryObserver then
		return initEnv(build, mode, override, specEnv)
	end
	local outer = queryObserver.inSetup
	queryObserver.inSetup = true
	local env, cachedPlayerDB, cachedEnemyDB, cachedMinionDB = initEnv(build, mode, override, specEnv, queryObserver)
	queryObserver.inSetup = outer
	return env, cachedPlayerDB, cachedEnemyDB, cachedMinionDB
end
