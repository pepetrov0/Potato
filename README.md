# 🥔 Potato

> Separate graphics settings for the open world and instances in World of Warcraft: Wrath of the Lich King (3.3.5a)

[Features](#features) • [Installation](#installation) • [Usage](#usage) • [How it works](#how-it-works)

Potato keeps two sets of graphics settings, one for the open world and one for instances, and
switches between them for you.

## Features

- 📍 **Two profiles** – open world (including 5-man dungeons and arenas), and instances (raids, battlegrounds)
- ✋ **You stay in charge** – change a setting and Potato asks whether to save it for where you are; nothing is saved without a yes
- 🖼 **View distance asks first** – raising it shows a loading screen, so Potato asks and never does it in or just after combat

Managed settings: clutter density and radius, particles, shadows, environment detail, view distance.

## Installation

1. Copy the `Potato` folder to your `Interface\AddOns` directory:

   ```
   WoW/Interface/AddOns/Potato/
   ```

2. Restart the game client.
3. Set your graphics the way you like them before the first login with Potato: both profiles start from them.

> [!IMPORTANT]
> Upgrading from 3.x: your baseline starts both profiles, and per-place settings are deleted.

> [!NOTE]
> Requires the WotLK 3.3.5a client (interface version 30300).

## Usage

| Command | Description |
|---|---|
| `/potato` | Show the settings saved for where you are |
| `/potato on` \| `off` | Start or stop; `off` restores the open world settings |

## How it works

- Change a setting and Potato asks whether to save it for the open world or for instances, whichever you are in. Nothing is saved without a yes.
- The saved settings load on entering or leaving a raid or battleground, after every fight and on `/reload`; an unsaved change lasts until then.
- If the saved view distance is higher than the current one, Potato asks before raising it (5 minutes later if you left a raid by releasing your spirit), asks again after a minute if you decline, and waits out combat plus the minute after it.

> [!TIP]
> Lowering view distance needs no question, only raising it does.

## Test

```
lua5.1 test.lua
```

## License

[MIT](LICENSE)
