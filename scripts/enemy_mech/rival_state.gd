class_name RivalState
extends RefCounted
## Persistent run-level Rival enemy mech pilot (spec v2.1 3.6, 5).
## Generated deterministically from run_seed; appears at 2-3 pre-set nodes on
## the RunMap, adapts resistances and counter modules (bounded, readable) to
## the player's most-used damage categories, drops a guaranteed module on
## defeat, and grows stronger if allowed to escape.

const CALLSIGNS: PackedStringArray = [
	"CRIMSON JACKAL", "BLACK VIPER", "IRON SPECTRE", "ASHEN LANCE",
	"GHOST RONIN", "SOLAR FANG", "VANGUARD-09", "VALKYRIE-04",
]
const PILOT_NAMES: PackedStringArray = [
	"K. VOS", "R. KAGAWA", "M. SOLIS", "D. KESTREL",
	"S. ORLOV", "T. HAYES", "N. REYES", "H. TANAKA",
]
const RIVAL_ARCHETYPES: Array[StringName] = [
	&"assault", &"skirmisher", &"sniper", &"flamer", &"siege",
]
const FACTION_PAINTS: Array[Color] = [
	Color(0.58, 0.12, 0.12),
	Color(0.16, 0.16, 0.22),
	Color(0.45, 0.28, 0.08),
	Color(0.12, 0.32, 0.38),
]
const ACCENT_PAINTS: Array[Color] = [
	Color(1.0, 0.72, 0.15),
	Color(0.95, 0.22, 0.28),
	Color(0.25, 0.92, 0.85),
	Color(0.95, 0.52, 0.12),
]

var rival_seed: int = 0
var callsign: String = "CRIMSON JACKAL"
var pilot_name: String = "K. VOS"
var archetype: StringName = &"assault"
var chassis_id: StringName = &"vanguard"
var faction_paint: Color = Color(0.58, 0.12, 0.12)
var accent_color: Color = Color(1.0, 0.72, 0.15)
## Indices into RunMap.nodes where this rival appears (2 to 3 nodes across the run).
var encounter_nodes: Array[int] = []
var encounters: int = 0
var defeats: int = 0
var escapes: int = 0
var escaped_last: bool = false
## Accumulated player damage dealt per DamageInfo.Type (int key -> float).
var damage_by_type: Dictionary = {}
## Locked-in adapted DamageInfo.Type categories (up to 2).
var adapted_types: Array[int] = []


static func create(run_seed: int, map: RunMap = null) -> RivalState:
	var rs := RivalState.new()
	rs.rival_seed = hash([run_seed, &"rival"])
	var rng := RandomNumberGenerator.new()
	rng.seed = rs.rival_seed
	rs.callsign = CALLSIGNS[rng.randi_range(0, CALLSIGNS.size() - 1)]
	rs.pilot_name = PILOT_NAMES[rng.randi_range(0, PILOT_NAMES.size() - 1)]
	rs.archetype = RIVAL_ARCHETYPES[rng.randi_range(0, RIVAL_ARCHETYPES.size() - 1)]
	var bank: EnemyMechBank = EnemyMechBank.get_bank()
	var edef: EnemyMechDef = bank.get_archetype(rs.archetype) if bank else null
	rs.chassis_id = edef.chassis_id if edef else &"vanguard"
	var p_idx: int = rng.randi_range(0, FACTION_PAINTS.size() - 1)
	rs.faction_paint = FACTION_PAINTS[p_idx]
	rs.accent_color = ACCENT_PAINTS[(p_idx + rng.randi_range(0, ACCENT_PAINTS.size() - 1)) % ACCENT_PAINTS.size()]
	if map != null:
		rs.assign_nodes(map)
	return rs


## Picks 2 to 3 deterministic combat nodes across the RunMap (excluding row 0 and Apex).
func assign_nodes(map: RunMap) -> void:
	encounter_nodes.clear()
	if map == null or map.nodes.is_empty():
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([rival_seed, &"rival_nodes"])
	var target_count: int = rng.randi_range(2, 3)
	var by_region: Dictionary = {}
	for i: int in map.nodes.size():
		var n: RunMap.MapNode = map.nodes[i]
		if not n.combat() or n.row == 0 or n.type == RunMap.Type.APEX:
			continue
		if not by_region.has(n.region):
			by_region[n.region] = []
		(by_region[n.region] as Array).append(i)
	var regions: Array = by_region.keys()
	regions.sort()
	# Pick at most one node per region first (preferring Duel/Skirmish/Contract/Elite).
	var cfg: RunMapConfig = RunMapConfig.get_config()
	for reg: Variant in regions:
		if encounter_nodes.size() >= target_count:
			break
		var candidates: Array = by_region[reg] as Array
		if candidates.is_empty():
			continue
		var preferred: Array = []
		for idx: Variant in candidates:
			var n: RunMap.MapNode = map.nodes[int(idx)]
			var mdef: MissionDef = cfg.mission(n.mission)
			if mdef and mdef.is_mech_mission():
				preferred.append(int(idx))
		var pool: Array = preferred if not preferred.is_empty() else candidates
		var pick: int = int(pool[rng.randi_range(0, pool.size() - 1)])
		encounter_nodes.append(pick)
	# If fewer than 2 regions had eligible nodes, fill from remaining eligible combat nodes.
	if encounter_nodes.size() < mini(target_count, 2):
		for reg: Variant in regions:
			for idx: Variant in by_region[reg] as Array:
				var id_int: int = int(idx)
				if not encounter_nodes.has(id_int):
					encounter_nodes.append(id_int)
					if encounter_nodes.size() >= target_count:
						break
			if encounter_nodes.size() >= target_count:
				break
	encounter_nodes.sort()


