class_name CockpitDef
extends Resource
## Purchasable cockpit layout definition (spec v2.1 2.1–2.6).
## Every cockpit implements all 7 required screens S1..S7 and all 12 v2 7.3
## panel controls; cockpits differ ONLY in window geometry, struts, glass
## regions, resulting screen arrangement, and derived view_coverage and
## exposure_multiplier. Cockpit component max HP is identical across all cockpits.

@export var id: StringName = &""
@export var display_name: String = ""
@export var description: String = ""
@export var price_tier: int = 0
@export var price: int = 0
@export var scene_path: String = ""
@export var eye_position: Vector3 = Vector3.ZERO
## Array of {id: StringName, center: Vector3, size: Vector2, rot_deg: Vector3, opening: Rect2, hp: float, seed: int};
## `opening` is the clear glass seen from the eye (GlassRegion.opening).
@export var glass_panes: Array[Dictionary] = []
## The glass HUD's canvas: the whole window seen from the eye, pillars included,
## in tangents of the view (x right, y up).
@export var hud_rect: Rect2 = Rect2()
## Array of {center: Vector3, size: Vector3, rot_deg: Vector3}
@export var struts: Array[Dictionary] = []
## Screen id (&"S1"..&"S7") -> {pos: Vector3, size: Vector2, rot_deg: Vector3, look_at_eye: bool, on_console: bool}
@export var screen_layout: Dictionary = {}
@export var panel_origin: Vector3 = Vector3.ZERO
@export var panel_rot_deg: Vector3 = Vector3.ZERO
@export var panel_spacing: float = 0.0
@export var light_positions: Array[Vector3] = []
@export var cosmetic_style: StringName = &""
## Reference total glass area (m^2) where exposure_multiplier = 1.0.
@export var reference_area: float = 0.0


func total_glass_area() -> float:
	var area: float = 0.0
	for p: Dictionary in glass_panes:
		var sz: Vector2 = p.get("size", Vector2.ZERO) as Vector2
		area += sz.x * sz.y
	return area


## Derived exposure multiplier (spec v2.1 2.5): larger windows (canopy/dome) > 1.0,
## smaller armored slits < 1.0. Only gameplay difference besides view & HUD space.
func exposure_multiplier() -> float:
	var ref: float = reference_area if reference_area > 0.01 else 6.5
	return clampf(total_glass_area() / ref, 0.4, 1.75)


## Derived horizontal and vertical angular coverage (degrees) across all panes from eye_position.
func view_coverage() -> Vector2:
	if glass_panes.is_empty():
		return Vector2.ZERO
	var min_yaw: float = INF
	var max_yaw: float = -INF
	var min_pitch: float = INF
	var max_pitch: float = -INF
	for p: Dictionary in glass_panes:
		var center: Vector3 = p.get("center", Vector3.ZERO) as Vector3
		var sz: Vector2 = p.get("size", Vector2.ONE) as Vector2
		var rot_d: Vector3 = p.get("rot_deg", Vector3.ZERO) as Vector3
		var b := Basis.from_euler(Vector3(deg_to_rad(rot_d.x), deg_to_rad(rot_d.y), deg_to_rad(rot_d.z)))
		for sx: float in [-0.5, 0.5]:
			for sy: float in [-0.5, 0.5]:
				var corner: Vector3 = center + b * Vector3(sz.x * sx, sz.y * sy, 0.0)
				var d: Vector3 = (corner - eye_position).normalized()
				var yaw: float = rad_to_deg(atan2(d.x, -d.z))
				var pitch: float = rad_to_deg(asin(clampf(d.y, -1.0, 1.0)))
				min_yaw = minf(min_yaw, yaw)
				max_yaw = maxf(max_yaw, yaw)
				min_pitch = minf(min_pitch, pitch)
				max_pitch = maxf(max_pitch, pitch)
	return Vector2(maxf(max_yaw - min_yaw, 0.0), maxf(max_pitch - min_pitch, 0.0))
