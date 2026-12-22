-- Run from src with LuaJIT. See docs/powerReport.md for inputs and measurement boundaries.
local input, depth, mode, metric, output = ...
assert(input, "Expected a build XML path, multi, minion or trigger")
depth, mode, metric, output = depth or "3", mode or "steps", metric or "FullDPS", output or "counts"
assert(depth == "All" or (tonumber(depth) and tonumber(depth) > 0 and tonumber(depth) % 1 == 0), "Invalid depth")
assert(mode == "open" or mode == "point" or mode == "steps", "Invalid mode")
assert(output == "counts" or output == "time" or output == "scores", "Invalid output")

if not loadBuildFromXML then
	-- Main would otherwise interpret the first benchmark argument as an import link.
	arg = { [0] = "HeadlessWrapper.lua" }
	package.path = "../runtime/lua/?.lua;../runtime/lua/?/init.lua;" .. package.path
	dofile("HeadlessWrapper.lua")
end
assert(launch.devMode, "Run from a source checkout with its manifest.xml")

local function addGroup(gems)
	build.skillsTab:PasteSocketGroup(gems)
	local groups = build.skillsTab.socketGroupList
	groups[#groups].includeInFullDPS = true
end

if input == "multi" or input == "minion" or input == "trigger" then
	newBuild()
	if input == "multi" then
		addGroup("Fireball 20/0  1")
		addGroup("Arc 20/0  1")
	elseif input == "minion" then
		addGroup("Summon Raging Spirit 20/0  1\nMinion Damage 20/0  1")
	else
		build.itemsTab:CreateDisplayItemFromRaw("Rarity: RARE\nTest Bow\nThicket Bow\nImplicits: 0")
		build.itemsTab:AddDisplayItem()
		addGroup("Frenzy 20/0  1\nManaforged Arrows 20/0  1")
		addGroup("Rain of Arrows 20/0  1")
	end
	build.buildFlag = true
	runCallback("OnFrame")
	assert(build.calcsTab.mainOutput.FullDPS > 0)
else
	local file = assert(io.open(input, "rb"))
	local xml = file:read("*a")
	file:close()
	assert(xml and xml:find("<PathOfBuilding>", 1, true), "Expected an exported Path of Building XML file")
	loadBuildFromXML(xml, "Power Report benchmark")
end

local tab, tree = build.calcsTab, build.treeTab
local list = tree.controls.powerReportList
local stat
for _, entry in ipairs(tree.powerStatList) do
	if entry.stat == metric then
		stat = entry
		break
	end
end
assert(stat, "Unknown Node Power stat")
build.viewMode = "TREE"
tree.controls.treeHeatMap.changeFunc(true)

local baseline, candidates, paths
local function counted(calculate)
	return function(override, ...)
		local nodes = override.addNodes or override.removeNodes
		if nodes then
			candidates = candidates + 1
			local first = next(nodes)
			if first and next(nodes, first) then
				paths = paths + 1
			end
		else
			baseline = baseline + 1
		end
		return calculate(override, ...)
	end
end

if output == "counts" then
	local calculate = tab.miscCalculator[1]
	tab.miscCalculator[1] = counted(calculate)
	local getCalculator = tab.calcs.getFullDPSPowerCalculator
	if getCalculator then
		-- Pass the original fallback so a candidate taking that route is counted once.
		tab.calcs.getFullDPSPowerCalculator = function(b)
			return counted(getCalculator(b, calculate))
		end
	end
	print("action", "baseline", "candidates", "paths", "rows")
elseif output == "time" then
	-- HeadlessWrapper normally keeps the coroutine clock at zero.
	GetTime = function() return os.clock() * 1000 end
	print("action", "ms", "resumes", "rows")
end

local function scores(action)
	local function number(value)
		return string.format("%.10g", value or 0)
	end
	local lines = { }
	for id, node in pairs(build.spec.nodes) do
		if not node.alloc and not tab.mainEnv.grantedPassives[id] then
			local power = node.power
			lines[#lines + 1] = table.concat({ "heat", id, number(math.max(0, power.singleStat or 0)) }, "\t")
			for effect, value in pairs(power.masteryEffects or { }) do
				lines[#lines + 1] = table.concat({ "mastery", id, effect, number(value.singleStat) }, "\t")
			end
		end
	end
	for key, value in pairs(tab.powerMax) do
		lines[#lines + 1] = table.concat({ "max", key, number(value) }, "\t")
	end
	if list.shown then
		for _, row in ipairs(list.list) do
			local path = list.pathScoresReady == false and "pending" or number(row.pathPower)
			lines[#lines + 1] = table.concat({ "row", row.id or "-", row.type, row.name:gsub("%s+", " "), row.pathDist, number(row.power), path }, "\t")
		end
	end
	table.sort(lines)
	for _, line in ipairs(lines) do
		print(action, line)
	end
end

local function measure(action, request)
	baseline, candidates, paths = 0, 0, 0
	local resumes = 0
	local start = GetTime()
	request()
	while tab.powerBuildFlag or tab.powerBuilder do
		tab:BuildPower()
		resumes = resumes + 1
	end
	local elapsed = GetTime() - start
	assert(tab.powerBuilderInitialized, "Power calculation failed")
	if output == "counts" then
		print(action, baseline, candidates, paths, list.shown and #list.list or 0)
	elseif output == "time" then
		print(action, string.format("%.3f", elapsed), resumes, list.shown and #list.list or 0)
	else
		scores(action)
	end
end

local function selectFilter(index)
	local filter = list.controls.filterSelect
	filter.selIndex = index
	filter.selFunc(index, filter.list[index])
end

collectgarbage("collect")
measure(mode == "steps" and "heat" or mode, function()
	tab.nodePowerMaxDepth = tonumber(depth)
	list.shown = mode ~= "steps"
	tree:SetPowerCalc(stat)
	if mode == "point" then
		list:ReSort(5)
	end
end)
if mode == "steps" then
	measure("open", function() tree.controls.powerReport:Click() end)
	assert(list.shown, "Power Report did not open")
	measure("point", function() list:ReSort(5) end)
	measure("allocated", function() selectFilter(3) end)
	measure("clusters", function() selectFilter(2) end)
	measure("back", function() selectFilter(1) end)
	measure("hide", function() list.controls.masteryCheck.changeFunc(false) end)
	measure("repeat", function()
		list.controls.masteryCheck.changeFunc(true)
		tree:SetPowerCalc(stat)
	end)
end
