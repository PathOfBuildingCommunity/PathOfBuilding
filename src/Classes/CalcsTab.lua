-- Path of Building
--
-- Module: Calcs Tab
-- Calculations breakdown tab for the current build.
--
local pairs = pairs
local ipairs = ipairs
local t_insert = table.insert
local m_max = math.max
local m_floor = math.floor

local POWER_METRIC_CACHE_MAX_ENTRIES = 10000
local POWER_INPUT_GRACE_MS = 200
local FULL_POWER_REPORT_GC_PAUSE = 220
local powerReportCollectorPrimed = setmetatable({ }, { __mode = "k" })

-- The Life checkpoint also finalises Mana and the player attributes.
-- Leech and minion stats still need the offence or minion pass.
local playerStatCheckpoints = {
	Life = "Life", Mana = "Life", Str = "Life", Dex = "Life", Int = "Life", TotalAttr = "Life",
	Armour = "Defence", Evasion = "Defence", EnergyShield = "Defence", EnergyShieldRecoveryCap = "Defence",
	LifeRegen = "Defence", ManaRegen = "Defence", EnergyShieldRegen = "Defence", Ward = "Defence",
	BlockChance = "Defence", SpellBlockChance = "Defence", SpellSuppressionChance = "Defence",
	EffectiveMovementSpeedMod = "Defence", LightRadiusMod = "Defence",
	TotalEHP = "TotalEHP", SecondMinimalMaximumHitTaken = "TotalEHP", PhysicalTakenHit = "TotalEHP",
	LightningTakenHit = "TotalEHP", ColdTakenHit = "TotalEHP", FireTakenHit = "TotalEHP", ChaosTakenHit = "TotalEHP",
}
local checkpointOrder = { Life = 1, Defence = 2, TotalEHP = 3 }

local buffModeDropList = {
	{ label = "Unbuffed", buffMode = "UNBUFFED" },
	{ label = "Buffed", buffMode = "BUFFED" },
	{ label = "In Combat", buffMode = "COMBAT" },
	{ label = "Effective DPS", buffMode = "EFFECTIVE" } 
}

---@class CalcsTab: UndoHandler, ControlHost, Control
---@field powerStat PowerStat?
---@field nodePowerMaxDepth integer? Maximum distance for power report
local CalcsTabClass = newClass("CalcsTab", "UndoHandler", "ControlHost", "Control")

