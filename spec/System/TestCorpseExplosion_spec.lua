describe("Cremation of Exhuming", function()
	before_each(function()
		newBuild()
	end)

	local function calculate(part, supports, mods)
		build.skillsTab:PasteSocketGroup("Cremation of Exhuming 20/20  1\n"..(supports or ""))
		local group = build.skillsTab.socketGroupList[1]
		group.gemList[1].skillPart = part
		group.includeInFullDPS = true
		build.configTab.input.detonateDeadCorpseLife = 10000
		build.configTab.input.customMods = mods
		build.configTab:BuildModList()
		runCallback("OnFrame")
		return build.calcsTab.mainOutput
	end

	it("counts spell projectiles from every geyser without scaling explosion damage as a spell", function()
		local output = calculate(3, "Greater Multiple Projectiles 20/0  1\n", "Cremation can have up to 1 additional Geyser at a time\n100% increased Spell Damage\n100% increased Cast Speed")
		assert.are.equal(14, output.GeyserExplosions)
		assert.near(14 * 1.15 / 0.8, output.HitSpeed, 0.00001)
		assert.near(output.AverageDamage * output.HitSpeed, output.TotalDPS, 0.00001)
		assert.near(output.CombinedDPS, output.FullDPS, 0.00001)
		local damage = output.AverageDamage
		build.configTab.input.customMods = "Cremation can have up to 1 additional Geysers at a time"
		build.configTab:BuildModList()
		runCallback("OnFrame")
		assert.near(damage, build.calcsTab.mainOutput.AverageDamage, 0.00001)
		assert.near(14 * 1.15 / 0.8, build.calcsTab.mainOutput.HitSpeed, 0.00001)
	end)

	it("uses the same corpse hit as placement, with a separate firing rate", function()
		local output = calculate(2)
		local damage = output.AverageDamage
		assert.is_nil(output.HitSpeed)
		build.skillsTab.socketGroupList[1].gemList[1].skillPart = 3
		build.buildFlag = true
		runCallback("OnFrame")
		output = build.calcsTab.mainOutput
		assert.near(damage, output.AverageDamage, 0.00001)
		assert.near(3 * 1.15 / 0.8, output.HitSpeed, 0.00001)
	end)

	it("respects the single projectile limit even with additional projectiles", function()
		local output = calculate(3, "Greater Multiple Projectiles 20/0  1\n", "Fire at most 1 Projectile")
		assert.are.equal(1, output.GeyserExplosions)
	end)

	it("still counts Unleash repeats on the placement cast", function()
		local output = calculate(2, "Unleash 20/0  1\n")
		assert.is_true(output.TotalDPS > output.AverageDamage * output.Speed)
	end)

	for _, part in ipairs({ 1, 3 }) do
		it("keeps Unleash repeats out of geyser DPS for part "..part, function()
			local output = calculate(part, "Unleash 20/0  1\n")
			assert.is_true(output.SealMax > 0)
			assert.near((part == 1 and 1 or 3) * 1.15 / 0.8, output.HitSpeed, 0.00001)
			assert.near(output.AverageDamage * output.HitSpeed, output.TotalDPS, 0.00001)
		end)
	end
end)

describe("Corpse life for explosions", function()
	before_each(function()
		newBuild()
	end)

	local function calculate(group, useUnearth)
		build.mainSocketGroup = group
		build.configTab.input.detonateDeadCorpseLife = 12345
		build.configTab.input.useUnearthCorpseLife = useUnearth
		build.configTab:BuildModList()
		build.buildFlag = true
		runCallback("OnFrame")
		return build.calcsTab.mainOutput
	end

	it("uses the highest enabled Unearth life only when requested and falls back when disabled", function()
		build.skillsTab:PasteSocketGroup("Detonate Dead 20/0  1\n")
		build.skillsTab.socketGroupList[1].gemList[1].skillPart = 2
		build.skillsTab:PasteSocketGroup("Unearth 20/20  1\n")
		build.skillsTab:PasteSocketGroup("Unearth 10/0  1\n")
		build.configTab.input.customMods = "Unearth Spawns corpses with +5 Level"
		local high = calculate(2, false).CorpseLife
		local low = calculate(3, false).CorpseLife
		assert.is_true(high > low)
		local manual = calculate(1, false)
		assert.are.equal(12345, manual.CorpseLife)
		local automatic = calculate(1, true)
		assert.are.equal(high, automatic.CorpseLife)
		assert.is_true(automatic.AverageDamage > manual.AverageDamage)
		build.skillsTab.socketGroupList[2].enabled = false
		assert.are.equal(low, calculate(1, true).CorpseLife)
		build.skillsTab.socketGroupList[3].enabled = false
		assert.are.equal(12345, calculate(1, true).CorpseLife)
	end)

	it("previews the effect of a helmet on both the geyser rate and Unearth life", function()
		build.skillsTab:PasteSocketGroup("Cremation of Exhuming 20/0  1\n")
		local group = build.skillsTab.socketGroupList[1]
		group.gemList[1].skillPart = 3
		group.includeInFullDPS = true
		build.skillsTab:PasteSocketGroup("Unearth 20/0  1\n")
		local base = calculate(1, true)
		local helmet = new("Item"):Item("Rarity: RARE\nTest Helmet\nEzomyte Burgonet\nCremation can have up to 1 additional Geyser at a time\nUnearth Spawns corpses with +5 Level")
		local calc = build.calcsTab:GetMiscCalculator()
		local preview = calc({ repSlotName = "Helmet", repItem = helmet }, true)
		assert.are.equal(base.HitSpeed * 2, preview.HitSpeed)
		assert.is_true(preview.CorpseLife > base.CorpseLife)
		assert.is_true(preview.FullDPS > base.FullDPS * 2)
		assert.are.equal(base.FullDPS, calc({ }, true).FullDPS)
	end)

	it("updates a geyser hit when Unearth quality changes", function()
		build.skillsTab:PasteSocketGroup("Cremation of Exhuming 20/0  1\n")
		build.skillsTab.socketGroupList[1].gemList[1].skillPart = 3
		build.skillsTab:PasteSocketGroup("Unearth 20/0  1\n")
		local damage = calculate(1, true).AverageDamage
		build.skillsTab.socketGroupList[2].gemList[1].quality = 20
		local life = calculate(2, true).CorpseLife
		local output = calculate(1, true)
		assert.are.equal(life, output.CorpseLife)
		assert.is_true(output.AverageDamage > damage)
	end)
end)
