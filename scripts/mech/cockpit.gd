class_name Cockpit
extends Node3D
## Cockpit interior built from primitives around the pilot's eye point:
## window frame and struts, console, side panels, seat and harness,
## ceiling light and the windshield quad.

const EYE := Vector3(0.0, 0.45, -0.35)
const WINDOW_Z: float = -2.1
const WINDOW_SIZE := Vector2(4.8, 1.9)
const WINDOW_CENTER_Y: float = 0.45

var eye_position: Vector3 = EYE
var glass: MeshInstance3D
var interior_light: OmniLight3D
var console_top: Node3D


func build() -> void:
	var shell := MeshUtil.mat(Color(0.12, 0.12, 0.13), 0.85, 0.3)
	var frame := MeshUtil.mat(Color(0.2, 0.2, 0.21), 0.6, 0.7)
	var trim := MeshUtil.mat(Color(0.55, 0.3, 0.1), 0.6, 0.3)
	var seat_mat := MeshUtil.mat(Color(0.08, 0.08, 0.09), 0.95, 0.0)

	var half_w: float = 2.7
	var wy0: float = WINDOW_CENTER_Y - WINDOW_SIZE.y * 0.5
	var wy1: float = WINDOW_CENTER_Y + WINDOW_SIZE.y * 0.5
	# Shell: floor, ceiling, back, sides, wall below and above the window.
	MeshUtil.box(Vector3(half_w * 2.0, 0.15, 4.6), shell, self, Vector3(0.0, -1.55, -0.1))
	MeshUtil.box(Vector3(half_w * 2.0, 0.15, 4.6), shell, self, Vector3(0.0, 1.8, -0.1))
	MeshUtil.box(Vector3(half_w * 2.0, 3.4, 0.15), shell, self, Vector3(0.0, 0.1, 2.2))
	for side: int in [-1, 1]:
		MeshUtil.box(Vector3(0.15, 3.4, 4.6), shell, self, Vector3(half_w * side, 0.1, -0.1))
	MeshUtil.box(Vector3(half_w * 2.0, wy0 + 1.55, 0.15), shell, self, Vector3(0.0, (wy0 - 1.55) * 0.5, WINDOW_Z))
	MeshUtil.box(Vector3(half_w * 2.0, 1.8 - wy1, 0.15), shell, self, Vector3(0.0, (wy1 + 1.8) * 0.5, WINDOW_Z))
	# Window frame and struts.
	MeshUtil.box(Vector3(WINDOW_SIZE.x + 0.3, 0.14, 0.25), frame, self, Vector3(0.0, wy0, WINDOW_Z + 0.05))
	MeshUtil.box(Vector3(WINDOW_SIZE.x + 0.3, 0.14, 0.25), frame, self, Vector3(0.0, wy1, WINDOW_Z + 0.05))
	for x: float in [-WINDOW_SIZE.x * 0.5, -0.85, 0.85, WINDOW_SIZE.x * 0.5]:
		MeshUtil.box(Vector3(0.12, WINDOW_SIZE.y, 0.22), frame, self, Vector3(x, WINDOW_CENTER_Y, WINDOW_Z + 0.06))
	# Console below the window, sloped toward the pilot.
	console_top = MeshUtil.pivot("ConsoleTop", self, Vector3(0.0, -0.55, -1.6))
	console_top.rotation_degrees.x = 28.0
	MeshUtil.box(Vector3(4.6, 0.12, 1.0), shell, console_top)
	MeshUtil.box(Vector3(4.6, 1.0, 0.9), shell, self, Vector3(0.0, -1.05, -1.65))
	MeshUtil.box(Vector3(4.7, 0.06, 0.06), trim, console_top, Vector3(0.0, 0.07, 0.48))
	# Side panels with switches.
	for side: int in [-1, 1]:
		var panel := MeshUtil.pivot("SidePanel", self, Vector3(2.1 * side, -0.35, -0.6))
		panel.rotation_degrees = Vector3(0.0, -35.0 * side, 0.0)
		MeshUtil.box(Vector3(0.1, 1.1, 1.3), shell, panel)
		for i: int in 8:
			var c := Color(0.2, 1.0, 0.4) if i % 3 != 0 else Color(1.0, 0.6, 0.1)
			MeshUtil.box(Vector3(0.05, 0.07, 0.1), MeshUtil.mat(c, 0.5, 0.0, c, 2.0), panel,
				Vector3(-0.07 * side, -0.35 + float(i % 4) * 0.22, -0.35 + float(i % 2) * 0.5))
	# Seat and harness behind the pilot.
	MeshUtil.box(Vector3(1.0, 0.25, 1.0), seat_mat, self, Vector3(0.0, -0.75, 0.35))
	MeshUtil.box(Vector3(1.0, 1.6, 0.25), seat_mat, self, Vector3(0.0, 0.15, 0.95))
	for side: int in [-1, 1]:
		MeshUtil.box(Vector3(0.08, 1.2, 0.05), trim, self, Vector3(0.28 * side, 0.2, 0.8))
	# Windshield (material replaced by the glass shader later).
	glass = MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = WINDOW_SIZE
	glass.mesh = q
	glass.position = Vector3(0.0, WINDOW_CENTER_Y, WINDOW_Z)
	glass.material_override = MeshUtil.unshaded(Color(0.6, 0.75, 0.8, 0.06), true)
	glass.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(glass)
	interior_light = OmniLight3D.new()
	interior_light.position = Vector3(0.0, 1.5, 0.2)
	interior_light.omni_range = 4.5
	interior_light.light_color = Color(0.75, 0.85, 1.0)
	interior_light.light_energy = 0.6
	interior_light.shadow_enabled = false
	add_child(interior_light)