---@param build Build
function CalcsTabClass:CalcsTab(build)
	self:UndoHandler()
	self:ControlHost()
	self:Control()

	self.build = build

	self.calcs = require("Modules.Calcs")

	self.input = { }
	self.input.skill_number = 1
	self.input.misc_buffMode = "EFFECTIVE"

	self.colWidth = 230
	self.sectionList = { }

	self.controls.search = new("EditControl"):EditControl({"TOPLEFT",self,"TOPLEFT"}, {4, 5, 260, 20}, "", "Search", "%c", 100, nil, nil, nil, true)
	t_insert(self.controls, self.controls.search)

	-- Special section for skill/mode selection
	self:NewSection(3, "SkillSelect", 1, colorCodes.NORMAL, {{ defaultCollapsed = false, label = "View Skill Details", data = {
		{ label = "Socket Group", { controlName = "mainSocketGroup", 
			control = new("DropDownControl"):DropDownControl(nil, {0, 0, 300, 16}, nil, function(index, value)
				self.input.skill_number = index
				self:AddUndoState()
				self.build.buildFlag = true
			end) {
				tooltipFunc = function(tooltip, mode, index, value)
					local socketGroup = self.build.skillsTab.socketGroupList[index]
					if socketGroup and tooltip:CheckForUpdate(socketGroup, self.build.outputRevision) then
						self.build.skillsTab:AddSocketGroupTooltip(tooltip, socketGroup)
					end
				end
			}
		}, },
		{ label = "Active Skill", { controlName = "mainSkill", 
			control = new("DropDownControl"):DropDownControl(nil, {0, 0, 300, 16}, nil, function(index, value)
				local mainSocketGroup = self.build.skillsTab.socketGroupList[self.input.skill_number]
				mainSocketGroup.mainActiveSkillCalcs = index
				self.build.buildFlag = true
			end)
		}, },
		{ label = "Skill Part", playerFlag = "multiPart", { controlName = "mainSkillPart", 
			control = new("DropDownControl"):DropDownControl(nil, {0, 0, 250, 16}, nil, function(index, value)
				local mainSocketGroup = self.build.skillsTab.socketGroupList[self.input.skill_number]
				local srcInstance = mainSocketGroup.displaySkillListCalcs[mainSocketGroup.mainActiveSkillCalcs].activeEffect.srcInstance
				srcInstance.skillPartCalcs = index
				self:AddUndoState()
				self.build.buildFlag = true
			end)
		}, },{ label = "Skill Stages", playerFlag = "multiStage", { controlName = "mainSkillStageCount",
			control = new("EditControl"):EditControl(nil, {0, 0, 52, 16}, nil, nil, "%D", nil, function(buf)
				local mainSocketGroup = self.build.skillsTab.socketGroupList[self.input.skill_number]
				local srcInstance = mainSocketGroup.displaySkillListCalcs[mainSocketGroup.mainActiveSkillCalcs].activeEffect.srcInstance
				srcInstance.skillStageCountCalcs = tonumber(buf)
				self:AddUndoState()
				self.build.buildFlag = true
			end)
		}, },
		{ label = "Active Mines", playerFlag = "mine", { controlName = "mainSkillMineCount",
			control = new("EditControl"):EditControl(nil, {0, 0, 52, 16}, nil, nil, "%D", nil, function(buf)
				local mainSocketGroup = self.build.skillsTab.socketGroupList[self.input.skill_number]
				local srcInstance = mainSocketGroup.displaySkillListCalcs[mainSocketGroup.mainActiveSkillCalcs].activeEffect.srcInstance
				srcInstance.skillMineCountCalcs = tonumber(buf)
				self:AddUndoState()
				self.build.buildFlag = true
			end)
		}, },
		{ label = "Show Minion Stats", flag = "haveMinion", { controlName = "showMinion", 
			control = new("CheckBoxControl"):CheckBoxControl(nil, {0, 0, 18}, nil, function(state)
				self.input.showMinion = state
				self:AddUndoState()
			end, "Show stats for the minion instead of the player.")
		}, },
		{ label = "Minion", flag = "minion", { controlName = "mainSkillMinion",
			control = new("DropDownControl"):DropDownControl(nil, {0, 0, 160, 16}, nil, function(index, value)
				local mainSocketGroup = self.build.skillsTab.socketGroupList[self.input.skill_number]
				local srcInstance = mainSocketGroup.displaySkillListCalcs[mainSocketGroup.mainActiveSkillCalcs].activeEffect.srcInstance
				if value.itemSetId then
					srcInstance.skillMinionItemSetCalcs = value.itemSetId
				else
					srcInstance.skillMinionCalcs = value.minionId
				end
				self:AddUndoState()
				self.build.buildFlag = true
			end)
		} },
		{ label = "Spectre Library", flag = "spectre", { controlName = "mainSkillMinionLibrary",
			control = new("ButtonControl"):ButtonControl(nil, {0, 0, 100, 16}, "Manage Spectres...", function()
				self.build:OpenSpectreLibrary()
			end)
		} },
		{ label = "Minion Skill", flag = "haveMinion", { controlName = "mainSkillMinionSkill",
			control = new("DropDownControl"):DropDownControl(nil, {0, 0, 200, 16}, nil, function(index, value)
				local mainSocketGroup = self.build.skillsTab.socketGroupList[self.input.skill_number]
				local srcInstance = mainSocketGroup.displaySkillListCalcs[mainSocketGroup.mainActiveSkillCalcs].activeEffect.srcInstance
				srcInstance.skillMinionSkillCalcs = index
				self:AddUndoState()
				self.build.buildFlag = true
			end)
		} },
		{ label = "Calculation Mode", { 
			controlName = "mode", 
			control = new("DropDownControl"):DropDownControl(nil, {0, 0, 100, 16}, buffModeDropList, function(index, value)
				self.input.misc_buffMode = value.buffMode
				self:AddUndoState()
				self.build.buildFlag = true
			end, [[
This controls the calculation of the stats shown in this tab.
The stats in the sidebar are always shown in Effective DPS mode, regardless of this setting.

Unbuffed: No auras, buffs, or other support skills or effects will apply. This is equivalent to standing in town.
Buffed: Aura and buff skills apply. This is equivalent to standing in your hideout with auras and buffs turned on.
In Combat: Charges and combat buffs such as Onslaught will also apply. This will show your character sheet stats in combat.
Effective DPS: Curses and enemy properties (such as resistances and status conditions) will also apply. This estimates your true DPS.]]) 
		}, },
		{ label = "Aura and Buff Skills", flag = "buffs", textSize = 12, { format = "{output:BuffList}", { breakdown = "SkillBuffs" } }, },
		{ label = "Combat Buffs", flag = "combat", textSize = 12, { format = "{output:CombatList}" }, },
		{ label = "Curses and Debuffs", flag = "effective", textSize = 12, { format = "{output:CurseList}", { breakdown = "SkillDebuffs" } }, },
	}}}, function(section)
		self.build:RefreshSkillSelectControls(section.controls, self.input.skill_number, "Calcs")
		section.controls.showMinion.state = self.input.showMinion
		section.controls.mode:SelByValue(self.input.misc_buffMode, "buffMode")
	end)

	-- Add sections from the CalcSections module
	local sectionData = LoadModule("Modules/CalcSections")
	for _, section in ipairs(sectionData) do
		self:NewSection(unpack(section))
	end

	self.controls.breakdown = new("CalcBreakdownControl"):CalcBreakdownControl(self)

	self.controls.scrollBar = new("ScrollBarControl"):ScrollBarControl({"TOPRIGHT",self,"TOPRIGHT"}, {0, 0, 18, 0}, 50, "VERTICAL", true)
	self.powerBuilderInitialized = nil
	return self
end

function CalcsTabClass:Load(xml, dbFileName)
	for _, node in ipairs(xml) do
		if type(node) == "table" then
			if node.elem == "Input" then
				if not node.attrib.name then
					launch:ShowErrMsg("^1Error parsing '%s': 'Input' element missing name attribute", dbFileName)
					return true
				end
				if node.attrib.number then
					self.input[node.attrib.name] = tonumber(node.attrib.number)
				elseif node.attrib.string then
					self.input[node.attrib.name] = node.attrib.string
				elseif node.attrib.boolean then
					self.input[node.attrib.name] = node.attrib.boolean == "true"
				else
					launch:ShowErrMsg("^1Error parsing '%s': 'Input' element missing number, string or boolean attribute", dbFileName)
					return true
				end
			elseif node.elem == "Section" then
				if not node.attrib.id then
					launch:ShowErrMsg("^1Error parsing '%s': 'Section' element missing id attribute", dbFileName)
					return true
				end
				for _, section in ipairs(self.sectionList) do
					if section.id == node.attrib.id and node.attrib.subsection then
						for _, subsection in ipairs(section.subSection) do
							if subsection.id == node.attrib.subsection then
								subsection.collapsed = node.attrib.collapsed == "true"
								break
							end
						end
						break
					end
				end
			end
		end
	end
	self:ResetUndo()
