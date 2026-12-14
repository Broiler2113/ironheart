extends Scenario
## Spec v2 M1: the fast movement kit on the flat greybox arena (no city, the
## target dummy). The HUD speed readout matches the cruise, sprint and dash
## targets; the dash spends a charge, kicks the FOV and fills the speed
## lines; jump jets climb to their cap; the slide keeps speed and lowers
## the cockpit; an air slam's landing shockwave hits the dummy; F4 teleports
## to the crosshair; time never scales.

var mech: Mech = null


func configure_arena(a: Arena) -> void:
	a.use_target_dummy = true
	a.build_city = false


func run() -> void:
	timeout_sec = 90.0
	mech = arena.mech
	var canvas: HudCanvas = arena.hud.canvas
	var pilot := ScriptedPilot.new()
	mech.set_controller(pilot)
	var c: MechInput = mech.input
	var dummy: TargetDummy = GameState.monster as TargetDummy
	dummy.sway = 0.0
	mech.global_position = Vector3(-260.0, 0.0, 250.0)
	mech.legs_heading = -PI * 0.5
	await wait(0.5)
	check(canvas.speed_kmh() == 0, "standing still: the readout shows 0 km/h")

	c.move = 1.0
	await wait(2.0)
	var cruise: int = roundi(mech.stats.cruise_speed * 3.6)
	check(absi(canvas.speed_kmh() - cruise) <= 3, "cruise: the readout shows %d km/h (target %d)" % [canvas.speed_kmh(), cruise])
	check(is_zero_approx(mech.cockpit.speed_lines), "no speed lines at cruise")
	c.sprint = true
	await wait(2.5)
	var sprint: int = roundi(mech.stats.sprint_speed * 3.6)
	check(absi(canvas.speed_kmh() - sprint) <= 4, "sprint: the readout shows %d km/h (target %d)" % [canvas.speed_kmh(), sprint])
	check(mech.cockpit.speed_lines > 0.1, "speed lines at a sprint (%.2f)" % mech.cockpit.speed_lines)
	c.sprint = false
	pilot.press(&"boost_pressed")
	var peak: int = 0
	var fov_peak: float = 0.0
	var lines_peak: float = 0.0
	for i: int in 24:
		await get_tree().physics_frame
		peak = maxi(peak, canvas.speed_kmh())
		fov_peak = maxf(fov_peak, mech.rig.camera.fov)
		lines_peak = maxf(lines_peak, mech.cockpit.speed_lines)
	var dash: int = roundi(mech.stats.boost_speed * 3.6)
	check(peak >= roundi(dash * 0.9), "dash: the readout peaks at %d km/h (target %d)" % [peak, dash])
	check(mech.boost.charges == mech.stats.boost_charges - 1, "the dash spent one charge")
	check(fov_peak > Settings.vertical_fov(Settings.fov) + 3.0, "FOV kick on the dash (%.1f°)" % fov_peak)
	check(lines_peak > 0.9, "full speed lines in a dash (%.2f)" % lines_peak)
	Settings.speed_lines = false
	pilot.press(&"boost_pressed")
	await wait(0.1)
	check(is_zero_approx(mech.cockpit.speed_lines), "the speed lines setting turns them off")
	Settings.speed_lines = true
	c.move = 0.0
	await wait(2.0)

	var ground_y: float = mech.global_position.y
	var top: float = 0.0
	c.jets = true
	for i: int in int((mech.stats.jet_burn_time + 0.3) * 60.0):
		await get_tree().physics_frame
		top = maxf(top, mech.global_position.y - ground_y)
	c.jets = false
	for i: int in 180:
		await get_tree().physics_frame
		top = maxf(top, mech.global_position.y - ground_y)
	check(top > mech.stats.jet_max_height - 5.0 and top < mech.stats.jet_max_height + 0.5,
		"jump jets climb to %.1f m (cap %.0f m)" % [top, mech.stats.jet_max_height])
	check(mech.is_on_floor(), "and land again")

	c.move = 1.0
	await wait(2.0)
	var eye: float = mech.rig.global_position.y
	pilot.press(&"slide_pressed")
	await wait(0.45)
	check(mech.sliding() and canvas.speed_kmh() >= cruise - 15, "the slide keeps its speed (%d km/h)" % canvas.speed_kmh())
	check(mech.rig.global_position.y < eye - mech.stats.slide_drop * 0.8, "the slide lowers the cockpit %.1f m" % (eye - mech.rig.global_position.y))
	c.move = 0.0
	await wait(2.0)

	mech.global_position = dummy.global_position + Vector3(8.0, 0.0, 0.0)
	await wait(0.5)
	var before: float = dummy.damage_taken
	c.jets = true
	await wait(1.0)
	c.jets = false
	pilot.press(&"slide_pressed")
	await wait(0.1)
	check(mech.slamming, "slide in the air dives into an air slam")
	await wait(1.5)
	check(not mech.slamming and mech.is_on_floor(), "the slam lands")
	check(dummy.damage_taken > before, "the landing shockwave hits the dummy (%.0f damage)" % (dummy.damage_taken - before))

	var start: Vector3 = mech.global_position
	var fwd := Vector3(-sin(mech.legs_heading), 0.0, -cos(mech.legs_heading))
	c.aim_target = start + fwd * 120.0
	await wait(1.5)
	mech.debug_teleport()
	var jumped: float = Vector2(mech.global_position.x - start.x, mech.global_position.z - start.z).length()
	check(jumped > 90.0 and jumped < 125.0, "F4 teleports to the ground under the crosshair (%.0f m)" % jumped)
	check(Engine.time_scale == 1.0, "time never scales")
