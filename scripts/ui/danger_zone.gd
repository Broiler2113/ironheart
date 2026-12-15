class_name DangerZone
extends RefCounted
## Ground danger-zone projection geometry matched 1:1 to MonsterAI hit shapes
## (spec v2.1 1.6 & X4 accept). Drives hex-patterned ground telegraph overlays
## that fill linearly as the telegraph timer runs.

const GROUND_Y: float = 0.35

var attack_id: StringName = &""
var shape: int = AttackStats.Shape.RING
var origin: Vector3 = Vector3.ZERO
var forward: Vector3 = Vector3.FORWARD
var reach: float = 20.0
var half_arc_rad: float = PI * 0.5
var half_width: float = 18.0
var progress: float = 0.0  ## 0..1 telegraph fill progress
var dodge_by_boost: bool = false
var is_hazard_pool: bool = false


static func from_attack(a: AttackStats, world_origin: Vector3, world_fwd: Vector3,
		target_pos: Vector3, body_radius: float = 16.0, p_progress: float = 0.0) -> DangerZone:
	var z := DangerZone.new()
	z.attack_id = a.id
	z.shape = a.shape
	var fwd := Vector3(world_fwd.x, 0.0, world_fwd.z)
	z.forward = fwd.normalized() if fwd.length_squared() > 0.0001 else Vector3.FORWARD
	z.origin = Vector3(world_origin.x, GROUND_Y, world_origin.z)
	z.reach = maxf(a.reach, 4.0)
	z.half_arc_rad = deg_to_rad(maxf(a.arc_deg, 12.0)) * 0.5
	z.half_width = body_radius + 6.0
	z.progress = clampf(p_progress, 0.0, 1.0)
	z.dodge_by_boost = a.dodge_by_boost
	match a.shape:
		AttackStats.Shape.SWEEP:
			z.forward = -z.forward
		AttackStats.Shape.PROJECTILE:
			z.origin = Vector3(target_pos.x, GROUND_Y, target_pos.z)
			z.reach = maxf(a.pool_radius, 12.0)
		AttackStats.Shape.CHARGE:
			var to_t := Vector3(target_pos.x - world_origin.x, 0.0, target_pos.z - world_origin.z)
			if to_t.length_squared() > 1.0:
				z.forward = to_t.normalized()
	return z


static func from_pool(center: Vector3, radius: float) -> DangerZone:
	var z := DangerZone.new()
	z.attack_id = &"acid_pool"
	z.shape = AttackStats.Shape.RING
	z.origin = Vector3(center.x, GROUND_Y, center.z)
	z.reach = maxf(radius, 3.0)
	z.progress = 1.0
	z.is_hazard_pool = true
	return z


## Exact hit-shape containment matching MonsterAI._swept_over_mech / _update_rings /
## _charge / _in_grab_cone / AcidPool. `extra_radius` is typically MonsterAI.MECH_RADIUS.
func contains_point(world_pt: Vector3, extra_radius: float = 0.0) -> bool:
	var rel := Vector3(world_pt.x - origin.x, 0.0, world_pt.z - origin.z)
	var dist: float = rel.length()
	match shape:
		AttackStats.Shape.RING, AttackStats.Shape.PROJECTILE:
			return dist <= reach + extra_radius
		AttackStats.Shape.ARC, AttackStats.Shape.SWEEP, AttackStats.Shape.BEAM, AttackStats.Shape.GRAB:
			if dist > reach + extra_radius:
				return false
			if dist <= maxf(extra_radius, 0.01):
				return true
			var bearing: float = absf(forward.signed_angle_to(rel, Vector3.UP))
			var tol: float = atan2(extra_radius, maxf(dist, 1.0))
			return bearing <= half_arc_rad + tol
		AttackStats.Shape.CHARGE:
			var along: float = rel.dot(forward)
			if along < -extra_radius or along > reach + extra_radius:
				return false
			var right := Vector3(-forward.z, 0.0, forward.x)
			return absf(rel.dot(right)) <= half_width + extra_radius
	return false