func is_node(node_idx: int) -> bool:
	return encounter_nodes.has(node_idx)


func record_player_damage(dmg_type: int, amount: float) -> void:
	if amount <= 0.0:
		return
	var cur: float = float(damage_by_type.get(dmg_type, 0.0))
	damage_by_type[dmg_type] = cur + amount
	_refresh_adapted_types()


func _refresh_adapted_types() -> void:
	adapted_types.clear()
	var pairs: Array = []
	for k: Variant in damage_by_type.keys():
		var amt: float = float(damage_by_type[k])
		if amt > 0.0:
			pairs.append([int(k), amt])
	pairs.sort_custom(func(a: Array, b: Array) -> bool:
		if not is_equal_approx(float(a[1]), float(b[1])):
			return float(a[1]) > float(b[1])
		return int(a[0]) < int(b[0]))
	for i: int in mini(pairs.size(), 2):
		adapted_types.append(int(pairs[i][0]))


## Bounded damage resistances (0..cfg.rival_max_resist) tailored to the player's
## top damage categories. Readable in briefing and never exceeds rival_max_resist.
func resistances(cfg: DropConfig = null) -> Dictionary:
	var c: DropConfig = cfg if cfg != null else DropConfig.get_config()
	_refresh_adapted_types()
	var out: Dictionary = {}
	if adapted_types.is_empty():
		return out
	var steps: int = maxi(encounters + 1, 1)
	var primary: float = clampf(c.rival_resist_step * float(steps), 0.0, c.rival_max_resist)
	out[adapted_types[0]] = primary
	if adapted_types.size() > 1:
		var secondary: float = clampf(primary * 0.5, 0.0, c.rival_max_resist)
		if secondary > 0.01:
			out[adapted_types[1]] = secondary
	return out


## Strength multiplier gained from prior escapes (1.0 if never escaped, bounded by config).
func escape_strength_mult(cfg: DropConfig = null) -> float:
	var c: DropConfig = cfg if cfg != null else DropConfig.get_config()
	return 1.0 + clampf(float(escapes) * c.rival_escape_bonus, 0.0, c.rival_max_escape_bonus)


func record_defeat() -> void:
	encounters += 1
	defeats += 1
	escaped_last = false
	_refresh_adapted_types()


func record_escape() -> void:
	encounters += 1
	escapes += 1
	escaped_last = true
	_refresh_adapted_types()


## Builds a custom EnemyMechDef reflecting this Rival's identity and faction paint.
func build_def() -> EnemyMechDef:
	var bank: EnemyMechBank = EnemyMechBank.get_bank()
	var base_def: EnemyMechDef = bank.get_archetype(archetype) if bank else null
	var d: EnemyMechDef = base_def.duplicate(false) as EnemyMechDef if base_def else EnemyMechDef.new()
	d.id = &"rival"
	d.display_name = "RIVAL %s" % callsign
	d.chassis_id = chassis_id
	d.faction_color = faction_paint
	d.accent_color = accent_color
	d.threat_rating = clampi(d.threat_rating + 1 + escapes, 3, 5)
	return d


## Builds a valid Rival loadout respecting weight/power/unlocks, favoring counter
## defensive/utility modules when the player heavily uses a damage category.
func build_loadout(depth: int, seed_offset: int = 0) -> Loadout:
	var edef: EnemyMechDef = build_def()
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([rival_seed, &"loadout", depth, encounters, seed_offset])
	var l: Loadout = edef.build_loadout(rng, depth + escapes, PilotProfile.Tier.RIVAL, true)
	# Attempt counter-module swap on the back slot while preserving strict validity.
	_try_counter_module(l, rng)
	return l


