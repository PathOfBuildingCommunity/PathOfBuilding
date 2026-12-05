-- Path of Building
--
-- Module: Trade Query
-- Provides PoB Trader pane for interacting with PoE Trade
--


local dkjson = require "dkjson"
local itemSlotHelper = require("Modules.ItemSlotHelper")
local tradeHelpers = require("Classes.TradeHelpers")

local get_time = os.time
local t_insert = table.insert
local t_remove = table.remove
local t_sort = table.sort
local m_max = math.max
local m_min = math.min
local m_ceil = math.ceil
local s_format = string.format

local baseSlots = { "Weapon 1", "Weapon 2", "Weapon 1 Swap", "Weapon 2 Swap", "Helmet", "Body Armour", "Gloves", "Boots", "Amulet", "Ring 1", "Ring 2", "Ring 3", "Belt", "Flask 1", "Flask 2", "Flask 3", "Flask 4", "Flask 5" }

---@class TradeQuery
local TradeQueryClass = newClass("TradeQuery")

---@param itemsTab ItemsTab
function TradeQueryClass:TradeQuery(itemsTab)
	self.itemsTab = itemsTab
	self.itemsTab.leagueDropList = { }
	self.totalPrice = { }
	self.controls = { }
	-- table of price results index by slot and number of fetched results
	self.resultTbl = { }
	self.sortedResultTbl = { }
	self.itemIndexTbl = { }
	-- tooltip acceleration tables
	self.onlyWeightedBaseOutput = { }
	self.lastComparedWeightList = { }

	-- default set of trade item sort selection
	---@type TradeQuerySlotTable[]
	self.slotTables = { }
	self.pbItemSortSelectionIndex = 1
	-- for each realm and league, a table of values of each currency in div
	--- @type table<string, table<string, table<string, number>>>
	self.pbCurrencyConversion = {}
	self.lastCurrencyFileTime = { }
	self.pbFileTimestampDiff = { }
	self.pbRealm = ""
	self.pbRealmIndex = 1
	self.pbLeagueIndex = 1
	-- table holding all realm/league pairs. (allLeagues[realm] = [league.id,...])
	self.allLeagues = {}
	-- realm id-text table to pair realm name with API parameter
	self.realmIds = {
		["PC"] = "pc",
		["Xbox"] = "xbox",
		["Sony"] = "sony"
	}
	--- @type integer?
	self.backoffFinish = nil
	-- last query for each row
	self.lastQueries = {}
	-- Result evaluation is resumed one calculation at a time so expensive
	-- build comparisons never monopolise the UI thread after a fetch.
	self.resultEvaluationContexts = {}
	self.resultEvaluationQueue = {}
	self.resultEvaluationQueued = {}
	-- Identity tokens keep network fetches separate from result evaluation and
	-- prevent an older response from replacing a newer search.
	self.resultFetchContexts = {}

	self.tradeQueryRequests = new("TradeQueryRequests"):TradeQueryRequests()
	if not main.api then
		main.api = new("PoEAPI"):PoEAPI(main.lastToken, main.lastRefreshToken, main.tokenExpiry)
	end

	self.hostName = "https://www.pathofexile.com/"
	-- www. optional
	self.hostNamePattern = "h?t?t?p?s?:?/?/?w?w?w?%.?pathofexile%.com/"
	return self
end



-- Method to pull down and interpret available leagues from PoE
function TradeQueryClass:PullLeagueList()
	launch:DownloadPage(
		self.hostName .. "api/leagues?type=main&compact=1",
		function(response, errMsg)
			if errMsg then
				self:SetNotice(self.controls.pbNotice, "Error: " .. tostring(errMsg))
				return "POE ERROR", "Error: "..errMsg
			else
				local json_data = dkjson.decode(response.body)
				if not json_data then
					self:SetNotice(self.controls.pbNotice, "Failed to Get PoE League List response")
					return
				end
				table.sort(json_data, function(a, b)
					if a.endAt == nil then return false end
					if b.endAt == nil then return true end
					return a.id < b.id
				end)
				self.itemsTab.leagueDropList = {}
				for _, league_data in pairs(json_data) do
					if not league_data.id:find("SSF") then
						t_insert(self.itemsTab.leagueDropList,league_data.id)
					end
				end
				self.controls.league:SetList(self.itemsTab.leagueDropList)
				self.controls.league.selIndex = 1
				self.pbLeague = self.itemsTab.leagueDropList[self.controls.league.selIndex]
			end
		end)
end

--- @param currencyId string
--- @param amount integer
--- @return number?
function TradeQueryClass:ConvertCurrencyToDivs(currencyId, amount)
	local map = self.pbCurrencyConversion[self.pbRealm] and self.pbCurrencyConversion[self.pbRealm][self.pbLeague]
	if map and map[currencyId] then
		return amount * map[currencyId]
	end
end

local generalCurrencies = {
	["Metadata/Items/Currency/CurrencyModValues"] = true,
	["Metadata/Items/Currency/CurrencyRerollRare"] = true
}

-- Method to pull down and interpret the Currency Exchange JSON endpoint data
function TradeQueryClass:PullCXData()
	local realm = self.pbRealm
	if realm == "" then
		return
	end
	local now = get_time()
	-- Limit Currency Conversion request to 1 per hour
	if self.pbCurrencyConversion[realm] and ((now - self.pbCurrencyConversion[realm].timestamp) < 61 * 60) then
		return
	end

	-- download json containing short names for each item id
	launch:DownloadPage("https://www.pathofexile.com/api/trade/data/static", function(response, errMsg)
		if errMsg then
			self:SetNotice(self.controls.pbNotice, "Error: " .. tostring(errMsg))
			return
		end

		local static = dkjson.decode(response.body)
		if not static then
			self:SetNotice(self.controls.pbNotice, "Could not decode static trade data")
			return
		end
		local url = "https://web.poecdn.com/api/currency-exchange"
		if realm ~= "pc" then
			url = url .. "/" .. realm
		end
		local hourSeconds = 60 * 60
		url = url .. "/" .. ((math.floor(now / hourSeconds) - 1) * hourSeconds)
		launch:DownloadPage(url, function(response, errMsg)
			if errMsg then
				self:SetNotice(self.controls.pbNotice, "Error: " .. tostring(errMsg))
				return
			end
			local json = dkjson.decode(response.body)
			if not json then
				self:SetNotice(self.controls.pbNotice, "Malformed CX API response")
				return
			end

			if json.error then
				self:SetNotice(self.controls.pbNotice, "CX error: " .. json.error.message)
				return
			end
			local success, result = pcall(function()
				-- short currency names for each base item type id
				local currencyNames = {}
				local currencyIdMap = {}
				for id, name in pairs(require("Data.CurrencyNames")) do
					currencyIdMap[name] = id
				end
				for _, entry in ipairs(static.result[1].entries) do
					if entry.id ~= "sep" then
						local itemID = currencyIdMap[entry.text]
						-- Not every bulk trade item is exported as currency.
						if itemID then
							currencyNames[itemID] = entry.id
						end
					end
				end

				local out = {}
				for _, entry in ipairs(json.markets) do
					local league = entry.league
					if not out[league] then
						out[league] = {}
					end
					local leagueOut = out[league]

					-- Base type IDs are in the form Metadata/Items/.../CurrencyModValues.
					local fromID = entry.market_pair[1]
					local toID = entry.market_pair[2]

					-- Normalize entries to price each currency in chaos or divines.
					if generalCurrencies[fromID] and toID ~= "Metadata/Items/Currency/CurrencyModValues" then
						fromID, toID = toID, fromID
					end

					local fromShort = currencyNames[fromID]
					local toShort = currencyNames[toID]
					if not fromShort or not generalCurrencies[toID] or entry.lowest_ratio[fromID] == 0 then
						goto CXContinue
					end

					local newEntry = {
						currency = toShort,
						price = entry.lowest_ratio[toID] / entry.lowest_ratio[fromID],
						stock = entry.highest_stock[fromID]
					}
					-- Only keep the most popular option.
					if not leagueOut[fromShort] or leagueOut[fromShort].stock < newEntry.stock then
						leagueOut[fromShort] = newEntry
					end
					::CXContinue::
				end

				-- Convert any chaos prices to divine equivalent prices.
				for leagueName, leagueEntries in pairs(out) do
					for from, to in pairs(leagueEntries) do
						if to.currency ~= "divine" then
							local divEntry = leagueEntries[to.currency]
							if not divEntry then
								leagueEntries[from] = nil
							else
								leagueEntries[from] = divEntry.price * to.price
							end
						end
					end
					for from, to in pairs(leagueEntries) do
						if type(to) == "table" then
							leagueEntries[from] = to.price
						end
					end
					if not next(leagueEntries) then
						out[leagueName] = nil
					else
						leagueEntries.divine = 1
					end
				end

				return out
			end)
			if not success then
				self:SetNotice(self.controls.pbNotice, "Failed to process CX response")
				ConPrintf("CX error: %s", result)
				return
			end
			result.timestamp = now
			self.pbCurrencyConversion[realm] = result
		end)
	end)
end

local function initStatSortSelectionList(list)
	t_insert(list,  {
		label = "Full DPS",
		stat = "FullDPS",
		weightMult = 1.0,
	})
	t_insert(list,  {
		label = "Effective Hit Pool",
		stat = "TotalEHP",
		weightMult = 0.5,
	})
end

-- we do not want to overwrite previous list if the new list is the default, e.g. hitting reset multiple times in a row
local function isSameAsDefaultList(list)
	return list and #list == 2
		and list[1].stat == "FullDPS" and list[1].weightMult == 1.0
		and list[2].stat == "TotalEHP" and list[2].weightMult == 0.5
end

