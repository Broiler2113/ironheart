class_name FluidProfile
extends Resource
## Spec v2.2 3.2 / 3.9: how a fluid looks as it ages, for its particles,
## decals, pools and the windshield. Blood (`data/vfx/blood_profile.tres`) is
## always realistic red: fresh arterial and glossy, darker venous once it has
## spread, dried brown and matte after `dry_time`. The mech's hydraulic oil is
## `oil_profile.tres`. Monster skin tints never reach it.

@export var fresh: Color
@export var venous: Color
@export var dried: Color
## Seconds from fresh to venous.
@export var venous_time: float
## Seconds from venous to dried (spec: 30 to 90 for blood).
@export var dry_time: float
@export var fresh_roughness: float
@export var dry_roughness: float
@export var specular: float

static var _cache: Dictionary = {}


static func get_profile(id: StringName) -> FluidProfile:
	if not _cache.has(id):
		_cache[id] = load("res://data/vfx/%s_profile.tres" % id) as FluidProfile
	return _cache[id] as FluidProfile


## Drying progress at `age` seconds: 0 until venous, 1 once dried.
func dryness(age: float) -> float:
	return clampf((age - venous_time) / maxf(dry_time, 0.001), 0.0, 1.0)


func color_at(age: float) -> Color:
	if age < venous_time:
		return fresh.lerp(venous, age / maxf(venous_time, 0.001))
	return venous.lerp(dried, dryness(age))


func roughness_at(age: float) -> float:
	return lerpf(fresh_roughness, dry_roughness, dryness(age))
