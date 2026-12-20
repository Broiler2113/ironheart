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

## Mech duels (spec v2.1 X6, P4 rework)

BotPilot, starter loadout, no god mode, 5 duels per tier across assault, skirmisher, sniper, flamer, siege, 240 s limit.

| Tier | Archetype | Result | Time | Bot structure | Foe structure |
|---|---|---|---|---|---|
| rookie | assault | won | 61 s | 2% | 0% |
| rookie | skirmisher | won | 50 s | 60% | 0% |
| rookie | sniper | won | 20 s | 52% | 0% |
| rookie | flamer | won | 68 s | 66% | 0% |
| rookie | siege | won | 65 s | 42% | 0% |
| regular | assault | won | 41 s | 24% | 0% |
| regular | skirmisher | won | 74 s | 31% | 0% |
| regular | sniper | won | 123 s | 58% | 0% |
| regular | flamer | won | 68 s | 40% | 0% |
| regular | siege | won | 46 s | 51% | 0% |
| veteran | assault | won | 30 s | 28% | 30% |
| veteran | skirmisher | lost | 59 s | 0% | 40% |
| veteran | sniper | lost | 39 s | 0% | 57% |
| veteran | flamer | won | 53 s | 88% | 0% |
| veteran | siege | lost | 10 s | 0% | 93% |
| ace | assault | lost | 16 s | 0% | 96% |
| ace | skirmisher | lost | 10 s | 67% | 96% |
| ace | sniper | won | 152 s | 87% | 6% |
| ace | flamer | lost | 40 s | 0% | 69% |
| ace | siege | lost | 16 s | 0% | 91% |
| rival | assault | lost | 24 s | 0% | 0% |
| rival | skirmisher | won | 80 s | 22% | 4% |
| rival | sniper | lost | 22 s | 0% | 99% |
| rival | flamer | lost | 41 s | 0% | 83% |
| rival | siege | lost | 17 s | 0% | 95% |

| Tier | Bot wins | Losses | Draws |
|---|---|---|---|
| rookie | 5/5 | 0 | 0 |
| regular | 5/5 | 0 | 0 |
| veteran | 2/5 | 3 | 0 |
| ace | 1/5 | 4 | 0 |
| rival | 1/5 | 4 | 0 |

Run by hand: `godot --headless --path . --fixed-fps 60 res://tests/balance/mech_duels.tscn`
(about 7 minutes); `tests/scenarios/mech_duel` fights one Rookie duel in check.sh.

- Rookie and Regular: the starter bot wins every duel, which is the spec
  target ("beats Rookie/Regular consistently").
- Veteran, Ace and Rival beat the starter bot most of the time (1 to 2 wins
  in 5). The spec asks that the baseline bot "loses sometimes" to Ace and
  Rival; with the starter build it loses most. Siege mechs are the sharpest
  edge: the siege cannon (1600 damage, 18 m blast) ends a starter mech in
  two or three hits within 10 to 20 s even when the bot dashes on the lock
  warning. Duel contracts always field an Ace (spec 3.6), including in
  region 1, where the player still has the starter build.
- Fixes found on the way: flat armor stopped every rotary round (9 damage
  against 6 to 10 flat), so the starter's main gun did nothing to a mech;
  flat armor now stops at most `armor_flat_cap` (0.5) of a hit, and a
  weapon's `pierce` now counts against mech armor (it only did against
  monsters). Pilots got trigger discipline (`fire_duty` per tier) and the
  two lowest tiers a wider aim error. The bot raises its shield in range,
  dashes when a lock warning is about to fire and closes on siege and
  sniper mechs.
