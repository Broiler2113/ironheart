extends GutTest
## Blast chunking (spec v2.9 10, "Blast damage"): blasts take the hide, then
## the flesh, never more; bit by bit, within a blast's cap, a part's cap a
## second and its share for good; they cut off no limb; what goes flies off as
## small bloody shreds that stay where they land; armor goes with the hide,
## and the banners tell it without a number; the same blasts take the same
## cells however the work is spread over frames.

const KAIJU: Array[String] = ["lizard", "naga", "tortoise", "fly"]

var cfg: BlastChunkingConfig = BlastChunkingConfig.get_config()


func before_each() -> void:
	VfxManager.clear()
	RunRng.start(1)


func after_each() -> void:
	GameState.city = null


func _shell(id: String, seed_of: int = 5) -> ShellDamage:
	return ShellDamage.new(load(SurfaceShell.PATH % id) as SurfaceShell, seed_of)


func _gone(s: ShellDamage) -> int:
	var n: int = 0
	for l: int in s.layer:
		n += l
	return n


## `n` blasts of `damage` all over it, `each` s apart from `from` s on; the pieces.
func _bombard(s: ShellDamage, n: int, damage: float, most: int, each: float, from: float = 0.0) -> Array[ShellDamage.Piece]:
	var out: Array[ShellDamage.Piece] = []
	for i: int in n:
		var c: int = (i * 7919 + 13) % s.shell.count()
		out.append_array(s.blast(s.shell.at[c] + s.shell.out[c], 10.0, damage, most, from + i * each))
	return out


func _block(size: Vector3, at: Vector3) -> void:
	var b := StaticBody3D.new()
	b.collision_layer = Layers.WORLD
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	cs.shape = box
	b.add_child(cs)
	b.position = at
	add_child_autofree(b)


func _monster() -> Monster:
	_block(Vector3(800.0, 2.0, 800.0), Vector3.DOWN)
	var city: City = autofree(City.new()) as City  # never in the tree: only its debris is used
	city.debris = DebrisPool.new()
	add_child_autofree(city.debris)
	city.debris.setup(60, load("res://data/city/city_layout.tres") as CityLayout)
	GameState.city = city
	var m := Monster.new()
	m.debris_parent = city.debris
	add_child_autofree(m)
	m.ai.frozen = true
	watch_signals(Events)
	return m


func _bomb(m: Monster, part: StringName, damage: float, radius: float = 10.0) -> int:
	var hb: Area3D = m.body.hitboxes[part][0]
	var info := DamageInfo.make(damage, DamageInfo.Type.EXPLOSIVE, hb.global_position + m.global_basis.z * 3.0, -m.global_basis.z, null)
	info.radius = radius
	return Combat.hit(hb, info)


func test_blasts_take_hide_and_flesh_and_never_what_is_under_them() -> void:
	for id: String in KAIJU:
		var s: ShellDamage = _shell(id)
		_bombard(s, 400, 900.0, 250, 1.0)
		var deepest: int = 0
		for c: int in s.shell.count():
			deepest = maxi(deepest, s.layer[c])
			if s.layer[c] > s.shell.layers(c):
				fail_test("%s: cell %d lost %d of its %d layers" % [id, c, s.layer[c], s.shell.layers(c)])
		assert_eq(deepest, 2, "%s: down to the floor, no further" % id)
		for p: int in MonsterBody.PARTS.size():
			assert_lte(s.share(0, p), cfg.skin_share, "%s keeps hide on its %s" % [id, MonsterBody.PARTS[p]])
			assert_lte(s.share(1, p), cfg.flesh_share, "%s keeps flesh on its %s" % [id, MonsterBody.PARTS[p]])
	var code: String = FileAccess.get_file_as_string("res://scripts/monster/shell_damage.gd").to_lower()
	var deeper := RegEx.create_from_string("\\b(bones?|organs?|sever\\w*|hp|kill\\w*)\\b")
	assert_null(deeper.search(code), "blast code knows nothing of what lies deeper")


