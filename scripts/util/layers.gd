class_name Layers
extends RefCounted
## Physics layer bits (names mirror [layer_names] in project.godot).

const WORLD: int = 1 << 0
const BUILDINGS: int = 1 << 1
const MECH_BODY: int = 1 << 2
const MECH_HITBOX: int = 1 << 3
const MONSTER_BODY: int = 1 << 4
const MONSTER_HITBOX: int = 1 << 5
const DEBRIS: int = 1 << 6
const PROPS: int = 1 << 7
const LOW_BUILDINGS: int = 1 << 8

## What player projectiles can hit.
const PLAYER_SHOTS: int = WORLD | BUILDINGS | LOW_BUILDINGS | MONSTER_HITBOX | DEBRIS | PROPS
## What monster projectiles can hit.
const MONSTER_SHOTS: int = WORLD | BUILDINGS | LOW_BUILDINGS | MECH_HITBOX
