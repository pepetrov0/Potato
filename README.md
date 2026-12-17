# Potato

A World of Warcraft 3.3.5a addon that keeps your graphics settings per location.

## How it works

- `/potato snap` saves your baseline: clutter density and radius, particles, shadows, environment detail, view distance.
- Change a setting anywhere and the difference from the baseline is saved for that place (subzone and group size).
- Arriving at a place loads its settings, else the zone's, else the baseline.
- `/potato tune` finds settings that hold the target FPS where you stand, and saves them if you accept.
- In combat only particles are changed: nothing at 60 or above, a level at a time from 30 to 60, straight to the lowest below 30. They are restored afterwards.
- Raising view distance shows a loading screen, so it asks first, again after a minute on "No", and never in or just after combat. `tune` does not change it, only `tune viewdistance` does.

## Commands

| Command | What it does |
|---|---|
| `/potato` | Show the settings saved for this place |
| `/potato tune` | Find and recommend settings for this place |
| `/potato tune viewdistance` | Lower view distance one level at a time until the target holds; raises at most once, if you decline |
| `/potato target <20-200>` | FPS `tune` aims for, default 60 |
| `/potato snap` | Save the current settings as the baseline |
| `/potato forget` / `forget all` | Drop this place's (or every place's) settings |
| `/potato on` / `off` | Start or stop (`off` restores the baseline) |
| `/potato dump [lines]` | Print the latest FPS log entries, default 20 |

## Test

    lua5.1 test.lua
