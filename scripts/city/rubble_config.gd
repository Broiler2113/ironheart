class_name RubbleConfig
extends Resource
## Debris lifecycle and rubble layer tuning (spec v2.3 5.2-5.4;
## data/city/rubble.tres). See DebrisPool and DebrisRegistry.

@export var settle_speed: float  ## m/s: below this (and settle_spin) a piece is settling
@export var settle_spin: float  ## rad/s
@export var settle_time: float  ## s settling before it freezes
@export var big_piece: float  ## m: largest side from which a resting piece keeps its own collider
@export var collider_ring: float  ## m: cells this near the mech have colliders
@export var small_range: float  ## m: pieces under big_piece draw to here
@export var big_range: float  ## m: bigger pieces draw to here
@export var spawn_per_frame: int  ## queued spawns started a physics frame
@export var queue_age: float  ## s a queued spawn waits before it is laid straight on the rubble
@export var wake_per_frame: int  ## records woken a physics frame
@export var heap_slope: float  ## heightfield ramp: rise per metre around a heap
@export var full_slow_depth: float  ## m of rubble at which the mech's rubble_move_mult applies in full
@export var monster_slow: float  ## monster speed multiplier on full_slow_depth of rubble
@export var recover_below: float  ## m: a piece under this height fell out of the world and is put back
@export var blast_wake: float  ## wake speed (m/s) per point of blast damage
@export var blast_wake_max: float  ## m/s
@export var footstep_wake: float  ## m/s a footstep kicks small pieces near it
@export var footstep_pieces: int  ## small pieces one footstep may kick
@export_group("Fracture (spec v2.3 6.3)")
@export var material: StringName  ## MaterialDef id debris breaks as
@export var l0_size: float  ## m: pieces this big and up are L0 (break into L1 bodies)
@export var l1_size: float  ## m: pieces this big and up are L1 (break into L2 pebble records); smaller ones never break
@export var l1_toughness: float  ## an L1 piece needs this many times the material's fracture energy
@export var fracture_spread: float  ## m/s the children fly apart
@export var fracture_per_frame: int  ## pieces broken a physics frame (the rest wait)
@export var blast_fracture: float  ## J/m^3 of blast per point of its damage at the centre
@export_group("Rebar (spec v2.3 6.1)")
@export var rebar_color: Color
@export var rebar_bars: int  ## bars drawn per hanging chunk
@export_group("Craters (spec v2.3 6.5)")
@export var crater_damage: float  ## blast damage that leaves a crater (0 = never)
@export var crater_pieces: int  ## rubble pieces in its rim
@export var crater_piece_size: float  ## m
@export var crater_color: Color
