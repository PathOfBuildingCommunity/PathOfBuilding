-- Path of Building
-- Conservative, per-execution evidence for add-node calculation pruning.
local calcs = require("Modules.CalcBase")
local band = bit.band

---@class CalcQueryObserver
---@field active boolean
---@field recorded boolean?
---@field unsafe string?
---@field queries table
---@field nodes table
local observer = { }
observer.__index = observer

function calcs.newQueryObserver()
	return setmetatable({ active = true, queries = { }, nodes = { } }, observer)
end

function observer:Query(modType, flags, keywordFlags, source, ...)
	if not self.active then
		return
	end
	for i = 1, select("#", ...) do
		local name = select(i, ...)
		if name then
			local signatures = self.queries[name]
			if not signatures then
				signatures = { }
				self.queries[name] = signatures
			end
			local key = (modType or "*") .. ":" .. flags .. ":" .. keywordFlags
			signatures[key] = { type = modType, flags = flags, keywordFlags = keywordFlags }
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

local function matchesQuery(queries, mod)
	for _, query in pairs(queries[mod.name] or { }) do
		if (not query.type or query.type == mod.type) and band(query.flags, mod.flags) == mod.flags and MatchKeywordFlags(query.keywordFlags, mod.keywordFlags) then
			return true
		end
	end
	return false
end

local relevance = { }
relevance.__index = relevance

-- A path extension must pass both the base test and the prefix test. Only
-- store names queried differently on the prefix. Treat any new signature
-- as a match rather than retaining thousands of queries per path.
local function queryPath(self, modType, flags, keywordFlags, source, ...)
	if not self.active then
		return
	end
	for i = 1, select("#", ...) do
		local name = select(i, ...)
		if name then
			local query = self.known[name]
			while query and (query.type ~= modType or query.flags ~= flags or query.keywordFlags ~= keywordFlags) do
				query = query.next
			end
			if not query then
				self.changed[name] = true
			end
		end
	end
end

function relevance:NewPathObserver()
	if not self.known then
		local known = { }
		for name, signatures in pairs(self.observation.queries) do
			for _, q in pairs(signatures) do
				known[name] = { type = q.type, flags = q.flags, keywordFlags = q.keywordFlags, next = known[name] }
			end
		end
		self.known = known
	end
	local observation = calcs.newQueryObserver()
	observation.known = self.known
	observation.changed = { }
	observation.Query = queryPath
	return observation
end

-- Keep the actual radius membership, never a calculator environment or its actors.
function observer:RecordPath(env)
	local radii = { }
	for i, radius in ipairs(env.radiusJewelList) do
		radii[i] = { nodes = radius.nodes }
	end
	for id in pairs(env.grantedPassives) do
		self.nodes[id] = true
	end
	self.pathEnv = { radiusJewelList = radii, extraRadiusNodeList = env.extraRadiusNodeList }
	self.recorded = true
end

function calcs.newNodeRelevance(env, observation, output)
	return setmetatable({
		env = env, observation = observation, output = output, memo = { },
		enabled = not observation.active and observation.recorded and not observation.unsafe,
	}, relevance)
end

function relevance:IsIrrelevant(node)
	if not self.enabled or type(node) ~= "table" then
		return false
	end
	if self.memo[node] ~= nil then
		return self.memo[node]
	end
	if self.observation.nodes[node.id] then
		self.memo[node] = false
		return false
	end
	local mods, grantsSkill, explodes = calcs.probeNodeContribution(self.env, node)
	if not mods or grantsSkill or explodes then
		return false
	end
	for _, mod in ipairs(mods) do
		if (self.observation.changed and self.observation.changed[mod.name]) or matchesQuery(self.observation.queries, mod) then
			self.memo[node] = false
			return false
		end
	end
	self.memo[node] = true
	return true
end

-- A path is stored from the target back to the tree. Check the entire
-- predecessor, since leaps can change the displayed distance independently.
local function extendsPath(path, prefix)
	if not prefix or #path ~= #prefix + 1 then
		return false
	end
	for i = 1, #prefix do
		if path[i + 1] ~= prefix[i] then
			return false
		end
	end
	return true
end

-- Inspect a prefix only if a later candidate could use its score. Evidence
-- lives for this PowerBuilder invocation, including its deferred path pass.
function relevance:BeginPath(node, effect, maxDepth)
	if node.path[1] ~= node then
		return
	end
	local prefix = node.path[2]
	local prior = self.paths and self.paths[prefix]
	local extra = effect or node
	-- A tree rebuild replaces the path tables even when node identities survive.
	if prior and prior.path == prefix.path and extendsPath(node.path, prior.path)
		and self:IsIrrelevant(extra) and prior.proof:IsIrrelevant(extra) then
		if not effect then
			self.paths[node] = { path = node.path, proof = prior.proof }
		end
		return prior.proof.output
	end
	if not effect then
		for _, child in ipairs(node.linked or { }) do
			if not child.alloc and child.path and child.path[2] == node
				and (not maxDepth or child.pathDist <= maxDepth)
				and (child.type == "Mastery" or self:IsIrrelevant(child)) then
				return nil, self:NewPathObserver()
			end
		end
	end
end

function relevance:FinishPath(node, observation, score)
	observation:Seal()
	if observation.pathEnv and not observation.unsafe and score then
		self.paths = self.paths or { }
		local proof = calcs.newNodeRelevance(observation.pathEnv, observation, { FullDPS = score })
		self.paths[node] = { path = node.path, proof = proof }
	end
end

function relevance:CanSkip(override)
	if not self.enabled or not override.addNodes or not next(override.addNodes) or override.removeNodes then
		return false
	end
	for key in pairs(override) do
		if key ~= "addNodes" then
			return false
		end
	end
	for node in pairs(override.addNodes) do
		if not self:IsIrrelevant(node) then
			return false
		end
	end
	return true
end

return calcs
