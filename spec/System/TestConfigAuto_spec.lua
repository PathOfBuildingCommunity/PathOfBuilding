describe("TestConfigAuto", function()
	local auto = require("Modules.ConfigAutoScan")
	local rules = require("Modules.ConfigAutoRulesBuild")
	local options = require("Modules.ConfigOptions")

	local function recalc()
		build.configTab:BuildModList()
		build.buildFlag = true
		runCallback("OnFrame")
	end
	local function gems(text, mainGroup)
		build.skillsTab:PasteSocketGroup(text)
		build.mainSocketGroup = mainGroup or #build.skillsTab.socketGroupList
		runCallback("OnFrame")
	end
	local function mods(text)
		build.configTab.input.customMods = text
		recalc()
	end
	local function equip(text, base)
		build.itemsTab:CreateDisplayItemFromRaw("Rarity: RARE\nAuto Source\n" .. (base or "Gold Ring") .. "\nImplicits: 0\n" .. text)
		build.itemsTab:AddDisplayItem()
		runCallback("OnFrame")
	end
	local function option(var)
		for _, entry in ipairs(options) do if entry.var == var then return entry end end
	end
	local function scan(mapping, seconds)
		local list, report = auto.Detect(build, mapping, seconds)
		local found = { }
		for _, entry in ipairs(list) do found[entry.var] = entry end
		return found, list, report
	end
	-- Select exactly the given proposals from a live scan and apply them like the UI does
	local function applyVars(vars, mapping, seconds, choices)
		local found, list = scan(mapping, seconds)
		for _, entry in ipairs(list) do entry.selected = false end
		for _, var in ipairs(vars) do
			local entry = assert(found[var], "no proposal for " .. var)
			if choices and choices[var] ~= nil then
				assert.is_true(auto.Choose(list, entry, choices[var]), var)
			elseif not entry.selected then
				auto.Toggle(list, entry)
			end
		end
		assert.is_nil(auto.SelectionError(build.configTab, list))
		assert.is_true(auto.Apply(build.configTab, list))
		runCallback("OnFrame")
		for _, var in ipairs(vars) do assert.are.equal(found[var].value, build.configTab.input[var], var) end
		return found
	end
	-- Apply, read the native result, undo, and check inputs and the native result are restored
	local function applyAndUndo(vars, read, mapping, seconds, choices)
		local config = build.configTab
		recalc()
		config:ResetUndo()
		local inputs, before = copyTable(config.input), read()
		applyVars(vars, mapping, seconds, choices)
		local after = read()
		config:Undo()
		runCallback("OnFrame")
		assert.are.same(inputs, config.input)
		assert.are.equal(before, read())
		return before, after
	end
	local function output(name)
		return function() return build.calcsTab.mainOutput[name] or 0 end
	end
	local function condition(actor, name)
		return function() return build.calcsTab.mainEnv[actor].modDB:GetCondition(name) == true end
	end

	before_each(function()
		newBuild()
		gems("Fireball 20/0  1\n")
	end)

	it("uses parsed triggers without turning a conditional source into a guaranteed buff", function()
		-- https://poedb.tw/us/Disintegrator and https://poedb.tw/us/Garb_of_the_Ephemeral
		equip("25% chance to gain a Siphoning Charge when you use a Skill\nAdds 20 to 26 Physical Damage to Attacks and Spells per Siphoning Charge"
			.. "\nGain a Divine Charge on Hit\nYou gain Divinity for 10 seconds on reaching maximum Divine Charges")
		local found = scan()
		for _, var in ipairs({ "useSiphoningCharges", "buffDivinity" }) do
			local entry = assert(found[var], var)
			assert.is_true(entry.review)
			assert.is_false(entry.selected)
			assert.is_truthy(entry.reason:find("Auto Source", 1, true))
		end
	end)

	it("scans without writing inputs, placeholders, controls, undo, modFlag or the calculation cache", function()
		equip("10% chance to gain a Frenzy Charge on Hit")
		local config = build.configTab
		config.input.enemyIsBoss = "Pinnacle"
		recalc()
		local set = config.configSets[config.activeConfigSetId]
		local inputs, placeholders = copyTable(set.input), copyTable(set.placeholder)
		local modList, env, undo, modFlag = config.modList, build.calcsTab.mainEnv, #config.undo, config.modFlag
		local control = config.varControls.enemyLevel
		local setPlaceholder, writes = control.SetPlaceholder, 0
		control.SetPlaceholder = function(...) writes = writes + 1 return setPlaceholder(...) end
		local cache = GlobalCache.cachedData.CALCULATOR
		local keys = { }
		for key in pairs(cache) do keys[key] = true end
		-- Only the input changes tier, so any control write during the scan would be visible
		config.input.enemyIsBoss = "Uber"
		auto.Detect(build)
		local _, expected = auto.Detect(build, true)
		-- The automatic check steps the same scan over frames; between steps the real cache is in place
		local scan, steps, done, ok, report = auto.StartDetect(build, true), 0
		repeat
			done, ok, _, report = auto.ResumeDetect(scan, -1)
			steps = steps + 1
			assert.are.equal(cache, GlobalCache.cachedData.CALCULATOR)
		until done
		assert.is_true(ok and steps > 1)
		local function values(entries)
			local result = { }
			for _, entry in ipairs(entries) do result[entry.var] = tostring(entry.value) end
			return result
		end
		assert.are.same(values(expected), values(report))
		control.SetPlaceholder = setPlaceholder
		config.input.enemyIsBoss = "Pinnacle"
		assert.are.equal(0, writes)
		assert.are.same(inputs, set.input)
		assert.are.same(placeholders, set.placeholder)
		assert.are.equal(modList, config.modList)
		assert.are.equal(env, build.calcsTab.mainEnv)
		assert.are.equal(undo, #config.undo)
		assert.are.equal(modFlag, config.modFlag)
		assert.are.equal(cache, GlobalCache.cachedData.CALCULATOR)
		for key in pairs(cache) do assert.is_true(keys[key], "scan leaked into the cache: " .. tostring(key)) end
		local job = auto.StartDetect(build, true)
		assert.is_false(auto.ResumeDetect(job, 0))
		build.skillsTab.socketGroupList[1].gemList[1].skillPart = 2
		repeat done, ok = auto.ResumeDetect(job, 0) until done
		assert.is_false(ok)
		assert.are.equal(cache, GlobalCache.cachedData.CALCULATOR)
	end)

	it("applies a charge checkbox only together with its estimate, in one undo step", function()
		equip("10% chance to gain a Frenzy Charge on Hit")
		local config = build.configTab
		local found = scan()
		found.useFrenzyCharges.selected = true
		assert.is_false(auto.Apply(config, { found.useFrenzyCharges }))
		assert.is_nil(config.input.useFrenzyCharges)
		local before, after = applyAndUndo({ "useFrenzyCharges", "overrideFrenzyCharges" }, output("FrenzyCharges"))
		assert.is_true(after > before)
	end)

	it("uses incoming blocks for charge gain independently of outgoing hits", function()
		-- https://poedb.tw/us/Swagger
		equip("25% chance to gain a Frenzy Charge when you Block")
		mods("+50% Chance to Block Attack Damage")
		local function estimate(rate)
			local entries = auto.Detect(build, false, 4, nil, { incomingHitRate = rate, incomingAttackShare = 100 })
			local byVar = { }
			for _, entry in ipairs(entries) do byVar[entry.var] = entry end
			return byVar
		end
		assert.is_nil(estimate(0).useFrenzyCharges)
		local slow, fast = estimate(1), estimate(10)
		assert.is_true(slow.useFrenzyCharges.review)
		assert.is_true(slow.overrideFrenzyCharges.review)
		assert.is_true(fast.useFrenzyCharges.selected)
		assert.is_true(fast.overrideFrenzyCharges.selected)
	end)

	it("applies a recent Travel Skill condition and raises native damage", function()
		gems("Flame Dash 20/0  1\n", 1)
		mods("32% increased Damage if you've used a Travel Skill Recently")
		local before, after = applyAndUndo({ "conditionUsedTravelSkillRecently" }, output("TotalDPS"))
		assert.is_true(after > before)
	end)

	it("applies enemy Ignited from a real always-Ignite source", function()
		mods("Hits always Ignite\nAdds 23 to 42 Fire Damage against Ignited Enemies")
		local before, after = applyAndUndo({ "conditionEnemyIgnited" }, condition("enemy", "Ignited"))
		assert.is_false(before)
		assert.is_true(after)
	end)

	it("applies the Spectral Wolf count from a real on-kill trigger while mapping", function()
		equip("Trigger Level 10 Summon Spectral Wolf on Kill")
		local before, after = applyAndUndo({ "configSpectralWolfCount" }, function()
			return build.calcsTab.mainEnv.player.modDB:GetMultiplier("SpectralWolfConfig")
		end, true)
		assert.is_true(after > before)
	end)

	it("applies a Balance of Terror self-only curse so the curse no longer reaches the enemy", function()
		gems("Enfeeble 20/0  1\n", 1)
		equip("+40% to Critical Strike Multiplier if you've cast Enfeeble in the past 10 seconds")
		local before, after = applyAndUndo({ "balanceOfTerrorSelfCastEnfeeble" }, condition("enemy", "Cursed"), false, nil, { balanceOfTerrorSelfCastEnfeeble = true })
		assert.is_true(before)
		assert.is_false(after)
	end)

	it("applies enemy Shocked Ground from a real ground source", function()
		equip("Drops Shocked Ground while moving, lasting 2 seconds")
		local before, after = applyAndUndo({ "conditionEnemyOnShockedGround" }, condition("enemy", "OnShockedGround"))
		assert.is_false(before)
		assert.is_true(after)
	end)

	it("applies imported bandit and pantheon choices to native stats", function()
		build.configTab.input.bandit = "Oak"
		build.configTab.input.pantheonMajorGod = "None"
		recalc()
		rules.Quests.Capture(build, { bandit_choice = "Alira", pantheon_major = "Arakaali" }, "Test Character")
		build.Act = 6
		local function banditResist()
			return build.calcsTab.mainEnv.player.modDB:Sum("BASE", { source = "Bandit" }, "ElementalResist")
		end
		local resistBefore = banditResist()
		applyVars({ "bandit", "pantheonMajorGod" })
		assert.are.equal("Alira", build.configTab.input.bandit)
		assert.are.equal("Arakaali", build.configTab.input.pantheonMajorGod)
		assert.is_true(banditResist() > resistBefore)
		assert.is_true(build.calcsTab.mainEnv.player.modDB:Sum("INC", { source = "Pantheon" }, "DamageTakenOverTime") < 0)
	end)

	it("keeps mapping conditions when the main skill uses an implicit rotation default", function()
		equip("18% increased Damage if you've Killed Recently")
		equip("Adds 10 to 20 Physical Damage", "Corsair Sword")
		gems("Heavy Strike 20/0  1\nRuthless 20/0  1")
		local config = build.configTab
		local base = config.configSets[config.activeConfigSetId]
		assert.is_truthy(scan(true, 4).ruthlessSupportMode)
		assert.is_true(auto.BuildSetup(build, base, true).input.conditionKilledRecently)
		assert.is_nil(base.input.ruthlessSupportMode)
		base.input.ruthlessSupportMode = "INVALID"
		assert.is_true(scan(true, 4).conditionKilledRecently.review)
		assert.are.equal("INVALID", base.input.ruthlessSupportMode)
		base.input.ruthlessSupportMode = nil

		gems("Arc 20/0  1\nUnleash 20/0  1")
		assert.is_truthy(scan(true, 4).waitForMaxSeals)
		assert.is_true(auto.BuildSetup(build, base, true).input.conditionKilledRecently)

		gems("Cold Snap 20/0  1")
		local found = scan(true, 4)
		assert.is_truthy(found.ColdSnapBypassCD)
		assert.is_true(found.conditionKilledRecently.selected)

		gems("Flicker Strike 20/0  1")
		assert.is_true(scan(true, 4).conditionKilledRecently.selected)
		local ui = require("Modules.ConfigAutoUI")
		ui.Select(config, "maps")
		assert.is_false(config.input.FlickerStrikeBypassCD)
		assert.is_true(config.input.conditionKilledRecently)
		loadBuildFromXML(build:SaveDB("code"), "Natural cooldown")
		runCallback("OnFrame")
		assert.is_false(build.configTab.input.FlickerStrikeBypassCD)
		assert.is_true(build.calcsTab.mainOutput.Cooldown > 0)
	end)

	it("keeps Cruelty at PoB's native default instead of writing an explicit zero", function()
		gems("Fireball 20/0  1\nCruelty 20/0  1\n", 2)
		local config = build.configTab
		local set = config.configSets[config.activeConfigSetId]
		local draft = auto.BuildSetup(build, set, false)
		assert.is_nil(draft.input.overrideCruelty)
		assert.is_nil(draft.placeholder.overrideCruelty)
		set.input.overrideCruelty = 0
		recalc()
		draft = auto.BuildSetup(build, set, false)
		assert.is_nil(draft.input.overrideCruelty)
		assert.are.equal(0, set.input.overrideCruelty)
	end)

	it("reports Onslaught from a Silver Flask and an enemy Blind PoB applies as derived and refuses to write them", function()
		local item = new("Item"):Item("Rarity: NORMAL\nSilver Flask")
		build.itemsTab:AddItem(item, true)
		local slot = build.itemsTab.slots["Flask 1"]
		slot:SetSelItemId(item.id)
		slot.active = true
		build.configTab.input.overrideBuffBlinded = 20
		mods("Nearby Enemies are Blinded\n10% increased Damage against Blinded Enemies")
		assert.is_true(condition("player", "Onslaught")())
		assert.is_true(condition("enemy", "Blinded")())
		local found, _, report = scan()
		for _, var in ipairs({ "buffOnslaught", "conditionEnemyBlinded" }) do
			assert.is_nil(found[var], var)
			local entry
			for _, row in ipairs(report) do if row.var == var then entry = row end end
			assert.is_true(assert(entry, var).derived, var)
			assert.is_truthy(auto.CalculatedEffect(build, var), var)
			entry.selected = true
			assert.is_false(auto.Apply(build.configTab, { entry }), var)
			assert.is_nil(build.configTab.input[var], var)
		end
		-- Clearing the stale Blind effect still works without the parent checkbox
		local reset = assert(found.overrideBuffBlinded)
		assert.is_nil(reset.requires)
		reset.selected = true
		assert.is_true(auto.Apply(build.configTab, { reset }))
		assert.is_nil(build.configTab.input.overrideBuffBlinded)
	end)

	it("never writes Low Life as a manual checkbox when reservation already causes it", function()
		gems("Pride 20/0  1\nArrogance 20/0  1\n", 1)
		mods("+30% Chance to Block Spell Damage while on Low Life")
		local config = build.configTab
		assert.is_true(condition("player", "LowLife")())
		assert.is_nil(scan().conditionLowLife)
		local draft = auto.BuildSetup(build, config.configSets[config.activeConfigSetId], false)
		assert.is_nil(draft.input.conditionLowLife)
		assert.is_nil(config.input.conditionLowLife)
	end)

	it("does not use a manual checkbox as evidence for itself", function()
		build.configTab.input.buffOnslaught = true
		build.configTab.input.conditionEnemyShocked = true
		recalc()
		local found = scan()
		assert.is_nil(found.buffOnslaught)
		assert.is_nil(found.conditionEnemyShocked)
		assert.is_true(build.configTab.input.buffOnslaught)
	end)

	it("explains a stance choice once and names the stance skill", function()
		gems("Blood and Sand 20/0  1\n", 1)
		local config = build.configTab
		local set = config.configSets[config.activeConfigSetId]
		set.input.bloodSandStance = "SAND"
		recalc()
		local _, _, report = scan()
		auto.RecordSettingChecks(config, set, report)
		local status, _, message = auto.GetSettingCheck(config, "bloodSandStance", false, true)
		assert.are.equal("review", status)
		assert.is_truthy(message:find("Blood and Sand alternates", 1, true))
		local _, count = message:gsub("Choose the stance", "")
		assert.is_true(count <= 1)
		set.input.bloodSandStance = nil
		require("Modules.ConfigAutoUI").Select(config, "boss")
		assert.are.equal("BLOOD", config.input.bloodSandStance)
		loadBuildFromXML(build:SaveDB("code"), "Generated Blood Stance")
		assert.are.equal("BLOOD", build.configTab.input.bloodSandStance)
	end)

	it("marks a natively invalid setting failed and names the missing requirement", function()
		local config = build.configTab
		config.configSets[config.activeConfigSetId].input.overrideCruelty = 20
		local status, _, message = auto.GetSettingCheck(config, "overrideCruelty", true, true)
		assert.are.equal("failed", status)
		assert.is_truthy(message:find("Cruelty", 1, true))
		assert.is_truthy(auto.GetInvalidSettingReason(config, option("overrideFrenzyCharges")):find("Frenzy", 1, true))
		gems("Fireball 20/0  1\nCruelty 20/0  1\n", 2)
		assert.is_nil(auto.GetInvalidSettingReason(config, option("overrideCruelty")):find("Cruelty", 1, true))
	end)

	it("keeps scan-only ailment estimates out of the build's own outputs", function()
		gems("Freezing Pulse 20/0  1\n")
		local scanOnly = { "FreezeCanApply", "FreezeHitThresholdRatio", "ChillHitEffectEstimate", "ChillEstimateUsesCrit" }
		for _, mode in ipairs({ "mainOutput", "calcsOutput" }) do
			assert.is_true(build.calcsTab[mode].FreezeChance > 0)
			for _, stat in ipairs(scanOnly) do assert.is_nil(build.calcsTab[mode][stat], mode .. "." .. stat) end
			for stat in pairs(build.calcsTab[mode]) do assert.is_nil(stat:find("IndependentSourceEffect", 1, true), stat) end
		end
		local calcs, scanned = build.calcsTab.calcs
		local perform = calcs.perform
		calcs.perform = function(env, ...)
			local result = perform(env, ...)
			if env.ailmentEstimates and not scanned then scanned = env.player.output end
			return result
		end
		finally(function() calcs.perform = perform end)
		auto.Detect(build)
		for _, stat in ipairs(scanOnly) do assert.is_number(scanned[stat], stat) end
		build.configTab.input.enemyIsBoss = "None"
		build.configTab.input.enemyLevel = 1
		build.configTab:BuildModList()
		local entries = auto.Detect(build, true, 4, nil, { askAllAssumptions = true })
		local review = { }
		for _, entry in ipairs(entries) do review[entry.var] = entry.review end
		assert.is_true(review.conditionEnemyChilled)
		assert.is_true(review.conditionEnemyChilledEffect)
		local base = build.configTab.configSets[build.configTab.activeConfigSetId]
		local draft = auto.BuildSetup(build, base, true)
		assert.is_number(draft.input.conditionEnemyChilledEffect)
		draft.input.conditionEnemyChilled = false
		draft.autoOverrides = { conditionEnemyChilled = false }
		local updated = auto.BuildSetup(build, base, true, nil, draft)
		assert.is_nil(updated.input.conditionEnemyChilledEffect)
	end)

	it("gives up a stepped scan that is suspended outside its own steps, with the real cache back in place", function()
		local cache = GlobalCache.cachedData.CALCULATOR
		local calcs = build.calcsTab.calcs
		local perform = calcs.perform
		finally(function() calcs.perform = perform end)
		calcs.perform = function(...)
			calcs.perform = perform
			coroutine.yield()
			return perform(...)
		end
		local done, ok, message = auto.ResumeDetect(auto.StartDetect(build, true), 1000)
		assert.is_true(done)
		assert.is_false(ok)
		assert.is_string(message)
		assert.are.equal(cache, GlobalCache.cachedData.CALCULATOR)
		-- The next scan is isolated again
		local keys = { }
		for key in pairs(cache) do keys[key] = true end
		auto.Detect(build)
		assert.are.equal(cache, GlobalCache.cachedData.CALCULATOR)
		for key in pairs(cache) do assert.is_true(keys[key], "scan leaked into the cache: " .. tostring(key)) end
	end)

	describe("generated setups", function()
		local preferences = require("Modules.ConfigAutoModel").Preferences
		local ui = require("Modules.ConfigAutoUI")
		local saved, clock
		local killMods = "33% chance to gain a Frenzy Charge on Kill\nYou gain Onslaught for 2 seconds on Kill\n18% increased Damage if you've Killed Recently"
		-- One frame to rebuild, one in which an active setup notices the rebuild, then enough quiet time for it to catch up
		local function draw()
			build.buildFlag = true
			runCallback("OnFrame")
			runCallback("OnFrame")
			clock = clock + ui.refreshDelay
			runCallback("OnFrame")
		end
		local function ring(text)
			local item = new("Item"):Item("Rarity: RARE\nSetup Test\nGold Ring\nImplicits: 0\n" .. text)
			build.itemsTab:AddItem(item, true)
			build.itemsTab.slots["Ring 1"]:SetSelItemId(item.id)
			draw()
		end
		local function detailRows()
			local rows = { }
			for _, row in ipairs(main.popups[1].controls.list.list) do rows[row.var] = row end
			return rows
		end
		local function setup(index)
			local config = build.configTab
			config.controls.setupActivity:SetSel(index)
			config.controls.autoConfigure:Click()
			draw()
			return config
		end
		before_each(function()
			saved = { autoSave = main.disableDevAutoSave, preferences = main.autoConfigureSettings, shown = main.showAutoConfigureUI,
				getTime = _G.GetTime, buildSetup = auto.BuildSetup, saveXML = common.xml.SaveXMLFile }
			clock = 0
			_G.GetTime = function() return clock end
			main.autoConfigureSettings = preferences.Normalize()
			main.disableDevAutoSave = true
			-- The user's settings file is never written
			common.xml.SaveXMLFile = function() return true end
			while main.popups[1] do main:ClosePopup() end
			newBuild()
			gems("Fireball 20/0  1\nArcane Surge 1/0  1\n")
			draw()
		end)
		after_each(function()
			while main.popups[1] do main:ClosePopup() end
			build.abortSave = true
			main.disableDevAutoSave, main.autoConfigureSettings, main.showAutoConfigureUI = saved.autoSave, saved.preferences, saved.shown
			_G.GetTime, auto.BuildSetup, common.xml.SaveXMLFile = saved.getTime, saved.buildSetup, saved.saveXML
		end)

		it("asks about Fortify Support on a secondary attack without assuming uptime", function()
			equip("10% increased Physical Damage", "Rusted Sword")
			gems("Leap Slam 20/0  1\nFortify 20/0  1\n", 1)
			local config = build.configTab
			config.input.buffFortification = true
			recalc()
			local entry = assert(scan().buffFortification, "missing Fortify question")
			assert.is_true(entry.review)
			assert.is_false(entry.selected)
			assert.is_truthy(entry.reason:find("Leap Slam", 1, true))
			local manual = config.input
			setup(1)
			assert.is_true(manual.buffFortification)
			assert.is_falsy(config.input.buffFortification)
			config.controls.setupDetails:Click()
			local rows = detailRows()
			local reason = rows.buffFortification.reason
			assert.is_truthy(reason:find("Leap Slam", 1, true))
			assert.is_falsy(reason:find("What gives you this effect?", 1, true))
			main:ClosePopup()
			applyVars({ "buffFortification" })
			assert.is_true(config.input.buffFortification)
		end)

		it("ignores an incompatible or disabled Fortify and an already derived buff", function()
			gems("Fireball 20/0  1\nFortify 20/0  1\n")
			assert.is_nil(scan().buffFortification)
			equip("10% increased Physical Damage", "Rusted Sword")
			gems("Cleave 20/0  1\nFortify 20/0  1\n")
			local group = build.skillsTab.socketGroupList[build.mainSocketGroup]
			group.gemList[2].enabled = false
			recalc()
			assert.is_nil(scan().buffFortification)
			group.gemList[2].enabled = true
			recalc()
			assert.is_truthy(scan().buffFortification)
			mods("You have your maximum Fortification")
			assert.is_nil(scan().buffFortification)
		end)

		it("distinguishes an enabled manual checkbox from the generated value in Details", function()
			local config = build.configTab
			config.input.buffFortification = true
			recalc()
			local _, _, report = scan()
			for _, row in ipairs(report) do
				if row.var == "buffFortification" then
					assert.is_falsy(row.reason:find("left unchanged", 1, true))
				end
			end
			setup(1)
			config.controls.setupDetails:Click()
			local rows = detailRows()
			local reason = rows.buffFortification.reason
			assert.is_truthy(reason:find("enabled in the manual set", 1, true))
			assert.is_truthy(reason:find("disabled in the generated set", 1, true))
		end)

		it("describes the actual saved checkbox when a fresh setup would turn it off", function()
			local config = build.configTab
			config.input.buffFortification = true
			recalc()
			setup(1)
			config.input.buffFortification = true
			config.autoSetupCache[ui.Active(config)].baseline.input.buffFortification = true
			loadBuildFromXML(build:SaveDB("code"), "Older Fortify setup")
			draw()
			build.configTab.controls.setupDetails:Click()
			local rows = detailRows()
			assert.are.equal("Outdated", rows.buffFortification.status)
			assert.is_falsy(rows.buffFortification.reason:find("disabled in the generated set", 1, true))
		end)

		it("asks once before regenerating saved setups with different local preferences", function()
			ring(killMods)
			local config = setup(1)
			setup(2)
			local xml = build:SaveDB("code")
			main.autoConfigureSettings.regularKillRate = 0
			loadBuildFromXML(xml, "Different mapping preferences")
			config = build.configTab
			draw()
			assert.is_nil(main.popups[1])
			assert.is_true(config.input.conditionKilledRecently)
			ring(killMods .. "\n+10 to maximum Life")
			assert.is_true(config.input.conditionKilledRecently)
			main.popups[1].controls.useMine:Click()
			draw()
			assert.is_falsy(config.input.conditionKilledRecently)
			config.controls.setupActivity:SetSel(1)
			draw()
			assert.is_nil(main.popups[1])
			assert.are.equal("boss", ui.Active(config).autoActivity)
		end)

		it("can keep the saved preferences across edits without changing local options", function()
			ring(killMods)
			local config = setup(2)
			local xml = build:SaveDB("code")
			main.autoConfigureSettings.regularKillRate = 0
			loadBuildFromXML(xml, "Keep mapping preferences")
			config = build.configTab
			draw()
			config.controls.autoConfigure:Click()
			main.popups[1].controls.keepSaved:Click()
			draw()
			ring(killMods .. "\n+12 to maximum Life")
			assert.is_nil(main.popups[1])
			assert.is_true(config.input.conditionKilledRecently)
			assert.are.equal(0, main.autoConfigureSettings.regularKillRate)
			ring("+15 to maximum Life")
			assert.is_falsy(config.input.conditionKilledRecently)
		end)

		it("uses the chosen preferences for the advanced scan of a saved setup", function()
			setup(2)
			local xml = build:SaveDB("code")
			main.autoConfigureSettings.regularKillRate = 0
			loadBuildFromXML(xml, "Advanced mapping preferences")
			draw()
			build.configTab.controls.setupDetails:Click()
			main.popups[1].controls.advanced:Click()
			main.popups[1].controls.keepSaved:Click()
			main.popups[1].controls.sensitivity:Click()
			local controls = main.popups[1].controls
			assert.are.equal("1", controls.regularKillRate.buf)
			controls.regularKillRate:SetText("2")
			controls.save:Click()
			assert.are.equal(0, main.autoConfigureSettings.regularKillRate)
		end)

		it("does not ask about display preferences or legacy setups", function()
			setup(2)
			local xml = build:SaveDB("code")
			main.autoConfigureSettings.showDetails = true
			loadBuildFromXML(xml, "Display only")
			draw()
			ring(killMods)
			assert.is_nil(main.popups[1])
			assert.is_true(build.configTab.input.conditionKilledRecently)
			local legacy, removed = xml:gsub("<AutoConfigure [^>]+/>", "")
			assert.are.equal(1, removed)
			main.autoConfigureSettings.regularKillRate = 0
			loadBuildFromXML(legacy, "Legacy setup")
			draw()
			ring(killMods)
			assert.is_nil(main.popups[1])
			assert.is_falsy(build.configTab.input.conditionKilledRecently)
		end)

		it("refreshes mapping conditions when switching weapons with the same main skill", function()
			local wand = new("Item"):Item("Rarity: RARE\nSetup Test\nDriftwood Wand\nImplicits: 0\n" .. killMods)
			build.itemsTab:AddItem(wand, true)
			build.itemsTab.slots["Weapon 1"]:SetSelItemId(wand.id)
			draw()
			local config = setup(2)
			assert.is_true(config.input.conditionKilledRecently)
			build.itemsTab.controls.weaponSwap2:Click()
			draw()
			assert.is_nil(config.input.conditionKilledRecently)
			config:Undo()
			draw()
			assert.is_true(config.input.conditionKilledRecently)
			assert.is_nil(ui.CaptureOverrides(config, ui.Active(config)).conditionKilledRecently)
			config:Redo()
			draw()
			assert.is_nil(config.input.conditionKilledRecently)
			build.itemsTab.controls.weaponSwap1:Click()
			draw()
			assert.is_true(config.input.conditionKilledRecently)
		end)

		it("inherits changed custom groups across reload and preserves a local edit until reset", function()
			local config = setup(2)
			local generated = ui.Active(config)
			local baseId = generated.autoBaseId
			config:SetActiveConfigSet(baseId)
			config.configSets[baseId].customModsList[1].text = "+100 to maximum Life"
			loadBuildFromXML(build:SaveDB("code"), "Inactive inherited groups")
			config = build.configTab
			assert.is_true(ui.Select(config, "maps"))
			generated = ui.Active(config)
			assert.are.equal("+100 to maximum Life", generated.customModsList[1].text)

			generated.customModsList[1].text = "+25 to maximum Life"
			config:SetActiveConfigSet(baseId)
			config.configSets[baseId].customModsList[1].text = "+200 to maximum Life"
			loadBuildFromXML(build:SaveDB("code"), "Inactive edited groups")
			config = build.configTab
			assert.is_true(ui.Select(config, "maps"))
			assert.are.equal("+25 to maximum Life", ui.Active(config).customModsList[1].text)
			assert.is_true(ui.Select(config, "maps", true))
			assert.are.equal("+200 to maximum Life", ui.Active(config).customModsList[1].text)
		end)

		it("keeps the standard configuration form visible beneath the setup row", function()
			local config = setup(1)
			for _, name in ipairs({ "setSelect", "setManage", "search", "toggleConfigs", "sectionAnchor" }) do
				assert.is_true(config.controls[name]:IsShown(), name)
			end
			assert.is_true(config.varControls.enemyLevel:IsShown())
			assert.is_true(config.customSection:IsShown())
		end)

		it("keeps PoB's control sizes and narrows a dropdown only while its marker is shown", function()
			local config = build.configTab
			local penalty, marker = config.varControls.resistancePenalty, config.autoDetectMarkers.resistancePenalty
			assert.are.same({ 234, 118 }, { penalty.x, penalty.width })
			assert.are.same({ 234, 90 }, { config.varControls.enemyLevel.x, config.varControls.enemyLevel.width })
			assert.are.equal(234, config.varControls.conditionHitRecently.x)
			local getStatus, drawWidth = marker.GetStatus, _G.DrawStringWidth
			finally(function() marker.GetStatus, _G.DrawStringWidth = getStatus, drawWidth end)
			_G.DrawStringWidth = function(height, font, text) return #text * 8 end
			-- Without a marker the dropdown is as wide, and as silent, as it is without the feature
			ui.FitMarkers(config)
			assert.are.equal(118, penalty.width)
			assert.is_nil(penalty:GetProperty("tooltipText"))
			-- Beside a marker it is narrower, and a selection it cuts off is named in full on hover
			marker.GetStatus = function() return "review" end
			ui.FitMarkers(config)
			assert.are.equal(108, penalty.width)
			assert.are.equal("^7Act 10 (-60%)", penalty:GetProperty("tooltipText"))
			penalty:SelByValue(0, "val")
			assert.is_nil(penalty:GetProperty("tooltipText"))
			marker.GetStatus = getStatus
			ui.FitMarkers(config)
			assert.are.equal(118, penalty.width)
		end)

		it("lists a generated set once, through save, reload and deletion", function()
			local config = setup(1)
			local boss = config.activeConfigSetId
			assert.are.same({ 1, boss }, config.configSetOrderList)
			-- A second activity adds its own set once; going back to the first adds nothing
			config.controls.setupActivity:SetSel(2)
			draw()
			local maps = config.activeConfigSetId
			config.controls.setupActivity:SetSel(1)
			draw()
			assert.are.equal(boss, config.activeConfigSetId)
			assert.are.same({ 1, boss, maps }, config.configSetOrderList)
			local xml = build:SaveDB("code")
			local _, savedSets = xml:gsub("<ConfigSet[ >]", "")
			assert.are.equal(3, savedSets)
			-- A file from the preview that listed a generated set twice loads with it listed once
			local duplicated, copies = xml:gsub('<ConfigSet[^>]-autoActivity="boss".-</ConfigSet>', "%0%0", 1)
			assert.are.equal(1, copies)
			loadBuildFromXML(duplicated, "Generated set order")
			config = build.configTab
			assert.are.same({ 1, boss, maps }, config.configSetOrderList)
			-- Deleting the active generated set leaves no entry behind for the tab to draw
			new("ConfigSetService"):ConfigSetService(config):DeleteConfigSet(boss, 2)
			draw()
			assert.are.same({ 1, maps }, config.configSetOrderList)
			assert.are.equal(1, config.activeConfigSetId)
			config:Draw({ x = 0, y = 0, width = 1200, height = 800 }, { })
			config:Undo()
			draw()
			assert.is_table(config.configSets[config.activeConfigSetId])
		end)

		it("takes no space and does no work when turned off in Options", function()
			local viewPort = { x = 0, y = 0, width = 1200, height = 800 }
			local config = setup(1)
			local generated = config.configSets[config.activeConfigSetId]
			config:Draw(viewPort, { })
			assert.are.equal(48, config.controls.sectionAnchor.y)
			local scans, startDetect = 0, auto.StartDetect
			auto.BuildSetup = function(...) scans = scans + 1 return saved.buildSetup(...) end
			auto.StartDetect = function(...) scans = scans + 1 return startDetect(...) end
			finally(function() auto.StartDetect = startDetect end)

			main.showAutoConfigureUI = false
			build.viewMode = "CONFIG"
			-- A change the setup would otherwise follow
			gems("Freezing Pulse 20/0  1\n")
			draw()
			config:Draw(viewPort, { })
			-- The form starts where it does without the feature
			assert.are.equal(20, config.controls.sectionAnchor.y)
			for _, name in ipairs({ "setupActivity", "autoConfigure", "setupDetails", "setupSummary", "setupAssumption" }) do
				assert.is_false(config.controls[name]:IsShown(), name)
			end
			for var, marker in pairs(config.autoDetectMarkers) do assert.is_false(marker:IsShown(), var) end
			assert.are.equal(0, scans)
			assert.is_nil(config.autoSetupPending)
			-- The generated set is still an ordinary config set and is saved as one
			assert.are.equal(generated, config.configSets[config.activeConfigSetId])
			assert.is_truthy(build:SaveDB("code"):find('autoActivity="boss"', 1, true))

			-- Turned back on, the setup catches up with the change
			main.showAutoConfigureUI = true
			build.viewMode = "TREE"
			draw()
			assert.are.equal(1, scans)
			assert.is_true(config.controls.setupActivity:IsShown())
		end)

		it("checks markers in the background only for a generated setup shown in Configuration", function()
			local config = build.configTab
			local starts, startDetect = 0, auto.StartDetect
			auto.StartDetect = function(...) starts = starts + 1 return startDetect(...) end
			finally(function() auto.StartDetect = startDetect end)
			build.viewMode = "CONFIG"
			-- A manual set is never scanned without being asked, however long the tab is shown
			config.input.conditionHitRecently = true
			recalc()
			for _ = 1, 3 do draw() end
			assert.are.equal(0, starts)
			assert.is_nil(config.autoCheckScan)
			-- A setup made in this session recorded its checks when it was generated
			setup(1)
			for _ = 1, 3 do draw() end
			assert.are.equal(0, starts)
			-- Loaded from a file it has no record: one scan, and only while Configuration is shown
			loadBuildFromXML(build:SaveDB("code"), "Loaded setup markers")
			config = build.configTab
			assert.is_truthy(ui.Active(config))
			build.viewMode = "TREE"
			for _ = 1, 3 do draw() end
			assert.are.equal(0, starts)
			build.viewMode = "CONFIG"
			for _ = 1, 3 do draw() end
			assert.are.equal(1, starts)
			assert.is_true(auto.SettingChecksState(config, ui.Active(config)))
		end)

		it("saves an entered zero only where zero is a value of its own", function()
			local function savedInput(xml, var)
				return xml:find('<Input[^>]-name="' .. var .. '"') ~= nil
			end
			local config = build.configTab
			-- Zero Cruelty is applied; zero Ensnare stacks is the same as leaving the field empty
			config.input.overrideCruelty = 0
			config.input.multiplierEnsnaredStackCount = 0
			recalc()
			local xml = build:SaveDB("code")
			assert.is_true(savedInput(xml, "overrideCruelty"))
			assert.is_false(savedInput(xml, "multiplierEnsnaredStackCount"))
			-- A generated set keeps every value it was made with, so a reload compares equal to a fresh setup
			config = setup(1)
			config.input.multiplierEnsnaredStackCount = 0
			config:AddUndoState()
			xml = build:SaveDB("code")
			local generated = xml:match('<ConfigSet[^>]-autoActivity="boss".-</ConfigSet>')
			assert.is_true(savedInput(generated, "multiplierEnsnaredStackCount"))
			loadBuildFromXML(xml, "Generated zero")
			assert.are.equal(0, build.configTab.input.multiplierEnsnaredStackCount)
		end)

		it("applies from the setup button and Undo/Redo switches back to the untouched manual set", function()
			local config = build.configTab
			local manual = config.activeConfigSetId
			local original = copyTable(config.configSets[manual].input)
			local surgeBefore = condition("player", "ArcaneSurge")()
			setup(1)
			local generated = config.activeConfigSetId
			assert.are_not.equal(manual, generated)
			assert.is_true(config.input.buffArcaneSurge)
			assert.is_true(condition("player", "ArcaneSurge")())
			assert.are.same(original, config.configSets[manual].input)
			config:Undo()
			draw()
			assert.are.equal(manual, config.activeConfigSetId)
			assert.are.equal(surgeBefore, condition("player", "ArcaneSurge")())
			config:Redo()
			draw()
			assert.are.equal(generated, config.activeConfigSetId)
			assert.is_true(config.input.buffArcaneSurge)
		end)

		it("switches to the activity's own setup, and clearing maps fights regular monsters", function()
			local manual = build.configTab.configSets[build.configTab.activeConfigSetId]
			local original = copyTable(manual.placeholder)
			assert.are.equal(50, original.enemyFireResist)
			local draft = auto.BuildSetup(build, manual, true, main.autoConfigureSettings)
			assert.is_nil(draft.placeholder.enemyFireResist)
			assert.are.same(original, manual.placeholder)

			local config = setup(2)
			local maps = config.configSets[config.activeConfigSetId]
			assert.are.equal("None", maps.input.enemyIsBoss)
			assert.are.same(draft.placeholder, maps.placeholder)
			-- Native default-on checkboxes keep their default without evidence
			for _, option in ipairs(require("Modules.ConfigOptions")) do
				if option.type == "check" and option.defaultState == true then assert.are_not.equal(false, maps.input[option.var], option.var) end
			end
			local mapsResist = build.calcsTab.mainEnv.enemy.modDB:Sum("BASE", nil, "FireResist")
			manual.input.enemyIsBoss = "None"
			config.controls.setupActivity:SetSel(1)
			draw()
			assert.are.equal("Pinnacle", config.input.enemyIsBoss)
			assert.are.equal("None", manual.input.enemyIsBoss)
			manual.input.enemyIsBoss = "Uber"
			assert.are.equal("Uber", auto.BuildSetup(build, manual, false).input.enemyIsBoss)
			assert.are_not.equal(maps, config.configSets[config.activeConfigSetId])
			assert.is_true(build.calcsTab.mainEnv.enemy.modDB:Sum("BASE", nil, "FireResist") > mapsResist)
			-- Choosing an activity alone never leaves the manual set.
			config:SetActiveConfigSet(maps.autoBaseId)
			config.controls.setupActivity:SetSel(2)
			assert.are.equal(manual.id, config.activeConfigSetId)
			config.controls.autoConfigure:Click()
			draw()
			assert.are.equal(maps, config.configSets[config.activeConfigSetId])
			config.controls.setupManual:Click()
			assert.are.equal(manual.id, config.activeConfigSetId)
		end)

		it("loads a generated set as saved without regenerating it or marking the build modified", function()
			-- Augyre's unset rotation must not start on its first entry (Elemental Overload)
			ring(killMods .. "\nEvery 16 seconds you gain Elemental Overload for 8 seconds")
			local config = setup(2)
			local expected = { }
			for _, var in ipairs({ "conditionKilledRecently", "buffArcaneSurge", "conditionHaveAugyre" }) do
				expected[var] = config.input[var]
			end
			assert.is_true(expected.conditionKilledRecently)
			assert.is_nil(expected.conditionHaveAugyre)
			-- A stale false from an older generator is repaired; a recorded manual uncheck stays
			local generated = config.configSets[config.activeConfigSetId]
			generated.input.FlickerStrikeBypassCD = false
			config.autoSetupCache[generated].baseline.input.FlickerStrikeBypassCD = false
			generated.input.raiseSpectreEnableBuffs = false
			local keystones = build.calcsTab.mainEnv.modDB:List(nil, "Keystone")
			local dps = build.calcsTab.mainOutput.TotalDPS
			local xml = build:SaveDB("code")
			local scans = 0
			auto.BuildSetup = function(...) scans = scans + 1 return saved.buildSetup(...) end
			loadBuildFromXML(xml, "Loaded setup")
			config = build.configTab
			local undo = #config.undo
			draw()
			for var, value in pairs(expected) do assert.are.equal(value, config.input[var], var) end
			assert.is_true(config.input.FlickerStrikeBypassCD)
			assert.is_false(config.input.raiseSpectreEnableBuffs)
			assert.are.same(keystones, build.calcsTab.mainEnv.modDB:List(nil, "Keystone"))
			assert.are.equal(dps, build.calcsTab.mainOutput.TotalDPS)
			assert.are.equal(undo, #config.undo)
			assert.is_falsy(config.modFlag)
			assert.are.equal(0, scans)
		end)

		it("checks a loaded setup against a fresh scan in Details without writing it", function()
			ring(killMods)
			local config = setup(2)
			local generated = config.configSets[config.activeConfigSetId]
			-- A value an older generator did not set, so not a manual override
			generated.input.conditionKilledRecently = nil
			config.autoSetupCache[generated].baseline.input.conditionKilledRecently = nil
			loadBuildFromXML(build:SaveDB("code"), "Outdated setup")
			config = build.configTab
			draw()
			local summary = config.controls.setupSummary
			assert.is_truthy(summary:GetProperty("label"):find("Saved setup", 1, true))
			config.controls.setupDetails:Click()
			local popup = main.popups[1]
			local rows = { }
			for _, row in ipairs(popup.controls.list.list) do rows[row.var] = row end
			assert.are.equal("Outdated", rows.conditionKilledRecently.status)
			-- Hovers name the build source, not only the generic question
			assert.is_truthy(rows.buffArcaneSurge.reason:find("Fireball", 1, true))
			assert.is_truthy(popup.controls.intro:GetProperty("label"):find("fresh scan", 1, true))
			assert.is_nil(config.input.conditionKilledRecently)
			main:ClosePopup()
			assert.is_truthy(summary:GetProperty("label"):find("out of date", 1, true))
			local id = config.activeConfigSetId
			assert.are.equal("Update setup", config.controls.autoConfigure:GetProperty("label"))
			config.controls.autoConfigure:Click()
			assert.are.equal(id, config.activeConfigSetId)
			assert.is_true(config.input.conditionKilledRecently)
			assert.is_falsy(config.autoSetupCache[config.configSets[id]].outdated)
		end)

		it("keeps manual edits to a generated set as overrides across regeneration and reload", function()
			ring(killMods)
			local config = setup(2)
			assert.is_true(config.input.conditionKilledRecently)
			local edited = 2
			config.input.useFrenzyCharges, config.input.overrideFrenzyCharges = true, edited
			config.input.conditionKilledRecently = nil
			config.input.raiseSpectreEnableBuffs = false
			config:AddUndoState()
			-- A failed reset must not turn a later ordinary update into a reset.
			auto.BuildSetup = function() error("scan failed") end
			assert.is_nil(ui.Select(config, "maps", true))
			auto.BuildSetup = saved.buildSetup
			ring(killMods .. "\n+10 to maximum Life")
			assert.are.equal(edited, config.input.overrideFrenzyCharges)
			assert.is_nil(config.input.conditionKilledRecently)
			assert.is_false(config.input.raiseSpectreEnableBuffs)
			loadBuildFromXML(build:SaveDB("code"), "Override round trip")
			config = build.configTab
			draw()
			config.controls.setupDetails:Click()
			assert.is_false(config.autoSetupCache[config.configSets[config.activeConfigSetId]].outdated)
			main:ClosePopup()
			config.controls.autoConfigure:Click()
			assert.are.equal(edited, config.input.overrideFrenzyCharges)
			assert.is_nil(config.input.conditionKilledRecently)
			assert.is_false(config.input.raiseSpectreEnableBuffs)
			config.controls.setupDetails:Click()
			main.popups[1].controls.retry:Click()
			assert.is_truthy(main.popups[1].controls.confirm)
			main:ClosePopup()
			main:ClosePopup()
			assert.are.equal(edited, config.input.overrideFrenzyCharges)

			config.input.raiseSpectreEnableBuffs = true
			config:AddUndoState()
			build:SaveDB("code")
			config:Undo()
			assert.is_false(config.input.raiseSpectreEnableBuffs)
			ring(killMods .. "\n+20 to maximum Life")
			assert.are.equal(edited, config.input.overrideFrenzyCharges)
			assert.is_nil(config.input.conditionKilledRecently)
			assert.is_false(config.input.raiseSpectreEnableBuffs)
		end)

		it("remembers across a reload which sources an inactive setup was made from", function()
			local config = setup(1)
			config.controls.setupActivity:SetSel(2)
			draw()
			config.controls.setupActivity:SetSel(1)
			draw()
			local scans = 0
			auto.BuildSetup = function(...) scans = scans + 1 return saved.buildSetup(...) end
			-- Both setups were made from the saved build: the inactive one is selected as saved
			loadBuildFromXML(build:SaveDB("code"), "Current inactive setup")
			config = build.configTab
			draw()
			config.controls.setupActivity:SetSel(2)
			draw()
			assert.are.equal("maps", ui.Active(config).autoActivity)
			assert.are.equal(0, scans)
			-- The build then changes while the boss setup is active, so only that one follows it
			config.controls.setupActivity:SetSel(1)
			draw()
			gems("Freezing Pulse 20/0  1\n")
			draw()
			assert.are.equal(1, scans)
			loadBuildFromXML(build:SaveDB("code"), "Stale inactive setup")
			config = build.configTab
			draw()
			-- The mapping setup was made for the old main skill and catches up when selected
			config.controls.setupActivity:SetSel(2)
			draw()
			assert.are.equal("maps", ui.Active(config).autoActivity)
			assert.are.equal(2, scans)
		end)

		it("persists imported quest evidence only when the build includes a generated set", function()
			rules.Quests.Capture(build, { bandit_choice = "Alira" }, "Imported Character")
			assert.is_nil(build:SaveDB("code"):find("AutoConfigureQuests", 1, true))

			local config = setup(1)
			local generated = config.configSets[config.activeConfigSetId]
			config:SetActiveConfigSet(generated.autoBaseId)
			local xml = build:SaveDB("code")
			assert.is_truthy(xml:find("AutoConfigureQuests", 1, true))
			loadBuildFromXML(xml, "Imported quest evidence")
			assert.are.equal("Alira", build.autoConfigureQuestEvidence.bandit)
		end)

		it("saves and loads a manual config set, including explicit zeros, unchanged", function()
			local config = build.configTab
			config.input.overrideCruelty = 0
			config.input.enemyIsBoss = "Pinnacle"
			config.input.conditionHitRecently = true
			recalc()
			local inputs, dps = copyTable(config.input), build.calcsTab.mainOutput.TotalDPS
			local xml = build:SaveDB("code")
			assert.is_nil(xml:find('name="multiplierMapModEffect"', 1, true))
			loadBuildFromXML(xml, "Manual round trip")
			draw()
			assert.are.same(inputs, build.configTab.input)
			assert.are.equal(dps, build.calcsTab.mainOutput.TotalDPS)
		end)
	end)
end)
