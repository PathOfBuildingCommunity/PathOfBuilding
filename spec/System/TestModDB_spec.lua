describe("ModDB global limits", function()
	it("only starts tracking limits for capped modifiers, even through a child list", function()
		local db = new("ModDB"):ModDB()
		local child = new("ModList"):ModList(db)
		local enabled = { type = "Condition", var = "Enabled" }
		local capped = { type = "Condition", var = "Enabled", globalLimit = 10, globalLimitKey = "shared" }
		child.conditions.Enabled = true
		db:NewMod("Plain", "BASE", 2, enabled)
		db:NewMod("First", "BASE", 7, enabled, capped)
		db:NewMod("Second", "BASE", 5, capped)
		db:NewMod("Factor", "MORE", 7, enabled, capped)
		db:NewMod("Factor", "MORE", 5, capped)

		local eval = child.EvalMod
		local trackingPlain
		child.EvalMod = function(self, mod, cfg, limits)
			if mod.name == "Plain" then
				trackingPlain = limits ~= nil
			end
			return eval(self, mod, cfg, limits)
		end
		assert.are.equal(12, child:Sum("BASE", nil, "Plain", "First", "Second"))
		assert.is_false(trackingPlain)
		assert.are.equal(5, child:Sum("BASE", nil, "Second"))
		assert.are.equal(1.10, child:More(nil, "Factor"))
		local list = child:Tabulate("BASE", nil, "Plain", "First", "Second")
		assert.are.equal(3, #list)
		assert.are.equal(3, list[3].value)
		child.conditions.Enabled = false
		assert.are.equal(0, child:Sum("BASE", nil, "First", "Second"))
		assert.are.equal(1, child:More(nil, "Factor"))
	end)
end)
