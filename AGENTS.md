# Contributing to Path of Building for Path of Exile

## Pull request authorship

**The human contributor must review the diff, write the title and description in their own words, and personally open the pull request against `dev`.**

- Never create or submit a pull request, including a draft.
- Never write, rewrite, polish, prefill, or post the title or description, even on request. Do not provide ready-to-paste wording under another label, such as a summary or handoff.
- Help the contributor understand what changed, why it was needed, how it works, and how to verify it. Share test results and explain any limitations.
- When reviewing text the contributor wrote, use the [description guidelines](CONTRIBUTING.md#writing-a-pull-request-description). Flag inaccuracies, unclear terms, missing information, and unsupported claims. Ask questions and leave the wording to the contributor.

## Before editing

Follow [CONTRIBUTING.md](CONTRIBUTING.md). Use the [codebase overview](docs/rundown.md) and the guide for your task.

- [Adding modifiers](docs/addingMods.md) and [modifier syntax](docs/modSyntax.md)
- [Adding skills](docs/addingSkills.md)
- [Adding or changing calculations](docs/addingCalculations.md)
- [Offence calculations](docs/calcOffence.md)
- [Updating unique items](docs/updatingUniques.md)

For bug fixes, check whether the problem still occurs on current `dev`. Check related pull requests for overlapping work. If you cannot reproduce the issue, explain what you tried and what information is missing.

## Keep changes focused and maintainable

- Solve one problem at a time. Split out independent fixes. When a data export can stand alone, keep it separate so others can use the data while related code is under review.
- Prefer the simplest fix that addresses the problem. Avoid unnecessary helpers, abstractions for hypothetical uses, and unrelated refactoring.
- Follow nearby Lua conventions. Study similar mechanics and reuse existing modifiers, flags, or Configuration options when they fit.
- This project uses the bundled LuaJIT. Other Lua versions are not supported. Keep supported [LuaJIT v3 backports](https://github.com/LuaJIT/LuaJIT/issues/1476) such as `+=`. Consider `const` instead of `local` for variables you never reassign.
- Prefer `and`, `or` and `not` over `&&`, `||` and `!`. Avoid ternary operators.
- Avoid new dependencies or separate mappings for information PoB already has.
- Trace invalid data to its source and fix it there. Preserve useful errors and improve unclear messages. Avoid fallbacks that hide bugs.
- Trace where calculation inputs come from and when they become available. Check who applies an effect and who benefits from it. Consider players, minions, totems, and other relevant sources.
- Do not make assumptions about undocumented or uncertain game mechanics. Look for supporting evidence in game data, official documentation, or reproducible in-game testing.
- If multiple interpretations remain plausible and would produce different results, explain the uncertainty and ask the contributor for clarification before implementing the mechanic.
- Do not assume a mechanic works the same way in Path of Exile 2 as it does in Path of Exile 1.
- Check callers before changing shared code. Preserve compatibility with saved builds and imports.
- Preserve selections across edits and reloads. Never silently substitute a duplicate.
- Document code with file links and searchable names instead of line numbers.

## Consider performance

- UI callbacks for labels and tooltips can run every frame. Keep game calculations out of the UI and avoid scanning all modifiers on every draw.
- Where practical, recalculate only when inputs change. Measure the cost of potentially expensive operations on representative builds.
- Move fixed work outside hot loops. Excessive use of closures, `unpack` or varargs in hot loops can interfere with JIT compilation.
- When adding repeated calculations or changing calculation caches, [check Power Report performance](docs/calculationPerformance.md).

## Never edit generated data directly

**Never patch generated files by hand or with a script, even for a one-line fix.**

- Check file headers and identify the generator. Some generated files lack a warning, including `src/Data/ModCache.lua`.
- For exported data, change the exporter or its inputs under `src/Export/`, then rerun it.
- After modifier parsing changes, use `Ctrl+F5` in a development build to regenerate `src/Data/ModCache.lua`. Check for unintended changes to other modifiers.
- Review and include affected output with the source change. If you cannot regenerate it, leave it untouched and explain why.

## When to add a regression test

For small, isolated fixes, verify the result and leave the suite unchanged.

Before writing a test, search `spec/System/` and read the closest cases. Extend one where possible without weakening existing checks or combining unrelated scenarios.

**Every new case must meet all three conditions**, even in an existing spec. Explain each to the contributor first.

1. A regression would have significant consequences, such as lost build data, a crash, or a calculation error that materially affects a build's damage or survivability.
2. Other features, builds, or calculations could break. Name one and explain how.
3. No existing case can reasonably cover that risk. Identify the closest tests and explain why they fall short.

Establish the expected result independently before writing a calculation test. Derive it from known game mechanics, a manual calculation or verified in-game behavior. Never use PoB's current output as the sole justification for an expected value. If you cannot establish the expected result, explain the uncertainty before writing the test.

Use the smallest example that fails for the original reason and passes after the fix. Check observable behavior. Create a spec file only if none fits.

Keep UI presentation out of regression tests. Avoid assertions about tooltip text, labels, formatting or layout. Test the underlying behavior or calculated values instead.

Prefer testing differences or ratios so unrelated game data updates don't break tests. Check exact values when the value itself matters.

## Verification

Run tests from the repository root. Substitute the relevant spec filename.

- **One spec** `docker compose run --rm busted-tests busted --lua=luajit ../spec/System/TestItemsTab_spec.lua`
- **Full suite for shared changes** `docker compose run --rm busted-tests`
- If applicable, find or generate an exportable build that both the maintainer and the PR author can verify.  If a calculation bug is not reproducible by a human running the UI, it might as well not exist.

Repeat the original steps and check a nearby unaffected case. Verify UI changes in PoB. Review the diff, preserve the contributor's work, and report what passed, failed, or remains unverified.