func _try_counter_module(l: Loadout, rng: RandomNumberGenerator) -> void:
	if adapted_types.is_empty():
		return
	var top_type: int = adapted_types[0]
	var want_slot: StringName = &"back"
	var want_id: StringName = &""
	match top_type:
		DamageInfo.Type.FIRE, DamageInfo.Type.PLASMA:
			want_id = &"heat_sink_fins"
		DamageInfo.Type.KINETIC, DamageInfo.Type.EXPLOSIVE:
			want_id = &"shield_projector"
		DamageInfo.Type.SHOCK, DamageInfo.Type.ACID:
			want_id = &"nanite_cloud"
	if want_id == &"":
		return
	var cat: ItemCatalog = ItemCatalog.get_catalog()
	var md: ModuleDef = cat.module(want_id)
	if md == null or not DropResolver.is_unlocked(md):
		return
	var inst: ModuleInstance = ModuleInstance.roll(md, clampi(ItemCatalog.Rarity.EPIC, md.rarity_min, md.rarity_max), rng.randi())
	if not l.fits(want_slot, inst):
		return
	var prev: Loadout = Loadout.from_dict(l.to_dict())
	l.equip(want_slot, inst)
	var base_stats: MechStats = load(Mech.STATS_PATH) as MechStats
	var resolved: MechStats = StatResolver.resolve(base_stats, l)
	if resolved.loadout_weight > resolved.weight_capacity or resolved.power_draw > resolved.reactor_output:
		l.slots = prev.slots


## Readable briefing intel lines for Hangar map & briefing tab (spec v2.1 3.6).
func intel_lines(scouted: bool) -> PackedStringArray:
	var lines: PackedStringArray = [
		"[color=#ff6040][b]RIVAL CONTACT: %s[/b][/color]  (Pilot: %s | Archetype: %s)" % [
			callsign, pilot_name, String(archetype).to_upper()],
	]
	if encounters > 0:
		lines.append("History: %d encounter(s), %d defeat(s), %d escape(s)%s" % [
			encounters, defeats, escapes,
			" — ESCALATED (+%d%%)" % roundi((escape_strength_mult() - 1.0) * 100.0) if escapes > 0 else ""])
	var res: Dictionary = resistances()
	if not res.is_empty():
		var tags: PackedStringArray = []
		for k: Variant in res.keys():
			tags.append("%s -%d%%" % [DamageInfo.type_name(int(k)), roundi(float(res[k]) * 100.0)])
		lines.append("Adapted counter-plating: %s" % ", ".join(tags))
	elif scouted:
		lines.append("Adapted counter-plating: none yet (baseline build).")
	lines.append("Guaranteed rare module salvage on defeat.")
	return lines


func to_dict() -> Dictionary:
	var dmg_out: Dictionary = {}
	for k: Variant in damage_by_type.keys():
		dmg_out[str(int(k))] = float(damage_by_type[k])
	return {
		"seed": str(rival_seed),
		"callsign": callsign,
		"pilot_name": pilot_name,
		"archetype": String(archetype),
		"chassis_id": String(chassis_id),
		"paint": [faction_paint.r, faction_paint.g, faction_paint.b],
		"accent": [accent_color.r, accent_color.g, accent_color.b],
		"encounter_nodes": encounter_nodes.duplicate(),
		"encounters": encounters,
		"defeats": defeats,
		"escapes": escapes,
		"escaped_last": escaped_last,
		"damage_by_type": dmg_out,
		"adapted_types": adapted_types.duplicate(),
	}


static func from_dict(d: Dictionary, run_seed: int = 0, map: RunMap = null) -> RivalState:
	if d.is_empty():
		return create(run_seed, map)
	var rs := RivalState.new()
	rs.rival_seed = str(d.get("seed", "0")).to_int()
	rs.callsign = str(d.get("callsign", "CRIMSON JACKAL"))
	rs.pilot_name = str(d.get("pilot_name", "K. VOS"))
	rs.archetype = StringName(str(d.get("archetype", "assault")))
	rs.chassis_id = StringName(str(d.get("chassis_id", "vanguard")))
	var p: Variant = d.get("paint", [0.58, 0.12, 0.12])
	if p is Array and (p as Array).size() >= 3:
		var pa: Array = p as Array
		rs.faction_paint = Color(float(pa[0]), float(pa[1]), float(pa[2]))
	var a: Variant = d.get("accent", [1.0, 0.72, 0.15])
	if a is Array and (a as Array).size() >= 3:
		var aa: Array = a as Array
		rs.accent_color = Color(float(aa[0]), float(aa[1]), float(aa[2]))
	rs.encounter_nodes = []
	for x: Variant in d.get("encounter_nodes", []) as Array:
		rs.encounter_nodes.append(int(x))
	rs.encounters = int(d.get("encounters", 0))
	rs.defeats = int(d.get("defeats", 0))
	rs.escapes = int(d.get("escapes", 0))
	rs.escaped_last = bool(d.get("escaped_last", false))
	rs.damage_by_type = {}
	var dmg_in: Dictionary = d.get("damage_by_type", {}) as Dictionary
	for k: Variant in dmg_in.keys():
		rs.damage_by_type[str(k).to_int()] = float(dmg_in[k])
	rs.adapted_types = []
	for x: Variant in d.get("adapted_types", []) as Array:
		rs.adapted_types.append(int(x))
	if rs.encounter_nodes.is_empty() and map != null:
		rs.assign_nodes(map)
	return rs
