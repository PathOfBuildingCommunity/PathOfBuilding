# Node Power and the Power Report

[Request flow](#following-a-request) · [Cache lifetimes](#reuse-and-invalidation) · [UI checks](#checking-behaviour) · [Benchmark](#running-a-headless-comparison) · [Not worth it](#tried-without-enough-gain)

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
| One calculation | [Slot-wide gem modifiers](../src/Modules/CalcSetup.lua) | Check each gem against the list. Socket conditions, modifiers granted during socket processing and query observation can require separate lookups. |
| One builder run | The parsed base modifiers, and the prepared items and skills | The build, spec and kind of override must match. Keep mutable actor tables separate. |
| Same metric and build | Completed node, mastery, path and cluster scores | A larger depth adds candidates. Shrinking clears out-of-range scores and rebuilds the maxima. **All** removes the distance limit. |
| Same output revision | Eligible results for Full DPS and for the other metrics. One calculation supplies every metric it has finished, except when the candidate was skipped | Two caches, each limited to 10,000 single and path keys combined. Check the baseline and validation mode. `BuildOutput` invalidates both and cancels the builder. A view change alone leaves the [build revision](../src/Modules/Build.lua) intact. |

* `nodePowerCacheKey` distinguishes allocation direction and ascendancy. Radius effects, tattoos, overrides and structured modifiers can make otherwise similar nodes depend on their identity. A path key includes its direction and sorted node identities. A mastery on a path needs both the node ID and effect ID.
* Check existing mastery selections before scoring an effect. On a miss, copy the [tree's parsed modifiers](../src/Classes/PassiveTree.lua) before setting `Tree:<node ID>`. Nested modifiers also carry a source. Sharing these records across candidates would change the next calculation.
* [CalcRelevance](../src/Modules/CalcRelevance.lua) observes an empty override on demand. At every modifier lookup it also evaluates the matching modifiers of each candidate, with the same store and configuration. A single addition that never changes a lookup, and whose node ID is never looked up, uses the observed result. Nodes in a jewel radius and nodes granting skills are always calculated. Removals, paths and uncertain cases go through the calculator. An observation can recur when a suspended run is replaced.
* [CalcSetup](../src/Modules/CalcSetup.lua) builds the candidate environment. [CalcPerform](../src/Modules/CalcPerform.lua) can finish selected player metrics after the pools, defence or effective hit pool calculation. A new metric needs `requiresEHP` in [Data](../src/Modules/Data.lua) when it uses the effective hit pool. List it in `playerStatCheckpoints` in [CalcsTab](../src/Classes/CalcsTab.lua) only when an earlier step finishes it. Late adjustments, leech and minion output can require further [defence](../src/Modules/CalcDefence.lua) or [offence](../src/Modules/CalcOffence.lua) work.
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

These captures use a [Lightning Arrow Deadeye](https://pobb.in/IFlo9Qr7TpmU) on tree 3.30, depth **3**, sorted by **Full DPS**. The first list is ready to use. The dashes indicate pending path values.

![Full DPS with the Calc. Per Point heading and dashes for the paths](images/powerReportFullDPS.png)

After clicking **Calc. Per Point**, sort by **Full DPS** again. Martial Prowess shows a single-node gain of 543,266.5 and a gain of 338,823.6 per point across its two-point path, because the Bow Damage passive leading to it adds damage as well.

![Full DPS after requesting paths and restoring the original sort](images/powerReportPerPoint.png)

[Power Report cases](../spec/System/TestPowerReport_spec.lua) cover calculation and reuse. Also see [tree controls](../spec/System/TestTreeTab_spec.lua), [socket handling](../spec/System/TestGemSocketQuality_spec.lua), [report preparation](../spec/System/TestIncrementalReportSetup_spec.lua) and [triggers](../spec/System/TestTriggers_spec.lua).

## Running a headless comparison

Run [the benchmark](../tests/benchmark_power_report.lua) in a fresh process for each sample. Use the same LuaJIT, profile settings, build XML and repository `manifest.xml` for both revisions. Missing the manifest can change startup mode and process memory before any report runs. From the repository root with the [test image](../docker-compose.yml), try

```sh
docker compose run --rm -e CI=true -w /workdir/src busted-tests luajit ../tests/benchmark_power_report.lua multi All steps FullDPS counts
```

The `multi` example above gives 278 unallocated rows, 271 additional path calls when requesting Per Point and 334 rows with clusters included. Returning to the original filter requires no more candidates.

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

For a numerical comparison, select the lines starting with the same action and a tab. Compare `point` from the direct and stepped runs. The records include non-negative heatmap scores, mastery effects, maxima and visible rows. A deferred path reads `pending`. Sorting removes incidental iteration order while preserving duplicate rows. Timeless Jewels have no effect here, because the headless wrapper does not unpack their data, and some builds with one fail to run. Run timings separately from counts and score output. Compare timings only on the same platform because `os.clock` can measure CPU time.

## Tried without enough gain

* Small caches inside the setup of a candidate, for skill stats, gem keywords, socket counts, scaled flasks and scaled passives. Together they saved about 1% of a heatmap.
* Skipping paths by observing the start they share. Once nodes without a gain are skipped, this found nothing to reuse at depths 3, 5, 10 and All.
* Starting each candidate partway through the unmodified calculation. As built, it saved 14 to 18% on twelve builds, but it needs to know everything the skipped part reads, and that has to stay correct after every change to the calculations.
* Worker processes. Each one needs its own copy of the application, about 500 MB, and code to keep the builds the same.
