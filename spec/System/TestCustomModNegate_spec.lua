describe("Custom modifiers: {negate}", function()
	before_each(function()
		newBuild()
	end)

	local function rebuild()
		build.configTab:BuildModList()
		runCallback("OnFrame")
	end

	it("negates a flat modifier", function()
		build.configTab.input.customMods = "-100 to maximum Life"
		rebuild()
		local expected = build.calcsTab.mainOutput.Life

		build.configTab.input.customMods = "{negate}+100 to maximum Life"
		rebuild()
		assert.are.equals(expected, build.calcsTab.mainOutput.Life)
	end)

	it("negates an increased modifier into the matching reduced one", function()
		build.configTab.input.customMods = "20% reduced maximum Life"
		rebuild()
		local expected = build.calcsTab.mainOutput.Life

		build.configTab.input.customMods = "{negate}20% increased maximum Life"
		rebuild()
		assert.are.equals(expected, build.calcsTab.mainOutput.Life)
	end)

	it("negates a modifier the game never writes negatively", function()
		build.configTab.input.customMods = "{negate}Damage Penetrates 10% Lightning Resistance"
		build.configTab:BuildModList()
		assert.are.equals(-10, build.configTab.modList:Sum("BASE", nil, "LightningPenetration"))
	end)

	it("cancels the same modifier written plainly", function()
		build.configTab.input.customMods = "Damage Penetrates 10% Lightning Resistance\n{negate}Damage Penetrates 10% Lightning Resistance"
		build.configTab:BuildModList()
		assert.are.equals(0, build.configTab.modList:Sum("BASE", nil, "LightningPenetration"))
	end)

	it("ignores lines whose modifiers cannot be negated", function()
		build.configTab.input.customMods = "{negate}Your hits can't be Evaded"
		build.configTab:BuildModList()
		local cannotBeEvaded = build.configTab.modList:Flag(nil, "CannotBeEvaded")
		assert.is_falsy(cannotBeEvaded)
	end)

	it("ignores lines whose modifier is not recognised", function()
		build.configTab.input.customMods = "{negate}Damage Penetrates 10% Lightning Resistance of nothing"
		build.configTab:BuildModList()
		assert.are.equals(0, build.configTab.modList:Sum("BASE", nil, "LightningPenetration"))
	end)

	it("applies in Custom Modifier blocks", function()
		local configTab = build.configTab
		local blockData = configTab.configSets[configTab.activeConfigSetId].customModsList[1]
		blockData.text = "{negate}Damage Penetrates 10% Lightning Resistance"
		configTab:BuildModList()
		assert.are.equals(-10, configTab.modList:Sum("BASE", nil, "LightningPenetration"))
	end)
end)
