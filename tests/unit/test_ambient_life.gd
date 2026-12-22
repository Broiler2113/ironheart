extends GutTest
## Spec v2.3 4.4 ambient life: traffic and crowds stay on the streets, cars
## are abandoned near the monster, people run from it and leave at the map's
## edge, crushed ones stay; the crowd's poses bake from the civilian model.

var cfg: AmbientConfig = load("res://data/city/ambient.tres") as AmbientConfig


func _blocks() -> Array[Rect2]:
	var out: Array[Rect2] = []
	for z: int in 4:
		for x: int in 4:
			out.append(Rect2(x * 78.0, z * 78.0, 56.0, 56.0))
	return out


func _sim(p_seed: int = 5) -> AmbientSim:
	var s := AmbientSim.new()
	s.setup(_blocks(), 22.0, cfg, p_seed, 60, 80)
	return s


func test_everyone_stays_on_the_streets() -> void:
	var s: AmbientSim = _sim()
	assert_eq(s.xs.size(), 5, "a street line each side of every block column")
	var inside: int = 0
	for f: int in 600:
		s.step(0.1, Vector3.ZERO, false)
		for i: int in s.count():
			var p: Vector3 = s.position(i)
			for b: Rect2 in _blocks():
				if b.grow(-1.0).has_point(Vector2(p.x, p.z)):
					inside += 1
	assert_eq(inside, 0, "no car or person ever off the street and its sidewalks")


func test_traffic_moves_and_is_deterministic() -> void:
	var a: AmbientSim = _sim()
	var b: AmbientSim = _sim()
	var start: Vector3 = a.position(0)
	for f: int in 100:
		a.step(0.1, Vector3.ZERO, false)
		b.step(0.1, Vector3.ZERO, false)
	assert_gt(a.position(0).distance_to(start), 20.0, "a car drives")
	for i: int in a.count():
		assert_eq(a.position(i), b.position(i), "same seed, same streets")


func test_monster_empties_the_streets() -> void:
	var s: AmbientSim = _sim()
	var monster := Vector3(150.0, 0.0, 150.0)
	for f: int in 600:
		s.step(0.1, monster, true)
	var stopped: Dictionary = {}
	var gone: int = 0
	for i: int in s.count():
		assert_ne(s.state[i], AmbientSim.State.MOVING, "nobody carries on as before")
		if s.state[i] == AmbientSim.State.STOPPED:
			stopped[i] = s.position(i)
			assert_lt(Vector2(s.position(i).x - monster.x, s.position(i).z - monster.z).length(), cfg.abandon_radius + 1.0, "abandoned only close to it")
		gone += 1 if s.state[i] == AmbientSim.State.GONE else 0
	assert_gt(stopped.size(), 0, "some cars are abandoned")
	assert_gt(gone, 80, "most evacuate off the map (%d of 140)" % gone)
	for f: int in 50:
		s.step(0.1, monster, true)
	for i: int in stopped:
		assert_eq(s.position(i), stopped[i], "abandoned cars do not move")


func test_crushed_ones_stay() -> void:
	var s: AmbientSim = _sim()
	var at: Vector3 = s.position(3)
	assert_gt(s.crush(at, 6.0).size(), 0)
	assert_eq(s.state[3], AmbientSim.State.DOWN)
	for f: int in 100:
		s.step(0.1, Vector3.ZERO, false)
	assert_eq(s.position(3), at, "a wreck stays where it was crushed")


func test_agents_wake_staggered_and_catch_up() -> void:
	var a: AmbientSim = _sim()
	var b: AmbientSim = _sim()
	for f: int in 300:
		a.step(1.0 / 60.0, Vector3.ZERO, false)
		b.step(1.0 / 60.0, Vector3.ZERO, false, f % 6, 6)
	for i: int in a.count():
		assert_almost_eq(b.position(i).distance_to(a.position(i)), 0.0, 0.5, "woken every 6th frame, agent %d is where it would be" % i)


func test_density_hides_the_rest() -> void:
	var life := AmbientLife.new()
	add_child_autofree(life)
	life.setup(_blocks(), 22.0, cfg, 5, 0.5)
	assert_true(life.shown(0), "the first half drive")
	assert_false(life.shown(cfg.cars - 1), "the rest are hidden")
	life.sim.crush(life.sim.position(cfg.cars - 1), 1.0)
	assert_true(life.shown(cfg.cars - 1), "a wreck always shows")


func test_crowd_poses_bake_from_the_model() -> void:
	var life := AmbientLife.new()
	add_child_autofree(life)
	life.setup(_blocks(), 22.0, cfg, 5, 1.0)
	var mat := life.people_mm.mesh.surface_get_material(0) as ShaderMaterial
	var poses := mat.get_shader_parameter(&"poses") as ImageTexture
	assert_eq(poses.get_height(), AmbientLife.POSES.size(), "a row per pose")
	var img: Image = poses.get_image()
	var top_stand: float = 0.0
	var top_down: float = 0.0
	for x: int in img.get_width():
		top_stand = maxf(top_stand, img.get_pixel(x, 0).g)
		top_down = maxf(top_down, img.get_pixel(x, 8).g)
	assert_almost_eq(top_stand, 1.75, 0.05, "standing 1.75 m")
	assert_lt(top_down, 0.6, "the fallen lie")
	assert_eq(life.cars_mm.instance_count, cfg.cars)
	var hit: int = life.crush(life.to_global(life.sim.position(0)), 3.0)
	assert_gt(hit, 0)
	assert_eq(life.casualties().x + life.casualties().y, hit)



func test_traffic_meets_the_density_target_and_crowds_hold_together() -> void:
	var plan: Dictionary = CityGenerator.plan(load("res://data/city/city_layout.tres") as CityLayout, 1)
	var full := AmbientSim.new()
	full.setup(plan["blocks"], 22.0, cfg, 1, cfg.cars, 0)
	var km: float = (full.zs.size() * (full.xs[-1] - full.xs[0]) + full.xs.size() * (full.zs[-1] - full.zs[0])) / 1000.0
	assert_gte(cfg.cars / km, 25.0, "spec v2.3 4.1: 25+ vehicles a km of road (%.1f over %.0f km)" % [cfg.cars / km, km])
	var s: AmbientSim = _sim()
	var groups: Dictionary = {}
	for i: int in range(s.cars, s.count()):
		groups[s.group[i]] = (groups.get(s.group[i], []) as Array) + [i]
	assert_lt(groups.size(), 60, "80 people walk in fewer groups (%d)" % groups.size())
	for f: int in 400:  # past several crossings
		s.step(0.1, Vector3.ZERO, false)
	var apart: float = 0.0
	for g: int in groups:
		for i: int in groups[g]:
			apart = maxf(apart, s.position(i).distance_to(s.position(g)))
	assert_lt(apart, 12.0, "a crowd takes the same turns and stays together (%.1f m)" % apart)
