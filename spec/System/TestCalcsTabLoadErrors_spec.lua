describe("TestCalcsTabLoadErrors", function()
	local origShowErrMsg
	local captured

	before_each(function()
		newBuild()
		origShowErrMsg = launch.ShowErrMsg
		captured = { }
		launch.ShowErrMsg = function(self, fmt, ...)
			table.insert(captured, { fmt = fmt, n = select("#", ...), args = { ... } })
		end
	end)

	after_each(function()
		launch.ShowErrMsg = origShowErrMsg
	end)

	local function loadAndCapture(node)
		local aborted = build.calcsTab:Load({ node }, "MyBuild.xml")
		assert.True(aborted)
		assert.are.equal(1, #captured)
		return captured[1]
	end

	it("names the build file when an Input element has no name attribute", function()
		local call = loadAndCapture({ elem = "Input", attrib = { number = "1" } })
		assert.are.equal("MyBuild.xml", call.args[1])
	end)

	it("names the build file when an Input element has no value attribute", function()
		local call = loadAndCapture({ elem = "Input", attrib = { name = "foo" } })
		assert.are.equal("MyBuild.xml", call.args[1])
	end)

	it("names the build file when a Section element has no id attribute", function()
		local call = loadAndCapture({ elem = "Section", attrib = { } })
		assert.are.equal("MyBuild.xml", call.args[1])
	end)

	it("formats the error message with the build file name", function()
		local call = loadAndCapture({ elem = "Input", attrib = { number = "1" } })
		local msg = string.format(call.fmt, unpack(call.args, 1, call.n))
		assert.are.equal("^1Error parsing 'MyBuild.xml': 'Input' element missing name attribute", msg)
	end)
end)
