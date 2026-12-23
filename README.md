# InstanceTimer

Times your dungeon and raid runs, built for **World of Warcraft: Forever** (interface `16001`).

- The clock starts when you zone in and stops when the last boss dies
- Leaving and coming back (a corpse run) continues the same run; a reset starts a new one
- Titan Panel / LibDataBroker plugin, plus an optional floating timer
- Run history with every instance you've done: times, best, average and boss splits
- Estimated gold per run and per hour, with prices from Auctionator
- Wings of Dire Maul, Stratholme, Scarlet Monastery and Blackrock Spire are kept apart
- The first time you log in on a character, runs already logged by OneForAll are added

Right-click the plugin or the floating timer for options: finish a run by hand, keep timing if the clock stopped too early, choose which boss ends an instance, or pick the wing.

Raids whose last boss isn't known yet (The Barrow Deeps, Hyjal Summit) run until you finish them by hand or choose their last boss in the menu.

The wings of one instance share a map, so a run counts as your default wing until a boss kill shows otherwise. Dire Maul defaults to North; change it under **Default wing** in the menu while you're inside. A run filed under the wrong wing can be corrected by right-clicking it in the history.

## Estimated gold

Each run adds up the coins and items you looted:

- Soulbound items count at vendor price. Enchanters can tick **I disenchant soulbound items** to use the disenchant value when it's higher.
- Everything else counts at Auctionator's price minus the 5% auction house cut, or at vendor price if that's higher or there is no price.
- Coins are counted as you loot them, so selling items inside the instance doesn't count them twice.
- The total appears next to the time once the last boss is dead. Until then it's in the tooltip.
- Values follow the latest prices, so older runs change as the market does. Scan the auction house with Auctionator to keep them current.

## Hourly limit

You can reset and enter each dungeon at most 5 times per hour. The Titan plugin shows how many you've used, such as `3/5`, and how long to wait when it's full. The tooltip lists every dungeon from the past hour.

Going back into the same dungeon, after dying for example, doesn't count again. Wings of one instance share a count, as they're reset together, and so do all characters on the account. Blizzard hasn't said whether the hour starts when you enter or when you leave. It's counted from entering, unless the game turns you away earlier than that allows. Turn it off with **Show the hourly limit** in the menu.

## Installation

- **With [WowUp](https://wowup.io):** choose **Get Addons**, then **Install from URL**, and paste `https://github.com/tigertom00/InstanceTimer`. WowUp then keeps it up to date.
- **By hand:** download the zip of the [latest release](https://github.com/tigertom00/InstanceTimer/releases/latest) and unpack it in `World of Warcraft/_forever_/Interface/AddOns/`.

Restart the game if it's running, as it only finds new addons when it starts.

## Commands

| Command | Effect |
|---|---|
| `/itimer` | Open the run history |
| `/itimer hide` / `show` | Titan plugin only / floating timer too |
| `/itimer lock` / `unlock` | Stop or allow dragging the floating timer |
| `/itimer reset` | Move the floating timer back to its default place |

## License

MIT, see [LICENSE](LICENSE).
