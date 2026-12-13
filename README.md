# IRONHEART

A single, multi-phase boss fight: you pilot a 30 m mech, seen entirely from
inside the cockpit, against a 60 m monster in a city the two of you tear apart.

Built with **Godot 4.8** (`godot --version` → `4.8.stable.official.6b1d9928d`),
GDScript only, no external runtime dependencies. All art and audio are
procedural placeholders, loaded through named slots so real assets can be
dropped in later.

## Run

```bash
godot --path .            # play
godot --path . -e         # open in the editor
```

## Controls (defaults, all remappable in Settings)

| Action | Keyboard + Mouse | Gamepad |
|---|---|---|
| Move legs forward/back, turn legs | W/S, A/D | Left stick |
| Aim torso and weapons | Mouse | Right stick |
| Free-look head (hold) | Alt + mouse | Hold right stick click |
| Rotary cannon | LMB | RT |
| Missiles (hold to lock, release to fire) | RMB | LT |
| Plasma cannon (hold to charge) | E | RB |
| Punch (left-right-left combo), grapple | F | X |
| Pile bunker, finisher | V | Left stick click |
| Boost dodge | Space | A |
| Shield (hold) | Q | LB |
| Vent coolant (hold) | R | Y |
| Power preset Weapons / Shield / Mobility / Balanced | 1 / 2 / 3 / 4 | D-pad up / down / left / right |
| Fine power adjustment | Ctrl + 1/2/3 | n/a |
| Cycle target part | Tab, mouse wheel | Tap right stick click |
| Repair (press to open, Tab to choose a part, press again to confirm; last row cancels) | G | Back |
| Windshield wipers | C | B |
| Skip intro | Enter | A |
| Pause | Esc | Start |
| Debug overlay | F3 | n/a |

## The fight

Start from the main menu. During the intro the mech boots up, Control
briefs you over the radio and KORVAN walks in up the avenue (Enter skips
it). The fight runs through four phases as the monster's overall health
falls (the boss bar).

- Break it down part by part: head, jaw, arms and tail (these two sever),
  legs (a leg at 0 drops the monster for a few seconds; legs regrow if left
  alone) and the four back plates over the core. With all plates on the
  core takes a fifth of the damage, more with each plate gone; in phase 4
  the chest splits open.
- The plates face away from you. Hit them from the flank while the
  monster is down or mid-attack, or pick one with Tab and lock missiles
  onto it: locked missiles climb over the body and dive on it.
- Grapple: when the monster is staggered or down, target an arm, the tail,
  the jaw or a leg within about 18 m and press F at the prompt, then
  alternate F and V to tear it off before your grip slips (6 s).
- Finisher: in phase 4, take the core down to its last hit point and the
  monster collapses. Close in and press V at the FINISHER prompt to drive
  the pile bunker into the core.
- You lose when the reactor, the cockpit or the mech's total structure is
  destroyed.

Esc pauses (Resume, Settings, Restart, Quit to menu). The end screen shows
the fight time, damage taken, buildings destroyed, parts severed and
accuracy, with Fight again / Retry and Quit to menu.

## Cockpit

You fight from inside the cockpit. Four console screens under the window
show the damage schematic, a radar (buildings, the monster, fuel and power
hazards, fires), the monster's part status and power, heat and ammo. The
HUD adds a compass with the monster's bearing, arrows for incoming
attacks, the objective and comms subtitles. The windshield cracks where
hits land and collects blood, acid, dirt and dust; the wipers (C) clear the
fluids but leave blood streaks. The interior lights turn amber on a
warning, flash red when the mech is in danger and flicker with a reactor
leak. Damaged sensors make the HUD glitch and the radar noisy; destroyed
ones blank the radar. An EMP drops the screens to static.

## Gore and effects

