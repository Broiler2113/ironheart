extends GutTest
## Spec v2.3 4.4 ambient life and the user's requests for it: calm traffic
## keeps to its lanes, the lights and its distance, crowds walk together on
## the sidewalks; near the monster everybody runs and drives away as they
## can, people are run over, cars crash; whatever is left lying stays.

var cfg: AmbientConfig = load("res://data/city/ambient.tres") as AmbientConfig
var streets: StreetPlan = null
var net: AmbientSim.Net = null


func before_all() -> void:
	var gen := WorldGen.new(load("res://data/world/world_layout.tres") as WorldLayout, load("res://data/city/city_layout.tres") as CityLayout, 7, 1500.0)
	streets = gen.streets
	net = AmbientSim.Net.new(streets, Vector2.ZERO, AmbientLife.NET_HALF, AmbientLife.NARROWEST)


func _sim(p_seed: int = 5) -> AmbientSim:
	var s := AmbientSim.new()
	s.setup(net, cfg, p_seed, cfg.cars, cfg.people)
	return s


func _living(s: AmbientSim, cars: bool) -> Array[int]:
	var out: Array[int] = []
	for i: int in (range(s.cars) if cars else range(s.cars, s.count())):
		if s.state[i] != AmbientSim.State.GONE:
			out.append(i)
	return out


## m right of the middle of its road.
func _across(s: AmbientSim, i: int) -> float:
	var r: StreetPlan.Street = net.roads[s.road[i]].street
	return s.spot(i, s.clock).dot(r.side) - r.at


## Pairs of cars, and cars and what lies in the road, that are inside each other.
func _touching(s: AmbientSim) -> int:
	var out: int = 0
	var grid: Dictionary[Vector2i, Array] = {}
	for i: int in range(s.count(), s.count() + s._still.size()) + _living(s, true):
		var q: Vector3 = s.pose(i, s.clock)
		var at := Vector2i((Vector2(q.x, q.y) / 6.0).floor())
		if i < s.cars:
			for n: int in 9:
				for j: int in grid.get(at + Vector2i(n % 3 - 1, floori(n / 3.0) - 1), []):
					out += 1 if AmbientSim.between(q, s.half(i), s.pose(j, s.clock), s.half(j)).z < -0.05 else 0
		if not grid.has(at):
			grid[at] = []
		grid[at].append(i)
	return out


func test_calm_traffic_keeps_to_the_rules() -> void:
	var s: AmbientSim = _sim()
	var km: float = 0.0
	for rd: AmbientSim.Road in net.roads.values():
		for m: float in range(rd.ends.x, rd.ends.y, 10.0):
			km += 0.01 if rd.street.point(m).length() < cfg.reach else 0.0
	assert_gte(s.cars / km, 25.0, "spec v2.3 4.1: 25+ vehicles a km of road (%.0f over %.1f km)" % [s.cars / km, km])
	var wrong: int = 0
	var driving: int = 0
	var ran_red: int = 0
	var off: int = 0
	var touching: int = 0
	for f: int in 400:
		s.step(0.1)
		if f % 20 != 19 or f < 60:  # the first ones appear anywhere: they sort themselves out
			continue
		touching += _touching(s)
		for i: int in _living(s, true):
			var rd: AmbientSim.Road = net.roads[s.road[i]]
			var p: Vector2 = s.spot(i, s.clock)
			var m: float = p.dot(rd.street.dir)
			off += 1 if absf(_across(s, i)) > rd.street.width * 0.5 + 0.5 and absf(m - s.past[i]) > 26.0 else 0
			if s.going(i, s.clock).dot(rd.street.dir) * s.dir[i] < 4.0 or absf(m - s.past[i]) < 26.0:
				continue
			driving += 1
			wrong += 1 if _across(s, i) * s.dir[i] < 0.0 else 0
			for st: AmbientSim.Stop in rd.stops:
				if absf(st.at - m) < 5.0 and s._red(st, s.clock) > 0.0 and s._red(st, s.clock - 5.0) > 0.0:
					ran_red += 1
	assert_gt(driving, 3000, "traffic flows")
	assert_eq(wrong, 0, "on the right side of the road")
	assert_eq(off, 0, "and on the road")
	assert_lt(ran_red, driving / 200.0, "red lights are kept (%d of %d)" % [ran_red, driving])
	assert_lt(touching, 17, "no car is inside another: less than one pair of them at a time (%d in 17 looks)" % touching)
	assert_eq(s.killed + s.wreck_at.size(), 0, "nobody gets hurt")


