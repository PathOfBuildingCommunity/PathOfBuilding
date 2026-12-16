# Adding or changing calculations

Start with a build that shows the mechanic. Change one input, predict the result and identify where a player can see it. Choose the checks below that apply to your change.

## Trace a real example

1. Find a skill, item or passive that grants the effect in current PoE1 data. Check the stat ID, units and variants on other skill parts.
2. Follow the [skill mapping](../src/Data/SkillStatMap.lua) or [modifier parser](../src/Modules/ModParser.lua). Verify that the skill types, flags and conditions allow the effect to apply. See [adding skills](addingSkills.md) and [adding modifiers](addingMods.md).
3. If the effect needs a Configuration option, use it in PoB. A test that sets the value directly can pass even when the control is hidden.
4. Follow the value through [CalcSetup.lua](../src/Modules/CalcSetup.lua) and [CalcPerform.lua](../src/Modules/CalcPerform.lua). Check who supplies the effect, who benefits and when each calculation reads it.

Custom modifiers can verify the math. If you cannot reproduce the effect with real game data, explain what remains uncertain.

## Check the order of operations

Make the modifier available before the first calculation that needs it. A multiplier added during offence may affect attack rate but arrive too late to affect Life.

Check units and limits at both ends of the mapping. Distinguish amounts from percentages, seconds from milliseconds and increased from more. Check whether a cap applies to a bonus or the final total.

For damage, establish when conversion, mitigation and caps apply. Suppose two equally likely hits deal 100 and 300 damage before Armour. If Armour applies to each hit, average the two results after mitigation. Applying Armour once to a 200 damage hit can give a different answer. See [offence calculations](calcOffence.md) for combining hand-specific results.

## Challenge an assumption

| If the effect depends on | Try |
| --- | --- |
| Equipment | Use different weapons in each hand, swap weapon sets or remove a passive that makes an item eligible. |
| A skill part | Switch parts or try a version granted by equipment. |
| Who uses the skill | Check the trigger and triggered skill separately. Try a totem, trap or minion where relevant. |
| Timing | Check whether a cooldown or minimum time applies per use or per channel stage. |
| A saved selection | Give two identical skills different levels. Reorder them, delete the selected copy, then save and reload. Check which skill supplies the damage. |

Try zero, an intermediate value and the cap where applicable. Remove the enabling condition and check that the benefit disappears. Verify that an unrelated skill stays unchanged.

## Check what the player sees

Work out a small example independently. If a skill starts with two stored uses and gains one, check that it goes from two to three. A check for at least two would pass even if the modifier did nothing.

- Compare the sidebar and Calcs using the same skill part, weapon set and mode. Check that the breakdown explains the total and the effect counts once.
- Include several skills in Full DPS. Switch the sidebar selection and check for unexpected changes to the total.
- For new Configuration options, import the build into Compare. Check the available choices, saved value and effect on the comparison report.
- Switch loadouts with the feature enabled and disabled. Refresh controls only when results belong to the active loadout.
- For item and gem comparisons, make the proposed change in the build and compare the actual gain with the prediction.

Review the final diff for missed calculation paths and workarounds left over from earlier versions. Avoid migrations for intermediate formats that never shipped. Consider an independent review for substantial changes.

If the change adds repeated work or affects caching, follow the [calculation performance guide](calculationPerformance.md).
