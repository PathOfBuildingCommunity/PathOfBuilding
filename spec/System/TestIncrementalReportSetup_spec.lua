describe("Report candidate setup", function()
	local calcs, setup

	before_each(function()
		newBuild()
		runCallback("OnFrame")
		calcs = build.calcsTab.calcs
		setup = { reportCache = { }, skipBaseSnapshot = true }
	end)

	it("counts the sockets and warns about them again for every candidate", function()
		build.itemsTab:CreateDisplayItemFromRaw("Test Gloves\nIron Gauntlets\nSockets: R-G")
		build.itemsTab:AddDisplayItem()
		build.skillsTab:PasteSocketGroup("Slot: Gloves\nHeavy Strike 20/0  1\nArc 20/0  1\nArc 20/0  1\n")
		runCallback("OnFrame")
		local function candidate()
			return calcs.initEnv(build, "CALCULATOR", { addNodes = { } }, setup)
		end
		local first = candidate()
		assert.are.equal(2, first.itemModDB.multipliers.SocketedGemsInGloves)
		assert.are.equal(1, first.itemModDB.multipliers.SocketedBlueGemsInGloves)
		assert.are.equal("Gloves", first.itemWarnings.socketLimitWarning[1])
		first.itemWarnings.socketLimitWarning[1] = nil
		first.itemModDB.multipliers.SocketedBlueGemsInGloves = 99
		local second = candidate()
		assert.are.equal(1, second.itemModDB.multipliers.SocketedBlueGemsInGloves)
		assert.are.equal("Gloves", second.itemWarnings.socketLimitWarning[1])
		build.skillsTab.socketGroupList[1].enabled = false
		local changed = candidate()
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

	describe("with socketed gems", function()
		local player, enemy

		before_each(function()
			build.itemsTab:CreateDisplayItemFromRaw("Rarity: RARE\nTest Robe\nSage's Robe\nSockets: B-R-B\nImplicits: 0\n")
			build.itemsTab:AddDisplayItem()
			build.skillsTab:PasteSocketGroup("Slot: Body Armour\nFireball 10/0  1\nControlled Destruction 10/0  1\n")
			runCallback("OnFrame")
			local env
			env, player, enemy = calcs.initEnv(build, "CALCULATOR")
		end)

		local function prepare(cache)
			return calcs.initEnv(build, "CALCULATOR", { addNodes = { } }, { cachedPlayerDB = player, cachedEnemyDB = enemy, reportCache = cache })
		end

		it("gives a report the gem levels and quality of the ordinary calculation", function()
			local function effects()
				local report = prepare(setup.reportCache).player.mainSkill.activeEffect
				local ordinary = prepare().player.mainSkill.activeEffect
				assert.are.equal(ordinary.level, report.level)
				assert.are.equal(ordinary.quality, report.quality)
				-- A report does not build the sources for the tooltips.
				assert.is_nil(report.gemPropertyInfo)
				return report, ordinary
			end
			local base = effects()
			local value = { key = "level", keywordList = { "spell", "all" }, value = 1 }
			local tag = { type = "SocketedIn", slotName = "Body Armour" }
			player:NewMod("GemProperty", "LIST", value, "Test", tag)
			local adjusted, ordinary = effects()
			assert.are.equal(base.level + 1, adjusted.level)
			assert.is_not_nil(ordinary.gemPropertyInfo)
			value.value = 2
			tag.sockets = { 1 }
			assert.are.equal(base.level + 2, effects().level)
			tag.sockets = { 2 }
			assert.are.equal(base.level, effects().level)
			tag.sockets = nil
			tag.socketColor = "B"
			value.key = "quality"
			assert.are.equal(base.quality + 2, effects().quality)
			tag.slotName = "Boots"
			assert.are.equal(base.quality, effects().quality)
		end)

		it("adds modifiers granted by a socket", function()
			player:NewMod("SocketProperty", "LIST", { value = modLib.createMod("Dex", "BASE", 4, "Test") }, "Test", { type = "SocketedIn", slotName = "Body Armour", sockets = { 1 } })
			local dex = player:Sum("BASE", nil, "Dex")
			assert.are.equal(dex + 4, prepare().modDB:Sum("BASE", nil, "Dex"))
			assert.are.equal(dex + 4, prepare(setup.reportCache).modDB:Sum("BASE", nil, "Dex"))
		end)
	end)
end)
