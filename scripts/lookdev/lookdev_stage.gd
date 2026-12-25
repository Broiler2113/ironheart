class_name LookdevStage
extends Node3D
## Neutral look-dev calibration stage (Asset Spec 6, 11):
## - 1.8 m human reference silhouette and 30 m mech reference silhouette
## - Chrome sphere (metallic 1.0, roughness 0.04) and 50% grey matte sphere
## - 6-patch colour calibration chart + 1 m ground reference grid
## - Optional `model:<res://path.glb>` capture setup for automated contact sheets.

const CHART_COLORS: Array[Color] = [
	Color(0.18, 0.18, 0.18),  # neutral shadow
	Color(0.50, 0.50, 0.50),  # 50% mid grey
	Color(0.86, 0.86, 0.86),  # neutral highlight
	Color(0.76, 0.22, 0.18),  # calibration red
	Color(0.24, 0.62, 0.28),  # calibration green
	Color(0.20, 0.36, 0.74),  # calibration blue
]

var stage_camera: Camera3D = null
var subject_root: Node3D = null


func _ready() -> void:
	_build_environment()
	_build_floor()
	_build_references()
	subject_root = Node3D.new()
	subject_root.name = "SubjectRoot"
	add_child(subject_root)
	stage_camera = Camera3D.new()
	stage_camera.name = "StageCamera"
	stage_camera.far = 2000.0
	add_child(stage_camera)
	stage_camera.look_at_from_position(Vector3(0.0, 14.0, 44.0), Vector3(0.0, 12.0, 0.0))
	stage_camera.make_current()


func _build_environment() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	EnvironmentBuilder.set_sky(env, &"overcast")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.75
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.0
	var we := WorldEnvironment.new()
	we.name = "WorldEnvironment"
	we.environment = env
	add_child(we)

	var sun := DirectionalLight3D.new()
	sun.name = "NeutralSun"
	sun.light_color = Color(1.0, 0.98, 0.95)
	sun.light_energy = 1.4
	sun.rotation_degrees = Vector3(-42.0, 35.0, 0.0)
	sun.shadow_enabled = true
	add_child(sun)


func _build_floor() -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2(200.0, 200.0)
	var floor_mat := StandardMaterial3D.new()
	floor_mat.albedo_color = Color(0.32, 0.33, 0.34)
	floor_mat.roughness = 0.85
	MeshUtil.add(plane, floor_mat, self, Vector3.ZERO)


func _build_references() -> void:
	var refs := Node3D.new()
	refs.name = "ScaleReferences"
	add_child(refs)

	# 1.8 m human silhouette at X = -8
	var human_mat := mat(Color(0.95, 0.65, 0.15), 0.7)
	var human_body := CapsuleMesh.new()
	human_body.radius = 0.25
	human_body.height = 1.8
	var hmi: MeshInstance3D = MeshUtil.add(human_body, human_mat, refs, Vector3(-8.0, 0.9, 6.0))
	hmi.name = "RefHuman_1_8m"

	# 30 m mech silhouette at X = -18
	var mech_mat := mat(Color(0.30, 0.34, 0.30), 0.65, 0.35)
	var mech_box := BoxMesh.new()
	mech_box.size = Vector3(11.0, 30.0, 8.0)
	var mmi: MeshInstance3D = MeshUtil.add(mech_box, mech_mat, refs, Vector3(-18.0, 15.0, -4.0))
	mmi.name = "RefMech_30m"

	# Chrome ball & 50% matte grey ball at X = +10
	var ball := SphereMesh.new()
	ball.radius = 1.6
	ball.height = 3.2
	var chrome := StandardMaterial3D.new()
	chrome.albedo_color = Color(0.95, 0.95, 0.95)
	chrome.metallic = 1.0
	chrome.roughness = 0.04
	var cmi: MeshInstance3D = MeshUtil.add(ball, chrome, refs, Vector3(10.0, 2.2, 6.0))
	cmi.name = "RefChromeBall"

	var grey := StandardMaterial3D.new()
	grey.albedo_color = Color(0.5, 0.5, 0.5)
	grey.metallic = 0.0
	grey.roughness = 0.5
	var gmi: MeshInstance3D = MeshUtil.add(ball, grey, refs, Vector3(14.0, 2.2, 6.0))
	gmi.name = "RefGreyBall"

	# 6-patch colour calibration chart
	var patch_mesh := BoxMesh.new()
	patch_mesh.size = Vector3(1.1, 1.1, 0.15)
	for i: int in CHART_COLORS.size():
		var pmat := StandardMaterial3D.new()
		pmat.albedo_color = CHART_COLORS[i]
		pmat.roughness = 0.75
		var pmi: MeshInstance3D = MeshUtil.add(patch_mesh, pmat, refs, Vector3(9.0 + float(i) * 1.25, 0.7, 9.5))
		pmi.name = "ColorPatch_%d" % i


## Debug capture hook for contact_sheets.gd: `model:res://assets/models/...glb`
func debug_capture_setup(setup: String) -> void:
	for tok: String in setup.split(","):
		if tok.begins_with("model:"):
			var p: String = tok.substr(6)
			if ResourceLoader.exists(p):
				var res: Resource = load(p)
				if res is PackedScene:
					var inst: Node = (res as PackedScene).instantiate()
					subject_root.add_child(inst)


static func mat(color: Color, roughness: float = 0.8, metallic: float = 0.0, emission: Color = Color.BLACK, emission_energy: float = 1.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = roughness
	m.metallic = metallic
	if emission != Color.BLACK:
		m.emission_enabled = true
		m.emission = emission
		m.emission_energy_multiplier = emission_energy
	return m


static func box(size: Vector3, material: Material, parent: Node3D, pos: Vector3 = Vector3.ZERO, rot_deg: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var m := BoxMesh.new()
	m.size = size
	return MeshUtil.add(m, material, parent, pos, rot_deg)