end

function CalcsTabClass:Save(xml)
	for k, v in pairsSortByKey(self.input) do
		local child = { elem = "Input", attrib = {name = k} }
		if type(v) == "number" then
			child.attrib.number = tostring(v)
		elseif type(v) == "boolean" then
			child.attrib.boolean = tostring(v)
		else
			child.attrib.string = tostring(v)
		end
		t_insert(xml, child)
	end
	for _, section in ipairs(self.sectionList) do
		for _, subSection in ipairs(section.subSection) do
			t_insert(xml, { elem = "Section", attrib = {
				id = section.id,
				subsection = subSection.id,
				collapsed = tostring(subSection.collapsed),
			} })
		end
	end
end

function CalcsTabClass:Draw(viewPort, inputEvents)
	self.x = viewPort.x
	self.y = viewPort.y
	self.width = viewPort.width
	self.height = viewPort.height

	-- Arrange the sections
	local baseX = viewPort.x + 4
	local baseY = viewPort.y + 30
	local maxCol = m_floor(viewPort.width / (self.colWidth + 8))
	if main.portraitMode then maxCol = 3 end
	local colY = { }
	local maxY = 0
	for _, section in ipairs(self.sectionList) do
		section:UpdateSize()
		if section.enabled and not section.isOverlay then
			local col
			if section.group == 1 then
				-- Group 1: Offense or 3 wide sections
				-- This group is put into the first 3 columns, with each section placed into the highest available location
				col = 1
				if section.width == self.colWidth then -- if 1 col wide
					local minY = colY[col] or baseY
					for c = 2, 3 do
						if (colY[c] or baseY) < minY then
							col = c
							minY = colY[c] or baseY
						end
					end
				else
					for c = 2, 3 do
						colY[col] = m_max(colY[col] or baseY, colY[c] or baseY)
					end
				end
			elseif section.group == 2 then
				-- Group 2: Defense (the first 4 sections)
				-- This group is put entirely into the 4th column
				if maxCol >= 4 then
					col = 4
				end
			elseif section.group == 3 then
				-- Group 3: Defense (the remaining sections)
				-- This group is put into a 5th column if there's room for one, otherwise they are handled separately
				if maxCol >= 5 then
					col = 5
				end
			end
			if col then
				section.x = baseX + (self.colWidth + 8) * (col - 1)
				section.y = colY[col] or baseY
				for c = col, col + section.widthCols - 1 do
					colY[c] = section.y + section.height + 8
				end
				maxY = m_max(maxY, colY[col])
			end
		end
	end
	if maxCol < 5 then
		-- There's no room for a 5th column
		-- Each section from group 3 will instead be placed into column 4 if there's room, otherwise they'll be put in columns 1-3
		for c = 1, 3 do
			colY[c] = m_max(colY[1], colY[2], colY[3])
		end
		for _, section in ipairs(self.sectionList) do
			if section.enabled and not section.isOverlay and (main.portraitMode and section.group == 2 or section.group == 3) then
				local col = 3
				if colY[col] + section.height + 4 >= m_max(viewPort.y + viewPort.height, maxY) then
					-- No room in the 4th column, find the highest available location in columns 1-4
					local minY = colY[col]
					for c = 3, 1, -1 do
						if colY[c] < minY then
							col = c
							minY = colY[c]
						end
					end
				end
				section.x = baseX + (self.colWidth + 8) * (col - 1)
				section.y = colY[col]
				colY[col] = section.y + section.height + 8
				maxY = m_max(maxY, colY[col])
			end
		end
	end
	self.controls.scrollBar.height = viewPort.height
	self.controls.scrollBar:SetContentDimension(maxY - (baseY - 26), viewPort.height)
	for _, section in ipairs(self.sectionList) do
		if not section.isOverlay then
			-- Give sections their actual Y position and let them update
			section.y = section.y - self.controls.scrollBar.offset
			section:UpdatePos()
		end
	end
	
	self.controls.search.y = 4 - self.controls.scrollBar.offset

	for _, event in ipairs(inputEvents) do
		if event.type == "KeyDown" then
			if event.key == "z" and IsKeyDown("CTRL") then
				self:Undo()
				self.build.buildFlag = true
			elseif event.key == "y" and IsKeyDown("CTRL") then
				self:Redo()
				self.build.buildFlag = true
			elseif event.key == "f" and IsKeyDown("CTRL") then
				self:SelectControl(self.controls.search)
			end
		end
	end
	self:ProcessControlsInput(inputEvents, viewPort)
	for _, event in ipairs(inputEvents) do
		if event.type == "KeyUp" then
			if self.controls.scrollBar:IsScrollDownKey(event.key) then
				self.controls.scrollBar:Scroll(1)
			elseif self.controls.scrollBar:IsScrollUpKey(event.key) then
				self.controls.scrollBar:Scroll(-1)
			end
		end
	end

	main:DrawBackground(viewPort)

	if not self.displayPinned then
		self.displayData = nil
	end

	local breakdown = self.controls.breakdown
	local overlayBreakdown = breakdown.sourceData and breakdown.sourceData.calcSection and breakdown.sourceData.calcSection.isOverlay
	if overlayBreakdown then
		breakdown.shown = false
	end
	self:DrawControls(viewPort, self.selControl)
	if overlayBreakdown then
		breakdown.shown = true
	end

	if self.displayData then
		if self.displayPinned and not self.selControl then
			self:SelectControl(self.controls.breakdown)
		end
	else
		self.controls.breakdown:SetBreakdownData()
	end
