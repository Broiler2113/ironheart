class_name ScatterDef
extends Resource
## One kind of dressing scattered over a district (spec v2.3 4.1, 4.2):
## `data/world/scatter/<id>.tres`, listed in a `ZoneDef.scatter` or a
## `BiomeDef.density`. No physics: T0 dressing is crushed flat by feet,
## blasts and falling sections, a T1 crushable tips over into a wreck. See
## docs/TUNING.md.

enum Tier { DRESSING, CRUSHABLE }
## SIDEWALK: along the kerbs (density per 100 m of kerb); LOT: in the yards
## (per building); PARK: in the parks (per 1,000 m2); ROOF: on the roofs
## (per roof).
enum Rule { SIDEWALK, LOT, PARK, ROOF }

@export var id: StringName
## A derived GLB with one mesh, its origin at the base (tools/derive_scatter.py).
@export_file("*.glb") var model: String
## The biome's tree (Prop.BIOME_TREES) instead of a model.
@export var tree: bool
@export var tier: Tier
@export var rule: Rule
@export var density: float
## Poisson-disc spacing: nothing else stands closer than this (m).
@export var spacing: float
## How much the density map clusters it (0: even, 1: clumps and gaps).
@export var clump: float
## Random uniform scale (a range).
@export var scale: Vector2
@export var shadow: bool
## Drawn out to this far (m); past the near ring only if farther than it.
@export var visibility: float
## Past this far (m) a group draws the model's LOD_ stand-ins (spec v2.3 4.3
## impostors; 0: none). Groups switch as one, so keep it past 180 m.
@export var impostor: float
