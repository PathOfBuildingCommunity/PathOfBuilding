# Glossary

Path of Building's own terms, with the names the code uses. Definitions only; for how to change things, see AGENTS.md and the guides in `docs/`.

## Builds

- **Build**: one saved plan for a character: passive trees, items, skills, configuration, notes and party. `build` in code.
- **Spec**: one passive tree allocation inside a build (`PassiveSpec`). A build can hold several; the active one is `build.spec`. Not the same as `PassiveTree`, the tree data for a game version.
- **Socket group**: a group of gems on the Skills tab: one or more active skill gems and their support gems.
- **Main skill**: the active skill whose numbers the sidebar shows, chosen by `build.mainSocketGroup` and the group's `mainActiveSkill` (`env.player.mainSkill`).
- **Item set**, **skill set**, **config set**: named alternative versions of the items, socket groups and configuration inside one build.
- **Loadout**: a spec, item set, skill set and config set that go together, matched by equal titles or a `{link}` tag in the titles.
- **Weapon set passives**: passive points that count only while a given weapon set is in use (a node's `allocMode`).
- **Build code**: a whole build compressed into one text string for sharing.

## Calculations

- **Calc mode**: which calculation is running. `MAIN` feeds the sidebar, `CALCS` the Calcs tab, and `CALCULATOR` answers "what if" questions such as tooltip comparisons.
- **env**: the table that holds everything for one calculation: mod databases, actors, items, skills and mode flags.
- **Actor**: a participant in a calculation with its own mods, `output` and `breakdown`: the player, the enemy or a minion.
- **output**: the computed numbers of an actor.
- **breakdown**: how a number in `output` was made, as shown in the Calcs tab.
- **Pass**: one run of the damage calculation for a skill: per weapon (Main Hand, Off Hand) for attacks, or once for other skills.
- **Stat set**: one group of stats inside a single skill. One is selected at a time.
- **Full DPS**: the combined damage of every socket group with *Include in Full DPS* ticked.
- **Granted effect**: a skill's definition in `data.skills`. An **active effect** is the active gem's instance of it, with its level, quality and stat set.
- **Active skill**: an active effect together with the supports that apply to it, as calculated (`activeSkill`).

## Modifiers

- **Mod**: one stat change, with a name, a type, a value, flags, keyword flags, a source and tags.
- **Mod type**: how a mod combines: `BASE` (flat), `INC` (added percent), `MORE` (multiplied percent), `FLAG` (yes or no), `OVERRIDE`, `LIST` and `MAX`.
- **Mod tag**: a condition or scaling rule on a mod, such as `Condition`, `Multiplier`, `PerStat` or `SkillType`.
- **ModFlag**, **KeywordFlag**: bit sets that describe what a skill is (attack, spell, melee...). A mod applies only when its flags match.
- **ModStore**, **ModDB**, **ModList**: mod containers. ModStore is the shared base with the query functions; ModDB stores mods by name; ModList is a plain list.
- **ModParser**: turns mod text into mods.
- **Unsupported line**: mod text that ModParser cannot fully match (`extra` is set). It has no effect on calculations.
- **Local mod**: an item mod that changes the item itself, such as weapon damage or armour.
- **SkillStatMap**: maps game stat ids to mods.

## Data

- **Generated file**: a file written by a tool rather than by hand, such as ModCache or exported game data. Change the tool or its inputs and regenerate it.
- **ModCache**: `src/Data/ModCache.lua`, the saved results of ModParser for known mod text, regenerated with Ctrl+F5 in a development build.
- **Exporter**: Dat View under `src/Export/`, which reads the game files and writes the generated data in `src/Data/` and `src/TreeData/`.
- **Headless mode**: running Path of Building without a window, as the tests do.