## Outer boundary polygon on the ground plane (closed loop: last == first).
func outline_points(segments: int = 24) -> PackedVector3Array:
	return _polygon(1.0, segments)


## Filled inner polygon scaled by telegraph fill `p` (0..1).
func fill_points(p: float = -1.0, segments: int = 24) -> PackedVector3Array:
	var frac: float = clampf(progress if p < 0.0 else p, 0.05, 1.0)
	return _polygon(frac, segments)


func _polygon(scale_t: float, segments: int) -> PackedVector3Array:
	var pts := PackedVector3Array()
	var n: int = maxi(segments, 8)
	var r: float = reach * scale_t
	match shape:
		AttackStats.Shape.RING, AttackStats.Shape.PROJECTILE:
			for i: int in n + 1:
				var a: float = TAU * float(i) / float(n)
				pts.append(origin + Vector3(cos(a) * r, 0.0, sin(a) * r))
		AttackStats.Shape.ARC, AttackStats.Shape.SWEEP, AttackStats.Shape.BEAM, AttackStats.Shape.GRAB:
			pts.append(origin)
			for i: int in n + 1:
				var u: float = float(i) / float(n)
				var ang: float = lerpf(-half_arc_rad, half_arc_rad, u)
				var d: Vector3 = forward.rotated(Vector3.UP, ang)
				pts.append(origin + d * r)
			pts.append(origin)
		AttackStats.Shape.CHARGE:
			var right := Vector3(-forward.z, 0.0, forward.x)
			var w: float = half_width
			var c0: Vector3 = origin - right * w
			var c1: Vector3 = origin + right * w
			var c2: Vector3 = origin + forward * r + right * w
			var c3: Vector3 = origin + forward * r - right * w
			pts.append(c0)
			pts.append(c1)
			pts.append(c2)
			pts.append(c3)
			pts.append(c0)
	return pts


## Generates hex-cell polylines inside the active filled danger zone for the
## Evangelion-inspired hex ground overlay (spec v2.1 1.6).
func hex_cells(spacing: float = 14.0, max_cells: int = 14) -> Array[PackedVector3Array]:
	var out: Array[PackedVector3Array] = []
	var step_x: float = maxf(spacing, 6.0)
	var step_z: float = step_x * 0.8660254
	var rad: float = step_x * 0.42
	var cur_reach: float = maxf(reach * maxf(progress, 0.15), step_x * 0.6)
	var right := Vector3(-forward.z, 0.0, forward.x)
	var half_span: float = half_width if shape == AttackStats.Shape.CHARGE else cur_reach
	var min_f: float = 0.0 if shape == AttackStats.Shape.CHARGE else -cur_reach
	var rows: int = clampi(int(ceil((cur_reach - min_f) / step_z)), 1, 6)
	var cols: int = clampi(int(ceil(half_span * 2.0 / step_x)), 1, 6)
	for rz: int in rows:
		var f_dist: float = lerpf(min_f + step_z * 0.4, cur_reach - step_z * 0.3, float(rz) / float(maxi(rows - 1, 1)))
		for cx: int in cols:
			if out.size() >= max_cells:
				return out
			var side_d: float = lerpf(-half_span * 0.85, half_span * 0.85, float(cx) / float(maxi(cols - 1, 1)))
			if rz % 2 == 1:
				side_d += step_x * 0.35
			var center: Vector3 = origin + forward * f_dist + right * side_d
			if not contains_point(center, 0.0):
				continue
			if shape != AttackStats.Shape.CHARGE and center.distance_to(origin) > cur_reach:
				continue
			var hex := PackedVector3Array()
			for k: int in 7:
				var ang: float = float(k) * TAU / 6.0
				hex.append(center + Vector3(cos(ang) * rad, 0.0, sin(ang) * rad))
			out.append(hex)
	return out
