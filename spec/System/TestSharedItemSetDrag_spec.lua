describe("SharedItemSetListControl drag and drop", function()
	local savedSharedList

	before_each(function()
		newBuild()
		savedSharedList = main.sharedItemSetList
		main.sharedItemSetList = {
			{ title = "Shared A", slots = { } },
			{ title = "Shared B", slots = { } },
		}
	end)

	after_each(function()
		main.sharedItemSetList = savedSharedList
	end)

	it("inserts a dropped build item set at the drop position", function()
		local itemsTab = build.itemsTab
		local setList = new("ItemSetListControl"):ItemSetListControl(nil, { -155, 50, 300, 200 }, itemsTab)
		local sharedList = new("SharedItemSetListControl"):SharedItemSetListControl(nil, { 155, 50, 300, 200 }, itemsTab)
		assert.are.equal(main.sharedItemSetList, sharedList.list)

		local itemSet = itemsTab.activeItemSet
		itemSet.title = "Dropped Set"

		sharedList.selDragIndex = 1
		sharedList:ReceiveDrag("ItemList", itemSet, setList)

		assert.are.equal(3, #sharedList.list)
		assert.are.equal("Dropped Set", sharedList.list[1].title)
	end)

	it("inserts a dropped shared item set at the drop position in the build list", function()
		local itemsTab = build.itemsTab
		local setList = new("ItemSetListControl"):ItemSetListControl(nil, { -155, 50, 300, 200 }, itemsTab)
		local sharedList = new("SharedItemSetListControl"):SharedItemSetListControl(nil, { 155, 50, 300, 200 }, itemsTab)

		setList.selDragIndex = 1
		setList:ReceiveDrag("SharedItemList", { title = "From Shared", slots = { } }, sharedList)

		assert.are.equal("From Shared", itemsTab.itemSets[setList.list[1]].title)
	end)
end)
