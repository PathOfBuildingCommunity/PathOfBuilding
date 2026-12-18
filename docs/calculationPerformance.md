# Calculation performance

A small delay in one build update can become a long wait for a Power Report. Use this guide when a change adds work to repeated calculations or affects how PoB reuses results. Check the cost on builds that never use the feature too.

## Find the repeated work

Suppose eight skills in Full DPS share the same trigger source. Calculating the source separately for each skill adds eight calculations per candidate. Across 1,000 candidates, that means 8,000 extra calculations.

| Where to look | What runs |
| --- | --- |
| [`calcs.buildOutput`](../src/Modules/Calcs.lua) | A build update produces separate results for the main display and Calcs. |
| [`calcs.perform`](../src/Modules/CalcPerform.lua) | The core calculation runs for builds, skills and comparisons. |
| [`calcs.calcFullDPS`](../src/Modules/Calcs.lua) | Each proposed change can require evaluating several skills. |
| [`calcs.getMiscCalculator`](../src/Modules/Calcs.lua) | The returned function evaluates passives, [support gems](../src/Classes/GemSelectControl.lua) and [items](../src/Classes/ItemsTab.lua). |
| [`PowerBuilder`](../src/Classes/CalcsTab.lua) | For a selected stat, the heat map scores individual nodes and eligible paths even when the report is closed. [TreeTab.lua](../src/Classes/TreeTab.lua) builds the report rows in `BuildPowerReportList`. |

Count calls or use the [inbuilt profiler](../CONTRIBUTING.md#using-the-inbuilt-profiler). Remove temporary instrumentation before timing the operation. Measure the benefit before adopting a more complex solution.

## Skip unnecessary work

- Check eligibility first.
- Look for an existing result before adding a pass or cache.
- Keep a closed dropdown's selection current. Defer expensive searches for alternatives until needed. Check keyboard and mouse navigation.

## Keep comparisons independent

The eight skills can share a source result when its inputs are identical. A passive can change the source's damage even if the selected skill stays the same.

Keep temporary modifiers local to each evaluation. Identify what invalidates cached results, including changes to skill parts, supports, equipment, configuration, passives or calculation modes. Check load, import and undo if they replace those inputs.

1. Calculate the original build and record the result.
2. Use the same calculator to try a passive that changes the result. Compare the prediction with a fresh calculation after allocating the passive.
3. Evaluate the original build again with the same calculator. The result should match step 1.

The [Kitava tests](../spec/System/TestTriggers_spec.lua) check that `EffectiveSourceRate` and each skill's DPS return to their original values after trying changes to cast speed and skill cost.

## Benchmark the affected operations

Compare the change with `dev` using the same saved build, runtime, tree version, loadout and settings. Include an unaffected build. For optional features, also test the affected build with the feature disabled.

Warm up both revisions, alternate their order and collect several samples. Confirm that each run recalculates. Measure first use separately if initialization changed.

| Operation | What to measure |
| --- | --- |
| Build update | Change the same input and time the rebuild. Check the sidebar and Calcs. |
| Node Power | Enable **Show Node Power** with the report closed. Time the heat map using the same stat and depth. |
| Power Report | With the report open, trigger a fresh calculation. Time from the start of the heat map until **Per Point** finishes updating. Try **Hit DPS** and **Full DPS** where relevant. Depth **All** includes distant nodes. |
| Gem sorting or item comparisons | Time the same candidates. Compare their count, values and order. |
| Configuration | Change an unrelated field with the feature disabled and enabled. Check responsiveness with the control closed and in use. |

For Full DPS, confirm that several skills contribute. Without a Full DPS result, [the report uses player and minion Combined DPS](../src/Modules/Data.lua).

Compare rows by node, including Anoints where applicable. Check scores and rankings. For a single node, verify its effect alone. For **Per Point**, divide the full path's stat change by its point count.

## Report results

Give the contributor a concise Markdown table with one row per build and operation. Show median times and ranges for both revisions and the percentage change. Note any output differences, limitations and remaining slowdowns. If the difference falls within normal variation, say the result is inconclusive.

Say whether you timed a single node, a complete report or a UI interaction. Investigate repeatable slowdowns and explain which builds they affect.
