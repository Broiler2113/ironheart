extends Scenario
## Spec v2.3 6.3 / 6.5 set pieces in the arena: a highway span loses its
## pier, sags and drops, hinging where it tore from the deck that stands; a
## fuel tank's blast chains through its neighbours, spills burning fuel and
## leaves a crater; a fire chars the props in it and burns a tree through;
## the landmark comes down in runtime Voronoi shards, a few a frame, that
## freeze where they rest and hand their body slots back.


func run() -> void:
	timeout_sec = 240.0
	arena.monster.ai.frozen = true
	GameState.god_mode = true
	var city: City = arena.city
	WorkScheduler.reset_peaks()

	# A span.
	var hw: Building = null
	for b: Building in city.buildings:
		if b.archetype.kind == BuildingArchetype.Kind.ELEVATED:
			hw = b
	check(hw != null, "an elevated highway")
	if hw:
		var g: BuildingGrid = hw.grid
		var piers: Array[int] = []
		for i: int in g.size():
			if g.coords(i).y == 0 and g.is_alive(i):
				piers.append(i)
		piers.sort_custom(func(a: int, b: int) -> bool: return g.coords(a).x > g.coords(b).x)
		var before: int = g.alive_count
		var deck: int = _deck(g)
		for i: int in piers.slice(0, 2):  # the end piers (the road runs along local x): the end span hangs off the rest
			_shoot(hw, i)
		var sagged: bool = false
		for f: int in 600:
			await get_tree().physics_frame
			sagged = sagged or hw.max_sag() > 0.2
			if f > 60 and not hw.is_busy():
				break
		print("highway: %d of %d cells left, deck %d of %d, %d sections toppled" % [g.alive_count, before, _deck(g), deck, hw.toppled])
		check(_deck(g) < deck, "a span dropped (deck %d -> %d)" % [deck, _deck(g)])
		check(hw.toppled > 0, "it hinged where it tore from the deck (%d)" % hw.toppled)
		check(g.alive_count > before >> 1, "the rest of the deck stands")
		check(sagged, "the span sagged before it let go")

	# A tank farm.
	var tank: Prop = null
	for h: Prop in city.prop_field.hazards:
		if h.stats.kind == PropStats.Kind.FUEL_TANK and not h.broken:
			tank = h
			break
	check(tank != null, "a fuel tank")
	if tank:
		var near: Array[Prop] = []
		for h: Prop in city.prop_field.hazards:
			if h != tank and not h.broken and h.global_position.distance_to(tank.global_position) < tank.stats.blast_radius * 0.8:
				near.append(h)
		var fires: int = city.fire_count()
		tank.detonate()
		await wait(4.0)
		var chained: int = near.filter(func(h: Prop) -> bool: return h.broken).size()
		print("tank: %d of %d neighbours chained, fires %d -> %d, craters %d" % [chained, near.size(), fires, city.fire_count(), city.debris.craters])
		check(near.is_empty() or chained > 0, "the blast chained (%d of %d)" % [chained, near.size()])
		check(city.fire_count() > fires, "the spill burns")
		check(city.debris.craters > 0, "a crater")

	# A fire under trees.
	var tree: Prop = null
	for p: Prop in city.prop_field.in_ring(arena.mech.global_position, 0.0, 400.0):
		if p.stats.kind == PropStats.Kind.TREE and not p.broken:
			tree = p
			break
	check(tree != null, "a standing tree")
	if tree:
		city.start_fire(tree.global_position, 8.0, 20.0)
		await wait(3.0)
		check(tree.charred and tree.broken, "the tree charred and burned through")

	# The landmark.
	var lm: Building = null
	for b: Building in city.buildings:
		if b.archetype.hero_shards > 0:
			lm = b
	check(lm != null, "a hero landmark")
	if lm:
		# Earlier set pieces' debris settles first (frozen pieces free their
		# bodies), so the cap can take the shards.
		var settle: float = 20.0
		while city.debris.active_count() + city.debris.reserved + HeroShatter.MIN_SHARDS > city.debris.cap and settle > 0.0:
			await wait(0.25)
			settle -= 0.25
		var g: BuildingGrid = lm.grid
		for i: int in g.size():
			if g.coords(i).y == 0 and g.type[i] == BuildingGrid.Cell.COLUMN:
				_shoot(lm, i)
		var shards: int = 0
		var awake_peak: int = 0
		var cap: int = 0  # the governor moves it
		for f: int in 60 * 60:
			await get_tree().physics_frame
			for c: Node in city.get_children():
				if c is HeroShatter:
					shards = maxi(shards, (c as HeroShatter).shards.size())
			cap = maxi(cap, city.debris.cap)
			awake_peak = maxi(awake_peak, city.debris.active_count() + city.debris.reserved)
			if f > 600 and not lm.is_busy() and HeroShatter.busy == null and city.debris.reserved == 0:
				break
		print("landmark: %s; %d shards, pool peak %d / %d, reserved now %d" % [lm.debug_line(), shards, awake_peak, cap, city.debris.reserved])
		check(shards >= HeroShatter.MIN_SHARDS, "it shattered at runtime (%d shards; as many as the body cap frees)" % shards)
		check(awake_peak <= cap, "shards share the body cap")
		check(city.debris.reserved == 0, "every shard froze where it rests")

	var job: int = int(WorkScheduler.job_peak.get(&"detach", 0))
	check(WorkScheduler.jobs_fit(&"detach"), "detach jobs fit the simulation budget (%d of %d over, worst %.2f ms)" % [
		int(WorkScheduler.slow.get(&"detach", 0)), int(WorkScheduler.jobs.get(&"detach", 0)), job / 1000.0])
	var reg: DebrisRegistry = city.debris.registry
	check(reg.created == reg.active + reg.frozen + reg.baked, "no debris deleted")


func _deck(g: BuildingGrid) -> int:
	var n: int = 0
	for i: int in g.size():
		if g.coords(i).y == g.ny - 1 and g.is_alive(i):
			n += 1
	return n


func _shoot(b: Building, i: int) -> void:
	Combat.hit(b, DamageInfo.make(1.0e6, DamageInfo.Type.EXPLOSIVE, b.to_global(b.grid.center(i)), Vector3.FORWARD, null))
