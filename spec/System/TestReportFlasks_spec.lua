local function addTestFlask()
	newBuild()
	local item = new("Item"):Item("Rarity: NORMAL\nGranite Flask")
	build.itemsTab:AddItem(item, true)
	local slot = build.itemsTab.slots["Flask 1"]
	slot:SetSelItemId(item.id)
	slot.active = true
	build.buildFlag = true
	runCallback("OnFrame")
	return item
end

local function candidate(cache, effect, enabled, observer, toggle)
	local calcs = build.calcsTab.calcs
	local env = calcs.initEnv(build, "CALCULATOR", { addNodes = { }, toggleFlask = toggle }, { reportCache = cache }, observer)
	env.modDB:NewMod("GraniteFlaskEffect", "INC", effect, "Test")
	env.modDB.conditions.TestFlaskEnabled = enabled
	calcs.perform(env, true, "FullDPS")
	return env.modDB
end

describe("Passive report flask modifiers", function()
	it("reuses scaled values while evaluating conditions and effect changes for each candidate", function()
		local item = addTestFlask()
		table.insert(item.modList, modLib.createMod("TestFlaskStat", "BASE", 12, "Test", { type = "Condition", var = "TestFlaskEnabled" }))
		local cache = { }
		local first = candidate(cache, 50, true)
		assert.are.equal(18, first:Sum("BASE", nil, "TestFlaskStat"))
		local entry = cache.flaskMods[item.modList]
		assert.is_not_nil(entry)
		local second = candidate(cache, 50, false)
		assert.are.equal(entry, cache.flaskMods[item.modList])
		assert.are.equal(0, second:Sum("BASE", nil, "TestFlaskStat"))
		assert.are_not.equal(first.mods.TestFlaskStat[1], second.mods.TestFlaskStat[1])
		assert.are_not.equal(item.modList[#item.modList][1], second.mods.TestFlaskStat[1][1])
		local observer = build.calcsTab.calcs.newQueryObserver()
		local observed = candidate(cache, 25, false, observer)
		assert.are.equal(0, observed:Sum("BASE", nil, "TestFlaskStat"))
		assert.are.equal(entry, cache.flaskMods[item.modList])
		assert.is_not_nil(observer.queries.GraniteFlaskEffect)
		assert.is_not_nil(observer.queries["Condition:TestFlaskEnabled"])
		observer:Seal()

		local third = candidate(cache, 25, true)
		assert.are_not.equal(entry, cache.flaskMods[item.modList])
		assert.are.equal(15, third:Sum("BASE", nil, "TestFlaskStat"))
		assert.are.equal(18, first:Sum("BASE", nil, "TestFlaskStat"))
		assert.are.equal(0, candidate(cache, 25, true, nil, item):Sum("BASE", nil, "TestFlaskStat"))
		assert.are.equal(candidate(nil, 50, true):Sum("BASE", nil, "TestFlaskStat"), candidate(cache, 50, true):Sum("BASE", nil, "TestFlaskStat"))
	end)

	it("leaves dynamic multiplier tags on the regular scaling path", function()
		local item = addTestFlask()
		table.insert(item.modList, modLib.createMod("TestFlaskStat", "BASE", 12, "Test", { type = "Multiplier", var = "Level", divVar = "Level" }))
		local cache = { }
		local ordinary = candidate(nil, 50, true)
		local actual = candidate(cache, 50, true)
		assert.is_nil(cache.flaskMods[item.modList])
		assert.are.equal(ordinary:Sum("BASE", nil, "TestFlaskStat"), actual:Sum("BASE", nil, "TestFlaskStat"))
	end)
end)
