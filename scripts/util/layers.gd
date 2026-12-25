class_name Layers
extends RefCounted
## Physics layer bits (names mirror [layer_names] in project.godot), and
## render layer bits (VisualInstance3D.layers).

const WORLD: int = 1 << 0
const BUILDINGS: int = 1 << 1
const MECH_BODY: int = 1 << 2
const MECH_HITBOX: int = 1 << 3
const MONSTER_BODY: int = 1 << 4
const MONSTER_HITBOX: int = 1 << 5
const DEBRIS: int = 1 << 6
const PROPS: int = 1 << 7
const LOW_BUILDINGS: int = 1 << 8
const ENEMY_MECH_HITBOX: int = 1 << 9
const ENEMY_MECH_BODY: int = 1 << 10
## Settled rubble's static colliders (spec v2.3 5.3): the mech walks over
## heaps; a kaiju wades through them (its body leaves this layer out, its
## feet plant on it).
const RUBBLE: int = 1 << 11
## The footing mechs and kaiju find in deep water; everything else sinks.
const SHALLOWS: int = 1 << 12

## What player projectiles can hit.
const PLAYER_SHOTS: int = WORLD | BUILDINGS | LOW_BUILDINGS | MONSTER_HITBOX | ENEMY_MECH_HITBOX | DEBRIS | PROPS | RUBBLE
## What monster and enemy mech projectiles can hit.
const MONSTER_SHOTS: int = WORLD | BUILDINGS | LOW_BUILDINGS | MECH_HITBOX | RUBBLE

## Render layers. Creatures are left out of the particle heightfield (blood
## sprayed from inside a kaiju would land on its head at once) and out of
## ground decals.
const RENDER_WORLD: int = 1 << 0
const RENDER_CREATURES: int = 1 << 1
## The player's own hull, which the pilot's camera leaves out (it would fill
## the windows).
const RENDER_OWN_HULL: int = 1 << 2
## The cockpit's inside: the sun leaves it out, or it would shine through the
## walls (they cast no shadows).
const RENDER_CABIN: int = 1 << 3
## What still water, ice and wet streets mirror (MirrorView): the big and the
## glowing things. A thing on this one alone shows in the mirror only.
const RENDER_MIRROR: int = 1 << 4
