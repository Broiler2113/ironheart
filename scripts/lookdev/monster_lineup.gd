class_name MonsterLineupScene
extends Node3D
## Milestone A7 Look-Dev Review Scene: showcases kaiju size classes & body plans
## side-by-side next to the 30 m IRONHEART mech silhouette under neutral/dusk lighting.


func _ready() -> void:
	var stage := LookdevStage.new()
	stage.name = "Stage"
	add_child(stage)

	# 30 m mech scale reference on the far left (same Z plane for true 1:1 height read)
	var mech_ref := MechBody.new()
	mech_ref.name = "MechScaleRef"
	mech_ref.position = Vector3(-76.0, 0.0, 12.0)
	mech_ref.rotation.y = 0.25
	add_child(mech_ref)
	mech_ref.build()

	# 3 generated kaiju across size classes (Standard Biped, Standard Flyer, Large Quadruped)
	# placed on the same Z plane so heights compare 1:1 against the 30 m mech.
	var specs: Array = [
		[404, 0, BodyPlan.Style.BIPED, 0.06, Vector3(-36.0, 0.0, 12.0), 0.15],
		[101, 0, BodyPlan.Style.FLYER, 0.56, Vector3(12.0, 0.0, 12.0), 0.0],
		[707, 1, BodyPlan.Style.QUADRUPED, 0.34, Vector3(72.0, 0.0, 12.0), -0.18],
	]
	for item: Array in specs:
		var stats: MonsterStats = MonsterGenerator.generate(int(item[0]), int(item[1]))
		var plan: BodyPlan = MonsterGenConfig.get_config().plans[int(item[2])]
		stats.plan = plan.style
		stats.body_scale = stats.height / plan.height
		stats.skin_hue = float(item[3])
		var body := MonsterBody.new()
		body.name = "Kaiju_%d" % int(item[0])
		body.position = item[4] as Vector3
		body.rotation.y = float(item[5]) + PI
		add_child(body)
		body.build(self, stats)

	if stage.stage_camera:
		stage.stage_camera.far = 1500.0
		stage.stage_camera.look_at_from_position(Vector3(4.0, 32.0, 148.0), Vector3(4.0, 26.0, 12.0))
