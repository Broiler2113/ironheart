extends GutTest
## Arm weapon trigger logic (spec v2 7.7, 9.4): each starter weapon's
## primary and alt-fire, heat per shot, and the rate scaling from power and
## overdrive.

const DT: float = 1.0 / 60.0


func _w(file: String) -> ArmWeapon:
	return ArmWeapon.new(load("res://data/mech/weapon_stats_%s.tres" % file) as WeaponStats)


## Steps `seconds` with the given buttons; returns the shots fired. The alt
## press goes in on the first frame only.
func _run(w: ArmWeapon, seconds: float, fire: bool, alt_press: bool = false, alt_held: bool = false,
		ok: bool = true, rate: float = 1.0) -> int:
	var n: int = 0
	for i: int in int(roundf(seconds / DT)):
		n += w.update(DT, fire, alt_held, alt_press and i == 0, ok, rate)
	return n


func test_every_starter_has_a_behaviour_and_an_alt() -> void:
	for path: String in MechWeapons.ARM_WEAPONS:
		var s := load(path) as WeaponStats
		assert_ne(s.behavior, WeaponStats.Behavior.NONE, path)
		assert_ne(s.alt, WeaponStats.Alt.NONE, path)
		assert_gt(s.weight, 0.0, path)
		assert_gt(s.power_draw, 0.0, path)
	assert_eq(MechWeapons.ARM_WEAPONS.size(), 6, "six starter arm weapons")


func test_rotary_spins_up_then_streams_with_growing_spread() -> void:
	var w := _w("rotary")
	var s: WeaponStats = w.stats
	assert_eq(_run(w, s.spin_up * 0.9, true), 0, "no rounds while the barrels spin up")
	var n: int = _run(w, 1.0 + s.spin_up * 0.1, true)
	assert_almost_eq(float(n), s.fire_rate, 1.5, "fire_rate rounds a second once spun up")
	assert_gt(w.spread_deg, s.spread_min_deg, "the cone grows under sustained fire")
	var shots: int = w.update(DT, true, false, false, true, 1.0)
	assert_almost_eq(w.heat_out, s.heat_per_shot * float(shots), 0.001, "heat per round")
	_run(w, 2.0, false)
	assert_eq(w.spread_deg, s.spread_min_deg, "and closes again")
	assert_eq(w.spin, 0.0, "barrels spin down")


func test_rotary_alt_fires_a_focused_burst() -> void:
	var w := _w("rotary")
	var s: WeaponStats = w.stats
	var shots: int = 0
	var heat: float = 0.0
	for i: int in 120:
		var n: int = w.update(DT, false, false, i == 0, true, 1.0)
		if n > 0:
			assert_true(w.shot_alt, "focus rounds")
			assert_almost_eq(w.shot_spread_deg, s.spread_min_deg * s.alt_spread_mult, 0.0001, "tight cone")
			assert_eq(w.shot_damage_mult, s.alt_damage_mult)
		shots += n
		heat += w.heat_out
	assert_eq(shots, s.alt_count, "one press, alt_count rounds")
	assert_almost_eq(heat, s.heat_per_shot * s.alt_heat_mult * float(s.alt_count), 0.01, "at alt heat")


func test_burst_rifle_fires_three_round_bursts_and_zooms() -> void:
	var w := _w("burst_rifle")
	var s: WeaponStats = w.stats
	assert_eq(_run(w, 0.25, true), s.burst_count, "a pull fires one burst")
	assert_almost_eq(float(_run(w, 2.0, true)), float(s.burst_count) * s.fire_rate * 2.0, 3.0, "holding repeats bursts")
	_run(w, 1.0, false)
	var plain: float = w.spread_deg
	w.update(DT, false, true, false, true, 1.0)
	assert_true(w.zoomed, "holding the alt zooms")
	assert_lt(w.spread_deg, plain, "zoomed shots group tighter")
	var n: int = 0
	for i: int in 18:
		var k: int = w.update(DT, true, true, false, true, 1.0)
		if k > 0:
			assert_true(w.shot_alt and w.shot_damage_mult > 1.0, "and hit harder")
		n += k
	assert_eq(n, s.burst_count)
	w.update(DT, false, false, false, true, 1.0)
	assert_false(w.zoomed, "letting go zooms out")


func test_marksman_fires_one_round_per_pull() -> void:
	var w := _w("marksman")
	assert_eq(_run(w, 0.1, true), 1)
	assert_eq(_run(w, 1.0 / w.stats.fire_rate - 0.15, true), 0, "then waits")
	assert_eq(w.status(), "READY")


