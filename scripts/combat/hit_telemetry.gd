class_name HitTelemetry
extends RefCounted
## Per-shot hit telemetry for debug builds (spec v2.2 1.2): every projectile
## the player's mech fires at the monster is a row with weapon, target size
## class and speed, engagement distance, hit or miss, and the closest
## approach (metres from the body's bounding sphere, and degrees seen from
## the muzzle). `ProjectileManager` feeds it; `write_csv` dumps a run.
##
## The body is approximated by a sphere of `stats.body_radius` resting on
## the monster's origin, so a miss distance is to that sphere, not to the
## exact mesh. ponytail: sphere proxy, per-part distances if tuning needs them.

const HEADER: String = "time,weapon,size_class,target_speed,distance,hit,hit_kind,miss_m,miss_deg,proxy"

var rows: PackedStringArray = []
var shots: Dictionary = {}  ## size_class -> Vector2i(shots, hits)
var proxies: Dictionary = {}  ## size_class -> hits that landed through a hit proxy (spec v2.2 2.2)
var _slot: Dictionary = {}  ## projectile index -> pending row Dictionary


func shot(i: int, info: DamageInfo, from: Vector3) -> void:
	var mon := GameState.monster as Monster
	if info.source == null or info.source != GameState.mech or mon == null or not is_instance_valid(mon) or mon.dead:
		return
	var c: Vector3 = _centre(mon)
	_slot[i] = {
		"t": GameState.fight_time, "weapon": info.weapon, "size": mon.stats.size_class,
		"speed": mon.velocity.length(), "dist": from.distance_to(c), "from": from, "best": INF,
	}


func step(i: int, a: Vector3, b: Vector3) -> void:
	if not _slot.has(i):
		return
	var mon := GameState.monster as Monster
	if mon == null or not is_instance_valid(mon):
		return
	var c: Vector3 = _centre(mon)
	var p: Vector3 = Geometry3D.get_closest_point_to_segment(c, a, b)
	var row: Dictionary = _slot[i]
	row["best"] = minf(float(row["best"]), maxf(p.distance_to(c) - mon.stats.body_radius, 0.0))


## Closes the row for projectile `i`. A hit is one whose collider belongs to
## the monster; `proxy` marks one that landed through its hit proxy.
func resolve(i: int, collider: Object, hit_kind: int, proxy: bool = false) -> void:
	if not _slot.has(i):
		return
	var row: Dictionary = _slot[i]
	_slot.erase(i)
	var hit: bool = collider != null and is_instance_valid(collider) and collider.has_meta(&"damage_target") \
		and collider.get_meta(&"damage_target") == GameState.monster
	var miss: float = 0.0 if hit else float(row["best"])
	if is_inf(miss):
		miss = -1.0  # never came near (the monster died or the shot left at once)
	var deg: float = rad_to_deg(atan2(maxf(miss, 0.0), maxf(float(row["dist"]), 1.0)))
	var size: StringName = row["size"]
	var tally: Vector2i = shots.get(size, Vector2i.ZERO) as Vector2i
	shots[size] = tally + Vector2i(1, 1 if hit else 0)
	if hit and proxy:
		proxies[size] = int(proxies.get(size, 0)) + 1
	rows.append("%.2f,%s,%s,%.1f,%.1f,%d,%d,%.2f,%.3f,%d" % [float(row["t"]), row["weapon"], size,
		float(row["speed"]), float(row["dist"]), 1 if hit else 0, hit_kind, miss, deg, 1 if hit and proxy else 0])


func hit_rate(size: StringName) -> float:
	var t: Vector2i = shots.get(size, Vector2i.ZERO) as Vector2i
	return float(t.y) / float(maxi(t.x, 1))


## Share of the hits on `size` that were proxy hits.
func proxy_share(size: StringName) -> float:
	var t: Vector2i = shots.get(size, Vector2i.ZERO) as Vector2i
	return float(proxies.get(size, 0)) / float(maxi(t.y, 1))


func write_csv(path: String) -> Error:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_line(HEADER)
	for r: String in rows:
		f.store_line(r)
	return OK


static func _centre(mon: Monster) -> Vector3:
	return mon.global_position + Vector3.UP * mon.stats.body_radius
