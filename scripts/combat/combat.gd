class_name Combat
extends RefCounted
## Shared combat helpers: area damage and hit dispatch.

static var _sphere := SphereShape3D.new()
static var _params := PhysicsShapeQueryParameters3D.new()


## Sends `info` to the damage target behind `collider`, if any, with the
## weather's multiplier for its damage type (rain makes shock stronger and
## fire weaker for the mech and the monster alike).
static func hit(collider: Object, info: DamageInfo) -> int:
	if collider == null or not collider.has_meta(&"damage_target"):
		return DamageInfo.Hit.NONE
	var target: Object = collider.get_meta(&"damage_target") as Object
	if not is_instance_valid(target):
		return DamageInfo.Hit.NONE
	var d: DamageInfo = weathered(info)
	var kind: int = int(target.call(&"take_hit", d, collider))
	info.proxy = info.proxy or d.proxy  # a weathered copy took a redirected hit
	info.position = d.position  # and may have gone on to the target's skin
	return kind


## `info`, or a copy scaled by WeatherManager.damage_mult for its type.
static func weathered(info: DamageInfo) -> DamageInfo:
	var m: float = WeatherManager.damage_mult(info.type)
	if m == 1.0:
		return info
	var d: DamageInfo = info.copy()
	d.amount *= m
	return d


## Area damage: every damage target within radius gets one hit through its
## nearest collider, with linear falloff (buildings get the full info with a
## radius and apply their own per-cell falloff). Emits Events.explosion
## unless `announce` is false (blows that are not explosions). What it hit.
static func explode(space: PhysicsDirectSpaceState3D, pos: Vector3, radius: float, info: DamageInfo, mask: int, announce: bool = true) -> Array:
	_sphere.radius = radius
	_params.shape = _sphere
	_params.transform = Transform3D(Basis.IDENTITY, pos)
	# Rubble never takes hits; its colliders would only fill the 128 results.
	_params.collision_mask = mask & ~Layers.RUBBLE
	_params.collide_with_areas = true
	_params.collide_with_bodies = true
	var best: Dictionary = {}  # target -> [collider, distance]
	for r: Dictionary in space.intersect_shape(_params, 128):
		var col: Object = r["collider"] as Object
		if col == null or not col.has_meta(&"damage_target"):
			continue
		var target: Object = col.get_meta(&"damage_target") as Object
		var at: Variant = col.get(&"global_position")  # Node3D or a Prop record
		var d: float = (at as Vector3).distance_to(pos) if at is Vector3 else radius
		if not best.has(target) or d < float(best[target][1]):
			best[target] = [col, d]
	for target: Object in best:
		if not is_instance_valid(target):
			continue
		var entry: Array = best[target]
		var inf: DamageInfo = info.copy()
		inf.amount *= WeatherManager.damage_mult(info.type)
		inf.position = pos
		inf.radius = radius
		inf.splash = true
		if not target.has_meta(&"is_building"):
			inf.amount *= clampf(1.0 - maxf(float(entry[1]) - 6.0, 0.0) / radius, 0.25, 1.0)
			inf.poise *= clampf(1.0 - float(entry[1]) / (radius * 2.0), 0.3, 1.0)
		target.call(&"take_hit", inf, entry[0])
	if announce:
		Events.explosion.emit(pos, radius, info.amount)
		var exp_id: StringName = &"explosion_massive" if radius >= 40.0 else (&"explosion_heavy" if radius >= 22.0 else (&"explosion_medium" if radius >= 10.0 else &"explosion_small"))
		ImpactDirector.trigger(&"explosion", exp_id, pos, Vector3.UP, info.amount, &"ground", info.source)
	return best.keys()
