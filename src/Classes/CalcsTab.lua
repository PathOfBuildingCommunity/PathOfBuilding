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

-- Keep this deliberately bounded. A full-size tree report usually has a few
-- thousand candidates; retaining every candidate from an unbounded sequence
-- of ad-hoc builds would turn a latency optimisation into a leak.
local POWER_METRIC_CACHE_MAX_ENTRIES = 10000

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
	self.powerMetricCache = nil
	self.powerMetricCacheRevision = nil
	self.powerBuilderGeneration = 0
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
	for k, v in pairs(self.input) do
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
	return string.len(searchStr) > 0 and txt:lower():find(searchStr)
end

-- Build the calculation output tables
function CalcsTabClass:BuildOutput()
	-- The normal output revision is the ownership boundary for report
	-- candidates.  Rebuilding MAIN/CALCS changes every candidate's context,
	-- even when an individual node happens to have the same modifiers.
	self:InvalidatePowerMetricCache()
	self.powerBuildFlag = true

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
function CalcsTabClass:BuildPower()
	if self.powerBuildFlag then
		self.powerBuildFlag = false
		self.powerMax = nil
		self.powerBuilderGeneration = (self.powerBuilderGeneration or 0) + 1
		local generation = self.powerBuilderGeneration
		self.powerBuilder = coroutine.create(function(tab)
			return tab:PowerBuilder(nil, generation)
		end)
	end
	if self.powerBuilder then
		local generation = self.powerBuilderGeneration
		local res, errMsg = coroutine.resume(self.powerBuilder, self)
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

local powerMetricStatTables = {
	Life = { stat = "Life" },
	TotalDPS = { stat = "TotalDPS" },
}

local function powerMetricKey(powerStat)
	if powerStat and powerStat.stat and powerMetricStatTables[powerStat.stat] then
		return powerStat.stat
	end
	return nil
end

local function encodedPowerIdentity(value)
	local text = tostring(value or "")
	return #text .. ":" .. text
end

local function powerNodeIdentity(node)
	-- Normal nodes have stable typed ids. Generated mastery effects share the
	-- source node id, so their effect id is part of the identity as well. Keep
	-- this small: path keys are made for every path candidate.
	if node.powerReportMasteryEffectId then
		return "mastery:" .. encodedPowerIdentity(node.id) .. ":" .. encodedPowerIdentity(node.powerReportMasteryEffectId)
	end
	return "node:" .. encodedPowerIdentity(node.id)
end