func test_bit_by_bit() -> void:
	for tier: int in 3:
		var s: ShellDamage = _shell("lizard")
		var before: int = 0
		for i: int in 12:
			_bombard(s, 1, 5000.0, cfg.tier_cells[tier], 0.0, i * 2.0)
			assert_lte(_gone(s) - before, cfg.tier_cells[tier], "one blast of tier %d" % (tier + 1))
			before = _gone(s)
	var worn: ShellDamage = _shell("lizard")
	var c: int = worn.shell.part.find(0)
	for i: int in 40:  # all at one spot within a second
		worn.blast(worn.shell.at[c] + worn.shell.out[c], 14.0, 3000.0, 250, 0.5)
	for p: int in MonsterBody.PARTS.size():
		assert_lte(worn.lost[0][p] + worn.lost[1][p], cfg.part_per_second, "no part loses more than its cap in a second")
	var weak: ShellDamage = _shell("lizard")
	assert_eq(weak.blast(weak.shell.at[c] + weak.shell.out[c], 7.0, 12.0, 12, 0.0).size(), 0, "a pinprick takes nothing off")
	var n: int = 0
	while _gone(weak) == 0 and n < 40:
		n += 1
		weak.blast(weak.shell.at[c] + weak.shell.out[c], 7.0, 12.0, 12, float(n))
	assert_between(n, 1, 20, "but it adds up")


func test_what_goes_goes_in_patches_of_one_to_six_neighbours() -> void:
	var s: ShellDamage = _shell("tortoise")
	var sizes: Dictionary = {}
	for p: ShellDamage.Piece in _bombard(s, 60, 700.0, 250, 1.0):
		sizes[p.cells.size()] = int(sizes.get(p.cells.size(), 0)) + 1
		assert_gt(p.area, 0.0)
		assert_almost_eq(p.out.length(), 1.0, 0.01)
		assert_gt(p.out.dot(s.shell.out[p.cells[0]]), -0.5, "out of the body")
	assert_eq(sizes.keys().max(), 6)
	assert_eq(sizes.keys().min(), 1)
	assert_gte(sizes.size(), 5, "of all sizes (%s)" % sizes)


func test_the_same_blasts_take_the_same_cells() -> void:
	var a: ShellDamage = _shell("fly", 9)
	var b: ShellDamage = _shell("fly", 9)
	_bombard(a, 30, 300.0, 60, 0.7)
	for i: int in 30:  # ticks between them, as when the work is spread over frames
		var c: int = (i * 7919 + 13) % b.shell.count()
		b.blast(b.shell.at[c] + b.shell.out[c], 10.0, 300.0, 60, i * 0.7)
		b.tick(0.05 * (i % 4))
	assert_eq(a.layer, b.layer)
	assert_ne(_shell("fly", 10)._hard, a._hard, "another kaiju is tough in other places")


## The hitboxes stand off the hide; the small blasts of three rockets must still reach it.
func test_a_rocket_goes_off_on_the_skin() -> void:
	var m: Monster = _monster()
	await wait_physics_frames(2)
	for part: StringName in [&"core", &"head", &"left_arm", &"right_leg"]:
		var aim: Vector3 = m.part_node(part).global_position
		var from: Vector3 = aim - m.global_basis.z * 80.0
		var q := PhysicsRayQueryParameters3D.create(from, aim - (from - aim), Layers.MONSTER_HITBOX)
		q.collide_with_areas = true
		var hit: Dictionary = m.get_world_3d().direct_space_state.intersect_ray(q)
		var info := DamageInfo.make(60.0, DamageInfo.Type.EXPLOSIVE, hit["position"] as Vector3, (aim - from).normalized(), null)
		info.radius = 7.0
		var before: int = _gone(m.body.shell)
		for i: int in 3:
			info.position = hit["position"]
			Combat.hit(hit["collider"] as Object, info)
		await wait_physics_frames(3)
		assert_gt(_gone(m.body.shell), before, "a hit on the %s tears something off" % part)


func test_no_blast_is_dropped_and_none_cuts_a_limb_off() -> void:
	var m: Monster = _monster()
	await wait_physics_frames(2)
	m.model.hp[&"left_arm"] = 1e6  # only its life's end may cut it off
	for i: int in 30:
		_bomb(m, &"left_arm", 300.0)
	assert_eq(m.body.shell.waiting.size(), 30, "they wait their turn")
	await wait_until(func() -> bool: return m.body.shell.waiting.is_empty(), 5.0)
	assert_true(m.body.shell.waiting.is_empty())
	assert_false(m.model.severed[&"left_arm"])
	assert_gt(_gone(m.body.shell), 60)


