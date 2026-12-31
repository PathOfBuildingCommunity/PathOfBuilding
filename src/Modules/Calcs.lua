-- Path of Building
--
-- Module: Calcs
-- Manages the calculation system.
--
local pairs = pairs
local ipairs = ipairs
local t_insert = table.insert
local t_remove = table.remove
local s_format = string.format
local m_min = math.min
local m_ceil = math.ceil

---@class Calcs
local calcs = require("Modules.CalcBase")
calcs.breakdownModule = "Modules.CalcBreakdown"
require("Modules.CalcSetup")
require("Modules.CalcPerform")
require("Modules.CalcActiveSkill")
require("Modules.CalcDefence")
require("Modules.CalcOffence")
require("Modules.CalcTriggers")
require("Modules.CalcMirages")
require("Modules.CalcRelevance")

-- Get the average value of a table -- note this is unused
function math.average(t)
	local sum = 0
	local count = 0
	for k,v in pairs(t) do
		if type(v) == 'number' then
			sum = sum + v
			count = count + 1
		end
	end
	return (sum / count)
end

-- Print various tables to the console
local function infoDump(env)
	if env.modDB.parent then
		env.modDB.parent:Print()
	end
	env.modDB:Print()
	if env.minion then
		ConPrintf("=== Minion Mod DB ===")
		env.minion.modDB:Print()
	end
	ConPrintf("=== Enemy Mod DB ===")
	env.enemyDB:Print()
	local mainSkill = env.minion and env.minion.mainSkill or env.player.mainSkill
	ConPrintf("=== Main Skill ===")
	for _, skillEffect in ipairs(mainSkill.effectList) do
		ConPrintf("%s %d/%d", skillEffect.grantedEffect.name, skillEffect.level, skillEffect.quality)
	end
	ConPrintf("=== Main Skill Flags ===")
	ConPrintf("Mod: %s", modLib.formatFlags(mainSkill.skillCfg.flags, ModFlag))
	ConPrintf("Keyword: %s", modLib.formatFlags(mainSkill.skillCfg.keywordFlags, KeywordFlag))
	ConPrintf("=== Main Skill Mods ===")
	mainSkill.skillModList.parent:Print()
	mainSkill.skillModList:Print()
	ConPrintf("=== Main Skill Data ===")
	prettyPrintTable(mainSkill.skillData)
	ConPrintf("== Aux Skills ==")
	for i, aux in ipairs(env.auxSkillList) do
		ConPrintf("Skill #%d:", i)
		for _, skillEffect in ipairs(aux.effectList) do
			ConPrintf("  %s %d/%d", skillEffect.grantedEffect.name, skillEffect.level, skillEffect.quality)
		end
	end
	ConPrintf("== Output Table ==")
	prettyPrintTable(env.player.output)
end


---@class CalcOverride
---@field spec PassiveSpec?
---@field addNodes table<Node|number, boolean>? A set of passive nodes. Only keyed by node id for anointed nodes.
---@field removeNodes table<Node|number, boolean>? A set of passive nodes. Only keyed by node id for anointed nodes.
---@field repSlotName string? The name of the replaced item slot
---@field repItem Item?
---@field toggleFlask Item? Item object used as a table key.
---@field toggleTincture Item? Item object used as a table key.
---@field conditions string[]?
---@field extraJewelFuncs ModList?

---@class MiscCalculatorOptions
---@field queryObserver table? Private execution-scoped modifier observer.
---@field reportSetup table? Base modifiers scoped to a single PowerBuilder run.
---@field keepsSetup boolean? The override leaves the prepared items and skills alone.
---@field skipEHP boolean? Skip effective hit pool and maximum hit estimations.
---@field skipFullDPS boolean? Skip the Full DPS roll-up.
---@field stopAfterPlayerStat 'Life'|'Defence'|'TotalEHP'|nil Last player calculation needed for a power metric.

local function independentPlayerSkill(skill)
	return not (skill.minion or skill.triggeredBy or isTriggered(skill) or skill.activeEffect.grantedEffect.fromItem)
end

-- Calculations write to the skills, their own tables and the actors. The base
-- modifier list of a skill and the socket group belong to the setup or the build.
-- withModifiers also keeps the modifiers of the player and the enemy.
local function saveCalculationState(env, withModifiers)
	local saved = { }
	local function save(tbl)
		if tbl then
			t_insert(saved, tbl)
			t_insert(saved, copyTable(tbl, true))
		end
	end
	save(env)
	save(env.auxSkillList)
	save(env.flasks)
	save(env.player)
	save(env.player.itemList)
	-- Energy Blade puts the damage and speed for the calculated skill in here.
	save(env.player.weaponData1)
	save(env.player.weaponData2)
	save(env.enemy)
	for _, skill in ipairs(env.player.activeSkillList) do
		save(skill)
		for key, value in pairs(skill) do
			if type(value) == "table" and key ~= "actor" and key ~= "socketGroup" and key ~= "baseSkillModList" and key ~= "skillModList" then
				save(value)
				save(value.skillCond)
			end
		end
		-- Converting added damage replaces its modifiers in here.
		save(skill.baseSkillModList)
		save(skill.minion and skill.minion.itemList)
	end
	if withModifiers then
		for _, db in ipairs({ env.modDB, env.enemyDB }) do
			save(db.conditions)
			save(db.multipliers)
			save(db.mods)
			for _, mods in pairs(db.mods) do
				save(mods)
			end
		end
	end
	return saved
end

local function restoreCalculationState(saved)
	for i = 1, #saved, 2 do
		local tbl = wipeTable(saved[i])
		for key, value in pairs(saved[i + 1]) do
			tbl[key] = value
		end
	end
end

-- Counts modifiers by name, with the plain conditions and multipliers.
local function describeModifiers(env)
	local result = { }
	for actor, db in pairs({ player = env.modDB, enemy = env.enemyDB }) do
		for name, mods in pairs(db.mods) do
			if mods[1] then
				result[actor .. ":" .. name] = #mods
			end
		end
		for _, field in ipairs({ "conditions", "multipliers" }) do
			for name, value in pairs(db[field]) do
				result[actor .. field .. ":" .. name] = value
			end
		end
	end
	return result
end

local preparedParts = { requirementsItems = true, requirementsGems = true, skills = true }

-- Prepares the environment of a report candidate. Candidates that keep the setup
-- share its items and skills, and only merge the passives and modifiers again.
local function initReportEnv(build, override, options, specEnv, prepared)
	if not (options and options.keepsSetup) or prepared.disabled then
		return calcs.initEnv(build, "CALCULATOR", override, specEnv)
	end
	local function reuse()
		local env = prepared.env
		restoreCalculationState(prepared.saved)
		-- Only preparing the skills finds Energy Blade.
		override.conditions = prepared.conditions
		env.override = override
		env.reportCache = specEnv.reportCache
		return calcs.initEnv(build, "CALCULATOR", override, {
			env = env, accelerate = preparedParts, skipBaseSnapshot = true,
			cachedPlayerDB = specEnv.cachedPlayerDB, cachedEnemyDB = specEnv.cachedEnemyDB, cachedMinionDB = specEnv.cachedMinionDB,
			reuseBase = specEnv.reuseBase, base = specEnv.base,
		})
	end
	if prepared.env then
		return reuse()
	end
	local env = calcs.initEnv(build, "CALCULATOR", override, specEnv)
	-- Preparing skills can add modifiers, for example from GroupProperty or
	-- Energy Blade. Those would be missing when the skills are kept.
	local same = specEnv.cachedPlayerDB or specEnv.base
	if same then
		prepared.env, prepared.saved, prepared.conditions = env, saveCalculationState(env), override.conditions
		local expected = describeModifiers(env)
		local actual = describeModifiers((reuse()))
		for name, value in pairs(expected) do
			same = same and actual[name] == value
			actual[name] = nil
		end
		same = same and not next(actual)
	end
	if same then
		return reuse()
	end
	prepared.disabled, prepared.env, prepared.saved = true, nil, nil
	return calcs.initEnv(build, "CALCULATOR", override, specEnv)
