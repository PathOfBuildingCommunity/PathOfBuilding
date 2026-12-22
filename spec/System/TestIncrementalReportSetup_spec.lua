describe("Incremental passive report setup", function()
	local calcs, setup

	before_each(function()
		newBuild()
		runCallback("OnFrame")
		calcs = build.calcsTab.calcs
		setup = { reportCache = { }, skipBaseSnapshot = true }
	end)

	it("reuses counts for the same equipment and rebuilds warnings and changed socket groups", function()
		build.itemsTab:CreateDisplayItemFromRaw("Test Gloves\nIron Gauntlets\nSockets: R-G")
		build.itemsTab:AddDisplayItem()
		build.skillsTab:PasteSocketGroup("Slot: Gloves\nHeavy Strike 20/0  1\nArc 20/0  1\nArc 20/0  1\n")
		runCallback("OnFrame")
		local function candidate()
			return calcs.initEnv(build, "CALCULATOR", { addNodes = { } }, setup)
		end
		local first = candidate()
		local counts = setup.reportCache.sockets.Gloves
		assert.are.equal(2, first.itemModDB.multipliers.SocketedGemsInGloves)
		assert.are.equal(1, first.itemModDB.multipliers.SocketedBlueGemsInGloves)
		assert.are.equal("Gloves", first.itemWarnings.socketLimitWarning[1])
		first.itemWarnings.socketLimitWarning[1] = nil
		first.itemModDB.multipliers.SocketedBlueGemsInGloves = 99
		local second = candidate()
		assert.are.equal(counts, setup.reportCache.sockets.Gloves)
		assert.are.equal(1, second.itemModDB.multipliers.SocketedBlueGemsInGloves)
		assert.are.equal("Gloves", second.itemWarnings.socketLimitWarning[1])
		build.skillsTab.socketGroupList[1].enabled = false
		build.outputRevision = build.outputRevision + 1
		local changed = candidate()
		assert.are_not.equal(counts, setup.reportCache.sockets.Gloves)
		assert.are.equal(0, changed.itemModDB.multipliers.SocketedGemsInGloves)
		assert.are.equal(2, changed.itemModDB.multipliers.EmptySocketInGloves)
		assert.is_nil(changed.itemWarnings.socketLimitWarning)
	end)

	it("bypasses shared preparation on other overrides and observed paths", function()
		local function candidate(override, observer)
			return calcs.initEnv(build, "CALCULATOR", override, setup, observer).reportCache
		end
		assert.is_nil(candidate({ }))
		assert.is_nil(candidate({ addNodes = { }, conditions = { "Test" } }))
		assert.is_nil(candidate({ addNodes = { }, spec = build.spec }))
		assert.is_nil(candidate({ removeNodes = { } }, calcs.newQueryObserver()))
		assert.are.equal(setup.reportCache, candidate({ removeNodes = { } }))

		local costs = { costCache = { } }
		assert.are.equal(costs.costCache, calcs.initEnv(build, "CALCULATOR", { }, costs).reportCache)
		assert.is_nil(calcs.initEnv(build, "CALCULATOR", { conditions = { "Test" } }, costs).reportCache)
		assert.is_nil(calcs.initEnv(build, "CALCULATOR", { }, costs, calcs.newQueryObserver()).reportCache)
	end)

	it("only shares simple scaling outside a jewel radius and rechecks the scale", function()
		local env = calcs.initEnv(build, "CALCULATOR", { addNodes = { } }, setup)
		local node = { id = -1, type = "Normal", modList = calcs.createModList(), grantedSkills = { } }
		node.modList:NewMod("Dex", "BASE", 10)
		node.modList:NewMod("PassiveSkillEffect", "INC", 50)
		local nodes = { [node.id] = node }
		env.spec = { allocNodes = nodes }
		env.allocNodes = nodes
		local function collect()
			return calcs.buildModListForNodeList(env, nodes, true)
		end
		local first = collect()
		assert.are.equal(15, first[1].value)
		assert.are.equal(first[1], collect()[1])
		node.modList[2].value = 100
		assert.are.equal(20, collect()[1].value)
		assert.are.equal(15, first[1].value)
		env.radiusJewelList = { { nodeId = 1, nodes = nodes, data = { }, type = "Other", func = function(n, mods)
			if n then
				mods:NewMod("Dex", "BASE", 3)
			end
		end } }
		assert.are.equal(26, collect():Sum("BASE", nil, "Dex"))
		env.radiusJewelList = { }
		node.modList = calcs.createModList()
		node.modList:NewMod("Dex", "BASE", 10, "Test", { type = "Multiplier", var = "Level", divVar = "Level" })
		node.modList:NewMod("PassiveSkillEffect", "INC", 50)
		assert.are_not.equal(collect()[1], collect()[1])
		assert.is_nil(setup.reportCache.scaledPassives[node.modList])
	end)
end)