end

function CalcsTabClass:NewSection(width, ...)
	local section = new("CalcSectionControl"):CalcSectionControl(self, width * self.colWidth + 8 * (width - 1), ...)
	section.widthCols = width
	t_insert(self.controls, section)
	t_insert(self.sectionList, section)
end

function CalcsTabClass:ClearDisplayStat()
	self.displayData = nil
	self.displayPinned = nil
	self.controls.breakdown:SetBreakdownData()
end

function CalcsTabClass:SetDisplayStat(displayData, pin)
	if not displayData or (not pin and self.displayPinned) then
		return
	end
	if pin and self.displayPinned and self.displayData == displayData then
		self:ClearDisplayStat()
		return
	end
	self.displayData = displayData
	self.displayPinned = pin
	self.controls.breakdown:SetBreakdownData(displayData, pin)
end

function CalcsTabClass:CheckFlag(obj, actor, player)
	actor = actor or (self.input.showMinion and self.calcsEnv.minion or self.calcsEnv.player)
	local skillFlags = actor.mainSkill.skillFlags
	if obj.flag and not skillFlags[obj.flag] then
		return
	end
	if obj.flagList then
		for _, flag in ipairs(obj.flagList) do
			if not skillFlags[flag] then
				return
			end
		end
	end
	if obj.playerFlag and not (player or self.calcsEnv.player).mainSkill.skillFlags[obj.playerFlag] then
		return
	end
	if obj.notFlag and skillFlags[obj.notFlag] then
		return
	end
	if obj.notFlagList then
		for _, flag in ipairs(obj.notFlagList) do
			if skillFlags[flag] then
				return
			end
		end
	end
	if obj.haveOutput then
		local ns, var = obj.haveOutput:match("^(%a+)%.(%a+)$")
		if ns then
			if not actor.output[ns] or not actor.output[ns][var] or actor.output[ns][var] == 0 then
				return
			end
		elseif not actor.output[obj.haveOutput] or actor.output[obj.haveOutput] == 0 then
			return
		end
	end
	return true
end

function CalcsTabClass:SearchMatch(txt)
	local searchStr = self.controls.search.buf:lower()
	return string.len(searchStr) > 0 and txt:lower():find(searchStr, 1, true)
end

-- Build the calculation output tables
function CalcsTabClass:BuildOutput()
	-- The normal output revision is the ownership boundary for report
	-- candidates.  Rebuilding MAIN/CALCS changes every candidate's context,
	-- even when an individual node happens to have the same modifiers.
	self.powerMetricCache = nil
	self.fullDPSPowerCache = nil
	self.clusterPower = nil
	self.reusePowerScores = nil
	self.powerBuildFlag = true
	self.powerBuilder = nil
	if self.build.treeTab and self.build.treeTab.powerReportRevision then
		self.build.treeTab:RefreshPowerReport()
	end

	--[[
	local start = GetTime()
	SetProfiling(true)
	for i = 1, 1000  do
		self.calcs.buildOutput(self.build, "MAIN")
	end
	SetProfiling(false)
	ConPrintf("Calc time: %d ms", GetTime() - start)
	--]]

	for _, node in pairs(self.build.spec.nodes) do
		-- Set default final mod list for all nodes; some may not be set during the main pass
		node.finalModList = node.modList
	end

	self.mainEnv = self.calcs.buildOutput(self.build, "MAIN")
	self.mainOutput = self.mainEnv.player.output
	self.calcsEnv = self.calcs.buildOutput(self.build, "CALCS")
	self.calcsOutput = self.calcsEnv.player.output

	if self.displayData then
		self.controls.breakdown:SetBreakdownData()
		self.controls.breakdown:SetBreakdownData(self.displayData, self.displayPinned)
	end
	
	-- Retrieve calculator functions
	local miscCalcFunc, miscCalcBase = self.calcs.getMiscCalculator(self.build)
	self.miscCalculator = { miscCalcFunc, miscCalcBase }
end