end

-- Get calculator for other changes (adding/removing nodes, items, gems, etc)
---@param build Build
---@return fun(override?: CalcOverride, useFullDPS?: boolean, options?: MiscCalculatorOptions): Output calcFunc
---@return Output output
function calcs.getMiscCalculator(build)
	-- Run base calculation pass
	local env, cachedPlayerDB, cachedEnemyDB, cachedMinionDB = calcs.initEnv(build, "CALCULATOR")
	calcs.perform(env)
	local fullDPS = calcs.calcFullDPS(build, "CALCULATOR", {}, { cachedPlayerDB = cachedPlayerDB, cachedEnemyDB = cachedEnemyDB, cachedMinionDB = cachedMinionDB, env = nil})
	local usedFullDPS = #fullDPS.skills > 0
	if usedFullDPS then
		env.player.output.SkillDPS = fullDPS.skills
		env.player.output.FullDPS = fullDPS.combinedDPS
		env.player.output.FullDotDPS = fullDPS.TotalDotDPS
	end
	local withoutBaseSnapshot = { skipBaseSnapshot = true }
	return function(override, useFullDPS, options)
		local calculateFullDPS = usedFullDPS and not (options and options.skipFullDPS) and (useFullDPS ~= false or build.viewMode == "TREE")
		local setup = options and options.reportSetup
		local specEnv
		if not calculateFullDPS then
			specEnv = setup or withoutBaseSnapshot
		elseif setup then
			-- Source-dependent reports keep the ordinary base snapshot and
			-- skill order. Only passive preparation is shared between passes.
			specEnv = { reportCache = setup.reportCache }
		end
		local env, cachedPlayerDB, cachedEnemyDB, cachedMinionDB
		if setup and setup.reuseBase and not calculateFullDPS and not options.queryObserver then
			setup.prepared = setup.prepared or { }
			env = initReportEnv(build, override, options, setup, setup.prepared)
		else
			env, cachedPlayerDB, cachedEnemyDB, cachedMinionDB = calcs.initEnv(build, "CALCULATOR", override, specEnv, options and options.queryObserver)
		end
		-- Trigger-source calculations shared by this override's main and Full DPS passes
		env.triggerSourceCache = { }
		-- Nested skill and Full DPS calculations need the complete output.
		local stopAfter = not calculateFullDPS and options and options.stopAfterPlayerStat
		if stopAfter then
			-- These mirages replace the whole player output after defence.
			local name = env.player.mainSkill.activeEffect.grantedEffect.name
			if name == "Reflection" or name == "Tawhoa's Chosen" then
				stopAfter = nil
			end
		end
		-- With no selected groups the Full DPS column reads CombinedDPS.
		-- Only a private, source-independent report may reuse this scalar.
		local fallback = useFullDPS and not usedFullDPS and setup
			and not options.queryObserver and not options.skipFullDPS and independentPlayerSkill(env.player.mainSkill)
		calcs.perform(env, options and options.skipEHP, fallback and "FullDPS" or stopAfter)
		-- An ordinary skill pass can retain the environment in GlobalCache.
		local reportCache = env.reportCache
		env.reportCache = nil
		if fallback and not env.player.mainSkill.mirage and not next(env.triggerSourceCache) then
			return env.player.output, true
		end
		if calculateFullDPS then
			local mainUUID = cacheSkillUUID(env.player.mainSkill, env)
			local mainEntry = GlobalCache.cachedData["CALCULATOR"][mainUUID]
			-- A mirage uses its source's UUID, but is not the source attack.
			if mainEntry and mainEntry.Env == env and not env.player.mainSkill.skillCfg.skillCond.usedByMirage then
				env.triggerSourceCache[mainUUID] = mainEntry
			end
			-- prevent upcoming calculation from using Cached Data and thus forcing it to re-calculate new FullDPS roll-up 
			-- without this, FullDPS increase/decrease when for node/item/gem comparison would be all 0 as it would be comparing
			-- A with A (due to cache reuse) instead of A with B
			local fullDPS = calcs.calcFullDPS(build, "CALCULATOR", override, {
				cachedPlayerDB = cachedPlayerDB, cachedEnemyDB = cachedEnemyDB, cachedMinionDB = cachedMinionDB,
				triggerSourceCache = env.triggerSourceCache, reportCache = reportCache,
			}, options and options.queryObserver)
			env.player.output.SkillDPS = fullDPS.skills
			env.player.output.FullDPS = fullDPS.combinedDPS
			env.player.output.FullDotDPS = fullDPS.TotalDotDPS
		end
		if options and options.queryObserver then
			options.queryObserver.recorded = true
		end
		return env.player.output
	end, env.player.output
end

local function getActiveSkillCount(activeSkill)
	if not activeSkill.socketGroup then
		return 1, true
	elseif activeSkill.socketGroup.groupCount then
		return activeSkill.socketGroup.groupCount, true
	else
		local gemList = activeSkill.socketGroup.gemList
		for _, gemData in pairs(gemList) do
			if gemData.gemData then
				if gemData.gemData.vaalGem then
					if activeSkill.activeEffect.grantedEffect == gemData.gemData.grantedEffectList[1] then
						return gemData.count or 1,  gemData.enableGlobal1 == true
					elseif activeSkill.activeEffect.grantedEffect == gemData.gemData.grantedEffectList[2] then
						return gemData.count or 1,  gemData.enableGlobal2 == true
					end
				else
					if (activeSkill.activeEffect.grantedEffect == gemData.gemData.grantedEffect and not gemData.gemData.grantedEffect.support) or (activeSkill.activeEffect.grantedEffect == gemData.gemData.secondaryGrantedEffect) then
						return gemData.count or 1, true
					end
				end
			end
		end
	end
	return 1, true
end

-- Finds the last skill of the Full DPS roll-up, and whether every contributor
-- can be calculated without the output of another skill.
local function lastFullDPSSkill(env)
	local lastSkill
	local independent = true
	for _, skill in ipairs(env.player.activeSkillList) do
		if skill.socketGroup and skill.socketGroup.includeInFullDPS then
			local _, enabled = getActiveSkillCount(skill)
			if enabled then
				lastSkill = skill
				independent = independent and independentPlayerSkill(skill)
			end
		end
	end
	return lastSkill, independent
end

