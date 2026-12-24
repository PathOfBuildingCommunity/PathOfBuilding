-- Action planning and execution tests for RadiusJewelFinder.

local support = LoadModule("../spec/System/RadiusJewelFinderTestSupport.lua")
local occVortex = support.occVortex
local RadiusJewelData = support.RadiusJewelData

describe("RadiusJewelFinder actions #radius-jewel", function()
	local originalOpenConfirmPopup

	before_each(function()
		originalOpenConfirmPopup = main.OpenConfirmPopup
		loadBuildFromXML(occVortex.xml, "OccVortex")
	end)

	after_each(function()
		main.OpenConfirmPopup = originalOpenConfirmPopup
		while main.popups[1] do
			main:ClosePopup()
		end
	end)

	local function findControlIndex(list, needle)
		for index, entry in ipairs(list) do
			local label = type(entry) == "table" and entry.label or entry
			if label == needle then
				return index
			end
		end
	end

	local function findThreadVariant(name)
		for _, variant in ipairs(RadiusJewelData.getThreadOfHopeVariants()) do
			if variant.name == name then
				return variant
			end
		end
	end

	local function findJewelType(name)
		for _, jewelType in ipairs(RadiusJewelData.buildJewelTypes()) do
			if jewelType.name == name then
				return jewelType
			end
		end
	end

	local function findVariant(jewelType, name)
		for _, variant in ipairs(jewelType.variants or { }) do
			if variant.name == name then
				return variant
			end
		end
	end

	local function allocatedNodeIds()
		local ids = { }
		for nodeId in pairs(build.spec.allocNodes) do
			ids[nodeId] = true
		end
		return ids
	end

	local function assertUndoRestores(before, undoCount)
		assert.are.equal(undoCount + 1, #build.itemsTab.undo)
		build.itemsTab:Undo()
		support.assertFinderStateUnchanged(before, assert)
	end
	local function addJewelToSocket(rawText, socketId)
		local item = new("Item"):Item("Rarity: Unique\n" .. rawText)
		item:BuildModList()
		build.itemsTab:AddItem(item, true)
		build.itemsTab.sockets[socketId]:SetSelItemId(item.id)
		build.itemsTab:PopulateSlots()
		return item
	end

	local function addJewelToItems(rawText)
		local item = new("Item"):Item("Rarity: Unique\n" .. rawText)
		item:BuildModList()
		build.itemsTab:AddItem(item, true)
		return item
	end

	local function openThreadResult(sourceSocketId, targetSocketId, sourceVariant, targetVariant)
		local sourceSlot = build.itemsTab.sockets[sourceSocketId]
		local targetSlot = build.itemsTab.sockets[targetSocketId]
		assert.is_not_nil(sourceSlot)
		assert.is_not_nil(targetSlot)
		sourceSlot:SetSelItemId(0)
		targetSlot:SetSelItemId(0)
		local sourceItem = addJewelToSocket(sourceVariant.rawText, sourceSocketId)
		build.itemsTab:ResetUndo()

		local finder = support.makeFinder()
		finder.buildJewelSockets = function()
			return { { id = targetSocketId, label = "Target socket", pathDist = 0 } }
		end
		finder.compute.computeThreadOfHopeSocketImpact = function(_, request)
			return {
				{
					socket = request.sockets[1],
					variant = targetVariant,
					delta = 10,
					baseOutput = { },
					compareOutput = { },
				},
			}, 100
		end

		local popup = finder:Open()
		local threadIndex = findControlIndex(popup.controls.jewelTypeSelect.list, "Thread of Hope")
		assert.is_not_nil(threadIndex)
		popup.controls.jewelTypeSelect.selFunc(threadIndex)
		popup.controls.computeButton:Click()
		while main.onFrameFuncs["RadiusJewelFinderCompute"] do
			runCallback("OnFrame")
		end
		assert.are.equal(1, #popup.controls.resultsList.list)
		return popup, popup.controls.resultsList.list[1], sourceItem
	end

	local function openStandardResult(jewelType, targetSocketId)
		build.itemsTab.sockets[targetSocketId]:SetSelItemId(0)
		build.itemsTab:PopulateSlots()
		build.itemsTab:ResetUndo()
		local finder = support.makeFinder()
		finder.buildJewelSockets = function()
			return { { id = targetSocketId, label = "Free target", pathDist = 0 } }
		end
		finder.compute.computeSocketImpact = function(_, request)
			return {
				{
					socket = request.sockets[1],
					delta = 10,
					baseOutput = { },
					compareOutput = { },
				},
			}, 100
		end
		local popup = finder:Open()
		popup.controls.jewelTypeSelect.selFunc(findControlIndex(popup.controls.jewelTypeSelect.list, jewelType.name))
		popup.controls.computeButton:Click()
		while main.onFrameFuncs["RadiusJewelFinderCompute"] do
			runCallback("OnFrame")
		end
		assert.are.equal(1, #popup.controls.resultsList.list)
		return popup, popup.controls.resultsList.list[1]
	end

	local function openVariantResult(jewelType, variant, sourceSocketId, targetSocketId, replacedRawText)
		local sourceSlot = build.itemsTab.sockets[sourceSocketId]
		local targetSlot = build.itemsTab.sockets[targetSocketId]
		sourceSlot:SetSelItemId(0)
		targetSlot:SetSelItemId(0)
		local sourceItem = addJewelToSocket(variant.rawText, sourceSocketId)
		local replacedItem = replacedRawText and addJewelToSocket(replacedRawText, targetSocketId) or nil
		build.itemsTab:ResetUndo()

		local finder = support.makeFinder()
		finder.buildJewelSockets = function()
			return { { id = targetSocketId, label = "Target socket", pathDist = 0 } }
		end
		finder.compute.computeBestVariantSocketImpact = function(_, request)
			return {
				{
					socket = request.sockets[1],
					variant = variant,
					delta = 10,
					baseOutput = { },
					compareOutput = { },
				},
			}, 100
		end

		local popup = finder:Open()
		popup.controls.jewelTypeSelect.selFunc(findControlIndex(popup.controls.jewelTypeSelect.list, jewelType.name))
		popup.controls.jewelVariantSelect.selFunc(findControlIndex(popup.controls.jewelVariantSelect.list, variant.name))
		popup.controls.computeButton:Click()
		while main.onFrameFuncs["RadiusJewelFinderCompute"] do
			runCallback("OnFrame")
		end
		assert.are.equal(1, #popup.controls.resultsList.list)
		assert.is_not_nil(popup.controls.resultsList.list[1].actionPlan,
			popup.controls.statusLabel.label .. ": " .. tostring(popup.controls.resultsList.list[1].text))
		return popup, popup.controls.resultsList.list[1], sourceItem, replacedItem
	end

	it("equips a new jewel in a free socket without allocating recommended passives", function()
		local jewelType = findJewelType("Might of the Meek")
		local targetSocketId = 33631
		build.itemsTab.sockets[targetSocketId]:SetSelItemId(0)
		build.itemsTab:PopulateSlots()
		build.itemsTab:ResetUndo()
		local before = support.snapshotFinderState()
		local beforeAllocatedNodes = allocatedNodeIds()
		local undoCount = #build.itemsTab.undo
		local finder = support.makeFinder()
		local plan = finder.itemActions:buildPlan({
			socketId = targetSocketId,
			socketLabel = "Free target",
			targetIdentity = jewelType.variantIdentity,
			targetRawText = jewelType.rawText,
		})

		assert.are.equal("equip", plan.kind)
		assert.is_nil(plan.sourceItemId)
		assert.are.equal(jewelType.variantIdentity, plan.targetIdentity)
		assert.are.equal(jewelType.rawText, plan.targetRawText)
		assert.is_true(finder.itemActions:executePlan(plan))
		local equippedId = build.itemsTab.sockets[targetSocketId].selItemId
		assert.is_true(equippedId ~= 0)
		assert.are.equal("Might of the Meek", build.itemsTab.items[equippedId].title)
		assert.are.same(beforeAllocatedNodes, allocatedNodeIds())
		assertUndoRestores(before, undoCount)
	end)

	it("adds a new jewel to the build without changing sockets or passive allocations", function()
		local jewelType = findJewelType("Might of the Meek")
		local targetSocketId = 33631
		build.itemsTab.sockets[targetSocketId]:SetSelItemId(0)
		build.itemsTab:PopulateSlots()
		build.itemsTab:ResetUndo()
		local before = support.snapshotFinderState()
		local beforeAllocatedNodes = allocatedNodeIds()
		local undoCount = #build.itemsTab.undo
		local itemCount = #build.itemsTab.itemOrderList
		local finder = support.makeFinder()
		local plan = finder.itemActions:buildPlan({
			socketId = targetSocketId,
			socketLabel = "Free target",
			targetIdentity = jewelType.variantIdentity,
			targetRawText = jewelType.rawText,
		})

		assert.is_false(plan.targetSocketAllocated)
		assert.is_true(finder.itemActions:executeAddToBuildPlan(plan))
		assert.are.equal(0, build.itemsTab.sockets[targetSocketId].selItemId)
		assert.are.equal(itemCount + 1, #build.itemsTab.itemOrderList)
		local addedItemId = build.itemsTab.itemOrderList[#build.itemsTab.itemOrderList]
		assert.are.equal("Might of the Meek", build.itemsTab.items[addedItemId].title)
		assert.are.same(beforeAllocatedNodes, allocatedNodeIds())
		assertUndoRestores(before, undoCount)
	end)

	it("does not add a duplicate canonical jewel already present in the build", function()
		local jewelType = findJewelType("Might of the Meek")
		local targetSocketId = 33631
		build.itemsTab.sockets[targetSocketId]:SetSelItemId(0)
		local existingItem = addJewelToItems(jewelType.rawText)
		build.itemsTab:ResetUndo()
		local before = support.snapshotFinderState()
		local undoCount = #build.itemsTab.undo
		local finder = support.makeFinder()
		local plan = finder.itemActions:buildPlan({
			socketId = targetSocketId,
			socketLabel = "Free target",
			targetIdentity = jewelType.variantIdentity,
			targetRawText = jewelType.rawText,
		})

		assert.are.equal(existingItem.id, plan.sourceItemId)
		assert.is_false(finder.itemActions:executeAddToBuildPlan(plan))
		assert.are.equal(undoCount, #build.itemsTab.undo)
		support.assertFinderStateUnchanged(before, assert)
	end)

	it("adds a limited jewel variant without moving the equipped variant", function()
		local jewelType = findJewelType("Unnatural Instinct")
		local normalVariant = findVariant(jewelType, "Normal")
		local foulbornVariant
		for _, variant in ipairs(jewelType.variants) do
			if variant.isFoulborn then
				foulbornVariant = variant
				break
			end
		end
		assert.is_not_nil(foulbornVariant)
		local sourceSocketId = 36634
		local targetSocketId = 61419
		build.itemsTab.sockets[sourceSocketId]:SetSelItemId(0)
		build.itemsTab.sockets[targetSocketId]:SetSelItemId(0)
		local sourceItem = addJewelToSocket(normalVariant.rawText, sourceSocketId)
		build.itemsTab:ResetUndo()
		local before = support.snapshotFinderState()
		local undoCount = #build.itemsTab.undo
		local finder = support.makeFinder()
		local plan = finder.itemActions:buildPlan({
			socketId = targetSocketId,
			socketLabel = "Variant target",
			targetIdentity = foulbornVariant.variantIdentity,
			targetRawText = foulbornVariant.rawText,
		})

		assert.are.equal(sourceItem.id, plan.sourceItemId)
		assert.is_false(plan.sourceMatchesTarget)
		assert.is_true(finder.itemActions:executeAddToBuildPlan(plan))
		assert.are.equal(sourceItem.id, build.itemsTab.sockets[sourceSocketId].selItemId)
		assert.are.equal(0, build.itemsTab.sockets[targetSocketId].selItemId)
		local addedItemId = build.itemsTab.itemOrderList[#build.itemsTab.itemOrderList]
		assert.is_true(build.itemsTab.items[addedItemId].foulborn)
		assertUndoRestores(before, undoCount)
	end)
	it("adds from a result without equipping", function()
		local targetSocketId = 33631
		local popup = openStandardResult(findJewelType("Might of the Meek"), targetSocketId)
		local before = support.snapshotFinderState()
		local undoCount = #build.itemsTab.undo

		popup.controls.addToBuildButton:Click()

		assert.are.equal(0, build.itemsTab.sockets[targetSocketId].selItemId)
		assertUndoRestores(before, undoCount)
	end)

	it("preserves socket and undo state until placement is confirmed", function()
		local targetSocketId = 33631
		local popup = openStandardResult(findJewelType("Might of the Meek"), targetSocketId)
		local before = support.snapshotFinderState()
		local undoCount = #build.itemsTab.undo
		local confirmation
		main.OpenConfirmPopup = function(_, _, _, _, onConfirm)
			confirmation = onConfirm
		end

		popup.controls.applyButton:Click()

		assert.are.equal(0, build.itemsTab.sockets[targetSocketId].selItemId)
		assert.are.equal(undoCount, #build.itemsTab.undo)

		confirmation()
		assert.is_true(build.itemsTab.sockets[targetSocketId].selItemId ~= 0)
		assertUndoRestores(before, undoCount)
	end)

	it("treats the exact canonical jewel in the target socket as Equipped", function()
		local jewelType = findJewelType("Might of the Meek")
		local targetSocketId = 33631
		local item = addJewelToSocket(jewelType.rawText, targetSocketId)
		build.itemsTab:ResetUndo()
		local before = support.snapshotFinderState()
		local undoCount = #build.itemsTab.undo
		local finder = support.makeFinder()
		local plan = finder.itemActions:buildPlan({
			socketId = targetSocketId,
			socketLabel = "Exact target",
			targetIdentity = jewelType.variantIdentity,
			targetRawText = jewelType.rawText,
		})

		assert.are.equal("equipped", plan.kind)
		assert.are.equal(item.id, plan.sourceItemId)
		assert.is_false(finder.itemActions:executePlan(plan))
		assert.are.equal(undoCount, #build.itemsTab.undo)
		support.assertFinderStateUnchanged(before, assert)
	end)

	it("replaces an occupied target and restores its exact item state with Undo", function()
		local jewelType = findJewelType("Might of the Meek")
		local targetSocketId = 36634
		local replacedItemId = build.itemsTab.sockets[targetSocketId].selItemId
		local replacedItem = build.itemsTab.items[replacedItemId]
		build.itemsTab:ResetUndo()
		local before = support.snapshotFinderState()
		local undoCount = #build.itemsTab.undo
		local finder = support.makeFinder()
		local plan = finder.itemActions:buildPlan({
			socketId = targetSocketId,
			socketLabel = "Occupied target",
			targetIdentity = jewelType.variantIdentity,
			targetRawText = jewelType.rawText,
		})

		assert.are.equal("replace", plan.kind)
		assert.are.equal(replacedItem.id, plan.replacedTargetId)
		assert.is_true(finder.itemActions:executePlan(plan))
		assert.is_true(build.itemsTab.sockets[targetSocketId].selItemId ~= replacedItemId)
		assert.are.equal(replacedItem, build.itemsTab.items[replacedItemId])
		assertUndoRestores(before, undoCount)
	end)

	it("classifies a different Thread ring in the same socket as Replace", function()
		local variants = RadiusJewelData.getThreadOfHopeVariants()
		assert.is_true(#variants >= 2)
		local popup, row, sourceItem = openThreadResult(36634, 36634, variants[1], variants[2])
		local before = support.snapshotFinderState()
		local undoCount = #build.itemsTab.undo

		assert.are.equal("replace", row.action)
		popup.controls.applyButton:Click()
		local replacementId = build.itemsTab.sockets[36634].selItemId
		assert.is_true(replacementId ~= sourceItem.id)
		assert.are.equal(variants[2].name .. " Ring", build.itemsTab.items[replacementId].variantList[build.itemsTab.items[replacementId].variant])
		assertUndoRestores(before, undoCount)
	end)

	it("does not replace an exact Thread ring or add an undo state", function()
		local variant = RadiusJewelData.getThreadOfHopeVariants()[1]
		local socketId = 36634
		local item = addJewelToSocket(variant.rawText, socketId)
		build.itemsTab:ResetUndo()
		local before = support.snapshotFinderState()
		local undoCount = #build.itemsTab.undo
		local finder = support.makeFinder()
		local plan = finder.itemActions:buildPlan({
			socketId = socketId,
			socketLabel = "Exact target",
			targetIdentity = variant.variantIdentity,
			targetRawText = variant.rawText,
		})

		assert.are.equal("equipped", plan.kind)
		assert.are.equal(item.id, plan.sourceItemId)
		assert.is_false(finder.itemActions:executePlan(plan))
		assert.are.equal(undoCount, #build.itemsTab.undo)
		support.assertFinderStateUnchanged(before, assert)
	end)

	it("moves the exact limited jewel without duplicating it and records one undo state", function()
		local jewelType = findJewelType("Unnatural Instinct")
		local targetVariant
		for _, variant in ipairs(jewelType.variants) do
			if variant.name == "Normal" then
				targetVariant = variant
				break
			end
		end
		assert.is_not_nil(targetVariant)
		local sourceSocketId = 36634
		local targetSocketId = 61419
		local popup, row, sourceItem = openVariantResult(jewelType, targetVariant, sourceSocketId, targetSocketId)
		local before = support.snapshotFinderState()
		local undoCount = #build.itemsTab.undo

		assert.are.equal("move", row.action)
		popup.controls.applyButton:Click()

		assert.are.equal(0, build.itemsTab.sockets[sourceSocketId].selItemId)
		assert.are.equal(sourceItem.id, build.itemsTab.sockets[targetSocketId].selItemId)
		assertUndoRestores(before, undoCount)
	end)

	it("moves a limited jewel while preserving an occupied target for Undo", function()
		local jewelType = findJewelType("Unnatural Instinct")
		local variant = findVariant(jewelType, "Normal")
		local sourceSocketId = 36634
		local targetSocketId = 61419
		local popup, row, sourceItem, replacedItem = openVariantResult(
			jewelType, variant, sourceSocketId, targetSocketId, support.MIGHT_OF_MEEK_RAW_TEXT)
		local before = support.snapshotFinderState()
		local undoCount = #build.itemsTab.undo

		assert.are.equal("move", row.actionPlan.kind)
		assert.are.equal(sourceItem.id, row.actionPlan.sourceItemId)
		assert.are.equal(replacedItem.id, row.actionPlan.replacedTargetId)

		popup.controls.applyButton:Click()
		assert.are.equal(0, build.itemsTab.sockets[sourceSocketId].selItemId)
		assert.are.equal(sourceItem.id, build.itemsTab.sockets[targetSocketId].selItemId)
		assert.are.equal(replacedItem, build.itemsTab.items[replacedItem.id])
		assertUndoRestores(before, undoCount)
	end)

	it("moves an exact jewel stored in an unallocated socket", function()
		local jewelType = findJewelType("Might of the Meek")
		local sourceSocketId = 33631
		local targetSocketId = 61419
		assert.is_nil(build.spec.allocNodes[sourceSocketId])
		build.itemsTab.sockets[sourceSocketId]:SetSelItemId(0)
		build.itemsTab.sockets[targetSocketId]:SetSelItemId(0)
		local sourceItem = addJewelToSocket(jewelType.rawText, sourceSocketId)
		build.itemsTab:ResetUndo()
		local before = support.snapshotFinderState()
		local undoCount = #build.itemsTab.undo
		local finder = support.makeFinder()
		local plan = finder.itemActions:buildPlan({
			socketId = targetSocketId,
			socketLabel = "Allocated target",
			targetIdentity = jewelType.variantIdentity,
			targetRawText = jewelType.rawText,
		})

		assert.are.equal("move", plan.kind)
		assert.are.equal(sourceSocketId, plan.sourceSocketId)
		assert.are.equal(sourceItem.id, plan.sourceItemId)
		assert.is_true(plan.sourceMatchesTarget)
		assert.is_true(finder.itemActions:executePlan(plan))
		assert.are.equal(0, build.itemsTab.sockets[sourceSocketId].selItemId)
		assert.are.equal(sourceItem.id, build.itemsTab.sockets[targetSocketId].selItemId)
		assertUndoRestores(before, undoCount)
	end)

	it("restores an unallocated source socket after consecutive Equip and Move actions", function()
		local jewelType = findJewelType("Unnatural Instinct")
		local variant = findVariant(jewelType, "Normal")
		local sourceSocketId = 33631
		local targetSocketId = 54127
		assert.is_nil(build.spec.allocNodes[sourceSocketId])
		assert.is_nil(build.spec.allocNodes[targetSocketId])
		build.itemsTab.sockets[sourceSocketId]:SetSelItemId(0)
		build.itemsTab.sockets[targetSocketId]:SetSelItemId(0)
		build.itemsTab:ResetUndo()
		local finder = support.makeFinder()
		local equipPlan = finder.itemActions:buildPlan({
			socketId = sourceSocketId,
			socketLabel = "Unallocated source",
			targetIdentity = variant.variantIdentity,
			targetRawText = variant.rawText,
		})

		assert.are.equal("equip", equipPlan.kind)
		assert.is_true(finder.itemActions:executePlan(equipPlan))
		local itemId = build.itemsTab.sockets[sourceSocketId].selItemId
		assert.is_true(itemId ~= 0)
		local movePlan = finder.itemActions:buildPlan({
			socketId = targetSocketId,
			socketLabel = "Unallocated destination",
			targetIdentity = variant.variantIdentity,
			targetRawText = variant.rawText,
		})

		assert.are.equal("move", movePlan.kind)
		assert.is_true(finder.itemActions:executePlan(movePlan))
		assert.are.equal(0, build.itemsTab.sockets[sourceSocketId].selItemId)
		assert.are.equal(itemId, build.itemsTab.sockets[targetSocketId].selItemId)
		assert.are.equal(3, #build.itemsTab.undo)

		build.itemsTab:Undo()
		assert.are.equal(itemId, build.itemsTab.sockets[sourceSocketId].selItemId)
		assert.are.equal(0, build.itemsTab.sockets[targetSocketId].selItemId)
		assert.are.equal(jewelType.name, build.itemsTab.items[itemId].title)
	end)

	it("skips allocated duplicates when an exact jewel is stored in an unallocated socket", function()
		local jewelType = findJewelType("Might of the Meek")
		local allocatedSourceSocketId = 36634
		local storedSourceSocketId = 54127
		local targetSocketId = 61419
		assert.is_not_nil(build.spec.allocNodes[allocatedSourceSocketId])
		assert.is_nil(build.spec.allocNodes[storedSourceSocketId])
		build.itemsTab.sockets[allocatedSourceSocketId]:SetSelItemId(0)
		build.itemsTab.sockets[storedSourceSocketId]:SetSelItemId(0)
		build.itemsTab.sockets[targetSocketId]:SetSelItemId(0)
		addJewelToSocket(jewelType.rawText, allocatedSourceSocketId)
		local storedItem = addJewelToSocket(jewelType.rawText, storedSourceSocketId)
		build.itemsTab:ResetUndo()
		local before = support.snapshotFinderState()
		local undoCount = #build.itemsTab.undo
		local finder = support.makeFinder()
		local plan = finder.itemActions:buildPlan({
			socketId = targetSocketId,
			socketLabel = "Allocated target",
			targetIdentity = jewelType.variantIdentity,
			targetRawText = jewelType.rawText,
		})

		assert.are.equal("move", plan.kind)
		assert.are.equal(storedSourceSocketId, plan.sourceSocketId)
		assert.are.equal(storedItem.id, plan.sourceItemId)
		assert.is_true(finder.itemActions:executePlan(plan))
		assert.are.equal(0, build.itemsTab.sockets[storedSourceSocketId].selItemId)
		assert.are.equal(storedItem.id, build.itemsTab.sockets[targetSocketId].selItemId)
		assertUndoRestores(before, undoCount)
	end)

	it("invalidates an Items source that is socketed after planning", function()
		local jewelType = findJewelType("Might of the Meek")
		local targetSocketId = 33631
		local relocatedSocketId = 36634
		build.itemsTab.sockets[relocatedSocketId]:SetSelItemId(0)
		local sourceItem = addJewelToItems(jewelType.rawText)
		local popup, row = openStandardResult(jewelType, targetSocketId)

		assert.are.equal(sourceItem.id, row.actionPlan.sourceItemId)
		assert.is_nil(row.actionPlan.sourceSocketId)
		build.itemsTab.sockets[relocatedSocketId]:SetSelItemId(sourceItem.id)
		build.itemsTab:PopulateSlots()
		local afterRelocation = support.snapshotFinderState()

		popup.controls.resultsList.OnSelClick(popup.controls.resultsList, 1, row, true)
		support.assertFinderStateUnchanged(afterRelocation, assert)
	end)

	it("rebuilds passive dependencies for a limited variant change in the same socket", function()
		local jewelType = findJewelType("Unnatural Instinct")
		local normalVariant = findVariant(jewelType, "Normal")
		local foulbornVariant
		for _, variant in ipairs(jewelType.variants) do
			if variant.isFoulborn then
				foulbornVariant = variant
				break
			end
		end
		assert.is_not_nil(foulbornVariant)
		local targetSocketId = 36634
		build.itemsTab.sockets[targetSocketId]:SetSelItemId(0)
		local sourceItem = addJewelToSocket(normalVariant.rawText, targetSocketId)
		build.itemsTab:ResetUndo()
		local before = support.snapshotFinderState()
		local undoCount = #build.itemsTab.undo
		local finder = support.makeFinder()
		local plan = finder.itemActions:buildPlan({
			socketId = targetSocketId,
			socketLabel = "Variant target",
			targetIdentity = foulbornVariant.variantIdentity,
			targetRawText = foulbornVariant.rawText,
		})
		local originalBuildClusterJewelGraphs = build.spec.BuildClusterJewelGraphs
		local graphBuildCount = 0
		build.spec.BuildClusterJewelGraphs = function(spec, ...)
			graphBuildCount = graphBuildCount + 1
			return originalBuildClusterJewelGraphs(spec, ...)
		end

		assert.are.equal("replace", plan.kind)
		assert.are.equal(sourceItem.id, plan.sourceItemId)
		assert.is_false(plan.sourceMatchesTarget)
		assert.is_true(finder.itemActions:executePlan(plan))
		assert.are.equal(1, graphBuildCount)
		local replacementItemId = build.itemsTab.sockets[targetSocketId].selItemId
		assert.is_true(replacementItemId ~= sourceItem.id)
		assert.is_nil(build.itemsTab.items[sourceItem.id])
		assert.is_true(build.itemsTab.items[replacementItemId].foulborn)
		assert.are.equal(undoCount + 1, #build.itemsTab.undo)

		build.itemsTab:Undo()
		build.spec.BuildClusterJewelGraphs = originalBuildClusterJewelGraphs
		assert.are.equal(2, graphBuildCount)
		support.assertFinderStateUnchanged(before, assert)
	end)

	it("clears a conflicting limited variant before equipping its replacement", function()
		local jewelType = findJewelType("Unnatural Instinct")
		local normalVariant = findVariant(jewelType, "Normal")
		local foulbornVariant
		for _, variant in ipairs(jewelType.variants) do
			if variant.isFoulborn then
				foulbornVariant = variant
				break
			end
		end
		assert.is_not_nil(foulbornVariant)
		local sourceSocketId = 36634
		local targetSocketId = 61419
		build.itemsTab.sockets[sourceSocketId]:SetSelItemId(0)
		build.itemsTab.sockets[targetSocketId]:SetSelItemId(0)
		local sourceItem = addJewelToSocket(normalVariant.rawText, sourceSocketId)
		build.itemsTab:ResetUndo()
		local before = support.snapshotFinderState()
		local undoCount = #build.itemsTab.undo
		local finder = support.makeFinder()
		local plan = finder.itemActions:buildPlan({
			socketId = targetSocketId,
			socketLabel = "Variant target",
			targetIdentity = foulbornVariant.variantIdentity,
			targetRawText = foulbornVariant.rawText,
		})

		assert.are.equal("move", plan.kind)
		assert.are.equal(sourceItem.id, plan.sourceItemId)
		assert.is_false(plan.sourceMatchesTarget)
		assert.is_true(finder.itemActions:executePlan(plan))
		assert.are.equal(0, build.itemsTab.sockets[sourceSocketId].selItemId)
		local targetItem = build.itemsTab.items[build.itemsTab.sockets[targetSocketId].selItemId]
		assert.is_true(targetItem.foulborn)
		local equipped = finder:findEquippedJewelSockets(jewelType, foulbornVariant)
		assert.are.equal(1, #equipped)
		assertUndoRestores(before, undoCount)
	end)

	local function socketVariantInCopiedTree(sourceSocketId)
		local jewelType = findJewelType("Unnatural Instinct")
		local foulbornVariant
		for _, variant in ipairs(jewelType.variants) do
			if variant.isFoulborn then
				foulbornVariant = variant
				break
			end
		end
		build.itemsTab.sockets[sourceSocketId]:SetSelItemId(0)
		local sourceItem = addJewelToSocket(findVariant(jewelType, "Normal").rawText, sourceSocketId)
		local otherTree = build.treeTab:CopyTree(build.treeTab.activeSpec, "Other tree")
		build.itemsTab:ResetUndo()
		return foulbornVariant, sourceItem, otherTree
	end

	it("keeps a limited variant changed in place socketed in another tree", function()
		local socketId = 36634
		local foulbornVariant, sourceItem, otherTree = socketVariantInCopiedTree(socketId)
		local otherTreeSocketAllocated = otherTree.allocNodes[socketId] ~= nil
		local finder = support.makeFinder()
		local plan = finder.itemActions:buildPlan({
			socketId = socketId,
			socketLabel = "Variant target",
			targetIdentity = foulbornVariant.variantIdentity,
			targetRawText = foulbornVariant.rawText,
		})

		assert.are.equal(sourceItem.id, plan.sourceItemId)
		assert.is_true(finder.itemActions:executePlan(plan))
		local activeItemId = build.itemsTab.sockets[socketId].selItemId
		assert.are_not.equal(sourceItem.id, activeItemId)
		assert.is_true(build.itemsTab.items[activeItemId].foulborn)
		assert.are.equal(sourceItem.id, otherTree.jewels[socketId])
		assert.is_true(build.itemsTab.items[sourceItem.id] == sourceItem)
		assert.are.equal(otherTreeSocketAllocated, otherTree.allocNodes[socketId] ~= nil)
	end)

	it("keeps a limited variant moved to another socket unchanged in another tree", function()
		local sourceSocketId = 36634
		local targetSocketId = 61419
		build.itemsTab.sockets[targetSocketId]:SetSelItemId(0)
		local foulbornVariant, sourceItem, otherTree = socketVariantInCopiedTree(sourceSocketId)
		local finder = support.makeFinder()
		local plan = finder.itemActions:buildPlan({
			socketId = targetSocketId,
			socketLabel = "Variant target",
			targetIdentity = foulbornVariant.variantIdentity,
			targetRawText = foulbornVariant.rawText,
		})

		assert.are.equal("move", plan.kind)
		assert.is_true(finder.itemActions:executePlan(plan))
		assert.are.equal(sourceItem.id, otherTree.jewels[sourceSocketId])
		assert.is_true(build.itemsTab.items[sourceItem.id] == sourceItem)
		assert.is_false(sourceItem.foulborn)
		assert.is_true(build.itemsTab.items[build.itemsTab.sockets[targetSocketId].selItemId].foulborn)
	end)

end)
