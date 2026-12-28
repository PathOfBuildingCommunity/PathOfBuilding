-- Path of Building
-- Finds the passives that cannot change a calculation, by evaluating their
-- modifiers wherever one unmodified calculation looks up a modifier.
local calcs = require("Modules.CalcBase")
local band = bit.band

---@class CalcQueryObserver
---@field active boolean
---@field recorded boolean?
---@field queries table<string, boolean> Every modifier name that was looked up.
---@field nodes table
---@field candidates table Candidate passives by score key.
---@field entries table Their modifiers by name.
---@field evaluating table? Candidate whose own tags are being evaluated.
---@field inSetup boolean? While calcs.initEnv runs.
---@field inPassive boolean? While the list of a single passive is built. It never holds a candidate, and passives in a jewel radius are no candidates.
local observer = { }
observer.__index = observer

function calcs.newQueryObserver()
	return setmetatable({ active = true, queries = { }, nodes = { }, candidates = { }, entries = { } }, observer)
end

local function addEntry(self, candidate, mod, onEnemy)
	local entries = self.entries[mod.name]
	if not entries then
		entries = { }
		self.entries[mod.name] = entries
	end
	entries[#entries + 1] = { mod = mod, candidate = candidate, onEnemy = onEnemy }
end

-- Leave out passives which do more than add modifiers. They are always calculated.
function observer:AddCandidate(env, key, node)
	local mods, grantsSkill, explodes = calcs.probeNodeContribution(env, node)
	if not mods or grantsSkill or explodes then
		return
	end
	for _, mod in ipairs(mods) do
		for _, tag in ipairs(mod) do
			-- EvalMod writes the divisor into the shared tag.
			if tag.divVar then
				return
			end
		end
	end
	local candidate = { }
	self.candidates[key] = candidate
	for _, mod in ipairs(mods) do
		addEntry(self, candidate, mod)
	end
end

local function hasEffect(mod, value)
	if mod.type == "FLAG" then
		return value
	elseif type(value) == "number" and mod.type ~= "OVERRIDE" and mod.type ~= "LIST" then
		return value ~= 0
	end
	return value ~= nil
end

-- A passive that no lookup in calcs.initEnv notices leaves the prepared items and skills alone.
local function markRelevant(self, candidate)
	candidate.relevant = true
	if self.inSetup then
		candidate.changesSetup = true
	end
end

local function evaluate(self, entry, store, cfg)
	local mod, candidate = entry.mod, entry.candidate
	-- A lookup that only checks for a modifier has no value to compare. High
	-- precision multipliers change the rounding of the others, even at zero.
	if not store or entry.busy or (mod.type == "MORE" and data.highPrecisionMods[mod.name]) then
		markRelevant(self, candidate)
		return
	end
	local value = mod.value
	if mod[1] then
		local outer = self.evaluating
		self.evaluating = candidate
		entry.busy = true
		value = store:EvalMod(mod, cfg)
		entry.busy = nil
		self.evaluating = outer
	end
	if not hasEffect(mod, value) then
		return
	end
	if mod.name == "EnemyModifier" and type(value) == "table" and value.mod then
		-- The calculation moves this modifier to the enemy. Follow it there.
		local enemyMod = modLib.setSource(copyTable(value.mod), value.mod.source or mod.source)
		local id = modLib.formatMod(enemyMod)
		entry.moved = entry.moved or { }
		if not entry.moved[id] then
			entry.moved[id] = true
			addEntry(self, candidate, enemyMod, true)
		end
	else
		markRelevant(self, candidate)
	end
end

---@param store ModStore|boolean|nil Where to evaluate tags. False if no other modifier can change the result, nil if its mere presence can.
function observer:Query(store, cfg, modType, flags, keywordFlags, source, ...)
	if not self.active then
		return
	end
	-- While a candidate's tags are evaluated, only its own modifiers can matter.
	local only = self.evaluating
	-- Enemies and minions never hold a passive's own modifiers, only the ones
	-- moved to the enemy. MinionModifier already counts where it is looked up.
	local actor = store and store.actor
	local otherActor = actor and (actor.minionData or (actor.player and actor.player ~= actor))
	for i = 1, select("#", ...) do
		local name = select(i, ...)
		if name then
			self.queries[name] = true
			local entries = store ~= false and not self.inPassive and self.entries[name]
			for j = 1, entries and #entries or 0 do
				local entry = entries[j]
				local mod, candidate = entry.mod, entry.candidate
				if not (candidate.changesSetup or candidate.relevant and not self.inSetup) and (entry.onEnemy or not otherActor) and (not only or only == candidate) and (not modType or modType == mod.type)
					and band(flags, mod.flags) == mod.flags and MatchKeywordFlags(keywordFlags, mod.keywordFlags)
					and (not source or (mod.source and mod.source:match("[^:]+") == source)) then
					evaluate(self, entry, store, cfg)
				end
			end
		end
	end
end

function observer:ObserveNodes(nodes)
	-- This closure belongs to one calculation-local table, never to the live spec.
	setmetatable(nodes, { __index = function(_, id)
		if self.active and id ~= nil then
			self.nodes[id] = true
		end
	end })
end

function observer:Seal()
	self.active = false
end

-- Every lookup returned the same value with or without this passive.
function observer:IsIrrelevant(key, nodeId)
	local candidate = self.candidates[key]
	return not self.active and self.recorded and candidate ~= nil and not candidate.relevant and not self.nodes[nodeId]
end

-- The items and skills prepared for another passive also hold for this one.
function observer:KeepsSetup(key, nodeId)
	local candidate = self.candidates[key]
	return not self.active and self.recorded and candidate ~= nil and not candidate.changesSetup and not self.nodes[nodeId]
end

return calcs