-- The report only reads the Full DPS total, so the selected skill needs no
-- calculation of its own. Triggers and mirages calculate their source on demand.
function calcs.getFullDPSPowerCalculator(build, calculate)
	local initialEnv, player, enemy, minion = calcs.initEnv(build, "CALCULATOR")
	if not lastFullDPSSkill(initialEnv) then
		return calculate
	end
	-- specCopy gives each candidate its own modifier buckets. It shares the
	-- mod records, so use fresh inputs when EvalMod can write a dynamic divisor.
	local template
	if calcs.canShareBaseMods(player, enemy, minion) then
		template = { modDB = player, enemyDB = enemy, minion = minion and { modDB = minion } }
	end
	local prepared = { }
	return function(override, useFullDPS, options)
		if options and options.queryObserver then
			return calculate(override, useFullDPS, options)
		end
		local specEnv
		if template and not (override and override.spec and override.spec ~= build.spec) then
			local p, e, m = specCopy(template)
			specEnv = { cachedPlayerDB = p, cachedEnemyDB = e, cachedMinionDB = m }
		else
			specEnv = { useBaseSnapshotAsParent = true }
		end
		specEnv.reportCache = options and options.reportSetup and options.reportSetup.reportCache
		local env, cachedPlayerDB, cachedEnemyDB, cachedMinionDB = initReportEnv(build, override, options, specEnv, prepared)
		-- A passive change may alter which skills contribute.
		local lastSkill, independent = lastFullDPSSkill(env)
		if not lastSkill then
			return calculate(override, useFullDPS, options)
		end
		local fullDPS = calcs.calcFullDPS(build, "CALCULATOR", override, {
			preparedEnv = env, lastPowerSkill = lastSkill, independentSkills = independent,
			cachedPlayerDB = cachedPlayerDB, cachedEnemyDB = cachedEnemyDB, cachedMinionDB = cachedMinionDB,
		})
		-- The report can retain this scalar within the same build revision.
		return { FullDPS = fullDPS.combinedDPS }, true
	end
end

local function hasFullDPSGroup(build)
	for _, group in ipairs(build.skillsTab.socketGroupList) do
		if group.includeInFullDPS then
			return true
		end
	end
	return false
end

local function addDPSComponent(skills, name, dps, source)
	if skills then
		t_insert(skills, { name = name, dps = dps, count = 1, source = source })
	end
end

