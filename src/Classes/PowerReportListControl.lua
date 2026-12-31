-- Path of Building
--
-- Class: Power Report
-- Power Report control.
--

local t_insert = table.insert
local t_remove = table.remove
local t_sort = table.sort

---@class PowerReportListControl: ListControl
local PowerReportListClass = newClass("PowerReportListControl", "ListControl")

function PowerReportListClass:PowerReportListControl(anchor, rect, nodeSelectCallback)
	self:ListControl(anchor, rect, 16, "VERTICAL", false)

	local width = rect[3]
	self.powerColumn = { width = width * 0.16, label = "", sortable = true }
	self.colList = {
		{ width = width * 0.15, label = "Type", sortable = true },
		{ width = width * 0.45, label = "Node Name" },
		self.powerColumn,
		{ width = width * 0.05, label = "Points", sortable = true },
		{ width = width * 0.16, label = "Per Point", sortable = true },
	}
	self.colLabels = true
	self.nodeSelectCallback = nodeSelectCallback
	self.showClusters = false
	self.showMasteries = true
	self.allocated = false
	self.label = "Building Tree..."
	
	local function filterChanged()
		self.sortColumn = 3 -- Sort by power
		if self.onFilter then
			self.onFilter()
		else
			self:ReList()
			self:ReSort(3)
		end
	end
	self.controls.filterSelect = new("DropDownControl"):DropDownControl({"BOTTOMRIGHT", self, "TOPRIGHT"}, {0, -2, 200, 20},
		{ "Show Unallocated", "Show Unallocated & Clusters", "Show Allocated" },
		function(index, value)
			self.showClusters = index == 2
			self.allocated = index == 3
			filterChanged()
		end)
	self.controls.masteryCheck = new("CheckBoxControl"):CheckBoxControl({"RIGHT", self.controls.filterSelect, "LEFT"}, {-120, 0, 18}, "Show Masteries:", function(state)
		self.showMasteries = state
		filterChanged()
	end, nil, true)
	return self
end

function PowerReportListClass:SetReport(stat, report, formatPower, pathScoresReady)
	if self.reportStat ~= stat then
		self.sortColumn = nil
		self.reportStat = stat
	end
	self.pathScoresReady = pathScoresReady ~= false
	self.colList[5].label = self.pathScoresReady and "Per Point" or "Calc. Per Point"
	self.powerColumn.label = stat and stat.label or ""
	self.originalList = report or {}
	self.formatPower = formatPower

	if stat and stat.stat then
		self.label = report and "Click to focus node on tree" or "Building Tree..."
		if report and not self.pathScoresReady then
			self.label = "Click Calc. Per Point to calculate paths"
		end
	else
		self.label = "^7\""..self.powerColumn.label.."\" not supported.  Select a specific stat from the dropdown."
	end

	self:ReList()
	if report and self.sortColumn and (self.sortColumn ~= 5 or self.pathScoresReady) then
		self:ReSort(self.sortColumn)
	end
end

function PowerReportListClass:ReSort(colIndex)
	self.sortColumn = colIndex
	if colIndex == 5 and self.pathScoresReady == false then
		if self.requestPathPower then
			self.requestPathPower()
		end
		return
	end
	-- Reverse power sort for allocated because it uses negative numbers
	local compare = self.allocated and 
		function(a, b) return a < b end
		or function(a, b) return a > b end

	if colIndex == 1 then
		t_sort(self.list, function (a,b)
			if a.type == b.type then
				return compare(a.power, b.power)
			end
			return a.type < b.type
		end)
	elseif colIndex == 3 then
		t_sort(self.list, function (a,b)
			return compare(a.power, b.power)
		end)
	elseif colIndex == 4 then
		t_sort(self.list, function (a,b)
			if a.pathDist == "Anoint" or a.pathDist == "Cluster" then
				return false
			end
			if b.pathDist == "Anoint" or b.pathDist == "Cluster" then
				return true
			end
			if a.pathDist == b.pathDist then
				return compare(a.power, b.power)
			end
			return a.pathDist < b.pathDist
		end)
	elseif colIndex == 5 then
		t_sort(self.list, function (a,b)
			if a.pathPower == b.pathPower and type(a.pathDist) == "number" and type(b.pathDist) == "number" then
				return a.pathDist < b.pathDist
			end
			return compare(a.pathPower, b.pathPower)
		end)
	end
end

function PowerReportListClass:ReList()
	self.list = { }
	if not self.originalList then
		return
	end

	for _, item in ipairs(self.originalList) do
		local insert = item.power > 0
		if not self.showClusters and item.pathDist == "Cluster" then
			insert = false
		end
		if self.allocated then
			insert = item.allocated
		elseif item.allocated then
			insert = false
		end
		if not self.showMasteries and item.type == "Mastery" then
			insert = false
		end

		if insert then
			t_insert(self.list, item)
		end
	end
end

function PowerReportListClass:OnSelClick(index, report, doubleClick)
	if self.nodeSelectCallback then
		self.nodeSelectCallback(report)
	end
end

function PowerReportListClass:GetRowValue(column, index, report)
	if column == 3 then
		report.powerStr = report.powerStr or (self.formatPower and self.formatPower(report.power))
		return report.powerStr or ""
	elseif column == 5 then
		if self.pathScoresReady == false then
			return "--"
		end
		report.pathPowerStr = report.pathPowerStr or (self.formatPower and self.formatPower(report.pathPower))
		return report.pathPowerStr or ""
	end
	return column == 1 and report.type
		or column == 2 and report.name
		or column == 4 and (report.pathDist == 1000 and "Anoint" or report.pathDist)
		or ""
end

function PowerReportListClass:AddValueTooltip(tooltip, _, node)
	if main.popups[1] then
		tooltip:Clear()
		return
	end
	if tooltip:CheckForUpdate(node) and node.sd then
		for _, line in ipairs(node.sd) do
			tooltip:AddLine(16, line)
		end
	end
end
