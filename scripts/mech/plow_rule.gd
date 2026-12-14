class_name PlowRule
extends RefCounted
## Plowing (spec v2 7.1, 13.4): at speed the mech shoulder-charges through
## buildings below a height threshold that grows with speed and with the
## weight it carries; a damaged building counts lower by the share of cells
## it has lost. Taller or more intact buildings block (a bump). Plowing
## costs speed and structure, scaled to the cells smashed. Pure logic; Mech
## applies it when it runs into a building.


## Tallest building (m) the mech plows through at `speed` (m/s).
static func max_height(s: MechStats, speed: float) -> float:
	if speed < s.plow_min_speed:
		return 0.0
	var load_ratio: float = s.loadout_weight / s.weight_capacity if s.weight_capacity > 0.0 else 0.0
	return (s.plow_base_height + s.plow_height_per_speed * (speed - s.plow_min_speed)) * (1.0 + s.plow_weight_bonus * load_ratio)


## A building's height as plowing sees it: scaled by the share still standing.
static func effective_height(height: float, intact: float) -> float:
	return height * clampf(intact, 0.0, 1.0)


static func can_plow(s: MechStats, speed: float, height: float, intact: float) -> bool:
	return effective_height(height, intact) <= max_height(s, speed)


## Share of its speed the mech keeps after smashing `cells`.
static func speed_kept(s: MechStats, cells: int) -> float:
	return clampf(1.0 - s.plow_speed_loss_per_cell * float(cells), s.plow_min_speed_kept, 1.0)


static func structure_damage(s: MechStats, cells: int) -> float:
	return minf(s.plow_damage_per_cell * float(cells), s.plow_damage_max)
