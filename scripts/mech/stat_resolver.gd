class_name StatResolver
extends RefCounted
## The mech's effective stats from the chassis and its modules (spec v2 9.1),
## a pure function. Weight class (7.1) from installed weight against the
## chassis capacity: Light and Heavy change acceleration, turn rate, dash
## charges and stagger; past the capacity an escalating strain also cuts top
## speed. Power (7.5): a total draw above the reactor output scales every
## system down in proportion (PowerSystem.supply).

enum WeightClass { LIGHT, MEDIUM, HEAVY }

## Strain never takes more than this share of speed.
const MAX_STRAIN: float = 0.75


static func resolve(base: MechStats, loadout: MechLoadout) -> MechStats:
	var s: MechStats = base.duplicate() as MechStats
	for m: WeaponStats in loadout.modules():
		s.loadout_weight += m.weight
		s.power_draw += m.power_draw
	var ratio: float = s.loadout_weight / base.weight_capacity if base.weight_capacity > 0.0 else 0.0
	s.weight_class = weight_class(ratio, base)
	if s.weight_class != WeightClass.MEDIUM:
		var light: bool = s.weight_class == WeightClass.LIGHT
		var accel: float = base.light_accel_mult if light else base.heavy_accel_mult
		s.accel_time *= accel
		s.sprint_accel_time *= accel
		s.leg_turn_rate_deg *= base.light_turn_mult if light else base.heavy_turn_mult
		s.boost_charges = maxi(s.boost_charges + (base.class_boost_charges if light else -base.class_boost_charges), 1)
		s.stagger_mult = base.light_stagger_mult if light else base.heavy_stagger_mult
	var strain: float = overweight_strain(ratio, base.overweight_penalty)
	if strain > 0.0:
		var keep: float = 1.0 - strain
		s.cruise_speed *= keep
		s.sprint_speed *= keep
		s.jet_climb_speed *= keep
		s.leg_turn_rate_deg *= keep
		s.accel_time /= keep
		s.sprint_accel_time /= keep
		s.boost_recharge /= keep
	s.power_supply = minf(base.reactor_output / s.power_draw, 1.0) if s.power_draw > 0.0 else 1.0
	return s


static func weight_class(ratio: float, base: MechStats) -> int:
	if ratio < base.light_below:
		return WeightClass.LIGHT
	return WeightClass.HEAVY if ratio > base.heavy_above else WeightClass.MEDIUM


## Share of speed lost at `ratio` of capacity: none up to 1.0, then growing
## faster the further over (each 10% over costs more than the last).
static func overweight_strain(ratio: float, penalty: float) -> float:
	var over: float = maxf(ratio - 1.0, 0.0)
	return minf(penalty * over * (1.0 + over * 10.0), MAX_STRAIN)
