class_name ApexDirector
extends Node
## An apex fight's set pieces (spec v2 11.5). The arena adds it when the
## monster is an ApexDef's: Control's intro line when the fight starts,
## then at each phase change the def's comms line and set piece. quake:
## buildings around the monster lose their ground floors; firestorm:
## fires ring the mech; barrage: smoke marks spots around the mech, then
## rocks land there; emp: the mech loses its signal for a moment.

var def: ApexDef = null
var monster: Monster = null
var city: City = null
## Set pieces run so far (tests read it).
var fired: Array[StringName] = []

var _rng := RandomNumberGenerator.new()
var _rocks: Array[Vector3] = []
var _rock_left: float = -1.0


func setup(p_def: ApexDef, p_monster: Monster, p_city: City) -> void:
	def = p_def
	monster = p_monster
	city = p_city
	_rng.seed = RunRng.derive(&"combat")
	Events.phase_changed.connect(_on_phase)
	Events.fight_started.connect(func() -> void:
		if def.intro_line != "":
			Comms.say(&"apex", {"text": def.intro_line}))


func _physics_process(delta: float) -> void:
	var probe_t0: int = PerfProbe.start()
	_probed_physics_process(delta)
	PerfProbe.stop(&"apex_director.physics_process", probe_t0)


func _probed_physics_process(delta: float) -> void:
	if _rock_left < 0.0:
		return
	_rock_left -= delta
	if _rock_left < 0.0:
		var space: PhysicsDirectSpaceState3D = monster.get_world_3d().direct_space_state
		for p: Vector3 in _rocks:
			Combat.explode(space, p, def.rock_radius, DamageInfo.make(def.rock_damage, DamageInfo.Type.EXPLOSIVE, p + Vector3.UP * 30.0,
				Vector3.DOWN, monster), Layers.MECH_HITBOX | Layers.BUILDINGS | Layers.PROPS)
			VfxManager.spawn(&"explosion_large", p, Vector3.UP, 1.5)
		AudioManager.play_3d(&"building_collapse", _rocks[0])
		_rocks.clear()


func _on_phase(_old: int, phase: int) -> void:
	var i: int = phase - 2
	if i < 0 or i >= def.set_pieces.size() or monster.dead:
		return
	if i < def.phase_lines.size():
		Comms.say(&"apex", {"text": def.phase_lines[i]})
	run(def.set_pieces[i])


func run(piece: StringName) -> void:
	fired.append(piece)
	var mech := GameState.mech as Mech
	match piece:
		&"quake":
			_quake()
		&"firestorm":
			for k: int in def.fires:
				var a: float = TAU * float(k) / float(def.fires) + _rng.randf() * 0.3
				city.start_fire(mech.global_position + Vector3(cos(a), 0.0, sin(a)) * def.fire_ring, 8.0, 60.0)
			Events.camera_trauma.emit(0.4, monster.global_position)
		&"barrage":
			for k: int in def.rocks:
				var a: float = _rng.randf() * TAU
				var p: Vector3 = mech.global_position + Vector3(cos(a), 0.0, sin(a)) * _rng.randf_range(def.rock_range.x, def.rock_range.y)
				_rocks.append(Vector3(p.x, 0.0, p.z))
				VfxManager.attach(&"smoke_column", city, _rocks.back() + Vector3.UP * 4.0, Vector3.UP, def.rock_warning + 1.0)
			_rock_left = def.rock_warning
			AudioManager.play_3d(&"distant_boom", monster.global_position)
		&"emp":
			mech.emp(def.emp_time, monster.global_position)
			VfxManager.spawn(&"electric_arcs", monster.global_position + Vector3.UP * 20.0, Vector3.UP, 4.0)


## The ground floors of the nearest standing buildings give way.
func _quake() -> void:
	var near: Array[Building] = city.buildings.filter(func(b: Building) -> bool:
		return not b.destroyed and b.global_position.distance_to(monster.global_position) < def.quake_range)
	near.sort_custom(func(a: Building, b: Building) -> bool:
		return a.global_position.distance_to(monster.global_position) < b.global_position.distance_to(monster.global_position))
	for b: Building in near.slice(0, def.quake_buildings):
		var g: BuildingGrid = b.grid
		for z: int in g.nz:
			for x: int in g.nx:
				var i: int = g.idx(x, 0, z)
				if g.is_alive(i):
					Combat.hit(b, DamageInfo.make(1.0e6, DamageInfo.Type.KINETIC, b.to_global(g.center(i)), Vector3.DOWN, monster))
	Events.camera_trauma.emit(1.0, monster.global_position)
	VfxManager.spawn(&"dust_cloud", monster.global_position, Vector3.UP, 4.0)
	AudioManager.play_3d(&"building_collapse", monster.global_position)
