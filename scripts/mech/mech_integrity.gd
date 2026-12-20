class_name MechIntegrity
extends RefCounted
## Mech damage model (spec 7.3) without scene nodes: component HP and armor,
## the total structure pool, damage passed on from destroyed parts, acid
## corrosion and burns, what each component's damage does, the lose
## conditions, and the repair bay (charges, menu, timed repair). Mech feeds
## it hits and input and reads the effects back.

const BURN_TICK: float = 0.25
## Cockpit lighting (spec 7.2): cool white, amber pulse, red flash, flicker.
enum Alert { NORMAL, WARNING, CRITICAL, LEAK }
## Parts whose hits go to the torso once they are destroyed.
const PASS_TO_TORSO: Array[StringName] = [&"left_arm", &"right_arm", &"legs", &"sensors"]

var stats: MechStats = null
var hp: Dictionary = {}  ## component -> HP
## component -> armor left after acid corrosion (1 intact .. 0 eaten away)
var armor: Dictionary = {}
var burns: Dictionary = {}  ## component -> seconds of acid burn left
var marks: Dictionary = {}  ## component -> DamageMarks on its armor plate
## Every hit that gets through armor also drains this; 0 loses the fight.
var structure: float = 0.0
var charges: int = 0
var repairing: StringName = &""
var repair_left: float = 0.0
var menu_open: bool = false
## Menu row: a component index, or ids.size() for "cancel".
var menu_index: int = 0
## Component the last apply() actually damaged (after passing on).
var last_hit: StringName = &""
var last_crit: bool = false
var ids: Array[StringName] = []
var rng := RandomNumberGenerator.new()

var _specs: Dictionary = {}  ## id -> MechComponentStats
var _burn_clock: float = 0.0


func _init(p_stats: MechStats, p_charges: int) -> void:
	stats = p_stats
	charges = p_charges
	for c: MechComponentStats in stats.components:
		ids.append(c.id)
		_specs[c.id] = c
		hp[c.id] = c.max_hp
		armor[c.id] = 1.0
		marks[c.id] = DamageMarks.new()
	structure = stats.structure_max
	rng.seed = RunRng.derive(&"combat")


## Damage carried to the next mission (spec v2 M5): component HP, armor,
## structure, repair charges and the plates' damage marks (M9; a plate is
## missing while plate_gone()). Acid burns and a repair in progress end
## with the mission.
func to_dict() -> Dictionary:
	var m: Dictionary = {}
	for c: StringName in marks:
		if (marks[c] as DamageMarks).size() > 0:
			m[c] = (marks[c] as DamageMarks).to_array()
	return {"hp": hp.duplicate(), "armor": armor.duplicate(), "structure": structure, "charges": charges, "marks": m}


## Restores to_dict() output, also after a JSON round trip (string keys,
## float numbers). Unknown components are skipped.
func load_dict(d: Dictionary) -> void:
	for key: Variant in (d.get("hp", {}) as Dictionary):
		var c := StringName(str(key))
		if hp.has(c):
			hp[c] = clampf(float(d["hp"][key]), 0.0, max_hp(c))
	for key: Variant in (d.get("armor", {}) as Dictionary):
		var c := StringName(str(key))
		if armor.has(c):
			armor[c] = clampf(float(d["armor"][key]), 0.0, 1.0)
	structure = clampf(float(d.get("structure", structure)), 0.0, stats.structure_max)
	charges = int(d.get("charges", charges))
	for key: Variant in (d.get("marks", {}) as Dictionary):
		var c := StringName(str(key))
		if marks.has(c):
			(marks[c] as DamageMarks).from_array(d["marks"][key] as Array)


## The armor plate has flown off: no armor left or the part is destroyed.
func plate_gone(c: StringName) -> bool:
	return float(armor[c]) <= 0.0 or destroyed(c)


func max_hp(c: StringName) -> float:
	return (_specs[c] as MechComponentStats).max_hp


func fraction(c: StringName) -> float:
	return float(hp[c]) / max_hp(c)


func destroyed(c: StringName) -> bool:
	return float(hp[c]) <= 0.0


func damaged(c: StringName) -> bool:
	return fraction(c) < stats.damaged_threshold


## 0 above the damaged threshold, rising to 1 at 0 HP: effects scale with it.
func severity(c: StringName) -> float:
	return clampf((stats.damaged_threshold - fraction(c)) / stats.damaged_threshold, 0.0, 1.0)


# --- damage --------------------------------------------------------------------

