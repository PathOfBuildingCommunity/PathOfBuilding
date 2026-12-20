describe("TestPartyTabImportErrors", function()
	local origShowErrMsg
	local captured

	before_each(function()
		newBuild()
		origShowErrMsg = launch.ShowErrMsg
		captured = { }
		launch.ShowErrMsg = function(self, fmt, ...)
			table.insert(captured, string.format(fmt, ...))
		end
	end)

	after_each(function()
		launch.ShowErrMsg = origShowErrMsg
	end)

	local function importXML(xmlText)
		local partyTab = build.partyTab
		partyTab.importCodeValid = true
		partyTab.importCodeXML = xmlText
		partyTab.controls.importCodeGo.onClick()
		assert.are.equal(1, #captured)
		return captured[1]
	end

	it("does not show nil when the import code has the wrong root element", function()
		local msg = importXML("<NotPathOfBuilding/>")
		assert.are.equal("^1Error parsing import code: 'PathOfBuilding2' root element missing", msg)
	end)

	it("does not show nil when the import code is not valid XML", function()
		local msg = importXML("<PathOfBuilding2>")
		assert.is_nil(msg:find("'nil'", 1, true))
		assert.truthy(msg:find("^%^1Error loading import code: "))
	end)
end)