func test_autocannon_fires_at_once_and_airbursts() -> void:
	var w := _w("autocannon")
	var s: WeaponStats = w.stats
	assert_eq(w.update(DT, true, false, false, true, 1.0), 1, "no spin-up: the first shell leaves on the pull")
	assert_false(w.shot_alt)
	assert_eq(_run(w, 1.0 / s.fire_rate - DT * 2.0, true), 0, "then one every 1 / fire_rate")
	assert_eq(_run(w, 1.0, false), 0)
	assert_eq(w.update(DT, false, false, true, true, 1.0), 1, "an alt press fires an airburst shell")
	assert_true(w.shot_alt)
	assert_eq(w.shot_damage_mult, s.alt_damage_mult)
	assert_eq(w.update(DT, false, false, true, true, 1.0), 0, "a press during the reload waits")
	assert_eq(_run(w, 1.0 / s.fire_rate, false), 1, "and fires as soon as it can")


func test_shotgun_two_blasts_then_reload_and_slug() -> void:
	var w := _w("shotgun")
	var s: WeaponStats = w.stats
	assert_eq(w.update(DT, true, false, false, true, 1.0), 1)
	assert_eq(w.shot_pellets, s.pellets, "a blast of pellets")
	assert_eq(w.shot_spread_deg, s.spread_max_deg)
	assert_eq(_run(w, 0.5, true), 1, "the second barrel")
	assert_eq(w.shells, 0)
	assert_eq(_run(w, s.reload_time - 0.5, true), 0, "then a reload")
	assert_true(w.status().begins_with("RELOAD"))
	_run(w, 0.6, false)
	assert_eq(w.shells, s.magazine, "reloaded")
	assert_eq(w.update(DT, false, false, true, true, 1.0), 1, "an alt press fires a slug")
	assert_true(w.shot_alt)
	assert_eq(w.shot_pellets, 1)
	assert_almost_eq(w.shot_damage_mult, float(s.pellets) * s.alt_damage_mult, 0.001, "worth the whole blast and more")
	assert_eq(w.shells, s.magazine - 1, "using a shell")


func test_plasma_charges_releases_and_drives_the_bunker() -> void:
	var w := _w("plasma")
	var s: WeaponStats = w.stats
	_run(w, s.charge_time * s.min_charge * 0.5, true)
	assert_eq(w.update(DT, false, false, false, true, 1.0), 0, "a release under min_charge fizzles")
	_run(w, s.charge_time + 0.1, true)
	assert_eq(w.charge, 1.0, "charges fully")
	assert_eq(w.update(DT, false, false, false, true, 1.0), 1, "release fires")
	assert_eq(w.shot_damage_mult, 1.0)
	assert_almost_eq(w.heat_out, s.heat_per_shot, 0.001)
	assert_gt(w.cooldown, 0.0, "then cools down")
	assert_eq(_run(w, 1.0, true), 0, "no charging during the cooldown")
	w.update(DT, false, false, true, true, 1.0)
	assert_true(w.bunker, "the alt press drives the pile bunker")
	assert_eq(s.alt_stats.id, &"melee")


func test_lost_trigger_drops_a_charge_without_firing() -> void:
	var w := _w("plasma")
	_run(w, 1.0, true)
	assert_gt(w.charge, 0.0)
	assert_eq(w.update(DT, true, false, false, false, 1.0), 0, "the arm goes down mid-charge")
	assert_eq(w.charge, 0.0)
	assert_eq(w.update(DT, false, false, false, true, 1.0), 0, "and nothing fires on the release")
	w.update(DT, false, false, true, false, 1.0)
	assert_false(w.bunker, "no bunker either")


func test_rate_scales_fire_rate_and_charging() -> void:
	var slow := _w("autocannon")
	var fast := _w("autocannon")
	var a: int = _run(slow, 3.0, true)
	var b: int = _run(fast, 3.0, true, false, false, true, 1.5)
	assert_gt(b, a, "more power or overdrive, more shells (%d vs %d)" % [a, b])
	var p1 := _w("plasma")
	var p2 := _w("plasma")
	_run(p1, 0.5, true)
	_run(p2, 0.5, true, false, false, true, 2.0)
	assert_almost_eq(p2.charge, p1.charge * 2.0, 0.02, "charges faster too")
