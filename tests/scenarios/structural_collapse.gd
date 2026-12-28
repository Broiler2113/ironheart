extends Scenario
## Spec v2.3 6.8 in the arena: a concrete block losing its ground columns
## from one side fails progressively (columns break under the moved load over
## several passes, in order) and its upper floors topple about what still
## stands; its chunks hang from rebar and snap; hard landings fracture
## debris. A panel shot out of a glass tower bursts its neighbours in a
## cascade. Fire under a steel tower weakens it into a late collapse. The
## work queues never run over their budget by more than one job, and no
## job takes the whole simulation budget.

var budgets: PerfBudgets = PerfBudgets.get_budgets()


func run() -> void:
	timeout_sec = 240.0
	arena.monster.ai.frozen = true
	GameState.god_mode = true
	WorkScheduler.reset_peaks()
	var city: City = arena.city
	var block: Building = _pick(city, &"reinforced_concrete", 5)
	check(block != null, "a concrete block of 5+ floors")
	if block == null:
		return
	print("block: %s" % block.debug_line())
	var g: BuildingGrid = block.grid
	var cols: Array[int] = []
	for i: int in g.size():
		if g.type[i] == BuildingGrid.Cell.COLUMN and g.coords(i).y == 0:
			cols.append(i)
	cols.sort_custom(func(a: int, b: int) -> bool: return g.coords(a).x > g.coords(b).x)  # one side first
	var passes: Array[int] = []  # failed_columns after each pass that changed it
	var t: float = 0.0
	var k: int = 0
	var last: int = 0
	while t < 40.0 and (block.failed_columns == 0 or block.is_busy()):
		if k < cols.size() and block.failed_columns == 0 and fmod(t, 0.6) < 1.0 / 60.0:
			_shoot(block, cols[k])
			k += 1
		await get_tree().physics_frame
		t += 1.0 / 60.0
		if block.failed_columns != last:
			last = block.failed_columns
			passes.append(last)
	print("shot %d of %d ground columns; %d failed under load over %d passes, %d sections toppled; hangs %d snapped, %d fractured" % [
		k, cols.size(), block.failed_columns, passes.size(), block.toppled, city.debris.rebar_snaps, city.debris.fractured])
	check(block.failed_columns > 0, "columns failed under the moved load (%d)" % block.failed_columns)
	check(passes.size() >= 2, "the failure spread over several passes %s" % [passes])
	check(block.toppled > 0, "upper floors toppled about what still stood (%d)" % block.toppled)
	var torn: Building = _pick(city, &"reinforced_concrete", 5)
	if torn == null:
		torn = block
	for i: int in range(torn.grid.size() - 1, -1, -1):  # the rebar holds one in three: until it does
		if city.debris.hanging_count() + city.debris.rebar_snaps > 0:
			break
		if torn.grid.is_alive(i):
			_shoot(torn, i)
			await wait(0.1)
	await wait(torn.layout.rebar_hold_max + 0.5)
	check(city.debris.rebar_snaps > 0, "chunks hung from rebar, then snapped (%d)" % city.debris.rebar_snaps)
	var broke: int = city.debris.fractured
	city.debris.spawn(block.global_position + Vector3.UP * 40.0, Vector3(3.0, 2.0, 2.5), Vector3.DOWN * 10.0, Color.WHITE)
	await wait(4.0)
	check(city.debris.fractured > broke, "a big lump breaks where it lands hard (%d)" % (city.debris.fractured - broke))

	var steel: Building = _pick(city, &"steel_frame", 4)
	check(steel != null, "a steel tower")
	if steel:
		var lost: int = steel.grid.alive_count
		for step: int in 20:  # two minutes of fire under it, in 6 s steps
			steel.burn(steel.global_position, maxf(steel.footprint_size().x, steel.footprint_size().y), 6.0)
			await wait(0.4)
		await wait(4.0)
		check(steel.failed_columns > 0 and steel.grid.alive_count < lost, "fire weakened the steel tower into a late collapse (%d columns)" % steel.failed_columns)
	var glass: Building = _pick(city, &"steel_frame", 4, true)
	check(glass != null, "a glass tower")
	if glass:
		var panel: int = -1
		for i: int in glass.grid.size():
			var c: Vector3i = glass.grid.coords(i)
			if glass.grid.type[i] == BuildingGrid.Cell.WALL and c.y == 2 and glass.grid.is_alive(i):
				panel = i
				break
		var before: int = glass.burst_count()
		_shoot(glass, panel)
		await wait(1.0)
		check(glass.burst_count() >= before + 4, "a broken panel bursts its neighbours (%d)" % (glass.burst_count() - before))

	for q: StringName in [&"integrity", &"detach", &"colliders", &"rubble"]:
		var p: int = int(WorkScheduler.peak.get(q, 0))
		var job: int = int(WorkScheduler.job_peak.get(q, 0))
		var budget: int = int(WorkScheduler.budget_ms(q) * 1000.0)
		print("queue %s: worst frame %.2f ms, worst job %.2f ms, budget %.2f ms" % [q, p / 1000.0, job / 1000.0, budget / 1000.0])
		check(p <= budget + job, "%s stays within its budget plus one job" % q)
		check(WorkScheduler.jobs_fit(q), "%s jobs fit the simulation budget (%d of %d over, worst %.2f ms)" % [
			q, int(WorkScheduler.slow.get(q, 0)), int(WorkScheduler.jobs.get(q, 0)), job / 1000.0])
	var reg: DebrisRegistry = city.debris.registry
	check(reg.created == reg.active + reg.frozen + reg.baked, "no debris deleted")


## The tallest building of `structure`, `floors`+ high (a glass facade with all its panes if asked).
func _pick(city: City, structure: StringName, floors: int, glass: bool = false) -> Building:
	var best: Building = null
	for b: Building in city.buildings:
		if b.structure == null or b.structure.id != structure or b.grid.ny < floors or b.is_busy() or b.intact_fraction() < 0.99:
			continue
		if glass and (not b.facade.cascade or b.burst_count() > 0):  # a collapse's shockwave bursts every pane near it
			continue
		if best == null or b.height() > best.height():
			best = b
	return best


func _shoot(b: Building, i: int) -> void:
	Combat.hit(b, DamageInfo.make(1.0e6, DamageInfo.Type.EXPLOSIVE, b.to_global(b.grid.center(i)), Vector3.FORWARD, null))
