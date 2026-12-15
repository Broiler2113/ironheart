# Balance bot runs

BotPilot, starter build, no god mode, 4 Hunt fights per region; a fight past 15 min counts as lost.

| Region | Monster | Size | Plan | Traits | Result | Time | Monster health |
|---|---|---|---|---|---|---|---|
| 1 | Velmora | medium | hive | ambusher | structure | 11:36 | 0.61 |
| 1 | Skagorr | large | serpentine | charger, frenzied | won | 3:15 | 0.09 |
| 1 | Draesh | medium | flyer | spitter, frenzied | structure | 5:54 | 0.30 |
| 1 | Mormora | small | biped | armored | time | 15:02 | 0.46 |
| 2 | Skaragon | small | biped | frenzied, regenerator | time | 15:02 | 0.63 |
| 2 | Gorosk | large | quadruped | frenzied | won | 6:26 | 0.11 |
| 2 | Morgath | large | quadruped | regenerator | won | 5:22 | 0.18 |
| 3 | Nyesh | small | serpentine | frenzied | time | 15:02 | 0.71 |
| 3 | Skaakai | medium | flyer | regenerator | structure | 14:16 | 0.30 |
| 3 | Skavex | small | serpentine | regenerator | time | 15:02 | 0.66 |
| 3 | Nyragon | large | serpentine | spitter, armored | won | 7:02 | 0.08 |

| Region | Survival | Mean clear time | Flags |
|---|---|---|---|
| 1 | 1 / 4 | 3:15 | Skagorr won in 3:15; survival under 50% |
| 2 | 2 / 3 | 5:54 |  |
| 3 | 1 / 4 | 7:02 | survival under 50% |

## Reading it

- The bot was tuned on the v1 large biped. Against large monsters it wins
  in 3 to 7 minutes and at most of every depth, close to the 5 to 8 minute
  target (one fast win at region 1).
- Small monsters (6 to 12 m) were stalemates in every run: after 15
  minutes they still had 46 to 71% of their health. Up close they are
  below the guns' lowest pitch (-35 degrees), and the bot's punches and
  air slams only chip at them. A player can hover on the jets for a
  better angle; the bot only jumps to slam. This is a bot limit first, but it is the clearest sign
  that small monsters may be too hard to pin down.
- Medium flyers and the hive outlasted the mech (structure lost after 6 to
  14 minutes); the hive's homing swarms and the flyer's hovering keep the
  bot's guns off their parts.
- The runs use the starter build at every depth (no shop between fights),
  so regions 2 and 3 test an under-built mech.

Not tuned from these numbers: a bot's clear time against a generated
monster is not a player's. See `docs/DEVIATIONS.md` v2.42.