local function powerOverrideCacheKey(override)
	local groups = { }
	for _, operation in ipairs({ "addNodes", "removeNodes" }) do
		local nodes = override and override[operation]
		if nodes and next(nodes) then
			local identities = { }
			for node in pairs(nodes) do
				identities[#identities + 1] = powerNodeIdentity(node)
			end
			table.sort(identities)
			groups[#groups + 1] = operation .. ":" .. table.concat(identities, ",")
		end
	end
	if #groups == 0 then
		return nil
	end
	return table.concat(groups, ";")
end

local function outputPowerMetric(output, metricKey)
	local present = output and output[metricKey] ~= nil
	if metricKey == "TotalDPS" then
		present = present or output and output.Minion and output.Minion.TotalDPS ~= nil
	end
	if not present then
		return false, 0
	end
	return true, data.powerStatList.GetFromOutput(output, powerMetricStatTables[metricKey], true)
end

local function powerMetricProfileKey()
	return "ordinary-hit-life"
end

local function supportsPowerMetricCache(powerStat, useFullDPS, calcOptions)
	return not useFullDPS and calcOptions.skipEHP and calcOptions.skipFullDPS and
		powerMetricKey(powerStat) ~= nil
end

function CalcsTabClass:InvalidatePowerMetricCache()
	self.powerMetricCache = nil
	self.powerMetricCacheRevision = self.build and self.build.outputRevision or nil
end

function CalcsTabClass:GetPowerMetricCache(profileKey, calcBase)
	local revision = self.build.outputRevision or 0
	if self.powerMetricCacheRevision ~= revision then
		self.powerMetricCache = nil
		self.powerMetricCacheRevision = revision
	end
	self.powerMetricCache = self.powerMetricCache or { profiles = { } }
	local profile = self.powerMetricCache.profiles[profileKey]
	if not profile or profile.mainEnv ~= self.mainEnv or profile.calcBase ~= calcBase then
		profile = {
			mainEnv = self.mainEnv,
			calcBase = calcBase,
			entries = { },
			entryCount = 0,
		}
		self.powerMetricCache.profiles[profileKey] = profile
	end
	return profile
end

local function cachePowerMetricCandidate(profile, key, output)
	if not profile then
		return
	end
	local entry = profile.entries[key]
	if not entry then
		if profile.entryCount >= POWER_METRIC_CACHE_MAX_ENTRIES then
			return
		end
		entry = { }
		profile.entries[key] = entry
		profile.entryCount = profile.entryCount + 1
	end
	for metricKey in pairs(powerMetricStatTables) do
		local present, value = outputPowerMetric(output, metricKey)
		-- Keep presence separate from value: zero is a valid calculated scalar,
		-- while an omitted field means this stage cannot satisfy the cache hit.
		-- Do not overwrite an already captured scalar when a later compatible
		-- output omits that field.
		if present then
			entry[metricKey] = value
		end
	end
end

local function getCachedPowerMetric(profile, key, powerStat, calcBase)
	local metricKey = powerMetricKey(powerStat)
	if not metricKey then
		return nil
	end
	local entry = profile and profile.entries[key]
	local value = entry and entry[metricKey]
	if value == nil then
		return nil
	end
	local candidateValue = value
	if powerStat.transform then
		candidateValue = powerStat.transform(candidateValue)
	end
	return candidateValue - data.powerStatList.GetFromOutput(calcBase, powerStat)
end

local function nodePowerCacheKey(node, radiusNodes)
	if radiusNodes[node.id] or node.conqueredBy or node.isTattoo or node.overrideType
		or (node.type ~= "Normal" and node.type ~= "Notable" and node.type ~= "Mastery") then
		return node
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
function CalcsTabClass:PowerBuilder(disableRelevance, reportGeneration)
	-- local timer_start = GetTime()
	reportGeneration = reportGeneration or self.powerBuilderGeneration
	local function reportCancelled()
		return reportGeneration and self.powerBuilderGeneration ~= reportGeneration
	end
	if reportCancelled() then
		return
	end
	local useFullDPS = self.powerStat and self.powerStat.requiresFullDPS or false
	local useSingleStat = self.powerStat and self.powerStat.stat and not self.powerStat.ignoreForNodes
	local calcOptions = {
		skipEHP = not (self.powerStat and self.powerStat.requiresEHP),
		skipFullDPS = not useFullDPS,
		stopAfterPlayerLife = self.powerStat and self.powerStat.stat == "Life" or nil,
	}
	local calcFunc, calcBase = self:GetMiscCalculator()
	local metricCacheProfile
	if supportsPowerMetricCache(self.powerStat, useFullDPS, calcOptions) then
		metricCacheProfile = self:GetPowerMetricCache(powerMetricProfileKey(), calcBase)
	end
	-- The cache is for a changed metric or an expanded/shrunk depth. A repeat
	-- of the same report still runs normally; this keeps the report a useful
	-- fresh calculation while preserving overlap between adjacent reports.
	local reuseMetricCache = metricCacheProfile and
		(metricCacheProfile.lastMetricKey ~= self.powerStat.stat or
		metricCacheProfile.lastDepth ~= self.nodePowerMaxDepth)
	local relevance
	if useFullDPS and calcBase.FullDPS ~= nil then
		calcFunc = self.calcs.getFullDPSPowerCalculator(self.build, calcFunc)
	end
	local function calcPower(override)
		if relevance and relevance:CanSkip(override) then
			return relevance.output, true
		end
		return calcFunc(override, useFullDPS, calcOptions), false
	end
	local function calcNodePower(override)
		local cacheKey = powerOverrideCacheKey(override)
		if useSingleStat and reuseMetricCache and metricCacheProfile and cacheKey then
			local cached = getCachedPowerMetric(metricCacheProfile, cacheKey, self.powerStat, calcBase)
			if cached ~= nil then
				return cached
			end
		end
		local output, skipped = calcPower(override)
		if useSingleStat then
			local score = self:CalculatePowerStat(self.powerStat, output, calcBase)
			if metricCacheProfile and cacheKey and not skipped then
				cachePowerMetricCandidate(metricCacheProfile, cacheKey, output)
			end
			return score
		end
		local offence, defence = self:CalculateCombinedOffDefStat(output, calcBase)
		return { offence = offence, defence = defence }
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
	local distanceMap = { }
	local distanceList = { }
	local masteryNodeList = { }
	local newPowerMax = {
		singleStat = 0,
		offence = 0,
		offencePerPoint = 0,
		defence = 0,
		defencePerPoint = 0
	}
	if not self.powerMax then
		self.powerMax = newPowerMax
	end
	if coroutine.running() then
		coroutine.yield()
	end

	if not disableRelevance then
		local observation = self.calcs.newQueryObserver()
		calcOptions.queryObserver = observation
		local ok, nullOutput = pcall(calcPower, { })
		observation:Seal()
		calcOptions.queryObserver = nil
		if not ok then
			error(nullOutput, 0)
		end
		relevance = self.calcs.newNodeRelevance(self.mainEnv, observation, nullOutput)
	end

	local function buildMasteryEffectNode(node, effect)
		local effectNode = {
			id = node.id,
			type = node.type,
			name = node.name,
			powerReportMasteryEffectId = effect.id,
			sd = { },
		}
		for i, sd in ipairs(effect.sd or { }) do
			effectNode.sd[i] = sd
		end
		self.build.spec.tree:ProcessStats(effectNode)
		return effectNode
	end

	local function masteryEffectCanBeAssignedToNode(node, masteryEffect)
		local assignedNodeId = isValueInTable(self.build.spec.masterySelections, masteryEffect.effect)
		return not assignedNodeId or assignedNodeId == node.id
	end

	local function calculateAddNodePower(power, distance, node, score, buildPathNodes)
		if useSingleStat then
			power.singleStat = score
			if node.path and not node.ascendancyName then
				newPowerMax.singleStat = m_max(newPowerMax.singleStat, power.singleStat)
				power.pathPower = power.singleStat
				if distance > 1 then
					power.pathPower = calcNodePower({ addNodes = buildPathNodes() })
				end
			end
		elseif not self.powerStat or not self.powerStat.ignoreForNodes then
			power.offence, power.defence = score.offence, score.defence
			power.singleStat = power.offence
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

	for nodeId, node in pairs(self.build.spec.nodes) do
		if reportCancelled() then
			return
		end
		wipeTable(node.power)
		if node.type == "Mastery" then
			node.power.masteryEffects = { }
		end
		if node.modKey ~= "" and not self.mainEnv.grantedPassives[nodeId] then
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
				distanceMap[dist] = distanceMap[dist] or {}
				distanceMap[dist][nodeId] = node
				node.power.distance = dist
				if (not self.nodePowerMaxDepth) or dist <= self.nodePowerMaxDepth then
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
	-- Count eligible cluster nodes
	if useSingleStat then
		for _, node in pairs(self.build.spec.tree.clusterNodeMap) do
			if not node.alloc and node.modKey ~= "" and not self.mainEnv.grantedPassives[node.id] then
				total = total + 1
			end
		end
	end

	for _, data in ipairs(distanceList) do
		local distance, nodes = data[1], data[2]
		if self.nodePowerMaxDepth and self.nodePowerMaxDepth < distance then
			break
		end
		for nodeId, node in pairs(nodes) do
			if reportCancelled() then
				return
			end
			if not node.alloc and node.modKey ~= "" and not self.mainEnv.grantedPassives[nodeId] then
				local key = nodePowerCacheKey(node, radiusNodes)
				if not cache[key] then
					cache[key] = calcNodePower({ addNodes = { [node] = true } })
				end
				local output = cache[key]
				calculateAddNodePower(node.power, distance, node, output, function()
					local pathNodes = { }
					for _, pathNode in pairs(node.path) do
						pathNodes[pathNode] = true
					end
					return pathNodes
				end)
			elseif useSingleStat and node.alloc and node.modKey ~= "" and not self.mainEnv.grantedPassives[nodeId] then
				local key = nodePowerCacheKey(node, radiusNodes)
				if not cache[key] then
					cache[key] = calcNodePower({ removeNodes = { [node] = true } })
				end
				node.power.singleStat = cache[key]
				if node.depends and not node.ascendancyName then
					node.power.pathPower = node.power.singleStat
					if #node.depends > 1 then
						local pathNodes = { }
						for _, pathNode in pairs(node.depends) do
							pathNodes[pathNode] = true
						end
						node.power.pathPower = calcNodePower({ removeNodes = pathNodes })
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
			if coroutine.running() and GetTime() - start > 100 then
				if self.build.powerBuilderProgressCallback then
					self.build.powerBuilderProgressCallback(m_floor(nodeIndex/total*100))
				end
				coroutine.yield()
				start = GetTime()
			end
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
					local effectNode = buildMasteryEffectNode(node, effect)
					if effectNode.modKey ~= "" then
						local key = nodePowerCacheKey(effectNode, radiusNodes)
						if not cache[key] then
							cache[key] = calcNodePower({ addNodes = { [effectNode] = true } })
						end
						local output = cache[key]
						node.power.masteryEffects[effect.id] = { }
						local effectPower = node.power.masteryEffects[effect.id]
						calculateAddNodePower(effectPower, node.pathDist, node, output, function()
							local pathNodes = {
								[effectNode] = true
							}
							for _, pathNode in pairs(node.path) do
								if pathNode ~= node then
									pathNodes[pathNode] = true
								end
							end
							return pathNodes
						end)
						if useSingleStat then
							effectPower.pathPower = effectPower.pathPower or effectPower.singleStat
							node.power.singleStat = m_max(node.power.singleStat or 0, effectPower.singleStat)
							node.power.pathPower = m_max(node.power.pathPower or 0, effectPower.pathPower)
						elseif not self.powerStat or not self.powerStat.ignoreForNodes then
							node.power.offence = m_max(node.power.offence or 0, effectPower.offence)
							node.power.defence = m_max(node.power.defence or 0, effectPower.defence)
							node.power.singleStat = m_max(node.power.singleStat or 0, effectPower.singleStat)
						end
					end
					nodeIndex = nodeIndex + 1
					if coroutine.running() and GetTime() - start > 100 then
						if self.build.powerBuilderProgressCallback then
							self.build.powerBuilderProgressCallback(m_floor(nodeIndex/total*100))
						end
						coroutine.yield()
						start = GetTime()
					end
				end
			end
		end
	end

	-- Calculate the impact of every cluster notable
	-- used for the power report screen
	for nodeName, node in pairs(self.build.spec.tree.clusterNodeMap) do
		if reportCancelled() then
			return
		end
		if not node.power then
			node.power = {}
		end
		wipeTable(node.power)
		if useSingleStat and not node.alloc and node.modKey ~= "" and not self.mainEnv.grantedPassives[node.id] then
			local key = nodePowerCacheKey(node, radiusNodes)
			if not cache[key] then
				cache[key] = calcNodePower({ addNodes = { [node] = true } })
			end
			node.power.singleStat = cache[key]
			nodeIndex = nodeIndex + 1
			if coroutine.running() and GetTime() - start > 100 then
				if self.build.powerBuilderProgressCallback then
					self.build.powerBuilderProgressCallback(m_floor(nodeIndex/total*100))
				end
				coroutine.yield()
				start = GetTime()
			end
		end
	end
	self.powerMax = newPowerMax
	self.powerBuilderInitialized = true
	if metricCacheProfile and not reportCancelled() then
		metricCacheProfile.lastMetricKey = self.powerStat.stat
		metricCacheProfile.lastDepth = self.nodePowerMaxDepth
	end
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
	return dpsIncr / modifiedDps, defence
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
