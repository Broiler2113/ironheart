class_name ArmWeapon
extends RefCounted
## One arm's weapon module (spec v2 7.7, 9.4), pure trigger logic. Each
## physics frame update() returns how many shots leave the muzzle and sets
## shot_* to describe them (MechWeapons spawns them); heat_out is the heat
## they add and `bunker` asks for the pile bunker. Primary fire is on the
## arm's fire button. The alt-fire is on its alt button: a press queues the
## focused burst, airburst shell or slug, or drives the bunker; holding it
## zooms.

var stats: WeaponStats
var spin: float = 0.0  ## barrel spin-up 0..1
var spread_deg: float = 0.0  ## cone of the next primary shot
var charge: float = 0.0  ## 0..1 while charging
var cooldown: float = 0.0  ## seconds until the next shot or burst
var shells: int = 0
var reload_left: float = 0.0
var alt_queued: int = 0  ## alt rounds waiting to fire
var zoomed: bool = false
var firing: bool = false  ## a stream or burst is coming out this frame

var shot_alt: bool = false
var shot_pellets: int = 1
var shot_spread_deg: float = 0.0
var _bloom: float = 0.0  ## burst weapons: cone added by sustained fire (deg)
var shot_damage_mult: float = 1.0
## Rounds fired so far (nth_shot weapons).
var fired: int = 0
var heat_out: float = 0.0
var bunker: bool = false

var _burst_left: int = 0
var _burst_wait: float = 0.0
var _charging: bool = false


func _init(s: WeaponStats) -> void:
	stats = s
	spread_deg = s.spread_min_deg
	shells = s.magazine


## fire / alt_held: the buttons are held; alt_pressed: the alt button went
## down this frame. ok false (arm destroyed, weapons locked) drops the
## trigger without firing. rate scales fire rate, charging and reloads.
func update(delta: float, fire: bool, alt_held: bool, alt_pressed: bool, ok: bool, rate: float) -> int:
	shot_alt = false
	shot_pellets = 1
	shot_damage_mult = 1.0
	heat_out = 0.0
	bunker = false
	firing = false
	if not ok:
		fire = false
		alt_held = false
		alt_pressed = false
		alt_queued = 0
		_burst_left = 0
		_charging = false
		charge = 0.0
	zoomed = alt_held and stats.alt == WeaponStats.Alt.ZOOM
	if alt_pressed:
		match stats.alt:
			WeaponStats.Alt.FOCUS, WeaponStats.Alt.AIRBURST, WeaponStats.Alt.SLUG:
				if alt_queued == 0:
					alt_queued = maxi(stats.alt_count, 1)
			WeaponStats.Alt.BUNKER:
				bunker = true
	rate = maxf(rate, 0.01)
	var n: int = 0
	match stats.behavior:
		WeaponStats.Behavior.AUTO:
			n = _auto(delta, fire, rate)
		WeaponStats.Behavior.BURST:
			n = _burst(delta, fire, rate)
		WeaponStats.Behavior.SHOTGUN:
			n = _shotgun(delta, fire, rate)
		WeaponStats.Behavior.CHARGE:
			n = _charge(delta, fire, rate)
	return n


func _auto(delta: float, fire: bool, rate: float) -> int:
	var s: WeaponStats = stats
	var want: bool = fire or alt_queued > 0
	if s.spin_up > 0.0:
		spin = minf(spin + delta / s.spin_up, 1.0) if want else maxf(spin - delta / (s.spin_up * 2.0), 0.0)
	else:
		spin = 1.0 if want else 0.0
	cooldown -= delta
	if not want or spin < 1.0:
		cooldown = maxf(cooldown, 0.0)
		spread_deg = maxf(spread_deg - s.spread_recovery_deg * delta, s.spread_min_deg)
		return 0
	firing = true
	var n: int = 0
	while cooldown <= 0.0:
		n += 1
		cooldown += 1.0 / (s.fire_rate * rate)
	if alt_queued > 0:
		n = mini(n, alt_queued)
		alt_queued -= n
		_alt_shot()
	else:
		spread_deg = minf(spread_deg + s.spread_growth_deg * delta, s.spread_max_deg)
		shot_spread_deg = spread_deg
	heat_out = s.heat_per_shot * float(n) * (s.alt_heat_mult if shot_alt else 1.0)
	return n