The monster's hide splits where it is hurt: cracks first, then raw flesh,
then glowing fluid as a part nears breaking, and badly hurt parts ooze and
leave spreading pools. Hits throw blood scaled to the damage (heavy ones
add bone shards and splats where the blood lands); severed limbs pump
blood from both ends in surges that die away. When the monster dies its
wounds burst, a limb tears off and the body topples onto the buildings
beside it, crushing them. Explosions throw a fireball, smoke, sparks, a
ring and a refraction shockwave. The mech vents coolant while venting or
overheated, heavy hits make the view split into colours, and a red
vignette closes in as structure drops below half. Gore can be set to Off
(sparks instead of blood, no wounds or blood on the glass, capped stumps),
Reduced (thinner sprays, no blood decals) or Full. Quality tiers set the
lighting features, shadows, particle counts and the debris and decal caps
(table in `docs/TUNING.md`). The weather setting adds falling ash.

## Audio

All sound is generated at startup (no audio assets yet). Inside the cockpit
you hear the mech: footfalls with a sub-bass thump, servos that whine with
speed and turning, a reactor hum that rises with heat, the rotary's spin-up
and fire, the plasma charge whine, vents, and alarms for heat, critical
damage, lost components, lock-on and a monster attack starting close by.
Hits sound different on armor, flesh and weak points. The outside world
(the monster, buildings, explosions, debris, sirens, wind) is muffled by
the cockpit and comes through clearer as the windshield cracks. The music
builds in layers with the phases, from an ambient pad to percussion to the
full arrangement, with stingers for the start, each phase change, the win
and the loss. Comms lines play radio static. Slow motion lowers the pitch
of the game sounds.

Every sound is a named event in `data/audio/sound_bank.tres`. To use a real
recording, set the event's `stream`; its procedural recipe is then ignored.
Recorded comms lines go in events named `vo_<key>_<index>` (the line's key
in the comms script and its position in that key's list).

## Mech damage

The mech has seven components: cockpit, sensors, torso, reactor, both arms and
legs. Each takes the hits that land on it. Below half health a component
degrades something: weapon spread, speed, lock-on time, power or the HUD. A
destroyed component fails outright. The fight is lost when the reactor, the
cockpit or the total structure reaches zero. Repair charges (3 on Normal)
each restore 35% of a chosen part over 4 s with the weapons offline. A repair
never takes a part past 85%. Numbers are in `docs/TUNING.md`.

## City

A district of 14–24 procedural buildings around a central boulevard, with a
landmark tower, an elevated highway, parks, a gas station and a power
substation, ringed by rubble walls.
Buildings are grids of columns, window walls and floor slabs. Shots and
blows knock out cells; floors that lose their columns break off and fall in
sections, raising dust, throwing debris and leaving rubble the mech can
climb (slowly). Falling sections and big fast debris hurt the mech and the
monster. The city is a weapon: drop a building on the monster to stagger it,
or shoot a fuel tank or transformer near it. Gas stations blow up in a chain
and leave fires; a blown substation blacks out the lights around it. Cars
flatten under foot and sometimes explode, the monster ploughs through low
buildings and gets stunned charging into tall ones, and acid pools melt
what they touch. The layout is fixed by a seed in `data/city/city_layout.tres`
(`randomise` for a new one each fight).

## Settings

Quality tier (Low/Medium/High/Ultra), resolution, fullscreen, mouse and stick
sensitivity, invert Y, FOV, head-bob and camera-shake intensity, weather
effects, gore (Off/Reduced/Full), difficulty, master/music/SFX/voice volume
and key remapping (click a binding, then press the new key, mouse button or
pad button; Reset controls restores the defaults). Saved to
`user://settings.cfg`. The same settings open from the pause menu.

## Development

See `CLAUDE.md` for the folder map, conventions and how to run the checks.
The `playthrough_win` scenario has a bot pilot (`BotPilot`) fight the
whole battle at default tuning and win with the finisher (about 11 to 14
minutes of fight time); `playthrough_idle` checks that a mech that does
nothing loses.
