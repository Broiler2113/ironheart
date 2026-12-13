# CLAUDE.md — IRONHEART

Godot 4.8, GDScript with static typing everywhere, Forward+, Jolt physics.
1 unit = 1 meter. The game is built from the spec in the original brief:
one arena, one mech, one monster, a 4-phase fight.

## Run / test

```bash
tools/check.sh          # import + lint + headless load + unit tests + scenarios
tools/check.sh --fast   # same without the scenario scenes
godot --headless --path . -s addons/gut/gut_cmdln.gd -gconfig=res://.gutconfig.json   # unit tests only
godot --headless --path . --fixed-fps 60 res://tests/scenarios/<name>.tscn             # one scenario
godot --headless --path . --script res://tools/gen_input_map.gd                       # regenerate [input] in project.godot
```

`check.sh` fails on any non-zero exit or any `ERROR`/`WARNING`/`SCRIPT ERROR`
line in Godot's output. GDScript warnings never print in headless runs, so
`project.godot` raises every warning to an error; `tools/lint.gd` loads every
script, scene and resource so they all get parsed.

## Conventions

- `snake_case` files/functions/variables, `PascalCase` classes and nodes,
  `class_name` for reusable classes. Static types everywhere (enforced).
- All gameplay numbers live in `.tres` resources under `data/`; resource class
  defaults are neutral (0) on purpose.
- Cross-system communication goes through the `Events` autoload (signals only).
- All input through InputMap actions. Defaults are defined in
  `tools/gen_input_map.gd`; regenerate rather than hand-edit `[input]`.
- Scenes are tiny `.tscn` roots with a script; content is built in code.
  Never hand-write `uid://` references.
- Pure logic (damage, heat, power, integrity, AI selection...) lives in
  `RefCounted` classes so it can be unit tested without a scene.

## Folder map

- `autoload/` — Events, GameState, Settings, AudioManager, VfxManager, DebugOverlay
- `data/` — tuning resources (`mech/`, `monster/`, `city/`, `difficulty/`, `settings/`, `audio/`, `comms/`)
- `scenes/` — scene roots; `scripts/` — code by system; `shaders/`
- `tests/unit/` — GUT tests (`test_*.gd`); `tests/scenarios/` — headless scripted scenes that quit with an exit code
- `tools/` — check script, lint, input map generator
- `docs/` — `DEVIATIONS.md`, `TUNING.md`

## Known issues

- None yet.
