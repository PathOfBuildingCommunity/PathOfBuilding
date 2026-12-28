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
end)
