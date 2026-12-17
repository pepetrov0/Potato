# Potato

A World of Warcraft 3.3.5a addon that holds your FPS by tweaking graphics settings around your own baseline.

## How it works

- It lowers when 70% of the tolerance window is below the minimum. It raises when the learned cost of the next notch leaves FPS 5 above the minimum (minimum + 20 until learned), or FPS is at the cap. Binary search, at most 3 notches.
- In combat, sacrificed first to last: particles, ground clutter, shadows, environment detail, view distance.
- Out of combat: ground clutter, environment detail, particles, shadows, view distance.
- A big miss (below 2/3 of the minimum, or above 1.5x) is acted on within seconds.
- Out of combat, FPS stuck at the background cap (`maxFPSBk`) prompts "playing or in the background?"; no answer means background.
- Potato learns what each setting is worth (by combat state, group size, zone or instance, and subzone; the most specific with 5 measurements wins) from the FPS before and after a change, and re-orders the sacrifices after 5 measurements of a setting. View distance always stays last.
- View distance is only raised if you accept a popup, as raising it shows a loading screen. "No" holds until the zone changes; an ignored popup returns after 5 minutes. It is never offered in combat or for 60 seconds after.
- At login your baseline is restored.

## Commands

| Command | What it does |
|---|---|
| `/potato` | Show status |
| `/potato snap` | Save the current settings as the baseline |
| `/potato forget` | Drop what was learned |
| `/potato on` / `off` | Start or stop tweaking (`off` restores the baseline) |
| `/potato min <20-200>` | Minimum FPS, default 60 |
| `/potato cap <fps>` | Your FPS limit, default 100 |
| `/potato tolerance <1-120>` | Seconds judged before lowering, default 30; raising waits twice as long |

## Test

    lua5.1 test.lua
