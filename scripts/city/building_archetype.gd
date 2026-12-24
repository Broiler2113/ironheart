class_name BuildingArchetype
extends Resource
## One kind of building (data/city/building_archetype_*.tres, spec 9.1).
## See docs/TUNING.md.

enum Kind { TOWER, ELEVATED }
## PITCHED: tiled, a ridge along the longer side (three or four cells across), and a chimney.
enum Roof { FLAT, WATER_TOWER, ANTENNA, PITCHED }

@export var display_name: String = ""
## TOWER: floors of piers, window panels, slabs and pillars. ELEVATED: a deck
## on a row of pillars (the highway).
@export var kind: Kind
## How often it is picked for a lot.
@export var weight: float
## Footprint in cells per side.
@export var footprint_min: int
@export var footprint_max: int
@export var floors_min: int
@export var floors_max: int
@export var floor_height: float
## Structural columns every N cells (plus the far edges and corners).
@export var column_spacing: int
## Cells a floor reaches out from a grounded column before it falls.
@export var max_span: int
## Floor shares above which the floors step in by one more cell on every side
## (as often as the footprint allows: BuildingGrid.steps).
@export var setbacks: PackedFloat32Array
## Facade kit (assets/models/city/kit_<kit>.glb, tools/derive_city_kit.py):
## "apartments" (plaster) or "factory" (brick); for towers "glass", "stone" or
## "fins" (marble piers); "house" and "dam" for those.
@export var kit: String
## Multiplies the kit's textures (above 1 lightens them).
@export var facade_color: Color
## Instead of facade_color, one of these per building. Alpha: how much of
## the texture's own colour is left under it (0: painted over).
@export var facade_paints: Array[Color]
@export var color_jitter: float
@export var glass_color: Color
@export var windows_per_cell: int
## The floor its doors are on (-1: the top one, a dam's gates).
@export var door_floor: int
## A door in the middle of its front and its back only, not in every cell.
@export var door_middle: bool
## Share of windows lit at night.
@export var lit_chance: float
@export var roof: Roof
## Damage multiplier for its cells ("weakness").
@export var weakness: float
## Spec v2.3 6.1: columns and slabs, and walls (window panels or masonry).
@export var structure: MaterialDef
## Spec v2.3 6.3 hero set piece: its landed sections shatter at runtime
## into up to this many Voronoi shards (0: baked patterns).
@export var hero_shards: int
@export var facade: MaterialDef
@export var column_hp: float
@export var wall_hp: float
@export var slab_hp: float

@export_group("Collapse Timeline")
## Stage 1: initial structural crack sound and dust puff duration (s).
@export var crack_time: float = 0.2
## Stage 2: structural groan, creaks, and subtle sway duration (s).
@export var groan_time: float = 0.35
## Stage 3: facade glass and panel shedding duration (s).
@export var shed_time: float = 0.25
## Stage 4: nominal primary collapse fall window (s).
@export var fall_time: float = 1.6
## Stage 5: post-impact rubble settling and aftershock window (s).
@export var settle_time: float = 0.6


## The kits (in hlod_facades.png's order) and their wall textures' mean
## albedo, for what breaks off them.
const KIT_ALBEDO: Dictionary = {"apartments": Color(0.59, 0.42, 0.32), "factory": Color(0.54, 0.41, 0.32),
	"glass": Color(0.21, 0.21, 0.22), "stone": Color(0.26, 0.27, 0.27), "fins": Color(0.38, 0.36, 0.33),
	"house": Color(0.52, 0.43, 0.35), "dam": Color(0.5, 0.49, 0.47)}
## The roofs of kit_house (Building.look picks), which follow the kits in hlod_facades.png.
const ROOFS: int = 3
## The kits that wear one sheet of window bays (`tower_facade.gdshader`): how
## many cells it holds across and up.
const SHEETS: Dictionary = {"glass": Vector2(8, 8), "stone": Vector2(12, 12), "fins": Vector2(8, 12)}
