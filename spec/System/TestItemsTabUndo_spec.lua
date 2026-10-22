describe("ItemsTab undo", function()
	local function addJewel(raw)
		local jewel = new("Item"):Item(raw or [[
Rarity: RARE
Test Jewel
Crimson Jewel
Implicits: 0
+10 to maximum Life]])
		build.itemsTab:AddItem(jewel, true)
		return jewel
	end

	local function addSpec()
		local spec = new("PassiveSpec"):PassiveSpec(build, latestTreeVersion)
		table.insert(build.treeTab.specList, spec)
		return spec
	end

	before_each(function()
		newBuild()
	end)

	it("puts back a loaded build's jewel when undoing its removal from the socket", function()
		local socketId, socket = next(build.itemsTab.sockets)
		local jewel = addJewel()
		socket:SetSelItemId(jewel.id)
		loadBuildFromXML(build:SaveDB("code"))
		build.itemsTab.sockets[socketId]:SetSelItemId(0)
		build.itemsTab:AddUndoState()

		build.itemsTab:Undo()

		assert.are.equal(jewel.id, build.spec.jewels[socketId])
	end)

	it("restores the sockets of every passive tree, whichever tree is active", function()
		local itemsTab, treeTab = build.itemsTab, build.treeTab
		local firstSpec, secondSpec = build.spec, addSpec()
		local firstSocketId, firstSocket = next(itemsTab.sockets)
		local secondSocketId = next(itemsTab.sockets, firstSocketId)
		local jewel = addJewel()
		itemsTab:ResetUndo()
		firstSocket:SetSelItemId(jewel.id)
		itemsTab:AddUndoState()
		treeTab:SetActiveSpec(2)
		itemsTab.sockets[secondSocketId]:SetSelItemId(jewel.id)
		itemsTab:AddUndoState()
		treeTab:SetActiveSpec(1)

		itemsTab:Undo()
		assert.are_not.equal(jewel.id, secondSpec.jewels[secondSocketId])

		itemsTab:Redo()
		assert.are.equal(jewel.id, firstSpec.jewels[firstSocketId])
		assert.are.equal(jewel.id, secondSpec.jewels[secondSocketId])
	end)

	it("keeps the sockets of a tree created after the undo state, minus removed items", function()
		local itemsTab, treeTab = build.itemsTab, build.treeTab
		local socketId = next(itemsTab.sockets)
		itemsTab:ResetUndo()
		local jewel = addJewel()
		itemsTab:AddUndoState()
		local secondSpec = addSpec()
		treeTab:SetActiveSpec(2)
		itemsTab.sockets[socketId]:SetSelItemId(jewel.id)
		itemsTab:AddUndoState()
		treeTab:SetActiveSpec(1)

		itemsTab:Undo()
		assert.are.equal(jewel.id, secondSpec.jewels[socketId])

		itemsTab:Undo()
		assert.is_nil(itemsTab.items[jewel.id])
		assert.are.equal(0, secondSpec.jewels[socketId])
	end)

	it("redoes Delete All of two leap jewels without rebuilding the tree on a removed item", function()
		local itemsTab, spec = build.itemsTab, build.spec
		local sockets = { }
		for nodeId in pairs(itemsTab.sockets) do
			local node = spec.nodes[nodeId]
			if node and node.pathDist and not node.expansionJewel then
				table.insert(sockets, node)
			end
		end
		table.sort(sockets, function(a, b)
			return a.pathDist < b.pathDist or (a.pathDist == b.pathDist and a.id < b.id)
		end)
		assert.is_not_nil(sockets[2])
		spec:AllocNode(sockets[1])
		spec:AllocNode(sockets[2])
		local leapRaw = [[
Rarity: RARE
Leap Jewel
Crimson Jewel
Radius: Variable
Implicits: 0
Only affects Passives in Large Ring
Passives in Radius can be Allocated without being connected to your Tree]]
		local leapJewel = addJewel(leapRaw)
		itemsTab.sockets[sockets[1].id]:SetSelItemId(leapJewel.id)
		itemsTab.sockets[sockets[2].id]:SetSelItemId(addJewel(leapRaw).id)
		-- A node that only the jewel in the first socket lets you allocate
		local target
		for nodeId in pairs(spec.nodes[sockets[1].id].nodesInRadius[leapJewel.jewelRadiusIndex]) do
			local node = spec.nodes[nodeId]
			if not target and node and node.type == "Normal" and not node.alloc and #node.intuitiveLeapLikesAffecting > 0 then
				local linkedToTree = false
				for _, linked in ipairs(node.linked) do
					linkedToTree = linkedToTree or linked.alloc
				end
				target = not linkedToTree and node or nil
			end
		end
		assert.is_not_nil(target)
		itemsTab:ResetUndo()
		local openConfirmPopup = main.OpenConfirmPopup
		finally(function()
			main.OpenConfirmPopup = openConfirmPopup
		end)
		main.OpenConfirmPopup = function(_, _, _, _, onConfirm)
			onConfirm()
		end
		itemsTab.controls.itemList.controls.deleteAll.onClick()
		itemsTab:Undo()
		spec:AllocNode(spec.nodes[target.id])
		assert.is_true(spec.nodes[target.id].alloc)

		itemsTab:Redo()

		assert.is_false(spec.nodes[target.id].alloc)
	end)
end)
