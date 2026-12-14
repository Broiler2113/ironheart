class_name MissionTracker
extends Node3D
## A run mission in the arena (spec v2 5.4): the site's beacon and its
## ring, the monster sent toward the site, MissionObjective stepped each
## physics frame of the fight (its win or loss ends the fight), the HUD
## line, and the bonus objective judged at the end.

const COLORS: Dictionary = {MissionDef.Kind.DEFEND: Color(1.0, 0.7, 0.2), MissionDef.Kind.EVACUATION: Color(0.3, 1.0, 0.5),
	MissionDef.Kind.INTERCEPT: Color(1.0, 0.3, 0.25)}

var objective: MissionObjective = null
var bonus: StringName = &""
var _arena: Arena = null
var _charges: int = 0


func setup(a: Arena, def: MissionDef, p_bonus: StringName) -> void:
	_arena = a
	objective = MissionObjective.new(def)
	bonus = p_bonus
	_charges = a.mech.integrity.charges
	GameState.mission = self
	if COLORS.has(def.kind):
		position = def.site
		_build_beacon(COLORS[def.kind] as Color, def.radius)
		a.monster.ai.goal = def.site
		a.monster.ai.goal_engage = def.engage_range


func _exit_tree() -> void:
	if GameState.mission == self:
		GameState.mission = null


func _physics_process(delta: float) -> void:
	if GameState.flow != GameState.Flow.FIGHT or objective.state != MissionObjective.State.RUNNING:
		return
	var p: Vector3 = _arena.monster.global_position
	match objective.update(delta, Vector2(p.x - position.x, p.z - position.z).length()):
		MissionObjective.State.WON:
			GameState.win()
		MissionObjective.State.LOST:
			Events.fight_lost.emit(objective.reason)


## The bonus objective was met (judged when the fight is won).
func bonus_met() -> bool:
	var site: float = objective.site_hp / objective.def.site_hp if objective.def.site_hp > 0.0 else 1.0
	return bonus != &"" and MissionObjective.bonus_met(bonus, int(GameState.stats["parts_severed"]), GameState.fight_time,
		_charges - _arena.mech.integrity.charges, site)


func _build_beacon(col: Color, radius: float) -> void:
	var glow := MeshUtil.mat(col, 0.5, 0.0, col, 4.0)
	glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var mast := CylinderMesh.new()
	mast.top_radius = 0.8
	mast.bottom_radius = 1.6
	mast.height = 70.0
	MeshUtil.add(mast, MeshUtil.mat(Color(0.25, 0.25, 0.27), 0.7), self, Vector3(0.0, 35.0, 0.0))
	var lamp := SphereMesh.new()
	lamp.radius = 3.0
	lamp.height = 6.0
	MeshUtil.add(lamp, glow, self, Vector3(0.0, 72.0, 0.0))
	var ring := TorusMesh.new()
	ring.inner_radius = radius - 1.5
	ring.outer_radius = radius
	ring.rings = 64
	MeshUtil.add(ring, glow, self, Vector3(0.0, 0.3, 0.0))
