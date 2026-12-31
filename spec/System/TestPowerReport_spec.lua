local function finishReport(tab)
	for _ = 1, 10000 do
		if not tab.powerBuilder and not tab.powerBuildFlag then return end
		tab:BuildPower()
	end
	error("Power report did not finish")
end

describe("PowerReportListControl", function()
	local PowerReportListControl

	before_each(function()
		LoadModule("Classes/PowerReportListControl")
		PowerReportListControl = common.classes.PowerReportListControl
	end)

	local function relist(originalList, showClusters, allocated)
		local control = {
			originalList = originalList,
			showClusters = showClusters or false,
			allocated = allocated or false,
		}
		PowerReportListControl.ReList(control)
		return control.list
	end

	it("Show Unallocated excludes allocated nodes", function()
		local list = relist({
			{ name = "allocated", power = 10, pathDist = 1, allocated = true },
			{ name = "unallocated", power = 5, pathDist = 1, allocated = false },
		}, false, false)

		assert.are.equal(1, #list)
		assert.are.equal("unallocated", list[1].name)
	end)

	it("Show Allocated includes allocated nodes", function()
		local list = relist({
			{ name = "allocated", power = -10, pathDist = 1, allocated = true },
			{ name = "unallocated", power = 5, pathDist = 1, allocated = false },
		}, false, true)

		assert.are.equal(1, #list)
		assert.are.equal("allocated", list[1].name)
	end)
end)

local function findPowerStat(stat)
	for _, powerStat in ipairs(data.powerStatList) do
		if powerStat.stat == stat then
			return powerStat
		end
	end
end

describe("Power report calculation requirements", function()
	before_each(function()
		newBuild()
	end)

	it("marks only the metrics that require eHP or Full DPS", function()
		local expectedEHPStats = {
			TotalEHP = true,
			SecondMinimalMaximumHitTaken = true,
			PhysicalTakenHit = true,
			LightningTakenHit = true,
			ColdTakenHit = true,
			FireTakenHit = true,
			ChaosTakenHit = true,
		}
		local eHPStatCount = 0
		local fullDPSStatCount = 0
		for _, powerStat in ipairs(data.powerStatList) do
			if powerStat.requiresEHP then
				eHPStatCount = eHPStatCount + 1
				assert.is_true(expectedEHPStats[powerStat.stat:gsub("^Minion", "")])
			end
			if powerStat.requiresFullDPS then
				fullDPSStatCount = fullDPSStatCount + 1
				assert.are.equal("FullDPS", powerStat.stat)
			end
		end

		assert.are.equal(14, eHPStatCount)
		assert.are.equal(1, fullDPSStatCount)
		assert.is_true(findPowerStat("MinionTotalEHP").requiresEHP)
		assert.is_nil(findPowerStat("MeleeAvoidChance").requiresEHP)
		assert.is_nil(findPowerStat("SpellAvoidChance").requiresEHP)
		assert.is_nil(findPowerStat("ProjectileAvoidChance").requiresEHP)
	end)
end)

describe("Power report calculator options", function()
	local calcs
	local originalCalcFullDPS
	local originalPerform

	before_each(function()
		newBuild()
		calcs = build.calcsTab.calcs
		originalCalcFullDPS = calcs.calcFullDPS
		originalPerform = calcs.perform
	end)

	after_each(function()
		calcs.calcFullDPS = originalCalcFullDPS
		calcs.perform = originalPerform
	end)

	local function makeCalculator()
		local state = {
			fullDPSCalls = 0,
			performSkipEHP = { },
			performStopAfterPlayerStat = { },
		}
		calcs.calcFullDPS = function()
			state.fullDPSCalls = state.fullDPSCalls + 1
			return { skills = { { } }, combinedDPS = 1, TotalDotDPS = 0 }
		end
		calcs.perform = function(env, skipEHP, stopAfterPlayerStat)
			table.insert(state.performSkipEHP, skipEHP == nil and "nil" or skipEHP)
			table.insert(state.performStopAfterPlayerStat, stopAfterPlayerStat or "nil")
			return originalPerform(env, skipEHP, stopAfterPlayerStat)
		end

		local calcFunc = calcs.getMiscCalculator(build)
		state.fullDPSCalls = 0
		state.performSkipEHP = { }
		state.performStopAfterPlayerStat = { }
		return calcFunc, state
	end

	it("honors explicit stage skips for each report type", function()
		build.viewMode = "TREE"
		local calcFunc, state = makeCalculator()

		calcFunc({ }, nil, { skipEHP = true, skipFullDPS = true })
		assert.are.same({ true }, state.performSkipEHP)
		assert.are.same({ "nil" }, state.performStopAfterPlayerStat)
		assert.are.equal(0, state.fullDPSCalls)

		state.performSkipEHP = { }
		state.performStopAfterPlayerStat = { }
		calcFunc({ }, true, { skipEHP = true, skipFullDPS = false })
		assert.are.same({ true }, state.performSkipEHP)
		assert.are.same({ "nil" }, state.performStopAfterPlayerStat)
		assert.are.equal(1, state.fullDPSCalls)

		state.performSkipEHP = { }
		state.performStopAfterPlayerStat = { }
		calcFunc({ }, false, { skipEHP = false, skipFullDPS = true })
		assert.are.same({ false }, state.performSkipEHP)
		assert.are.same({ "nil" }, state.performStopAfterPlayerStat)
		assert.are.equal(1, state.fullDPSCalls)
	end)

	it("preserves legacy Tree calculations when options are omitted", function()
		build.viewMode = "TREE"
		local calcFunc, state = makeCalculator()

		calcFunc({ }, false)
		assert.are.same({ "nil" }, state.performSkipEHP)
		assert.are.same({ "nil" }, state.performStopAfterPlayerStat)
		assert.are.equal(1, state.fullDPSCalls)
	end)

	it("preserves representative report values", function()
		build.viewMode = "TREE"
		local calcFunc, calcBase = calcs.getMiscCalculator(build)
		local testNode
		for nodeId, node in pairs(build.spec.nodes) do
			if not node.alloc and node.type ~= "Mastery" and node.modKey ~= "" and not build.calcsTab.mainEnv.grantedPassives[nodeId] then
				testNode = node
				break
			end
		end
		assert(testNode)
		local override = { addNodes = { [testNode] = true } }

		for _, stat in ipairs({ "Life", "TotalDPS", "FullDPS", "TotalEHP" }) do
			local powerStat = findPowerStat(stat)
			local useFullDPS = powerStat.requiresFullDPS or false
			local legacyOutput = calcFunc(override, useFullDPS)
			local optimizedOutput = calcFunc(override, useFullDPS, {
				skipEHP = not powerStat.requiresEHP,
				skipFullDPS = not useFullDPS,
				stopAfterPlayerStat = (stat == "Life" or stat == "TotalEHP") and stat or nil,
			})
			assert.are.near(
				data.powerStatList.GetFromOutput(legacyOutput, powerStat),
				data.powerStatList.GetFromOutput(optimizedOutput, powerStat),
				10 ^ -9
			)
		end

		local legacyOutput = calcFunc(override, false)
		local optimizedOutput = calcFunc(override, false, { skipEHP = true, skipFullDPS = true })
		local legacyOffence, legacyDefence = build.calcsTab:CalculateCombinedOffDefStat(legacyOutput, calcBase)
		local optimizedOffence, optimizedDefence = build.calcsTab:CalculateCombinedOffDefStat(optimizedOutput, calcBase)
		assert.are.near(legacyOffence, optimizedOffence, 10 ^ -9)
		assert.are.near(legacyDefence, optimizedDefence, 10 ^ -9)
	end)

	it("keeps the late pool calculation for overcapped resistance and aura inputs", function()
		build.skillsTab:PasteSocketGroup("Purity of Lightning 20/0  1")
		local mods = build.configTab.modList
		mods:NewMod("LightningResist", "BASE", 200, "Test")
		mods:NewMod("ManaIncreasedByOvercappedLightningRes", "FLAG", true, "Test")
		mods:NewMod("Mana", "INC", 2, "Test", { type = "PerStat", stat = "LightningResistOverCap" })
		mods:NewMod("Life", "BASE", 1, "Test", { type = "PerStat", stat = "Mana", div = 10 })
		build.calcsTab:BuildOutput()
		local calc = build.calcsTab:GetMiscCalculator()
		local complete = calc({ }, false, { skipFullDPS = true })
		local life = calc({ }, false, { skipEHP = true, skipFullDPS = true, stopAfterPlayerStat = "Life" })
		assert.are.equal(complete.Mana, life.Mana)
		assert.are.equal(complete.Life, life.Life)
	end)

	it("stops only the top-level player-Life candidate before cache publication", function()
		local originalCacheData = cacheData
		local cacheCalls = 0
		cacheData = function(...)
			cacheCalls = cacheCalls + 1
			return originalCacheData(...)
		end
		local ok, err = pcall(function()
			local calcFunc = calcs.getMiscCalculator(build)
			cacheCalls = 0
			local shortened = calcFunc({ }, false, {
				skipEHP = true,
				skipFullDPS = true,
				stopAfterPlayerStat = "Life",
			})
			assert.are.equal(0, cacheCalls)
			cacheCalls = 0
			local full = calcFunc({ }, false, { skipEHP = true, skipFullDPS = true })
			assert.are.equal(full.Life, shortened.Life, string.format("shortened=%s full=%s", tostring(shortened.Life), tostring(full.Life)))
		end)
		cacheData = originalCacheData
		assert.is_true(ok, tostring(err))
	end)
end)

describe("PowerBuilder calculation options", function()
	before_each(function()
		newBuild()
	end)

	it("uses one selected-metric option set for all candidate calculations", function()
		local output = {
			Life = 101,
			TotalEHP = 101,
			FullDPS = 101,
			CombinedDPS = 101,
			LifeUnreserved = 101,
			Armour = 101,
			EnergyShield = 101,
			Evasion = 101,
			LifeRegenRecovery = 101,
			EnergyShieldRegenRecovery = 101,
			Minion = { TotalEHP = 101, CombinedDPS = 101 },
		}
		local baseOutput = output

		local function runPowerBuilder(powerStat, expectedOptions)
			local callCount = 0
			build.calcsTab.powerStat = powerStat
			build.calcsTab.powerMax = nil
			build.calcsTab.nodePowerMaxDepth = 1
			-- One calculation can supply the next metric as well.
			build.calcsTab.powerMetricCache = nil
			build.calcsTab.miscCalculator = { function(override, useFullDPS, options)
				callCount = callCount + 1
				assert.are.same(expectedOptions, options)
				assert.are.equal(not expectedOptions.skipFullDPS, useFullDPS)
				return output
			end, baseOutput }

			build.calcsTab:PowerBuilder(true)
			assert.is_true(callCount > 0)
		end

		runPowerBuilder(findPowerStat("Life"), { skipEHP = true, skipFullDPS = true, stopAfterPlayerStat = "Life" })
		runPowerBuilder(findPowerStat("Mana"), { skipEHP = true, skipFullDPS = true, stopAfterPlayerStat = "Life" })
		runPowerBuilder(findPowerStat("Armour"), { skipEHP = true, skipFullDPS = true, stopAfterPlayerStat = "Defence" })
		runPowerBuilder(findPowerStat("FireTakenHit"), { skipEHP = false, skipFullDPS = true, stopAfterPlayerStat = "TotalEHP" })
		runPowerBuilder(findPowerStat("FullDPS"), { skipEHP = true, skipFullDPS = false })
		runPowerBuilder(findPowerStat("TotalEHP"), { skipEHP = false, skipFullDPS = true, stopAfterPlayerStat = "TotalEHP" })
		runPowerBuilder(findPowerStat("MinionTotalEHP"), { skipEHP = false, skipFullDPS = true })
		runPowerBuilder(findPowerStat("MeleeAvoidChance"), { skipEHP = true, skipFullDPS = true })
		runPowerBuilder(data.powerStatList[1], { skipEHP = true, skipFullDPS = true })
	end)
end)

describe("Power report scalar precalculation", function()
	local function findStat(stat)
		return findPowerStat(stat)
	end

	local function snapshotPower(tab)
		local snapshot = { nodes = { }, clusters = { }, maximum = copyTable(tab.powerMax) }
		for id, node in pairs(build.spec.nodes) do
			snapshot.nodes[id] = copyTable(node.power)
		end
		for id, node in pairs(build.spec.tree.clusterNodeMap) do
			snapshot.clusters[id] = tab.clusterPower[node]
		end
		return snapshot
	end

	local function countCalculations(tab)
		local original = tab.miscCalculator[1]
		local calls = 0
		tab.miscCalculator[1] = function(...)
			calls = calls + 1
			return original(...)
		end
		return function()
			tab.miscCalculator[1] = original
			return calls
		end
	end

	before_each(function()
		newBuild()
		runCallback("OnFrame")
		build.calcsTab.nodePowerMaxDepth = 1
	end)

	it("reuses combined damage for an independent skill without selected Full DPS groups", function()
		build.skillsTab:PasteSocketGroup("Fireball 20/0  1")
		build.buildFlag = true
		runCallback("OnFrame")
		local tab = build.calcsTab
		local _, base = tab:GetMiscCalculator()
		assert.is_nil(base.FullDPS)
		tab.powerStat = findStat("FullDPS")
		tab.powerBuilderGeneration = 1
		tab:PowerBuilder(nil, 1)
		local prior = snapshotPower(tab)
		assert.is_not_nil(next(tab.fullDPSPowerCache.singles))
		local finish = countCalculations(tab)
		tab:PowerBuilder(nil, 1)
		-- Reusing the skipped scores also avoids another baseline observation.
		assert.are.equal(0, finish())
		assert.same(prior, snapshotPower(tab))
		tab:BuildOutput()
		assert.is_nil(tab.fullDPSPowerCache)
	end)

	it("keeps global effects and the selected minion skill intact in private damage calculations", function()
		build.skillsTab:PasteSocketGroup("Fireball 20/0  1")
		build.skillsTab:PasteSocketGroup("Summon Lightning Golem 20/0  1")
		build.mainSocketGroup = 1
		build.buildFlag = true
		runCallback("OnFrame")
		local tab = build.calcsTab
		local calcs = tab.calcs
		local ordinary = tab:GetMiscCalculator()
		local expected = ordinary({ }, true).CombinedDPS
		local setup = { skipBaseSnapshot = true, reuseBase = true }
		local probe = calcs.initEnv(build, "CALCULATOR", { }, setup)
		calcs.perform(probe, true, "FullDPS")
		assert.are.equal(expected, probe.player.output.CombinedDPS)
		local summon = probe.player.activeSkillList[2]
		local complete = tab.mainEnv.player.activeSkillList[2].minion
		local effects, pruned = 0, 0
		for i, skill in ipairs(summon.minion.activeSkillList) do
			local original = complete.activeSkillList[i]
			assert.are.equal(original.activeEffect.grantedEffect, skill.activeEffect.grantedEffect)
			assert.are.equal(#original.buffList, #skill.buffList)
			if skill.buffList[1] then
				assert.is_not_nil(skill.skillModList)
				effects = effects + 1
			elseif not skill.skillModList then
				pruned = pruned + 1
			end
			assert.is_not_nil(original.skillModList)
		end
		assert.is_true(effects > 0 and pruned > 0)
		assert.are.equal(complete.mainSkill.activeEffect.grantedEffect.name, summon.skillPartName)

		local selected = calcs.initEnv(build, "CALCULATOR", { }, setup)
		selected.player.mainSkill = selected.player.activeSkillList[2]
		calcs.perform(selected, true, "FullDPS")
		assert.is_not_nil(selected.minion.mainSkill.skillModList)
		assert.is_true(selected.minion.output.CombinedDPS > 0)
	end)

	it("reuses complete Hit DPS scalars for Life with exact output parity", function()
		local tab = build.calcsTab
		tab.powerStat = findStat("TotalDPS")
		local finishCount = countCalculations(tab)
		tab:PowerBuilder(true)
		local hitCalls = finishCount()
		local hitPower = snapshotPower(tab)
		assert.is_true(hitCalls > 0)

		tab.powerStat = findStat("Life")
		local finishLifeCount = countCalculations(tab)
		tab:PowerBuilder(true)
		local lifeCalls = finishLifeCount()
		local cachedLife = snapshotPower(tab)
		assert.are.equal(0, lifeCalls)

		tab.powerStat = findStat("TotalDPS")
		local finishHitAgainCount = countCalculations(tab)
		tab:PowerBuilder(true)
		assert.are.equal(0, finishHitAgainCount())
		assert.same(hitPower, snapshotPower(tab))

		-- The revision boundary must discard the scalar table and reproduce the
		-- same Life report through the ordinary calculator.
		tab:BuildOutput()
		tab.powerStat = findStat("Life")
		local finishFreshCount = countCalculations(tab)
		tab:PowerBuilder(true)
		local freshLifeCalls = finishFreshCount()
		assert.is_true(freshLifeCalls > 0)
		assert.same(cachedLife, snapshotPower(tab))
		assert.is_not.same(hitPower, cachedLife)
	end)

	it("supplies the other metrics that a calculation has finished", function()
		local tab = build.calcsTab
		local offenceDefence = data.powerStatList[1]
		local function report(powerStat, disableRelevance)
			tab.powerStat = powerStat
			local finishCount = countCalculations(tab)
			tab:PowerBuilder(disableRelevance)
			return snapshotPower(tab), finishCount()
		end
		for _, case in ipairs({
			{ offenceDefence, { "TotalDPS", "LifeLeechRate", "Life", "Armour" }, "TotalEHP" },
			{ findStat("TotalDPS"), { "CombinedDPS", "CritChance", "Evasion" }, "TotalEHP" },
			{ findStat("TotalEHP"), { "Life", "Armour", "FireTakenHit" }, "TotalDPS" },
			{ findStat("Armour"), { "Life", "Evasion" }, "Speed" },
			{ findStat("Life"), { "Mana", "Str" }, "Armour" },
		}) do
			-- With every candidate calculated, and with the irrelevant ones skipped.
			for _, disableRelevance in ipairs({ true, false }) do
				tab:BuildOutput()
				local first = report(case[1], disableRelevance)
				local reused = { }
				for _, name in ipairs(case[2]) do
					local calculations
					reused[name], calculations = report(findStat(name), disableRelevance)
					if disableRelevance and case[1] ~= offenceDefence then
						assert.are.equal(0, calculations, name)
					end
				end
				local again, repeated = report(case[1], disableRelevance)
				assert.are.equal(0, repeated)
				assert.same(first, again)
				for _, name in ipairs(case[2]) do
					tab.powerMetricCache = nil
					assert.same(report(findStat(name), disableRelevance), reused[name], name)
				end
			end
			tab:BuildOutput()
			report(case[1], true)
			local _, calculations = report(findStat(case[3]), true)
			assert.is_true(calculations > 0)
		end
	end)

	it("reuses the completed shallow depth when a report expands", function()
		local tab = build.calcsTab
		tab.powerStat = findStat("TotalDPS")
		local finishFirstCount = countCalculations(tab)
		tab:PowerBuilder(true)
		local firstCalls = finishFirstCount()
		assert.is_true(firstCalls > 0)

		tab.nodePowerMaxDepth = 2
		local finishExpandedCount = countCalculations(tab)
		tab:PowerBuilder(true)
		local expandedCalls = finishExpandedCount()
		assert.is_true(expandedCalls > 0)
		assert.is_true(expandedCalls < firstCalls)
	end)

	it("replaces the scores on a metric-only switch without marking the normal build dirty", function()
		local tab = build.calcsTab
		build.buildFlag = false
		build.treeTab:SetPowerCalc(findStat("TotalDPS"))
		finishReport(tab)
		local hitPower = snapshotPower(tab)
		build.treeTab:SetPowerCalc(findStat("Life"))
		assert.is_false(build.buildFlag)
		assert.is_true(tab.powerBuildFlag)
		finishReport(tab)
		local lifePower = snapshotPower(tab)
		assert.is_not.same(hitPower.nodes, lifePower.nodes)

		tab.powerMetricCache = nil
		tab.powerMax = nil
		tab.powerBuildFlag = true
		finishReport(tab)
		assert.same(snapshotPower(tab), lifePower)
	end)
end)

describe("On-demand Full DPS power reports", function()
	it("searches the whole tree by default and calculates Per Point only when requested", function()
		newBuild()
		build.skillsTab:PasteSocketGroup("Fireball 20/0  1")
		build.skillsTab.socketGroupList[1].includeInFullDPS = true
		build.spec:AllocNode(assert(build.spec.nodes[3469]))
		build.buildFlag = true
		runCallback("OnFrame")
		local tab, tree = build.calcsTab, build.treeTab
		local list = tree.controls.powerReportList
		local depth = tree.controls.nodePowerMaxDepthSelect
		assert.is_nil(tab.nodePowerMaxDepth)
		assert.equals("All", depth:GetSelValue())
		depth:SelByValue(3)
		depth.selFunc(depth.selIndex, depth:GetSelValue())
		assert.equals(3, tab.nodePowerMaxDepth)

		local stat = findPowerStat("FullDPS")
		tree:SetPowerCalc(stat)
		finishReport(tab)
		assert.is_false(tab.powerPathScoresReady)
		assert.same({ }, list.originalList)
		local maximum = tab.powerMax.singleStat
		build.viewMode = "TREE"
		runCallback("OnFrame")
		tree.controls.powerReport:Click()
		assert.is_true(list.shown)
		finishReport(tab)
		assert.are.equal(maximum, tab.powerMax.singleStat)
		assert.is_false(list.pathScoresReady)
		assert.is_true(#list.list > 0)
		assert.equals("--", list:GetRowValue(5, 1, list.list[1]))
		local nearby = list.originalList
		local cache = tab.fullDPSPowerCache
		assert.is_not_nil(next(cache.singles))
		assert.is_nil(next(cache.paths))

		tree:SetPowerReportDepth(5)
		assert.equals(nearby, list.originalList)
		finishReport(tab)
		assert.equals(cache, tab.fullDPSPowerCache)
		assert.is_false(list.pathScoresReady)

		list:ReSort(5)
		assert.is_true(tab.fullDPSPathsRequested)
		finishReport(tab)
		assert.is_true(list.pathScoresReady)
		assert.is_not_nil(next(cache.paths))
		for _, row in ipairs(list.originalList) do
			assert.is_true(row.allocated or row.power > 0)
		end
		local scores = copyTable(list.list)

		-- Each filter must expose the same rows as a fresh complete calculation.
		local filter = list.controls.filterSelect
		filter.selFunc(3)
		finishReport(tab)
		assert.is_true(list.pathScoresReady)
		local allocated = copyTable(list.list)
		assert.is_true(#allocated > 0)
		filter.selFunc(2)
		finishReport(tab)
		local clusters = copyTable(list.list)
		assert.is_true(#clusters > #scores)

		-- Compare builds share tree templates, but never their scores.
		local other = new("CompareEntry"):CompareEntry(build:SaveDB("code"), "Other")
		other.calcsTab.powerStat = findPowerStat("Life")
		other.calcsTab.nodePowerMaxDepth = 1
		other.calcsTab:PowerBuilder()
		filter.selFunc(1)
		finishReport(tab)
		filter.selFunc(2)
		finishReport(tab)
		assert.same(clusters, list.list)

		tab.fullDPSPowerCache = nil
		tab.powerMax = nil
		tab:PowerBuilder()
		local exact, formatPower = tree:BuildPowerReportList(stat)
		list:SetReport(stat, exact, formatPower)
		local function sortRows(a, b)
			return a.id < b.id or a.id == b.id and a.name < b.name
		end
		for index, expected in ipairs({ scores, clusters, allocated }) do
			list.showClusters, list.allocated = index == 2, index == 3
			list:ReList()
			table.sort(expected, sortRows)
			table.sort(list.list, sortRows)
			assert.same(expected, list.list)
		end

		tab:BuildOutput()
		assert.same({ }, list.list)
		assert.is_nil(tab.fullDPSPowerCache)
	end)
end)

describe("Power report cluster calculations", function()
	local calcsTab, originalCalculator, originalTime, originalProgress, originalComplete
	local clusterNodes, clusterCalls, hitDPS

	before_each(function()
		newBuild()
		runCallback("OnFrame")
		calcsTab = build.calcsTab
		calcsTab.nodePowerMaxDepth = 1
		originalCalculator = calcsTab.miscCalculator[1]
		originalTime = GetTime
		originalProgress = build.powerBuilderProgressCallback
		originalComplete = build.powerBuilderCallback
		clusterNodes = { }
		clusterCalls = 0
		for _, node in pairs(build.spec.tree.clusterNodeMap) do
			clusterNodes[node] = true
		end
		for _, stat in ipairs(data.powerStatList) do
			if stat.stat == "TotalDPS" then
				hitDPS = stat
				break
			end
		end
		calcsTab.miscCalculator[1] = function(mod, ...)
			for node in pairs(mod.addNodes or { }) do
				if clusterNodes[node] then
					clusterCalls = clusterCalls + 1
					break
				end
			end
			return originalCalculator(mod, ...)
		end
	end)

	after_each(function()
		calcsTab.miscCalculator[1] = originalCalculator
		_G.GetTime = originalTime
		build.powerBuilderProgressCallback = originalProgress
		build.powerBuilderCallback = originalComplete
		calcsTab.powerBuilder = nil
		calcsTab.powerBuildFlag = false
		build.treeTab.viewer.showHeatMap = false
	end)

	it("skips cluster calculations for Offence/Defence", function()
		calcsTab.powerStat = data.powerStatList[1]
		calcsTab:PowerBuilder()
		assert.are.equal(0, clusterCalls)
		assert.is_not_nil(next(clusterNodes))
		assert.same({ }, calcsTab.clusterPower)
	end)

	it("clears Hit DPS cluster values in Offence/Defence and restores them on returning", function()
		calcsTab.powerStat = hitDPS
		calcsTab:PowerBuilder()
		assert.is_true(clusterCalls > 0)
		local initialPowers = { }
		for node in pairs(clusterNodes) do
			initialPowers[node] = calcsTab.clusterPower[node]
			if not node.alloc and node.modKey ~= "" and not calcsTab.mainEnv.grantedPassives[node.id] then
				assert.is_number(calcsTab.clusterPower[node])
			end
		end

		clusterCalls = 0
		calcsTab.powerStat = data.powerStatList[1]
		calcsTab:PowerBuilder()
		assert.are.equal(0, clusterCalls)
		assert.same({ }, calcsTab.clusterPower)

		calcsTab.powerStat = hitDPS
		calcsTab:PowerBuilder()
		assert.are.equal(0, clusterCalls)
		for node in pairs(clusterNodes) do
			assert.equals(initialPowers[node], calcsTab.clusterPower[node])
		end
	end)

	it("reports progress and completes only the replacement after a metric switch", function()
		local clock = 0
		_G.GetTime = function()
			clock = clock + 101
			return clock
		end
		-- Exercise real traversal and coroutine scheduling without repeating the stat calculations.
		calcsTab.miscCalculator[1] = function()
			return calcsTab.miscCalculator[2]
		end
		local progress = { }
		local completions = 0
		build.powerBuilderProgressCallback = function(percent)
			assert.is_true(percent >= 0 and percent <= 100)
			assert.is_true(percent >= (progress[#progress] or 0))
			table.insert(progress, percent)
		end
		build.powerBuilderCallback = function()
			completions = completions + 1
			originalComplete()
		end

		build.treeTab:SetPowerCalc(hitDPS)
		calcsTab:BuildPower()
		local abandonedBuilder = calcsTab.powerBuilder
		calcsTab:BuildPower()
		assert.is_true(#progress > 0)
		assert.are.equal(0, completions)
		build.treeTab:SetPowerCalc(data.powerStatList[1])
		assert.same({ }, build.treeTab.controls.powerReportList.originalList)
		progress = { }
		calcsTab:BuildPower()
		assert.is_not.equal(abandonedBuilder, calcsTab.powerBuilder)
		for _ = 1, 10000 do
			if not calcsTab.powerBuilder then
				break
			end
			calcsTab:BuildPower()
		end
		assert.is_nil(calcsTab.powerBuilder)
		assert.is_true(#progress > 0)
		assert.are.equal(1, completions)
		assert.same({ }, build.treeTab.controls.powerReportList.originalList)
		assert.are.equal("suspended", coroutine.status(abandonedBuilder))
		calcsTab:BuildPower()
		assert.are.equal(1, completions)
	end)

	it("clears out-of-range scores when the depth decreases during a calculation", function()
		local clock = 0
		_G.GetTime = function() clock = clock + 101; return clock end
		calcsTab.miscCalculator[1] = function() return calcsTab.miscCalculator[2] end
		local function hasDistantScore()
			for _, node in pairs(build.spec.nodes) do
				if node.power.singleStat and node.power.distance and node.power.distance > 1 then
					return true
				end
			end
			return false
		end
		build.treeTab:SetPowerReportDepth(10)
		build.treeTab:SetPowerCalc(hitDPS)
		for _ = 1, 10000 do
			calcsTab:BuildPower()
			if hasDistantScore() then break end
		end
		assert.is_not_nil(calcsTab.powerBuilder)
		assert.is_true(hasDistantScore())
		build.treeTab:SetPowerReportDepth(1)
		finishReport(calcsTab)
		assert.is_false(hasDistantScore())
	end)

end)

describe("Power report candidate context", function()
	before_each(function()
		newBuild()
	end)

	it("distinguishes identical allocated modifiers inside and outside a jewel radius", function()
		build.characterLevel = 100
		build.characterLevelAutoMode = false
		local spec = build.spec
		for _, id in ipairs({ 60735, 3469, 12412 }) do
			spec:AllocNode(assert(spec.nodes[id]))
		end
		local jewel = new("Item"):Item([[Rarity: UNIQUE
The Light of Meaning
Prismatic Jewel
Radius: Large
Implicits: 0
Passive Skills in Radius also grant +5 to maximum Life
]])
		build.itemsTab:AddItem(jewel, true)
		spec.jewels[60735] = jewel.id
		build.itemsTab.sockets[60735].selItemId = jewel.id
		build.modFlag = true
		build.buildFlag = true
		runCallback("OnFrame")

		local outside, inside = spec.nodes[3469], spec.nodes[12412]
		assert(outside.alloc and inside.alloc, "Both Dexterity nodes must be allocated")
		assert(outside.modKey == inside.modKey, "The nodes must have identical modifiers")
		local tab = build.calcsTab
		tab.powerStat = findPowerStat("Life")
		tab.nodePowerMaxDepth = 0
		tab:PowerBuilder()

		local calc, base = tab:GetMiscCalculator()
		for _, node in ipairs({ outside, inside }) do
			local output = calc({ removeNodes = { [node] = true } }, false)
			local expected = tab:CalculatePowerStat(tab.powerStat, output, base)
			assert(math.abs(expected - node.power.singleStat) < 10 ^ -9, "Removal must use this node's jewel context")
		end
		assert(outside.power.singleStat == 0, "Dexterity outside the radius must not grant Life")
		assert(inside.power.singleStat < 0, "Removing Dexterity inside the radius must lose Life")

		-- Rebuilding after removing the jewel must discard the previous radius context.
		spec.jewels[60735] = nil
		build.itemsTab.sockets[60735].selItemId = 0
		build.buildFlag = true
		runCallback("OnFrame")
		tab:PowerBuilder()
		assert.are.equal(0, outside.power.singleStat)
		assert.are.equal(0, inside.power.singleStat)
	end)

	it("does not reuse a mastery bonus for an identical cluster notable", function()
		build.skillsTab:PasteSocketGroup("Fireball 20/0  1")
		build.configTab.input.customMods = "2% more Damage for each different type of Mastery you have Allocated"
		build.configTab:BuildModList()
		runCallback("OnFrame")

		local mastery = assert(build.spec.nodes[60210])
		assert(mastery.name == "Poison Mastery" and mastery.allMasteryOptions)
		-- Limit traversal while retaining the real mastery effects and calculator.
		mastery.pathDist = 0
		local tab = build.calcsTab
		tab.powerStat = findPowerStat("TotalDPS")
		tab.nodePowerMaxDepth = 0
		tab:PowerBuilder()

		local cluster = assert(build.spec.tree.clusterNodeMap["Low Tolerance"])
		local effect = assert(build.spec.tree.masteryEffects[34563])
		local effectNode = { id = mastery.id, type = mastery.type, name = mastery.name, sd = effect.sd }
		build.spec.tree:ProcessStats(effectNode)
		assert(effectNode.modKey == cluster.modKey, "The mastery and notable must have identical modifiers")
		assert(tab.clusterPower[cluster] == 0, "Low Tolerance must not grant a mastery damage bonus")
		assert(mastery.power.masteryEffects[effect.id].singleStat > 0, "Allocating a new mastery type must grant the damage bonus")

		-- Effects of one mastery share the nodes leading to it, not the score of the whole path.
		local lifeMastery = assert(build.spec.nodes[12382])
		assert(lifeMastery.name == "Life Mastery" and lifeMastery.pathDist == 5)
		tab.powerStat = findPowerStat("Life")
		tab.nodePowerMaxDepth = 5
		tab:PowerBuilder()
		local calculate, base = tab:GetMiscCalculator()
		for _, effectId in ipairs({ 47642, 34242 }) do
			local option = { id = lifeMastery.id, type = "Mastery", name = lifeMastery.name, sd = build.spec.tree.masteryEffects[effectId].sd }
			build.spec.tree:ProcessStats(option)
			local addNodes = { [option] = true }
			for _, node in ipairs(lifeMastery.path) do
				if node ~= lifeMastery then addNodes[node] = true end
			end
			local expected = calculate({ addNodes = addNodes }).Life - base.Life
			assert.is_true(expected > 0)
			assert.are.equal(expected, lifeMastery.power.masteryEffects[effectId].pathPower)
		end
	end)

	it("includes passive effect added after modifier parsing", function()
		local candidates = { }
		for _, node in pairs(build.spec.nodes) do
			if not node.alloc and node.type == "Normal" and #node.modList == 1 and node.modList[1].name == "Dex" and node.modList[1].value == 10 then
				table.insert(candidates, node)
			end
		end
		table.sort(candidates, function(a, b) return a.id < b.id end)
		local plain, scaled = candidates[1], candidates[2]
		assert(plain and scaled and plain.modKey == scaled.modKey)
		-- Cluster small-passive effect is appended after ProcessStats creates modKey.
		local modList = new("ModList"):ModList()
		modList:AddList(scaled.modList)
		scaled.modList = modList
		scaled.modList:NewMod("PassiveSkillEffect", "INC", 100)
		for _, node in ipairs({ plain, scaled }) do
			node.pathDist = 0
		end
		local tab = build.calcsTab
		tab.powerStat = findPowerStat("Dex")
		tab.nodePowerMaxDepth = 0
		tab:PowerBuilder()
		assert.are.equal(10, plain.power.singleStat)
		assert.are.equal(20, scaled.power.singleStat)
	end)
end)


describe("Power report relevance", function()
	before_each(function()
		newBuild()
		runCallback("OnFrame")
	end)

	-- Collects the name of every modifier that the observer sees.
	local function recordQueries(observer)
		local queries, query = { }, observer.Query
		observer.Query = function(self, store, cfg, modType, flags, keywordFlags, source, ...)
			for i = 1, self.active and select("#", ...) or 0 do
				queries[select(i, ...) or ""] = true
			end
			return query(self, store, cfg, modType, flags, keywordFlags, source, ...)
		end
		return queries
	end

	it("records absent public queries and seals inherited observers", function()
		local calcs = build.calcsTab.calcs
		local observation = calcs.newQueryObserver()
		local queries = recordQueries(observation)
		local parent = new("ModDB"):ModDB(nil, observation)
		local child = new("ModList"):ModList(parent)
		child:Sum("BASE", nil, "Absent", nil)
		child:More(nil, "MoreAbsent")
		child:Flag(nil, "FlagAbsent")
		child:Override(nil, "OverrideAbsent")
		child:List(nil, "ListAbsent")
		child:Tabulate(nil, nil, "WildcardAbsent")
		parent:HasMod("INC", nil, "HasAbsent")
		for _, name in ipairs({ "Absent", "MoreAbsent", "FlagAbsent", "OverrideAbsent", "ListAbsent", "WildcardAbsent", "HasAbsent" }) do
			assert.is_true(queries[name])
		end
		observation:Seal()
		child:Sum("BASE", nil, "AfterSeal")
		assert.is_nil(queries.AfterSeal)
	end)

	local function assertReportParity()
		local tab = build.calcsTab
		tab.powerStat = findPowerStat("TotalDPS")
		tab.nodePowerMaxDepth = 1
		local function snapshot()
			local result = { nodes = { }, clusters = { }, maximum = copyTable(tab.powerMax) }
			for id, node in pairs(build.spec.nodes) do result.nodes[id] = copyTable(node.power) end
			for id, node in pairs(build.spec.tree.clusterNodeMap) do result.clusters[id] = tab.clusterPower[node] end
			return result
		end
		tab:PowerBuilder(true)
		local expected = snapshot()
		tab:PowerBuilder()
		local actual = snapshot()
		for group, values in pairs(expected) do
			for key, value in pairs(values) do
				assert.same(value, actual[group][key], group .. ":" .. tostring(key))
			end
		end
	end


	local function auditedRecording()
		local calcs = build.calcsTab.calcs
		local calc = calcs.getMiscCalculator(build)
		local observation = calcs.newQueryObserver()
		local queries = recordQueries(observation)
		local originals, missing = { }, { }
		local observed = 0
		for _, className in ipairs({ "ModDB", "ModList" }) do
			local store = common.classes[className]
			originals[store] = { }
			for _, method in ipairs({ "Sum", "More", "Flag", "Override", "List", "Tabulate", "HasMod" }) do
				local original = store[method]
				originals[store][method] = original
				store[method] = function(self, ...)
					if self.queryObserver ~= observation then
						missing[debug.traceback(method, 2)] = true
					else
						observed = observed + 1
					end
					return original(self, ...)
				end
			end
		end
		local ok, err = pcall(calc, { }, true, { skipEHP = false, skipFullDPS = false, queryObserver = observation })
		for store, methods in pairs(originals) do
			for method, original in pairs(methods) do store[method] = original end
		end
		assert(ok, tostring(err))
		local failures = { }
		for trace in pairs(missing) do table.insert(failures, trace) end
		assert.are.equal(0, #failures, table.concat(failures, "\n"))
		assert.is_true(observed > 0)
		assert.is_true(observation.recorded)
		assert.is_true(queries.Dex)
		observation:Seal()
		local recorded = copyTable(queries)
		calc({ }, false, { skipEHP = false, skipFullDPS = false })
		assert.same(recorded, queries)
		return queries
	end

	it("audits every queried store during a recording and isolates the next execution", function()
		auditedRecording()
	end)

	it("observes nested minion and Full DPS calculations", function()
		build.skillsTab:PasteSocketGroup("Summon Raging Spirit 20/0  1\nMinion Damage 20/0  1")
		for _, group in ipairs(build.skillsTab.socketGroupList) do group.includeInFullDPS = true end
		build.buildFlag = true
		runCallback("OnFrame")
		assert.is_not_nil(build.calcsTab.mainOutput.Minion)
		assert.is_true(auditedRecording().Damage)
		assertReportParity()
	end)

	it("observes Manaforged costs within the current calculation", function()
		build.itemsTab:CreateDisplayItemFromRaw("Rarity: RARE\nTest Bow\nThicket Bow\nImplicits: 0")
		build.itemsTab:AddDisplayItem()
		build.skillsTab:PasteSocketGroup("Frenzy 20/0  1\nManaforged Arrows 20/0  1")
		build.skillsTab:PasteSocketGroup("Rain of Arrows 20/0  1")
		runCallback("OnFrame")
		assert.is_not_nil(build.calcsTab.mainOutput.SkillTriggerRate)
		assert.is_true(auditedRecording().ManaCost)
		assertReportParity()
	end)

	it("evaluates Reflection with the current passive and observes its source attack", function()
		build.itemsTab:CreateDisplayItemFromRaw("Rarity: UNIQUE\nThe Saviour\nLegion Sword\nImplicits: 0\nTriggers Level 20 Reflection when Equipped")
		build.itemsTab:AddDisplayItem()
		build.skillsTab:PasteSocketGroup("Cyclone 20/0  1")
		runCallback("OnFrame")
		for index, group in ipairs(build.skillsTab.socketGroupList) do
			if group.gemList[1] and group.gemList[1].skillId == "UniqueMirageWarriors" then
				build.mainSocketGroup = index
			end
		end
		build.buildFlag = true
		runCallback("OnFrame")
		assert.are.equal("UniqueMirageWarriors", build.skillsTab.socketGroupList[build.mainSocketGroup].gemList[1].skillId)
		assert.is_true(auditedRecording().PhysicalDamage)
		local calc, base = build.calcsTab:GetMiscCalculator()
		local node = { id = -1, type = "Normal", modList = new("ModList"):ModList() }
		node.modList:NewMod("PhysicalDamage", "INC", 100, "Tree:-1")
		local function damage()
			return calc({ addNodes = { [node] = true } }, false).TotalDPS
		end
		local warm = damage()
		wipeGlobalCache()
		assert.are.equal(damage(), warm)
		assert.is_true(warm > base.TotalDPS)
		assertReportParity()
	end)

	it("skips only passives that change nothing where the calculation looks", function()
		local calcs, env = build.calcsTab.calcs, build.calcsTab.mainEnv
		local store, enemy
		local function skips(node, lookup, sourceEnv)
			local observer = calcs.newQueryObserver()
			store = new("ModDB"):ModDB(nil, observer)
			store.actor = { output = { Life = 100 } }
			enemy = new("ModDB"):ModDB(nil, observer)
			enemy.actor = { player = store.actor }
			observer:AddCandidate(sourceEnv or env, node, node)
			if lookup then lookup(observer) end
			observer.recorded = true
			observer:Seal()
			return observer:IsIrrelevant(node, node.id)
		end
		local function passive(...)
			return { id = -1, type = "Normal", modList = { ... }, grantedSkills = { "untouched" } }
		end
		local mod = modLib.createMod
		local function life() store:Sum("BASE", nil, "Life") end
		local node = passive(mod("Life", "BASE", 5))
		local before = copyTable(node)
		assert.is_true(skips(node))
		assert.is_false(skips(node, life))
		assert.same(before, node)
		assert.is_false(skips(node, function() store:HasMod("BASE", nil, "Life") end))
		assert.is_true(skips(node, function() store:Sum("INC", nil, "Life") end))

		-- An unmet condition is evaluated in place. Another modifier can meet it.
		local conditional = mod("Life", "BASE", 5, "", { type = "Condition", var = "Test" })
		assert.is_true(skips(passive(conditional), life))
		assert.is_false(skips(passive(conditional), function() store.conditions.Test = true life() end))
		assert.is_false(skips(passive(conditional, mod("Condition:Test", "FLAG", true)), life))

		local flag = passive(mod("TestFlag", "FLAG", true))
		assert.is_false(skips(flag, function() store:Flag(nil, "TestFlag") end))
		assert.is_true(skips(flag, function() store:NewMod("TestFlag", "FLAG", true) store:Flag(nil, "TestFlag") end))

		-- Follow a modifier to the enemy.
		local exposed = passive(mod("EnemyModifier", "LIST", { mod = mod("DamageTaken", "INC", 5) }))
		local function apply() store:Tabulate(nil, nil, "EnemyModifier") end
		assert.is_true(skips(exposed, apply))
		assert.is_false(skips(exposed, function() apply() enemy:Sum("INC", nil, "DamageTaken") end))
		-- Its other modifiers never reach the enemy, which may not have any stats.
		local perStat = passive(mod("Life", "BASE", 1, "", { type = "PerStat", stat = "ManaUnreserved" }))
		assert.is_true(skips(perStat, function() enemy:Sum("BASE", nil, "Life") end))

		assert.is_false(skips(node, function(observer)
			local allocation = { }
			observer:ObserveNodes(allocation)
			assert.is_nil(allocation[node.id])
		end))
		assert.is_false(skips(node, nil, { radiusJewelList = { { nodes = { [node.id] = node } } }, extraRadiusNodeList = { } }))
		assert.is_false(skips(passive(mod("ExtraSkill", "LIST", { name = "Fireball", skillId = "Fireball", level = 1 }))))
		assert.is_false(skips(passive(mod("CanExplode", "FLAG", true))))
		local notable = { id = -3, type = "Notable", modList = { } }
		assert.is_true(skips(notable))
		assert.is_false(skips(notable, function() store:Sum("BASE", nil, "Multiplier:AllocatedNotable") end))
	end)

	it("skips hidden paths but keeps zero and negative nodes on the path to a visible upgrade", function()
		local function node(id, name, parent)
			local n = {
				id = id, type = "Normal", power = { }, modKey = name,
				modList = { modLib.createMod(name, "BASE", 1) },
				linked = { }, path = { },
			}
			n.path[1] = n
			if parent then
				table.insert(parent.linked, n)
				for _, prev in ipairs(parent.path) do table.insert(n.path, prev) end
			end
			n.pathDist = #n.path
			return n
		end
		local first = node(1, "First")
		local prefix = node(2, "Prefix", first)
		local unused = node(3, "Unused", prefix)
		local changed = node(4, "Conditional", unused)
		local tree = { nodes = { first, prefix, unused, changed }, tree = { clusterNodeMap = { } } }
		local env = { radiusJewelList = { }, extraRadiusNodeList = { }, grantedPassives = { } }
		local calls = 0
		local function calculate(override, _, options)
			local added = override.addNodes or { }
			local value = 100
			if options.queryObserver then
				options.queryObserver:Query(nil, nil, "BASE", 0, 0, nil, "First", "Prefix", "Conditional")
				options.queryObserver.recorded = true
			end
			if added[first] and added[prefix] then
				calls = calls + 1
				assert.is_true(added[unused])
				assert.is_true(added[changed])
				value = 150
			elseif added[changed] then
				value = 110
			elseif added[prefix] then
				value = 90
			end
			return { CombinedDPS = value }, true
		end
		local tab = setmetatable({
			calcs = build.calcsTab.calcs, build = { spec = tree }, mainEnv = env,
			miscCalculator = { calculate, { CombinedDPS = 100 } }, powerStat = findPowerStat("FullDPS"),
		}, { __index = common.classes.CalcsTab })

		local list = { shown = true, showMasteries = true }
		tab:PowerBuilder(nil, nil, list)
		assert.are.equal(0, calls)
		tab.fullDPSPathsRequested = true
		tab:PowerBuilder(nil, nil, list, true)
		assert.are.equal(1, calls)
		assert.are.equal(-10, prefix.power.singleStat)
		assert.are.equal(0, unused.power.singleStat)
		assert.are.equal(10, changed.power.singleStat)
		assert.are.equal(50, changed.power.pathPower)

		calls = 0
		tab:PowerBuilder()
		assert.are.equal(1, calls)
		assert.are.equal(50, changed.power.pathPower)
	end)

	it("preserves every node, mastery, cluster and maximum in a synchronous report", function()
		assertReportParity()
	end)
end)

describe("Full DPS passive comparisons", function()
	it("keeps a report's base modifiers isolated across candidates and revisions", function()
		newBuild()
		runCallback("OnFrame")
		local calcs = build.calcsTab.calcs
		local setup = { skipBaseSnapshot = true, reuseBase = true }
		local function candidate()
			return calcs.initEnv(build, "CALCULATOR", { }, setup)
		end
		local first = candidate()
		local base = setup.base
		assert.is_not_nil(base)
		local life = first.modDB.mods.Life[1]
		local accuracy = first.enemyDB.mods.Accuracy[1]
		first.modDB.mods.Life[1] = nil
		first.enemyDB.mods.Accuracy[1] = nil
		first.modDB.multipliers.Level = -1
		first.enemyDB.conditions.Combat = false

		local second = candidate()
		assert.are.equal(base, setup.base)
		assert.are.equal(life, second.modDB.mods.Life[1])
		assert.are.equal(accuracy, second.enemyDB.mods.Accuracy[1])
		assert.are.equal(build.characterLevel, second.modDB.multipliers.Level)
		assert.is_true(second.enemyDB.conditions.Combat)

		build.characterLevel = 42
		build.outputRevision = build.outputRevision + 1
		local changed = candidate()
		assert.are_not.equal(base, setup.base)
		assert.are.equal(42, changed.modDB.multipliers.Level)
	end)

	it("keeps dynamic divisor modifiers out of the report template", function()
		newBuild()
		runCallback("OnFrame")
		build.configTab.modList:NewMod("Life", "BASE", 10, "Config", { type = "Multiplier", var = "Level", divVar = "Level" })
		local setup = { skipBaseSnapshot = true, reuseBase = true }
		build.calcsTab.calcs.initEnv(build, "CALCULATOR", { }, setup)
		assert.is_nil(setup.base)
		assert.is_false(setup.reuseBase)
	end)

	it("resets between independent Full DPS contributors and leaves the final result private", function()
		newBuild()
		build.skillsTab:PasteSocketGroup("Fireball 20/0  1")
		build.skillsTab:PasteSocketGroup("Arc 20/0  1")
		for _, group in ipairs(build.skillsTab.socketGroupList) do
			group.includeInFullDPS = true
		end
		build.configTab.input.customMods = "2% more Damage for each different type of Mastery you have Allocated"
		build.configTab:BuildModList()
		build.mainSocketGroup = 1
		build.buildFlag = true
		runCallback("OnFrame")
		local tab = build.calcsTab
		local calcs = tab.calcs
		local ordinary, base = tab:GetMiscCalculator()
		local report = calcs.getFullDPSPowerCalculator(build, ordinary)
		assert.are_not.equal(ordinary, report)
		-- Both contributors must see the additional mastery type after the reset.
		local mastery = { id = -1, type = "Mastery", name = "Test Mastery", modList = calcs.createModList() }
		local expected = ordinary({ addNodes = { [mastery] = true } }, true)
		assert.is_true(expected.SkillDPS[2].dps > base.SkillDPS[2].dps)
		local id = cacheSkillUUID(tab.mainEnv.player.activeSkillList[2], tab.mainEnv)
		local before = GlobalCache.cachedData.CALCULATOR[id]
		local init, resets = calcs.initEnv, 0
		calcs.initEnv = function(build, mode, override, setup, ...)
			if setup and setup.env then
				resets = resets + 1
			end
			return init(build, mode, override, setup, ...)
		end
		local ok, output = pcall(report, { addNodes = { [mastery] = true } }, true)
		calcs.initEnv = init
		assert(ok, output)
		assert.are.equal(expected.FullDPS, output.FullDPS)
		assert.are.equal(1, resets)
		assert.are.equal(before, GlobalCache.cachedData.CALCULATOR[id])
	end)

	it("restores the collector pause when an All report yields and completes", function()
		newBuild()
		local tab = build.calcsTab
		tab.powerStat = { requiresFullDPS = true }
		tab.nodePowerMaxDepth = nil
		tab.powerBuildFlag = false
		build.powerBuilderCallback = nil
		tab.powerBuilder = coroutine.create(function()
			coroutine.yield()
		end)

		local defaultPause = collectgarbage("setpause", 317)
		local ok, err = pcall(function()
			tab:BuildPower()
			assert.is_not_nil(tab.powerBuilder)
			assert.are.equal(317, collectgarbage("setpause", 317))
			tab:BuildPower()
			assert.is_nil(tab.powerBuilder)
			assert.are.equal(317, collectgarbage("setpause", 317))
		end)
		collectgarbage("setpause", defaultPause)
		assert(ok, err)
	end)

	it("keeps configured Impale stacks intact across passive candidates", function()
		newBuild()
		build.skillsTab:PasteSocketGroup("Fireball 20/0  1")
		build.skillsTab.socketGroupList[1].includeInFullDPS = true
		build.configTab.enemyModList:NewMod("Multiplier:ImpaleStacks", "BASE", 99, "Config", { type = "Condition", var = "Combat" })
		build.buildFlag = true
		runCallback("OnFrame")
		local calcs = build.calcsTab.calcs
		local ordinary = build.calcsTab:GetMiscCalculator()
		local init, enemySnapshot = calcs.initEnv
		calcs.initEnv = function(...)
			local env, player, enemy, minion = init(...)
			enemySnapshot = enemySnapshot or enemy
			return env, player, enemy, minion
		end
		local ok, report = pcall(calcs.getFullDPSPowerCalculator, build, ordinary)
		calcs.initEnv = init
		assert.is_true(ok, tostring(report))
		local node = build.spec.nodes[build.spec.tree.notableMap["heart of flame"].id]
		for _, change in ipairs({ { }, { addNodes = { [node] = true } }, { } }) do
			assert.are.equal(ordinary(change, true).FullDPS, report(change, true).FullDPS)
			assert.are.equal(99, enemySnapshot.mods["Multiplier:ImpaleStacks"][1].value)
		end
	end)

	it("matches the ordinary calculator across successive damage and no-change overrides", function()
		newBuild()
		build.skillsTab:PasteSocketGroup("Fireball 20/0  1")
		build.skillsTab.socketGroupList[1].includeInFullDPS = true
		build.buildFlag = true
		runCallback("OnFrame")

		local calcs = build.calcsTab.calcs
		local ordinary = calcs.getMiscCalculator(build)
		local report = calcs.getFullDPSPowerCalculator(build, ordinary)
		assert.are_not.equal(ordinary, report)
		local node = build.spec.nodes[build.spec.tree.notableMap["heart of flame"].id]
		local base = ordinary({ }, true).FullDPS
		local withNode = ordinary({ addNodes = { [node] = true } }, true).FullDPS
		assert.is_true(withNode > base)
		assert.are.equal(base, report({ }).FullDPS)
		assert.are.equal(withNode, report({ addNodes = { [node] = true } }).FullDPS)
		assert.are.equal(base, report({ }).FullDPS)
	end)

	-- Compares the total with and without a passive that changes it.
	local function assertReportMatchesOrdinary(line)
		local calcs = build.calcsTab.calcs
		local ordinary, base = calcs.getMiscCalculator(build)
		local report = calcs.getFullDPSPowerCalculator(build, ordinary)
		assert.are_not.equal(ordinary, report)
		assert.is_true(base.FullDPS > 0)
		local node = { id = -1, type = "Notable", name = "Test Notable", modList = calcs.createModList() }
		for _, mod in ipairs(modLib.parseMod(line)) do
			node.modList:AddMod(modLib.setSource(mod, "Tree:-1"))
		end
		local withNode = ordinary({ addNodes = { [node] = true } }, true).FullDPS
		assert.are_not.equal(base.FullDPS, withNode)
		assert.are.equal(base.FullDPS, report({ }, true).FullDPS)
		assert.are.equal(withNode, report({ addNodes = { [node] = true } }, true).FullDPS)
		assert.are.equal(base.FullDPS, report({ }, true).FullDPS)
	end

	-- Scores each line twice in a row through the report, like the heatmap does,
	-- and compares it with the ordinary calculator. Returns which passives keep
	-- the prepared items and skills, and how often these were used again.
	local function assertSetupReuse(lines)
		local tab = build.calcsTab
		local calcs = tab.calcs
		local ordinary, base = calcs.getMiscCalculator(build)
		local full = base.FullDPS ~= nil
		local report = full and calcs.getFullDPSPowerCalculator(build, ordinary) or ordinary
		local stat = full and "FullDPS" or "CombinedDPS"
		local observer = calcs.newQueryObserver()
		local nodes = { }
		for index, line in ipairs(lines) do
			local node = { id = -index, type = "Notable", name = "Test Notable", modList = calcs.createModList() }
			for _, mod in ipairs(modLib.parseMod(line)) do
				node.modList:AddMod(modLib.setSource(mod, "Tree:-" .. index))
			end
			nodes[index] = node
			observer:AddCandidate(tab.mainEnv, index, node)
		end
		ordinary({ }, true, { queryObserver = observer })
		observer:Seal()
		local options = { skipEHP = true, reportSetup = { skipBaseSnapshot = true, reuseBase = true, reportCache = { } } }
		local init, reused, keeps = calcs.initEnv, 0, { }
		calcs.initEnv = function(build, mode, override, setup, ...)
			if setup and setup.accelerate and setup.accelerate.skills and not setup.accelerate.nodeAlloc then
				reused = reused + 1
			end
			return init(build, mode, override, setup, ...)
		end
		local ok, err = pcall(function()
			for _ = 1, 2 do
				for index, node in ipairs(nodes) do
					keeps[index] = observer:KeepsSetup(index, node.id)
					options.keepsSetup = keeps[index] or nil
					local expected = ordinary({ addNodes = { [node] = true } }, true)[stat]
					assert.are_not.equal(base[stat], expected)
					assert.are.equal(expected, report({ addNodes = { [node] = true } }, true, options)[stat])
				end
			end
		end)
		calcs.initEnv = init
		assert(ok, err)
		return keeps, reused
	end

	it("puts the added damage of a skill back after Cryogenesis converted it", function()
		newBuild()
		build.skillsTab:PasteSocketGroup("Fireball 20/0  1\nAdded Cold Damage 20/0  1")
		build.configTab.input.customMods = "+10 to Intelligence\n50% increased Cold Damage"
		build.configTab:BuildModList()
		build.buildFlag = true
		runCallback("OnFrame")
		assert.are.same({ true, true }, (assertSetupReuse({
			"You gain Added Lightning Damage instead of Added Damage of other types if Intelligence exceeds both other Attributes",
			"30% increased Cold Damage",
		})))
	end)

	for _, full in ipairs({ true, false }) do
		it("keeps the prepared skills between passives " .. (full and "in Full DPS" or "without a Full DPS group"), function()
			newBuild()
			-- At maximum stages, Blight calculates its cast speed and duration in a nested pass.
			build.skillsTab:PasteSocketGroup("Blight 20/0  1")
			runCallback("OnFrame")
			local group = build.skillsTab.socketGroupList[1]
			group.displaySkillList[1].activeEffect.srcInstance.skillPart = 2
			group.includeInFullDPS = full
			build.buildFlag = true
			runCallback("OnFrame")
			local keeps, reused = assertSetupReuse({ "50% increased Cast Speed", "+3 to Level of all Skill Gems",
				"50% increased Skill Effect Duration", "30% increased Damage" })
			assert.are.same({ true, false, true, true }, keeps)
			assert.is_true(reused >= 6)
		end)
	end

	it("keeps the prepared skills for attributes that a radius jewel only counts inside its radius", function()
		newBuild()
		build.characterLevel = 100
		build.characterLevelAutoMode = false
		for _, id in ipairs({ 60735, 12412 }) do
			build.spec:AllocNode(assert(build.spec.nodes[id]))
		end
		-- Without a special effect, the jewel adds up the attributes of each passive in its radius.
		local jewel = new("Item"):Item("Rarity: RARE\nTest Jewel\nPrismatic Jewel\nRadius: Large\nImplicits: 0\n10% increased Damage")
		build.itemsTab:AddItem(jewel, true)
		build.spec.jewels[60735] = jewel.id
		build.itemsTab.sockets[60735].selItemId = jewel.id
		build.skillsTab:PasteSocketGroup("Fireball 20/0  1")
		build.skillsTab.socketGroupList[1].includeInFullDPS = true
		build.configTab.input.customMods = "1% increased Damage per 10 Dexterity"
		build.configTab:BuildModList()
		build.buildFlag = true
		runCallback("OnFrame")
		assert.are.equal(1, #build.calcsTab.mainEnv.radiusJewelList)
		local keeps = assertSetupReuse({ "+30 to Dexterity", "30% increased Damage" })
		assert.are.same({ true, true }, keeps)
	end)

	it("prepares the skills again when that adds modifiers to the build", function()
		newBuild()
		build.skillsTab:PasteSocketGroup("Fireball 20/0  1")
		build.skillsTab.socketGroupList[1].includeInFullDPS = true
		build.configTab.modList:NewMod("GroupProperty", "LIST", { value = modLib.createMod("Damage", "MORE", 50, "Test") }, "Test")
		build.buildFlag = true
		runCallback("OnFrame")
		local keeps, reused = assertSetupReuse({ "50% increased Cast Speed", "30% increased Damage" })
		assert.are.same({ true, true }, keeps)
		-- Only the comparison itself.
		assert.are.equal(1, reused)
	end)

	it("starts every passive with a clean Energy Blade weapon", function()
		newBuild()
		build.itemsTab:CreateDisplayItemFromRaw("Rarity: NORMAL\nCorsair Sword")
		build.itemsTab:AddDisplayItem()
		-- Rallying Cry gives zombies weapon damage before a calculation updates the weapon.
		for _, gems in ipairs({ "Raise Zombie", "Energy Blade", "Rallying Cry" }) do
			build.skillsTab:PasteSocketGroup(gems .. " 20/0  1")
		end
		build.skillsTab.socketGroupList[1].includeInFullDPS = true
		build.configTab.input.customMods = "+2000 to maximum Energy Shield"
		build.configTab:BuildModList()
		build.buildFlag = true
		runCallback("OnFrame")
		local keeps, reused = assertSetupReuse({ "Minions deal 30% increased Damage", "Minions have 20% increased Attack Speed" })
		assert.are.same({ true, true }, keeps)
		assert.is_true(reused >= 3)
	end)

	it("stays affected by Energy Blade for every passive", function()
		newBuild()
		build.itemsTab:CreateDisplayItemFromRaw("Rarity: NORMAL\nCorsair Sword")
		build.itemsTab:AddDisplayItem()
		build.skillsTab:PasteSocketGroup("Fireball 20/0  1")
		build.skillsTab:PasteSocketGroup("Energy Blade 20/0  1")
		build.skillsTab.socketGroupList[1].includeInFullDPS = true
		build.configTab.input.customMods = "1% increased Damage per 10 Strength"
		build.configTab:BuildModList()
		-- Attributes are calculated before the buff itself applies.
		build.configTab.modList:NewMod("Str", "BASE", 500, "Test", { type = "Condition", var = "AffectedByEnergyBlade" })
		build.buildFlag = true
		runCallback("OnFrame")
		assert.is_true(build.calcsTab.mainOutput.Str > 500)
		assert.are.same({ true, true }, (assertSetupReuse({ "30% increased Damage", "50% increased Cast Speed" })))
	end)

	it("rounds more modifiers from the build and the passive separately", function()
		newBuild()
		build.skillsTab:PasteSocketGroup("Fireball 20/0  1")
		build.skillsTab.socketGroupList[1].includeInFullDPS = true
		build.configTab.input.customMods = "33% more Damage"
		build.configTab:BuildModList()
		build.buildFlag = true
		runCallback("OnFrame")
		assertReportMatchesOrdinary("17% more Damage")
	end)

	it("matches the ordinary calculator for minions selected after another skill", function()
		newBuild()
		build.skillsTab:PasteSocketGroup("Raise Zombie 20/0  1\nMinion Damage 20/0  1")
		build.skillsTab:PasteSocketGroup("Summon Raging Spirit 20/0  1\nMinion Speed 20/0  1")
		for _, group in ipairs(build.skillsTab.socketGroupList) do
			group.includeInFullDPS = true
		end
		build.mainSocketGroup = 2
		build.buildFlag = true
		runCallback("OnFrame")
		assertReportMatchesOrdinary("Minions deal 20% increased Damage")
	end)

	it("matches the ordinary calculator when the selected attack triggers a contributor", function()
		newBuild()
		build.itemsTab:CreateDisplayItemFromRaw("New Item\nShort Bow\nQuality: 0")
		build.itemsTab:AddDisplayItem()
		build.skillsTab:PasteSocketGroup("Frenzy 20/0  1\nManaforged Arrows 20/0  1\nRain of Arrows 20/0  1")
		build.skillsTab.socketGroupList[1].includeInFullDPS = true
		build.configTab.input.customMods = "33% more Damage\n+1000 to maximum Mana"
		build.configTab:BuildModList()
		build.buildFlag = true
		runCallback("OnFrame")
		assertReportMatchesOrdinary("17% more Damage")
	end)

	it("matches the ordinary calculator when the selected Vaal gem effect comes second", function()
		newBuild()
		build.skillsTab:PasteSocketGroup("Vaal Reap of Butchery 20/0  1")
		local group = build.skillsTab.socketGroupList[1]
		group.includeInFullDPS = true
		group.mainActiveSkill = 2
		build.buildFlag = true
		runCallback("OnFrame")

		assertReportMatchesOrdinary("10% increased Cast Speed")
	end)

	it("matches the ordinary calculator when only Reflection contributes", function()
		newBuild()
		build.itemsTab:CreateDisplayItemFromRaw("Rarity: UNIQUE\nThe Saviour\nLegion Sword\nImplicits: 0\nTriggers Level 20 Reflection when Equipped")
		build.itemsTab:AddDisplayItem()
		build.skillsTab:PasteSocketGroup("Heavy Strike 20/0  1")
		build.mainSocketGroup = 1
		runCallback("OnFrame")
		for _, group in ipairs(build.skillsTab.socketGroupList) do
			group.includeInFullDPS = group.gemList[1].skillId == "UniqueMirageWarriors"
		end
		build.buildFlag = true
		runCallback("OnFrame")

		assertReportMatchesOrdinary("10% increased Attack Speed")
	end)

	-- Runs func with a newly prepared environment for every source skill.
	local function withFreshSources(func)
		local calcs = build.calcsTab.calcs
		local buildActiveSkill = calcs.buildActiveSkill
		calcs.buildActiveSkill = function(env, ...)
			env.freeSources = nil
			return buildActiveSkill(env, ...)
		end
		local ok, result = pcall(func)
		calcs.buildActiveSkill = buildActiveSkill
		assert(ok, result)
		return result
	end

	-- Calculates every skill as a source of the same passive. Returns the
	-- results, how many environments were prepared for them, and how many
	-- results were published without the environment.
	local function calculateSources(queryObserver)
		local calcs = build.calcsTab.calcs
		local node = { id = -1, type = "Notable", name = "Test Notable", modList = calcs.createModList() }
		node.modList:AddMod(modLib.setSource(modLib.parseMod("30% increased Damage")[1], "Tree:-1"))
		local env = calcs.initEnv(build, "CALCULATOR", { addNodes = { [node] = true } }, nil, queryObserver)
		local results, prepared, shared, init = { }, 0, 0, calcs.initEnv
		calcs.initEnv = function(...)
			prepared = prepared + 1
			return init(...)
		end
		local ok, err = pcall(function()
			-- Twice, so that every skill also follows a different one.
			for round = 1, 2 do
				for _, skill in ipairs(env.player.activeSkillList) do
					local uuid = cacheSkillUUID(skill, env)
					calcs.buildActiveSkill(env, "CALCULATOR", skill, uuid, { uuid })
					local entry = GlobalCache.cachedData.CALCULATOR[uuid]
					table.insert(results, entry.Output)
					shared = shared + (entry.Env and 0 or 1)
				end
			end
		end)
		calcs.initEnv = init
		assert(ok, err)
		return results, prepared, shared
	end

	-- A buff, a curse, a minion, a guard skill and a skill with a source of its own.
	local function pasteSourceSkills()
		newBuild()
		for _, gems in ipairs({ "Arc", "Blight", "Frostbite", "Raise Zombie", "Steelskin", "Wrath", "Righteous Fire" }) do
			build.skillsTab:PasteSocketGroup(gems .. " 20/0  1")
		end
		runCallback("OnFrame")
		-- At maximum stages, Blight calculates its cast speed and duration in a nested pass.
		build.skillsTab.socketGroupList[2].displaySkillList[1].activeEffect.srcInstance.skillPart = 2
		build.configTab.input.customMods = "33% more Damage\n+3 to maximum Power Charges\nGain a Power Charge on Hit"
		build.configTab.input.usePowerCharges = true
		build.configTab:BuildModList()
		build.buildFlag = true
		runCallback("OnFrame")
	end

	it("calculates all source skills of a passive on a shared environment", function()
		pasteSourceSkills()
		local expected = withFreshSources(calculateSources)
		local actual, prepared, shared = calculateSources()
		assert.are.equal(14, #expected)
		assert.is_true(expected[1].TotalDPS > 0)
		for index, output in ipairs(expected) do
			assert.are.same(output, actual[index])
		end
		-- The first source is not reused yet. Blight is still in progress when it needs its own source.
		assert.are.equal(3, prepared)
		-- The next source resets the environment, so nothing may read it later.
		assert.are.equal(14, shared)
	end)

	it("starts every source without anything the previous one left behind", function()
		pasteSourceSkills()
		local calcs = build.calcsTab.calcs
		local perform, clean, dirty = calcs.perform, 0, { }
		calcs.perform = function(env, ...)
			local tables = {
				skills = env.auxSkillList, flasks = env.flasks, player = env.player, weapon = env.player.weaponData1,
				conditions = env.modDB.conditions, multipliers = env.modDB.multipliers, mods = env.modDB.mods,
				enemyConditions = env.enemyDB.conditions, enemyMultipliers = env.enemyDB.multipliers, enemyMods = env.enemyDB.mods,
			}
			for name, tbl in pairs(tables) do
				clean = clean + 1
				dirty[name] = dirty[name] or tbl.TestLeftover
			end
			local result = perform(env, ...)
			for _, tbl in pairs(tables) do
				tbl.TestLeftover = { }
			end
			return result
		end
		local ok, _, prepared = pcall(calculateSources)
		calcs.perform = perform
		assert.is_true(ok)
		assert.are.equal(3, prepared)
		assert.is_true(clean >= 140)
		assert.are.same({ }, dirty)
	end)

	it("starts every source with a clean Energy Blade weapon", function()
		newBuild()
		build.itemsTab:CreateDisplayItemFromRaw("Rarity: NORMAL\nCorsair Sword")
		build.itemsTab:AddDisplayItem()
		-- Rallying Cry gives zombies weapon damage before a calculation updates the weapon.
		-- Cleave and Heavy Strike change the Energy Blade damage in different ways.
		for _, gems in ipairs({ "Energy Blade", "Rallying Cry", "Heavy Strike", "Cleave", "Raise Zombie" }) do
			build.skillsTab:PasteSocketGroup(gems .. " 20/0  1")
		end
		build.configTab.input.customMods = "+2000 to maximum Energy Shield"
		build.configTab:BuildModList()
		runCallback("OnFrame")
		local expected = withFreshSources(calculateSources)
		local actual = calculateSources()
		assert.is_true(expected[5].Minion.TotalDPS > 0)
		for index, output in ipairs(expected) do
			assert.are.same(output, actual[index])
		end
	end)

	it("only keeps the state of a source when a report has several", function()
		newBuild()
		for _, gems in ipairs({ "Arc", "Fireball" }) do
			build.skillsTab:PasteSocketGroup(gems .. " 20/0  1")
		end
		runCallback("OnFrame")
		local calcs = build.calcsTab.calcs
		local init, prepared, cache = calcs.initEnv, 0, { }
		local node = { id = -1, type = "Notable", name = "Test Notable", modList = calcs.createModList() }
		-- Returns how many environments the given number of sources needed.
		local function calculate(count)
			local env = init(build, "CALCULATOR", { addNodes = { [node] = true } }, { skipBaseSnapshot = true, reportCache = cache })
			prepared = 0
			for index = 1, count do
				local skill = env.player.activeSkillList[(index - 1) % 2 + 1]
				calcs.buildActiveSkill(env, "CALCULATOR", skill, cacheSkillUUID(skill, env))
			end
			return prepared
		end
		calcs.initEnv = function(...)
			prepared = prepared + 1
			return init(...)
		end
		local ok, err = pcall(function()
			assert.are.equal(1, calculate(1))
			assert.is_nil(cache.severalSources)
			assert.are.equal(2, calculate(3))
			assert.is_true(cache.severalSources)
			assert.are.equal(1, calculate(3))
		end)
		calcs.initEnv = init
		assert(ok, err)
	end)

	it("prepares every source separately while it records what a calculation reads", function()
		pasteSourceSkills()
		local observer = build.calcsTab.calcs.newQueryObserver()
		local results, prepared = calculateSources(observer)
		assert.is_true(prepared >= #results)
	end)

	it("does not let Reflection copy a source from a shared environment", function()
		newBuild()
		build.itemsTab:CreateDisplayItemFromRaw("Rarity: UNIQUE\nFoulborn Kitava's Thirst\nZealot Helmet\nImplicits: 0\n50% chance to Trigger Socketed Spells when you Spend at least 200 Life on an Upfront Cost to Use or Trigger a Skill, with a 0.1 second Cooldown")
		build.itemsTab:AddDisplayItem()
		build.itemsTab:CreateDisplayItemFromRaw("Rarity: UNIQUE\nThe Saviour\nLegion Sword\nImplicits: 0\nTriggers Level 20 Reflection when Equipped")
		build.itemsTab:AddDisplayItem()
		-- Only true in the environment of Heavy Strike. The spell after it would reset that.
		build.configTab.input.customMods = "3000% increased Cost of Skills\nSkills Cost Life instead of Mana\n100% increased Damage if you've Attacked Recently"
		build.configTab:BuildModList()
		for _, group in ipairs({ "Slot: Helmet\nArc", "Slot: Gloves\nIce Nova", "Slot: Body Armour\nHeavy Strike", "Slot: Boots\nFireball" }) do
			build.skillsTab:PasteSocketGroup(group .. " 20/0  1\n")
		end
		runCallback("OnFrame")
		for _, group in ipairs(build.skillsTab.socketGroupList) do
			group.includeInFullDPS = group.slot == "Helmet" or group.gemList[1].skillId == "UniqueMirageWarriors"
		end
		build.buildFlag = true
		runCallback("OnFrame")
		local ordinary, base = build.calcsTab.calcs.getMiscCalculator(build)
		local override = { repSlotName = "Ring 1", repItem = new("Item"):Item("Rarity: RARE\nAttack Ring\nIron Ring\nImplicits: 0\nAdds 1000 to 1000 Physical Damage to Attacks") }
		local function calculate()
			wipeGlobalCache()
			return ordinary(override, true).SkillDPS
		end
		local expected = withFreshSources(calculate)
		assert.is_true(#expected >= 2)
		assert.are_not.same(base.SkillDPS, expected)
		assert.are.same(expected, calculate())
	end)

	it("rounds more modifiers of a trigger source the same after a rejected one", function()
		newBuild()
		build.itemsTab:CreateDisplayItemFromRaw("Rarity: UNIQUE\nKitava's Thirst\nZealot Helmet\nImplicits: 0\n50% chance to Trigger Socketed Spells when you Spend at least 100 Mana on an Upfront Cost to Use or Trigger a Skill, with a 0.1 second Cooldown")
		build.itemsTab:AddDisplayItem()
		for slot, raw in pairs({
			["Weapon 1"] = "Main Sword\nRusted Sword\nImplicits: 0\nAdds 500 to 500 Physical Damage",
			["Weapon 2"] = "Off Sword\nRusted Sword\nImplicits: 0\nAdds 500 to 500 Physical Damage",
			["Ring 1"] = "Speed Ring\nIron Ring\nImplicits: 0\n37% more Attack Speed",
		}) do
			local item = new("Item"):Item("Rarity: RARE\n" .. raw)
			build.itemsTab:AddItem(item, true)
			build.itemsTab.slots[slot]:SetSelItemId(item.id)
		end
		-- Dual wielding, this modifier and the ring round differently in one or two stores.
		build.configTab.input.customMods = "2000% increased Cost of Skills\n+5000 to maximum Mana\n39% more Attack Speed"
		build.configTab:BuildModList()
		-- Clarity does not cost enough and is rejected before Double Strike.
		for _, group in ipairs({ "Slot: Helmet\nArc 20", "Slot: Gloves\nClarity 1", "Slot: Body Armour\nDouble Strike 20" }) do
			build.skillsTab:PasteSocketGroup(group .. "/0  1\n")
		end
		build.skillsTab.socketGroupList[1].includeInFullDPS = true
		build.mainSocketGroup = 1
		build.buildFlag = true
		runCallback("OnFrame")
		local ordinary = build.calcsTab.calcs.getMiscCalculator(build)
		local function calculate()
			wipeGlobalCache()
			local output = ordinary({ }, true)
			return { output.EffectiveSourceRate, output.FullDPS }
		end
		local expected = withFreshSources(calculate)
		assert.is_true(expected[1] > 0)
		assert.are.same(expected, calculate())
	end)
end)
