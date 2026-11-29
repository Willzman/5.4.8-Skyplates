# SkyPlates

Flat, modern-style nameplates for the World of Warcraft 5.4.8 (18414) client, in the spirit of the nameplate add-ons of later expansions. Written from scratch for 5.4.8: it contains no code or artwork from Plater or any other add-on, and uses only textures and fonts that ship with the game.

## What it does

- Flat health bars with a border, the name above and health text on the bar: percent, current, current / max, current and percent, or none.
- Class colours for enemy players, and for friendly players in your group.
- Threat colours in combat (in a group or with a pet): as a tank, mobs on you are blue and mobs you are losing are yellow; otherwise mobs on you are orange and mobs you are about to pull are yellow.
- A cast bar with spell icon, name and time left under every plate; grey when the cast cannot be interrupted.
- Your debuffs above the plate, with time left and stacks.
- Quest icons: a sword (kill) or bag (loot) with your progress next to mobs you still need for a quest.
- Distance: plates of mobs beyond a set distance fade out (30 yards by default), can be hidden beyond another, and are hidden when the mob is on a floor above or below you (more than 10 yards up or down by default). Your debuffs also show on every plate straight away, not only after you target the mob. Both need the game started from the realm's launcher (1.11 or newer), which makes the game tell add-ons, through `plate:GetID()`, each plate's distance (`id % 64`, yards), height difference (`floor(id / 64) % 32`) and unit (`floor(id / 2048)`, the last 20 bits of its GUID); otherwise nothing is faded and debuffs appear after targeting.
- Casters first: caster mobs keep their place at the bottom of a stack and are drawn in front of other plates.
- Bosses: the level and a skull before the name of a dungeon or raid boss (`87+` for a dungeon boss, `??` for a raid boss), also with the level option off.
- Nameplate range: a slider for how far away a mob still gets a nameplate, 10 to 60 yards (the game's own is 41). Needs the realm's launcher (1.12 or newer): the add-on hands the number to the game with `WorldFrame:SetID(yards)`, which only a game started by that launcher reads. It takes effect once a nameplate is on screen.
- Target highlight: white border and glow, slightly larger, other plates faded.
- **Smooth stacking**: plates that would overlap glide apart into a neat stack instead of jumping, and stay clickable where you see them (see the limits below for what that needs).

## Install

Copy the `SkyPlates` folder into `Interface\AddOns` in the game folder and restart the game.

Options are under Interface > AddOns > SkyPlates, or type `/skyplates`. `/skyplates reset` restores the defaults.

## Limits of the 5.4.8 client

These come from the client, not from choices made here.

- **Clicking a stacked plate.** An add-on cannot move the game's own nameplate, only draw over it, and the stock client also stops add-ons from moving a plate's clickable area in combat. The realm's launcher (1.10 or newer) starts the game with that one restriction on nameplates removed. The "Stacking" button has three settings, and until you click it the add-on picks the best one the client allows. *Smooth, add-on*: the add-on spreads the plates into a neat stack, your target's plate never moves and big pulls form columns; with the launcher every plate is clicked where you see it, without it a pushed-up plate is clicked lower down, where the game has it. *Smooth, game stacking*: the game spreads its own plates, so they are always clicked where you see them, and the add-on softens how they move; plates the game stacks off the top of the screen are drawn along the top edge. *Off*: plates overlap.
- **Bosses go by name.** The game shows a skull instead of a level for raid and world bosses, and the add-on sees that; a dungeon boss looks like any elite. `SkyPlates/Bosses.lua` lists the creatures whose death completes a dungeon or raid encounter in the realm's database (`instance_encounters`), and an enemy with one of those names gets the skull. Rebuild with `python3 tools/gen_bosses.py world_dev > SkyPlates/Bosses.lua` on the server.
- **Casters go by name too.** `SkyPlates/Casters.lua` lists the creatures the realm's database marks as casters (`unit_class` 8). A caster the database has as a warrior is not on it. Rebuild with `python3 tools/gen_casters.py world_dev > SkyPlates/Casters.lua` on the server. With game stacking, casters are only drawn in front; the game decides the order of its own stack.
- **Quest icons go by name.** A plate carries only a name, so the icons come from `SkyPlates/QuestData.lua`, a list built from the realm's database of which creatures count for each quest objective. Two different creatures with the same name both get the icon. Quests under a collapsed heading in the quest log are not counted. Rebuild the list after database changes with `python3 tools/gen_questdata.py world_dev > SkyPlates/QuestData.lua` on the server.
- **Debuffs need a look first.** The game only tells add-ons which plate belongs to which unit for your target and your mouseover. A mob's debuffs appear once you have targeted or moused over it, and are then kept up to date from the combat log. Players are matched by name, so theirs appear straight away.
- **Threat is read from the game's own glow**, so it has the three steps the glow has, not threat percentages.
- **Client settings it changes:** nameplate motion is set to Stacking for "Smooth, game stacking" and to Overlapping otherwise, class colours in nameplates are turned on, and cast bars are turned on for all plates.

## If something looks wrong

The add-on assumes how the game builds its nameplates. With some plates on screen, type `/skyplates dump` then `/reload`: the layout it found is saved in `WTF\Account\<account>\SavedVariables\SkyPlates.lua` under `dump`.

## Tests

`lua5.1 tests/run.lua` from the repository root runs the add-on against a small imitation of the client's UI API and checks stacking, targeting, cast bars, debuffs and the options.

## Licence

GPL v3, see `LICENSE`.