## One hit on component `comp`; returns the damage that got through armor.
## SHOCK always lands on the sensors. Hits on a destroyed arm, leg or sensor
## go to the torso; hits on a destroyed torso go to the exposed reactor and
## can crit. Acid eats the armor before it is applied and sets the part
## burning.
func apply(comp: StringName, amount: float, type: int, pierce: float = 0.0) -> float:
	var c: StringName = &"sensors" if type == DamageInfo.Type.SHOCK else comp
	if not _specs.has(c) or (PASS_TO_TORSO.has(c) and destroyed(c)):
		c = &"torso"
	last_crit = false
	if c == &"torso" and destroyed(c):
		c = &"reactor"
		last_crit = rng.randf() < stats.exposed_crit_chance
	if type == DamageInfo.Type.ACID:
		armor[c] = maxf(float(armor[c]) - amount * stats.acid_corrode, 0.0)
		burns[c] = stats.acid_burn_time
	var spec: MechComponentStats = _specs[c]
	var a: float = float(armor[c]) * (1.0 - clampf(pierce, 0.0, 1.0))
	var through: float = amount * (1.0 - spec.armor_pct * a)
	var dmg: float = through - minf(spec.armor_flat * a, through * stats.armor_flat_cap)
	if last_crit:
		dmg *= stats.exposed_crit_mult
	_damage(c, dmg)
	last_hit = c
	return dmg


func _damage(c: StringName, dmg: float) -> void:
	hp[c] = maxf(float(hp[c]) - dmg, 0.0)
	structure = maxf(structure - dmg, 0.0)


## Why the fight is lost (&"reactor", &"cockpit", &"structure"), or &"".
func loss_reason() -> StringName:
	if destroyed(&"reactor"):
		return &"reactor"
	if destroyed(&"cockpit"):
		return &"cockpit"
	if structure <= 0.0:
		return &"structure"
	return &""


## Nanite repair (MechStats.repair_regen): `amount` HP to the most damaged
## component that still works.
func regen(amount: float) -> void:
	var worst: StringName = &""
	for c: StringName in ids:
		if not destroyed(c) and fraction(c) < 1.0 and (worst == &"" or fraction(c) < fraction(worst)):
			worst = c
	if worst != &"":
		hp[worst] = minf(float(hp[worst]) + amount, max_hp(worst))


## Phoenix Protocol: a fatal breach is undone; the reactor, cockpit and
## frame come back to `share` of their maximum.
func revive(share: float) -> void:
	for c: StringName in [&"reactor", &"cockpit"]:
		hp[c] = maxf(float(hp[c]), max_hp(c) * share)
	structure = maxf(structure, stats.structure_max * share)


## Advances acid burns (armor does not stop them) and the running repair.
## Returns the burn damage dealt per component this call, usually none.
func tick(delta: float) -> Dictionary:
	if repairing != &"":
		repair_left -= delta
		if repair_left <= 0.0:
			_finish_repair()
	var dealt: Dictionary = {}
	if burns.is_empty():
		_burn_clock = 0.0
		return dealt
	_burn_clock += delta
	while _burn_clock >= BURN_TICK:
		_burn_clock -= BURN_TICK
		for c: StringName in burns.keys():
			burns[c] = float(burns[c]) - BURN_TICK
			if float(burns[c]) <= 0.0 or destroyed(c):
				burns.erase(c)
				continue
			var d: float = stats.acid_burn_dps * BURN_TICK
			_damage(c, d)
			dealt[c] = float(dealt.get(c, 0.0)) + d
	return dealt


# --- effects -------------------------------------------------------------------

func arm_usable(arm: StringName) -> bool:
	return not destroyed(arm)


func spread_mult(arm: StringName) -> float:
	return lerpf(1.0, stats.arm_spread_mult, severity(arm))


## Walk and turn speed: slower as the legs fail, a crawl once they are gone.
func move_mult() -> float:
	if destroyed(&"legs"):
		return stats.legs_crawl_mult
	return lerpf(1.0, stats.legs_move_mult, severity(&"legs"))


func boost_allowed() -> bool:
	return not destroyed(&"legs")


func boost_regen_mult() -> float:
	return stats.boost_damaged_regen_mult if damaged(&"legs") else 1.0


func shake_mult() -> float:
	return lerpf(1.0, stats.legs_shake_mult, severity(&"legs"))


func lock_time_mult() -> float:
	return lerpf(1.0, stats.sensor_lock_mult, severity(&"sensors"))


func lock_enabled() -> bool:
	return not destroyed(&"sensors")


## HUD distortion: grows with sensor damage, full once they are destroyed.
func hud_degradation() -> float:
	return 1.0 if destroyed(&"sensors") else severity(&"sensors") * 0.6


func power_pool_mult() -> float:
	return lerpf(1.0, stats.reactor_pool_mult, severity(&"reactor"))


