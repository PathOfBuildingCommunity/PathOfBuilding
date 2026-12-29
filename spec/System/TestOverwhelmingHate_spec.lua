describe("TestOverwhelmingHate", function()
	before_each(function()
		newBuild()
	end)

	local function maximumRage(customMods)
		build.configTab.input.customMods = customMods
		build.configTab:BuildModList()
		runCallback("OnFrame")
		return build.calcsTab.mainOutput.MaximumRage
	end

	it("applies increases and reductions to maximum Life to maximum Rage at 20% of their value", function()
		local rage = "Gain 1 Rage on Attack Hit"
		local base = maximumRage(rage)
		assert.are.equal(30, base)

		-- Without the keystone line increased Life doesn't change maximum Rage
		assert.are.equal(base, maximumRage(rage .. "\n200% increased maximum Life"))

		local keystone = rage .. "\nIncreases and reductions to Maximum Life also apply to Maximum Rage at 20% Value"
		assert.are.equal(base, maximumRage(keystone))
		-- 200% increased Life gives 40% increased maximum Rage
		assert.are.equal(42, maximumRage(keystone .. "\n200% increased maximum Life"))
		-- Reductions apply too, and more/less Life doesn't
		assert.are.equal(27, maximumRage(keystone .. "\n50% reduced maximum Life"))
		assert.are.equal(base, maximumRage(keystone .. "\n20% less maximum Life"))
		-- The converted value is rounded down: 279% increased Life gives 55%, and 129 * 1.55 = 199.95 rounds to 199
		assert.are.equal(199, maximumRage(keystone .. "\n+99 to Maximum Rage\n279% increased maximum Life"))
	end)
end)