## Bursts start tight (spread_min_deg) and bloom by spread_growth_deg a shot
## up to spread_max_deg under sustained fire, recovering between bursts at
## spread_recovery_deg a second (spec v2.2 2.5).
func _burst(delta: float, fire: bool, rate: float) -> int:
	var s: WeaponStats = stats
	if _burst_left == 0:
		_bloom = maxf(_bloom - s.spread_recovery_deg * delta, 0.0)
	spread_deg = (s.spread_min_deg + _bloom) * (s.alt_spread_mult if zoomed else 1.0)
	cooldown = maxf(cooldown - delta, 0.0)
	if fire and _burst_left == 0 and cooldown <= 0.0:
		_burst_left = maxi(s.burst_count, 1)
		_burst_wait = 0.0
		cooldown = 1.0 / (s.fire_rate * rate)
	if _burst_left == 0:
		return 0
	firing = true
	_burst_wait -= delta
	var n: int = 0
	while _burst_left > 0 and _burst_wait <= 0.0:
		n += 1
		_burst_left -= 1
		_burst_wait += s.burst_interval
	shot_alt = zoomed
	shot_spread_deg = spread_deg
	_bloom = minf(_bloom + s.spread_growth_deg * float(n), maxf(s.spread_max_deg - s.spread_min_deg, 0.0))
	shot_damage_mult = s.alt_damage_mult if zoomed else 1.0
	heat_out = s.heat_per_shot * float(n)
	return n


func _shotgun(delta: float, fire: bool, rate: float) -> int:
	var s: WeaponStats = stats
	spread_deg = s.spread_max_deg
	cooldown = maxf(cooldown - delta, 0.0)
	if shells <= 0:
		alt_queued = 0
		reload_left -= delta * rate
		if reload_left <= 0.0:
			reload_left = 0.0
			shells = s.magazine
		return 0
	if cooldown > 0.0 or not (fire or alt_queued > 0):
		return 0
	shells -= 1
	cooldown = 1.0 / (s.fire_rate * rate)
	if shells == 0:
		reload_left = s.reload_time
	firing = true
	if alt_queued > 0:
		alt_queued = 0
		_alt_shot()
		shot_damage_mult = float(s.pellets) * s.alt_damage_mult
	else:
		shot_pellets = s.pellets
		shot_spread_deg = s.spread_max_deg
	heat_out = s.heat_per_shot * (s.alt_heat_mult if shot_alt else 1.0)
	return 1


func _charge(delta: float, fire: bool, rate: float) -> int:
	var s: WeaponStats = stats
	spread_deg = s.spread_min_deg
	cooldown = maxf(cooldown - delta, 0.0)
	if fire and cooldown <= 0.0:
		_charging = true
		charge = minf(charge + delta * rate / s.charge_time, 1.0)
		return 0
	if not _charging:
		return 0
	_charging = false
	var c: float = charge
	charge = 0.0
	if c < s.min_charge:
		return 0
	cooldown = s.cooldown
	shot_spread_deg = s.spread_min_deg
	shot_damage_mult = c
	heat_out = s.heat_per_shot * c
	return 1


func _alt_shot() -> void:
	shot_alt = true
	shot_spread_deg = stats.spread_min_deg * stats.alt_spread_mult
	shot_damage_mult = stats.alt_damage_mult


func charging() -> bool:
	return _charging


## HUD line: the weapon's state.
func status() -> String:
	if stats.behavior == WeaponStats.Behavior.NONE:
		return "EMPTY"
	match stats.behavior:
		WeaponStats.Behavior.AUTO:
			if alt_queued > 0:
				return "FOCUS"
			if firing:
				return "FIRING"
			if spin > 0.0 and stats.spin_up > 0.0:
				return "SPIN %d%%" % int(spin * 100.0)
		WeaponStats.Behavior.BURST:
			if zoomed:
				return "ZOOM"
		WeaponStats.Behavior.SHOTGUN:
			if shells <= 0:
				return "RELOAD %.1fs" % reload_left
			return "SHELLS %d/%d" % [shells, stats.magazine]
		WeaponStats.Behavior.CHARGE:
			if cooldown > 0.0:
				return "%.1fs" % cooldown
			if charge > 0.0:
				return "CHARGE %d%%" % int(charge * 100.0)
	return "READY"