func heat_dissipation_mult() -> float:
	return lerpf(1.0, stats.reactor_heat_mult, severity(&"reactor"))


func reactor_exposed() -> bool:
	return destroyed(&"torso")


## Cockpit alert: critical when the fight is at stake (reactor exposed,
## cockpit damaged, structure low, overheated), a leak with the reactor
## damaged, a warning with any part damaged or the heat high.
func alert(heat_warning: bool, overheated: bool) -> int:
	if overheated or reactor_exposed() or damaged(&"cockpit") or structure < stats.structure_max * 0.25:
		return Alert.CRITICAL
	if damaged(&"reactor"):
		return Alert.LEAK
	if heat_warning or ids.any(func(c: StringName) -> bool: return damaged(c)):
		return Alert.WARNING
	return Alert.NORMAL


# --- repair --------------------------------------------------------------------

## A repair can start and would gain something (repairs stop at repair_cap).
func can_repair(c: StringName) -> bool:
	return charges > 0 and repairing == &"" and fraction(c) < stats.repair_cap


func start_repair(c: StringName) -> bool:
	if not can_repair(c):
		return false
	charges -= 1
	repairing = c
	repair_left = stats.repair_duration
	menu_open = false
	return true


## Restores repair_amount of the part's HP (never past repair_cap), its
## armor and the structure by as much; puts out acid.
func _finish_repair() -> void:
	var c: StringName = repairing
	repairing = &""
	repair_left = 0.0
	var before: float = hp[c]
	hp[c] = maxf(before, minf(before + stats.repair_amount * max_hp(c), stats.repair_cap * max_hp(c)))
	armor[c] = 1.0
	burns.erase(c)
	# Marks come off in proportion to the damage the repair made good.
	(marks[c] as DamageMarks).repair((float(hp[c]) - before) / maxf(max_hp(c) - before, 0.001))
	structure = maxf(structure, minf(structure + float(hp[c]) - before, stats.repair_cap * stats.structure_max))


## Projected integrity fraction after one field repair on `c`.
func repair_preview_fraction(c: StringName) -> float:
	var cur: float = fraction(c)
	return maxf(cur, minf(cur + stats.repair_amount, stats.repair_cap))


## Human-readable diegetic label for a mech component.
static func part_label(c: StringName) -> String:
	match c:
		&"cockpit":
			return "COCKPIT"
		&"sensors":
			return "SENSORS"
		&"torso":
			return "TORSO"
		&"reactor":
			return "REACTOR"
		&"left_arm":
			return "LEFT ARM"
		&"right_arm":
			return "RIGHT ARM"
		&"legs":
			return "LEGS"
	return String(c).to_upper().replace("_", " ")


## Directly targets component `c` (e.g. clicking a block on S1 SCHEMATIC in
## panel mode). Starts repairing immediately if repairable; if already at cap,
## opens the repair selector focused on `c` so the pilot sees why.
func direct_repair_pick(c: StringName) -> StringName:
	if repairing != &"" or charges <= 0:
		return &""
	var idx: int = ids.find(c)
	if idx < 0:
		return &""
	menu_index = idx
	if start_repair(c):
		return c
	menu_open = true
	return &""


## The repair button and selection controls: first press opens the menu on
## the most damaged part; `cycle` moves the selection (the last row cancels);
## `pick_index` (0..ids.size()-1) selects a component directly (and repairs it
## immediately if repairable); `cancel` closes the menu without spending a
## charge; pressing repair again confirms the highlighted row.
func menu_input(pressed: bool, cycle: int, pick_index: int = -1, cancel: bool = false) -> StringName:
	if repairing != &"":
		return &""
	if not menu_open:
		if pressed and charges > 0:
			menu_open = true
			menu_index = _most_damaged()
		return &""
	if cancel:
		menu_open = false
		return &""
	if pick_index >= 0 and pick_index < ids.size():
		menu_index = pick_index
		var chosen: StringName = ids[pick_index]
		if start_repair(chosen):
			return chosen
		return &""
	if cycle != 0:
		menu_index = posmod(menu_index + cycle, ids.size() + 1)
	if not pressed:
		return &""
	var c: StringName = menu_entry()
	if c == &"":
		menu_open = false
	elif start_repair(c):
		return c
	return &""


## Selected menu row: a component, or &"" for "cancel".
func menu_entry() -> StringName:
	return ids[menu_index] if menu_index < ids.size() else &""


func _most_damaged() -> int:
	var best: int = 0
	for i: int in ids.size():
		if fraction(ids[i]) < fraction(ids[best]):
			best = i
	return best
