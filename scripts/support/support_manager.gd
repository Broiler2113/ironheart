class_name SupportManager
extends Node
## The mech's support calls (spec v2 10): the deck (the run's supports, or
## the catalog's starter deck outside a run), where a call lands (the
## reticle, the tactical table's mark for MAP supports, or the mech), and
## the units in the world. Severs, staggers and perfect blocks cut the
## cooldowns.

var mech: Mech = null
var deck := SupportDeck.new()
## The tactical table's marked point; INF = none (MAP supports use the reticle).
var mark: Vector3 = Vector3.INF
var units: Array[SupportUnit] = []


func setup(m: Mech) -> void:
	mech = m
	var none: Array[StringName] = []
	if RunState.active:
		deck.setup(RunState.supports, m.stats.support_slots, RunState.used_once)
	else:
		deck.setup(ItemCatalog.get_catalog().starter_deck, m.stats.support_slots, none)
	Events.monster_part_severed.connect(func(_p: StringName, _w: Vector3) -> void: deck.reduce(mech.stats.support_cdr_sever))
	Events.monster_staggered.connect(func(_c: bool) -> void: deck.reduce(mech.stats.support_cdr_stagger))
	Events.mech_shield_blocked.connect(func(perfect: bool) -> void:
		if perfect:
			deck.reduce(mech.stats.support_cdr_perfect_block))


func _physics_process(delta: float) -> void:
	var probe_t0: int = PerfProbe.start()
	_probed_physics_process(delta)
	PerfProbe.stop(&"support_manager.physics_process", probe_t0)


func _probed_physics_process(delta: float) -> void:
	deck.update(delta)
	units = units.filter(is_instance_valid)


## Calls slot `i`. False when it is not ready or the reticle finds nothing
## in range (the call is not spent).
func call_in(i: int) -> bool:
	if not deck.ready(i):
		return false
	var d: SupportDef = deck.slots[i].def
	var at: Vector3 = target_for(d)
	if not at.is_finite():
		return false
	deck.use(i)
	if d.once_per_run and RunState.active and not RunState.used_once.has(d.id):
		RunState.used_once.append(d.id)
	var u := SupportUnit.new()
	u.def = d
	u.target = at
	u.mech = mech
	mech.get_parent().add_child(u)
	units.append(u)
	Events.support_called.emit(d.id, at)
	return true


func target_for(d: SupportDef) -> Vector3:
	if d.target_mode == SupportDef.Target.SELF:
		return mech.global_position
	if d.target_mode == SupportDef.Target.MAP and mark.is_finite():
		return mark
	return reticle_point()


## Where the reticle meets the world or the monster (the weapons' aim ray).
func reticle_point() -> Vector3:
	return mech.weapons.aim_point if mech.weapons.aim_hit else Vector3.INF
