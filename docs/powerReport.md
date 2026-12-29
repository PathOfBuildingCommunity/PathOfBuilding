# Node Power and the Power Report

[Request flow](#following-a-request) · [Cache lifetimes](#reuse-and-invalidation) · [UI checks](#checking-behaviour) · [Benchmark](#running-a-headless-comparison) · [Measurements](#reference-measurements)

## Following a request

[TreeTab](../src/Classes/TreeTab.lua) selects a metric and a maximum distance. [PassiveTreeView](../src/Classes/PassiveTreeView.lua) draws the heatmap and handles the **P** shortcut. The visible controls determine how much work [CalcsTab](../src/Classes/CalcsTab.lua) schedules in `BuildPower`. Its coroutine runs `PowerBuilder` and returns control between candidates. A candidate is a hypothetical change to the passive tree.

| View | Work required |
| --- | --- |
| Node Power | Score unallocated nodes and available mastery effects. Track the maxima used to colour the tree, including the case where no positive score exists yet. |
| Show Unallocated | Build rows for positive changes. A one-point path uses the single score. A longer path requires evaluating the whole allocation together. |
| Show Unallocated & Clusters | Add the cluster templates. Keep scores on the requesting build because builds can share a tree. Cluster templates have no path score. |
| Show Allocated | Evaluate removals and any dependent nodes. The heatmap still needs the unallocated scores. |
| Full DPS | Defer paths until the user clicks **Calc. Per Point**. Other single-stat reports include paths immediately. |

[PowerReportListControl](../src/Classes/PowerReportListControl.lua) sorts the visible rows. **Per Point** divides the change for the complete path by its point count. Once requested, that column stays visible even when sorting by another column. Keep its values current across filters and depth changes. Selecting another metric resets the request. Hiding masteries saves work on report rows and paths while the heatmap still uses mastery scores.

A filter change replaces the unfinished request. Closing the list partway through leaves only outstanding heatmap work. A new request replaces the suspended builder and a build change discards it, so an obsolete calculation is never resumed. The builder targets 8 ms during tree input and for 200 ms afterwards, 12 ms for nearby Full DPS previews without paths (depth 3 or less) and 100 ms otherwise. It checks between candidates, so a single calculation can overrun the budget. The temporary garbage collector setting for Full DPS at **All** applies only during a resume.

## Reuse and invalidation

| Lifetime | Reusable data | Conditions |
| --- | --- | --- |
| One calculation | [Slot-wide gem modifiers](../src/Modules/CalcActiveSkill.lua) | Check each gem against the list. Socket conditions, modifiers granted during socket processing and query observation can require separate lookups. |
| One builder run | Private calculator preparation | The build, spec and kind of override must match. Keep mutable actor tables separate. Check socket, skill, flask, jewel and scaled passive inputs before reusing data. |
| Same metric and build | Completed node, mastery, path and cluster scores | A larger depth adds candidates. Shrinking clears out-of-range scores and rebuilds the maxima. **All** removes the distance limit. |
| Same output revision | Eligible results for Full DPS and for the other metrics. One calculation supplies every metric it has finished, except when the candidate was skipped | Two caches, each limited to 10,000 single and path keys combined. Check the baseline and validation mode. `BuildOutput` invalidates both and cancels the builder. A view change alone leaves the [build revision](../src/Modules/Build.lua) intact. |

* `nodePowerCacheKey` distinguishes allocation direction and ascendancy. Radius effects, tattoos, overrides and structured modifiers can make otherwise similar nodes depend on their identity. A path key includes its direction and sorted node identities. A mastery on a path needs both the node ID and effect ID.
* Check existing mastery selections before scoring an effect. On a miss, copy the [tree's parsed modifiers](../src/Classes/PassiveTree.lua) before setting `Tree:<node ID>`. Nested modifiers also carry a source. Sharing these records across candidates would change the next calculation.
* [CalcRelevance](../src/Modules/CalcRelevance.lua) observes an empty override on demand. At every modifier lookup it also evaluates the matching modifiers of each candidate, with the same store and configuration. A single addition that never changes a lookup, and whose node ID is never looked up, uses the observed result. Nodes in a jewel radius and nodes granting skills are always calculated. Removals, paths and uncertain cases go through the calculator. An observation can recur when a suspended run is replaced.
* [CalcSetup](../src/Modules/CalcSetup.lua) builds the candidate environment. [CalcPerform](../src/Modules/CalcPerform.lua) can finish selected player metrics after the pools, defence or effective hit pool calculation. Review `playerStatCheckpoints` before adding another metric. Late adjustments, leech and minion output can require further [defence](../src/Modules/CalcDefence.lua) or [offence](../src/Modules/CalcOffence.lua) work.
* [Calcs](../src/Modules/Calcs.lua) rechecks which skills contribute after each override. The report only reads the Full DPS total, so the selected skill gets no separate calculation. Triggers and mirages calculate their source when they need it. The base modifiers stay in parent stores, as in the ordinary route, because "more" modifiers round per store. Private totals omit display rows while retaining skill damage, ailments and other contributions. A build without a selected Full DPS group uses the Combined DPS fallback.
* `initReportEnv` in Calcs keeps the prepared items and skills for the next candidate, but only when CalcRelevance saw no lookup in `calcs.initEnv` that the candidate changes. Before each candidate it puts back every table a calculation writes to: the environment, both actors, the items, weapons and flasks, the minion skill list, and each skill with the tables directly on it. If a calculation starts writing deeper than that, add it to `saveCalculationState`. The first use compares the modifiers with a fresh setup and turns the reuse off when they differ. Paths and removals always get a fresh setup.
* Check costs and source attacks against the current override in [CalcTriggers](../src/Modules/CalcTriggers.lua) and [CalcMirages](../src/Modules/CalcMirages.lua). A later skill may already have replaced the contents of a saved environment. The trigger sources of one override take turns on one prepared environment, so read `Output` from the cached entry instead of `Env`. Only mirages keep the environment of their source. Allocation counts must follow the candidate across every skill. Every next Full DPS skill also reuses the merged passives, which the radius jewels have already changed.

## Checking behaviour

Start with **Tree → Show Node Power → Full DPS**, depth **3**. Compare the same build and settings in a fresh process for each route.

1. Let the heatmap finish, open **Show Power Report** and click **Calc. Per Point**. Compare the rows and path scores with starting the calculation with the list open and paths requested. Check the order in the UI separately.
2. Sort by power, expand to **5**, then **All**, then shrink to **3**. Check **Per Point** after each change. Visit both other filters, return to **Show Unallocated** and toggle masteries. The first visit to a category can take time.
3. Open during the heatmap, close during path calculation and reopen. Try **P** while the tree has focus. Repeat after changing a mastery, a gem or a radius jewel. Check the heatmap maxima and the new rows against a fresh calculation.
4. For a disputed path, hold the character level fixed, allocate the actual path and mastery, recalculate and undo. Compare the total change divided by the point count. A single-node score isolates that node from its travel nodes.

### Reading the Per Point column

These captures use [Penance Brand](https://pob.codes/b/wBF3_TBaphk), depth **3**, sorted by **Full DPS**. The first list is ready to use. The dashes indicate pending path values.

![Full DPS with the Calc. Per Point heading and dashes for the paths](images/powerReportFullDPS.png)

After clicking **Calc. Per Point**, sort by **Full DPS** again. Static Blows shows a single-node gain of 2,755,040.6 and a gain of 1,492,313.7 per point across its three-point path.

![Full DPS after requesting paths and restoring the original sort](images/powerReportPerPoint.png)

The nine visible rows after that click also match the same crop from `440bbac6f`. The complete list has 109 rows here and 111 on that revision. Two Curse Effect nodes (`34225` and `46111`) had inherited the score of a similar node outside a jewel radius. Evaluating each directly yields zero, so neither qualifies for Show Unallocated.

[Power Report cases](../spec/System/TestPowerReport_spec.lua) cover calculation and reuse. Also see [tree controls](../spec/System/TestTreeTab_spec.lua), [socket handling](../spec/System/TestGemSocketQuality_spec.lua), [report preparation](../spec/System/TestIncrementalReportSetup_spec.lua) and [triggers](../spec/System/TestTriggers_spec.lua).

## Running a headless comparison

Run [the benchmark](../tests/benchmark_power_report.lua) in a fresh process for each sample. Use the same LuaJIT, profile settings, build XML and repository `manifest.xml` for both revisions. Missing the manifest can change startup mode and process memory before any report runs. From the repository root with the [test image](../docker-compose.yml), try

```sh
docker compose run --rm -e CI=true -w /workdir/src busted-tests luajit ../tests/benchmark_power_report.lua multi All steps FullDPS counts
```

On `c1e8efdbc`, the `multi` example above gives 278 unallocated rows, 271 additional path calls when requesting Per Point and 334 rows with clusters included. Returning to the original filter requires no more candidates.

With LuaJIT and the test dependencies installed, run from `src`. To test an older checkout, pass the absolute path to the same benchmark script while keeping that checkout's `src` as the working directory.

```sh
CI=true luajit ../tests/benchmark_power_report.lua /path/to/build.xml 3 steps FullDPS counts
CI=true luajit ../tests/benchmark_power_report.lua /path/to/build.xml 3 open FullDPS time
CI=true luajit ../tests/benchmark_power_report.lua trigger All point FullDPS scores
```

| Argument | Values |
| --- | --- |
| Input | An exported XML file, `multi` (Fireball and Arc), `minion` (Summon Raging Spirit with Minion Damage) or `trigger` (Frenzy with Manaforged Arrows and a separate Rain of Arrows group). |
| Depth | A positive integer or `All`. |
| Route | `open` starts with the default list visible. `point` requests paths at the start. `steps` runs the heatmap, opens the list with the button, requests paths, visits allocated nodes and clusters, returns, hides masteries, then restores them and selects the same stat again. |
| Metric | A Node Power stat key such as `FullDPS`, `TotalDPS` (Hit DPS), `Life` or `TotalEHP`. |
| Output | `counts` separates empty baselines from candidate calls. Paths are the subset with multiple nodes. `time` uses `os.clock` in milliseconds and enables coroutine yielding on a running clock. `scores` prints sorted tab-separated records with ten significant digits. |

For a numerical comparison, select the lines starting with the same action and a tab. Compare `point` from the direct and stepped runs. The records include non-negative heatmap scores, mastery effects, maxima and visible rows. A deferred path reads `pending`. Sorting removes incidental iteration order while preserving duplicate rows. Run timings separately from counts and score output. Compare timings only on the same platform because `os.clock` can measure CPU time.

## Reference measurements

The two inputs are [Penance Brand](https://pob.codes/b/wBF3_TBaphk) (Combined DPS fallback) and [Storm Burst](https://pob.codes/b/s2D259FP8GY) (selected Full DPS group). For the exact XML, decode the [Penance Brand export](https://api.pob.codes/wBF3_TBaphk/raw) or [Storm Burst export](https://api.pob.codes/s2D259FP8GY/raw) with URL-safe Base64 and decompress with zlib.

These measurements used the bundled Windows LuaJIT, four pairs per scenario and alternating revision order. Each process loaded the build before the timer started. The original timing runs used QueryPerformanceCounter for elapsed time and the coroutine clock, resuming immediately without rendering or waiting between frames. They exclude normal build refreshes, startup and input latency.

### Direct requests

Median seconds for Full DPS with **Show Unallocated**. The first two comparisons start from [upstream dev](https://github.com/PathOfBuildingCommunity/PathOfBuilding/commit/440bbac6f362c08eaa53d3488f64f2a9e95ee645). The rest start from [the earlier combined revision](https://github.com/zubSero/PathOfBuilding/commit/d7b7c64578a84ebf49c68e8312e81a42dd008836), which already separates the heatmap from the list. Each comparison measured [the same calculation code](https://github.com/zubSero/PathOfBuilding/commit/c1e8efdbc8e476f2140edbdc45331fcacc003982) in a separate set of processes.

| Starting revision | Input | Depth and route | Start (s) | Final (s) |
| --- | --- | --- | ---: | ---: |
| `440bbac6f` | Penance Brand | 3, open | 5.265 | 0.854 |
| `440bbac6f` | Storm Burst | 3, open | 5.852 | 0.534 |
| `d7b7c6457` | Penance Brand | 3, open | 2.067 | 0.865 |
| `d7b7c6457` | Storm Burst | 3, open | 1.253 | 0.572 |
| `d7b7c6457` | Penance Brand | All, point | 10.825 | 7.994 |
| `d7b7c6457` | Storm Burst | All, point | 7.293 | 5.160 |
| `d7b7c6457` | multi | All, point | 4.835 | 3.599 |
| `d7b7c6457` | minion | All, point | 7.288 | 5.997 |
| `d7b7c6457` | trigger | All, point | 14.953 | 11.734 |

### What happens when changing filters?

On `440bbac6f`, the heatmap already evaluates candidates for hidden categories and paths (1,080 calls for Penance Brand and 1,015 for Storm Burst).

Each row is the **additional** work for that step in a single Full DPS session at depth 3. Arrows compare `d7b7c6457` with `c1e8efdbc`. Candidate counts exclude baseline observations. Times are medians from separate uninstrumented runs.

| Action | Penance calls | Penance ms | Storm calls | Storm ms |
| --- | ---: | ---: | ---: | ---: |
| Heatmap | 246 → 246 | 889 → 836 | 203 → 203 | 543 → 522 |
| Open after heatmap | 321 → 0 | 1,071 → 5 | 324 → 0 | 735 → 4 |
| Request Per Point | 174 → 85 | 577 → 261 | 174 → 85 | 405 → 187 |
| Show Allocated | 0 → 150 | <1 → 479 | 0 → 160 | <1 → 328 |
| Show Unallocated & Clusters | 0 → 253 | <1 → 774 | 0 → 246 | <1 → 535 |
| Return to Show Unallocated | 0 → 0 | <1 → 2 | 0 → 0 | <1 → 2 |

The first visits to allocated nodes and clusters now pay for work that was previously done at opening. Through both filters the median paired time reduction was about 7% on each build. The heatmap alone had mixed results. Peak process memory also varied. For Storm Burst at **All** with paths, the median peak including startup rose from 481 to 485 MiB.

For other metrics, the following times include **both** the heatmap and opening the default list at depth 3. The list already includes path values.

| Metric | Penance ms | Storm ms |
| --- | ---: | ---: |
| Hit DPS | 2,700 → 1,106 | 1,518 → 631 |
| Life | 696 → 235 | 402 → 136 |
| Effective Hit Pool | 2,499 → 726 | 1,536 → 502 |

### Interpreting the results

These checks isolated individual costs. They overlap with the report timings above.

* Each synthetic tree offered 1,817 mastery choices from 348 distinct effects. The earlier builder called `ProcessStats` for every choice, even with cached scores. Reusing the parsed effects removes those calls. On `multi`, constructing all choices from private copies took 3.8 ms and about 2,008 KiB. The old construction including cache keys took 15.0 ms and 4,449 KiB. A cache hit now avoids the copy too.
* In an isolated comparison at depth 3, skipping non-improving endpoints reduced Full DPS addition paths from 331 to 85 on Penance Brand and 284 to 85 on Storm Burst. This check already existed in `d7b7c6457`. After it, observing path prefixes yielded no reuse at depths 3, 5, 10 or All. Removing those observations kept the same visible results. Exact paths remain eligible for reuse.
* On Storm Burst, the prepared candidates produced 202 skill display rows for the heatmap and another 326 when opening the list on `d7b7c6457`. They produce zero on `c1e8efdbc`. The 203 heatmap candidates still evaluate damage. Empty observations are separate.
* In 48-path Hit DPS runs on [an intermediate revision](https://github.com/zubSero/PathOfBuilding/commit/a00c98611006b344c843e47d0a5b557d506aaa38), disabling one optimisation at a time exposed repeated work. Reuse cut Storm Burst slot queries from 3,168 to 336 and socket counts from 480 to 10. Penance Brand skill stat builds fell from 4,848 to 2,376 and flask formatting calls from 432 to 9. Fewer calls did not consistently reduce elapsed time for every individual cache.

### Numerical checks and limits

* Compared with `d7b7c6457`, 178 of 185 snapshots matched. Seven trigger snapshots contained the corrections described below. A second check compared the report with the ordinary calculator across five builds. All 60 snapshots matched, including a run clearing the skill cache before each candidate (22,417 calls). The two routes share engine code.
* A separate comparison with archived Full DPS rows covered 45 minion, 334 multi-skill and 484 trigger rows, including their path values. All 863 rows were present and 860 matched at ten significant digits.
* The three corrected trigger rows use effect `15826` on nodes `28284`, `4492` and `8370`. The isolated gain changed from 0.04512375 to 0.18989578125. Actual path allocations gave the new Per Point values of 0.01543028783, 0.03469139391 and 0.375858329 respectively. Check the trigger cost and the allocated mastery count when reproducing these differences.
* All 76 checks after changes to masteries, paths, gems or radius jewels matched a fresh calculation. Twelve interruptions after a completed heatmap required no more candidates while the list was closed. A separate set of 744 ordinary build refreshes preserved the sampled MAIN, CALCS and comparison outputs.
* The measurements cover one Windows machine and five builds. They do not predict frame rate, guarantee a faster heatmap or establish that arbitrary actor state, source-dependent skill results or mutable modifiers can be shared.

[Linux tests and ModCache](https://github.com/PathOfBuildingCommunity/PathOfBuilding/actions/runs/50830208692) and [spellcheck](https://github.com/PathOfBuildingCommunity/PathOfBuilding/actions/runs/50830208782) cover the measured code at `c1e8efdbc`.

## Implementation history

* AdamZ-8113 contributed the original calculation improvements, correctness fixes, relevance checks, Full DPS and score reuse in [#10313](https://github.com/PathOfBuildingCommunity/PathOfBuilding/pull/10313), [#10373](https://github.com/PathOfBuildingCommunity/PathOfBuilding/pull/10373), [#10381](https://github.com/PathOfBuildingCommunity/PathOfBuilding/pull/10381), [#10383](https://github.com/PathOfBuildingCommunity/PathOfBuilding/pull/10383), [#10631](https://github.com/PathOfBuildingCommunity/PathOfBuilding/pull/10631) and [#10656](https://github.com/PathOfBuildingCommunity/PathOfBuilding/pull/10656).
* vaisest contributed [compact attribute requirement sources](https://github.com/zubSero/PathOfBuilding/commit/1dcce656193273328cb0623915262754a1070e05). AdamZ-8113 corrected the Omniscience warning.
* Helyos96 identified and implemented the [positive endpoint check](https://github.com/PathOfBuildingCommunity/PathOfBuilding/pull/10689). [The integrated commit](https://github.com/zubSero/PathOfBuilding/commit/fbbfc5e8be942f6d0db4b538e50f25286ba1c784) covers immediate and deferred paths.
* zubSero integrated these contributions in [#10673](https://github.com/PathOfBuildingCommunity/PathOfBuilding/pull/10673) and extended calculator preparation, gem and socket reuse, score invalidation, on-demand report work and source isolation.