function calcs.calcFullDPS(build, mode, override, specEnv, queryObserver)
	local fullDPS = {
		combinedDPS = 0,
		TotalDotDPS = 0,
		TotalPoisonDPS = 0,
		causticGroundDPS = 0,
		impaleDPS = 0,
		igniteDPS = 0,
		burningGroundDPS = 0,
		bleedDPS = 0,
		corruptingBloodDPS = 0,
		decayDPS = 0,
		dotDPS = 0,
		cullingMulti = 0
	}

	-- Only the private Power Report pass consumes just the total. Ordinary
	-- callers also need the skill rows, including the empty list for no groups.
	if not (specEnv and (specEnv.preparedEnv or specEnv.reportCache)) then
		fullDPS.skills = { }
	end
	local fullEnv, cachedPlayerDB, cachedEnemyDB, cachedMinionDB
	if specEnv and specEnv.preparedEnv then
		fullEnv = specEnv.preparedEnv
		cachedPlayerDB, cachedEnemyDB, cachedMinionDB = specEnv.cachedPlayerDB, specEnv.cachedEnemyDB, specEnv.cachedMinionDB
	elseif mode == "CALCULATOR" and not hasFullDPSGroup(build) then
		-- Only MAIN can add socket groups. No calculator skill can contribute here.
		return fullDPS
	else
		fullEnv, cachedPlayerDB, cachedEnemyDB, cachedMinionDB = calcs.initEnv(build, mode, override, specEnv, queryObserver)
	end
	fullEnv.triggerSourceCache = mode == "CALCULATOR" and (specEnv and specEnv.triggerSourceCache or { }) or nil
	local usedEnv = nil

	local bleedSource = ""
	local corruptingBloodSource = ""
	local igniteSource = ""
	local burningGroundSource = ""
	local causticGroundSource = ""
	
	for _, activeSkill in ipairs(fullEnv.player.activeSkillList) do
		if activeSkill.socketGroup and activeSkill.socketGroup.includeInFullDPS then
			local activeSkillCount, enabled = getActiveSkillCount(activeSkill)
			if enabled then
				fullEnv.player.mainSkill = activeSkill
				local lastPowerSkill = specEnv and specEnv.lastPowerSkill == activeSkill
				calcs.perform(fullEnv, true, lastPowerSkill and specEnv.independentSkills and "FullDPS" or nil)
				usedEnv = fullEnv
				local minionName = nil
				if activeSkill.minion or usedEnv.minion then
					if usedEnv.minion.output.TotalDPS and usedEnv.minion.output.TotalDPS > 0 then
						minionName = (activeSkill.minion and activeSkill.minion.minionData.name..": ") or (usedEnv.minion and usedEnv.minion.minionData.name..": ") or ""
						if fullDPS.skills then
							t_insert(fullDPS.skills, { name = activeSkill.activeEffect.grantedEffect.name, dps = usedEnv.minion.output.TotalDPS, count = activeSkillCount, trigger = activeSkill.infoTrigger, skillPart = minionName..activeSkill.skillPartName })
						end
						fullDPS.combinedDPS = fullDPS.combinedDPS + usedEnv.minion.output.TotalDPS * activeSkillCount
					end
					if usedEnv.minion.output.BleedDPS and usedEnv.minion.output.BleedDPS > fullDPS.bleedDPS then
						fullDPS.bleedDPS = usedEnv.minion.output.BleedDPS
						bleedSource = activeSkill.activeEffect.grantedEffect.name
					end
					if usedEnv.minion.output.IgniteDPS and usedEnv.minion.output.IgniteDPS > fullDPS.igniteDPS then
						fullDPS.igniteDPS = usedEnv.minion.output.IgniteDPS
						igniteSource = activeSkill.activeEffect.grantedEffect.name
					end
					if usedEnv.minion.output.PoisonDPS and usedEnv.minion.output.PoisonDPS > 0 then
						fullDPS.TotalPoisonDPS = fullDPS.TotalPoisonDPS + usedEnv.minion.output.TotalPoisonDPS * activeSkillCount
					end
					if usedEnv.minion.output.ImpaleDPS and usedEnv.minion.output.ImpaleDPS > 0 then
						fullDPS.impaleDPS = fullDPS.impaleDPS + usedEnv.minion.output.ImpaleDPS * activeSkillCount
					end
					if usedEnv.minion.output.DecayDPS and usedEnv.minion.output.DecayDPS > 0 then
						fullDPS.decayDPS = fullDPS.decayDPS + usedEnv.minion.output.DecayDPS
					end
					if usedEnv.minion.output.TotalDot and usedEnv.minion.output.TotalDot > 0 then
						fullDPS.dotDPS = fullDPS.dotDPS + usedEnv.minion.output.TotalDot
					end
					if usedEnv.minion.output.CullMultiplier and usedEnv.minion.output.CullMultiplier > 1 and usedEnv.minion.output.CullMultiplier > fullDPS.cullingMulti then
						fullDPS.cullingMulti = usedEnv.minion.output.CullMultiplier
					end
					-- This is a fix to prevent skills such as Absolution or Dominating Blow from being counted multiple times when increasing minions count
					if (activeSkill.activeEffect.grantedEffect.name:match("Absolution") and fullEnv.modDB:Flag(false, "Condition:AbsolutionSkillDamageCountedOnce"))
						or (activeSkill.activeEffect.grantedEffect.name:match("Dominating Blow") and fullEnv.modDB:Flag(false, "Condition:DominatingBlowSkillDamageCountedOnce"))
						or (activeSkill.activeEffect.grantedEffect.name:match("Holy Strike") and fullEnv.modDB:Flag(false, "Condition:HolyStrikeSkillDamageCountedOnce"))then
						activeSkillCount = 1
						activeSkill.infoMessage2 = "Skill Damage"
					end
				end

				if activeSkill.mirage then
					local mirageCount = (activeSkill.mirage.count or 1) * activeSkillCount
					if activeSkill.mirage.output.TotalDPS and activeSkill.mirage.output.TotalDPS > 0 then
						if fullDPS.skills then
							t_insert(fullDPS.skills, { name = activeSkill.mirage.name .. " (Mirage)", dps = activeSkill.mirage.output.TotalDPS, count = mirageCount, trigger = activeSkill.mirage.infoTrigger, skillPart = activeSkill.mirage.skillPartName })
						end
						fullDPS.combinedDPS = fullDPS.combinedDPS + activeSkill.mirage.output.TotalDPS * mirageCount
					end
					if activeSkill.mirage.output.BleedDPS and activeSkill.mirage.output.BleedDPS > fullDPS.bleedDPS then
						fullDPS.bleedDPS = activeSkill.mirage.output.BleedDPS
						bleedSource = activeSkill.activeEffect.grantedEffect.name .. " (Mirage)"
					end
					if activeSkill.mirage.output.IgniteDPS and activeSkill.mirage.output.IgniteDPS > fullDPS.igniteDPS then
						fullDPS.igniteDPS = activeSkill.mirage.output.IgniteDPS
						igniteSource = activeSkill.activeEffect.grantedEffect.name .. " (Mirage)"
					end
					if activeSkill.mirage.output.PoisonDPS and activeSkill.mirage.output.PoisonDPS > 0 then
						fullDPS.TotalPoisonDPS = fullDPS.TotalPoisonDPS + activeSkill.mirage.output.TotalPoisonDPS * mirageCount
					end
					if activeSkill.mirage.output.ImpaleDPS and activeSkill.mirage.output.ImpaleDPS > 0 then
						fullDPS.impaleDPS = fullDPS.impaleDPS + activeSkill.mirage.output.ImpaleDPS * mirageCount
					end
					if activeSkill.mirage.output.DecayDPS and activeSkill.mirage.output.DecayDPS > 0 then
						fullDPS.decayDPS = fullDPS.decayDPS + activeSkill.mirage.output.DecayDPS
					end
					if activeSkill.mirage.output.TotalDot and activeSkill.mirage.output.TotalDot > 0 and (activeSkill.skillFlags.DotCanStack or (usedEnv.player.output.TotalDot and usedEnv.player.output.TotalDot == 0)) then
						fullDPS.dotDPS = fullDPS.dotDPS + activeSkill.mirage.output.TotalDot * (activeSkill.skillFlags.DotCanStack and mirageCount or 1)
					end
					if activeSkill.mirage.output.CullMultiplier and activeSkill.mirage.output.CullMultiplier > 1 and activeSkill.mirage.output.CullMultiplier > fullDPS.cullingMulti then
						fullDPS.cullingMulti = activeSkill.mirage.output.CullMultiplier
					end
					if activeSkill.mirage.output.BurningGroundDPS and activeSkill.mirage.output.BurningGroundDPS > fullDPS.burningGroundDPS then
						fullDPS.burningGroundDPS = activeSkill.mirage.output.BurningGroundDPS
						burningGroundSource = activeSkill.activeEffect.grantedEffect.name .. " (Mirage)"
					end
					if activeSkill.mirage.output.CausticGroundDPS and activeSkill.mirage.output.CausticGroundDPS > fullDPS.causticGroundDPS then
						fullDPS.causticGroundDPS = activeSkill.mirage.output.CausticGroundDPS
						causticGroundSource = activeSkill.activeEffect.grantedEffect.name .. " (Mirage)"
					end
				end

				if usedEnv.player.output.TotalDPS and usedEnv.player.output.TotalDPS > 0 then
					if fullDPS.skills then
						t_insert(fullDPS.skills, { name = activeSkill.activeEffect.grantedEffect.name, dps = usedEnv.player.output.TotalDPS, count = activeSkillCount, trigger = activeSkill.infoTrigger, skillPart = minionName and activeSkill.infoMessage2 or activeSkill.skillPartName })
					end
					fullDPS.combinedDPS = fullDPS.combinedDPS + usedEnv.player.output.TotalDPS * activeSkillCount
				end
				if usedEnv.player.output.BleedDPS and usedEnv.player.output.BleedDPS > fullDPS.bleedDPS then
					fullDPS.bleedDPS = usedEnv.player.output.BleedDPS
					bleedSource = activeSkill.activeEffect.grantedEffect.name
				end
				if usedEnv.player.output.CorruptingBloodDPS and usedEnv.player.output.CorruptingBloodDPS > fullDPS.corruptingBloodDPS then
					fullDPS.corruptingBloodDPS = usedEnv.player.output.CorruptingBloodDPS
					corruptingBloodSource = activeSkill.activeEffect.grantedEffect.name
				end
				if usedEnv.player.output.IgniteDPS and usedEnv.player.output.IgniteDPS > fullDPS.igniteDPS then
					fullDPS.igniteDPS = usedEnv.player.output.IgniteDPS
					igniteSource = activeSkill.activeEffect.grantedEffect.name
				end
				if usedEnv.player.output.BurningGroundDPS and usedEnv.player.output.BurningGroundDPS > fullDPS.burningGroundDPS then
					fullDPS.burningGroundDPS = usedEnv.player.output.BurningGroundDPS
					burningGroundSource = activeSkill.activeEffect.grantedEffect.name
				end
				if usedEnv.player.output.PoisonDPS and usedEnv.player.output.PoisonDPS > 0 then
					fullDPS.TotalPoisonDPS = fullDPS.TotalPoisonDPS + usedEnv.player.output.TotalPoisonDPS * activeSkillCount
				end
				if usedEnv.player.output.CausticGroundDPS and usedEnv.player.output.CausticGroundDPS > fullDPS.causticGroundDPS then
					fullDPS.causticGroundDPS = usedEnv.player.output.CausticGroundDPS
					causticGroundSource = activeSkill.activeEffect.grantedEffect.name
				end
				if usedEnv.player.output.ImpaleDPS and usedEnv.player.output.ImpaleDPS > 0 then
					fullDPS.impaleDPS = fullDPS.impaleDPS + usedEnv.player.output.ImpaleDPS * activeSkillCount
				end
				if usedEnv.player.output.DecayDPS and usedEnv.player.output.DecayDPS > 0 then
					fullDPS.decayDPS = fullDPS.decayDPS + usedEnv.player.output.DecayDPS
				end
				if usedEnv.player.output.TotalDot and usedEnv.player.output.TotalDot > 0 then
					fullDPS.dotDPS = fullDPS.dotDPS + usedEnv.player.output.TotalDot * (activeSkill.skillFlags.DotCanStack and activeSkillCount or 1)
				end
				if usedEnv.player.output.CullMultiplier and usedEnv.player.output.CullMultiplier > 1 and usedEnv.player.output.CullMultiplier > fullDPS.cullingMulti then
					fullDPS.cullingMulti = usedEnv.player.output.CullMultiplier
				end

				-- No skill follows in this private report pass, so there is no
				-- environment to reset.
				if lastPowerSkill then
					break
				end
				-- Re-Build env calculator for new run
				local accelerationTbl = {
					nodeAlloc = true,
					requirementsItems = true,
					requirementsGems = true,
					skills = true,
					everything = true,
				}
				fullEnv, _, _, _ = calcs.initEnv(build, mode, override, { cachedPlayerDB = cachedPlayerDB, cachedEnemyDB = cachedEnemyDB, cachedMinionDB = cachedMinionDB, env = fullEnv, accelerate = accelerationTbl }, queryObserver)
			end
		end
	end

	-- A source-dependent Full DPS pass may have published this environment.
	fullEnv.reportCache = nil

	-- Re-Add ailment DPS components
	fullDPS.TotalDotDPS = 0
	if fullDPS.bleedDPS > 0 then
		addDPSComponent(fullDPS.skills, "Best Bleed DPS", fullDPS.bleedDPS, bleedSource)
		fullDPS.TotalDotDPS = fullDPS.TotalDotDPS + fullDPS.bleedDPS
	end
	if fullDPS.corruptingBloodDPS > 0 then
		addDPSComponent(fullDPS.skills, "Corrupting Blood DPS", fullDPS.corruptingBloodDPS, corruptingBloodSource)
		fullDPS.TotalDotDPS = fullDPS.TotalDotDPS + fullDPS.corruptingBloodDPS
	end
	if fullDPS.igniteDPS > 0 then
		addDPSComponent(fullDPS.skills, "Best Ignite DPS", fullDPS.igniteDPS, igniteSource)
		fullDPS.TotalDotDPS = fullDPS.TotalDotDPS + fullDPS.igniteDPS
	end
	if fullDPS.burningGroundDPS > 0 then
		addDPSComponent(fullDPS.skills, "Best Burning Ground DPS", fullDPS.burningGroundDPS, burningGroundSource)
		fullDPS.TotalDotDPS = fullDPS.TotalDotDPS + fullDPS.burningGroundDPS
	end
	if fullDPS.TotalPoisonDPS > 0 then
		fullDPS.TotalPoisonDPS = m_min(fullDPS.TotalPoisonDPS, data.misc.DotDpsCap)
		addDPSComponent(fullDPS.skills, "Full Poison DPS", fullDPS.TotalPoisonDPS)
		fullDPS.TotalDotDPS = fullDPS.TotalDotDPS + fullDPS.TotalPoisonDPS
	end
	if fullDPS.causticGroundDPS > 0 then
		addDPSComponent(fullDPS.skills, "Best Caustic Ground DPS", fullDPS.causticGroundDPS, causticGroundSource)
		fullDPS.TotalDotDPS = fullDPS.TotalDotDPS + fullDPS.causticGroundDPS
	end
	if fullDPS.impaleDPS > 0 then
		addDPSComponent(fullDPS.skills, "Full Impale DPS", fullDPS.impaleDPS)
		fullDPS.combinedDPS = fullDPS.combinedDPS + fullDPS.impaleDPS
	end
	if fullDPS.decayDPS > 0 then
		addDPSComponent(fullDPS.skills, "Full Decay DPS", fullDPS.decayDPS)
		fullDPS.TotalDotDPS = fullDPS.TotalDotDPS + fullDPS.decayDPS
	end
	if fullDPS.dotDPS > 0 then
		addDPSComponent(fullDPS.skills, "Full DoT DPS", fullDPS.dotDPS)
		fullDPS.TotalDotDPS = fullDPS.TotalDotDPS + fullDPS.dotDPS
	end
	fullDPS.TotalDotDPS = m_min(fullDPS.TotalDotDPS, data.misc.DotDpsCap)
	fullDPS.combinedDPS = fullDPS.combinedDPS + fullDPS.TotalDotDPS
	if fullDPS.cullingMulti > 0 then
		fullDPS.cullingDPS = fullDPS.combinedDPS * (fullDPS.cullingMulti - 1)
		addDPSComponent(fullDPS.skills, "Full Culling DPS", fullDPS.cullingDPS)
		fullDPS.combinedDPS = fullDPS.combinedDPS + fullDPS.cullingDPS
	end

	return fullDPS