-- Opens the item pricing popup
function TradeQueryClass:PriceItem()
	self.tradeQueryGenerator = new("TradeQueryGenerator"):TradeQueryGenerator(self)
	main.onFrameFuncs["TradeQueryGenerator"] = function()
		self.tradeQueryGenerator:OnFrame()
	end

	-- Set main Price Builder pane height and width
	local row_height = 20
	local row_vertical_padding = 4
	local top_pane_alignment_ref = nil
	local pane_margins_horizontal = 16
	local pane_margins_vertical = 16

	local newItemList = { }
	for index, itemSetId in ipairs(self.itemsTab.itemSetOrderList) do
		local itemSet = self.itemsTab.itemSets[itemSetId]
		t_insert(newItemList, itemSet.title or "Default")
	end
	self.controls.setSelect = new("DropDownControl"):DropDownControl({"TOPLEFT", nil, "TOPLEFT"}, {pane_margins_horizontal, pane_margins_vertical, 188, row_height}, newItemList, function(index, value)
		self.itemsTab:SetActiveItemSet(self.itemsTab.itemSetOrderList[index])
		self.itemsTab:AddUndoState()
	end)
	self.controls.setSelect.enableDroppedWidth = true
	self.controls.setSelect.enabled = function()
		return #self.itemsTab.itemSetOrderList > 1
	end

	self.loginStatus = function()
		if main.api.authToken then
			self.clickTime = nil
			return "Authenticated"
		elseif self.clickTime then
			local left = m_max(0,(self.clickTime + 60) - os.time())
			if left == 0 then
				self.clickTime = nil
				return "Not authenticated"
			else
				return "Logging in... (" .. left .. ")"
			end
		else
			return colorCodes.WARNING.."Not authenticated"
		end
	end

	if main.api.authToken then
		main.api:ValidateAuth(function(valid)
			if valid then
				return
			else
				main.api:ResetDetails()
			end
		end)
	end
	self.controls.tradeAuthButton = new("ButtonControl"):ButtonControl({"TOPLEFT", self.controls.setSelect, "TOPLEFT"}, {0, row_height + row_vertical_padding, 188, row_height}, self.loginStatus, function()
		-- LOGIN
		if not main.api.authToken then
			main.api:FetchAuthToken(function()
				if main.api.authToken then
					self.loginStatus = "Authenticated"

					main.lastToken = main.api.authToken
					main.lastRefreshToken = main.api.refreshToken
					main.tokenExpiry = main.api.tokenExpiry
					main:SaveSettings()

					TradeQueryClass:SetNotice(self.controls.pbNotice, "")
				else
					self.loginStatus = colorCodes.WARNING.."Not authenticated"
				end
			end)
			self.clickTime = os.time()
		-- LOGOUT
		else
			main.lastToken = nil
			main.api.authToken = nil
			main.lastRefreshToken = nil
			main.api.refreshToken = nil
			main.tokenExpiry = nil
			main.api.tokenExpiry = nil
			main:SaveSettings()
		end
	end)
	self.controls.tradeAuthButton.tooltipText = [[
The Trader feature supports two modes of operation depending on the authorization availability.
You can click this button to authorize PoB by logging in.

^2Session Mode^7
- Requires authorization on pathofexile.com.
- You can search, compare, and quickly import items without leaving Path of Building.
- You can select an item and search it directly.
- You can generate and perform searches for the private leagues you are participating.

^xFF9922No Session Mode^7
- Doesn't require authorization.
- You cannot search and compare items in Path of Building.
- You can generate weighted search URLs but have to visit the trade site and manually import items.
- You can only generate weighted searches for public leagues. (Generated searches can be modified
on trade site to work on other leagues and realms)]]

	-- Buyout selection
	self.tradeTypes = {
		"Instant buyout",
		"Instant buyout and in person",
		"In person (online in league)",
		"In person (online)",
		"Any (includes offline)"
	}

	self.controls.tradeTypeSelection = new("DropDownControl"):DropDownControl({ "TOPLEFT", self.controls.tradeAuthButton, "BOTTOMLEFT" },
		{ 0, row_vertical_padding, 188, row_height }, self.tradeTypes, function(index, value)
			self.tradeTypeIndex = index
		end)
	-- remember previous choice
	self.controls.tradeTypeSelection:SetSel(self.tradeTypeIndex or 1)

	-- Fetches Box
	self.maxFetchPerSearchDefault = 2
	self.controls.fetchCountEdit = new("EditControl"):EditControl({"TOPRIGHT", nil, "TOPRIGHT"}, {-12, 19, 150, row_height}, "", "Fetch Pages", "%D", 3, function(buf)
		self.maxFetchPages = m_min(m_max(tonumber(buf) or self.maxFetchPerSearchDefault, 1), 10)
		self.tradeQueryRequests.maxFetchPerSearch = 10 * self.maxFetchPages
		self.controls.fetchCountEdit.focusValue = self.maxFetchPages
	end)
	self.controls.fetchCountEdit.focusValue = self.maxFetchPerSearchDefault
	self.tradeQueryRequests.maxFetchPerSearch = 10 * self.maxFetchPerSearchDefault
	self.controls.fetchCountEdit:SetText(tostring(self.maxFetchPages or self.maxFetchPerSearchDefault))
	function self.controls.fetchCountEdit:OnFocusLost()
		self:SetText(tostring(self.focusValue))
	end
	self.controls.fetchCountEdit.tooltipFunc = function(tooltip)
		tooltip:Clear()
		tooltip:AddLine(16, "Specify maximum number of item pages to retrieve per search from PoE Trade.")
		tooltip:AddLine(16, "Each page fetches up to 10 items.")
		tooltip:AddLine(16, "Acceptable Range is: 1 to 10")
	end

	-- Stat sort popup button
	-- if the list is nil or empty, set default sorting, otherwise keep whatever was loaded from xml
	if not self.statSortSelectionList or (#self.statSortSelectionList) == 0 then
		self.statSortSelectionList = { }
		initStatSortSelectionList(self.statSortSelectionList)
	end
	self.controls.StatWeightMultipliersButton = new("ButtonControl"):ButtonControl({"TOPRIGHT", self.controls.fetchCountEdit, "BOTTOMRIGHT"}, {0, row_vertical_padding, 150, row_height}, "^7Adjust search weights", function()
		self.itemsTab.modFlag = true
		self:SetStatWeights()
	end)
	self.controls.StatWeightMultipliersButton.tooltipFunc = function(tooltip)
		tooltip:Clear()
		tooltip:AddLine(16, "Sorts the weights by the stats selected multiplied by a value")
		tooltip:AddLine(16, "Currently sorting by:")
		for _, stat in ipairs(self.statSortSelectionList) do
			tooltip:AddLine(16, s_format("%s: %.2f", stat.label, stat.weightMult))
		end
	end
	self.sortModes = {
		StatValue = "(Highest) Stat Value",
		StatValuePrice = "Stat Value / Price",
		Price = "(Lowest) Price",
		Weight = "(Highest) Weighted Sum",
	}
	-- Item sort dropdown
	self.itemSortSelectionList = {
		self.sortModes.StatValue,
		self.sortModes.StatValuePrice,
		self.sortModes.Price,
		self.sortModes.Weight,
	}
	self.controls.itemSortSelection = new("DropDownControl"):DropDownControl({"TOPRIGHT", self.controls.StatWeightMultipliersButton, "TOPLEFT"}, {-8, 0, 170, row_height}, self.itemSortSelectionList, function(index, value)
		self.pbItemSortSelectionIndex = index
		for row_idx, _ in pairs(self.resultTbl) do
			if not self.resultFetchContexts[row_idx] then
				self:StartResultEvaluation(row_idx)
			end
		end
	end)
	self.controls.itemSortSelection.tooltipText =
[[Weighted Sum searches will always sort using descending weighted sum
Additional post filtering options can be done these include:
Highest Stat Value - Sort from highest to lowest Stat Value change of equipping item
Highest Stat Value / Price - Sorts from highest to lowest by estimated Stat Value per currency
Lowest Price - Sorts from lowest to highest price of retrieved items
Highest Weight - Displays the order retrieved from trade]]
	-- avoid calling selFunc to avoid updating controls before they are initialised
	self.controls.itemSortSelection:SetSel(self.pbItemSortSelectionIndex, true)
	self.controls.itemSortSelectionLabel = new("LabelControl"):LabelControl({"TOPRIGHT", self.controls.itemSortSelection, "TOPLEFT"}, {-4, 0, 56, 16}, "^7Sort By:")

	-- Realm selection
	self.controls.realmLabel = new("LabelControl"):LabelControl({"LEFT", self.controls.setSelect, "RIGHT"}, {18, 0, 20, row_height - 4}, "^7Realm:")
	self.controls.realm = new("DropDownControl"):DropDownControl({"LEFT", self.controls.realmLabel, "RIGHT"}, {6, 0, 150, row_height}, self.realmDropList, function(index, value)
		self.pbRealmIndex = index
		if self.pbRealm ~= self.realmIds[value] then
			self.pbRealm = self.realmIds[value]
			self:PullCXData()
		end
		local function setLeagueDropList()
			self.itemsTab.leagueDropList = copyTable(self.allLeagues[self.pbRealm])
			self.controls.league:SetList(self.itemsTab.leagueDropList)
			-- invalidate selIndex to trigger select function call in the SetSel
			self.controls.league.selIndex = nil
			self.controls.league:SetSel(self.pbLeagueIndex)
		end
		if self.allLeagues[self.pbRealm] then
			setLeagueDropList()
		else
			self.tradeQueryRequests:FetchLeagues(self.pbRealm, function(leagues, errMsg)
				if errMsg then
					self:SetNotice(self.controls.pbNotice, "Error while fetching league list: "..errMsg)
					return
				end
				local sorted_leagues = { }
				for _, league in ipairs(leagues) do
					if league ~= "Standard" and  league ~= "Ruthless" and league ~= "Hardcore" and league ~= "Hardcore Ruthless" then
						t_insert(sorted_leagues, league)
					end
				end
				t_insert(sorted_leagues, "Standard")
				t_insert(sorted_leagues, "Hardcore")
				t_insert(sorted_leagues, "Ruthless")
				t_insert(sorted_leagues, "Hardcore Ruthless")
				self.allLeagues[self.pbRealm] = sorted_leagues
				setLeagueDropList()
			end)
		end
	end)
	self.controls.realm:SetSel(self.pbRealmIndex)
	self.controls.realm.enabled = function()
		return #self.controls.realm.list > 1
	end

	-- League selection
	self.controls.leagueLabel = new("LabelControl"):LabelControl({"TOPRIGHT", self.controls.realmLabel, "TOPRIGHT"}, {0, row_height + row_vertical_padding, 20, row_height - 4}, "^7League:")
	self.controls.league = new("DropDownControl"):DropDownControl({"LEFT", self.controls.leagueLabel, "RIGHT"}, {6, 0, 150, row_height}, self.itemsTab.leagueDropList, function(index, value)
		self.pbLeagueIndex = index
		self.pbLeague = value
	end)
	self.controls.league:SetSel(self.pbLeagueIndex)
	self.controls.league.enabled = function()
		return #self.controls.league.list > 1
	end

	if self.pbRealm == "" then
		self:UpdateRealms()
	end

	local activeAbyssalSockets = {
		["Weapon 1"] = { }, ["Weapon 2"] = { }, ["Helmet"] = { }, ["Body Armour"] = { }, ["Gloves"] = { }, ["Boots"] = { }, ["Belt"] = { },
	}
	-- loop all slots, set any active abyssal sockets
	for index, slot in pairs(self.itemsTab.slots) do
		if index:find("Abyssal") and slot.shown() then
			t_insert(activeAbyssalSockets[slot.parentSlot.slotName], slot)
		end
	end
	for _, abyssal in pairs(activeAbyssalSockets) do -- sort Abyssal #1 > Abyssal #2 etc
		t_sort(abyssal, function(a, b)
			return a.label < b.label
		end)
	end

	-- Individual slot rows
	---@class TradeQuerySlotTable
	---@field slotName string Display name of the row, also the slot name for regular slots
	---@field fullName string? Actual slot name for abyssal sockets, where slotName is the shortened label
	---@field nodeId number? Passive tree node id for jewel socket rows
	---@field unique boolean? Row targets a specific unique instead of a slot
	---@field alreadyCorrupted boolean? The targeted unique only drops corrupted
	---@field selectedJewelNodeId number? Jewel socket the unique row searches for
	---@field selectedSlotName string? A slot name which was selected in the TradeQueryGenerator popup

	---@type TradeQuerySlotTable[]
	local slotTables = {}
	for _, slotName in ipairs(baseSlots) do
		if self.itemsTab.slots[slotName].shown() then
			t_insert(slotTables, { slotName = slotName })
		end
		-- add abyssal sockets to slotTables if exist for this slot
		if activeAbyssalSockets[slotName] then
			for _, abyssalSocket in pairs(activeAbyssalSockets[slotName]) do
				t_insert(slotTables, { slotName = abyssalSocket.label, fullName = abyssalSocket.slotName }) -- actual slotName doesn't fit/excessive in slotName on popup but is needed for exact matching later
			end
		end
	end
	local activeSocketList = { }
	for nodeId, slot in pairs(self.itemsTab.sockets) do
		if not slot.inactive then
			t_insert(activeSocketList, nodeId)
		end
	end
	table.sort(activeSocketList)
	local activeUniqueJewelSocket
	for _, nodeId in ipairs(activeSocketList) do
		if not activeUniqueJewelSocket and not self.itemsTab.build.spec.nodes[nodeId].containJewelSocket then
			activeUniqueJewelSocket = nodeId
		end
		t_insert(slotTables, { slotName = self.itemsTab.sockets[nodeId].label, nodeId = nodeId })
	end

	self.controls.sectionAnchor = new("LabelControl"):LabelControl({"LEFT", self.controls.tradeTypeSelection, "LEFT"}, {0, row_vertical_padding, 0, 0}, "")
	top_pane_alignment_ref = {"TOPLEFT", self.controls.sectionAnchor, "TOPLEFT"}
	local scrollBarShown = #slotTables > 21 -- clipping starts beyond this
	-- dynamically hide rows that are above or below the scrollBar
	local hideRowFunc = function(self, index)
		if scrollBarShown then
			local rowWithPadding = row_height + row_vertical_padding
			-- this many items fit in the scrollBar "box" so as the offset moves, we need to dynamically show what is within the boundaries
			local maxItemsInView = math.floor(self.controls.scrollBar.height / rowWithPadding) - 2
			if (index <= maxItemsInView and (self.controls.scrollBar.offset < (rowWithPadding * (index - 1) + row_vertical_padding))) or
				-- the second and in this applies if we have more than 44 slots because we need to hide the next "page" of rows as they go above the line, e.g. #23 could be above or below the "box"
				(index >= maxItemsInView + 1 and (self.controls.scrollBar.offset > rowWithPadding * (index - maxItemsInView) and self.controls.scrollBar.offset < rowWithPadding * (index - 1))) then
				return true
			end
		else
			return true
		end
		return false
	end
	for index, slotTbl in pairs(slotTables) do
		self.slotTables[index] = slotTbl
		self:PriceItemRowDisplay(index, top_pane_alignment_ref, row_vertical_padding, row_height)
		self.controls["name"..index].shown = function()
			return hideRowFunc(self, index)
		end
	end

	self.controls.otherTradesLabel = new("LabelControl"):LabelControl(top_pane_alignment_ref, {0, (#slotTables+1)*(row_height + row_vertical_padding), 100, 16}, "^8Other trades:")
	self.controls.otherTradesLabel.shown = function()
		return hideRowFunc(self, #slotTables+1)
	end
	local row_count = #slotTables + 1
	self.slotTables[row_count] = { slotName = "Megalomaniac", unique = true, alreadyCorrupted = true, selectedJewelNodeId = activeUniqueJewelSocket }
	self:PriceItemRowDisplay(row_count, top_pane_alignment_ref, row_vertical_padding, row_height)
	self.controls["name"..row_count].y = self.controls["name"..row_count].y + (row_height + row_vertical_padding) -- Megalomaniac needs to drop an extra row for "Other Trades"
	self.controls["name"..row_count].shown = function()
		return hideRowFunc(self, row_count)
	end
	row_count = row_count + 1
	-- Watcher's Eye
	self.slotTables[row_count] = { slotName = "Watcher's Eye", unique = true, selectedJewelNodeId = activeUniqueJewelSocket }
	self:PriceItemRowDisplay(row_count, top_pane_alignment_ref, row_vertical_padding, row_height)
	self.controls["name"..row_count].y = self.controls["name"..row_count].y + (row_height + row_vertical_padding)
	self.controls["name"..row_count].shown = function()
		return hideRowFunc(self, row_count)
	end
	row_count = row_count + 1

	-- Pearl of Tsoatha
	self.slotTables[row_count] = { slotName = "Pearl of Tsoatha", unique = true }
	self:PriceItemRowDisplay(row_count, top_pane_alignment_ref, row_vertical_padding, row_height)
	self.controls["name" .. row_count].y = self.controls["name" .. row_count].y + (row_height + row_vertical_padding)
	self.controls["name" .. row_count].shown = function()
		return hideRowFunc(self, row_count)
	end
	-- fix case where the row count is reduced from the last time the popup was
	-- opened, which would leave extra row controls in the menu
	for k, v in pairs(self.controls) do
		local number = k:match("(%d+)")
		if number and tonumber(number) > row_count then
			self.controls[k] = nil
		end
	end

	row_count = row_count + 2

	local effective_row_count = row_count - ((scrollBarShown and #slotTables >= 19) and #slotTables-19 or 0) + 2 + 2 -- Two top menu rows, two bottom rows, slots after #19 overlap the other controls at the bottom of the pane
	self.effective_rows_height = row_height * (effective_row_count - #slotTables + (18 - (#slotTables > 37 and 3 or 0))) -- scrollBar height, "18 - slotTables > 37" logic is fine tuning whitespace after last row
	self.pane_height = (row_height + row_vertical_padding) * effective_row_count + 3 * pane_margins_vertical + row_height / 2
	local pane_width = 885 + (scrollBarShown and 25 or 0)

	self.controls.scrollBar = new("ScrollBarControl"):ScrollBarControl({"TOPRIGHT", self.controls["StatWeightMultipliersButton"],"TOPRIGHT"}, {0, 25, 18, 0}, 50, "VERTICAL", false)
	self.controls.scrollBar.shown = function() return scrollBarShown end

	self.controls.fullPrice = new("LabelControl"):LabelControl({"BOTTOM", nil, "BOTTOM"}, {0, -row_height - pane_margins_vertical - row_vertical_padding, pane_width - 2 * pane_margins_horizontal, row_height}, "")
	self.controls.close = new("ButtonControl"):ButtonControl({"BOTTOM", nil, "BOTTOM"}, {0, -pane_margins_vertical, 90, row_height}, "Done", function()
		main:ClosePopup()
	end)

	self.controls.pbNotice = new("LabelControl"):LabelControl({"BOTTOMRIGHT", nil, "BOTTOMRIGHT"}, {-row_height - pane_margins_vertical - row_vertical_padding, -pane_margins_vertical, 300, row_height}, "")

	-- used in PopupDialog:Draw()
	local function scrollBarFunc()
		self.controls.scrollBar.height = self.pane_height-100
		self.controls.scrollBar:SetContentDimension(self.pane_height-100, self.effective_rows_height)
		self.controls.sectionAnchor.y = -self.controls.scrollBar.offset
	end

	local function onRateLimit(backoff)
		self.backoffFinish = get_time() + backoff
		self.countDown = coroutine.create(function()
			while self.backoffFinish do
				local now = get_time()
				if self.backoffFinish < (now + 0.5) then
					self.backoffFinish = nil
					self:SetNotice(self.controls.pbNotice, "")
					return
				end
				local msg = s_format("Rate limited. Retrying after %s seconds...", self.backoffFinish - now)
				self:SetNotice(self.controls.pbNotice, colorCodes.WARNING .. msg)
				coroutine.yield()
			end
		end)
	end
	main.onFrameFuncs["TradeQueryRequests"] = function()
		self.tradeQueryRequests:ProcessQueue(onRateLimit)
		self:ProcessResultEvaluations()
		if self.countDown then
			coroutine.resume(self.countDown)
			if coroutine.status(self.countDown) == "dead" then
				self.countDown = nil
			end
		end
	end
	self:PullCXData()
	main:OpenPopup(pane_width, self.pane_height, "Trader", self.controls, nil, nil, "close", (scrollBarShown and scrollBarFunc or nil))
end

-- Popup to set stat weight multipliers for sorting
function TradeQueryClass:SetStatWeights(previousSelectionList)
	previousSelectionList = previousSelectionList or {}
	local controls = { }
	local statList = { }
	local sliderController = { index = 1 }
	local popupHeight = 500

	local listYOffset = 45
	-- account for top gap, bottom button size and gap, and a gap before buttons
	local listHeight = popupHeight - 45 - 30 - 10

	controls.ListControl = new("TradeStatWeightMultiplierListControl"):TradeStatWeightMultiplierListControl({ "TOPLEFT", nil, "TOPRIGHT" },
		{ -410, 45, 400, listHeight }, statList, sliderController)

	for _, stat in ipairs(data.powerStatList) do
		if not stat.ignoreForItems and stat.label ~= "Name" then
			t_insert(statList, {
				label = "0      :  "..stat.label,
				stat = {
					label = stat.label,
					stat = stat.stat,
					transform = stat.transform,
					weightMult = 0,
				}
			})
		end
	end

	controls.SliderLabel = new("LabelControl"):LabelControl({ "TOPLEFT", nil, "TOPRIGHT" }, {-410, 20, 0, 16}, "^7"..statList[1].stat.label..":")
	controls.Slider = new("SliderControl"):SliderControl({ "TOPLEFT", controls.SliderLabel, "TOPRIGHT" }, {20, 0, 150, 16}, function(value)
		if value == 0 then
			controls.SliderValue.label = "^7Disabled"
			statList[sliderController.index].stat.weightMult = 0
			statList[sliderController.index].label = s_format("%d      :  ", 0)..statList[sliderController.index].stat.label
		else
			controls.SliderValue.label = s_format("^7%.2f", 0.01 + value * 0.99)
			statList[sliderController.index].stat.weightMult = 0.01 + value * 0.99
			statList[sliderController.index].label = s_format("%.2f :  ", 0.01 + value * 0.99)..statList[sliderController.index].stat.label
		end
	end)
	controls.SliderValue = new("LabelControl"):LabelControl({ "TOPLEFT", controls.Slider, "TOPRIGHT" }, {20, 0, 0, 16}, "^7Disabled")
	controls.Slider.tooltip.realDraw = controls.Slider.tooltip.Draw
	controls.Slider.tooltip.Draw = function(self, x, y, width, height, viewPort)
		local sliderOffsetX = round(184 * (1 - controls.Slider.val))
		local tooltipWidth, tooltipHeight = self:GetSize()
		if main.screenW >= 1338 - sliderOffsetX then
			return controls[stat.label.."Slider"].tooltip.realDraw(self, x - 8 - sliderOffsetX, y - 4 - tooltipHeight, width, height, viewPort)
		end
		return controls.Slider.tooltip.realDraw(self, x, y, width, height, viewPort)
	end
	sliderController.SliderLabel = controls.SliderLabel
	sliderController.Slider = controls.Slider
	sliderController.SliderValue = controls.SliderValue

	for _, statBase in ipairs(self.statSortSelectionList) do
		for _, stat in ipairs(statList) do
			if stat.stat.stat == statBase.stat then
				stat.stat.weightMult = statBase.weightMult
				stat.label = s_format("%.2f :  ", statBase.weightMult)..statBase.label
				if statList[sliderController.index].stat.stat == statBase.stat then
					controls.Slider:SetVal(statBase.weightMult == 1 and 1 or statBase.weightMult - 0.01)
				end
			end
		end
	end

	controls.finalise = new("ButtonControl"):ButtonControl({ "BOTTOM", nil, "BOTTOM" }, {-90, -10, 80, 20}, "Save", function()
		main:ClosePopup()

		-- used in ItemsTab to save to xml under TradeSearchWeights node
		local statSortSelectionList = {}
		for stat, statTable in pairs(statList) do
			if statTable.stat.weightMult > 0 then
				t_insert(statSortSelectionList, statTable.stat)
			end
		end
		if (#statSortSelectionList) > 0 then
			--THIS SHOULD REALLY GIVE A WARNING NOT JUST USE PREVIOUS
			self.statSortSelectionList = statSortSelectionList
		end
		for row_idx in pairs(self.resultTbl) do
			if not self.resultFetchContexts[row_idx] then
				self:StartResultEvaluation(row_idx)
			end
		end
    end)
	controls.cancel = new("ButtonControl"):ButtonControl({ "BOTTOM", nil, "BOTTOM" }, { 0, -10, 80, 20 }, "Cancel", function()
		if previousSelectionList and #previousSelectionList > 0 then
			self.statSortSelectionList = copyTable(previousSelectionList, true)
		end
		main:ClosePopup()
	end)
	controls.reset = new("ButtonControl"):ButtonControl({ "BOTTOM", nil, "BOTTOM" }, { 90, -10, 80, 20 }, "Reset", function()
		local previousSelection = { }
		if isSameAsDefaultList(self.statSortSelectionList) then
			previousSelection = copyTable(previousSelectionList, true)
		else
			previousSelection = copyTable(self.statSortSelectionList, true) -- this is so we can revert if user hits Cancel after Reset
		end
		self.statSortSelectionList = { }
		initStatSortSelectionList(self.statSortSelectionList)
		main:ClosePopup()
		self:SetStatWeights(previousSelection)
	end)
	main:OpenPopup(420, popupHeight, "Stat Weight Multipliers", controls)
end

-- Method to set the notice message in upper right of PoB Trader pane
function TradeQueryClass:SetNotice(notice_control, msg)
	if msg:find("No Matching Results") then
		msg = colorCodes.WARNING .. msg
	elseif msg:find("Error") then
		msg = colorCodes.NEGATIVE .. msg
	end
	notice_control.label = msg
end

function TradeQueryClass:SetResultEvaluationProgress(rowIdx, current, total)
	local button = self.controls["priceButton" .. rowIdx]
	if button then
		button.label = s_format("Eval %d/%d...", current or 0, total or 0)
	end
end

function TradeQueryClass:CancelResultEvaluation(rowIdx)
	self.resultEvaluationContexts[rowIdx] = nil
	local button = self.controls["priceButton" .. rowIdx]
	if button then
		button.label = "Price Item"
	end
end

function TradeQueryClass:StartResultFetch(rowIdx)
	self:CancelResultEvaluation(rowIdx)
	local context = { }
	self.resultFetchContexts[rowIdx] = context
	local button = self.controls["priceButton" .. rowIdx]
	if button then
		button.label = "Searching..."
	end
	return context
end

function TradeQueryClass:IsResultFetchCurrent(rowIdx, context)
	return self.resultFetchContexts[rowIdx] == context
end

-- The search controls stay shown, with their progress label, until a result of the row is ranked
function TradeQueryClass:IsResultRankingPending(rowIdx)
	return (self.resultFetchContexts[rowIdx] ~= nil or self.resultEvaluationContexts[rowIdx] ~= nil)
		and self.itemIndexTbl[rowIdx] == nil
end

function TradeQueryClass:FinishResultFetch(rowIdx, context)
	if not self:IsResultFetchCurrent(rowIdx, context) then
		return false
	end
	self.resultFetchContexts[rowIdx] = nil
	local button = self.controls["priceButton" .. rowIdx]
	if button then
		button.label = "Price Item"
	end
	return true
end

function TradeQueryClass:CancelResultFetch(rowIdx)
	self.resultFetchContexts[rowIdx] = nil
	self:CancelResultEvaluation(rowIdx)
end

function TradeQueryClass:StartResultEvaluation(rowIdx)
	if self.resultFetchContexts[rowIdx] then
		return
	end
	local results = self.resultTbl[rowIdx] or { }
	self.itemIndexTbl[rowIdx] = nil
	self.sortedResultTbl[rowIdx] = nil
	self.totalPrice[rowIdx] = nil
	local dropdown = self.controls["resultDropdown" .. rowIdx]
	if dropdown then
		dropdown.selIndex = 1
		dropdown:SetList({ })
	end
	if self.controls.fullPrice then
		self.controls.fullPrice.label = "^7Total Price: " .. self:GetTotalPriceString()
	end
	local context = {
		total = #results,
	}
	context.co = coroutine.create(function()
		self:UpdateControlsWithItems(rowIdx, function(current, total)
			if self.resultEvaluationContexts[rowIdx] ~= context then
				return
			end
			self:SetResultEvaluationProgress(rowIdx, current, total)
			coroutine.yield()
		end)
	end)
	self.resultEvaluationContexts[rowIdx] = context
	self:SetResultEvaluationProgress(rowIdx, 0, context.total)
	if not self.resultEvaluationQueued[rowIdx] then
		t_insert(self.resultEvaluationQueue, rowIdx)
		self.resultEvaluationQueued[rowIdx] = true
	end
end

function TradeQueryClass:ProcessResultEvaluations()
	local rowIdx = t_remove(self.resultEvaluationQueue, 1)
	if not rowIdx then
		return
	end
	self.resultEvaluationQueued[rowIdx] = nil
	local context = self.resultEvaluationContexts[rowIdx]
	if not context then
		return
	end

	local ok, errMsg = coroutine.resume(context.co)
	if not ok then
		if self.resultEvaluationContexts[rowIdx] == context then
			self.resultEvaluationContexts[rowIdx] = nil
			local button = self.controls["priceButton" .. rowIdx]
			if button then
				button.label = "Price Item"
			end
			if self.controls.pbNotice then
				self:SetNotice(self.controls.pbNotice, "Error while evaluating trade results: " .. tostring(errMsg))
			end
		end
		ConPrintf("Trade result evaluation error: %s", errMsg)
		return
	end

	if self.resultEvaluationContexts[rowIdx] ~= context then
		return
	end
	if coroutine.status(context.co) == "dead" then
		self.resultEvaluationContexts[rowIdx] = nil
		local button = self.controls["priceButton" .. rowIdx]
		if button then
			button.label = "Price Item"
		end
	else
		t_insert(self.resultEvaluationQueue, rowIdx)
		self.resultEvaluationQueued[rowIdx] = true
	end
end

function TradeQueryClass:IsBenchCraftPreviewActive()
	return IsKeyDown("CTRL")
end

-- Method to reduce the full output to only the values that were 'weighted'
function TradeQueryClass:ReduceOutput(output)
	local smallOutput = {}
	for _, statTable in ipairs(self.statSortSelectionList) do
		smallOutput[statTable.stat] = data.powerStatList.GetFromOutput(output, statTable, true)
		if statTable.stat == "FullDPS" and not output.FullDPS then
			smallOutput.TotalDPS = data.powerStatList.GetFromOutput(output, { stat = "TotalDPS" })
			smallOutput.TotalDotDPS = data.powerStatList.GetFromOutput(output, { stat = "TotalDotDPS" })
			smallOutput.CombinedDPS = data.powerStatList.GetFromOutput(output, { stat = "CombinedDPS" })
		end
	end
	return smallOutput
end

local function getTradeStatValue(output, statTable, useFullDpsFallback)
	if useFullDpsFallback then
		return data.powerStatList.GetFromOutput(output, { stat = "TotalDPS" }, true) +
			data.powerStatList.GetFromOutput(output, { stat = "TotalDotDPS" }, true) +
			data.powerStatList.GetFromOutput(output, { stat = "CombinedDPS" }, true)
	end
	return data.powerStatList.GetFromOutput(output, statTable, true)
end

local function getTradeStatRatio(baseOutput, newOutput, statTable)
	local useFullDpsFallback = statTable.stat == "FullDPS" and not (baseOutput.FullDPS and newOutput.FullDPS)
	local baseStat = getTradeStatValue(baseOutput, statTable, useFullDpsFallback)
	local newStat = getTradeStatValue(newOutput, statTable, useFullDpsFallback)
	if baseStat == math.huge then
		return newStat == math.huge and 1 or 0
	elseif newStat == math.huge then
		return data.misc.maxStatIncrease
	elseif baseStat == 0 then
		if newStat == 0 then
			return 1
		end
		return newStat > 0 and data.misc.maxStatIncrease or 0
	end
	return m_min(newStat / ((baseStat ~= 0) and baseStat or 1), data.misc.maxStatIncrease)
end

function TradeQueryClass:ComputeStatDetails(baseOutput, newOutput)
	local details = {}
	for _, statTable in ipairs(self.statSortSelectionList) do
		local statRatio = getTradeStatRatio(baseOutput, newOutput, statTable)
		local percentChange = (statRatio - 1) * 100
		if statTable.transform then
			percentChange = (statTable.transform(statRatio) - statTable.transform(1)) * 100
		end
		t_insert(details, {
			label = statTable.label,
			stat = statTable.stat,
			percentChange = percentChange,
			weightMult = statTable.weightMult or 0,
		})
	end
	return details
end

function TradeQueryClass:GetResultScorePercent(evaluation)
	if not evaluation or not evaluation.statDetails then
		return nil
	end
	local totalWeight = 0
	local scorePercent = 0
	for _, detail in ipairs(evaluation.statDetails) do
		local weightMult = detail.weightMult or 0
		totalWeight = totalWeight + weightMult
		scorePercent = scorePercent + (detail.percentChange or 0) * weightMult
	end
	return totalWeight > 0 and scorePercent / totalWeight or nil
end

local function getDefaultAffixSideLimit(item)
	if item.rarity == "MAGIC" then
		return 1
	elseif item.rarity == "RARE" then
		return (item.type == "Jewel" or item.type == "Graft") and 2 or 3
	end
end

local function getAffixSideLimit(item, side, defaultLimit)
	local affixes = item[side]
	if item.crafted and item.affixLimit and item.affixLimit > 0 then
		return affixes.limit or item.affixLimit / 2
	end
	return m_max(defaultLimit + (affixes.limit or 0), 0)
end

local function normaliseBenchCraftLine(line)
	return line:lower()
		:gsub("{[^}]+}", "")
		:gsub("[%d#%(%)%+%-%.]", "")
		:gsub("%s+", " ")
		:match("^%s*(.-)%s*$")
end

function TradeQueryClass:GetBenchCraftAvailability(item, allowEmpty)
	if item.corrupted or item.mirrored or item.rareLikeUnique then
		return
	end
	local defaultLimit = getDefaultAffixSideLimit(item)
	if not defaultLimit then
		return
	end
	local explicitModLines = item.explicitModLines or { }
	if #explicitModLines == 0 and not allowEmpty then
		return
	end
	local occupied = { Prefix = 0, Suffix = 0 }
	local craftedCount = 0
	local craftedLimit = 1
	local seenAffixes = { }
	local seenCraftedAffixes = { }
	for _, modLine in ipairs(explicitModLines) do
		local side = modLine.prefix and "Prefix" or modLine.suffix and "Suffix" or nil
		if not side then
			return
		end
		local affixKeys = { modLine }
		if modLine.modGroup and modLine.modGroup:sub(1, 6) == "trade:" then
			affixKeys = { }
			for affixId in modLine.modGroup:sub(7):gmatch("[^|]+") do
				t_insert(affixKeys, "trade:" .. affixId)
			end
		end
		for _, affixKey in ipairs(affixKeys) do
			if seenAffixes[affixKey] and seenAffixes[affixKey] ~= side then
				return
			elseif not seenAffixes[affixKey] then
				seenAffixes[affixKey] = side
				occupied[side] = occupied[side] + 1
			end
			if modLine.crafted and not seenCraftedAffixes[affixKey] then
				seenCraftedAffixes[affixKey] = true
				craftedCount = craftedCount + 1
			end
		end
		if modLine.crafted then
			if modLine.line:find("Can have up to 3 Crafted Modifiers", 1, true) then
				craftedLimit = 3
			end
		end
	end
	local craftState = {
		count = craftedCount,
		limit = craftedLimit,
	}
	if craftedCount >= craftedLimit then
		return nil, craftState
	end
	return {
		Prefix = m_max(getAffixSideLimit(item, "prefixes", defaultLimit) - occupied.Prefix, 0),
		Suffix = m_max(getAffixSideLimit(item, "suffixes", defaultLimit) - occupied.Suffix, 0),
	}, craftState
end

local function getExistingAffixGroups(item, existingLines, benchGroups)
	local groups = { }
	for _, side in ipairs({ "prefixes", "suffixes" }) do
		for _, affix in ipairs(item[side] or { }) do
			local mod = item.affixes and item.affixes[affix.modId]
			if mod and mod.group then
				groups[mod.group] = true
			end
		end
	end
	for _, mod in pairs(item.affixes or { }) do
		-- Unique, corrupted and other non-affix data cannot occupy a bench slot.
		if (mod.type == "Prefix" or mod.type == "Suffix") and benchGroups[mod.group] then
			for _, line in ipairs(mod) do
				if existingLines[normaliseBenchCraftLine(line)] then
					groups[mod.group] = true
					break
				end
			end
		end
	end
	return groups
end

local function getExistingModLines(item)
	local lines = { }
	for _, modLine in ipairs(item.explicitModLines or { }) do
		for line in modLine.line:gmatch("[^\r\n]+") do
			lines[normaliseBenchCraftLine(line)] = true
		end
	end
	return lines
end

local function conflictsWithExistingAffix(craft, existingGroups, existingLines)
	if craft.group and existingGroups[craft.group] then
		return true
	end
	for _, line in ipairs(craft) do
		if existingLines[normaliseBenchCraftLine(line)] then
			return true
		end
	end
	return false
end

local function getItemWithoutCraftedMods(item)
	local strippedItem = new("Item"):Item(item:BuildRaw())
	local retainedModLines = { }
	local replacedCraftLines = { }
	local replacedCraftType
	for _, modLine in ipairs(strippedItem.explicitModLines or { }) do
		if modLine.crafted then
			if modLine.fractured then
				return
			end
			for line in modLine.line:gmatch("[^\r\n]+") do
				t_insert(replacedCraftLines, line)
			end
			replacedCraftType = replacedCraftType or (modLine.prefix and "Prefix" or modLine.suffix and "Suffix")
		else
			t_insert(retainedModLines, modLine)
		end
	end
	if #replacedCraftLines == 0 then
		return
	end
	strippedItem.explicitModLines = retainedModLines
	local replacedCraft = table.concat(replacedCraftLines, "/")
	if replacedCraftType then
		replacedCraft = replacedCraft .. " ^8(" .. replacedCraftType .. ")"
	end
	return new("Item"):Item(strippedItem:BuildRaw()), replacedCraft
end

function TradeQueryClass:GetBenchCraftsToEvaluate(item, available, evaluationPlan)
	local existingLines = getExistingModLines(item)
	local benchCrafts = self.itemsTab.build.data.masterMods or { }
	local benchGroups = { }
	for _, craft in ipairs(benchCrafts) do
		if craft.group then
			benchGroups[craft.group] = true
		end
	end
	local existingGroups = getExistingAffixGroups(item, existingLines, benchGroups)
	local legalCrafts = { }
	for _, craft in ipairs(benchCrafts) do
		if available[craft.type] and available[craft.type] > 0
			and craft.types and craft.types[item.type]
			and not conflictsWithExistingAffix(craft, existingGroups, existingLines) then
			t_insert(legalCrafts, craft)
		end
	end
	legalCrafts = self.tradeQueryGenerator:GetHighestLevelBenchCrafts(legalCrafts)
	if not evaluationPlan then
		return legalCrafts
	end

	local candidates = { }
	local bestEstimatedCraft
	local bestEstimatedWeight
	-- Local groups depend on concrete item properties and require exact evaluation.
	-- For other groups, evaluate only the best estimate from the generated query plan.
	for _, craft in ipairs(legalCrafts) do
		if self.tradeQueryGenerator:IsLocalBenchCraft(craft) then
			t_insert(candidates, craft)
		else
			local valueScalar = self.tradeQueryGenerator:GetBenchCraftValueScalar(item, craft)
			local estimatedWeight = self.tradeQueryGenerator:EstimateBenchCraftWeight(craft, evaluationPlan, valueScalar)
			if estimatedWeight and (not bestEstimatedWeight or estimatedWeight > bestEstimatedWeight) then
				bestEstimatedCraft = craft
				bestEstimatedWeight = estimatedWeight
			end
		end
	end
	if bestEstimatedCraft and bestEstimatedWeight > 0 then
		t_insert(candidates, bestEstimatedCraft)
	end
	return candidates
end

function TradeQueryClass:GetBestBenchCraftEvaluation(item, slotName, calcFunc, baseOutput, output, weight, evaluationPlan, yieldFunc)
	local available, craftState = self:GetBenchCraftAvailability(item)
	local evaluationItem = item
	local replacedCraft
	if (not available or (available.Prefix == 0 and available.Suffix == 0))
		and craftState and craftState.count == 1 and craftState.limit == 1 then
		evaluationItem, replacedCraft = getItemWithoutCraftedMods(item)
		if evaluationItem then
			available = self:GetBenchCraftAvailability(evaluationItem, true)
		end
	end
	if not available or (available.Prefix == 0 and available.Suffix == 0) then
		return output, weight
	end
	local bestCraft
	local bestCraftItemString
	local bestCraftLineIndexes
	local bestReplacedCraft
	local bestCraftFullOutput
	local legalCrafts = self:GetBenchCraftsToEvaluate(evaluationItem, available, evaluationPlan)
	local craftedItem = new("Item"):Item(evaluationItem:BuildRaw())
	for _, craft in ipairs(legalCrafts) do
		local firstCraftLineIndex = #craftedItem.explicitModLines + 1
		local valueScalar = self.tradeQueryGenerator:GetBenchCraftValueScalar(craftedItem, craft)
		for _, line in ipairs(craft) do
			local rangedLine = itemLib.applyRange(line, main.defaultItemAffixQuality or 0.5, valueScalar, 1)
			local modList, extra = modLib.parseMod(rangedLine)
			t_insert(craftedItem.explicitModLines, {
				line = line,
				modList = modList,
				extra = extra,
				range = main.defaultItemAffixQuality or 0.5,
				valueScalar = valueScalar,
				modTags = craft.modTags,
				modGroup = craft.group,
				crafted = true,
				prefix = craft.type == "Prefix",
				suffix = craft.type == "Suffix",
			})
		end
		craftedItem:BuildModList()
		local fullCraftOutput = calcFunc({ repSlotName = slotName, repItem = craftedItem })
		local craftOutput = self:ReduceOutput(fullCraftOutput)
		if yieldFunc then
			yieldFunc()
		end
		local craftWeight = self.tradeQueryGenerator.WeightedRatioOutputs(baseOutput, craftOutput, self.statSortSelectionList)
		if craftWeight > weight then
			output = craftOutput
			weight = craftWeight
			bestCraft = table.concat(craft, "\n") .. " ^8(" .. craft.type .. ")"
			bestCraftItemString = craftedItem:BuildRaw()
			bestReplacedCraft = replacedCraft
			bestCraftFullOutput = fullCraftOutput
			bestCraftLineIndexes = { }
			for lineIndex = firstCraftLineIndex, #craftedItem.explicitModLines do
				t_insert(bestCraftLineIndexes, lineIndex)
			end
		end
		for _ = 1, #craft do
			t_remove(craftedItem.explicitModLines, #craftedItem.explicitModLines)
		end
	end
	return output, weight, bestCraft, bestCraftItemString, bestCraftLineIndexes, bestReplacedCraft, bestCraftFullOutput
end

-- Method to evaluate a result by getting it's output and weight
function TradeQueryClass:GetResultEvaluation(row_idx, result_index, calcFunc, baseOutput, yieldFunc)
	local resultRow = self.resultTbl[row_idx]
	local result = resultRow[result_index]
	if not calcFunc then
		calcFunc, baseOutput = self.itemsTab.build.calcsTab:GetMiscCalculator()
	end
	local onlyWeightedBaseOutput = self:ReduceOutput(baseOutput)
	if not self.onlyWeightedBaseOutput[row_idx] then
		self.onlyWeightedBaseOutput[row_idx] = { }
	end
	if not self.lastComparedWeightList[row_idx] then
		self.lastComparedWeightList[row_idx] = { }
	end
	-- GetMiscCalculator keeps a stable function until the build is recalculated.
	-- Selected base outputs alone do not identify that calculation context.
	if result.evaluation
		and result.evaluationCalcFunc == calcFunc
		and tableDeepEquals(onlyWeightedBaseOutput, self.onlyWeightedBaseOutput[row_idx][result_index])
		and tableDeepEquals(self.statSortSelectionList, self.lastComparedWeightList[row_idx][result_index]) then
		return result.evaluation
	end
	local slotTbl = self.slotTables[row_idx]
	local jewelNodeId = slotTbl.nodeId or slotTbl.selectedJewelNodeId
	if slotTbl.slotName == "Megalomaniac" then
		local addedNodes = {}
		for nodeName in (result.item_string.."\r\n"):gmatch("1 Added Passive Skill is (.-)\r?\n") do
			t_insert(addedNodes, self.itemsTab.build.spec.tree.clusterNodeMap[nodeName])
		end
		local function calculateNodes(nodes)
			local output = calcFunc({ addNodes = nodes })
			if yieldFunc then
				yieldFunc()
			end
			return output
		end
		local fullOutput12  = calculateNodes({ [addedNodes[1]] = true, [addedNodes[2]] = true })
		local fullOutput13  = calculateNodes({ [addedNodes[1]] = true, [addedNodes[3]] = true })
		local fullOutput23  = calculateNodes({ [addedNodes[2]] = true, [addedNodes[3]] = true })
		local fullOutput123 = calculateNodes({ [addedNodes[1]] = true, [addedNodes[2]] = true, [addedNodes[3]] = true })
		local output12  = self:ReduceOutput(fullOutput12)
		local output13  = self:ReduceOutput(fullOutput13)
		local output23  = self:ReduceOutput(fullOutput23)
		local output123 = self:ReduceOutput(fullOutput123)
		-- Sometimes the third node is as powerful as a wet noodle, so use weight per point spent, including the jewel socket
		local weight12  = self.tradeQueryGenerator.WeightedRatioOutputs(baseOutput, output12,  self.statSortSelectionList) / 4
		local weight13  = self.tradeQueryGenerator.WeightedRatioOutputs(baseOutput, output13,  self.statSortSelectionList) / 4
		local weight23  = self.tradeQueryGenerator.WeightedRatioOutputs(baseOutput, output23,  self.statSortSelectionList) / 4
		local weight123 = self.tradeQueryGenerator.WeightedRatioOutputs(baseOutput, output123, self.statSortSelectionList) / 5
		result.evaluation = {
			{ output = output12,  weight = weight12,  DNs = { addedNodes[1].dn, addedNodes[2].dn }, statDetails = self:ComputeStatDetails(baseOutput, fullOutput12) },
			{ output = output13,  weight = weight13,  DNs = { addedNodes[1].dn, addedNodes[3].dn }, statDetails = self:ComputeStatDetails(baseOutput, fullOutput13) },
			{ output = output23,  weight = weight23,  DNs = { addedNodes[2].dn, addedNodes[3].dn }, statDetails = self:ComputeStatDetails(baseOutput, fullOutput23) },
			{ output = output123, weight = weight123, DNs = { addedNodes[1].dn, addedNodes[2].dn, addedNodes[3].dn }, statDetails = self:ComputeStatDetails(baseOutput, fullOutput123) },
		}
		table.sort(result.evaluation, function(a, b) return a.weight > b.weight end)
	else
		if slotTbl.slotName == "Pearl of Tsoatha" and not slotTbl.selectedSlotName then
			for index = 1, 3 do
				local ringSlot = self.itemsTab.slots["Ring " .. index]
				if ringSlot and ringSlot.shown() then
					slotTbl.selectedSlotName = ringSlot.slotName
					break
				end
			end
		end
		local slotName = jewelNodeId and "Jewel " .. tostring(jewelNodeId) or slotTbl.selectedSlotName or slotTbl.slotName
		local item = new("Item"):Item(result.item_string)

		local fullOutput = calcFunc({ repSlotName = slotName, repItem = item })
		if yieldFunc then
			yieldFunc()
		end
		local output = self:ReduceOutput(fullOutput)
		local weight = self.tradeQueryGenerator.WeightedRatioOutputs(baseOutput, output, self.statSortSelectionList)
		local benchCraft, benchCraftItemString, benchCraftLineIndexes, benchCraftReplaced, benchCraftFullOutput
		if slotTbl.considerBenchCraft then
			local evaluationPlan = resultRow.benchCraftEvaluationPlan
			if evaluationPlan and (evaluationPlan.calcFunc ~= calcFunc
				or not tableDeepEquals(self.statSortSelectionList, evaluationPlan.statWeights)) then
				evaluationPlan = nil
			end
			output, weight, benchCraft, benchCraftItemString, benchCraftLineIndexes, benchCraftReplaced, benchCraftFullOutput = self:GetBestBenchCraftEvaluation(item, slotName, calcFunc, baseOutput, output, weight, evaluationPlan, yieldFunc)
		end
		result.evaluation = {{
			output = output,
			weight = weight,
			statDetails = self:ComputeStatDetails(baseOutput, benchCraftFullOutput or fullOutput),
			benchCraft = benchCraft,
			benchCraftItemString = benchCraftItemString,
			benchCraftLineIndexes = benchCraftLineIndexes,
			benchCraftReplaced = benchCraftReplaced,
		}}
	end
	self.onlyWeightedBaseOutput[row_idx][result_index] = onlyWeightedBaseOutput
	self.lastComparedWeightList[row_idx][result_index] = self.statSortSelectionList
	result.evaluationCalcFunc = calcFunc
	return result.evaluation
end

-- Method to update controls after a search is completed
function TradeQueryClass:UpdateDropdownList(row_idx, yieldFunc)
	local dropdownLabels = {}
	local dropdown = self.controls["resultDropdown".. row_idx]

	if not dropdown or not self.resultTbl[row_idx] or not self.sortedResultTbl[row_idx] then return end

	local calcFunc, baseOutput
	for result_index = 1, #self.sortedResultTbl[row_idx] do
		local pb_index = self.sortedResultTbl[row_idx][result_index].index
		local result = self.resultTbl[row_idx][pb_index]
		if result then
			local price = s_format(" %s(%s %s)", colorCodes["CURRENCY"], tostring(result.amount), result.currency)
			local item = new("Item"):Item(result.item_string)
			local eval = result.evaluation
			if self.itemsTab.build then
				-- Sort modes that do not rank by stat value leave results unevaluated, so the
				-- score % evaluates them here and must yield like the ranking pass does.
				if not calcFunc then
					calcFunc, baseOutput = self.itemsTab.build.calcsTab:GetMiscCalculator()
				end
				eval = self:GetResultEvaluation(row_idx, pb_index, calcFunc, baseOutput, yieldFunc and function()
					yieldFunc(result_index, #self.sortedResultTbl[row_idx])
				end)
			end
			local scorePercent = eval and self:GetResultScorePercent(eval[1])
			local scoreDetail = scorePercent and s_format("%s%+.1f%%", scorePercent >= 0 and colorCodes.POSITIVE or colorCodes.NEGATIVE, scorePercent)
			t_insert(dropdownLabels, {
				label = colorCodes[item.rarity] .. item.name .. price,
				detail = scoreDetail,
				strikethrough = scorePercent and scorePercent < 0,
			})
		end
	end
	dropdown.selIndex = 1
	dropdown:SetList(dropdownLabels)
end
function TradeQueryClass:ResetResultRow(rowIdx)
	self:CancelResultFetch(rowIdx)
	self.itemIndexTbl[rowIdx] = nil
	self.sortedResultTbl[rowIdx] = nil
	self.resultTbl[rowIdx] = nil
	self.totalPrice[rowIdx] = nil
	self:UpdateDropdownList(rowIdx)
	self.controls.fullPrice.label = "^7Total Price: " .. self:GetTotalPriceString()
end
function TradeQueryClass:UpdateControlsWithItems(row_idx, yieldFunc)
	local sortMode = self.itemSortSelectionList[self.pbItemSortSelectionIndex]
	local sortedItems, errMsg = self:SortFetchResults(row_idx, sortMode, yieldFunc)
	if errMsg == "MissingConversionRates" then
		self:SetNotice(self.controls.pbNotice, "^4Currency rates unavailable. Falling back to Stat Value sort.")
		sortedItems, errMsg = self:SortFetchResults(row_idx, self.sortModes.StatValue, yieldFunc)
	elseif errMsg then
		self:SetNotice(self.controls.pbNotice, "Error: " .. errMsg)
		return
	else
		self:SetNotice(self.controls.pbNotice, "")
	end

	self.sortedResultTbl[row_idx] = sortedItems
	if not sortedItems[1] then
		self:ResetResultRow(row_idx)
		self:SetNotice(self.controls.pbNotice, "^4No compatible items found for this slot.")
		return
	end
	local pb_index = sortedItems[1].index
	self.controls["priceButton".. row_idx].tooltipText = "Sorted by " .. self.itemSortSelectionList[self.pbItemSortSelectionIndex]
	self.totalPrice[row_idx] = {
		currency = self.resultTbl[row_idx][pb_index].currency,
		amount = self.resultTbl[row_idx][pb_index].amount,
	}
	self.controls.fullPrice.label = "^7Total Price: " .. self:GetTotalPriceString()
	self:UpdateDropdownList(row_idx, yieldFunc)
	-- Selecting the result ends the pending ranking, so do it once the dropdown scoring has finished.
	self.itemIndexTbl[row_idx] = pb_index
end

-- Method to set the current result return in the pane based of an index
function TradeQueryClass:SetFetchResultReturn(row_idx, index)
	if self.resultTbl[row_idx] and self.resultTbl[row_idx][index] then
		self.totalPrice[row_idx] = {
			currency = self.resultTbl[row_idx][index].currency,
			amount = self.resultTbl[row_idx][index].amount,
		}
		self.controls.fullPrice.label = "^7Total Price: " .. self:GetTotalPriceString()
	end
end

-- Method to sort the fetched results
function TradeQueryClass:SortFetchResults(row_idx, mode, yieldFunc)
	local calcFunc, baseOutput
	local evaluationCache = { }
	local function getResultEvaluation(result_index)
		if evaluationCache[result_index] then
			return evaluationCache[result_index]
		end
		if not calcFunc then
			calcFunc, baseOutput = self.itemsTab.build.calcsTab:GetMiscCalculator()
		end
		local function yieldAfterCalculation()
			if yieldFunc then
				yieldFunc(result_index, #self.resultTbl[row_idx])
			end
		end
		evaluationCache[result_index] = self:GetResultEvaluation(
			row_idx, result_index, calcFunc, baseOutput, yieldAfterCalculation)
		return evaluationCache[result_index]
	end
	local function getResultWeight(result_index)
		local sum = 0
		for _, eval in ipairs(getResultEvaluation(result_index)) do
			sum = sum + eval.weight
		end
		return sum
	end
	--- @return table<integer, number>?
	local function getPriceTable()
		--- @type table<integer, number>
		local divPrices = {}
		for idx, item in ipairs(self.resultTbl[row_idx]) do
			if item.currency and item.amount then
				local divs = self:ConvertCurrencyToDivs(item.currency, item.amount)
				if not divs then
					return nil
				end
				divPrices[idx] = divs
			else return nil end
		end
		return divPrices
	end
	local newTbl = {}
	if mode == self.sortModes.Weight then
		for index = 1, #self.resultTbl[row_idx] do
			t_insert(newTbl, { outputAttr = index, index = index })
		end
		return newTbl
	elseif mode == self.sortModes.StatValue  then
		for result_index = 1, #self.resultTbl[row_idx] do
			t_insert(newTbl, { outputAttr = getResultWeight(result_index), index = result_index })
		end
		table.sort(newTbl, function(a,b) return a.outputAttr > b.outputAttr end)
	elseif mode == self.sortModes.StatValuePrice then
		local priceTable = getPriceTable()
		if priceTable == nil then
			return nil, "MissingConversionRates"
		end
		for result_index = 1, #self.resultTbl[row_idx] do
			-- generally, because we are filtering our results to only the top
			-- contenders, we will end up with a small spread of result weights.
			-- this is however not true for prices as *decent* items might start
			-- at a couple of div while perfect items are worth hundreds of
			-- divs. I think the best option here is weight - k * log10(price)
			-- to prioritise good items while only slightly punishing high
			-- prices. another option would be weight / log10(price), but it
			-- still seems to overrate very cheap items that are bad

			-- scaling factor for price
			local k = 0.1
			t_insert(newTbl,
				{ outputAttr = getResultWeight(result_index) - k * math.log(priceTable[result_index], 10), index =
				result_index })
		end
		table.sort(newTbl, function(a,b) return a.outputAttr > b.outputAttr end)
	elseif mode == self.sortModes.Price then
		local priceTable = getPriceTable()
		if priceTable == nil then
			return nil, "MissingConversionRates"
		end
		for result_index, price in pairs(priceTable) do
			t_insert(newTbl, { outputAttr = price, index = result_index })
		end
		table.sort(newTbl, function(a,b) return a.outputAttr < b.outputAttr end)
	else
		return nil, "InvalidSort"
	end
	return newTbl
end

-- ensure we only take in items that parse properly to avoid crash issues and fit in the
-- provided slotName
---@param itemEntries table
---@param slotName string
function TradeQueryClass:FilterToSafeItems(itemEntries, slotName)
	local itemsSafe = {}
	for _, entry in ipairs(itemEntries) do
		local item = new("Item"):Item(entry.item_string)
		if item.base and ((not slotName) or self.itemsTab:IsItemValidForSlot(item, slotName)) then
			t_insert(itemsSafe, entry)
		end
	end
	return itemsSafe
end
-- Method to generate pane elements for each item slot
function TradeQueryClass:PriceItemRowDisplay(row_idx, top_pane_alignment_ref, row_vertical_padding, row_height)
	local controls = self.controls
	local slotTbl = self.slotTables[row_idx]
	local activeSlotRef = slotTbl.nodeId and self.itemsTab.activeItemSet[slotTbl.nodeId] or self.itemsTab.activeItemSet[slotTbl.slotName]
	local nodeId = slotTbl.nodeId or slotTbl.selectedJewelNodeId
	local activeSlot = nodeId and self.itemsTab.sockets[nodeId] or
		slotTbl.slotName and (self.itemsTab.slots[slotTbl.slotName] or
			-- fullName for Abyssal Sockets
			slotTbl.fullName and self.itemsTab.slots[slotTbl.fullName])
	local function getSelectedSlot()
		local selectedNodeId = slotTbl.nodeId or slotTbl.selectedJewelNodeId
		return selectedNodeId and self.itemsTab.sockets[selectedNodeId] or activeSlot
	end
	local nameColor = slotTbl.unique and colorCodes.UNIQUE or "^7"
	controls["name" .. row_idx] = new("LabelControl"):LabelControl(top_pane_alignment_ref, { 0, row_idx * (row_height + row_vertical_padding), 135, row_height - 4 }, nameColor .. slotTbl.slotName)
	controls["bestButton" .. row_idx] = new("ButtonControl"):ButtonControl({ "LEFT", controls["name" .. row_idx], "LEFT" }, { 135 + 8, 0, 80, row_height }, "Find best", function()
		self:CancelResultFetch(row_idx)
		---@param query table A table of filters
		local function requestQueryHandler(context, query, errMsg)
			if errMsg then
				self:SetNotice(context.controls.pbNotice, colorCodes.NEGATIVE .. errMsg)
				return
			else
				self:SetNotice(context.controls.pbNotice, "")
			end
			if main.api.authToken == nil then
				local url = self.tradeQueryRequests:buildUrl(self.hostName .. "trade/search", self.pbRealm, self.pbLeague)
				url = url .. "/" .. tradeHelpers.B64GzipEncode(dkjson.encode(query))
				controls["uri"..context.row_idx]:SetText(url, true)
				return
			end
			local fetchContext = self:StartResultFetch(context.row_idx)
			-- Trade URLs contain only the query; the API also needs the sort order.
			query = dkjson.encode({
				query = query,
				sort = { ["statgroup.0"] = "desc" },
				engine = "new",
			})
			self.tradeQueryRequests:SearchWithQueryWeightAdjusted(self.pbRealm, self.pbLeague, query,
				function(items, errMsg, finalQuery)
					if not self:FinishResultFetch(context.row_idx, fetchContext) then
						return
					end
					if errMsg then
						self:SetNotice(context.controls.pbNotice, colorCodes.NEGATIVE .. errMsg)
						return
					else
						self:SetNotice(context.controls.pbNotice, "")
					end

					self.lastQueries[row_idx] = finalQuery
					local selectedSlot = getSelectedSlot()
					local itemsSafe = self:FilterToSafeItems(items, selectedSlot and selectedSlot.slotName)
					-- replace eldritch mods or enchants if the user requested
					-- so in TradeQueryGenerator
					for i, _ in ipairs(itemsSafe) do
						local item = new("Item"):Item(itemsSafe[i].item_string)
						-- assume the user will add quality if they buy the item
						item:NormaliseQuality()
						if self.tradeQueryGenerator.lastIncludeEldritch == "Copy Current" or
							self.tradeQueryGenerator.lastCopyEnchantMode == "Copy Current" then
							self.itemsTab:CopyAnointsAndEldritchImplicits(item, true, true, context.slotTbl.slotName)
						elseif self.tradeQueryGenerator.lastIncludeEldritch == "Remove" then
							if item.tangle or item.cleansing then
								item.implicitModLines = {}
							end
						elseif self.tradeQueryGenerator.lastCopyEnchantMode == "Remove" then
							item.enchantModLines = {}
						end
						itemsSafe[i].item_string = item:BuildRaw()
					end

					itemsSafe.benchCraftEvaluationPlan = context.benchCraftEvaluationPlan
					self.resultTbl[context.row_idx] = itemsSafe
					self:StartResultEvaluation(context.row_idx)
				end,
				{
					callbackQueryId = function(queryId)
						if not self:IsResultFetchCurrent(context.row_idx, fetchContext) then
							return
						end
						local url = self.tradeQueryRequests:buildUrl(self.hostName .. "trade/search", self.pbRealm, self.pbLeague, queryId)
						controls["uri"..context.row_idx]:SetText(url, true)
					end
				}
			)
		end
		self.tradeQueryGenerator:RequestQuery(activeSlot, { slotTbl = slotTbl, controls = controls, row_idx = row_idx }, self.statSortSelectionList, requestQueryHandler)
	end)
	controls["bestButton"..row_idx].shown = function() return not self.resultTbl[row_idx] or self:IsResultRankingPending(row_idx) end
	controls["bestButton"..row_idx].enabled = function() return self.pbLeague end
	controls["bestButton"..row_idx].tooltipText = [[Creates a weighted search to find the highest Stat Value items for this slot.
Note that even if you are authenticated, you can click this button again to show the search link.
If you have additional requirements that the trade tool doesn't cover (e.g. Adorned Magic jewels),
you can add them, copy the link here, and press "Price Item" to evaluate the items.]]
	controls["bestButton" .. row_idx].onHover = function()
		local button = controls["bestButton" .. row_idx]
		local x, y = button:GetPos()
		local buttonWidth, _ = button:GetSize()
		local nodeId = slotTbl.nodeId
		if not nodeId then return end
		local boxSize = 250
		-- anchor bottom to top of button
		local viewerY = y - boxSize - 4
		local viewerX = x - boxSize / 2 + buttonWidth / 2
		itemSlotHelper.DrawViewer(self.itemsTab, nodeId, viewerX, viewerY, boxSize, boxSize)
	end
	local pbURL
	controls["uri"..row_idx] = new("EditControl"):EditControl({ "TOPLEFT", controls["bestButton"..row_idx], "TOPRIGHT"}, {8, 0, 514, row_height}, nil, nil, "^%C\t\n", nil, function(buf)
		local subpath = buf:match(self.hostNamePattern .. "trade/search/(.+)$") or ""
		local paths = {}
		for path in subpath:gmatch("[^/]+") do
			table.insert(paths, path)
		end
		controls["uri"..row_idx].validURL = #paths == 2 or #paths == 3
		if controls["uri"..row_idx].validURL then
			pbURL = buf
		elseif buf == "" then
			pbURL = ""
		end
		if not activeSlotRef and slotTbl.nodeId then
			self.itemsTab.activeItemSet[slotTbl.nodeId] = { pbURL = "" }
			activeSlotRef = self.itemsTab.activeItemSet[slotTbl.nodeId]
		end
	end, nil)
	controls["uri"..row_idx]:SetPlaceholder("Paste trade URL here...")
	if pbURL and pbURL ~= "" then
		controls["uri"..row_idx]:SetText(pbURL, true)
	end
	controls["uri"..row_idx].tooltipFunc = function(tooltip)
		tooltip:Clear()
		if controls["uri" .. row_idx].buf:find('^' .. self.hostNamePattern .. 'trade/search/') ~= nil then
			tooltip:AddLine(16, "Control + click to open in web-browser")
		end
	end
	controls["priceButton"..row_idx] = new("ButtonControl"):ButtonControl({ "TOPLEFT", controls["uri"..row_idx], "TOPRIGHT"}, {8, 0, 100, row_height}, "Price Item",
		function()
			local fetchContext = self:StartResultFetch(row_idx)
			local url = controls["uri" .. row_idx].buf
			if not url:find("^https://") then
				url = "https://" .. url
			end
			self.tradeQueryRequests:SearchWithURL(url, function(items, errMsg, query)
				if not self:FinishResultFetch(row_idx, fetchContext) then
					return
				end
				if errMsg then
					self:SetNotice(controls.pbNotice, "Error: " .. errMsg)
				else
					self:SetNotice(controls.pbNotice, "")
					self.lastQueries[row_idx] = query
					local selectedSlot = getSelectedSlot()
					local itemsSafe = self:FilterToSafeItems(items, selectedSlot and selectedSlot.slotName)
					self.resultTbl[row_idx] = itemsSafe
					self:StartResultEvaluation(row_idx)
				end
			end)
		end)
	local jewelUniques = {
		Megalomaniac = true,
		["Watcher's Eye"] = true,
	}
	controls["priceButton"..row_idx].enabled = function()
		local isAuthorized = main.api.authToken ~= nil
		local validURL = controls["uri"..row_idx].validURL
		local isSearching = self.resultFetchContexts[row_idx] ~= nil
		local isEvaluating = self.resultEvaluationContexts[row_idx] ~= nil
		local requiresJewelSlot = not slotTbl.unique or jewelUniques[slotTbl.slotName]
		local selectedJewelSlot = slotTbl.selectedJewelNodeId and self.itemsTab.sockets[slotTbl.selectedJewelNodeId]
		local hasRequiredJewelSlot = not slotTbl.unique or selectedJewelSlot and not selectedJewelSlot.inactive
		return isAuthorized and validURL and not isSearching and not isEvaluating
			and (hasRequiredJewelSlot or not requiresJewelSlot)
	end
	controls["priceButton"..row_idx].tooltipFunc = function(tooltip)
		tooltip:Clear()
		if not main.api.authToken then
			tooltip:AddLine(16, "You must log in to use the search feature")
		elseif not controls["uri"..row_idx].validURL then
			tooltip:AddLine(16, "Enter a valid trade URL")
		elseif jewelUniques[slotTbl.slotName] and (not slotTbl.selectedJewelNodeId or not self.itemsTab.sockets[slotTbl.selectedJewelNodeId] or self.itemsTab.sockets[slotTbl.selectedJewelNodeId].inactive) then
			tooltip:AddLine(16, "Requires an active Jewel Socket")
		end
	end
	local clampItemIndex = function(index)
		return m_min(m_max(index or 1, 1), self.sortedResultTbl[row_idx] and #self.sortedResultTbl[row_idx] or 1)
	end
	controls["changeButton" .. row_idx] = new("ButtonControl"):ButtonControl({ "LEFT", controls["name" .. row_idx], "LEFT" }, { 135 + 8, 0, 80, row_height }, "<< Search", function()
		self:ResetResultRow(row_idx)
	end)
	controls["changeButton"..row_idx].shown = function() return self.resultTbl[row_idx] and not self:IsResultRankingPending(row_idx) end
	controls["resultDropdown" .. row_idx] = new("DropDownControl"):DropDownControl({ "TOPLEFT", controls["changeButton" .. row_idx], "TOPRIGHT" }, { 8, 0, 351, row_height }, {}, function(index)
		self.itemIndexTbl[row_idx] = self.sortedResultTbl[row_idx][index].index
		self:SetFetchResultReturn(row_idx, self.itemIndexTbl[row_idx])
	end)
	controls["resultDropdown"..row_idx].enableDroppedWidth = true
	controls["resultDropdown"..row_idx].maxDroppedWidth = 600
	self:UpdateDropdownList(row_idx)
	local function addMegalomaniacCompareToTooltipIfApplicable(tooltip, result_index)
		if slotTbl.slotName ~= "Megalomaniac" then
			return
		end
		for _, evaluationEntry in ipairs(self:GetResultEvaluation(row_idx, result_index)) do
			tooltip:AddSeparator(10)
			local nodeDNs = evaluationEntry.DNs
			local nodeCombo = nodeDNs[1]
			for i = 2, #nodeDNs do
				nodeCombo = nodeCombo .. " ^8+^7 " .. nodeDNs[i]
			end
			self.itemsTab.build:AddStatComparesToTooltip(tooltip, self.onlyWeightedBaseOutput[row_idx][result_index], evaluationEntry.output, "^8Allocating ^7"..nodeCombo.."^8 will give You:", #nodeDNs + 2)
		end
	end
	local function addBenchCraftToTooltipIfApplicable(tooltip, result)
		local evaluation = result.evaluation and result.evaluation[1]
		if not evaluation or not evaluation.benchCraft then
			return
		end
		local textWidth = 0
		for _, line in ipairs(tooltip.lines) do
			if line.text then
				textWidth = m_max(textWidth, DrawStringWidth(line.size, line.font, line.text))
			end
		end
		local craftText, craftType = evaluation.benchCraft:match("^(.*)%s+%^8(%b())$")
		local craftLabel = evaluation.benchCraftReplaced and "^7Replace craft" or "^7Bench craft"
		local summary = { craftLabel .. (craftType and " ^8" .. craftType or "") .. ":" }
		for line in (craftText or evaluation.benchCraft):gmatch("[^\n]+") do
			t_insert(summary, "^7" .. line)
		end
		local noteLineCount = 0
		if evaluation.benchCraftItemString then
			t_insert(summary, colorCodes.TIP .. "Estimated with bench craft.")
			t_insert(summary, colorCodes.TIP .. "Tip: Hold Ctrl to compare items.")
			noteLineCount = 2
		end
		tooltip:AddSeparator(10)
		local maxWidth = tooltip.maxWidth
		tooltip.maxWidth = nil
		-- Keep the summary within the existing item text, wrapping before an oversized word.
		for index, text in ipairs(summary) do
			local size = index > #summary - noteLineCount and 14 or 16
			local line = ""
			for word in text:gmatch("%S+") do
				local nextLine = line == "" and word or line .. " " .. word
				if line ~= "" and DrawStringWidth(size, "VAR", nextLine) > textWidth then
					tooltip:AddLine(size, line)
					line = word
				else
					line = nextLine
				end
			end
			tooltip:AddLine(size, line)
		end
		tooltip.maxWidth = maxWidth
		return evaluation
	end
	-- Returns the listing with its evaluated bench craft applied and the set of crafted mod lines,
	-- keeping the listing's mod order so that a replaced craft takes the old craft's place.
	local function getBenchCraftedItem(evaluation, sourceItem)
		local craftedItem = new("Item"):Item(evaluation.benchCraftItemString)
		local craftedModLines = { }
		for _, lineIndex in ipairs(evaluation.benchCraftLineIndexes or { }) do
			local modLine = craftedItem.explicitModLines[lineIndex]
			if modLine then
				craftedModLines[modLine] = true
			end
		end
		local function lineKey(modLine)
			return table.concat({ modLine.line or "", tostring(modLine.prefix), tostring(modLine.suffix),
				tostring(modLine.fractured), tostring(modLine.crafted), modLine.modGroup or "" }, "\0")
		end
		local remaining = { }
		for _, modLine in ipairs(craftedItem.explicitModLines) do
			t_insert(remaining, modLine)
		end
		local ordered = { }
		local insertedReplacement = false
		for _, sourceModLine in ipairs(sourceItem.explicitModLines) do
			local sourceKey = lineKey(sourceModLine)
			local matchedIndex
			for index, previewModLine in ipairs(remaining) do
				if not craftedModLines[previewModLine] and lineKey(previewModLine) == sourceKey then
					matchedIndex = index
					break
				end
			end
			if matchedIndex then
				local previewModLine = t_remove(remaining, matchedIndex)
				t_insert(ordered, previewModLine)
			elseif sourceModLine.crafted and evaluation.benchCraftReplaced and not insertedReplacement then
				local replacementCraftLines = { }
				for _, previewModLine in ipairs(remaining) do
					if craftedModLines[previewModLine] then
						t_insert(replacementCraftLines, previewModLine)
					end
				end
				for index = #remaining, 1, -1 do
					if craftedModLines[remaining[index]] then
						t_remove(remaining, index)
					end
				end
				for _, previewModLine in ipairs(replacementCraftLines) do
					t_insert(ordered, previewModLine)
				end
				insertedReplacement = true
			end
		end
		for _, previewModLine in ipairs(remaining) do
			t_insert(ordered, previewModLine)
		end
		craftedItem.explicitModLines = ordered
		return craftedItem, craftedModLines
	end
	local function addListingPreviewIfApplicable(tooltip, evaluation, tooltipSlot, listingItem, result)
		if not evaluation or not evaluation.benchCraftItemString or not self:IsBenchCraftPreviewActive() then
			return
		end
		local previewTooltip = tooltip.listingPreviewTooltip or new("Tooltip"):Tooltip()
		tooltip.listingPreviewTooltip = previewTooltip
		previewTooltip:Clear()
		self.itemsTab:AddItemTooltip(previewTooltip, listingItem, tooltipSlot)
		previewTooltip:AddSeparator(10)
		previewTooltip:AddLine(14, colorCodes.TIP .. "Original listing")
		previewTooltip:AddLine(16, string.format("^7Price: %s %s", result.amount, result.currency))
		tooltip.comparisonTooltip = previewTooltip
	end
	controls["resultDropdown"..row_idx].tooltipFunc = function(tooltip, dropdown_mode, dropdown_index, dropdown_display_string)
		local sortedRow = self.sortedResultTbl[row_idx]
		if not sortedRow or not sortedRow[dropdown_index] then
			return
		end
		local pb_index = sortedRow[dropdown_index].index
		local result = self.resultTbl[row_idx] and self.resultTbl[row_idx][pb_index]
		if not result then
			return
		end
		local item = new("Item"):Item(result.item_string)
		tooltip:Clear()
		tooltip.childTooltips = nil
		local tooltipSlot = slotTbl.selectedJewelNodeId and self.itemsTab.sockets[slotTbl.selectedJewelNodeId] or activeSlot
		-- Show the item the score was computed for: the listing with its bench craft, if one was evaluated.
		local evaluation = result.evaluation and result.evaluation[1]
		local craftedItem, craftedModLines
		if evaluation and evaluation.benchCraftItemString then
			craftedItem, craftedModLines = getBenchCraftedItem(evaluation, item)
		end
		self.itemsTab:AddItemTooltip(tooltip, craftedItem or item, tooltipSlot)
		for _, line in ipairs(craftedModLines and tooltip.lines or { }) do
			if line.modLine and craftedModLines[line.modLine] and line.text then
				line.text = colorCodes.WARNING .. "[Craft] " .. StripEscapes(line.text)
			end
		end
		addMegalomaniacCompareToTooltipIfApplicable(tooltip, pb_index)
		local benchCraftEvaluation = addBenchCraftToTooltipIfApplicable(tooltip, result)
		addListingPreviewIfApplicable(tooltip, benchCraftEvaluation, tooltipSlot, item, result)
		tooltip:AddSeparator(10)
		local eval = result.evaluation
		if eval and eval[1] and eval[1].statDetails then
			local scorePercent = self:GetResultScorePercent(eval[1])
			local scoreColor = scorePercent and scorePercent >= 0 and colorCodes.POSITIVE or colorCodes.NEGATIVE
			tooltip:AddLine(16, "^7Score Breakdown:")
			for _, detail in ipairs(eval[1].statDetails) do
				local color = detail.percentChange >= 0 and colorCodes.POSITIVE or colorCodes.NEGATIVE
				tooltip:AddLine(16, s_format("  %s%s: %+.1f%%^7 (weight: %.2f)", color, detail.label, detail.percentChange, detail.weightMult))
			end
			if scorePercent then
				tooltip:AddLine(16, s_format("  %sOverall: %+.1f%%", scoreColor, scorePercent))
			end
			tooltip:AddSeparator(10)
		end
		tooltip:AddLine(16, string.format("^7Price: %s %s", result.amount, result.currency))
	end
	local function getSelectedResult()
		local resultIndex = self.itemIndexTbl[row_idx]
		local resultRow = self.resultTbl[row_idx]
		return resultIndex and resultRow and resultRow[resultIndex]
	end
	controls["importButton"..row_idx] = new("ButtonControl"):ButtonControl({ "TOPLEFT", controls["resultDropdown"..row_idx], "TOPRIGHT"}, {8, 0, 100, row_height}, "Import Item", function()
		local selectedResult = getSelectedResult()
		if not selectedResult or not selectedResult.item_string then
			return
		end
		self.itemsTab:CreateDisplayItemFromRaw(selectedResult.item_string)
		local item = self.itemsTab.displayItem
		-- pass "true" to not auto equip it as we will have our own logic
		self.itemsTab:AddDisplayItem(true)
		-- Autoequip it
		local jewelNodeId = slotTbl.nodeId or slotTbl.selectedJewelNodeId
		local slot = jewelNodeId and self.itemsTab.sockets[jewelNodeId] or self.itemsTab.slots[slotTbl.slotName]
		if slot and (jewelNodeId or slotTbl.slotName == slot.label) and slot:IsShown() and self.itemsTab:IsItemValidForSlot(item, slot.slotName) then
			slot:SetSelItemId(item.id)
			self.itemsTab:PopulateSlots()
			self.itemsTab:AddUndoState()
			self.itemsTab.build.buildFlag = true
		end
	end)
	controls["importButton"..row_idx].tooltipFunc = function(tooltip)
		tooltip:Clear()
		local selectedResult = getSelectedResult()
		if not selectedResult or not selectedResult.item_string then
			return
		end
		local item = new("Item"):Item(selectedResult.item_string)
		local tooltipSlot = slotTbl.selectedJewelNodeId and self.itemsTab.sockets[slotTbl.selectedJewelNodeId] or activeSlot
		self.itemsTab:AddItemTooltip(tooltip, item, tooltipSlot, true)
		addMegalomaniacCompareToTooltipIfApplicable(tooltip, self.itemIndexTbl[row_idx])
	end
	controls["importButton"..row_idx].enabled = function()
		local selectedResult = getSelectedResult()
		return selectedResult and selectedResult.item_string ~= nil or false
	end
	-- Whisper so we can copy to clipboard
	controls["whisperButton" .. row_idx] = new("ButtonControl"):ButtonControl(
		{ "TOPLEFT", controls["importButton" .. row_idx], "TOPRIGHT" }, { 8, 0, 155, row_height }, function()
			local itemResult = getSelectedResult()

			if not itemResult then return "" end

			local price = self.totalPrice[row_idx] and
				self.totalPrice[row_idx].amount .. " " .. self.totalPrice[row_idx].currency

			-- we also check the price type so we can prefer instant buyout over
			-- whisper
			if itemResult.whisper and (itemResult.priceType ~= "~b/o") then
				return price and "Whisper for " .. price or "Whisper"
			else
				return price and "Search for " .. price or "Search"
			end

		end, function()
			local itemResult = getSelectedResult()
			if not itemResult then
				return
			end
			if  itemResult.whisper and (itemResult.priceType ~= "~b/o") then
				Copy(itemResult.whisper)
			else
				local exactQuery = dkjson.decode(self.lastQueries[row_idx])
				-- use trade sum to get the specific item. both min and max
				-- weight on site uses floats but only shows integer in the api
				-- e.g. weight of 172.3 shows up as 172 in the api
				if exactQuery.query.stats[1].type == "weight" then
					exactQuery.query.stats[1].value = { min = floor(itemResult.weight, 1) - 1, max = round(itemResult.weight, 1) + 1 }
				end
				-- also apply trader name. this should make false positives
				-- extremely unlikely. this doesn't seem to take up a filter slot
				exactQuery.query.filters = exactQuery.query.filters or { }
				exactQuery.query.filters.trade_filters = exactQuery.query.filters.trade_filters or { filters = { } }
				exactQuery.query.filters.trade_filters.filters = exactQuery.query.filters.trade_filters.filters or { }
				exactQuery.query.filters.trade_filters.filters.account = { input = itemResult.trader }

				local encodedUrl = self.tradeQueryRequests:buildUrl(self.hostName .. "trade/search", self.pbRealm, self.pbLeague,
					tradeHelpers.B64GzipEncode(dkjson.encode(exactQuery.query)))

				Copy(encodedUrl)
				OpenURL(encodedUrl)
			end
		end)

	controls["whisperButton" .. row_idx].tooltipFunc = function(tooltip)
		tooltip:Clear()
		tooltip.center = true
		local itemResult = getSelectedResult()
		if not itemResult then
			return
		end
		local text = itemResult.whisper and "Copies the item purchase whisper to the clipboard" or
			"Opens the search page to show the item"
		tooltip:AddLine(16, text)
	end
end

-- Method to update the Total Price string sum of all items
function TradeQueryClass:GetTotalPriceString()
	local text = ""
	-- sum up prices
	local prices = {}
	for _, entry in pairs(self.totalPrice) do
		if prices[entry.currency] then
			prices[entry.currency] = prices[entry.currency] + entry.amount
		else
			prices[entry.currency] = entry.amount
		end
	end

	-- try to sort by the value of each currency, i.e. 1 mirror > 9999 div, 1 chaos > 123 ex
	-- if currency data isn't available, just sort by currency name
	local currencies = {}
	for currency, _ in pairs(prices) do
		table.insert(currencies, currency)
	end
	local currencyMap = self.pbCurrencyConversion[self.pbRealm] and
		self.pbCurrencyConversion[self.pbRealm][self.pbLeague]
		or {}
	table.sort(currencies, function(a, b)
		if currencyMap[a] and currencyMap[b] then
			return currencyMap[a] > currencyMap[b]
		else
			return a > b
		end
	end)
	for _, currency in ipairs(currencies) do
		local value = prices[currency]
		text = text .. tostring(value) .. " " .. currency .. ", "
	end
	if text ~= "" then
		text = text:sub(1, -3)
	end
	return text
end

-- Method to update realms and leagues
function TradeQueryClass:UpdateRealms()
	local function setRealmDropList()
		self.realmDropList = {}
		for realm, _ in pairs(self.realmIds) do
			-- place PC as the first entry
			if realm == "PC" then
				t_insert(self.realmDropList, 1, realm)
			else
				t_insert(self.realmDropList, realm)
			end
		end
		self.controls.realm:SetList(self.realmDropList)
		-- invalidate selIndex to trigger select function call in the SetSel
		-- DropDownControl doesn't check if the inner list has changed so selecting the first item doesn't count as an update after list refresh
		self.controls.realm.selIndex = nil
		self.controls.realm:SetSel(self.pbRealmIndex)
	end

	-- use trade leagues api to get trade leagues including private leagues is valid.
	self.allLeagues = {}
	for _, realmId in pairs (self.realmIds) do
		self.tradeQueryRequests:FetchLeagues(realmId, function(leagues, errMsg)
			if errMsg then
				self:SetNotice(self.controls.pbNotice, "Using Fallback Error while fetching league list: "..errMsg)
			end
			for _, league in ipairs(leagues) do
				if not self.allLeagues[realmId] then self.allLeagues[realmId] = {} end
				t_insert(self.allLeagues[realmId], league)
			end
			setRealmDropList()

		end)
	end

	-- perform a generic search to make sure the authorization is valid.
	self.tradeQueryRequests:PerformSearch("pc", "Standard", [[{"query":{"status":{"option":"online"},"stats":[{"type":"and","filters":[]}]},"sort":{"price":"asc"}}]], function(response, errMsg)
		if errMsg then
			-- a 403 here likely means that the user has an outdated scope
			if errMsg == "Response code: 403" then
				main.api:ResetDetails()
				errMsg = errMsg .. "\nPlease re-authenticate"
			end
			self:SetNotice(self.controls.pbNotice, "Error: " .. tostring(errMsg))
		end
	end)
end
