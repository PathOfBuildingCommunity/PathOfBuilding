# Generating and updating Unique items

## How item generation works

In Path of Exile (1 and 2) unique items are generated server-side with a set of `modID`s.  Each `modID` is tied to one or more `Stat`s with one or more values that determine the final output of the modifier line.  In a patch, GGG has the ability to change these modifiers in various ways, but once an item is rolled, it will _always_ have that modifier unless currency is used on it that adds/removes/replaces modifiers on an item.

Here are the ways GGG can turn the knobs on uniques to change their mods:

1. Change the values of the stats on a `modID`.  This is the most common tweak in a patch, and will often be accompanied by "You can change these values with a Divine Orb[, but why would you?]".
2. Add/Remove a `modID` when generating the unique.  New uniques dropped will have these changes, but old uniques will stay the same and cannot be modified with a Divine Orb to get the new modifier.
3. Change a `modID` to grant new stats.  This will affect existing uniques and will look odd in the data because a `modID` of `UniqueIncreasedMana8` might now refer to the `increased_life` stat instead.
4. Occasionally a mod can be "removed" from an item by setting its stat to 0, culling it from the item.  This would usually be accompanied by adding the new mod, so divining the item will remove the old stat but not add the new one.

## How Path of Building generates uniques

Every unique is stored with the set of `modID`s in `src/Export/Uniques`, grouped by item base.  These are used in the Export script `uModsToText.lua`.  That script will go into the game data, find the `modID` referenced, and send it through our StatDescriber to be output in `src/Data/Uniques`.  How that description actually gets generated is a larger topic for a different document, but the important part here is that it uses the StatValue columns in the game data.

### Item keywords

There are several special syntax keywords PoB uses to describe how these modifiers change and are grouped together.  These all work the same way where at the top of an item below its base type you'll have `[Keyword]: [Dropdown label]` and on each modifier line will be `{[keyword]:x[,y,z]}`, where x is the index of the dropdown item.  e.g. This line would correspond with the first and second Keyword listed if x was 1 and y was 2.  Multiple keywords can be used at once on a modifier line.

- `version`: This is used for a patch version when a unique changes in some way.  Modifier lines disappear if a matching Version isn't selected in the dropdown
- `variant`: Many uniques can generate with different modifiers.  These can be switched around with the Variant dropdown.
- `group`: Some of these variants are mutually exclusive with one another.  Set the group to be the same number if this is the case.

### Legacy modifiers

A modifier line can have numbers in brackets appended to the end to change the value of one or more stats for legacy purposes.  One pair of brackets is used per stat, so if multiple stats in a modifier can roll independently, there will be that many pairs of brackets.  This will most often be for ranges of added damage, where the lower range will be one stat value and the upper range will be the other.  A bracket pair is always a range, so if the stat has just a single value the range will have an equal minimum and maximum.

Some stats are considered in milliseconds or "permyriad".  Often the stat will hint at what scaling it uses in the ID, but it's much easier to just run the export after tweaking the numbers to make sure they line up.  This just means when putting the numbers in brackets you'll have to use "10000" instead of "10".  These are most often found in timing or leech related mods.

### On patch day

The mods in `src/Export/Uniques` are pretty accurate, but since the exact modIDs for a unique aren't stored in the game data, we have to guess or get the mods from a third party.  When the game updates, the easiest way to spot incorrect modIDs is to run the uModsToText script and go through the git diff to ensure only the unique mods from the patch notes are the ones that change.  If others unexpectedly change that's a sign it has the wrong mod.  Mods for uniques are always one-of-a-kind, even if they both give +30 strength, for example.  If a mod updates from 30 to 40 unexpectedly, you'd go find a 30 value in `src/Data/ModItemExclusive.lua` that isn't being used by any other unique, and replace it.

### Examples

Legacy versions of a unique will be shown like this (only showing relevant lines for these examples):

Unique mods added:
```
Version: Pre 0.5.0
Version: Current
{version:2}UniqueIncreasedMaximumSpiritPercent1
{version:2}UniquePresenceRadius6
```

Mod exists in old versions, replaced in new:
```
Version: Pre 0.4.0
Version: Pre 0.5.0
Version: Current
{version:1,2}UniqueFlaskFullInstantRecovery1
{version:3}UniqueFlaskWardGainedAsGuard1
```

Modifier values changed:
```
Version: Pre 0.4.0
Version: Pre 0.5.0
{version:1}UniqueFlaskOverhealToGuard1[10,10]
{version:2}UniqueFlaskOverhealToGuard1
```
