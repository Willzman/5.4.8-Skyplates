# SkyPlates

Flat, modern-style nameplates for the World of Warcraft 5.4.8 (18414) client, in the spirit of the nameplate add-ons of later expansions. Written from scratch for 5.4.8: it contains no code or artwork from Plater or any other add-on, and uses only textures and fonts that ship with the game.

## What it does

- Flat health bars with a border, the name above and health text on the bar: percent, current, current / max, current and percent, or none.
- Class colours for enemy players, and for friendly players in your group.
- Threat colours in combat (in a group or with a pet): as a tank, mobs on you are blue and mobs you are losing are yellow; otherwise mobs on you are orange and mobs you are about to pull are yellow.
- A cast bar with spell icon, name and time left under every plate; grey when the cast cannot be interrupted.
- Your debuffs above the plate, with time left and stacks.
- Quest icons: a sword (kill) or bag (loot) with your progress next to mobs you still need for a quest.
- Target highlight: white border and glow, slightly larger, other plates faded.
- **Smooth stacking**: plates that would overlap slide apart instead of jumping, and your target's plate never moves. A stack that would climb off the top of the screen starts new columns beside itself instead.

## Install

Copy the `SkyPlates` folder into `Interface\AddOns` in the game folder and restart the game.

Options are under Interface > AddOns > SkyPlates, or type `/skyplates`. `/skyplates reset` restores the defaults.

## Limits of the 5.4.8 client

These come from the client, not from choices made here.

- **Clicking a stacked plate.** An add-on cannot move the game's own nameplate or, in combat, its clickable area; it can only draw over it. So the "Stacking" button in the options has three settings. *Smooth*: the add-on spreads the plates and they slide; a plate that was pushed up is still clicked where the game put it, lower down. *Game's own*: the game spreads its plates and the add-on follows them, so every plate is clicked where you see it, but they move the way the game moves them. *Off*: plates overlap.
- **Quest icons go by name.** A plate carries only a name, so the icons come from `SkyPlates/QuestData.lua`, a list built from the realm's database of which creatures count for each quest objective. Two different creatures with the same name both get the icon. Quests under a collapsed heading in the quest log are not counted. Rebuild the list after database changes with `python3 tools/gen_questdata.py world_dev > SkyPlates/QuestData.lua` on the server.
- **Debuffs need a look first.** The game only tells add-ons which plate belongs to which unit for your target and your mouseover. A mob's debuffs appear once you have targeted or moused over it, and are then kept up to date from the combat log. Players are matched by name, so theirs appear straight away.
- **Threat is read from the game's own glow**, so it has the three steps the glow has, not threat percentages.
- **Client settings it changes:** nameplate motion is set to Overlapping, or to Stacking when the Stacking option is "Game's own", class colours in nameplates are turned on, and cast bars are turned on for all plates.

## If something looks wrong

The add-on assumes how the game builds its nameplates. With some plates on screen, type `/skyplates dump` then `/reload`: the layout it found is saved in `WTF\Account\<account>\SavedVariables\SkyPlates.lua` under `dump`.

## Tests

`lua5.1 tests/run.lua` from the repository root runs the add-on against a small imitation of the client's UI API and checks stacking, targeting, cast bars, debuffs and the options.

## Licence

GPL v3, see `LICENSE`.
