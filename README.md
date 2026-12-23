# 🥔 Potato

> Graphics settings per location for World of Warcraft: Wrath of the Lich King (3.3.5a)

[Features](#features) • [Installation](#installation) • [Usage](#usage) • [How it works](#how-it-works)

Potato remembers the graphics settings you want in each place. Set them once where you
stand, and they come back whenever you return. In combat inside instances it lowers particles
only if your FPS drops, then puts them back.

## Features

- 📍 **Per-location settings** – saved per subzone, plus group size (solo, party, 10 or 25 raid) inside instances, with the zone as fallback; changes cover the whole zone by default, or only the subzone with `/potato scope subzone`
- ✋ **You stay in charge** – change a setting and Potato asks whether to save it for that place; nothing is saved without a yes
- ⚔️ **Combat particles** – in instances only, lowered when FPS drops, the place's settings are loaded again when the fight ends
- 🖼 **View distance asks first** – raising it shows a loading screen, so Potato asks and never does it in or just after combat

Managed settings: clutter density and radius, particles, shadows, environment detail, view distance.

## Installation

1. Copy the `Potato` folder to your `Interface\AddOns` directory:

   ```
   WoW/Interface/AddOns/Potato/
   ```

2. Restart the game client.
3. Set your graphics the way you like them and type `/potato snap` to save them as your baseline.

> [!NOTE]
> Requires the WotLK 3.3.5a client (interface version 30300).

## Usage

| Command | Description |
|---|---|
| `/potato` | Show the settings saved for this place |
| `/potato snap` | Save the current settings as the baseline |
| `/potato forget` | Drop this place's settings |
| `/potato forget all` | Drop every place's settings |
| `/potato scope zone` \| `subzone` | Whether a change applies to the whole zone (default) or only its subzone |
| `/potato group N` | Only lower particles with N or more players in the group, yourself included (default 0: always) |
| `/potato log` | Print again the details of the last time something else kept changing particles |
| `/potato on` \| `off` | Start or stop; `off` restores the baseline |

## How it works

- Change a setting and Potato asks whether to save it, by default for the whole zone (the zone's other subzones of the same group size are then forgotten); `/potato scope subzone` keeps it to the subzone. Nothing is saved without a yes.
- A place's saved settings load on arrival, after every fight and on `/reload`; an unsaved change lasts until then.
- Arriving at a place loads its settings, else the zone's, else the baseline.
- In combat, inside instances only, particles change: nothing at 60 FPS or above, one level at a time from 30 to 60, straight to the lowest below 30. The place's settings are loaded again afterwards.
- If something else changes particles twice in one fight, Potato says so, leaves them alone until the next fight, and prints a report to chat (`/potato log` repeats it).
- If a place's view distance is higher than the current one, Potato asks before raising it, asks again after a minute if you decline, and waits out combat plus the minute after it.

> [!TIP]
> Lowering view distance needs no question, only raising it does.

## Test

```
lua5.1 test.lua
```

## License

[MIT](LICENSE)