end

-- Process active skill; a trigger-source cost probe returns the partial output of a rejected candidate.
-- The sources of one override start from the same setup, so a finished one hands its environment to the
-- next. Mirages copy the published skill later and set keepsEnv.
function calcs.buildActiveSkill(env, mode, skill, targetUUID, limitedProcessingFlags, minimumCost, keepsEnv)
	local shares = mode == "CALCULATOR" and not keepsEnv and not env.queryObserver
	-- Keeping the state only pays off with a second source. After the first passive
	-- with more than one, a report keeps it from the first source on.
	local cache = env.reportCache
	if cache and env.freeSources then
		cache.severalSources = true
	end
	local keepsState = shares and (env.freeSources or cache and cache.severalSources)
	local free = env.freeSources or { }
	local source = shares and t_remove(free)
	if source then
		restoreCalculationState(source.saved)
	else
		-- Trigger sources use the same passive override. Avoid rebuilding
		-- the live gem tooltips in their nested setup as well.
		source = { env = calcs.initEnv(env.build, mode, env.override, { skipBaseSnapshot = true, reportCache = env.reportCache }, env.queryObserver) }
		source.saved = keepsState and saveCalculationState(source.env, true)
	end
	local fullEnv = source.env
	fullEnv.buildBreakdown = false
	fullEnv.triggerSourceCost = minimumCost
	if shares then
		-- A source can need sources itself. One in use is not in the list.
		env.freeSources, fullEnv.freeSources, fullEnv.sharesSetup = free, free, true
	end

	-- env.limitedSkills contains a map of uuids that should be limited in calculation
	-- this is in order to prevent infinite recursion loops
	fullEnv.limitedSkills = fullEnv.limitedSkills or {}
	for uuid, _ in pairs(env.limitedSkills or {}) do
		fullEnv.limitedSkills[uuid] = true
	end
	for _, uuid in ipairs(limitedProcessingFlags or {}) do
		fullEnv.limitedSkills[uuid] = true
	end

	targetUUID = targetUUID or cacheSkillUUID(skill, env)
	for _, activeSkill in ipairs(fullEnv.player.activeSkillList) do
		local activeSkillUUID = cacheSkillUUID(activeSkill, fullEnv)
		if activeSkillUUID == targetUUID then
			fullEnv.player.mainSkill = activeSkill
			local costsOnly = limitedProcessingFlags and limitedProcessingFlags.costsOnly
			local result = calcs.perform(fullEnv, true, costsOnly and "SkillCosts" or nil)
			-- A published skill or rejected probe can outlive this report.
			fullEnv.reportCache = nil
			local output = fullEnv.player.output
			if source.saved then
				t_insert(free, source)
			end
			if costsOnly or result == false then
				return output
			end
			return
		end
	end
	ConPrintf("[calcs.buildActiveSkill] Failed to process skill: " .. skill.activeEffect.grantedEffect.name)
