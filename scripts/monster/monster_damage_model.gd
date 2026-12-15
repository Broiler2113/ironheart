class_name MonsterDamageModel
extends RefCounted
## Monster part HP, armor and per-type damage math, poise and stagger,
## collapse on leg loss, leg regrowth, core protection and the derived
## overall health. Pure logic: the Monster node turns the returned results
## into visuals and Events.

const PLATES: Array[StringName] = [&"plate_1", &"plate_2", &"plate_3", &"plate_4"]
const LEGS: Array[StringName] = [&"left_leg", &"right_leg"]

var stats: MonsterStats = null
var ids: Array[StringName] = []
var parts: Dictionary = {}  ## id -> MonsterPartStats
var hp: Dictionary = {}  ## id -> float
var max_hp: Dictionary = {}  ## id -> float
var broken: Dictionary = {}  ## id -> bool (severed parts stay broken)
var severed: Dictionary = {}  ## id -> bool
var poise: float = 0.0
## Per-category resistance built from the damage taken (spec v2 11.7).
var adaptation := MonsterAdaptation.new()
var stagger_left: float = 0.0
var collapse_left: float = 0.0
## Fight phase (1..final), set by the phase system. Hits never take the core
## below 1 HP; in the final phase a hit that reaches that floor collapses the
## monster for the finisher, and only kill() (the finisher) destroys it.
var phase: int = 1
## Set during phase transitions: hits land but deal no damage.
var invulnerable: bool = false
## The final phase forces the core open regardless of the plates.
var core_forced_open: bool = false

var _lethal: bool = false  ## inside kill(): the core floor is lifted in the final phase
var _since_hit: Dictionary = {}  ## id -> seconds since the part last took damage
var _since_poise: float = 0.0


func configure(s: MonsterStats, hp_mult: float = 1.0) -> void:
	stats = s
	for ps: MonsterPartStats in s.parts:
		ids.append(ps.id)
		parts[ps.id] = ps
		max_hp[ps.id] = ps.max_hp * hp_mult
		hp[ps.id] = ps.max_hp * hp_mult
		broken[ps.id] = false
		severed[ps.id] = false
		_since_hit[ps.id] = 0.0
	adaptation.configure(s)


func alive(id: StringName) -> bool:
	return float(hp.get(id, 0.0)) > 0.0


func fraction(id: StringName) -> float:
	return float(hp[id]) / float(max_hp[id])


func is_staggered() -> bool:
	return stagger_left > 0.0


func is_collapsed() -> bool:
	return collapse_left > 0.0


func is_down() -> bool:
	return is_staggered() or is_collapsed()


func broken_plates() -> int:
	var n: int = 0
	for id: StringName in PLATES:
		if bool(broken[id]):
			n += 1
	return n


func core_exposed() -> bool:
	return core_forced_open or broken_plates() == PLATES.size()


func core_mult() -> float:
	if core_exposed():
		return stats.core_exposed_mult
	return lerpf(stats.core_protected_mult, 1.0, float(broken_plates()) / float(PLATES.size()))


func poise_threshold() -> float:
	return stats.poise_threshold * (stats.tailless_poise_mult if bool(severed[&"tail"]) else 1.0)


## Weighted share of remaining part HP (0..1); drives phases and the boss bar.
func overall_health() -> float:
	var total: float = 0.0
	var left: float = 0.0
	for id: StringName in ids:
		var w: float = (parts[id] as MonsterPartStats).weight
		total += w
		left += w * fraction(id)
	return left / total if total > 0.0 else 0.0


## 0 when both legs are above the limp threshold, 1 when one is at 0 HP.
func limp() -> float:
	var l: float = 0.0
	for id: StringName in LEGS:
		l = maxf(l, clampf((stats.limp_threshold - fraction(id)) / stats.limp_threshold, 0.0, 1.0))
	return l


## Distinct visual damage tiers per part (spec v2.1 1.5: at least 3 visible
## damage states replacing health bars).
enum VisualTier { INTACT, WOUNDED, CRITICAL, DESTROYED }


func part_visual_tier(id: StringName) -> int:
	if bool(severed.get(id, false)) or bool(broken.get(id, false)) or not alive(id):
		return VisualTier.DESTROYED
	var f: float = fraction(id)
	if f <= 0.35:
		return VisualTier.CRITICAL
	if f <= 0.72:
		return VisualTier.WOUNDED
	return VisualTier.INTACT


## Visual state descriptor for a part (tested: every damage tier has distinct visual flags).
func part_visual_state(id: StringName) -> Dictionary:
	var tier: int = part_visual_tier(id)
	var is_plate: bool = PLATES.has(id)
	var is_leg: bool = LEGS.has(id)
	var is_core: bool = id == &"core"
	var sev: bool = bool(severed.get(id, false))
	var brk: bool = bool(broken.get(id, false))
	var label: String = "INTACT"
	match tier:
		VisualTier.WOUNDED:
			label = "SCARRED" if not is_plate else "CRACKED"
		VisualTier.CRITICAL:
			label = "HEAVY WOUNDS" if not is_plate else "FRACTURED"
		VisualTier.DESTROYED:
			label = "SEVERED" if sev else ("SHED" if is_plate else "BROKEN")
	if is_core:
		label = "EXPOSED" if core_exposed() else "SHIELDED"
	return {
		"tier": tier,
		"label": label,
		"wound_shader": float(tier) / 3.0,
		"scarred": tier >= VisualTier.WOUNDED,
		"cracked_or_bleeding": tier >= VisualTier.CRITICAL,
		"steam_ooze": tier >= VisualTier.CRITICAL,
		"missing_or_severed": tier == VisualTier.DESTROYED,
		"severed": sev,
		"broken": brk,
		"limping": is_leg and tier >= VisualTier.CRITICAL,
		"core_exposed": is_core and core_exposed(),
	}


