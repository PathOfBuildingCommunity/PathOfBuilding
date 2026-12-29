describe("TradeQuery", function()
	local mock_tradeQuery
	local mock_queryGen

	before_each(function()
		mock_tradeQuery = new("TradeQuery"):TradeQuery({ itemsTab = {} })
		mock_queryGen = new("TradeQueryGenerator"):TradeQueryGenerator({ itemsTab = {} })
	end)

	local function newEvaluationQuery(results)
		local tradeQuery = new("TradeQuery"):TradeQuery({ itemsTab = { } })
		tradeQuery.controls.priceButton1, tradeQuery.controls.pbNotice = { }, { label = "" }
		tradeQuery.resultTbl[1] = results or { { } }
		return tradeQuery
	end

	for _, state in ipairs({
		{ name = "ranked row", field = "sortedResultTbl" },
		{ name = "backing listing", field = "resultTbl", row = { } },
	}) do
		it("ignores a stale result callback after clearing its " .. state.name, function()
			local tradeQuery = newEvaluationQuery({ {
				item_string = "Rarity: RARE\nTest Ring\nGold Ring", amount = 1, currency = "chaos",
			} })
			tradeQuery.itemsTab.activeItemSet, tradeQuery.itemsTab.slots = { }, { }
			tradeQuery.slotTables[1] = { slotName = "Ring 1" }
			tradeQuery.sortedResultTbl[1] = { { index = 1 } }
			tradeQuery:PriceItemRowDisplay(1, nil, 0, 20)
			tradeQuery[state.field][1] = state.row

			assert.has_no.errors(function()
				tradeQuery.controls.resultDropdown1.tooltipFunc(new("Tooltip"):Tooltip(), "DROP", 1)
			end)
		end)
	end

	describe("result sorting", function()
		it("ignores row metadata in Highest Weight order", function()
			mock_tradeQuery.resultTbl[1] = { { }, { }, { } }
			mock_tradeQuery.resultTbl[1].benchCraftEvaluationPlan = { }
			mock_tradeQuery.sortModes = { Weight = "(Highest) Weighted Sum" }

			local sortedResults = mock_tradeQuery:SortFetchResults(1, mock_tradeQuery.sortModes.Weight)

			assert.are.equal(3, #sortedResults)
			for index, result in ipairs(sortedResults) do
				assert.are.equal("number", type(result.index))
				assert.are.equal(index, result.index)
			end
		end)
	end)
	describe("cooperative result evaluation", function()
		it("resumes fetched result work over multiple frames", function()
			local tradeQuery = newEvaluationQuery({ { }, { } })
			local events = { }
			tradeQuery.UpdateControlsWithItems = function(_, _, yieldFunc)
				table.insert(events, "first")
				yieldFunc(1, 2)
				table.insert(events, "second")
				yieldFunc(2, 2)
				table.insert(events, "done")
			end
			tradeQuery:StartResultEvaluation(1)

			assert.are.same({ }, events)

			tradeQuery:ProcessResultEvaluations()
			assert.are.same({ "first" }, events)

			tradeQuery:ProcessResultEvaluations()
			assert.are.same({ "first", "second" }, events)

			tradeQuery:ProcessResultEvaluations()
			assert.are.same({ "first", "second", "done" }, events)
			assert.is_nil(tradeQuery.resultEvaluationContexts[1])
		end)

		it("clears the prior selection before scheduling a new evaluation", function()
			local tradeQuery = newEvaluationQuery()
			tradeQuery.sortedResultTbl[1] = { { index = 1 } }
			tradeQuery.itemIndexTbl[1] = 1
			tradeQuery.totalPrice[1] = { amount = 1, currency = "chaos" }
			tradeQuery.UpdateControlsWithItems = function() end

			tradeQuery:StartResultEvaluation(1)

			assert.is_nil(tradeQuery.sortedResultTbl[1])
			assert.is_nil(tradeQuery.itemIndexTbl[1])
			assert.is_nil(tradeQuery.totalPrice[1])
		end)

		it("does not replace an active fetch with evaluation of old results", function()
			local tradeQuery = newEvaluationQuery()
			local evaluated = false
			tradeQuery.UpdateControlsWithItems = function()
				evaluated = true
			end
			local fetchContext = tradeQuery:StartResultFetch(1)
			tradeQuery:StartResultEvaluation(1)

			assert.is_true(tradeQuery:IsResultFetchCurrent(1, fetchContext))
			assert.is_nil(tradeQuery.resultEvaluationContexts[1])
			assert.is_false(evaluated)
		end)

		it("rejects a response from a superseded fetch", function()
			local tradeQuery = newEvaluationQuery()
			local firstFetch = tradeQuery:StartResultFetch(1)
			local secondFetch = tradeQuery:StartResultFetch(1)

			assert.is_false(tradeQuery:FinishResultFetch(1, firstFetch))
			assert.is_true(tradeQuery:FinishResultFetch(1, secondFetch))
			assert.is_nil(tradeQuery.resultFetchContexts[1])
		end)

		it("publishes only the replacement of a suspended evaluation", function()
			local tradeQuery = newEvaluationQuery()
			local run = 0
			local published
			tradeQuery.UpdateControlsWithItems = function(_, _, yieldFunc)
				run = run + 1
				local currentRun = run
				yieldFunc(1, 1)
				published = currentRun
			end

			tradeQuery:StartResultEvaluation(1)
			tradeQuery:ProcessResultEvaluations()
			tradeQuery:StartResultEvaluation(1)
			tradeQuery:ProcessResultEvaluations()
			tradeQuery:ProcessResultEvaluations()

			assert.are.equal(2, published)
			assert.is_nil(tradeQuery.resultEvaluationContexts[1])
		end)
	end)
	describe("trade search links", function()
		local dkjson = require "dkjson"
		local tradeHelpers = require "Classes.TradeHelpers"
		local originalEncode, originalCopy, originalOpenURL, originalToken
		local encodedQuery, copiedUrl, openedUrl
		local generatedQuery = { stats = { { type = "weight", value = { min = 10 }, filters = {} } } }

		before_each(function()
			originalEncode, originalCopy, originalOpenURL, originalToken = tradeHelpers.B64GzipEncode, _G.Copy, _G.OpenURL, main.api.authToken
			tradeHelpers.B64GzipEncode = function(json)
				encodedQuery = dkjson.decode(json)
				return "encoded"
			end
			_G.Copy = function(url) copiedUrl = url end
			_G.OpenURL = function(url) openedUrl = url end
			encodedQuery, copiedUrl, openedUrl = nil, nil, nil
			mock_tradeQuery.itemsTab.activeItemSet = {}
			mock_tradeQuery.itemsTab.slots = {}
			mock_tradeQuery.slotTables[1] = { slotName = "Ring 1" }
			mock_tradeQuery.controls.pbNotice = {}
			mock_tradeQuery:PriceItemRowDisplay(1, nil, 0, 20)
			mock_tradeQuery.pbRealm = "sony"
			mock_tradeQuery.pbLeague = "Hardcore Test"
			mock_tradeQuery.tradeQueryGenerator = {
				RequestQuery = function(_, slot, context, weights, callback)
					callback(context, copyTable(generatedQuery, true))
				end,
			}
		end)

		after_each(function()
			tradeHelpers.B64GzipEncode, _G.Copy, _G.OpenURL, main.api.authToken = originalEncode, originalCopy, originalOpenURL, originalToken
		end)

		it("creates an unauthenticated search link from the generated query", function()
			main.api.authToken = nil
			mock_tradeQuery.controls.bestButton1.onClick()
			assert.same(generatedQuery, encodedQuery)
			assert.are.equal("https://www.pathofexile.com/trade/search/sony/Hardcore%20Test/encoded", mock_tradeQuery.controls.uri1.buf)
			assert.is_true(mock_tradeQuery.controls.uri1.validURL)
			assert.are.equal(0, #mock_tradeQuery.tradeQueryRequests.requestQueue.search)
		end)

		it("posts generated queries with weighted sorting and keeps the adjusted query", function()
			main.api.authToken = "test-token"
			-- Complete two searches through the real request flow, without fetching items.
			mock_tradeQuery.tradeQueryRequests.FetchResults = function(_, ids, queryId, callback) callback({}) end
			mock_tradeQuery.UpdateControlsWithItems = function() end
			mock_tradeQuery.controls.bestButton1.onClick()
			local requests = mock_tradeQuery.tradeQueryRequests.requestQueue.search
			local firstSearch = table.remove(requests, 1)
			assert.are.equal("https://www.pathofexile.com/api/trade/search/sony/Hardcore%20Test", firstSearch.url)
			assert.same({ query = generatedQuery, sort = { ["statgroup.0"] = "desc" }, engine = "new" }, dkjson.decode(firstSearch.body))
			firstSearch.callback([[{"id":"first","total":1,"result":["item1"]}]])
			local finalSearch = table.remove(requests, 1)
			assert.are.equal(5, dkjson.decode(finalSearch.body).query.stats[1].value.min)
			finalSearch.callback([[{"id":"final","total":10,"result":["item1"]}]])
			assert.are.equal(finalSearch.body, mock_tradeQuery.lastQueries[1])
			assert.are.equal("https://www.pathofexile.com/trade/search/sony/Hardcore%20Test/final", mock_tradeQuery.controls.uri1.buf)
		end)

		for _, group in ipairs({
			{ type = "and", filters = {} },
			{ type = "count", value = { min = 1 }, filters = {} },
			{ type = "weight", value = { min = 10 }, filters = {} },
		}) do
			it("preserves " .. group.type .. " group semantics in purchase links", function()
				mock_tradeQuery.itemIndexTbl[1] = 1
				mock_tradeQuery.resultTbl[1] = { { trader = "ExampleAccount", weight = "100", priceType = "~b/o" } }
				mock_tradeQuery.lastQueries[1] = dkjson.encode({ query = { stats = { group } } })
				mock_tradeQuery.controls.whisperButton1.onClick()
				if group.type == "weight" then
					assert.same({ min = 99, max = 101 }, encodedQuery.stats[1].value)
				else
					assert.same(group, encodedQuery.stats[1])
				end
				assert.same({ input = "ExampleAccount" }, encodedQuery.filters.trade_filters.filters.account)
				assert.are.equal("https://www.pathofexile.com/trade/search/sony/Hardcore%20Test/encoded", openedUrl)
				assert.are.equal(openedUrl, copiedUrl)
			end)
		end
	end)

	describe("GetResultEvaluation", function()
		it("uses the first visible ring for a Pearl result without a selected slot", function()
			local tq = new("TradeQuery"):TradeQuery({ itemsTab = {} })
			tq.statSortSelectionList = {}
			tq.tradeQueryGenerator = new("TradeQueryGenerator"):TradeQueryGenerator({ itemsTab = {} })
			tq.itemsTab.slots = {
				["Ring 1"] = { slotName = "Ring 1", shown = function() return false end },
				["Ring 2"] = { slotName = "Ring 2", shown = function() return true end },
			}
			tq.slotTables[1] = { slotName = "Pearl of Tsoatha", unique = true }
			tq.resultTbl[1] = {
				[1] = { item_string = "Rarity: RARE\nBehemoth Hold\nGold Ring" },
			}
			local evaluatedSlot

			tq:GetResultEvaluation(1, 1, function(override)
				evaluatedSlot = override.repSlotName
				return {}
			end, {})

			assert.are.equal("Ring 2", evaluatedSlot)
			assert.are.equal("Ring 2", tq.slotTables[1].selectedSlotName)
		end)

		it("evaluates a socketed Megalomaniac by node combination", function()
			local slotTbl = {
				slotName = "Megalomaniac", unique = true, alreadyCorrupted = true, selectedJewelNodeId = 12345,
			}
			local tq = new("TradeQuery"):TradeQuery({ itemsTab = {} })
			tq.statSortSelectionList = {}
			tq.tradeQueryGenerator = new("TradeQueryGenerator"):TradeQueryGenerator({ itemsTab = {} })
			tq.itemsTab.build = {
				spec = {
					tree = {
						clusterNodeMap = {
							["Node One"] = { dn = "Node One" },
							["Node Two"] = { dn = "Node Two" },
							["Node Three"] = { dn = "Node Three" },
						}
					}
				}
			}
			tq.slotTables[1] = slotTbl
			tq.resultTbl[1] = {
				[1] = {
					item_string = table.concat({
						"1 Added Passive Skill is Node One",
						"1 Added Passive Skill is Node Two",
						"1 Added Passive Skill is Node Three",
					}, "\n")
				}
			}

			local evaluation = tq:GetResultEvaluation(1, 1, function() return {} end, {})

			assert.are.equal(4, #evaluation)
			for _, entry in ipairs(evaluation) do
				assert.is_table(entry.DNs)
				assert.is_true(#entry.DNs >= 2)
			end
		end)
	end)
	describe("ReduceOutput", function()
		it("preserves lower-is-better values for weighted result comparison", function()
			local weights = {
				{ stat = "PhysicalTakenHit", weightMult = 1, transform = function(value) return -value end },
			}
			mock_tradeQuery.statSortSelectionList = weights

			local baseOutput = { PhysicalTakenHit = 100 }
			local betterOutput = mock_tradeQuery:ReduceOutput({ PhysicalTakenHit = 80 })
			local worseOutput = mock_tradeQuery:ReduceOutput({ PhysicalTakenHit = 120 })
			local betterWeight = mock_queryGen.WeightedRatioOutputs(baseOutput, betterOutput, weights)
			local worseWeight = mock_queryGen.WeightedRatioOutputs(baseOutput, worseOutput, weights)

			assert.are.equal(80, betterOutput.PhysicalTakenHit)
			assert.is_true(betterWeight > worseWeight)
		end)

		it("uses selected minion stats for weighted result comparison", function()
			mock_tradeQuery.statSortSelectionList = { { stat = "AverageDamage" } }

			local result = mock_tradeQuery:ReduceOutput({
				AverageDamage = 10,
				Life = 100,
				Minion = {
					AverageDamage = 250,
					Life = 200,
				},
			})

			assert.are.equals(260, result.AverageDamage)
			assert.is_nil(result.Life)
		end)

		it("keeps fallback DPS stats when FullDPS is selected but not present", function()
			mock_tradeQuery.statSortSelectionList = { { stat = "FullDPS", weightMult = 1 } }

			local baseOutput = {
				CombinedDPS = 100,
				TotalDPS = 100,
				TotalDotDPS = 0,
			}
			local reducedOutput = mock_tradeQuery:ReduceOutput({
				CombinedDPS = 120,
				TotalDPS = 120,
				TotalDotDPS = 0,
			})

			local result = mock_queryGen.WeightedRatioOutputs(baseOutput, reducedOutput,
				mock_tradeQuery.statSortSelectionList)

			assert.are.equals(1.2, result)
		end)
	end)

	describe("bench craft result evaluation", function()
		local function makeCraft(spec)
			local lines = spec.lines or { spec.line }
			spec.line, spec.lines = nil, nil
			for _, line in ipairs(lines) do table.insert(spec, line) end
			spec.types = spec.types or { Ring = true }
			return spec
		end

		local prefixCraft = makeCraft({ type = "Prefix", group = "IncreasedLife",
			modTags = { "life" }, line = "+(51-55) to maximum Life" })
		local suffixCraft = makeCraft({ type = "Suffix", group = "Strength",
			modTags = { "attribute" }, line = "+(21-25) to Strength" })
		local originalEstimator

		before_each(function()
			originalEstimator = mock_queryGen.EstimateBenchCraftWeight
		end)

		after_each(function()
			mock_queryGen.EstimateBenchCraftWeight = originalEstimator
		end)

		local function makeRareRing(prefixCount, suffixCount, extraLines)
			local lines = { "Rarity: Rare", "Test Ring", "Sapphire Ring", "Implicits: 0" }
			local prefixLines = {
				"{prefix}+40 to maximum Mana",
				"{prefix}20% increased Armour",
				"{prefix}20% increased Evasion Rating",
			}
			local suffixLines = {
				"{suffix}+30% to Fire Resistance",
				"{suffix}+30% to Cold Resistance",
				"{suffix}+30% to Lightning Resistance",
			}
			for index = 1, prefixCount do table.insert(lines, prefixLines[index]) end
			for index = 1, suffixCount do table.insert(lines, suffixLines[index]) end
			for _, line in ipairs(extraLines or { }) do table.insert(lines, line) end
			return table.concat(lines, "\n")
		end

		local function craftOutput(args, lifeByText)
			for _, modLine in ipairs(args.repItem.explicitModLines or { }) do
				if modLine.crafted then
					for text, life in pairs(lifeByText) do
						if modLine.line:find(text, 1, true) then
							return { Life = life }
						end
					end
				end
			end
			return { Life = 100 }
		end

		local function evaluate(itemString, crafts, calcOverride, yieldFunc, evaluationPlan)
			local tradeQuery = new("TradeQuery"):TradeQuery({ itemsTab = { } })
			tradeQuery.tradeQueryGenerator = mock_queryGen
			tradeQuery.itemsTab.build = { data = { masterMods = crafts or { prefixCraft, suffixCraft } } }
			tradeQuery.statSortSelectionList = { { stat = "Life", weightMult = 1 } }
			tradeQuery.slotTables[1] = { slotName = "Ring 1", considerBenchCraft = true }
			tradeQuery.resultTbl[1] = {
				{ item_string = itemString },
				benchCraftEvaluationPlan = evaluationPlan,
			}
			local calcFunc = calcOverride or function(args)
				return craftOutput(args, { ["maximum Life"] = 300, ["to Strength"] = 150 })
			end
			local baseOutput = { Life = 100 }
			local evaluation = tradeQuery:GetResultEvaluation(1, 1, calcFunc, baseOutput, yieldFunc)[1]
			return evaluation, tradeQuery, calcFunc, baseOutput
		end

		local function assertNoCraft(evaluation, caseName)
			assert.are.equal(1, evaluation.weight, caseName)
			assert.is_nil(evaluation.benchCraft, caseName)
		end

		it("evaluates crafts only on the open affix side", function()
			local cases = {
				{ name = "suffix open", prefixCount = 3, suffixCount = 2, weight = 1.5, craftText = "to Strength" },
				{ name = "prefix open", prefixCount = 2, suffixCount = 3, craftText = "maximum Life" },
			}
			for _, case in ipairs(cases) do
				local evaluation = evaluate(makeRareRing(case.prefixCount, case.suffixCount))

				if case.weight then assert.are.equal(case.weight, evaluation.weight, case.name)
				else assert.is_true(evaluation.weight > 1, case.name) end
				assert.is_truthy(evaluation.benchCraftItemString:find(case.craftText, 1, true), case.name)
				assert.is_truthy(evaluation.benchCraftItemString:find("{crafted}", 1, true), case.name)
				assert.are.same({ 6 }, evaluation.benchCraftLineIndexes, case.name)
			end
		end)

		it("reuses cached craft evaluations when a shared calculator is provided", function()
			local calls = 0
			local _, tradeQuery, calcFunc, baseOutput = evaluate(makeRareRing(3, 2), { suffixCraft }, function(args)
				calls = calls + 1
				return craftOutput(args, { ["to Strength"] = 150 })
			end)

			tradeQuery:GetResultEvaluation(1, 1, calcFunc, baseOutput)

			assert.are.equal(2, calls)
		end)

		it("reevaluates crafts for a new calculator with the same weighted base", function()
			local dexterityCraft = makeCraft({ type = "Suffix", group = "Dexterity", line = "+25 to Dexterity" })
			local calls = 0
			local calcFunc = function(args)
				calls = calls + 1
				return craftOutput(args, { Strength = 150, Dexterity = 125 })
			end
			local generator = new("TradeQueryGenerator"):TradeQueryGenerator({ itemsTab = { } })
			generator.modWeights = { { tradeModId = "test.stat" } }
			generator.calcContext.calcFunc = calcFunc
			local plan = generator:CreateBenchCraftEvaluationPlan({ { stat = "Life", weightMult = 1 } })
			mock_queryGen.EstimateBenchCraftWeight = function(_, craft) return craft == suffixCraft and 2 or 1 end
			local _, tradeQuery, _, baseOutput = evaluate(makeRareRing(3, 2), { suffixCraft, dexterityCraft }, calcFunc, nil, plan)
			assert.are.equal(2, calls)

			local evaluation = tradeQuery:GetResultEvaluation(1, 1, function(args)
				return craftOutput(args, { Strength = 125, Dexterity = 200 })
			end, baseOutput)[1]

			assert.are.equal(2, evaluation.weight)
		end)

		it("does not assign a new calculator to a suspended evaluation's prior result", function()
			local _, tradeQuery, _, baseOutput = evaluate(makeRareRing(3, 2), { suffixCraft })
			local calcFunc = function(args) return craftOutput(args, { ["to Strength"] = 200 }) end
			local pending = coroutine.create(function()
				tradeQuery:GetResultEvaluation(1, 1, calcFunc, baseOutput, coroutine.yield)
			end)
			assert.is_true(coroutine.resume(pending))

			assert.are.equal(2, tradeQuery:GetResultEvaluation(1, 1, calcFunc, baseOutput)[1].weight)
		end)

		it("does not publish changed weights over a suspended evaluation's prior result", function()
			local _, tradeQuery, calcFunc, baseOutput = evaluate(makeRareRing(3, 2), { suffixCraft })
			tradeQuery.statSortSelectionList = { { stat = "Life", weightMult = 2 } }
			local pending = coroutine.create(function()
				tradeQuery:GetResultEvaluation(1, 1, calcFunc, baseOutput, coroutine.yield)
			end)
			assert.is_true(coroutine.resume(pending))
			assert.are.equal("suspended", coroutine.status(pending))

			assert.are.equal(3, tradeQuery:GetResultEvaluation(1, 1, calcFunc, baseOutput)[1].weight)
		end)

		it("does not evaluate crafts unavailable for the item type", function()
			local amuletCraft = makeCraft({ type = "Prefix", group = "IncreasedLife", modTags = { "life" },
				types = { Amulet = true }, line = "+(51-55) to maximum Life" })
			local evaluation = evaluate(makeRareRing(2, 2), { amuletCraft })

			assertNoCraft(evaluation, "Ring cannot use Amulet craft")
		end)

		it("previews the same craft roll that was used for evaluation", function()
			local evaluatedCraftLine
			local evaluation = evaluate(makeRareRing(3, 2), { suffixCraft }, function(args)
				for _, modLine in ipairs(args.repItem.explicitModLines or { }) do
					if modLine.crafted then
						evaluatedCraftLine = itemLib.applyRange(modLine.line, modLine.range, 1, 1)
						return { Life = 200 }
					end
				end
				return { Life = 100 }
			end)
			local previewItem = new("Item"):Item(evaluation.benchCraftItemString)
			local previewModLine = previewItem.explicitModLines[evaluation.benchCraftLineIndexes[1]]
			local previewCraftLine = itemLib.applyRange(previewModLine.line, previewModLine.range, 1, 1)

			assert.are.equal(evaluatedCraftLine, previewCraftLine)
			assert.are.equal(main.defaultItemAffixQuality or 0.5, previewModLine.range)
		end)

		it("replaces an existing bench craft", function()
			for _, itemString in ipairs({
				makeRareRing(3, 2, { "{crafted}{suffix}+20 to Dexterity" }),
				makeRareRing(0, 0, { "{crafted}{suffix}+20 to Dexterity" }),
			}) do
				local evaluation = evaluate(itemString, { suffixCraft })

				assert.is_not_nil(evaluation.benchCraftReplaced)
				assert.is_truthy(evaluation.benchCraftItemString:find("to Strength", 1, true))
				assert.is_nil(evaluation.benchCraftItemString:find("+20 to Dexterity", 1, true))
			end
		end)

		it("does not replace a fractured crafted modifier", function()
			local evaluation = evaluate(makeRareRing(3, 2, { "{crafted}{fractured}{suffix}+20 to Dexterity" }), { suffixCraft })

			assertNoCraft(evaluation, "fractured craft is locked")
		end)

		it("keeps an existing bench craft when every replacement is worse", function()
			local evaluation = evaluate(makeRareRing(1, 1, { "{crafted}{prefix}+50 to maximum Life" }), { suffixCraft })

			assert.is_true(evaluation.weight > 1)
			assert.is_nil(evaluation.benchCraft)
			assert.is_nil(evaluation.benchCraftReplaced)
		end)

		it("removes every line of a replaced multi-line craft", function()
			local evaluation = evaluate(makeRareRing(1, 1, {
				"{crafted}{prefix}{modGroup:trade:crafted:0}+20 to Dexterity",
				"{crafted}{prefix}{modGroup:trade:crafted:0}10% increased Rarity of Items found",
			}), { suffixCraft })

			assert.is_not_nil(evaluation.benchCraftReplaced)
			assert.is_nil(evaluation.benchCraftItemString:find("+20 to Dexterity", 1, true))
			assert.is_nil(evaluation.benchCraftItemString:find("10% increased Rarity", 1, true))
		end)

		it("tracks the replacement preview line with catalyst scaling", function()
			local itemString = makeRareRing(3, 2, { "{crafted}{suffix}+20 to Dexterity" })
				:gsub("Implicits: 0", "Catalyst: Intrinsic\nCatalystQuality: 20\nImplicits: 0")
			local evaluation = evaluate(itemString, { suffixCraft })
			local previewItem = new("Item"):Item(evaluation.benchCraftItemString)
			local previewModLine = previewItem.explicitModLines[evaluation.benchCraftLineIndexes[1]]

			assert.is_true(previewModLine.crafted)
			assert.is_truthy(previewModLine.line:find("to Strength", 1, true))
			assert.is_nil(evaluation.benchCraftItemString:find("+20 to Dexterity", 1, true))
		end)

		it("allows another bench craft with multiple crafted modifiers", function()
			local evaluation = evaluate(makeRareRing(1, 1, {
				"{crafted}{suffix}Can have up to 3 Crafted Modifiers",
				"{crafted}{fractured}{suffix}+20 to Dexterity",
			}), { prefixCraft })

			assert.is_truthy(evaluation.benchCraftItemString:find("maximum Life", 1, true))
			assert.is_truthy(evaluation.benchCraftItemString:find("{fractured}", 1, true))
			assert.is_nil(evaluation.benchCraftReplaced)
		end)

		it("does not add a fourth craft when crafted modifiers have distinct source indices", function()
			local evaluation = evaluate(makeRareRing(1, 0, {
				"{crafted}{suffix}{modGroup:trade:crafted:0}Can have up to 3 Crafted Modifiers",
				"{crafted}{suffix}{modGroup:trade:crafted:1}+20% to Fire Resistance",
				"{crafted}{suffix}{modGroup:trade:crafted:2}+20% to Cold Resistance",
			}), { prefixCraft })

			assertNoCraft(evaluation, "crafted modifier limit")
		end)

		it("does not evaluate crafts on corrupted or mirrored items", function()
			for _, marker in ipairs({ "Corrupted", "Mirrored" }) do
				local evaluation = evaluate(makeRareRing(1, 1, { marker }))
				assertNoCraft(evaluation, marker)
			end
		end)

		it("does not duplicate an existing affix group", function()
			local evaluation = evaluate(makeRareRing(1, 3, { "{prefix}+50 to maximum Life" }), { prefixCraft })

			assertNoCraft(evaluation, "existing affix group")
		end)

		it("blocks a craft when a differently worded explicit mod occupies its group", function()
			local minionCountCraft = makeCraft({ type = "Prefix", group = "MaximumMinionCount",
				types = { Helmet = true },
				lines = {
					"+1 to maximum number of Raised Zombies",
					"+1 to maximum number of Skeletons",
				} })
			local itemString = table.concat({
				"Rarity: Rare",
				"Test Helmet",
				"Hubris Circlet",
				"Implicits: 0",
				"{prefix}+1 to maximum number of Spectres",
			}, "\n")

			local evaluation = evaluate(itemString, { minionCountCraft })

			assertNoCraft(evaluation, "same group with different wording")
		end)

		it("rejects incomplete or contradictory explicit affix metadata", function()
			local cases = {
				{ name = "side absent", lines = { "+50 to maximum Life" } },
				{ name = "metadata absent", lines = { } },
				{ name = "sides contradictory", lines = {
					"{prefix}{modGroup:trade:explicit:0}+50 to maximum Life",
					"{suffix}{modGroup:trade:explicit:0}+30% to Fire Resistance",
				} },
			}
			for _, case in ipairs(cases) do
				local evaluation = evaluate(makeRareRing(0, 0, case.lines), { suffixCraft })
				assertNoCraft(evaluation, case.name)
			end
		end)

		it("counts multi-line trade affixes once", function()
			local independentPrefixCraft = copyTable(suffixCraft, true)
			independentPrefixCraft.type = "Prefix"
			local evaluation = evaluate(makeRareRing(1, 3, {
				"{prefix}{modGroup:trade:explicit:0}+50 to maximum Life",
				"{prefix}{modGroup:trade:explicit:0}20% increased Armour",
			}), { independentPrefixCraft })

			assert.is_true(evaluation.weight > 1)
			assert.is_truthy(evaluation.benchCraftItemString:find("to Strength", 1, true))
		end)

		it("reuses the parsed item without leaking prior craft candidates", function()
			local crafts = { suffixCraft, makeCraft({ type = "Suffix", group = "Dexterity",
				modTags = { "attribute" }, line = "+(21-25) to Dexterity" }) }
			local calls = 0
			local maxCraftedLines = 0
			local evaluation = evaluate(makeRareRing(3, 2), crafts, function(args)
				calls = calls + 1
				local craftedLines = 0
				for _, modLine in ipairs(args.repItem.explicitModLines or { }) do
					if modLine.crafted then
						craftedLines = craftedLines + 1
					end
				end
				maxCraftedLines = math.max(maxCraftedLines, craftedLines)
				return { Life = 100 + craftedLines }
			end)

			assert.are.equal(3, calls)
			assert.are.equal(1, maxCraftedLines)
			assert.is_truthy(evaluation.benchCraft)
		end)

		it("provides a cooperative yield point after the item and every bench craft", function()
			local calls = 0
			local yields = 0

			evaluate(makeRareRing(3, 2), { suffixCraft }, function()
				calls = calls + 1
				return { Life = 100 }
			end, function()
				yields = yields + 1
			end)

			assert.are.equal(2, calls)
			assert.are.equal(calls, yields)
		end)

		it("fully evaluates only the highest estimated-weight legal bench craft", function()
			local predictedBest = makeCraft({ type = "Suffix", group = "PredictedBest",
				statOrder = { 1 }, line = "+(1-1) to Strength" })
			local actualBest = makeCraft({ type = "Suffix", group = "ActualBest",
				statOrder = { 2 }, line = "+(2-2) to Dexterity" })
			local calls = 0
			local calcFunc = function(args)
				calls = calls + 1
				return craftOutput(args, { Dexterity = 300, Strength = 200 })
			end
			local evaluationPlan = { statWeights = { { stat = "Life", weightMult = 1 } }, calcFunc = calcFunc }
			mock_queryGen.EstimateBenchCraftWeight = function(_, craft, receivedPlan)
				assert.are.equal(evaluationPlan, receivedPlan)
				return craft == predictedBest and 2 or 1
			end
			local evaluation = evaluate(makeRareRing(3, 2), { actualBest, predictedBest }, calcFunc, nil, evaluationPlan)
			assert.are.equal(2, calls)
			assert.is_truthy(evaluation.benchCraftItemString:find("Strength", 1, true))
		end)

		it("evaluates the best general craft and each highest-level local group", function()
			local localStunLow = makeCraft({ type = "Prefix", group = "LocalStunDuration", level = 20,
				line = "11% increased Stun Duration on Enemies" })
			local localStunHigh = makeCraft({ type = "Prefix", group = "LocalStunDuration", level = 40,
				line = "22% increased Stun Duration on Enemies" })
			local localEnergyShield = makeCraft({ type = "Prefix", group = "LocalIncreasedEnergyShield", level = 30,
				line = "+10 to maximum Energy Shield" })
			local generalBest = makeCraft({ type = "Prefix", group = "IncreasedLife", level = 30,
				line = "+20 to maximum Life" })
			local generalWorse = makeCraft({ type = "Prefix", group = "IncreasedMana", level = 30,
				line = "+20 to maximum Mana" })
			mock_queryGen.EstimateBenchCraftWeight = function(_, craft)
				return craft == generalBest and 2 or 1
			end
			local evaluatedLines = { }
			local calcFunc = function(args)
				for _, modLine in ipairs(args.repItem.explicitModLines or { }) do
					if modLine.crafted then
						evaluatedLines[modLine.line] = true
					end
				end
				return { Life = 100 }
			end
			local evaluationPlan = { statWeights = { { stat = "Life", weightMult = 1 } }, calcFunc = calcFunc }
			evaluate(makeRareRing(2, 3), {
				localStunLow, localStunHigh, localEnergyShield, generalWorse, generalBest,
			}, calcFunc, nil, evaluationPlan)
			assert.is_nil(evaluatedLines["11% increased Stun Duration on Enemies"])
			assert.is_true(evaluatedLines["22% increased Stun Duration on Enemies"])
			assert.is_true(evaluatedLines["+10 to maximum Energy Shield"])
			assert.is_true(evaluatedLines["+20 to maximum Life"])
			assert.is_nil(evaluatedLines["+20 to maximum Mana"])
		end)

		it("uses item scaling when selecting the best general craft", function()
			local attributeCraft = makeCraft({ type = "Suffix", group = "Strength",
				modTags = { "attribute" }, line = "+20 to Strength" })
			local lifeCraft = makeCraft({ type = "Suffix", group = "LifeRegeneration",
				modTags = { "life" }, line = "Regenerate 20 Life per second" })
			local calcFunc = function(args) return craftOutput(args, { Strength = 200 }) end
			local evaluationPlan = { statWeights = { { stat = "Life", weightMult = 1 } }, calcFunc = calcFunc }
			mock_queryGen.EstimateBenchCraftWeight = function(_, craft, _, valueScalar)
				return (craft == attributeCraft and 100 or 110) * valueScalar
			end
			local itemString = makeRareRing(3, 2)
				:gsub("Implicits: 0", "Catalyst: Intrinsic\nCatalystQuality: 20\nImplicits: 0")
			local evaluation = evaluate(itemString, { lifeCraft, attributeCraft }, calcFunc, nil, evaluationPlan)
			assert.is_truthy(evaluation.benchCraftItemString:find("Strength", 1, true))
		end)

		it("falls back to exhaustive evaluation when stat weights changed after the query", function()
			local strengthCraft = makeCraft({ type = "Suffix", group = "Strength", line = "+1 to Strength" })
			local dexterityCraft = makeCraft({ type = "Suffix", group = "Dexterity", line = "+2 to Dexterity" })
			local calls = 0
			local calcFunc = function(args)
				calls = calls + 1
				return craftOutput(args, { Dexterity = 190, Strength = 150 })
			end
			local stalePlan = { statWeights = { { stat = "Life", weightMult = 2 } }, calcFunc = calcFunc }
			mock_queryGen.EstimateBenchCraftWeight = function(_, _, receivedPlan)
				assert.is_nil(receivedPlan)
			end
			local evaluation = evaluate(makeRareRing(3, 2), { strengthCraft, dexterityCraft }, calcFunc, nil, stalePlan)
			assert.are.equal(3, calls)
			assert.are.equal(190, evaluation.output.Life)
			assert.is_truthy(evaluation.benchCraftItemString:find("Dexterity", 1, true))
		end)

		it("evaluates only the highest-level craft in a group", function()
			local crafts = {
				makeCraft({ type = "Suffix", group = "FlaskEffectAndFlaskChargesGained", level = 60,
					lines = { "20% reduced Flask Charges gained", "(8-10)% increased Effect of Flasks on you" } }),
				makeCraft({ type = "Suffix", group = "FlaskEffectAndFlaskChargesGained", level = 75,
					lines = { "33% reduced Flask Charges gained", "(11-14)% increased Effect of Flasks on you" } }),
			}
			local evaluation = evaluate(makeRareRing(3, 2), crafts, function(args)
				return craftOutput(args, { ["20% reduced"] = 200, ["33% reduced"] = 150 })
			end)

			assert.is_truthy(evaluation.benchCraftItemString:find("33% reduced", 1, true))
		end)

		it("reconstructs every line of a multi-line craft without changing the listing", function()
			local multiLineCraft = makeCraft({ type = "Suffix", group = "FlaskEffectAndFlaskChargesGained",
				lines = { "20% reduced Flask Charges gained", "(8-10)% increased Effect of Flasks on you" } })
			local originalItemString = makeRareRing(3, 2)
			local evaluation, tradeQuery = evaluate(originalItemString, { multiLineCraft }, function(args)
				for _, modLine in ipairs(args.repItem.explicitModLines or { }) do
					if modLine.crafted then
						return { Life = 200 }
					end
				end
				return { Life = 100 }
			end)
			local reconstructedItem = new("Item"):Item(evaluation.benchCraftItemString)
			local craftedLines = { }
			for _, lineIndex in ipairs(evaluation.benchCraftLineIndexes) do
				local modLine = reconstructedItem.explicitModLines[lineIndex]
				assert.is_true(modLine.crafted)
				table.insert(craftedLines, modLine.line)
			end

			assert.are.equal(originalItemString, tradeQuery.resultTbl[1][1].item_string)
			assert.are.same({ "20% reduced Flask Charges gained", "(8-10)% increased Effect of Flasks on you" }, craftedLines)
		end)

		it("reports the score breakdown of the evaluated bench craft", function()
			local evaluation = evaluate(makeRareRing(3, 2), { suffixCraft })

			assert.is_truthy(evaluation.benchCraft)
			assert.are.equal(50, evaluation.statDetails[1].percentChange)
		end)

		it("yields while scoring results that the sort mode left unevaluated", function()
			local tradeQuery = newEvaluationQuery({
				{ item_string = makeRareRing(3, 2), amount = 1, currency = "chaos" },
				{ item_string = makeRareRing(3, 2), amount = 2, currency = "chaos" },
			})
			tradeQuery.controls.fullPrice = { label = "" }
			tradeQuery.controls.resultDropdown1 = { SetList = function() end }
			tradeQuery.tradeQueryGenerator = mock_queryGen
			local calcFunc = function(args)
				return craftOutput(args, { ["to Strength"] = 150 })
			end
			tradeQuery.itemsTab.build = {
				data = { masterMods = { suffixCraft } },
				calcsTab = { GetMiscCalculator = function() return calcFunc, { Life = 100 } end },
			}
			tradeQuery.statSortSelectionList = { { stat = "Life", weightMult = 1 } }
			tradeQuery.slotTables[1] = { slotName = "Ring 1", considerBenchCraft = true }
			tradeQuery.sortModes = { Weight = "(Highest) Weighted Sum" }
			tradeQuery.itemSortSelectionList = { tradeQuery.sortModes.Weight }
			tradeQuery.resultEvaluationContexts[1] = { }
			local yields = { }

			tradeQuery:UpdateControlsWithItems(1, function(current, total)
				table.insert(yields, { progress = current .. "/" .. total, pending = tradeQuery:IsResultRankingPending(1) })
			end)

			assert.are.equal("2/2", yields[#yields].progress)
			assert.is_true(yields[#yields].pending)
			assert.are.equal(1, tradeQuery.itemIndexTbl[1])
		end)
	end)

	describe("ComputeStatDetails", function()
		it("uses Trader's FullDPS fallback inputs", function()
			mock_tradeQuery.statSortSelectionList = { { label = "Full DPS", stat = "FullDPS", weightMult = 1 } }

			local result = mock_tradeQuery:ComputeStatDetails({
				CombinedDPS = 100,
				TotalDPS = 100,
				TotalDotDPS = 0,
			}, {
				CombinedDPS = 100,
				TotalDPS = 200,
				TotalDotDPS = 0,
			})

			assert.are.equals(50, result[1].percentChange)
		end)

		it("reports lower-is-better stat improvements as positive", function()
			mock_tradeQuery.statSortSelectionList = {
				{
					label = "Taken Phys dmg",
					stat = "PhysicalTakenHit",
					weightMult = 1,
					transform = function(value) return -value end,
				},
			}

			local result = mock_tradeQuery:ComputeStatDetails({ PhysicalTakenHit = 100 }, { PhysicalTakenHit = 80 })

			assert.is_true(math.abs(result[1].percentChange - 20) < 0.0001)
		end)

		it("caps displayed increases to Trader's scoring maximum", function()
			mock_tradeQuery.statSortSelectionList = { { label = "Life", stat = "Life", weightMult = 1 } }
			local maxStatIncrease = data.misc.maxStatIncrease

			local result = mock_tradeQuery:ComputeStatDetails({ Life = 1 }, { Life = maxStatIncrease + 1 })

			assert.are.equals((maxStatIncrease - 1) * 100, result[1].percentChange)
		end)

		it("reports unchanged zero-value stats as unchanged", function()
			mock_tradeQuery.statSortSelectionList = { { label = "Block Chance", stat = "BlockChance", weightMult = 1 } }

			local result = mock_tradeQuery:ComputeStatDetails({ BlockChance = 0 }, { BlockChance = 0 })

			assert.are.equals(0, result[1].percentChange)
		end)

		it("reports improvements from zero as positive", function()
			mock_tradeQuery.statSortSelectionList = { { label = "Block Chance", stat = "BlockChance", weightMult = 1 } }
			local maxStatIncrease = data.misc.maxStatIncrease

			local result = mock_tradeQuery:ComputeStatDetails({ BlockChance = 0 }, { BlockChance = 0.5 })

			assert.are.equals((maxStatIncrease - 1) * 100, result[1].percentChange)
		end)
	end)

	describe("GetResultScorePercent", function()
		it("returns the weighted average stat delta", function()
			local result = mock_tradeQuery:GetResultScorePercent({
				statDetails = {
					{ percentChange = 10, weightMult = 1 },
					{ percentChange = -10, weightMult = 0.5 },
				},
			})

			assert.is_true(math.abs(result - (10 / 3)) < 0.0001)
		end)
	end)

	describe("result dropdown sizing", function()
		it("reserves space between labels and score details", function()
			local entry = { label = "A result item label", detail = "+123.4%" }
			local dropdown = new("DropDownControl"):DropDownControl(nil, { 0, 0, 100, 20 }, { entry })
			dropdown.maxDroppedWidth = 1000
			dropdown:CheckDroppedWidth(true)

			local textWidth = DrawStringWidth(16, "VAR", entry.label) + DrawStringWidth(16, "VAR", entry.detail)
			assert.is_true(dropdown.droppedWidth >= textWidth + 36)
		end)
	end)
end)
