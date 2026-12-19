# InstanceTimer

Times your dungeon and raid runs, built for **World of Warcraft: Forever** (interface `16001`).

- The clock starts when you zone in and stops when the last boss dies
- Leaving and coming back (a corpse run) continues the same run; a reset starts a new one
- Titan Panel / LibDataBroker plugin, plus an optional floating timer
- Run history with every instance you've done: times, best, average and boss splits
- Wings of Dire Maul, Stratholme, Scarlet Monastery and Blackrock Spire are kept apart
- The first time you log in on a character, runs already logged by OneForAll are added

Right-click the plugin or the floating timer for options: finish a run by hand, keep timing if the clock stopped too early, choose which boss ends an instance, or pick the wing.

Raids whose last boss isn't known yet (The Barrow Deeps, Hyjal Summit) run until you finish them by hand or choose their last boss in the menu.

The wings of one instance share a map, so a run counts as your default wing until a boss kill shows otherwise. Dire Maul defaults to North; change it under **Default wing** in the menu while you're inside. A run filed under the wrong wing can be corrected by right-clicking it in the history.

## Commands

| Command | Effect |
|---|---|
| `/itimer` | Open the run history |
| `/itimer hide` / `show` | Titan plugin only / floating timer too |
| `/itimer lock` / `unlock` | Stop or allow dragging the floating timer |
| `/itimer reset` | Move the floating timer back to its default place |

## License

MIT, see [LICENSE](LICENSE).