func has_part(id: StringName) -> bool:
	return not bool(severed.get(id, true))


func jaw_broken() -> bool:
	return bool(broken[&"jaw"])


## Damage `info` would deal to part `id` (before the HP floor).
func damage_for(id: StringName, info: DamageInfo, zone_mult: float) -> float:
	var ps: MonsterPartStats = parts[id]
	var raw: float = info.amount * ps.type_mult(info.type) * zone_mult
	if ps.severable:
		raw *= info.sever_mult
	if id == &"core":
		raw *= core_mult()
	if info.is_melee and is_down():
		raw *= info.vs_staggered_mult
	raw *= adaptation.mult(MonsterAdaptation.category(info))
	var keep: float = 1.0 - clampf(info.pierce, 0.0, 1.0)
	return maxf(raw * (1.0 - ps.armor_pct * keep) - ps.armor_flat * keep, raw * stats.min_damage_share)


## Applies a hit to part `id`. Returns what happened:
## {damage, broke, severed, staggered, collapsed, died}.
func apply_hit(id: StringName, info: DamageInfo, zone_mult: float = 1.0) -> Dictionary:
	var r: Dictionary = {"damage": 0.0, "broke": false, "severed": false, "staggered": false, "collapsed": false, "died": false}
	if not alive(id) or invulnerable:
		return r
	var floor_hp: float = 1.0 if id == &"core" and not (_lethal and phase >= stats.final_phase()) else 0.0
	var before: float = hp[id]
	var after: float = maxf(before - damage_for(id, info, zone_mult), floor_hp)
	hp[id] = after
	r["damage"] = before - after
	if not _lethal:
		adaptation.record(MonsterAdaptation.category(info), before - after)
	_since_hit[id] = 0.0
	if id == &"core" and after == floor_hp and floor_hp > 0.0 and phase >= stats.final_phase() and not is_collapsed():
		collapse_left = stats.finisher_window
		stagger_left = 0.0
		poise = 0.0
		r["collapsed"] = true
	if after <= 0.0:
		broken[id] = true
		r["broke"] = true
		var ps: MonsterPartStats = parts[id]
		if ps.severable:
			severed[id] = true
			r["severed"] = true
			r["staggered"] = stagger(stats.sever_stagger_time)
		elif ps.regenerates:
			collapse_left = stats.collapse_time
			stagger_left = 0.0
			poise = 0.0
			r["collapsed"] = true
		elif id == &"core":
			r["died"] = true
		elif id == &"head":
			r["staggered"] = stagger(stats.sever_stagger_time)
	if info.poise > 0.0 and not is_down():
		poise += info.poise
		_since_poise = 0.0
		if poise >= poise_threshold():
			r["staggered"] = stagger(stats.stagger_time)
	return r


## Starts a stagger unless already down. Returns true if it started.
func stagger(duration: float) -> bool:
	if is_collapsed():
		return false
	stagger_left = maxf(stagger_left, duration)
	poise = 0.0
	return true


## Final phase, core open, monster down: the pile bunker finisher can kill it.
func finishable() -> bool:
	return phase >= stats.final_phase() and core_exposed() and is_collapsed() and alive(&"core")


## Keeps a stagger or collapse going for at least `t` more seconds (the
## mech is grappling it).
func hold_down(t: float) -> void:
	if is_collapsed():
		collapse_left = maxf(collapse_left, t)
	elif is_staggered():
		stagger_left = maxf(stagger_left, t)


## Ticks timers. Returns {stagger_ended, stood_up, adapted}: adapted lists
## the MonsterAdaptation categories that crossed a cue level.
func update(delta: float) -> Dictionary:
	var r: Dictionary = {"stagger_ended": false, "stood_up": false, "adapted": adaptation.update(delta)}
	if stagger_left > 0.0:
		stagger_left -= delta
		if stagger_left <= 0.0:
			stagger_left = 0.0
			r["stagger_ended"] = true
	if collapse_left > 0.0:
		collapse_left -= delta
		if collapse_left <= 0.0:
			collapse_left = 0.0
			r["stood_up"] = true
			for id: StringName in LEGS:
				if not alive(id):
					hp[id] = float(max_hp[id]) * stats.leg_restore_after_collapse
					broken[id] = false
	_since_poise += delta
	if _since_poise >= stats.poise_recovery_delay:
		poise = maxf(poise - stats.poise_recovery * delta, 0.0)
	for id: StringName in ids:
		_since_hit[id] = float(_since_hit[id]) + delta
		var ps: MonsterPartStats = parts[id]
		if ps.regenerates and alive(id) and float(_since_hit[id]) >= stats.leg_regen_delay:
			var cap: float = float(max_hp[id]) * stats.leg_regen_cap
			if float(hp[id]) < cap:
				hp[id] = minf(float(hp[id]) + float(max_hp[id]) * stats.leg_regen_rate * delta, cap)
	return r


## Destroys a part outright: the grapple rip, the finisher, debug and
## scenarios (the core only dies in the final phase).
func kill(id: StringName) -> Dictionary:
	var info := DamageInfo.make(1.0e9, DamageInfo.Type.KINETIC, Vector3.ZERO, Vector3.FORWARD, null)
	var was: bool = invulnerable
	invulnerable = false
	_lethal = true
	var r: Dictionary = apply_hit(id, info)
	_lethal = false
	invulnerable = was
	return r
