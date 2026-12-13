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
| Punch (left-right-left combo) / grapple / finisher | F | X |
| Pile bunker | V | Left stick click |
| Boost dodge | Space | A |
| Shield (hold) | Q | LB |
| Vent coolant (hold) | R | Y |
| Power preset Weapons / Shield / Mobility / Balanced | 1 / 2 / 3 / 4 | D-pad up / down / left / right |
| Fine power adjustment | Ctrl + 1/2/3 | n/a |
| Cycle target part | Tab, mouse wheel | Tap right stick click |
| Repair (press to open, cycle with Tab, press again to confirm) | G | Back |
| Windshield wipers | C | B |
| Skip intro | Enter | A |
| Pause | Esc | Start |
| Debug overlay | F3 | n/a |

## Settings

Quality tier (Low/Medium/High/Ultra), resolution, fullscreen, mouse and stick
sensitivity, invert Y, FOV, head-bob and camera-shake intensity, motion blur,
weather effects, gore (Off/Reduced/Full), difficulty, volumes and key remapping.
Saved to `user://settings.cfg`.

## Development

See `CLAUDE.md` for the folder map, conventions and how to run the checks.
