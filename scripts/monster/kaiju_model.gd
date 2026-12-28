class_name KaijuModel
extends Resource
## A rigged kaiju body (a sourced sculpt derived by tools/derive_kaiju.py):
## the GLB's skeleton carries MonsterBody's pivot names; this holds what the
## body builds its hitboxes and sockets from, in the model's bind space (m at
## body scale 1, -Z forward). Written by the tool, not by hand.

@export var id: StringName
@export var scene: PackedScene
@export var plan: BodyPlan.Style
## Standing height at body scale 1 (m).
@export var height: float
## Bone -> hitbox capsule radius (how far the skin sits from the bone).
@export var radii: Dictionary[StringName, float] = {}
## Bone -> where a bone with no child joint ends (snout, chin, fingers, toes, tail tip).
@export var tips: Dictionary[StringName, Vector3] = {}
## eye_l, eye_r, core, plate_1..4 and plate_<n>_size.
@export var sockets: Dictionary[StringName, Vector3] = {}
## Mesh name -> material slot (skin, plate, eye, core, bone, wound).
@export var materials: Dictionary[StringName, StringName] = {}
## How far the jaw may swing: 1 with a mouth that was cut open; without one the
## skin between snout and jaw would stretch into a sheet.
@export var gape: float = 1.0
