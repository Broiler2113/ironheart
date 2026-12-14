class_name PropStats
extends Resource
## One kind of breakable prop (data/city/props/*.tres, spec 9.4): cars,
## lamp posts, trees and the gas station and substation parts. See
## docs/TUNING.md.

enum Kind { CAR, LAMP, TREE, FUEL_TANK, PUMP, CANOPY, TRANSFORMER, SHOP }
## FLATTEN: crushed flat. TOPPLE: falls over. EXPLODE: blows up.
enum Break { FLATTEN, TOPPLE, EXPLODE }

@export var kind: Kind
@export var hp: float
@export var size: Vector3
## Casts a sun shadow. Off for small, numerous props (cars, lamp posts,
## pumps): their shadows barely show and cost a draw call per cascade each.
@export var casts_shadow: bool
@export var break_mode: Break
## Chance a broken (flattened or thrown) prop also explodes.
@export var explode_chance: float
@export var blast_damage: float
@export var blast_radius: float
@export var blast_poise: float
@export var blast_type: DamageInfo.Type
## Seconds between breaking and going off (paces the chain).
@export var blast_delay: float
## Burning fire left behind (seconds; 0 = none) and its radius.
@export var fire_time: float
@export var fire_radius: float
## Lights out within this radius when it blows (substation).
@export var blackout_radius: float
## An area hit at least this strong throws it as debris (0 = never).
@export var throw_damage: float
