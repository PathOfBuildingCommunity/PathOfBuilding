describe("Socketed gem preparation", function()
	local db
	before_each(function()
		newBuild()
		db = new("ModDB"):ModDB()
	end)

	local function evaluate(tag, cfg)
		tag.type = "SocketedIn"
		local result = db:EvalMod({ value = 7, tag }, cfg)
		return result
	end

	it("applies negation to each slot and socket predicate", function()
		local tag = { slotName = "Boots", socketColor = "B", sockets = { 1, 3 } }
		local cfg = { slotName = "Boots", socketColor = "B", socketNum = 3 }
		assert.are.equal(7, evaluate(tag, cfg))
		tag.neg = true
		assert.is_nil(evaluate(tag, cfg))
		cfg.slotName = "Helmet"
		cfg.socketColor = "R"
		assert.is_nil(evaluate(tag, cfg))
		cfg.socketNum = 2
		assert.are.equal(7, evaluate(tag, cfg))
		cfg.socketNum = nil
		assert.is_nil(evaluate(tag, cfg))
	end)

	it("uses gem keywords before socket colour and preserves colour count checks", function()
		local cfg = { skillGem = { name = "Test", tags = { spell = true } }, socketColor = "R" }
		local tag = { socketColor = "B", keyword = "spell" }
		assert.are.equal(7, evaluate(tag, cfg))
		tag.keyword = nil
		tag.sockets = "all"
		assert.is_nil(evaluate(tag, cfg))
		cfg.intelligenceGems = 2
		assert.are.equal(7, evaluate(tag, cfg))
		cfg.strengthGems = 1
		assert.is_nil(evaluate(tag, cfg))
		cfg.socketColor = "B"
		tag.sockets = 2
		assert.is_nil(evaluate(tag, cfg))
		tag.sockets = 3
		assert.are.equal(7, evaluate(tag, cfg))
	end)

	it("keeps per-effect socket snapshots separate across groups and calculations", function()
		build.itemsTab:CreateDisplayItemFromRaw("Rarity: RARE\nTest Robe\nSage's Robe\nSockets: B-B-R\nImplicits: 0\n")
		build.itemsTab:AddDisplayItem()
		build.skillsTab:PasteSocketGroup("Slot: Body Armour\nFireball 20/0  1\nControlled Destruction 20/0  1\n")
		build.skillsTab:PasteSocketGroup("Slot: Body Armour\nFireball 20/0  1\n")
		runCallback("OnFrame")
		local groups = build.skillsTab.socketGroupList
		local first, second = groups[1].displaySkillList[1], groups[2].displaySkillList[1]
		local active = first.activeEffect.gemCfg
		local support = first.effectList[2].gemCfg
		assert.are.equal(1, active.socketNum)
		assert.are.equal(2, support.socketNum)
		assert.are.equal("B", active.socketColor)
		assert.are.equal("B", support.socketColor)
		assert.is_nil(support.intelligenceGems)
		assert.are.equal(1, active.intelligenceGems)
		assert.is_nil(active.skillGem)
		assert.is_nil(support.skillGem)
		assert.is_nil(second.activeEffect.gemCfg.intelligenceGems)
		assert.are.equal(1, #second.effectList)
		local env = build.calcsTab.calcs.initEnv(build, "CALCULATOR")
		local nextCfg = env.player.activeSkillList[1].activeEffect.gemCfg
		assert.are_not.equal(nextCfg, active)
		nextCfg.socketNum = 9
		assert.are.equal(1, active.socketNum)
	end)

	it("checks supports against skill types added by later supports", function()
		local function support(required, added)
			return { grantedEffect = {
				support = true,
				requireSkillTypes = required,
				excludeSkillTypes = { },
				addSkillTypes = added,
			} }
		end
		local active = { grantedEffect = { baseFlags = { }, skillTypes = { } } }
		local needsType = support({ SkillType.Projectile }, { })
		local addsType = support({ }, { SkillType.Projectile })
		local calcs = build.calcsTab.calcs
		local first = calcs.createActiveSkill(active, { needsType }, { })
		assert.are.equal(1, #first.effectList)
		local second = calcs.createActiveSkill(active, { needsType, addsType }, { })
		assert.are.equal(3, #second.effectList)
		assert.are.equal(needsType, second.effectList[2])
		assert.is_nil(first.skillTypes[SkillType.Projectile])
	end)
end)
