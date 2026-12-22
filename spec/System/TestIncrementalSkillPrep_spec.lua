describe("Incremental skill preparation", function()
	local calcs, player, enemy, report

	before_each(function()
		newBuild()
		build.itemsTab:CreateDisplayItemFromRaw("Rarity: RARE\nTest Robe\nSage's Robe\nSockets: B-R-B\nImplicits: 0\n")
		build.itemsTab:AddDisplayItem()
		build.skillsTab:PasteSocketGroup("Slot: Body Armour\nFireball 10/0  1\nControlled Destruction 10/0  1\n")
		runCallback("OnFrame")
		calcs = build.calcsTab.calcs
		local env
		env, player, enemy = calcs.initEnv(build, "CALCULATOR")
		report = { }
	end)

	local function prepare(cache, observer)
		return calcs.initEnv(build, "CALCULATOR", { addNodes = { } }, {
			cachedPlayerDB = player, cachedEnemyDB = enemy, reportCache = cache,
		}, observer)
	end

	it("reuses stat tables and gem matches while keeping effects and actor state private", function()
		player:NewMod("GemProperty", "LIST", { key = "level", value = 1, keyword = "spell" }, "Test")
		local first = prepare(report)
		local skill = first.player.mainSkill
		local effect = skill.activeEffect
		local prep = report.skillPrep
		assert.is_true(prep.gemTypes[effect.gemData].spell)
		local stats = prep.stats[effect.grantedEffect].stats
		local second = prepare(report).player.mainSkill
		assert.are.equal(stats, prep.stats[effect.grantedEffect].stats)
		assert.are_not.equal(skill, second)
		assert.are_not.equal(skill.activeEffect, second.activeEffect)
		assert.are_not.equal(skill.effectList[2], second.effectList[2])
		assert.are_not.equal(skill.effectList[2].isSupporting, second.effectList[2].isSupporting)
		assert.are_not.equal(skill.skillModList, second.skillModList)
		assert.are_not.equal(skill.actor, second.actor)
		-- The report applies gem levels without building tooltip sources.
		local ordinary = prepare().player.mainSkill.activeEffect
		assert.are.equal(ordinary.level, effect.level)
		assert.is_not_nil(ordinary.gemPropertyInfo)
		assert.is_nil(effect.gemPropertyInfo)
		local key, value = next(stats)
		calcs.mergeSkillInstanceMods(first, calcs.newModList(first), effect, { { key = key, value = 100 } }, prep.stats)
		assert.are.equal(value, stats[key])
		local changed = copyTable(effect, true)
		changed.actorLevel = 42
		calcs.mergeSkillInstanceMods(first, calcs.newModList(first), changed, nil, prep.stats)
		assert.are_not.equal(stats, prep.stats[effect.grantedEffect].stats)
		assert.are.equal(42, prep.stats[effect.grantedEffect].actorLevel)
	end)

	it("rechecks current modifiers, socket positions, quality and level in the same report", function()
		local base = prepare(report).player.mainSkill.activeEffect
		local original = report.skillPrep.stats[base.grantedEffect].stats
		local value = { key = "level", keywordList = { "spell", "all" }, value = 1 }
		local tag = { type = "SocketedIn", slotName = "Body Armour" }
		player:NewMod("GemProperty", "LIST", value, "Test", tag)
		local adjusted = prepare(report).player.mainSkill.activeEffect
		assert.are.equal(base.level + 1, adjusted.level)
		assert.are_not.equal(original, report.skillPrep.stats[base.grantedEffect].stats)
		value.value = 2
		tag.sockets = { 1 }
		local targeted = prepare(report).player.mainSkill.activeEffect
		assert.are.equal(base.level + 2, targeted.level)
		tag.sockets = { 2 }
		assert.are.equal(base.level, prepare(report).player.mainSkill.activeEffect.level)
		tag.sockets = nil
		tag.socketColor = "B"
		value.key = "quality"
		local changed = prepare(report).player.mainSkill.activeEffect
		assert.are.equal(base.quality + 2, changed.quality)
		assert.are.equal(changed.quality, prepare().player.mainSkill.activeEffect.quality)
		tag.slotName = "Boots"
		assert.are.equal(base.quality, prepare(report).player.mainSkill.activeEffect.quality)
	end)

	it("keeps dynamic socket grants and observer queries on the ordinary path", function()
		local extra = modLib.createMod("Dex", "BASE", 4, "Test")
		player:NewMod("SocketProperty", "LIST", { value = extra }, "Test", { type = "SocketedIn", slotName = "Body Armour", sockets = { 1 } })
		local ordinary = prepare()
		local cached = prepare(report)
		assert.are.equal(ordinary.modDB:Sum("BASE", nil, "Dex"), cached.modDB:Sum("BASE", nil, "Dex"))
		local observation = calcs.newQueryObserver()
		local unused = { }
		prepare(unused, observation)
		assert.is_nil(unused.skillPrep)
		assert.is_not_nil(observation.queries.GemProperty)
		assert.is_not_nil(observation.queries.SocketProperty)
	end)
end)
