describe("CalcsTab", function()
	it("saves inputs in a stable order", function()
		newBuild()
		local tab = build.calcsTab
		-- The insertion order must not decide the order in the saved build.
		tab.input = { zeta = true, alpha = 1, mike = "text", bravo = false, yankee = 2, charlie = true, tango = "x", delta = 3 }

		local xml = { }
		tab:Save(xml)
		local names = { }
		for _, child in ipairs(xml) do
			if child.elem == "Input" then
				table.insert(names, child.attrib.name)
			end
		end
		assert.same({ "alpha", "bravo", "charlie", "delta", "mike", "tango", "yankee", "zeta" }, names)
	end)
end)
