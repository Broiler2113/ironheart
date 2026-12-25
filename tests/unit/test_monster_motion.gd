extends GutTest
## Spec v2.2 4.6 monster motion. Feet do not slide: walking straight at its
## walk speed, a biped's and a quadruped's standing feet stay where they
## landed, each foot touches down once a cycle (footfalls come from those
## contacts), and a body that stops settles on its feet. Attack animation
## keeps telegraphs fair: for every attack the strike lands exactly when its
## windup ends (the hit frame), after the body has wound up, and recovery
## eases back to rest.

const DT: float = 1.0 / 60.0


func before_each() -> void:
	var ground := StaticBody3D.new()
	ground.collision_layer = Layers.WORLD
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(2000.0, 2.0, 2000.0)
	cs.shape = box
	cs.position = Vector3(0.0, -1.0, 0.0)
	ground.add_child(cs)
	add_child_autofree(ground)
	await wait_physics_frames(2)


## Walks a body of `plan` for `frames` at its walk speed (then brakes and
## stands for `stand` frames): the fastest a standing foot moved (m/s), how far
## its sole was from the ground at most, touchdowns while walking, and whether
## every foot stood still at the end.
func _walk(plan: BodyPlan.Style, frames: int, stand: int) -> Dictionary:
	var stats: MonsterStats = (load("res://data/monster/monster_stats.tres") as MonsterStats).duplicate() as MonsterStats
	stats.plan = plan
	var body := MonsterBody.new()
	add_child_autofree(body)
	body.build(null, stats)
	var v := Vector3(0.0, 0.0, -stats.walk_speed)
	var slide: float = 0.0
	var sole: float = 0.0
	var landings: int = 0
	var settled_landings: int = 0
	var prev: Array = []
	prev.resize(4)
	for f: int in frames + stand:
		await get_tree().physics_frame
		var k: float = clampf(1.0 - float(f - frames) / 30.0, 0.0, 1.0)  # brakes over 0.5 s
		var vel: Vector3 = v * k
		body.global_position += vel * DT
		var landed: int = body.walk(DT, vel)
		if landed >= 0:
			if f < frames:
				landings += 1
			elif f > frames + stand - 60:
				settled_landings += 1
		body.pose(DT, k, Vector3.INF, 0.0, 0.0, 0.0)
		for i: int in body.leg_count():
			var p: Vector3 = body.foot(i)
			if f > 20 and body.standing(i) and prev[i] is Vector3:
				slide = maxf(slide, ((p - (prev[i] as Vector3)) / DT).length())
				sole = maxf(sole, absf(body.feet()[i].y))
			prev[i] = null
			if body.standing(i):
				prev[i] = p
	var still: bool = settled_landings == 0
	for i: int in body.leg_count():
		still = still and body.standing(i)
	return {"slide": slide, "sole": sole, "landings": landings, "still": still, "legs": body.leg_count(),
		"cycles": stats.walk_speed * float(frames) * DT / (2.0 * body._step_len),
		"speed": stats.walk_speed}


func test_standing_feet_do_not_slide() -> void:
	for plan: BodyPlan.Style in [BodyPlan.Style.BIPED, BodyPlan.Style.QUADRUPED]:
		var r: Dictionary = await _walk(plan, 360, 180)
		var plan_name: String = String(BodyPlan.Style.keys()[plan])
		assert_lt(float(r["slide"]), float(r["speed"]) * 0.05, "%s: standing feet stay put (fastest %.2f m/s)" % [plan_name, float(r["slide"])])
		assert_lt(float(r["sole"]), 0.6, "%s: its soles are on the ground (water splashes where they are)" % plan_name)
		var expected: float = float(r["cycles"]) * float(r["legs"])
		assert_almost_eq(float(r["landings"]), expected, expected * 0.25 + 1.0, "%s: each foot lands once a cycle" % plan_name)
		assert_true(bool(r["still"]), "%s: stopped, it settles on its feet" % plan_name)


func test_feet_come_along_when_the_body_is_placed_elsewhere() -> void:
	var stats: MonsterStats = (load("res://data/monster/monster_stats.tres") as MonsterStats).duplicate() as MonsterStats
	var body := MonsterBody.new()
	add_child_autofree(body)
	body.build(null, stats)
	await wait_physics_frames(1)
	body.walk(1.0 / 60.0, Vector3.ZERO)
	body.global_position = Vector3(300.0, 0.0, -200.0)
	await wait_physics_frames(1)
	body.walk(1.0 / 60.0, Vector3.ZERO)
	for i: int in body.leg_count():
		assert_true(body.standing(i), "foot %d stands" % i)
		assert_lt(Vector2(body._plant[i].x - 300.0, body._plant[i].z + 200.0).length(), 40.0, "under the body")


func test_strike_lands_on_the_hit_frame() -> void:
	var dir: String = "res://data/monster/attacks/"
	var n: int = 0
	for f: String in DirAccess.get_files_at(dir):
		if not f.ends_with(".tres"):
			continue
		var a: AttackStats = load(dir + f) as AttackStats
		n += 1
		for mult: float in [1.0, 1.4]:  # difficulty telegraph multipliers
			var windup: float = a.windup * mult
			var tele: int = MonsterBrain.State.TELEGRAPH
			var start: float = AttackMotion.strike_start(windup)
			assert_almost_eq(AttackMotion.weights(tele, start - 0.0001, windup, a.active, a.recovery).x, 1.0, 0.01,
				"%s: wound up before it strikes" % a.id)
			var prev: float = -1.0
			var t: float = start
			while t < windup:
				var s: float = AttackMotion.weights(tele, t, windup, a.active, a.recovery).y
				assert_true(s >= prev and s < 1.0, "%s: the strike builds and has not landed at %.3f s" % [a.id, t])
				prev = s
				t += DT * 0.5
			assert_almost_eq(AttackMotion.weights(MonsterBrain.State.ATTACK, 0.0, windup, a.active, a.recovery).y, 1.0, 0.001,
				"%s: the strike lands on the hit frame" % a.id)
			assert_almost_eq(AttackMotion.weights(MonsterBrain.State.RECOVER, a.recovery, windup, a.active, a.recovery).y, 0.0,
				0.001, "%s: recovery ends at rest" % a.id)
	assert_gt(n, 5, "attacks checked")