-- Controls the coroutine that calculates node power
---@param inputActive boolean? True while the passive tree is being interacted with.
function CalcsTabClass:BuildPower(inputActive)
	if self.powerBuildFlag then
		self.powerBuildFlag = false
		local reuse = self.reusePowerScores
		self.reusePowerScores = nil
		if not reuse then
			self.powerMax = nil
		end
		self.powerBuilderGeneration = (self.powerBuilderGeneration or 0) + 1
		local generation = self.powerBuilderGeneration
		local list = self.build.treeTab.controls.powerReportList
		self.powerHeatMapOnly = not list.shown
		self.powerBuilder = coroutine.create(function(tab)
			return tab:PowerBuilder(nil, generation, list, reuse)
		end)
	end
	if self.powerBuilder then
		local now = GetTime()
		if inputActive then
			self.powerInputUntil = now + POWER_INPUT_GRACE_MS
		end
		local nearbyPreview = self.powerStat and self.powerStat.requiresFullDPS and not self.fullDPSPathsRequested
			and self.nodePowerMaxDepth and self.nodePowerMaxDepth <= 3
		self.powerTimeBudget = self.powerInputUntil and now < self.powerInputUntil and 8 or (nearbyPreview and 12 or 100)
		local generation = self.powerBuilderGeneration
		local previousGCPause
		if self.powerStat and self.powerStat.requiresFullDPS and not self.nodePowerMaxDepth then
			-- Prime the first collection before the heap reaches the ordinary threshold.
			-- Later collections use the report pause while the calculator is running.
			previousGCPause = collectgarbage("setpause", FULL_POWER_REPORT_GC_PAUSE)
			if not powerReportCollectorPrimed[self.powerBuilder] and collectgarbage("step", 0) then
				powerReportCollectorPrimed[self.powerBuilder] = true
			end
		end
		local res, errMsg = coroutine.resume(self.powerBuilder, self)
		if previousGCPause then
			collectgarbage("setpause", previousGCPause)
		end
		if launch.devMode and not res then
			error(errMsg)
		end
		if coroutine.status(self.powerBuilder) == "dead" then
			self.powerBuilder = nil
			if generation == self.powerBuilderGeneration and self.build.powerBuilderCallback then
				self.build.powerBuilderCallback()
			end
		end
	end
end

local function masteryIdentity(node, effect)
	return "mastery:" .. node.id .. ":" .. effect.id
end

