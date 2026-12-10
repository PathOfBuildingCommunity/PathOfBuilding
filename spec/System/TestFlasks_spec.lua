describe("Flasks", function()
	local function buildFlasks(rawFlasks, customMods)
		newBuild()
		build.configTab.input.customMods = customMods or ""
		build.configTab:BuildModList()

		for index, raw in ipairs(rawFlasks) do
			local item = new("Item"):Item(raw)
			build.itemsTab:AddItem(item, true)
			local slot = build.itemsTab.slots["Flask " .. index]
			slot:SetSelItemId(item.id)
			slot.active = true
		end
		build.buildFlag = true
		runCallback("OnFrame")
		return build.calcsTab.mainOutput
	end

	local function buildLifeFlask(customMods)
		return buildFlasks({ "Rarity: MAGIC\nTest Life Flask\nDivine Life Flask" },
			"Life Flask Effects are not removed when Unreserved Life is Filled\n" .. (customMods or ""))
	end

	local function buildUtilityFlasks(customMods)
		return buildFlasks({ "Rarity: NORMAL\nIron Flask", "Rarity: NORMAL\nGranite Flask" }, customMods)
	end

	it("applies Master Surgeon's recovery rate to active non-instant life flasks", function()
		local baselineOutput = buildLifeFlask()
		local reducedOutput = buildLifeFlask("50% less Flask Life Recovery rate")
		assert.is_true(baselineOutput.LifeRecovery > 0)
		assert.are.equal(baselineOutput.LifeRecovery / 2, reducedOutput.LifeRecovery)
	end)

	it("applies Regenerative Runes only to Iron Flasks", function()
		local baseline = buildUtilityFlasks()
		local increased = buildUtilityFlasks("20% increased Effect of Iron Flasks")

		assert.is_true(baseline.Ward > 0)
		assert.is_true(baseline.Armour > 0)
		assert.are.equal(math.floor(baseline.Ward * 1.2), increased.Ward)
		assert.are.equal(baseline.Armour, increased.Armour)
	end)

	it("adds Iron Flask effect to generic flask effect", function()
		local generic = buildUtilityFlasks("30% increased Effect of Flasks")
		local combined = buildUtilityFlasks("10% increased Effect of Flasks\n20% increased Effect of Iron Flasks")
		local genericControl = buildUtilityFlasks("10% increased Effect of Flasks")

		assert.are.equal(generic.Ward, combined.Ward)
		assert.are.equal(genericControl.Armour, combined.Armour)
	end)

	it("counts the shared life regeneration suffix only once with Cinderswallow Urn", function()
		local suffix = "\n{crafted}Regenerate 3% of Life per second during Effect"
		local output = buildFlasks({
			"Rarity: UNIQUE\nCinderswallow Urn\nSilver Flask\nImplicits: 0" .. suffix,
			"Rarity: MAGIC\nAquamarine Flask of Craft\nAquamarine Flask\nImplicits: 0" .. suffix,
		})

		assert.are.equal(output.Life * 3 / 100, output.LifeRegen)
		assert.is_true(build.calcsTab.mainEnv.player.modDB:Flag(nil, "Condition:Onslaught"))
	end)

	it("uses the highest effective stun avoidance and retains a legacy Cinderswallow modifier", function()
		local suffix = "\n{crafted}50% Chance to Avoid being Stunned during Effect"
		local output = buildFlasks({
			"Rarity: UNIQUE\nCinderswallow Urn\nSilver Flask\nImplicits: 0" .. suffix ..
				"\n{crafted}12% increased Movement Speed during Effect",
			"Rarity: MAGIC\nBasalt Flask of Craft\nBasalt Flask\nImplicits: 0" .. suffix,
		}, "Magic Utility Flasks applied to you have 20% increased Effect")

		assert.are.equal(60, output.StunAvoidChance)
		local mods = build.calcsTab.mainEnv.player.modDB
		assert.are.equal(12, mods:Sum("INC", { source = "Item" }, "MovementSpeed"))
	end)

	it("merges shared rarity with Cinderswallow while keeping other flask rarity effects", function()
		buildFlasks({
			"Rarity: UNIQUE\nCinderswallow Urn\nSilver Flask\nImplicits: 0\n{crafted}+30% to Item Rarity during Effect",
			"Rarity: MAGIC\nGold Flask of Craft\nGold Flask\nImplicits: 0\n{crafted}+20% to Item Rarity during Effect",
			"Rarity: UNIQUE\nDivination Distillate\nLarge Hybrid Flask\nImplicits: 0\n+50% to Item Rarity during Effect",
		})

		local mods = build.calcsTab.mainEnv.player.modDB
		assert.are.equal(110, mods:Sum("BASE", nil, "LootRarity"))
	end)

	it("counts the shared damage taken as life leech suffix only once", function()
		local suffix = "\n{crafted}15% of Damage Taken from Hits is Leeched as Life during Effect"
		buildFlasks({
			"Rarity: UNIQUE\nCinderswallow Urn\nSilver Flask\nImplicits: 0" .. suffix,
			"Rarity: MAGIC\nGranite Flask of Craft\nGranite Flask\nImplicits: 0" .. suffix,
		})

		local mods = build.calcsTab.mainEnv.player.modDB
		assert.are.equal(15, mods:Sum("BASE", nil, "DamageTakenWhenHitLifeLeech"))
	end)
end)