end

-- A cost warning does not need a second damage calculation or a retained
-- environment. Use the already reconciled socket groups without replacing
-- MAIN's display lists. Nested trigger sources still require complete results.
local function getSkillCosts(env, skill, index, setup)
	local uuid = cacheSkillUUID(skill, env)
	local cached = GlobalCache.cachedData[env.mode][uuid]
	if cached then
		return cached.Env.player.output, cached.Env.player.mainSkill.skillData
	end

	local probe = calcs.initEnv(env.build, "CALCULATOR", env.override, setup)
	local target = probe.player.activeSkillList[index]
	if not target or cacheSkillUUID(target, probe) ~= uuid then
		-- Fall back to the full UUID search if the groups changed during setup.
		calcs.buildActiveSkill(env, env.mode, skill, uuid)
		cached = GlobalCache.cachedData[env.mode][uuid]
		if cached then
			return cached.Env.player.output, cached.Env.player.mainSkill.skillData
		end
		return
	end
	probe.mode = env.mode
	probe.player.mainSkill = target
	calcs.perform(probe, true, "SkillCosts")
	probe.reportCache = nil
	return probe.player.output, target.skillData
end

-- Build output for display in the side bar or calcs tab
function calcs.buildOutput(build, mode)
	-- Build output for selected main skill
	local env, cachedPlayerDB, cachedEnemyDB, cachedMinionDB = calcs.initEnv(build, mode)
	calcs.perform(env)

	local output = env.player.output

	-- Build output across all skills added to FullDPS skills
	local fullDPS = calcs.calcFullDPS(build, "CALCULATOR", {}, { cachedPlayerDB = cachedPlayerDB, cachedEnemyDB = cachedEnemyDB, cachedMinionDB = cachedMinionDB, env = nil })

	-- Add Full DPS data to main `env`
	env.player.output.SkillDPS = fullDPS.skills
	env.player.output.FullDPS = fullDPS.combinedDPS
	env.player.output.FullDotDPS = fullDPS.TotalDotDPS

	if mode == "MAIN" then
		local setup = { skipBaseSnapshot = true, reuseBase = true, costCache = { } }
		for index, skill in ipairs(env.player.activeSkillList) do
			local costs, skillData = getSkillCosts(env, skill, index, setup)
			if costs then
				output.EnergyShieldProtectsMana = env.modDB:Flag(nil, "EnergyShieldProtectsMana")
				for pool, costResource in pairs({["LifeUnreserved"] = "LifeCost", ["ManaUnreserved"] = "ManaCost", ["Rage"] = "RageCost", ["EnergyShield"] = "ESCost"}) do
					local cachedCost = costs[costResource]
					if cachedCost then
						local totalPool = (output.EnergyShieldProtectsMana and costResource == "ManaCost" and output["EnergyShield"] or 0) + (output[pool] or 0)
						if totalPool < cachedCost then
							local rawPool = pool:gsub("Unreserved$", "")
							local reservation = skillData[rawPool .. "ReservedPercent"]
							-- Skill has both cost and reservation check if there's available pool for raw cost before reservation
							if not reservation or (reservation and (totalPool + m_ceil((output[rawPool] or 0) * reservation / 100)) < cachedCost) then
								if env.player.mainSkill and env.player.mainSkill.activeEffect.grantedEffect.name == skill.activeEffect.grantedEffect.name then
									output[costResource.."Warning"] = true
								end
								output[costResource.."WarningList"] = output[costResource.."WarningList"] or {}
								t_insert(output[costResource.."WarningList"], skill.activeEffect.grantedEffect.name)
							end
						end
					end
				end
				for pool, costResource in pairs({["LifeUnreservedPercent"] = "LifePercentCost", ["ManaUnreservedPercent"] = "ManaPercentCost"}) do
					local cachedCost = costs[costResource]
					if cachedCost then
						if (output[pool] or 0) < cachedCost then
							output[costResource.."PercentCostWarningList"] = output[costResource.."PercentCostWarningList"] or {}
							t_insert(output[costResource.."PercentCostWarningList"], skill.activeEffect.grantedEffect.name)
						end
					end
				end
			end
		end
	
		output.ExtraPoints = env.modDB:Sum("BASE", nil, "ExtraPoints")

		local specCfg = {
			source = "Tree"
		}
		output["Spec:LifeInc"] = env.modDB:Sum("INC", specCfg, "Life")
		output["Spec:ManaInc"] = env.modDB:Sum("INC", specCfg, "Mana")
		output["Spec:ArmourInc"] = env.modDB:Sum("INC", specCfg, "Armour", "ArmourAndEvasion")
		output["Spec:EvasionInc"] = env.modDB:Sum("INC", specCfg, "Evasion", "ArmourAndEvasion")
		output["Spec:EnergyShieldInc"] = env.modDB:Sum("INC", specCfg, "EnergyShield")

		env.skillsUsed = { }
		for _, activeSkill in ipairs(env.player.activeSkillList) do
			for _, skillEffect in ipairs(activeSkill.effectList) do
				env.skillsUsed[skillEffect.grantedEffect.name] = true
			end
			if activeSkill.minion then
				for	_, activeSkill in ipairs(activeSkill.minion.activeSkillList) do
					env.skillsUsed[activeSkill.activeEffect.grantedEffect.id] = true
				end
			end
		end

		env.conditionsUsed = { }
		env.enemyConditionsUsed = { }
		env.minionConditionsUsed = { }
		env.multipliersUsed = { }
		env.enemyMultipliersUsed = { }
		env.perStatsUsed = { }
		env.enemyPerStatsUsed = { }
		env.tagTypesUsed = { }
		env.modsUsed = { }
		local function addTo(out, var, mod)
			-- Do not count Base mods as mods being actually used as they are only used as descriptors for mods
			if mod.source == "Base" then
				return
			end
			if not out[var] then
				out[var] = { }
			end
			t_insert(out[var], mod)
		end
		local function addVarTag(out, tag, mod)
			if tag.varList then
				for _, var in ipairs(tag.varList) do
					addTo(out, var, mod)
				end
			else
				addTo(out, tag.var, mod)
			end
		end
		local function addStatTag(out, tag, mod)
			if tag.varList then
				for _, var in ipairs(tag.statList) do
					addTo(out, var, mod)
				end
			elseif tag.stat then
				addTo(out, tag.stat, mod)
			end
		end
		local function addModTags(actor, mod)
			addTo(env.modsUsed, mod.name, mod)
			
			-- Imply enemy conditionals based on damage type
			-- Needed to preemptively show config options for elemental ailments
			for dmgType, conditions in pairs({["[fi][ig][rn][ei]t?e?"] = {"Ignited", "Burning"}, ["[cf][or][le][de]z?e?"] = {"Frozen"}}) do
				if mod.name:lower():match(dmgType) then
					for _, var in ipairs(conditions) do
						addTo(env.enemyConditionsUsed, var, mod)
					end
				end
			end
			
			for _, tag in ipairs(mod) do
				addTo(env.tagTypesUsed, tag.type, mod)
				if tag.type == "IgnoreCond" then
					break
				elseif tag.type == "Condition" then
					if actor == env.player then
						addVarTag(env.conditionsUsed, tag, mod)
					else
						addVarTag(env.minionConditionsUsed, tag, mod)
					end
				elseif tag.type == "ActorCondition" and tag.var then
					if tag.actor == "enemy" then
						addTo(env.enemyConditionsUsed, tag.var, mod)
					else
						addTo(env.conditionsUsed, tag.var, mod)
					end
				elseif tag.type == "Multiplier" or tag.type == "MultiplierThreshold" then
					if not tag.actor then
						if actor == env.player then
							addVarTag(env.multipliersUsed, tag, mod)
						end
					elseif tag.actor == "enemy" then
						addVarTag(env.enemyMultipliersUsed, tag, mod)
					end
				elseif tag.type == "PerStat" or tag.type == "StatThreshold" then
					if not tag.actor then
						if actor == env.player then
							addStatTag(env.perStatsUsed, tag, mod)
						end
					elseif tag.actor == "enemy" then
						addStatTag(env.enemyPerStatsUsed, tag, mod)
					end
				end
			end
		end
		for _, actor in ipairs({env.player, env.minion}) do
			for modName, modList in pairs(actor.modDB.mods) do
				for _, mod in ipairs(modList) do
					addModTags(actor, mod)
				end
			end
		end
		for _, activeSkill in pairs(env.player.activeSkillList) do
			for _, mod in ipairs(activeSkill.baseSkillModList) do
				addModTags(env.player, mod)
			end
			for _, mod in ipairs(activeSkill.skillModList) do
				addTo(env.modsUsed, mod.name, mod)
				for _, tag in ipairs(mod) do
					addTo(env.tagTypesUsed, tag.type, mod)
				end
			end
			if activeSkill.minion then
				for _, activeSkill in pairs(activeSkill.minion.activeSkillList) do
					for _, mod in ipairs(activeSkill.baseSkillModList) do
						addModTags(env.minion, mod)
					end
				end
			end
		end
		for modName, modList in pairs(env.enemyDB.mods) do
			for _, mod in ipairs(modList) do
				for _, tag in ipairs(mod) do
					if tag.type == "IgnoreCond" then
						break
					elseif tag.type == "Condition" then
						addVarTag(env.enemyConditionsUsed, tag, mod)
					elseif tag.type == "ActorCondition" and tag.var then
						if tag.actor == "enemy" or tag.actor == "player" then
							addTo(env.conditionsUsed, tag.var, mod)
						else
							addTo(env.enemyConditionsUsed, tag.var, mod)
						end
					elseif tag.type == "Multiplier" or tag.type == "MultiplierThreshold" then
						if not tag.actor then
							addVarTag(env.enemyMultipliersUsed, tag, mod)
						end
					end
				end
			end
		end
