-- Helper: BFS from class start to find and allocate path to nearest jewel socket
local function allocatePathToSocket(spec)
	local classStart
	for _, node in pairs(spec.allocNodes) do
		if node.type == "ClassStart" then
			classStart = node
			break
		end
	end
	if not classStart then return nil end

	local queue = { classStart }
	local visited = { [classStart.id] = true }
	local parent = { }
	local targetSocket
	local head = 1

	while head <= #queue do
		local current = queue[head]
		head = head + 1

		if current.isJewelSocket then
			targetSocket = current
			break
		end

		for _, linked in ipairs(current.linked) do
			if not visited[linked.id] and linked.type ~= "Mastery" and linked.type ~= "AscendClassStart" then
				visited[linked.id] = true
				parent[linked.id] = current
				queue[#queue + 1] = linked
			end
		end
	end

	if not targetSocket then return nil end

	-- Trace path back and allocate all nodes
	local current = targetSocket
	while current do
		current.alloc = true
		spec.allocNodes[current.id] = current
		current = parent[current.id]
	end

	return targetSocket
end

local function allocatePathToNode(spec, targetNode)
	local classStart
	for _, node in pairs(spec.allocNodes) do
		if node.type == "ClassStart" then
			classStart = node
			break
		end
	end
	if not classStart then return false end

	local queue = { classStart }
	local visited = { [classStart.id] = true }
	local parent = { }
	local head = 1

	while head <= #queue do
		local current = queue[head]
		head = head + 1
		if current.id == targetNode.id then
			break
		end
		for _, linked in ipairs(current.linked) do
			if not visited[linked.id] and linked.type ~= "Mastery" and linked.type ~= "AscendClassStart" then
				visited[linked.id] = true
				parent[linked.id] = current
				queue[#queue + 1] = linked
			end
		end
	end

	if not visited[targetNode.id] then return false end
	local current = targetNode
	while current do
		current.alloc = true
		spec.allocNodes[current.id] = current
		current = parent[current.id]
	end
	return true
end

-- Helper: find allocated non-socket non-keystone nodes in a socket's radius
local function findAllocatedNodesInRadius(spec, socketNode, radiusIndex)
	local result = { }
	local inRadius = socketNode.nodesInRadius and socketNode.nodesInRadius[radiusIndex]
	for nodeId in pairs(inRadius or { }) do
		local node = spec.nodes[nodeId]
		if node and node.alloc and node.type ~= "Socket" and node.type ~= "Keystone"
		and node.type ~= "ClassStart" and node.type ~= "AscendClassStart" then
			result[#result + 1] = node
		end
	end
	return result
end

-- Helper: index in nodesInRadius for a named jewel radius (e.g. "Large").
-- Reads data.jewelRadius rather than hardcoding the index, so the tests stay
-- correct if the radius table is ever reordered.
local function radiusIndexFor(label)
	for index, info in ipairs(data.jewelRadius) do
		if info.label == label then
			return index
		end
	end
end

-- Helper: standard test prelude — allocate a path to the nearest jewel socket,
-- run the build pipeline once, and return the spec + socket.
local function setupAllocatedSocket()
	local spec = build.spec
	local socketNode = allocatePathToSocket(spec)
	spec:BuildAllDependsAndPaths()
	runCallback("OnFrame")
	assert.is_truthy(socketNode, "Should find a jewel socket")
	return spec, socketNode
end

local function setupAllocatedSockets(count)
	local spec = build.spec
	local sockets = { }
	local sortedSockets = { }
	for _, node in pairs(spec.nodes) do
		if node.isJewelSocket then
			sortedSockets[#sortedSockets + 1] = node
		end
	end
	table.sort(sortedSockets, function(a, b)
		return a.id < b.id
	end)
	for _, socketNode in ipairs(sortedSockets) do
		if allocatePathToNode(spec, socketNode) then
			sockets[#sockets + 1] = socketNode
			if #sockets >= count then
				break
			end
		end
	end
	if #sockets < count then
		pending("Could not allocate the requested number of jewel sockets for this tree layout")
		return spec, sockets
	end
	spec:BuildAllDependsAndPaths()
	runCallback("OnFrame")
	return spec, sockets
end

local function rebuildBuild()
	build.buildFlag = true
	runCallback("OnFrame")
end

-- Helper: install an existing item into a jewel socket, bypassing
-- BuildClusterJewelGraphs. Returns the slot.
local function equipJewelInSocket(item, socketNode)
	build.itemsTab:AddItem(item, true)
	build.spec.jewels[socketNode.id] = item.id
	local slot = build.itemsTab.sockets[socketNode.id]
	if slot then
		slot.selItemId = item.id
	end
	return slot
end

-- Helper: minimal Thread of Hope item. Uses "Radius: Variable" + a single
-- variant with "Only affects Passives in Large Ring", which is the real in-game
-- parsing path: the mod sets jewelData.radiusIndex (an annular ring index, not
-- the same as the full-circle index 3 that "Radius: Large" would produce).
local function newThreadOfHope()
	return new("Item"):Item("Rarity: UNIQUE\n" ..
		"Thread of Hope\n" ..
		"Crimson Jewel\n" ..
		"Variant: Large Ring\n" ..
		"Selected Variant: 1\n" ..
		"Radius: Variable\n" ..
		"Implicits: 0\n" ..
		"Only affects Passives in Large Ring\n" ..
		"Passives in Radius can be Allocated without being connected to your Tree\n")
end

local function newCustomLeapJewel(name)
	return new("Item"):Item("Rarity: RARE\n" ..
		name .. "\n" ..
		"Crimson Jewel\n" ..
		"Radius: Variable\n" ..
		"Implicits: 0\n" ..
		"Only affects Passives in Large Ring\n" ..
		"Passives in Radius can be Allocated without being connected to your Tree\n")
end

local function newPlainJewel()
	return new("Item"):Item("Rarity: RARE\n" ..
		"Plain Spark\n" ..
		"Crimson Jewel\n" ..
		"Implicits: 0\n")
end

local function newStatJewel(name, modifier)
	return new("Item"):Item("Rarity: RARE\n" ..
		name .. "\nCrimson Jewel\nImplicits: 0\n" .. modifier .. "\n")
end

local function newSplitPersonality()
	return new("Item"):Item("Rarity: UNIQUE\n" ..
		"Split Personality\n" ..
		"Crimson Jewel\n" ..
		"Implicits: 0\n" ..
		"+5 to Strength\n" ..
		"This Jewel's Socket has 25% increased effect per Allocated Passive Skill between it and your Class' starting location\n")
end

-- Helper: minimal Impossible Escape item. Uses "Radius: Small" and targets
-- a specific keystone. The parser populates both impossibleEscapeKeystone
-- and impossibleEscapeKeystones from the "in Radius of X" mod.
local function newImpossibleEscape(keystoneName)
	return new("Item"):Item("Rarity: UNIQUE\n" ..
		"Impossible Escape\n" ..
		"Viridian Jewel\n" ..
		"Radius: Small\n" ..
		"Implicits: 0\n" ..
		"Passive Skills in Radius of " .. keystoneName .. " can be Allocated without being connected to your Tree\n")
end

-- Helper: equip a Thread of Hope in a socket and return the item.
local function equipThreadOfHope(socketNode)
	local item = newThreadOfHope()
	equipJewelInSocket(item, socketNode)
	return item
end

-- Helper: minimal Lethal Pride item — only the lines the parser needs to
-- populate jewelData.conqueredBy and jewelRadiusIndex. Variants and flavour
-- text are intentionally omitted; the tests exercise behavior, not the parser
-- against the full serialized form.
local function newLethalPride()
	return new("Item"):Item("Rarity: UNIQUE\n" ..
		"Lethal Pride\n" ..
		"Timeless Jewel\n" ..
		"Radius: Large\n" ..
		"Implicits: 0\n" ..
		"Commanded leadership over 10000 warriors under Kaom\n")
end

-- Helper: simulate a Karui Timeless conquest on an allocated node by replacing
-- its modList with a known +100 Life mod. The LUT binary files do not load in
-- the headless test environment, so the real BuildAllDependsAndPaths conquest
-- path cannot run. This must be called *after* runCallback("OnFrame"), or BADP
-- will reset the modList back to the original tree node modList.
local function simulateKaruiConquest(node)
	node.conqueredBy = { id = 10000, conqueror = { id = 1, type = "karui" } }
	node.modList = new("ModList"):ModList()
	node.modList:NewMod("Life", "BASE", 100, "Timeless Jewel")
end

local function overrideNodeWithLife(spec, node, life)
	local override = copyTable(spec.tree.nodes[node.id], true)
	override.id = node.id
	override.dn = node.dn
	override.sd = { "+" .. life .. " to maximum Life" }
	override.modList = new("ModList"):ModList()
	override.modList:NewMod("Life", "BASE", life, "Test")
	spec.hashOverrides[node.id] = override
end

-- Helper: find the first unallocated, non-Mastery, non-Keystone node in a
-- socket's radius that is reachable through an intuitiveLeapLike jewel.
local function findIntuitiveLeapTarget(spec, socketNode, radiusIndex)
	local inRadius = socketNode.nodesInRadius and socketNode.nodesInRadius[radiusIndex]
	for nodeId in pairs(inRadius or { }) do
		local node = spec.nodes[nodeId]
		if node and not node.alloc and #node.intuitiveLeapLikesAffecting > 0
		and node.type ~= "Mastery" and node.type ~= "Keystone" then
			return node
		end
	end
	return nil
end

-- Helper: true iff any tooltip line contains the given needle (literal match).
local function tooltipContains(tooltip, needle)
	for _, line in ipairs(tooltip.lines) do
		if (line.text or ""):find(needle, 1, true) then
			return true
		end
	end
	return false
end

local function tooltipText(tooltip)
	local lines = { }
	for _, line in ipairs(tooltip.lines) do
		if line.text then
			lines[#lines + 1] = line.text
		end
	end
	return table.concat(lines, "\n")
end

local function tooltipContainsNegativeStat(tooltip, label)
	for _, line in ipairs(tooltip.lines) do
		local text = line.text or ""
		if text:find(colorCodes.NEGATIVE, 1, true) and text:find(label, 1, true) then
			return true
		end
	end
	return false
end

local function tooltipContainsPositiveStat(tooltip, label)
	for _, line in ipairs(tooltip.lines) do
		local text = line.text or ""
		if text:find(colorCodes.POSITIVE, 1, true) and text:find(label, 1, true) then
			return true
		end
	end
	return false
end

local function sortedNodeIds(nodeMap)
	local nodeIds = { }
	for nodeId in pairs(nodeMap or { }) do
		nodeIds[#nodeIds + 1] = nodeId
	end
	table.sort(nodeIds)
	return nodeIds
end

local function findLeapOverlapCandidates(spec, radiusIndex)
	local socketList = { }
	for _, node in pairs(spec.nodes) do
		if node.isJewelSocket and node.nodesInRadius and node.nodesInRadius[radiusIndex] then
			socketList[#socketList + 1] = node
		end
	end
	table.sort(socketList, function(a, b)
		return a.id < b.id
	end)

	local candidates = { }
	for i = 1, #socketList - 1 do
		for j = i + 1, #socketList do
			for _, nodeId in ipairs(sortedNodeIds(socketList[i].nodesInRadius[radiusIndex])) do
				if socketList[j].nodesInRadius[radiusIndex][nodeId] then
					local node = spec.nodes[nodeId]
					if node and node.type ~= "Mastery" and node.type ~= "Keystone" and node.type ~= "Socket"
					and node.type ~= "ClassStart" and node.type ~= "AscendClassStart" then
						candidates[#candidates + 1] = {
							socketAId = socketList[i].id,
							socketBId = socketList[j].id,
							targetNodeId = nodeId,
						}
					end
				end
			end
		end
	end
	return candidates
end

-- Busted supplies finally in the test's environment, so pass it from each caller.
local function trackJewelComparisons(slotOnly, finally)
	local specClass = getmetatable(build.spec)
	local originalMethods = { }
	local originalCalculator = build.calcsTab.GetMiscCalculator
	local originalSlotOnly = main.slotOnlyTooltips
	local calls = { calcCalls = 0 }
	finally(function()
		for method, original in pairs(originalMethods) do
			specClass[method] = original
		end
		build.calcsTab.GetMiscCalculator = originalCalculator
		main.slotOnlyTooltips = originalSlotOnly
	end)
	main.slotOnlyTooltips = slotOnly
	build.itemsTab.jewelComparisonOutputCache = nil
	for method, counter in pairs({
		BuildAllDependsAndPaths = "rebuilds",
		BuildSplitPersonalityPath = "splitPersonalityPathCalls",
	}) do
		local original = specClass[method]
		originalMethods[method] = original
		calls[counter] = 0
		specClass[method] = function(self, ...)
			calls[counter] = calls[counter] + 1
			return original(self, ...)
		end
	end
	build.calcsTab.GetMiscCalculator = function(self, ...)
		local calcFunc, calcBase = originalCalculator(self, ...)
		return function(...)
			calls.calcCalls = calls.calcCalls + 1
			return calcFunc(...)
		end, calcBase
	end
	return calls
end

describe("TestRadiusJewelStatDiff", function()
	before_each(function()
		newBuild()
	end)

	teardown(function() end)

	it("Lethal Pride item parses conqueredBy correctly", function()
		local item = newLethalPride()
		build.itemsTab:AddItem(item, true)

		assert.is_truthy(item.jewelData, "Item should have jewelData")
		assert.is_truthy(item.jewelData.conqueredBy, "Item should have conqueredBy")
		assert.are.equals(10000, item.jewelData.conqueredBy.id)
		assert.are.equals("karui", item.jewelData.conqueredBy.conqueror.type)
		assert.is_truthy(item.jewelRadiusIndex, "Item should have jewelRadiusIndex")
	end)

	it("Thread of Hope item parses intuitiveLeapLike correctly", function()
		local item = newThreadOfHope()
		build.itemsTab:AddItem(item, true)

		assert.is_truthy(item.jewelData, "Item should have jewelData")
		assert.is_truthy(item.jewelData.intuitiveLeapLike, "Item should have intuitiveLeapLike")
		assert.is_truthy(item.jewelRadiusIndex, "Item should have jewelRadiusIndex")
	end)

	it("calcFunc removeNodes/addNodes changes output for allocated nodes", function()
		local spec, socketNode = setupAllocatedSocket()

		local nodesInRadius = findAllocatedNodesInRadius(spec, spec.nodes[socketNode.id], radiusIndexFor("Large"))
		assert.is_true(#nodesInRadius > 0, "Should have allocated nodes in radius")

		local calcFunc = build.calcsTab:GetMiscCalculator(build)
		local testNode = nodesInRadius[1]
		local origNode = spec.tree.nodes[testNode.id]

		assert.is_truthy(calcFunc({ removeNodes = { [testNode] = true } }),
			"calcFunc with removeNodes should return output")
		assert.is_truthy(calcFunc({ removeNodes = { [testNode] = true }, addNodes = { [origNode] = true } }),
			"calcFunc with removeNodes+addNodes should return output")
	end)

	it("timeless jewel comparison: removeNodes/addNodes on conquered nodes changes output", function()
		local spec, socketNode = setupAllocatedSocket()

		local nodesInRadius = findAllocatedNodesInRadius(spec, spec.nodes[socketNode.id], radiusIndexFor("Large"))
		assert.is_true(#nodesInRadius > 0, "Should have allocated nodes in radius")

		local conqueredNode = nodesInRadius[1]
		local origNode = spec.tree.nodes[conqueredNode.id]
		simulateKaruiConquest(conqueredNode)
		-- The simulation happens after setup's calculation pass, so refresh the
		-- cached misc calculator before taking the conquered-state snapshot.
		build.calcsTab:BuildOutput()

		-- Snapshot the state including the simulated conquest, then revert
		-- the conquered node back to the original tree node via override.
		local calcFunc, calcBase = build.calcsTab:GetMiscCalculator(build)
		local output = calcFunc({
			removeNodes = { [conqueredNode] = true },
			addNodes = { [origNode] = true },
		})

		assert.are_not.equals(calcBase.Life, output.Life,
			"Reverting conquered node should change Life output")
	end)

	it("Thread of Hope enables allocation of unconnected nodes", function()
		local spec, socketNode = setupAllocatedSocket()

		local item = equipThreadOfHope(socketNode)
		spec:BuildAllDependsAndPaths()
		runCallback("OnFrame")

		local targetNode = findIntuitiveLeapTarget(spec, spec.nodes[socketNode.id], item.jewelRadiusIndex)
		assert.is_truthy(targetNode, "Should find an unallocated node affected by Thread of Hope")

		spec:AllocNode(targetNode)
		spec:BuildAllDependsAndPaths()
		runCallback("OnFrame")

		assert.is_true(targetNode.alloc, "Node should be allocated")
		assert.is_false(targetNode.connectedToStart, "Node should not be connected to start")

		local nodesInLeapRadius = spec:NodesInIntuitiveLeapLikeRadius(spec.nodes[socketNode.id])
		local found = false
		for _, node in ipairs(nodesInLeapRadius) do
			if node.id == targetNode.id then
				found = true
				break
			end
		end
		assert.is_true(found, "NodesInIntuitiveLeapLikeRadius should include the allocated node")
	end)

	it("Thread of Hope removal comparison removes dependent nodes via override", function()
		local spec, socketNode = setupAllocatedSocket()

		local item = equipThreadOfHope(socketNode)
		spec:BuildAllDependsAndPaths()
		runCallback("OnFrame")

		local targetNode = findIntuitiveLeapTarget(spec, spec.nodes[socketNode.id], item.jewelRadiusIndex)
		assert.is_truthy(targetNode, "Should find a node to allocate through Thread of Hope")

		spec:AllocNode(targetNode)
		spec:BuildAllDependsAndPaths()
		runCallback("OnFrame")

		-- Build override like ItemsTab does: remove nodes only reachable through the jewel
		local override = { removeNodes = { } }
		for _, node in ipairs(spec:NodesInIntuitiveLeapLikeRadius(spec.nodes[socketNode.id])) do
			if not node.connectedToStart then
				override.removeNodes[node] = true
			end
		end

		assert.is_truthy(override.removeNodes[spec.nodes[targetNode.id]],
			"Node allocated through Thread of Hope should be in removeNodes")

		local calcFunc = build.calcsTab:GetMiscCalculator(build)
		assert.is_truthy(calcFunc(override), "calcFunc with removeNodes should return output")
	end)

	it("intuitiveLeapLike replacement comparison removes nodes unsupported by the new jewel", function()
		local spec, socketNode = setupAllocatedSocket()

		local leapItem = newCustomLeapJewel("Leap Spark")
		local slot = equipJewelInSocket(leapItem, socketNode)
		spec:BuildAllDependsAndPaths()
		runCallback("OnFrame")

		local targetNode = findIntuitiveLeapTarget(spec, spec.nodes[socketNode.id], leapItem.jewelRadiusIndex)
		assert.is_truthy(targetNode, "Should find a node to allocate through the radius jewel")
		overrideNodeWithLife(spec, targetNode, 100)
		spec:BuildAllDependsAndPaths()
		runCallback("OnFrame")

		targetNode = spec.nodes[targetNode.id]
		spec:AllocNode(targetNode)
		spec:BuildAllDependsAndPaths()
		rebuildBuild()

		assert.is_true(targetNode.alloc, "Node should be allocated")
		assert.is_false(targetNode.connectedToStart, "Node should be supported only by the radius jewel")

		local plainJewel = newPlainJewel()
		build.itemsTab:AddItem(plainJewel, true)
		local tooltip = new("Tooltip"):Tooltip()
		build.itemsTab:AddItemTooltip(tooltip, plainJewel, slot)

		assert.is_true(tooltipContains(tooltip, "Equipping this item in"),
			"Replacing the radius jewel should show the stat loss from unsupported nodes")
		assert.is_true(tooltipContainsNegativeStat(tooltip, "Total Life"),
			"Replacing the radius jewel should remove the life node only supported by that jewel:\n" .. tooltipText(tooltip))
	end)

	it("intuitiveLeapLike removal comparison keeps nodes supported by another radius jewel", function()
		local probeItem = newCustomLeapJewel("Probe Spark")
		build.itemsTab:AddItem(probeItem, true)
		local radiusIndex = probeItem.jewelRadiusIndex
		local candidates = findLeapOverlapCandidates(build.spec, radiusIndex)
		assert.is_true(#candidates > 0, "Should find jewel sockets with overlapping radius")

		local spec, socketA, socketB, targetNodeId
		for _, candidate in ipairs(candidates) do
			newBuild()
			spec = build.spec
			socketA = spec.nodes[candidate.socketAId]
			socketB = spec.nodes[candidate.socketBId]
			assert.is_truthy(socketA, "First overlap socket should exist")
			assert.is_truthy(socketB, "Second overlap socket should exist")
			assert.is_true(allocatePathToNode(spec, socketA), "Should allocate path to first socket")
			assert.is_true(allocatePathToNode(spec, socketB), "Should allocate path to second socket")
			spec:BuildAllDependsAndPaths()
			runCallback("OnFrame")
			if not spec.nodes[candidate.targetNodeId].alloc then
				targetNodeId = candidate.targetNodeId
				break
			end
		end
		assert.is_truthy(targetNodeId, "Should find an overlap target not already allocated by the socket paths")

		local itemA = newCustomLeapJewel("First Leap")
		local slotA = equipJewelInSocket(itemA, socketA)
		local itemB = newCustomLeapJewel("Second Leap")
		equipJewelInSocket(itemB, socketB)
		spec:BuildAllDependsAndPaths()
		runCallback("OnFrame")

		local targetNode = spec.nodes[targetNodeId]
		assert.are.equals(2, #targetNode.intuitiveLeapLikesAffecting,
			"Target node should be supported by both radius jewels")
		overrideNodeWithLife(spec, targetNode, 100)
		spec:BuildAllDependsAndPaths()
		runCallback("OnFrame")

		targetNode = spec.nodes[targetNodeId]
		spec:AllocNode(targetNode)
		spec:BuildAllDependsAndPaths()
		rebuildBuild()

		assert.is_true(targetNode.alloc, "Overlap node should be allocated")
		assert.is_false(targetNode.connectedToStart, "Overlap node should be supported only by radius jewels")
		assert.are.equals(2, #targetNode.intuitiveLeapLikesAffecting,
			"Allocated overlap node should still be supported by both radius jewels")

		local tooltip = new("Tooltip"):Tooltip()
		build.itemsTab:AddItemTooltip(tooltip, itemA, slotA)

		assert.is_false(tooltipContainsNegativeStat(tooltip, "Total Life"),
			"Removing one overlapping radius jewel should not remove the life node still supported by the other:\n" .. tooltipText(tooltip))
	end)

	it("Impossible Escape parses and targets a keystone correctly", function()
		local item = newImpossibleEscape("Iron Reflexes")
		build.itemsTab:AddItem(item, true)

		assert.is_truthy(item.jewelData, "IE should have jewelData")
		assert.is_truthy(item.jewelData.impossibleEscapeKeystone, "IE should have impossibleEscapeKeystone")
		assert.are.equals("iron reflexes", item.jewelData.impossibleEscapeKeystone)
		assert.is_truthy(item.jewelData.impossibleEscapeKeystones, "IE should have impossibleEscapeKeystones")
		assert.is_truthy(item.jewelData.impossibleEscapeKeystones["iron reflexes"],
			"IE should target Iron Reflexes")
	end)

	it("Impossible Escape removal comparison removes dependent nodes via override", function()
		local spec, socketNode = setupAllocatedSocket()

		-- IE works via a keystone's radius, not the socket's radius.
		-- Find a keystone that has unallocated nodes in its radius for the IE's radius index.
		local item = newImpossibleEscape("Iron Reflexes")
		equipJewelInSocket(item, socketNode)
		spec:BuildAllDependsAndPaths()
		runCallback("OnFrame")

		-- IE populates intuitiveLeapLikesAffecting on nodes in the keystone's radius,
		-- not the socket's radius. Search all spec nodes for an affected target.
		local targetNode
		for _, node in pairs(spec.nodes) do
			if not node.alloc and #node.intuitiveLeapLikesAffecting > 0
			and node.type ~= "Mastery" and node.type ~= "Keystone" then
				targetNode = node
				break
			end
		end
		if not targetNode then
			pending("No allocatable node in Impossible Escape radius for this tree layout")
			return
		end

		spec:AllocNode(targetNode)
		spec:BuildAllDependsAndPaths()
		runCallback("OnFrame")

		-- Build override like ItemsTab does
		local override = { removeNodes = { } }
		local nodesToRemove = spec:NodesInIntuitiveLeapLikeRadius(spec.nodes[socketNode.id])
		for _, node in ipairs(nodesToRemove) do
			if not node.connectedToStart then
				override.removeNodes[node] = true
			end
		end

		assert.is_truthy(override.removeNodes[spec.nodes[targetNode.id]],
			"Node allocated through Impossible Escape should be in removeNodes")

		local calcFunc = build.calcsTab:GetMiscCalculator(build)
		assert.is_truthy(calcFunc(override), "calcFunc with removeNodes should return output")
	end)

	it("custom Impossible Escape without a radius or with an unknown keystone does nothing", function()
		local spec, socketNode = setupAllocatedSocket()
		local function customJewel(keystoneName, radiusLine)
			return new("Item"):Item("Rarity: RARE\n" ..
				"Custom Escape\n" ..
				"Cobalt Jewel\n" ..
				(radiusLine or "") ..
				"Implicits: 0\n" ..
				"Passive Skills in radius of " .. keystoneName .. " can be allocated without being connected to your tree\n")
		end

		for _, item in ipairs({
			customJewel("Iron Reflexes"),
			customJewel("Not A Keystone", "Radius: Small\n"),
		}) do
			assert.is_truthy(item.jewelData.impossibleEscapeKeystone)
			equipJewelInSocket(item, socketNode)
			spec:BuildAllDependsAndPaths()
			runCallback("OnFrame")
			assert.are.same({ }, spec:NodesInIntuitiveLeapLikeRadius(spec.nodes[socketNode.id]))
		end
	end)

	it("AddItemTooltip emits a remove-comparison block for an equipped Timeless jewel", function()
		local spec, socketNode = setupAllocatedSocket()

		local item = newLethalPride()
		local slot = equipJewelInSocket(item, socketNode)
		assert.is_truthy(slot, "Should find a slot for the jewel socket")

		local nodesInRadius = findAllocatedNodesInRadius(spec, spec.nodes[socketNode.id], item.jewelRadiusIndex)
		assert.is_true(#nodesInRadius > 0, "Should have allocated nodes in jewel radius")
		simulateKaruiConquest(nodesInRadius[1])

		local tooltip = new("Tooltip"):Tooltip()
		build.itemsTab:AddItemTooltip(tooltip, item, slot)

		assert.is_true(tooltipContains(tooltip, "Removing this item"),
			"tooltip should contain a 'Removing this item' comparison header")
	end)

	it("AddItemTooltip avoids rebuilding unused limited-unique socket comparisons without a target slot", function()
		local spec, sockets = setupAllocatedSockets(2)

		local item = newThreadOfHope()
		item.limit = 1
		equipJewelInSocket(item, sockets[1])
		spec:BuildAllDependsAndPaths()
		runCallback("OnFrame")

		local calls = trackJewelComparisons(main.slotOnlyTooltips, finally)
		local tooltip = new("Tooltip"):Tooltip()
		build.itemsTab:AddItemTooltip(tooltip, item)

		assert.are.equals(1, calls.rebuilds,
			"limited unique radius jewels should rebuild only the same-unique slot that will be displayed")
	end)

	it("AddItemTooltip caches only stored slot-only radius jewel outputs until output changes", function()
		local spec, socketNode = setupAllocatedSocket()

		local item = newCustomLeapJewel("Cached Leap")
		local slot = equipJewelInSocket(item, socketNode)
		local lifeJewel = newStatJewel("Life Spark", "+37 to maximum Life")
		local manaJewel = newStatJewel("Mana Spark", "+83 to maximum Mana")
		build.itemsTab:AddItem(lifeJewel, true)
		build.itemsTab:AddItem(manaJewel, true)
		spec:BuildAllDependsAndPaths()
		runCallback("OnFrame")

		local calls = trackJewelComparisons(true, finally)
		local tooltip = new("Tooltip"):Tooltip()
		build.itemsTab:AddItemTooltip(tooltip, item, slot)
		local firstPassTooltipText = tooltipText(tooltip)
		local firstPassCalcCalls = calls.calcCalls
		assert.is_true(firstPassCalcCalls > 0,
			"slot-only radius jewel hover should calculate its output on first pass")
		tooltip = new("Tooltip"):Tooltip()
		build.itemsTab:AddItemTooltip(tooltip, item, slot)
		assert.are.equals(firstPassTooltipText, tooltipText(tooltip),
			"cached slot-only radius output should preserve tooltip content")
		assert.are.equals(1, calls.rebuilds,
			"slot-only radius jewel hover should reuse its cached comparison output")
		assert.are.equals(firstPassCalcCalls, calls.calcCalls,
			"slot-only radius jewel hover should not recalculate a cached output")

		build.outputRevision = build.outputRevision + 1
		tooltip = new("Tooltip"):Tooltip()
		build.itemsTab:AddItemTooltip(tooltip, item, slot)
		assert.are.equals(2, calls.rebuilds,
			"slot-only radius jewel output cache should reset when output changes")
		assert.is_true(calls.calcCalls > firstPassCalcCalls,
			"slot-only radius jewel comparison should recalculate after output changes")

		local beforeReplacementCalls = calls.calcCalls
		for pass = 1, 2 do
			for _, replacement in ipairs({ { lifeJewel, "Life", "Mana" }, { manaJewel, "Mana", "Life" } }) do
				tooltip = new("Tooltip"):Tooltip()
				build.itemsTab:AddItemTooltip(tooltip, replacement[1], slot)
				-- Stat differences distinguish calculated outputs; raw item text does not.
				assert.is_true(tooltipContainsPositiveStat(tooltip, replacement[2]))
				assert.is_false(tooltipContainsPositiveStat(tooltip, replacement[3]), tooltipText(tooltip))
			end
			assert.are.equals(beforeReplacementCalls + 2, calls.calcCalls,
				pass == 1 and "distinct replacements must calculate distinct outputs"
				or "revisiting either replacement must reuse its own output")
		end

		-- Snapshot entries without deep-copying calculator output tables.
		local cachedOutputs = copyTable(build.itemsTab.jewelComparisonOutputCache.outputs, true)

		local transientJewel = newStatJewel("Transient Mana", "+83 to maximum Mana")
		assert.is_nil(transientJewel.id)
		for pass = 1, 4 do
			-- A copied ID is still transient unless the items table owns this object.
			if pass == 3 then
				transientJewel.id = lifeJewel.id
			end
			local beforeCalcCalls = calls.calcCalls
			tooltip = new("Tooltip"):Tooltip()
			build.itemsTab:AddItemTooltip(tooltip, transientJewel, slot)
			assert.is_true(tooltipContainsPositiveStat(tooltip, "Mana"))
			assert.is_false(tooltipContainsPositiveStat(tooltip, "Life"))
			assert.are.equals(beforeCalcCalls + 1, calls.calcCalls,
				"each transient hover must calculate without reading or populating the cache")
			assert.same(cachedOutputs, build.itemsTab.jewelComparisonOutputCache.outputs,
				"transient comparisons must not change cached outputs")
		end
	end)

	it("AddItemTooltip skips UI path rebuilds for temporary radius jewel specs", function()
		local spec, sockets = setupAllocatedSockets(2)

		local radiusItem = newThreadOfHope()
		local radiusSlot = equipJewelInSocket(radiusItem, sockets[1])
		local splitItem = newSplitPersonality()
		equipJewelInSocket(splitItem, sockets[2])
		spec:BuildAllDependsAndPaths()
		runCallback("OnFrame")

		assert.is_true((spec.nodes[sockets[2].id].distanceToClassStart or 0) > 0,
			"Split Personality socket should have a class-start distance in the base spec")

		local specClass = getmetatable(spec)
		local originalBuildAllDependsAndPaths = specClass.BuildAllDependsAndPaths
		local calls = trackJewelComparisons(true, finally)
		local trackedRebuild = specClass.BuildAllDependsAndPaths
		local calculationOnlySpec
		specClass.BuildAllDependsAndPaths = function(self, calculationOnly, ...)
			local result = trackedRebuild(self, calculationOnly, ...)
			if calculationOnly then
				calculationOnlySpec = self
			end
			return result
		end

		local tooltip = new("Tooltip"):Tooltip()
		build.itemsTab:AddItemTooltip(tooltip, radiusItem, radiusSlot)
		local calculationOnlyTooltipText = tooltipText(tooltip)
		assert.is_truthy(calculationOnlySpec,
			"temporary tooltip specs should use the calculation-only path")
		for _, node in pairs(calculationOnlySpec.nodes) do
			assert.is_nil(node.path, "calculation-only tooltip specs should not retain UI node paths")
			assert.is_nil(node.pathDist, "calculation-only tooltip specs should not retain UI path distances")
		end
		assert.are.equals(0, calls.splitPersonalityPathCalls,
			"calculation-only tooltip specs should not rebuild Split Personality highlight paths")

		build.itemsTab.jewelComparisonOutputCache = nil
		specClass.BuildAllDependsAndPaths = function(self)
			return originalBuildAllDependsAndPaths(self)
		end
		local fullRebuildTooltip = new("Tooltip"):Tooltip()
		build.itemsTab:AddItemTooltip(fullRebuildTooltip, radiusItem, radiusSlot)
		assert.are.equals(calculationOnlyTooltipText, tooltipText(fullRebuildTooltip),
			"calculation-only radius jewel specs should preserve full-rebuild tooltip output")
		assert.is_true(calls.splitPersonalityPathCalls > 0,
			"the full-rebuild comparison should exercise Split Personality highlight paths")
	end)

	it("AddItemTooltip reuses full radius jewel comparison outputs until output changes", function()
		local spec, sockets = setupAllocatedSockets(2)

		local item = newCustomLeapJewel("Cached Full Leap")
		local slot = equipJewelInSocket(item, sockets[1])
		spec:BuildAllDependsAndPaths()
		runCallback("OnFrame")

		local calls = trackJewelComparisons(false, finally)
		local tooltip = new("Tooltip"):Tooltip()
		build.itemsTab:AddItemTooltip(tooltip, item, slot)
		local firstPassCalcCalls = calls.calcCalls
		local firstPassTooltipText = tooltipText(tooltip)
		assert.is_true(firstPassCalcCalls > 0,
			"full radius jewel tooltip should calculate outputs on first pass")

		tooltip = new("Tooltip"):Tooltip()
		build.itemsTab:AddItemTooltip(tooltip, item, slot)
		assert.are.equals(firstPassTooltipText, tooltipText(tooltip),
			"cached radius outputs should preserve tooltip content")
		local secondPassCalcCalls = calls.calcCalls - firstPassCalcCalls
		assert.is_true(secondPassCalcCalls < firstPassCalcCalls,
			"full radius jewel tooltip should reuse cached radius outputs on second pass")

		build.outputRevision = build.outputRevision + 1
		local beforeInvalidationCalcCalls = calls.calcCalls
		tooltip = new("Tooltip"):Tooltip()
		build.itemsTab:AddItemTooltip(tooltip, item, slot)
		assert.is_true(calls.calcCalls - beforeInvalidationCalcCalls > secondPassCalcCalls,
			"full radius jewel output cache should reset when output changes")
	end)

end)
