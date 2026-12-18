class_name SquadBuilder
extends RefCounted
## Deterministic enemy mech squad ("lance") generator and spawner (spec v2.1 3.6).
## Composes complementary 2-4 mech lances for Skirmish, Raid Defence, and Ambush,
## or 1v1 Ace / Rival encounters for Duel, wiring shared `ai.squad` references
## so Repair Support units heal squadmates and lances coordinate flanks.

const LANCE_2: Array = [
	[&"skirmisher", &"assault"],
	[&"assault", &"jammer"],
	[&"skirmisher", &"sniper"],
	[&"flamer", &"assault"],
]
const LANCE_3: Array = [
	[&"assault", &"skirmisher", &"sniper"],
	[&"assault", &"jammer", &"siege"],
	[&"assault", &"flamer", &"repair_support"],
	[&"skirmisher", &"sniper", &"jammer"],
]
const LANCE_4: Array = [
	[&"assault", &"skirmisher", &"sniper", &"repair_support"],
	[&"siege", &"assault", &"jammer", &"repair_support"],
	[&"assault", &"flamer", &"skirmisher", &"jammer"],
]
const FORMATION_OFFSETS: Array[Vector3] = [
	Vector3(0.0, 0.0, 0.0),
	Vector3(-34.0, 0.0, -14.0),
	Vector3(34.0, 0.0, -14.0),
	Vector3(0.0, 0.0, -36.0),
]


## Plans deterministic squad member descriptors for a mission node without spawning nodes.
## Each entry: {archetype, tier, is_rival, callsign, seed}.
static func plan_mission(node_seed: int, region: int, kind: int, rival: RivalState = null,
		is_rival_node: bool = false, is_ambush: bool = false) -> Array[Dictionary]:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([node_seed, &"squad", kind, int(is_ambush)])
	var specs: Array[Dictionary] = []

	if kind == MissionDef.Kind.DUEL:
		if is_rival_node and rival != null:
			specs.append({
				"archetype": rival.archetype,
				"tier": PilotProfile.Tier.RIVAL,
				"is_rival": true,
				"callsign": rival.callsign,
				"seed": rng.randi(),
			})
		else:
			var duel_arch: Array[StringName] = [&"assault", &"skirmisher", &"sniper", &"flamer", &"siege"]
			var a: StringName = duel_arch[rng.randi_range(0, duel_arch.size() - 1)]
			specs.append({
				"archetype": a,
				"tier": PilotProfile.Tier.ACE,
				"is_rival": false,
				"callsign": "ACE %s" % String(a).to_upper(),
				"seed": rng.randi(),
			})
		return specs

	var count: int = 2
	if not is_ambush:
		count = clampi(2 + region + (1 if rng.randf() < 0.35 else 0), 2, 4)
	var templates: Array = LANCE_2 if count == 2 else (LANCE_3 if count == 3 else LANCE_4)
	var roles: Array = templates[rng.randi_range(0, templates.size() - 1)] as Array
	var base_tier: int = clampi(region, PilotProfile.Tier.ROOKIE, PilotProfile.Tier.VETERAN)

	for i: int in roles.size():
		var a: StringName = roles[i] as StringName
		if i == 0 and is_rival_node and rival != null:
			specs.append({
				"archetype": rival.archetype,
				"tier": PilotProfile.Tier.RIVAL,
				"is_rival": true,
				"callsign": rival.callsign,
				"seed": rng.randi(),
			})
		else:
			var t: int = clampi(base_tier + (1 if i == 0 and region >= 1 else 0), PilotProfile.Tier.ROOKIE, PilotProfile.Tier.ACE)
			specs.append({
				"archetype": a,
				"tier": t,
				"is_rival": false,
				"callsign": "%s-%02d" % [String(a).to_upper().left(4), i + 1],
				"seed": rng.randi(),
			})
	return specs


## Spawns a planned squad into `parent`, wiring mutual `ai.squad` links and Rival adaptation.
static func spawn_squad(parent: Node, specs: Array[Dictionary], center_pos: Vector3,
		depth: int, opponent: Node3D = null, rival: RivalState = null) -> Array[Mech]:
	var bank: EnemyMechBank = EnemyMechBank.get_bank()
	var spawned: Array[Mech] = []
	for i: int in specs.size():
		var sp: Dictionary = specs[i]
		var is_riv: bool = bool(sp.get("is_rival", false))
		var tier: int = int(sp.get("tier", PilotProfile.Tier.REGULAR))
		var edef: EnemyMechDef = rival.build_def() if (is_riv and rival != null) else bank.get_archetype(sp["archetype"] as StringName)
		var profile: PilotProfile = bank.get_profile(tier)
		var custom_loadout: Loadout = rival.build_loadout(depth, i) if (is_riv and rival != null) else null
		var offset: Vector3 = FORMATION_OFFSETS[i % FORMATION_OFFSETS.size()]
		var pos: Vector3 = center_pos + offset
		var m: Mech = Mech.spawn_enemy(parent, edef, profile, pos, int(sp["seed"]), depth,
			opponent, is_riv, custom_loadout, str(sp.get("callsign", "")))
		if is_riv and rival != null:
			_apply_rival_tuning(m, rival)
		spawned.append(m)

	# Link shared squad roster so Repair Support heals squadmates and teammates coordinate.
	for m: Mech in spawned:
		var ai: EnemyMechAI = m.controller as EnemyMechAI
		if ai != null:
			ai.squad = spawned.duplicate()
	return spawned


static func _apply_rival_tuning(m: Mech, rival: RivalState) -> void:
	m.damage_resistances = rival.resistances()
	m.set_meta(&"is_rival", true)
	var mult: float = rival.escape_strength_mult()
	if mult > 1.001 and m.integrity != null:
		m.integrity.structure = m.stats.structure_max * mult
		for c: StringName in m.integrity.ids:
			m.integrity.hp[c] = float(m.integrity.hp[c]) * mult


## Briefing intel summary for a mech mission squad (Hangar Map & Briefing tab).
static func intel_lines(specs: Array[Dictionary], scouted: bool, rival: RivalState = null) -> PackedStringArray:
	var lines: PackedStringArray = []
	var has_rival: bool = specs.any(func(s: Dictionary) -> bool: return bool(s.get("is_rival", false)))
	if has_rival and rival != null:
		lines.append_array(rival.intel_lines(scouted))
		lines.append("")
	lines.append("[b]HOSTILE FORCE (%d MECH%s)[/b]" % [specs.size(), "S" if specs.size() != 1 else ""])
	for sp: Dictionary in specs:
		var arch: String = String(sp["archetype"]).to_upper()
		var tier_name: String = DropResolver.TIER_LABELS[clampi(int(sp["tier"]), 0, DropResolver.TIER_LABELS.size() - 1)]
		if scouted or bool(sp.get("is_rival", false)):
			lines.append("  • %s  [%s — %s]" % [str(sp["callsign"]), arch, tier_name])
		else:
			lines.append("  • %s  [%s — TIER UNCONFIRMED]" % [str(sp["callsign"]), arch])
	return lines
