class_name MissionTracker
extends Node3D
## A run mission in the arena (spec v2 5.4): the site's beacon and its
## ring, the monster sent toward the site, MissionObjective stepped each
## physics frame of the fight (its win or loss ends the fight), the HUD
## line, and the bonus objective judged at the end.

const COLORS: Dictionary = {
	MissionDef.Kind.DEFEND: Color(1.0, 0.7, 0.2),
	MissionDef.Kind.EVACUATION: Color(0.3, 1.0, 0.5),
	MissionDef.Kind.INTERCEPT: Color(1.0, 0.3, 0.25),
	MissionDef.Kind.RAID_DEFENCE: Color(1.0, 0.55, 0.15),
}
const STEEL: String = "res://data/art/materials/master_metal_painted.tres"
const MARKER_GAP: float = 12.0  ## m between the markers round the site

var objective: MissionObjective = null
var beacon: Node3D = null
var bonus: StringName = &""
var ambush_pending: bool = false
var ambush_triggered: bool = false
var _arena: Arena = null
var _charges: int = 0
var _ambush_timer: float = 0.0
var _node: RunMap.MapNode = null


func setup(a: Arena, def: MissionDef, p_bonus: StringName, p_node: RunMap.MapNode = null) -> void:
	_arena = a
	_node = p_node
	objective = MissionObjective.new(def)
	bonus = p_bonus
	_charges = a.mech.integrity.charges
	GameState.mission = self
	if COLORS.has(def.kind):
		position = def.site
		_build_beacon(COLORS[def.kind] as Color, def.radius)
		if a.monster != null:
			a.monster.ai.goal = def.site
			a.monster.ai.goal_engage = def.engage_range
		for em: Node3D in GameState.enemy_mechs:
			var m := em as Mech
			if m and m.controller is EnemyMechAI:
				(m.controller as EnemyMechAI).goal = def.site
				(m.controller as EnemyMechAI).goal_engage = def.engage_range
	if def.is_mech_mission():
		_update_mech_counts()
		for em: Node3D in GameState.enemy_mechs:
			if em.get_meta(&"is_rival", false):
				objective.rival_callsign = (em as Mech).callsign
		Events.enemy_mech_defeated.connect(_on_enemy_mech_defeated)
	elif p_node != null and p_node.ambush:
		ambush_pending = true
		_ambush_timer = DropConfig.get_config().ambush_delay_s


func _exit_tree() -> void:
	if GameState.mission == self:
		GameState.mission = null


func _physics_process(delta: float) -> void:
	var probe_t0: int = PerfProbe.start()
	_probed_physics_process(delta)
	PerfProbe.stop(&"mission_tracker.physics_process", probe_t0)


func _probed_physics_process(delta: float) -> void:
	if GameState.flow != GameState.Flow.FIGHT or objective.state != MissionObjective.State.RUNNING:
		return
	if ambush_pending and not ambush_triggered:
		_ambush_timer -= delta
		if _ambush_timer <= 0.0:
			trigger_ambush()
	var dist: float = INF
	if objective.def.is_mech_mission():
		_update_mech_counts()
		dist = _nearest_enemy_mech_dist()
		if objective.hostiles_remaining == 0 and not GameState.enemy_mechs.is_empty():
			objective.complete_mech_objective()
			GameState.win()
			return
	elif _arena.monster != null and is_instance_valid(_arena.monster):
		var p: Vector3 = _arena.monster.global_position
		dist = Vector2(p.x - position.x, p.z - position.z).length()
	match objective.update(delta, dist):
		MissionObjective.State.WON:
			GameState.win()
		MissionObjective.State.LOST:
			Events.fight_lost.emit(objective.reason)


## Triggers the scheduled mid-mission 2-mech Ambush lance (spec v2.1 3.6).
func trigger_ambush() -> Array[Mech]:
	if ambush_triggered or _arena == null:
		return []
	ambush_triggered = true
	ambush_pending = false
	var n_seed: int = _node.node_seed if _node else 77
	var reg: int = _node.region if _node else 0
	var specs: Array[Dictionary] = SquadBuilder.plan_mission(n_seed, reg, MissionDef.Kind.SKIRMISH, null, false, true)
	var center := Vector3(70.0, 0.0, -40.0)  # the plaza's edge
	var spawned: Array[Mech] = SquadBuilder.spawn_squad(_arena, specs, center, RunState.depth, _arena.mech, null)
	Events.comms.emit("CONTROL: WARNING — Hostile mech ambush lance entering the sector!", 4.0)
	Events.condition_event.emit(&"AMBUSH_INBOUND", "HOSTILE LANCE")
	return spawned


func _on_enemy_mech_defeated(_m: Node, _ejected: bool) -> void:
	if not objective.def.is_mech_mission() or objective.state != MissionObjective.State.RUNNING:
		return
	_update_mech_counts()
	if objective.hostiles_remaining == 0:
		objective.complete_mech_objective()
		GameState.win()


func _update_mech_counts() -> void:
	var alive: int = 0
	for em: Node3D in GameState.enemy_mechs:
		if is_instance_valid(em) and em is Mech and not (em as Mech).destroyed:
			alive += 1
	objective.hostiles_remaining = alive


func _nearest_enemy_mech_dist() -> float:
	var best: float = INF
	for em: Node3D in GameState.enemy_mechs:
		if is_instance_valid(em) and em is Mech and not (em as Mech).destroyed:
			var p: Vector3 = em.global_position
			best = minf(best, Vector2(p.x - position.x, p.z - position.z).length())
	return best


## The bonus objective was met (judged when the fight is won).
func bonus_met() -> bool:
	var site: float = objective.site_hp / objective.def.site_hp if objective.def.site_hp > 0.0 else 1.0
	return bonus != &"" and MissionObjective.bonus_met(bonus, int(GameState.stats["parts_severed"]), GameState.fight_time,
		_charges - _arena.mech.integrity.charges, site)


## The site's mast and the markers round it, `radius` m out, their points to
## the mast and all their lamps in `col` (tools/city/beacon.sculta).
func _build_beacon(col: Color, radius: float) -> void:
	beacon = self
	var path: String = ContentRegistry.resolve_path("mission.beacon")
	var lamp: BaseMaterial3D = null
	for piece: String in ["Mast_Lamp", "Mast", "Marker", "Marker_Lamp"]:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = MeshUtil.from_scene(path, piece)
		var away := Vector3(radius, 0.0, 0.0) if piece.begins_with("Marker") else Vector3.ZERO
		mm.instance_count = maxi(roundi(TAU * away.x / MARKER_GAP), 1)
		for i: int in mm.instance_count:
			mm.set_instance_transform(i, Transform3D(Basis(Vector3.UP, TAU * i / mm.instance_count)) * Transform3D(Basis(Vector3.UP, PI), away))
		if lamp == null:
			lamp = mm.mesh.surface_get_material(0).duplicate() as BaseMaterial3D
			lamp.emission_enabled = true
			lamp.emission = col * col  # deeper: the bloom washes it out
			lamp.emission_energy_multiplier = 4.0
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.material_override = lamp if piece.ends_with("Lamp") else load(STEEL) as Material
		add_child(mmi)
