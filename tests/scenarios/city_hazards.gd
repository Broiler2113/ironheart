extends Scenario
## M7: the city as a weapon. The tallest building collapsing on the monster
## damages and staggers it. One shot fuel tank blows up the whole gas
## station in a chain, starts fires and hurts the monster standing nearby.
## A blown transformer chains through the substation and blacks out the
## districts it fed (UtilityGraph); districts out of its range stay lit.
## Smoke from the blasts slows lock-on through it; thick smoke stops it.

var staggers: int = 0
var blasts: Dictionary = {}  ## hazard kind -> explosions
var blackouts: int = 0


func run() -> void:
	timeout_sec = 120.0
	var monster: Monster = arena.monster
	var city: City = arena.city
	monster.ai.frozen = true
	Events.monster_staggered.connect(func(_c: bool) -> void: staggers += 1)
	Events.hazard_triggered.connect(func(k: StringName, _p: Vector3) -> void: blasts[k] = int(blasts.get(k, 0)) + 1)
	Events.power_failure.connect(func(_p: Vector3, _r: float) -> void: blackouts += 1)

	var tower: Building = city.tallest()
	monster.global_position = tower.global_position
	await get_tree().physics_frame
	var hp: float = monster.model.overall_health()
	for i: int in tower.grid.size():
		if tower.grid.coords(i).y == 0 and tower.grid.is_alive(i):
			_hit(tower, tower.to_global(tower.grid.center(i)))
	var t: float = 0.0
	while t < 12.0 and not (tower.destroyed and not tower.is_busy()):
		await get_tree().physics_frame
		t += get_physics_process_delta_time()
	check(tower.destroyed, "the tallest building came down on the monster")
	check(monster.model.overall_health() < hp, "the collapse damaged it (%.0f%% -> %.0f%%)" % [hp * 100.0, monster.model.overall_health() * 100.0])
	check(staggers >= 1, "and staggered it (%d)" % staggers)

	var tanks: Array[Prop] = _props(city, PropStats.Kind.FUEL_TANK)
	var pumps: Array[Prop] = _props(city, PropStats.Kind.PUMP)
	check(tanks.size() == 3 and pumps.size() == 4, "the gas station has 3 tanks and 4 pumps")
	var station: Vector3 = tanks[1].global_position
	monster.global_position = station + Vector3(0.0, 0.0, 20.0)
	await wait(0.5)
	hp = monster.model.overall_health()
	_hit(tanks[0], tanks[0].global_position + Vector3.UP)
	await wait(3.0)
	check(_all_broken(tanks) and _all_broken(pumps), "one shot tank blew up every tank and pump")
	check(int(blasts.get(&"fuel_tank", 0)) == 3 and int(blasts.get(&"pump", 0)) == 4, "a chain of 7 explosions %s" % [blasts])
	check(_fires_near(city, station, 30.0) > 0, "the station is burning (%d fires)" % _fires_near(city, station, 30.0))
	check(monster.model.overall_health() < hp, "the monster nearby was hurt (%.0f%% -> %.0f%%)" % [hp * 100.0, monster.model.overall_health() * 100.0])

	var trs: Array[Prop] = _props(city, PropStats.Kind.TRANSFORMER)
	check(trs.size() == 3, "the substation has 3 transformers")
	_hit(trs[0], trs[0].global_position + Vector3.UP)
	await wait(2.0)
	check(_all_broken(trs) and int(blasts.get(&"transformer", 0)) == 3, "one blown transformer took out the substation")
	check(blackouts >= 1, "a power failure was announced")
	var at: Vector3 = trs[1].global_position
	var r: float = trs[1].stats.blackout_radius * 0.9
	var near: int = 0
	var lit: int = 0
	for b: Building in city.buildings:
		if Vector2(b.global_position.x - at.x, b.global_position.z - at.z).length() < r:
			near += 1
			lit += int(b.lights)
	for p: Prop in city.props:
		if p.stats.kind == PropStats.Kind.LAMP and p.global_position.distance_to(at) < r:
			near += 1
			lit += int(p.lit)
	check(near > 0 and lit == 0, "the lights around it went out (%d of %d still lit)" % [lit, near])
	var far: int = 0
	var far_lit: int = 0
	for b: Building in city.buildings:
		if Vector2(b.global_position.x - at.x, b.global_position.z - at.z).length() > city.layout.substation_range + city.layout.block_size:
			far += 1
			far_lit += int(b.lights)
	check(far == 0 or far_lit == far, "districts beyond the substation's reach stay lit (%d of %d)" % [far_lit, far])

	var mech: Mech = arena.mech
	mech.global_position = station + Vector3(-40.0, 0.0, -10.0)
	monster.global_position = station + Vector3(40.0, 0.0, 10.0)
	await get_tree().physics_frame
	var base: float = mech.integrity.lock_time_mult()
	check(city.smoke_between(mech.global_position, monster.global_position) > 0.0 and mech.lock_time_mult() > base,
		"smoke over the station slows the lock (x%.2f -> x%.2f)" % [base, mech.lock_time_mult()])
	for k: int in 17:
		var p: Vector3 = mech.global_position.lerp(monster.global_position, float(k) / 16.0)
		for o: float in [-12.0, 0.0, 12.0]:
			city.smoke.add(Vector2(p.x, p.z + o), 1.0)
	check(not mech.lock_enabled(), "thick smoke blocks the lock (%.0f density-m)" % city.smoke_between(mech.global_position, monster.global_position))


func _hit(target: Object, at: Vector3) -> void:
	Combat.hit(target, DamageInfo.make(1.0e6, DamageInfo.Type.EXPLOSIVE, at, Vector3.FORWARD, null))


func _props(city: City, kind: int) -> Array[Prop]:
	return city.props.filter(func(p: Prop) -> bool: return p.stats.kind == kind)


func _all_broken(list: Array[Prop]) -> bool:
	return list.all(func(p: Prop) -> bool: return p.broken)


func _fires_near(city: City, at: Vector3, radius: float) -> int:
	var n: int = 0
	for c: Node in city.get_children():
		if c is Fire and not c.is_queued_for_deletion() and Vector2((c as Fire).global_position.x - at.x, (c as Fire).global_position.z - at.z).length() < radius:
			n += 1
	return n
