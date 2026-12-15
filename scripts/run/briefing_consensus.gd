class_name BriefingConsensus
extends RefCounted
## Three-module briefing consensus readout (spec v2.1 1.8):
## Modules A, B, and C each produce deterministic confidence estimates for
## monster size, element, and threat from the mission seed, with noise that
## shrinks when Scout Intel is purchased (v2 5.5).

const MODULE_NAMES: PackedStringArray = ["MAGI-A (MELCHIOR)", "MAGI-B (BALTHASAR)", "MAGI-C (CASPER)"]
const ELEMENTS: PackedStringArray = ["KINETIC", "BIO-ACID", "THERMAL", "BIO-ELECTRIC"]
const SIZES: PackedStringArray = ["LIGHT", "STANDARD", "HEAVY", "COLOSSAL", "APEX"]


## Generates deterministic consensus data for a mission node and monster stats.
## Returns {modules: Array[Dictionary], agreement: float, summary_lines: PackedStringArray}.
static func evaluate(mission_seed: int, stats: MonsterStats, scouted: bool) -> Dictionary:
	var true_size: String = _true_size(stats)
	var true_elem: String = _true_element(stats)
	var true_threat: int = _true_threat(stats)
	var noise: float = 0.08 if scouted else 0.42
	var modules: Array[Dictionary] = []

	for i: int in 3:
		var rng := RandomNumberGenerator.new()
		rng.seed = hash([mission_seed, &"consensus", i])
		var size_ok: bool = scouted or rng.randf() > noise * 0.75
		var elem_ok: bool = scouted or rng.randf() > noise * 0.85
		var threat_delta: int = 0 if scouted else rng.randi_range(-1, 1)
		var size_est: String = true_size if size_ok else SIZES[rng.randi_range(0, SIZES.size() - 1)]
		var elem_est: String = true_elem if elem_ok else ELEMENTS[rng.randi_range(0, ELEMENTS.size() - 1)]
		var threat_est: int = clampi(true_threat + threat_delta, 1, 5)
		var base_conf: float = rng.randf_range(0.88, 0.99) if scouted else rng.randf_range(0.45, 0.76)
		modules.append({
			"name": MODULE_NAMES[i],
			"size": size_est,
			"element": elem_est,
			"threat": "T%d" % threat_est,
			"threat_num": threat_est,
			"confidence": roundi(base_conf * 100.0),
			"verdict": "CONFIRMED" if base_conf >= 0.82 else "PROVISIONAL",
		})

	var agree_hits: int = 0
	for k: String in ["size", "element", "threat"]:
		if modules[0][k] == modules[1][k] and modules[1][k] == modules[2][k]:
			agree_hits += 1
	var agreement: float = float(agree_hits) / 3.0
	var lines: PackedStringArray = ["[b]TACTICAL CONSENSUS (%s — %d%% AGREEMENT)[/b]" % [
		"SCOUT VERIFIED" if scouted else "REMOTE ESTIMATE", roundi(agreement * 100.0)]]
	for m: Dictionary in modules:
		lines.append("  %s:  SIZE %s  |  ELEM %s  |  THREAT %s  [%d%% %s]" % [
			m["name"], m["size"], m["element"], m["threat"], int(m["confidence"]), m["verdict"]])
	return {"modules": modules, "agreement": agreement, "summary_lines": lines}


static func _true_size(stats: MonsterStats) -> String:
	if stats == null:
		return "STANDARD"
	if stats.size_class != &"":
		return String(stats.size_class).to_upper()
	if stats.body_scale >= 1.15:
		return "APEX"
	if stats.body_scale >= 0.95:
		return "COLOSSAL"
	return "HEAVY"


static func _true_element(stats: MonsterStats) -> String:
	if stats == null:
		return "KINETIC"
	for a: AttackStats in stats.attacks:
		if a.damage_type == DamageInfo.Type.ACID:
			return "BIO-ACID"
		if a.damage_type == DamageInfo.Type.SHOCK:
			return "BIO-ELECTRIC"
		if a.damage_type == DamageInfo.Type.FIRE or a.damage_type == DamageInfo.Type.PLASMA:
			return "THERMAL"
	return "KINETIC"


static func _true_threat(stats: MonsterStats) -> int:
	if stats == null:
		return 3
	var t: int = 2 + clampi(stats.traits.size(), 0, 2)
	if stats.body_scale >= 1.1:
		t += 1
	return clampi(t, 1, 5)
