describe("Node modifier assembly", function()
	local calcs, env, node

	before_each(function()
		newBuild()
		calcs = build.calcsTab.calcs
		node = { id = 1, type = "Normal", modList = new("ModList"):ModList(), grantedSkills = { "old" } }
		node.modList:NewMod("Dex", "BASE", 10)
		env = { mode = "CALCULATOR", allocNodes = { node }, radiusJewelList = { }, extraRadiusNodeList = { } }
	end)

	it("clears stale grants and keeps the aggregate separate from the node list", function()
		local result, sources = calcs.buildModListForNodeList(env, env.allocNodes)
		assert.are.equal(10, result:Sum("BASE", nil, "Dex"))
		assert.are.equal(0, #sources)
		assert.is_nil(next(node.grantedSkills))
		result[1] = nil
		assert.are.equal(10, node.modList[1].value)
		assert.is_nil(node.finalModList)
		env.mode = "MAIN"
		calcs.buildModListForNodeList(env, env.allocNodes)
		assert.are_not.equal(node.modList, node.finalModList)
		assert.are.equal(10, node.finalModList[1].value)
	end)

	it("still transforms affected nodes in mixed radius and ordinary lists", function()
		local other = { id = 2, type = "Normal", modList = node.modList }
		env.allocNodes[2] = other
		env.radiusJewelList[1] = {
			nodeId = 3, type = "Other", nodes = { node }, data = { },
			func = function(target, mods)
				assert.are.equal(node, target)
				mods:NewMod("Dex", "BASE", 4)
			end,
		}
		local result = calcs.buildModListForNodeList(env, env.allocNodes)
		assert.are.equal(24, result:Sum("BASE", nil, "Dex"))
		assert.are.equal(1, #node.modList)
	end)

	it("applies late scaling and tracks queries from the observer path", function()
		local plain = calcs.buildModListForNodeList(env, env.allocNodes)
		node.modList:NewMod("PassiveSkillEffect", "INC", 100)
		local scaled = calcs.buildModListForNodeList(env, env.allocNodes)
		assert.are.equal(10, plain:Sum("BASE", nil, "Dex"))
		assert.are.equal(20, scaled:Sum("BASE", nil, "Dex"))
		env.queryObserver = calcs.newQueryObserver()
		local queries = { }
		env.queryObserver.Query = function(_, _, _, _, _, _, _, name)
			queries[name or ""] = true
		end
		local observed = calcs.buildModListForNodeList(env, env.allocNodes)
		assert.is_true(queries.PassiveSkillEffect)
		assert.are.equal(20, observed:Sum("BASE", nil, "Dex"))
		assert.are.equal(10, node.modList[1].value)
	end)

	it("combines unconditional increases and falls back for conditional and more modifiers", function()
		node.modList:NewMod("PassiveSkillEffect", "INC", 40)
		node.modList:NewMod("PassiveSkillEffect", "INC", 60)
		local first = calcs.buildModListForNodeList(env, env.allocNodes)
		local second = calcs.buildModListForNodeList(env, env.allocNodes)
		assert.are.equal(20, first:Sum("BASE", nil, "Dex"))
		first[1].value = 1
		assert.are.equal(10, node.modList[1].value)
		assert.are.equal(20, second[1].value)
		node.modList:NewMod("PassiveSkillEffect", "INC", 50, "Test", { type = "Condition", var = "Unmet" })
		local conditional = calcs.buildModListForNodeList(env, env.allocNodes)
		assert.are.equal(20, conditional:Sum("BASE", nil, "Dex"))
		node.modList:NewMod("PassiveSkillEffect", "MORE", 50)
		local more = calcs.buildModListForNodeList(env, env.allocNodes)
		assert.are.equal(30, more:Sum("BASE", nil, "Dex"))
	end)

	it("keeps granted skills and explosion sources on the transformation path", function()
		node.modList:NewMod("ExtraSkill", "LIST", { skillId = "Test", level = 1 })
		node.modList:NewMod("CanExplode", "FLAG", true)
		local _, sources = calcs.buildModListForNodeList(env, env.allocNodes)
		assert.are.equal(node, sources[1])
		assert.are.equal("Test", node.grantedSkills[1].skillId)
		node.modList:NewMod("AllocatedPassiveSkillHasNoEffect", "FLAG", true)
		local disabled = calcs.buildModListForNodeList(env, env.allocNodes)
		assert.are.equal(0, #disabled)
		assert.is_nil(next(node.grantedSkills))
	end)
end)