func test_people_walk_in_crowds_on_the_sidewalks() -> void:
	var s: AmbientSim = _sim()
	for f: int in 300:
		s.step(0.1)
	var crowds: Dictionary[int, Array] = {}
	var on_it: int = 0
	var all: Array[int] = _living(s, false)
	for i: int in all:
		on_it += 1 if absf(absf(_across(s, i)) - net.roads[s.road[i]].street.width * 0.5 - cfg.sidewalk) < 1.5 else 0
		if not crowds.has(s.group[i]):
			crowds[s.group[i]] = []
		crowds[s.group[i]].append(s.spot(i, s.clock))
	assert_eq(all.size(), cfg.people)
	assert_gt(on_it, all.size() * 0.85, "the others are crossing a street (%d of %d on a sidewalk)" % [on_it, all.size()])
	assert_lt(crowds.size(), all.size() * 0.5, "most walk with others (%d crowds)" % crowds.size())
	var together: int = 0
	for c: Array in crowds.values():
		together += c.filter(func(p: Vector2) -> bool: return p.distance_to(c[0]) < 20.0).size()
	assert_gt(together, all.size() * 0.95, "a crowd takes the same turns and stays together")


func test_everybody_wakes_again_and_the_same_seed_gives_the_same_streets() -> void:
	var a: AmbientSim = _sim()
	var b: AmbientSim = _sim()
	for f: int in 150:
		if f == 50:
			a.dangers = [Vector3(0.0, -150.0, cfg.flee_radius)]
			b.dangers = a.dangers
		a.step(0.1)
		b.step(0.1)
	var lost: int = 0
	var apart: int = 0
	for i: int in a.count():
		apart += 1 if a.position(i) != b.position(i) or a.state[i] != b.state[i] else 0
		if a.state[i] != AmbientSim.State.GONE:
			lost += 1 if a.next[i] < a.clock - AmbientSim.SLOT or a.next[i] > a.clock + AmbientSim.SLOTS * AmbientSim.SLOT else 0
	assert_eq(apart, 0)
	assert_eq(lost, 0, "each one's next decision lies ahead, within the calendar")


func test_near_the_monster_everybody_runs_for_it() -> void:
	var s: AmbientSim = _sim()
	var remains := StreetRemains.new()
	add_child_autofree(remains)
	for f: int in 100:
		s.step(0.1)
	var beast := Vector2(0.0, -150.0)
	var far_before: Dictionary[int, float] = {}
	for i: int in s.count():
		if s.state[i] != AmbientSim.State.GONE and s.spot(i, s.clock).distance_to(beast) < 300.0:
			far_before[i] = s.spot(i, s.clock).distance_to(beast)
	s.dangers = [Vector3(beast.x, beast.y, cfg.flee_radius)]
	var wrong_side: Dictionary[int, bool] = {}
	var on_foot_in_the_road: Dictionary[int, bool] = {}
	var ran_over: int = 0
	var touching: int = 0
	var left: Vector3i = Vector3i.ZERO
	var printed: int = 0
	for f: int in 300:
		var stomp: Array[Vector4] = []
		if f % 10 == 0:
			stomp.append(Vector4(beast.x, beast.y, 9.0, 0.0))
		s.step(0.1, stomp)
		remains.take(s)
		printed += remains._printed.size()
		remains.pour(s.clock)
		VfxManager.gouts._probed_process(0.1)
		var now := Vector3i(remains.count(StreetRemains.Kind.WRECK), remains.count(StreetRemains.Kind.BODY), VfxManager.blood.count())
		if now.x < left.x or now.y < left.y or now.z < left.z:
			fail_test("something that lay there went away")
		left = now
		for r: PackedFloat32Array in s.new_dead:
			ran_over += 1 if r[8] == 0.0 else 0
		if f == 40:
			var fled: int = 0
			var further: int = 0
			for i: int in far_before:
				fled += 1 if s.state[i] != AmbientSim.State.MOVING else 0
				further += 1 if s.state[i] == AmbientSim.State.GONE or s.spot(i, s.clock).distance_to(beast) > far_before[i] else 0
			assert_gt(fled, far_before.size() * 0.95, "within 4 s nearly all of %d have noticed (%d)" % [far_before.size(), fled])
			assert_gt(further, far_before.size() * 0.75, "and most got away from it (%d)" % further)
		if f % 10 == 0:
			touching += _touching(s)
			for i: int in s.count():
				if s.state[i] == AmbientSim.State.FLEEING:
					var x: float = _across(s, i)
					if i < s.cars and s.going(i, s.clock).length() > 3.0 and (x * s.dir[i] < -1.0 or absf(x) > net.roads[s.road[i]].street.width * 0.5):
						wrong_side[i] = true
					elif i >= s.cars and absf(x) < net.roads[s.road[i]].street.width * 0.5 - 1.0:
						on_foot_in_the_road[i] = true
	assert_gt(wrong_side.size(), 100, "cars drive on the wrong side and over the sidewalk")
	assert_gt(on_foot_in_the_road.size(), 500, "people run on the road")
	assert_gt(ran_over, 10, "some drivers plough through them")
	assert_lt(ran_over, 400, "but not through everybody")
	assert_gt(s.wreck_at.size(), 10, "cars crash and are left standing")
	assert_lt(touching, 45, "and do not drive through each other (%d in 30 looks)" % touching)
	assert_eq(left.x, s.wreck_at.size(), "every wreck stays")
	assert_eq(left.y, s.killed, "everybody killed stays")
	assert_gte(left.z, s.killed, "and has bled")
	assert_gt(printed, 10, "tyres print the blood on (%d)" % printed)
	var g: BloodGouts = VfxManager.gouts
	assert_gt(g.poured, s.killed * StreetRemains.HOLDS * 0.5, "with the kaiju's blood system")
	assert_almost_eq(g.poured - g.airborne - g.on_mech - g.lost - VfxManager.flow.landed - VfxManager.flow.running - VfxManager.flow.pooled, 0.0, 0.01, "and none is lost")
	s.dangers = []
	s.centre = Vector2(300.0, 0.0)  # the player goes elsewhere
	for f: int in 350:
		s.step(0.1)
		remains.take(s)
	assert_eq(_living(s, true).filter(func(i: int) -> bool: return s.state[i] == AmbientSim.State.FLEEING).size(), 0, "calm again")
	assert_gte(VfxManager.blood.count(), left.z, "the blood is still there")
	assert_gte(remains.count(StreetRemains.Kind.BODY), left.y)
	assert_gte(remains.count(StreetRemains.Kind.WRECK), left.x)
	assert_gt(_living(s, true).size(), cfg.cars * 0.45, "and there is traffic again")