-- Include the selected mastery without constructing its modifiers on a hit.
local function pathMetricKey(nodes, removing, mastery)
	local ids = { mastery }
	for node in pairs(nodes) do
		ids[#ids + 1] = node.powerReportIdentity or tostring(node.id)
	end
	table.sort(ids)
	return (removing and "-" or "+") .. table.concat(ids, ",")
end

local function nodePowerCacheKey(node, radiusNodes, effect)
	if radiusNodes[node.id] or node.conqueredBy or node.isTattoo or node.overrideType
		or (node.type ~= "Normal" and node.type ~= "Notable" and node.type ~= "Mastery") then
		return node
	end
	if effect then
		-- An unselected mastery comes from the tree's parsed effect, not
		-- the node's list of all available options.
		for _, mod in ipairs(effect.modList) do
			if mod.type == "LIST" then
				return node
			end
		end
		return "mastery|" .. (node.ascendancyName or "") .. "|" .. node.name .. "|" .. effect.id
	end
	local key = { node.alloc and "remove" or "add", node.type, node.ascendancyName or "", node.type == "Mastery" and node.name or "" }
	for _, mod in ipairs(node.modList) do
		-- Granted skills and other structured effects can depend on their source node.
		if mod.type == "LIST" then
			return node
		end
		-- modKey omits modifiers added later, such as cluster small-passive effect.
		t_insert(key, "[" .. modLib.formatMod(mod) .. "]")
	end
	return table.concat(key, "|")
end

-- Estimate the offensive and defensive power of all unallocated nodes
---@param disableRelevance boolean? Private validation opt-out; never persisted.
---@param reportGeneration integer? Generation owned by BuildPower.
---@param list PowerReportListControl? Omit for a complete synchronous report.
---@param reuse boolean? The view changed or the same search expanded.
function CalcsTabClass:PowerBuilder(disableRelevance, reportGeneration, list, reuse)
	reportGeneration = reportGeneration or self.powerBuilderGeneration
	local function reportCancelled()
		return reportGeneration and self.powerBuilderGeneration ~= reportGeneration
	end
	if reportCancelled() then
		return
	end
	local useFullDPS = self.powerStat and self.powerStat.requiresFullDPS or false
	local useSingleStat = self.powerStat and self.powerStat.stat and not self.powerStat.ignoreForNodes
	local stat = useSingleStat and self.powerStat.stat
	-- The tree always needs unallocated singles, including masteries. Only
	-- the visible report needs removals, cluster templates and whole paths.
	local report = useSingleStat and (not list or list.shown)
	local removals = report and (not list or list.allocated)
	local clusters = report and (not list or list.showClusters)
	local masteries = not list or list.showMasteries
	local paths = report and (not list or not useFullDPS or self.fullDPSPathsRequested)
	local addPaths = paths and (not list or not list.allocated)
	local calcOptions = {
		skipEHP = not (self.powerStat and self.powerStat.requiresEHP),
		skipFullDPS = not useFullDPS,
		stopAfterPlayerStat = playerStatCheckpoints[stat],
	}
	local calcFunc, calcBase = self:GetMiscCalculator()
	local baseValue = useSingleStat and data.powerStatList.GetFromOutput(calcBase, self.powerStat)
	local metrics
	local cacheField
	local finishedStats = { }
	if stat ~= "FullDPS" then
		cacheField = "powerMetricCache"
		-- The other metrics that the same calculation finishes.
		local last = checkpointOrder[calcOptions.stopAfterPlayerStat]
		for _, entry in ipairs(data.powerStatList) do
			local order = checkpointOrder[playerStatCheckpoints[entry.stat]]
			if entry.stat and entry.stat ~= "FullDPS" and (last and order and order <= last
				or not last and not (entry.requiresEHP and calcOptions.skipEHP)) then
				t_insert(finishedStats, entry)
			end
		end
	elseif reportGeneration then
		cacheField = "fullDPSPowerCache"
	end
	if cacheField then
		metrics = self[cacheField]
		if not metrics or metrics.base ~= calcBase or metrics.revision ~= self.build.outputRevision
			or metrics.disableRelevance ~= disableRelevance then
			metrics = { base = calcBase, revision = self.build.outputRevision, disableRelevance = disableRelevance,
				singles = { }, paths = { }, count = 0 }
			self[cacheField] = metrics
		end
	end
	local observation, nullOutput, addCandidates
	if not disableRelevance then
		calcOptions.reportSetup = { skipBaseSnapshot = true, reuseBase = true, reportCache = { } }
	end
	-- A filter change or a warm cache can satisfy the entire request without
	-- preparing a calculator. Only observe the baseline for new additions.
	local prepared = false
	local function calcPower(override, singleKey)
		local addition = not disableRelevance and singleKey and override.addNodes and next(override.addNodes)
		if addition and not observation then
			local observer = self.calcs.newQueryObserver()
			addCandidates(observer)
			calcOptions.queryObserver = observer
			local ok, result = pcall(calcFunc, { }, useFullDPS, calcOptions)
			observer:Seal()
			calcOptions.queryObserver = nil
			if not ok then
				error(result, 0)
			end
			observation, nullOutput = observer, result
		end
		if addition and observation:IsIrrelevant(singleKey, addition.id) then
			return nullOutput, true
		end
		if useFullDPS and calcBase.FullDPS ~= nil and not prepared then
			calcFunc = self.calcs.getFullDPSPowerCalculator(self.build, calcFunc)
			prepared = true
		end
		calcOptions.keepsSetup = addition and observation:KeepsSetup(singleKey, addition.id) or nil
		local output, canReuseFullDPS = calcFunc(override, useFullDPS, calcOptions)
		return output, false, canReuseFullDPS
	end
	local function buildMasteryEffectNode(node, effect)
		-- setSource also writes nested modifiers. Give each calculation
		-- its own records, without parsing or formatting the lines again.
		local mods = self.calcs.createModList()
		local source = "Tree:" .. node.id
		for _, mod in ipairs(effect.modList) do
			mods:AddMod(modLib.setSource(copyTable(mod), source))
		end
		return {
			id = node.id, type = node.type, name = node.name,
			powerReportIdentity = masteryIdentity(node, effect),
			modList = mods, modKey = effect.modKey,
		}
	end
	local scoreName = stat or "Offence/Defence"
	local function calcNodePower(override, singleKey, node, effect)
		local entries, key, entry
		if metrics then
			entries = singleKey and metrics.singles or metrics.paths
			key = singleKey or pathMetricKey(override.addNodes or override.removeNodes, override.removeNodes ~= nil,
				effect and masteryIdentity(node, effect))
			entry = entries[key]
			if entry and entry[scoreName] ~= nil then
				return useSingleStat and entry[stat] - baseValue or entry[scoreName]
			end
		end
		if singleKey then
			local candidate = effect and buildMasteryEffectNode(node, effect) or node
			override = candidate.alloc and { removeNodes = { [candidate] = true } } or { addNodes = { [candidate] = true } }
		elseif effect then
			override.addNodes[buildMasteryEffectNode(node, effect)] = true
		end
		local output, skipped, canReuseFullDPS = calcPower(override, singleKey)
		local value
		if useSingleStat then
			value = data.powerStatList.GetFromOutput(output, self.powerStat)
		else
			local offence, defence = self:CalculateCombinedOffDefStat(output, calcBase)
			value = { offence = offence, defence = defence }
		end
		if entries and (stat ~= "FullDPS" or canReuseFullDPS or skipped) and (entry or metrics.count < POWER_METRIC_CACHE_MAX_ENTRIES) then
			if not entry then
				entry = { }
				entries[key] = entry
				metrics.count = metrics.count + 1
			end
			entry[scoreName] = value
			-- A skipped candidate only proves the requested value.
			for _, finished in ipairs(skipped and { } or finishedStats) do
				entry[finished.stat] = data.powerStatList.GetFromOutput(output, finished)
			end
		end
		return useSingleStat and value - baseValue or value
	end
	local cache = { }
	local radiusNodes = { }
	for _, jewel in ipairs(self.mainEnv.radiusJewelList) do
		for nodeId, node in pairs(jewel.nodes) do
			if node.type ~= "Mastery" then
				radiusNodes[nodeId] = true
			end
		end
	end
	local function singleNodeKey(node, effect)
		local key = nodePowerCacheKey(node, radiusNodes, effect)
		if effect and key == node then
			key = masteryIdentity(node, effect)
		end
		return key
	end
	local function singleNodePower(node, effect)
		local key = singleNodeKey(node, effect)
		if not cache[key] then
			cache[key] = calcNodePower(nil, key, node, effect)
		end
		return cache[key]
	end
	local distanceMap = { }
	local distanceList = { }
	local masteryNodeList = { }
	local newPowerMax = reuse and self.powerMax or {
		singleStat = 0,
		offence = 0,
		offencePerPoint = 0,
		defence = 0,
		defencePerPoint = 0
	}
	if not self.powerMax then
		self.powerMax = newPowerMax
	end
	-- Both the progress count and the evaluation visit every mastery option.
	local assignedMasteries = { }
	for nodeId, effectId in pairs(self.build.spec.masterySelections or { }) do
		assignedMasteries[effectId] = assignedMasteries[effectId] or nodeId
	end
	local function masteryEffectCanBeAssignedToNode(node, masteryEffect)
		local assignedNodeId = assignedMasteries[masteryEffect.effect]
		return not assignedNodeId or assignedNodeId == node.id
	end

	local function calculateAddNodePower(power, distance, node, effect)
		if useSingleStat then
			power.singleStat = power.singleStat or singleNodePower(node, effect)
			if node.path and not node.ascendancyName then
				newPowerMax.singleStat = m_max(newPowerMax.singleStat, power.singleStat)
				if not addPaths or (effect and not masteries) or power.pathPower then return end
				if distance > 1 and power.singleStat > 0 then
					local pathNodes = { }
					for _, pathNode in pairs(node.path) do
						pathNodes[pathNode] = true
					end
					if effect then
						pathNodes[node] = nil
					end
					power.pathPower = calcNodePower({ addNodes = pathNodes }, nil, node, effect)
				else
					power.pathPower = power.singleStat
				end
			end
		elseif not self.powerStat or not self.powerStat.ignoreForNodes then
			if not power.offence then
				local score = singleNodePower(node, effect)
				power.offence, power.defence = score.offence, score.defence
				power.singleStat = power.offence
			end
			if node.path and not node.ascendancyName then
				newPowerMax.offence = m_max(newPowerMax.offence, power.offence)
				newPowerMax.defence = m_max(newPowerMax.defence, power.defence)
				newPowerMax.offencePerPoint = m_max(newPowerMax.offencePerPoint, power.offence / distance)
				newPowerMax.defencePerPoint = m_max(newPowerMax.defencePerPoint, power.defence / distance)
			end
		end
	end
	
	local start = GetTime()
	local nodeIndex = 0
	local total = 0
	local function yieldForPowerBudget()
		if coroutine.running() and GetTime() - start > (self.powerTimeBudget or 100) then
			if self.build.powerBuilderProgressCallback then
				self.build.powerBuilderProgressCallback(m_floor(nodeIndex/total*100))
			end
			coroutine.yield()
			start = GetTime()
		end
	end

	for nodeId, node in pairs(self.build.spec.nodes) do
		if reportCancelled() then
			return
		end
		if not reuse then
			wipeTable(node.power)
			if node.type == "Mastery" then
				node.power.masteryEffects = { }
			end
		end
		local remove = removals and not node.ascendancyName and (node.type == "Normal" or node.type == "Notable"
			or node.type == "Keystone" or node.type == "Mastery" and masteries)
		if node.modKey ~= "" and not self.mainEnv.grantedPassives[nodeId] and (not node.alloc or remove) then
			if node.type == "Mastery" and node.allMasteryOptions then
				if not (self.nodePowerMaxDepth and self.nodePowerMaxDepth < node.pathDist) then
					t_insert(masteryNodeList, node)
					for _, masteryEffect in ipairs(node.masteryEffects or { }) do
						if masteryEffectCanBeAssignedToNode(node, masteryEffect) then
							total = total + 1
						end
					end
				end
			else
				local dist = node.pathDist or 1000
				for _, leap in ipairs(node.intuitiveLeapLikesAffecting or {}) do
					if leap.alloc then
						dist = math.max(math.min(leap.pathDist or 1000, dist), 1)
					end
				end
				node.power.distance = dist
				if (not self.nodePowerMaxDepth) or dist <= self.nodePowerMaxDepth then
					distanceMap[dist] = distanceMap[dist] or { }
					distanceMap[dist][nodeId] = node
					total = total + 1
				end
			end
		end
	end
	for distance, nodes in pairs(distanceMap) do
		t_insert(distanceList, { distance, nodes })
	end
	distanceMap = nil
	table.sort(distanceList, function(a, b) return a[1] < b[1] end)
	-- Cluster templates belong to the shared passive tree. A comparison
	-- build can calculate a different metric while this report is suspended.
	local clusterPower = reuse and self.clusterPower or { }
	self.clusterPower = clusterPower
	if clusters then
		for _, node in pairs(self.build.spec.tree.clusterNodeMap) do
			if not node.alloc and node.modKey ~= "" and not self.mainEnv.grantedPassives[node.id] then
				total = total + 1
			end
		end
	end
	-- One observed calculation covers everything this search can still add.
	function addCandidates(observer)
		local function add(node, effect)
			local key = singleNodeKey(node, effect)
			if cache[key] == nil and not observer.candidates[key] then
				observer:AddCandidate(self.mainEnv, key, effect and buildMasteryEffectNode(node, effect) or node)
			end
		end
		for _, entry in ipairs(distanceList) do
			for _, node in pairs(entry[2]) do
				if not node.alloc then
					add(node)
				end
			end
		end
		for _, node in ipairs(masteryNodeList) do
			for _, masteryEffect in ipairs(node.masteryEffects or { }) do
				local effect = self.build.spec.tree.masteryEffects[masteryEffect.effect]
				if effect and effect.modKey ~= "" and masteryEffectCanBeAssignedToNode(node, masteryEffect) then
					add(node, effect)
				end
			end
		end
		if clusters then
			for _, node in pairs(self.build.spec.tree.clusterNodeMap) do
				if not node.alloc and node.modKey ~= "" and not self.mainEnv.grantedPassives[node.id] then
					add(node)
				end
			end
		end
	end
	-- Clear stale scores before the first yield. A view change can now keep
	-- even a partially calculated heatmap without mixing build revisions.
	if coroutine.running() and not reuse then
		coroutine.yield()
		start = GetTime()
	end

	for _, data in ipairs(distanceList) do
		local distance, nodes = data[1], data[2]
		if self.nodePowerMaxDepth and self.nodePowerMaxDepth < distance then
			break
		end
		for _, node in pairs(nodes) do
			if reportCancelled() then
				return
			end
			if not node.alloc then
				calculateAddNodePower(node.power, distance, node)
			else
				node.power.singleStat = node.power.singleStat or singleNodePower(node)
				if paths and node.depends and not node.power.pathPower then
					if #node.depends > 1 then
						local pathNodes = { }
						for _, pathNode in pairs(node.depends) do
							pathNodes[pathNode] = true
						end
						node.power.pathPower = calcNodePower({ removeNodes = pathNodes })
					else
						node.power.pathPower = node.power.singleStat
					end
				end
			end
			if node.type == "Mastery" then
				local selectedEffectId = self.build.spec.masterySelections[node.id]
				if selectedEffectId then
					node.power.masteryEffects[selectedEffectId] = {
						singleStat = node.power.singleStat,
						pathPower = node.power.pathPower,
						offence = node.power.offence,
						defence = node.power.defence,
					}
				end
			end
			nodeIndex = nodeIndex + 1
			yieldForPowerBudget()
		end
	end

	for _, node in ipairs(masteryNodeList) do
		for _, masteryEffect in ipairs(node.masteryEffects or { }) do
			if reportCancelled() then
				return
			end
			if masteryEffectCanBeAssignedToNode(node, masteryEffect) then
				local effect = self.build.spec.tree.masteryEffects[masteryEffect.effect]
				if effect then
					if effect.modKey ~= "" then
						local effectPower = node.power.masteryEffects[effect.id] or { }
						node.power.masteryEffects[effect.id] = effectPower
						calculateAddNodePower(effectPower, node.pathDist, node, effect)
						if useSingleStat then
							node.power.singleStat = m_max(node.power.singleStat or 0, effectPower.singleStat)
							if not node.path or node.ascendancyName then
								effectPower.pathPower = effectPower.singleStat
							end
							if effectPower.pathPower then
								node.power.pathPower = m_max(node.power.pathPower or 0, effectPower.pathPower)
							end
						elseif not self.powerStat or not self.powerStat.ignoreForNodes then
							node.power.offence = m_max(node.power.offence or 0, effectPower.offence)
							node.power.defence = m_max(node.power.defence or 0, effectPower.defence)
							node.power.singleStat = m_max(node.power.singleStat or 0, effectPower.singleStat)
						end
					end
					nodeIndex = nodeIndex + 1
					yieldForPowerBudget()
				end
			end
		end
	end

	if clusters then
		for _, node in pairs(self.build.spec.tree.clusterNodeMap) do
			if reportCancelled() then
				return
			end
			if not node.alloc and node.modKey ~= "" and not self.mainEnv.grantedPassives[node.id] then
				clusterPower[node] = clusterPower[node] or singleNodePower(node)
				nodeIndex = nodeIndex + 1
				yieldForPowerBudget()
			end
		end
	end
	self.powerMax = newPowerMax
	self.powerPathScoresReady = not useFullDPS or paths == true
	self.powerBuilderInitialized = true
	-- ConPrintf("Power Build time: %d ms", GetTime() - timer_start)
end

function CalcsTabClass:CalculatePowerStat(selection, original, modified)
	local originalValue = data.powerStatList.GetFromOutput(original, selection)
	local modifiedValue = data.powerStatList.GetFromOutput(modified, selection)
	return originalValue - modifiedValue
end

function CalcsTabClass:CalculateCombinedOffDefStat(original, modified)
	local defence = (original.LifeUnreserved - modified.LifeUnreserved) / m_max(3000, modified.Life) +
					(original.Armour - modified.Armour) / m_max(10000, modified.Armour) +
					((original.EnergyShieldRecoveryCap or original.EnergyShield) - (modified.EnergyShieldRecoveryCap or modified.EnergyShield)) / m_max(3000, (modified.EnergyShieldRecoveryCap or modified.EnergyShield)) +
					(original.Evasion - modified.Evasion) / m_max(10000, modified.Evasion) +
					(original.LifeRegenRecovery - modified.LifeRegenRecovery) / 500 +
					(original.EnergyShieldRegenRecovery - modified.EnergyShieldRegenRecovery) / 1000
	local modifiedDps = modified.CombinedDPS + (modified.Minion and modified.Minion.CombinedDPS or 0)
	local dpsIncr = original.CombinedDPS + (original.Minion and original.Minion.CombinedDPS or 0) - modifiedDps
	-- A non-damaging skill and an unchanged candidate have zero gain.
	-- Dividing zero by zero would also turn the heatmap maximum into NaN.
	return dpsIncr == 0 and 0 or dpsIncr / modifiedDps, defence
end

function CalcsTabClass:GetMiscCalculator()
	return self.miscCalculator[1], self.miscCalculator[2]
end

function CalcsTabClass:CreateUndoState()
	return copyTable(self.input)
end

function CalcsTabClass:RestoreUndoState(state)
	wipeTable(self.input)
	for k, v in pairs(state) do
		self.input[k] = v
	end
end
