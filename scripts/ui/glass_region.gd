class_name GlassRegion
extends RefCounted
## One physical glass pane of a cockpit (spec v2.1 1.3, 2.2, 2.5).
## Supports ray-to-UV projection from the pilot's eye, per-region HP/crack/
## shatter state, and binds a section of GlassHudViewport onto the pane mesh.

var id: StringName = &"main"
## Local transform inside Cockpit: center, right axis, up axis, outward normal.
var local_center: Vector3 = Vector3.ZERO
var local_basis: Basis = Basis.IDENTITY
var size: Vector2 = Vector2(2.0, 1.5)
## Normalized rect (x, y, w, h) inside GlassHudViewport mapped onto this pane.
var uv_rect: Rect2 = Rect2(0.0, 0.0, 1.0, 1.0)
var max_hp: float = 100.0
var hp: float = 100.0
var crack_seed: int = 1
var shattered: bool = false
var area: float = 0.0

var glass_mesh: MeshInstance3D = null
var glass_mat: ShaderMaterial = null
var hud_mesh: MeshInstance3D = null
var hud_mat: ShaderMaterial = null


static func make(p_id: StringName, p_center: Vector3, p_size: Vector2, p_uv_rect: Rect2,
		p_basis: Basis = Basis.IDENTITY, p_hp: float = 100.0, p_seed: int = 1) -> GlassRegion:
	var r := GlassRegion.new()
	r.id = p_id
	r.local_center = p_center
	r.local_basis = p_basis.orthonormalized()
	r.size = p_size
	r.uv_rect = p_uv_rect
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
		if hud_mat:
			hud_mat.set_shader_parameter(&"shattered", 1.0)
		if glass_mesh:
			glass_mesh.visible = false
		return true
	return false


func repair(amount: float) -> void:
	hp = minf(hp + amount, max_hp)
	if hp > 0.0 and shattered:
		shattered = false
		if hud_mat:
			hud_mat.set_shader_parameter(&"shattered", 0.0)
		if glass_mesh:
			glass_mesh.visible = true


## Intersects a cockpit-local ray (origin, dir) with this pane.
## Returns {"hit": bool, "t": float, "local_uv": Vector2, "hud_uv": Vector2}.
func intersect_local_ray(ray_origin: Vector3, ray_dir: Vector3) -> Dictionary:
	var n: Vector3 = local_basis.z  # pane plane normal (facing +Z toward pilot by default)
	var denom: float = n.dot(ray_dir)
	if absf(denom) < 0.0001:
		return {"hit": false}
	var t: float = (local_center - ray_origin).dot(n) / denom
	if t <= 0.01:
		return {"hit": false}
	var p: Vector3 = ray_origin + ray_dir * t
	var rel: Vector3 = local_basis.inverse() * (p - local_center)
	var u: float = rel.x / maxf(size.x, 0.001) + 0.5
	var v: float = 0.5 - rel.y / maxf(size.y, 0.001)
	if u < 0.0 or u > 1.0 or v < 0.0 or v > 1.0:
		return {"hit": false}
	var hud_uv := Vector2(uv_rect.position.x + u * uv_rect.size.x, uv_rect.position.y + v * uv_rect.size.y)
	return {"hit": true, "t": t, "local_uv": Vector2(u, v), "hud_uv": hud_uv}


## Nearest point on this pane's HUD UV boundary for a cockpit-local direction.
func nearest_edge_uv(ray_origin: Vector3, ray_dir: Vector3) -> Dictionary:
	var n: Vector3 = local_basis.z
	var denom: float = n.dot(ray_dir)
	var rel: Vector3
	if denom < -0.05:
		var t: float = (local_center - ray_origin).dot(n) / denom
		var p: Vector3 = ray_origin + ray_dir * maxf(t, 0.1)
		rel = local_basis.inverse() * (p - local_center)
	else:
		var local_d: Vector3 = local_basis.inverse() * ray_dir
		rel = Vector3(local_d.x, local_d.y, 0.0).normalized() * maxf(size.x, size.y) * 4.0
	var u: float = clampf(rel.x / maxf(size.x, 0.001) + 0.5, 0.02, 0.98)
	var v: float = clampf(0.5 - rel.y / maxf(size.y, 0.001), 0.02, 0.98)
	var hud_uv := Vector2(uv_rect.position.x + u * uv_rect.size.x, uv_rect.position.y + v * uv_rect.size.y)
	var dir2 := Vector2(rel.x, -rel.y).normalized()
	return {"hud_uv": hud_uv, "dir": dir2}