func test_two_that_meet_head_on_crash() -> void:
	var s := AmbientSim.new()
	s.setup(net, cfg, 5, 2, 0)
	var r: StreetPlan.Street = net.roads[s.road[0]].street
	for i: int in 2:
		s.dir[i] = 1.0 - 2.0 * i
		s._put(i, r.id, r.point(s.from[0].dot(r.dir) + 40.0 * i, 0.4 * i), s.clock)
	for i: int in 2:
		s.state[i] = AmbientSim.State.FLEEING
		s._leg(i, s.clock, r.dir * s.dir[i] * 14.0, 3.0)
	assert_eq(s.after[1], AmbientSim.Then.CRASH, "it sees that coming")
	var closest: float = INF
	var hard: float = 0.0
	for f: int in 250:
		s.step(0.02)
		var a: int = 0 if s.state[0] != AmbientSim.State.GONE else s.count()
		var b: int = 1 if s.state[1] != AmbientSim.State.GONE else s.count() + s._still.size() - 1
		closest = minf(closest, AmbientSim.between(s.pose(a, s.clock), s.half(a), s.pose(b, s.clock), s.half(b)).z)
		for c: Vector3 in s.crashes:
			hard = maxf(hard, c.z)
	assert_between(closest, -0.1, 0.2, "they touch, and no more than that")
	assert_gt(hard, 20.0, "at the speed of both")
	assert_eq(s.wreck_at.size(), 2, "and both are wrecks")


func test_the_crushed_stay_where_they_were() -> void:
	var s: AmbientSim = _sim()
	s.step(0.1)
	var i: int = _living(s, true)[3]
	var at: Vector2 = s.spot(i, s.clock)
	s.step(0.0, [Vector4(at.x, at.y, 3.0, 0.0)])
	assert_gt(s.new_wrecks.size(), 0)
	assert_lt(Vector2(s.new_wrecks[0][3], s.new_wrecks[0][11]).distance_to(at), 6.0)
	assert_almost_eq(s.new_wrecks[0][10], AmbientSim.FLAT, 0.01, "flat")
	assert_true(s.state[i] == AmbientSim.State.GONE or s.spot(i, s.clock).distance_to(at) > 6.0, "its slot is free for another car")


