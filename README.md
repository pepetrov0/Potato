# Potato

A World of Warcraft 3.3.5a addon that holds your FPS by tweaking graphics settings around your own baseline.

## How it works

- Below the FPS target it lowers settings; above target + 20 it raises them (binary search).
- Sacrificed first to last: ground clutter density and radius, particles, shadows, environment detail, view distance.
- View distance is never raised in combat or for 60 seconds after, as raising it shows a loading screen.
- At login your baseline is restored.

## Commands

| Command | What it does |
|---|---|
| `/potato` | Show status |
| `/potato snap` | Save the current settings as the baseline |
| `/potato on` / `off` | Start or stop tweaking (`off` restores the baseline) |
| `/potato fps <20-200>` | FPS target, default 60 |
| `/potato tolerance <1-120>` | Seconds of low FPS before lowering, default 5; raising waits twice as long |

With an FPS cap, keep the target more than 20 below it, or settings are never raised.

## Test

    lua5.1 test.lua