func test_stripped_armor_is_gone_and_the_banners_say_so_without_a_number() -> void:
	var m: Monster = _monster()
	await wait_physics_frames(2)
	var hb: Area3D = m.body.hitboxes[&"left_arm"][0]
	m.model.hp[&"left_arm"] = 1e6
	var shot := func() -> float:
		var hp: float = m.model.hp[&"left_arm"]
		var info := DamageInfo.make(50.0, DamageInfo.Type.KINETIC, hb.global_position + m.global_basis.z * 3.0, -m.global_basis.z, null)
		Combat.hit(hb, info)
		return hp - float(m.model.hp[&"left_arm"])
	var whole: float = shot.call()
	for i: int in 14:
		_bomb(m, &"left_arm", 700.0, 16.0)
		await wait_physics_frames(20)
	m.model.hp[&"left_arm"] = 1e6
	assert_gt(float(shot.call()), whole * 1.1, "bare flesh takes more")
	var told: Array = []
	for i: int in get_signal_emit_count(Events, "condition_event"):
		told.append(get_signal_parameters(Events, "condition_event", i).slice(0, 2))
	for id: StringName in [&"ARMOR_STRIPPED", &"FLESH_EXPOSED"]:
		assert_eq(told.count([id, m.stats.part_name(&"left_arm")]), 1, "%s once a part" % id)
	var digits := RegEx.create_from_string("\\d")
	for e: ConditionEvent in (load("res://data/ui/condition_events.tres") as ConditionEventBank).events:
		assert_null(digits.search(e.banner_text + e.secondary_label), e.banner_text)


func test_small_shreds_fly_off_bleed_and_stay() -> void:
	var m: Monster = _monster()
	await wait_physics_frames(2)
	var pool: DebrisPool = (GameState.city as City).debris
	var held: float = m.blood.left
	_block(Vector3(600.0, 400.0, 4.0), m.global_basis.z * 60.0 + Vector3.UP * 200.0)  # a wall they fly against
	_bomb(m, &"core", 900.0, 14.0)
	await wait_physics_frames(3)
	await wait_until(func() -> bool: return m._torn.is_empty(), 2.0)  # a few a frame
	var made: int = pool.registry.created
	assert_between(made, 40, cfg.shreds_most, "a shower of them")
	assert_eq(pool.registry.active, made)
	assert_eq(pool.shreds.flying(), made)
	assert_eq(pool.active_count(), 0, "none needs a body")
	assert_lt(m.blood.left, held, "the blood that flies with them is the kaiju's own")
	await wait_until(func() -> bool: return pool.registry.active == 0, 25.0)
	assert_eq(pool.registry.baked, made, "every one lies there for good")
	var longest: float = 0.0
	var spread: float = 0.0
	for c: DebrisRegistry.Cell in pool.registry.cells.values():
		for l: DebrisRegistry.Lot in c.lots:
			assert_true(l.small.is_empty() or pool.looks[l.look].soft, "as flesh, not as rubble")
			for i: int in DebrisRegistry.count(l.small):
				var xf: Transform3D = DebrisRegistry.record_xf(l.small, i)
				longest = maxf(longest, DebrisRegistry.size_of(xf.basis))
				spread = maxf(spread, Vector2(xf.origin.x, xf.origin.z).distance_to(Vector2(m.global_position.x, m.global_position.z)))
				assert_between(xf.origin.y, -0.1, 1.5, "on the ground")
				assert_lt(xf.origin.dot(m.global_basis.z), 60.0, "on this side of the wall")
	assert_lt(longest, 1.5, "none as big as a plate")
	assert_gt(spread, 20.0, "and thrown wide")


func test_a_corpse_can_still_be_blown_to_pieces() -> void:
	var m: Monster = _monster()
	await wait_physics_frames(2)
	m._die()
	_bomb(m, &"core", 900.0, 14.0)
	await wait_physics_frames(3)
	assert_gt(_gone(m.body.shell), 10)