func test_a_blast_tears_limbs_off_and_they_stay() -> void:
	var rng := RandomNumberGenerator.new()
	assert_eq(StreetRemains.torn(0.0, rng), 0)
	var lost: Array[int] = [0, 0]  # at its edge, in its middle
	for k: int in 300:
		for h: int in 2:
			var off: int = StreetRemains.torn([0.2, 1.0][h], rng)
			assert_eq(off & 1, 0, "never the trunk")
			for limb: int in 4:
				assert_ne(off >> (2 + 2 * limb) & 3, 3, "an arm goes at the shoulder or at the elbow")
			lost[h] += int(off > 0)
	assert_gt(lost[1], floori(lost[0] * 1.5), "the nearer the more")
	var s: AmbientSim = _sim()
	s.step(0.1)
	var at: Vector2 = s.spot(_living(s, false)[3], s.clock)
	s.step(0.0, [Vector4(at.x, at.y, 14.0, 12.0)])
	assert_gt(s.new_dead.size(), 0)
	var ground := StaticBody3D.new()
	var box := CollisionShape3D.new()
	box.shape = WorldBoundaryShape3D.new()
	ground.collision_layer = Layers.WORLD
	ground.add_child(box)
	add_child_autofree(ground)
	var r := StreetRemains.new()
	add_child_autofree(r)
	await wait_physics_frames(2)
	r.take(s)
	assert_eq(r.count(StreetRemains.Kind.BODY), s.new_dead.size())
	for f: int in 40:
		r.pour(s.clock + 1.0)
	var limbs: int = 0
	for d: PackedFloat32Array in s.new_dead:
		for part: int in range(1, 10):
			limbs += roundi(d[10]) >> (4 + part) & 1
	assert_gt(limbs, 0)
	assert_eq(r.count(StreetRemains.Kind.LIMB), limbs, "all that is off them lies in the street")
	for b: StreetRemains.Block in r._blocks:
		for k: int in b.count if b.kind == StreetRemains.Kind.LIMB else 0:
			assert_almost_eq(b.data[k * 12 + 7], 0.0, 0.3, "on the ground")


func test_the_streets_are_drawn() -> void:
	var life := AmbientLife.new()
	add_child_autofree(life)
	life.setup(streets, cfg, 5, 0.3)
	for f: int in 20:
		await wait_process_frames(1)
	life.finish()
	var shown: int = 0
	for h: AmbientLife.Herd in life.herds:
		assert_eq(h.mm.visible_instance_count, h.count)
		shown += h.count
	var due: Dictionary = {}  # who comes back only a moment from now is not drawn yet
	for n: Array in life._next:
		if life._herd[n[0]] == 0:
			due[n[0]] = true
	assert_eq(shown + due.size(), _living(life.sim, true).size() + _living(life.sim, false).size(), "everybody about is in one of the four herds")
	assert_lte(life.herds[0].count, AmbientLife.NEAR_ROOM[0])
	for k: int in 2:  # the cars: one mesh for all the models
		var mesh: Mesh = life.herds[k].mm.mesh
		assert_lte(mesh.surface_get_array_len(0) / 3.0, AmbientLife.CAR_TRIANGLES[k] * 1.5)
		var cars := (mesh.surface_get_material(0) as ShaderMaterial).get_shader_parameter(&"cars") as ImageTexture
		assert_eq(cars.get_height(), Prop.CAR_VARIANTS * 3, "three rows a model")
	for k: int in 2:
		var mesh: Mesh = life.herds[2 + k].mm.mesh
		assert_lte(mesh.surface_get_array_index_len(0) / 3.0, [500.0, 120.0][k])
		var poses := (mesh.surface_get_material(0) as ShaderMaterial).get_shader_parameter(&"poses") as ImageTexture
		assert_eq(poses.get_height(), AmbientLife.POSES.size(), "a row per pose")
		var img: Image = poses.get_image()
		var tall: Array[float] = [0.0, 0.0]
		for x: int in img.get_width():
			tall[0] = maxf(tall[0], img.get_pixel(x, 0).g)
			tall[1] = maxf(tall[1], img.get_pixel(x, AmbientLife.POSES.find("down")).g)
		assert_almost_eq(tall[0], 1.75, 0.08, "standing 1.75 m")
		assert_lt(tall[1], 0.6, "the fallen lie")
	life.crush(life.to_global(life.sim.position(_living(life.sim, true)[0])), 3.0)
	await wait_process_frames(4)
	assert_gt(life.casualties().x, 0, "a crushed car is a wreck")
	assert_eq(life.remains.count(StreetRemains.Kind.WRECK), life.casualties().x)
