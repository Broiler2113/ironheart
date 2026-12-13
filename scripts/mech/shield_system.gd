class_name ShieldSystem
extends RefCounted
## Front-arc energy shield. Blocks projectiles fully and absorbs part of
## melee, draining capacity; drains slowly while raised; breaks when
## overloaded (long recharge). A raise just before a hit is a perfect block.

var capacity_max: float = 0.0
var capacity: float = 0.0
var regen: float = 0.0
var regen_delay: float = 0.0
var drain: float = 0.0
var arc_cos: float = 0.0
var melee_absorb: float = 0.0
var break_recharge: float = 0.0
var perfect_window: float = 0.0

var raised: bool = false
var raised_time: float = 0.0
var broken_left: float = 0.0
var power_mult: float = 1.0
var _regen_wait: float = 0.0


func configure(stats: MechStats) -> void:
	capacity_max = stats.shield_capacity
	capacity = capacity_max
	regen = stats.shield_regen
	regen_delay = stats.shield_regen_delay
	drain = stats.shield_drain
	arc_cos = cos(deg_to_rad(stats.shield_arc_deg * 0.5))
	melee_absorb = stats.shield_melee_absorb
	break_recharge = stats.shield_break_recharge
	perfect_window = stats.perfect_block_window


func effective_max() -> float:
	return capacity_max * power_mult


func update(delta: float, want_raise: bool, enabled: bool, shield_power_mult: float) -> void:
	power_mult = shield_power_mult
	if broken_left > 0.0:
		broken_left -= delta
		raised = false
		if broken_left <= 0.0:
			broken_left = 0.0
			capacity = effective_max() * 0.5
		return
	var was: bool = raised
	raised = want_raise and enabled and capacity > 0.0
	if raised:
		raised_time = 0.0 if not was else raised_time + delta
		capacity = maxf(capacity - drain * delta, 0.0)
		_regen_wait = regen_delay
	else:
		if _regen_wait > 0.0:
			_regen_wait -= delta
		else:
			capacity = minf(capacity + regen * power_mult * delta, effective_max())
	capacity = minf(capacity, effective_max())


## facing: shield forward (world). to_threat: direction from the mech to the
## incoming hit's origin (world). Both horizontal-ish unit vectors.
func covers(facing: Vector3, to_threat: Vector3) -> bool:
	return raised and facing.normalized().dot(to_threat.normalized()) >= arc_cos


func is_perfect() -> bool:
	return raised and raised_time <= perfect_window


func is_broken() -> bool:
	return broken_left > 0.0


## Absorbs a covered hit and returns the damage that passes through.
func absorb(amount: float, melee: bool) -> float:
	if is_perfect():
		return 0.0
	var absorbed: float = amount * (melee_absorb if melee else 1.0)
	var through: float = amount - absorbed
	capacity -= absorbed
	_regen_wait = regen_delay
	if capacity < 0.0:
		through += -capacity
		capacity = 0.0
		broken_left = break_recharge
		raised = false
	return through
