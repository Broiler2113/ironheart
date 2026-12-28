class_name GlassRegion
extends RefCounted
## One physical glass pane of a cockpit (spec v2.1 1.3, 2.2, 2.5): its place,
## its HP, crack and shatter state, and the clear glass the pilot sees in it.

var id: StringName = &"main"
## Local transform inside Cockpit: center, right axis, up axis, outward normal.
var local_center: Vector3 = Vector3.ZERO
var local_basis: Basis = Basis.IDENTITY
var size: Vector2 = Vector2(2.0, 1.5)
## The clear glass seen from the eye, in tangents of the view (x right, y up):
## no frame, pillar or console screen in front of it. The HUD's widgets and
## marks stay inside (`test_cockpit_variants` checks it against the built cockpit).
var opening: Rect2 = Rect2()
## More of its glass, where a console or a slanted frame makes it no rectangle:
## the HUD's lines on the world (danger zones, paths) go on over it.
var more_glass: Rect2 = Rect2()
var max_hp: float = 100.0
var hp: float = 100.0
var crack_seed: int = 1
var shattered: bool = false
var area: float = 0.0

var glass_mesh: MeshInstance3D = null
var glass_mat: ShaderMaterial = null


static func make(p_id: StringName, p_center: Vector3, p_size: Vector2, p_opening: Rect2,
		p_basis: Basis = Basis.IDENTITY, p_hp: float = 100.0, p_seed: int = 1) -> GlassRegion:
	var r := GlassRegion.new()
	r.id = p_id
	r.local_center = p_center
	r.local_basis = p_basis.orthonormalized()
	r.size = p_size
	r.opening = p_opening
	r.max_hp = maxf(p_hp, 1.0)
	r.hp = r.max_hp
	r.crack_seed = p_seed
	r.area = p_size.x * p_size.y
	return r


func damage_fraction() -> float:
	return 1.0 - clampf(hp / maxf(max_hp, 1.0), 0.0, 1.0)


func apply_damage(amount: float) -> bool:
	if shattered or amount <= 0.0:
		return false
	hp = maxf(hp - amount, 0.0)
	if hp <= 0.0:
		shattered = true
		if glass_mesh:
			glass_mesh.visible = false
		return true
	return false


func repair(amount: float) -> void:
	hp = minf(hp + amount, max_hp)
	if hp > 0.0 and shattered:
		shattered = false
		if glass_mesh:
			glass_mesh.visible = true


## Where something that goes from `a` to `b` (cockpit space) comes in through
## this pane from outside: x and y from its middle, z after how many such
## steps (INF: never). `wide`: so far beside the pane still counts.
func crossing(a: Vector3, b: Vector3, wide: float = 0.0) -> Vector3:
	var p: Vector3 = (a - local_center) * local_basis
	var step: Vector3 = (b - a) * local_basis
	if p.z >= 0.0 or step.z <= 0.0001:
		return Vector3(0.0, 0.0, INF)
	var t: float = -p.z / step.z
	var at: Vector3 = p + step * t
	return Vector3(at.x, at.y, t) if absf(at.x) <= size.x * 0.5 + wide and absf(at.y) <= size.y * 0.5 + wide else Vector3(0.0, 0.0, INF)


## Whether the cockpit-local ray crosses this pane.
func hit_by(ray_origin: Vector3, ray_dir: Vector3) -> bool:
	var n: Vector3 = local_basis.z
	var denom: float = n.dot(ray_dir)
	if absf(denom) < 0.0001:
		return false
	var t: float = (local_center - ray_origin).dot(n) / denom
	if t <= 0.0:
		return false
	var rel: Vector3 = local_basis.inverse() * (ray_origin + ray_dir * t - local_center)
	return absf(rel.x) <= size.x * 0.5 and absf(rel.y) <= size.y * 0.5
