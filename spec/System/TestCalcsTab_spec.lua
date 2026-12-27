describe("CalcsTab", function()
	before_each(function()
		newBuild()
	end)

	it("matches search text containing pattern characters literally", function()
		local calcsTab = build.calcsTab
		for _, searchText in ipairs({ "(", "[", "%", "dps (", "+%" }) do
			calcsTab.controls.search:SetText(searchText)
			assert.has_no.errors(function()
				calcsTab:SearchMatch("Total DPS")
			end)
		end

		calcsTab.controls.search:SetText("(")
		assert.is_truthy(calcsTab:SearchMatch("Chance to Hit (Main Hand)"))
		calcsTab.controls.search:SetText(".")
		assert.is_falsy(calcsTab:SearchMatch("Total DPS"))
		calcsTab.controls.search:SetText("dps")
		assert.is_truthy(calcsTab:SearchMatch("Total DPS"))
	end)

	it("draws the Calcs tab while the search contains an opening parenthesis", function()
		build.calcsTab.controls.search:SetText("(")
		assert.has_no.errors(function()
			build.calcsTab:Draw({ x = 0, y = 0, width = 1920, height = 1080 }, { })
		end)
	end)

	it("saves inputs in a stable order", function()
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