--		ConPrintf("=== Cond ===")
--		ConPrintTable(env.conditionsUsed)
--		ConPrintf("=== Mult ===")
--		ConPrintTable(env.multipliersUsed)
--		ConPrintf("=== Minion Cond ===")
--		ConPrintTable(env.minionConditionsUsed)
--		ConPrintf("=== Enemy Cond ===")
--		ConPrintTable(env.enemyConditionsUsed)
--		ConPrintf("=== Enemy Mult ===")
--		ConPrintTable(env.enemyMultipliersUsed)
	elseif mode == "CALCS" then
		local buffList = { }
		local combatList = { }
		local curseList = { }
		if output.PowerCharges > 0 then
			t_insert(combatList, s_format("%d Power Charges", output.PowerCharges))
		end
		if output.AbsorptionCharges > 0 then
			t_insert(combatList, s_format("%d Absorption Charges", output.AbsorptionCharges))
		end
		if output.FrenzyCharges > 0 then
			t_insert(combatList, s_format("%d Frenzy Charges", output.FrenzyCharges))
		end
		if output.AfflictionCharges > 0 then
			t_insert(combatList, s_format("%d Affliction Charges", output.AfflictionCharges))
		end
		if output.EnduranceCharges > 0 then
			t_insert(combatList, s_format("%d Endurance Charges", output.EnduranceCharges))
		end
		if output.BrutalCharges > 0 then
			t_insert(combatList, s_format("%d Brutal Charges", output.BrutalCharges))
		end
		if output.BrineCharges > 0 then
			t_insert(combatList, s_format("%d Brine Charges", output.BrineCharges))
		end
		if output.SiphoningCharges > 0 then
			t_insert(combatList, s_format("%d Siphoning Charges", output.SiphoningCharges))
		end
		if output.ChallengerCharges > 0 then
			t_insert(combatList, s_format("%d Challenger Charges", output.ChallengerCharges))
		end
		if output.BlitzCharges > 0 then
			t_insert(combatList, s_format("%d Blitz Charges", output.BlitzCharges))
		end
		if build.calcsTab.mainEnv.multipliersUsed["InspirationCharge"] then
			t_insert(combatList, s_format("%d Inspiration Charges", output.InspirationCharges))
		end
		if output.GhostShrouds > 0 then
			t_insert(combatList, s_format("%d Ghost Shrouds", output.GhostShrouds))
		end
		if output.CrabBarriers > 0 then
			t_insert(combatList, s_format("%d Crab Barriers", output.CrabBarriers))
		end
		if build.calcsTab.mainEnv.multipliersUsed["BloodCharge"] then
			t_insert(combatList, s_format("%d Blood Charges", output.BloodCharges))
		end
		if build.calcsTab.mainEnv.multipliersUsed["SpiritCharge"] then
			t_insert(combatList, s_format("%d Spirit Charges", output.SpiritCharges))
		end
		if build.calcsTab.mainEnv.multipliersUsed["SpiritInfusion"] then
			t_insert(combatList, s_format("%d Spirit Infusions", output.SpiritInfusions))
		end
		if env.player.mainSkill.baseSkillModList:Flag(env.player.mainSkill.skillCfg, "Cruelty") then
			t_insert(combatList, "Cruelty")
		end
		if env.modDB:Flag(nil, "Fortify") then
			t_insert(combatList, "Fortify")
		end
		if env.modDB:Flag(nil, "Onslaught") then
			t_insert(combatList, "Onslaught")
		end
		if env.modDB:Flag(nil, "UnholyMight") then
			t_insert(combatList, "Unholy Might")
		end
		if env.modDB:Flag(nil, "ChaoticMight") then
			t_insert(combatList, "Chaotic Might")
		end
		if env.modDB:Flag(nil, "Tailwind") then
			t_insert(combatList, "Tailwind")
		end
		if env.modDB:Flag(nil, "Adrenaline") then
			t_insert(combatList, "Adrenaline")
		end
		if env.modDB:Flag(nil, "AlchemistsGenius") then
			t_insert(combatList, "Alchemist's Genius")
		end
		if env.modDB:Flag(nil, "HerEmbrace") then
			t_insert(combatList, "Her Embrace")
		end
		if env.modDB:Flag(nil, "AccelerationShrine") then
			t_insert(combatList, "Acceleration Shrine")
		end
		if env.modDB:Flag(nil, "BrutalShrine") then
			t_insert(combatList, "Brutal Shrine")
		end
		if env.modDB:Flag(nil, "DiamondShrine") then
			t_insert(combatList, "Diamond Shrine")
		end
		if env.modDB:Flag(nil, "DivineShrine") then
			t_insert(combatList, "Divine Shrine")
		end
		if env.modDB:Flag(nil, "EchoingShrine") then
			t_insert(combatList, "Echoing Shrine")
		end
		if env.modDB:Flag(nil, "GloomShrine") then
			t_insert(combatList, "Gloom Shrine")
		end
		if env.modDB:Flag(nil, "GreaterFreezingShrine") then
			t_insert(combatList, "Greater Freezing Shrine")
		end
		if env.modDB:Flag(nil, "GreaterShockingShrine") then
			t_insert(combatList, "Greater Shocking Shrine")
		end
		if env.modDB:Flag(nil, "GreaterSkeletalShrine") then
			t_insert(combatList, "Greater Skeletal Shrine")
		end
		if env.modDB:Flag(nil, "ImpenetrableShrine") then
			t_insert(combatList, "Impenetrable Shrine")
		end
		if env.modDB:Flag(nil, "MassiveShrine") then
			t_insert(combatList, "Massive Shrine")
		end
		if env.modDB:Flag(nil, "ReplenishingShrine") then
			t_insert(combatList, "Replenishing Shrine")
		end
		if env.modDB:Flag(nil, "ResistanceShrine") then
			t_insert(combatList, "Resistance Shrine")
		end
		if env.modDB:Flag(nil, "ResonatingShrine") then
			t_insert(combatList, "Resonating Shrine")
		end
		if env.modDB:Flag(nil, "LesserAccelerationShrine") then
			t_insert(combatList, "Lesser Acceleration Shrine")
		end
		if env.modDB:Flag(nil, "LesserBrutalShrine") then
			t_insert(combatList, "Lesser Brutal Shrine")
		end
		if env.modDB:Flag(nil, "LesserImpenetrableShrine") then
			t_insert(combatList, "Lesser Impenetrable Shrine")
		end
		if env.modDB:Flag(nil, "LesserMassiveShrine") then
			t_insert(combatList, "Lesser Massive Shrine")
		end
		if env.modDB:Flag(nil, "LesserReplenishingShrine") then
			t_insert(combatList, "Lesser Replenishing Shrine")
		end
		if env.modDB:Flag(nil, "LesserResistanceShrine") then
			t_insert(combatList, "Lesser Resistance Shrine")
		end
		if env.modDB:Flag(nil, "BloodShrineOfRats") then
			t_insert(combatList, "Blood Shrine of Rats")
		end
		if env.modDB:Flag(nil, "BloodShrineOfLocusts") then
			t_insert(combatList, "Blood Shrine of Locusts")
		end
		if env.modDB:Flag(nil, "BloodShrineOfToads") then
			t_insert(combatList, "Blood Shrine of Toads")
		end
		if env.modDB:Flag(nil, "BloodShrineOfCrows") then
			t_insert(combatList, "Blood Shrine of Crows")
		end
		if env.modDB:Flag(nil, "BloodShrineOfBats") then
			t_insert(combatList, "Blood Shrine of Bats")
		end
		for name in pairs(env.buffs) do
			t_insert(buffList, name)
		end
		if env.modDB:Flag(nil, "Elusive") then
			t_insert(combatList, "Elusive")
		end
		table.sort(buffList)
		env.player.breakdown.SkillBuffs = { modList = { } }
		for _, name in ipairs(buffList) do
			for _, mod in ipairs(env.buffs[name]) do
				local value = env.modDB:EvalMod(mod)
				if value and value ~= 0 then
					t_insert(env.player.breakdown.SkillBuffs.modList, {
						mod = mod,
						value = value,
					})
				end
			end
		end
		env.player.breakdown.SkillDebuffs = { modList = { } }
		for name, modList in pairs(env.debuffs) do
			t_insert(curseList, name)
		end
		table.sort(curseList)
		for index, name in ipairs(curseList) do
			for _, mod in ipairs(env.debuffs[name]) do
				local value = env.enemy.modDB:EvalMod(mod)
				if value and value ~= 0 then
					t_insert(env.player.breakdown.SkillDebuffs.modList, {
						mod = mod,
						value = value,
					})
				end
			end
			local stackCount = env.debuffs[name]:Sum("BASE", nil, "Multiplier:"..name.."Stack")
			if stackCount > 0 then
				curseList[index] = name .. " (" .. stackCount .. " stack" .. (stackCount > 1 and "s" or "") .. ")"
			end
		end
		for _, slot in ipairs(env.curseSlots) do
			t_insert(curseList, slot.name)
			if slot.modList then
				for _, mod in ipairs(slot.modList) do
					local value = env.enemy.modDB:EvalMod(mod)
					if value and value ~= 0 then
						t_insert(env.player.breakdown.SkillDebuffs.modList, {
							mod = mod,
							value = value,
						})
					end
				end
			end
		end
		output.BuffList = table.concat(buffList, ", ")
		output.CombatList = table.concat(combatList, ", ")
		output.CurseList = table.concat(curseList, ", ")
		if env.minion then
			local buffList = { }
			local combatList = { }
			if output.Minion.PowerCharges > 0 then
				t_insert(combatList, s_format("%d Power Charges", output.Minion.PowerCharges))
			end
			if output.Minion.FrenzyCharges > 0 then
				t_insert(combatList, s_format("%d Frenzy Charges", output.Minion.FrenzyCharges))
			end
			if output.Minion.EnduranceCharges > 0 then
				t_insert(combatList, s_format("%d Endurance Charges", output.Minion.EnduranceCharges))
			end
			if env.minion.modDB:Flag(nil, "Fortify") then
				t_insert(combatList, "Fortify")
			end
			if env.minion.modDB:Flag(nil, "Onslaught") then
				t_insert(combatList, "Onslaught")
			end
			if env.minion.modDB:Flag(nil, "UnholyMight") then
				t_insert(combatList, "Unholy Might")
			end
			if env.minion.modDB:Flag(nil, "ChaoticMight") then
				t_insert(combatList, "Chaotic Might")
			end
			if env.minion.modDB:Flag(nil, "Tailwind") then
				t_insert(combatList, "Tailwind")
			end
			if env.minion.modDB:Flag(nil, "DiamondShrine") then
				t_insert(combatList, "Diamond Shrine")
			end
			if env.minion.modDB:Flag(nil, "MassiveShrine") then
				t_insert(combatList, "Massive Shrine")
			end
			for name in pairs(env.minionBuffs) do
				t_insert(buffList, name)
			end
			table.sort(buffList)
			env.minion.breakdown.SkillBuffs = { modList = { } }
			for _, name in ipairs(buffList) do
				for _, mod in ipairs(env.minionBuffs[name]) do
					local value = env.minion.modDB:EvalMod(mod)
					if value and value ~= 0 then
						t_insert(env.minion.breakdown.SkillBuffs.modList, {
							mod = mod,
							value = value,
						})
					end
				end
			end
			env.minion.breakdown.SkillDebuffs = env.player.breakdown.SkillDebuffs
			output.Minion.BuffList = table.concat(buffList, ", ")
			output.Minion.CombatList = table.concat(combatList, ", ")
			output.Minion.CurseList = output.CurseList
		end

		-- infoDump(env)
	end

	return env
end

return calcs
