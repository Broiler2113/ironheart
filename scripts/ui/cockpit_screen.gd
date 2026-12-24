class_name CockpitScreen
extends Control
## One diegetic console screen (spec v2.1 1.2, 2.3), drawn into a SubViewport
## that the Cockpit maps onto a 3D quad. Every cockpit implements all 7
## required screens S1..S7:
##   S1 SCHEMATIC  - mech silhouette, per-component state, armor marks, repair
##   S2 TACTICAL   - top-down map, footprints, objectives, blips, support table
##   S3 ANALYSIS   - target scan intel, adaptation, qualitative part state (NO HEALTH)
##   S4 SYSTEMS    - power, heat, weight/draw, weapons/ammo, boost/jets, sync, reserve
##   S5 COMMS      - sound-only comms waveform + subtitles, mission objective
##   S6 SUPPORT    - support deck cooldowns, charges, call-in readiness
##   S7 FEED       - PiP / rear / drone telemetry, phase cut-ins, pilot vitals
##
## `data` is gathered from the live game and is all `_draw()` uses, so unit
## tests and scenarios can inspect exactly what is on screen.

enum Kind { SCHEMATIC, TACTICAL, ANALYSIS, SYSTEMS, COMMS, SUPPORT, FEED }

## Backwards-compatible aliases for v2 test/code readability.
const KIND_RADAR: int = Kind.TACTICAL
const KIND_POWER: int = Kind.SYSTEMS

const SCREEN_IDS: Array[StringName] = [&"S1", &"S2", &"S3", &"S4", &"S5", &"S6", &"S7"]
const TITLES: Array[String] = ["S1 SCHEMATIC", "S2 TACTICAL", "S3 ANALYSIS", "S4 SYSTEMS", "S5 COMMS", "S6 SUPPORT", "S7 FEED"]
const SIZE := Vector2i(320, 200)
const REFRESH_HZ: float = 15.0
const RADAR_RANGE: float = 320.0
## Buildings farther than this (centre to the mech) are off the tactical
## screen: its corners are under two radar ranges out, plus a block.
const TACTICAL_REACH: float = RADAR_RANGE * 2.0 + 60.0
const BLOCKS: Dictionary = {
	&"sensors": Rect2(146, 28, 28, 14), &"cockpit": Rect2(136, 44, 48, 24),
	&"torso": Rect2(120, 70, 80, 52), &"reactor": Rect2(148, 86, 24, 22),
	&"left_arm": Rect2(84, 72, 32, 58), &"right_arm": Rect2(204, 72, 32, 58),
	&"legs": Rect2(128, 126, 64, 56),
}
## Scanlines and vignette over everything a screen draws (shader code, v2.4 1.2).
static var CRT: ShaderMaterial = _crt()
const MONSTER_ROWS: Array[StringName] = [&"head", &"jaw", &"left_arm", &"right_arm", &"tail", &"left_leg", &"right_leg"]

var kind: int = Kind.SCHEMATIC
var screen_id: StringName = &"S1"
var mech: Mech = null
var data: Dictionary = {}
var dead: bool = false
var power_dim: float = 1.0

var _emp_left: float = 0.0
var _refresh: float = 0.0
var _clock: float = 0.0
var _font: Font = null
var _rng := RandomNumberGenerator.new()
var _comms_queue: Array = []  ## [speaker, body, time_left]
var _objective: String = ""
var _phase_cutin_left: float = 0.0
var _phase_cutin_text: String = ""


func _ready() -> void:
	_font = IconLibrary.hud_font("ui.font.hud_mono")
	material = CRT
	size = Vector2(SIZE)
	screen_id = SCREEN_IDS[clampi(kind, 0, SCREEN_IDS.size() - 1)]
	_refresh = float(kind) * (1.0 / float(SCREEN_IDS.size())) / REFRESH_HZ
	Events.emp_hit.connect(func(d: float) -> void: _emp_left = maxf(_emp_left, d))
	Events.comms.connect(_on_comms)
	Events.objective_changed.connect(func(text: String) -> void: _objective = text)
	Events.phase_changed.connect(func(_old: int, new_p: int) -> void:
		_phase_cutin_text = tr("PHASE %d") % new_p
		_phase_cutin_left = 3.0)


func _on_comms(text: String, duration: float) -> void:
	var speaker: String = "CONTROL"
	var body: String = text
	var idx: int = text.find(":")
	if idx > 0 and idx < 22:
		speaker = text.substr(0, idx).strip_edges().to_upper()
		body = text.substr(idx + 1).strip_edges()
	if _comms_queue.size() >= 4:
		_comms_queue.remove_at(1)
	_comms_queue.append([speaker, body, maxf(duration, 1.0), text])


func comms_text() -> String:
	return str(_comms_queue[0][3]) if not _comms_queue.is_empty() else ""


func objective_text() -> String:
	return _objective


func _process(delta: float) -> void:
	var probe_t0: int = PerfProbe.start()
	_probed_process(delta)
	PerfProbe.stop(&"cockpit_screen.process", probe_t0)


func _probed_process(delta: float) -> void:
	_clock += delta
	_emp_left = maxf(_emp_left - delta, 0.0)
	_phase_cutin_left = maxf(_phase_cutin_left - delta, 0.0)
	if not _comms_queue.is_empty():
		_comms_queue[0][2] = float(_comms_queue[0][2]) - delta
		if float(_comms_queue[0][2]) <= 0.0:
			_comms_queue.pop_front()
	_refresh -= delta
	if mech == null or not is_instance_valid(mech) or _refresh > 0.0:
		return
	_refresh = maxf(_refresh, -0.05) + 1.0 / REFRESH_HZ
	power_dim = clampf(mech.power.pool_mult if mech.power else 1.0, 0.25, 1.0)
	if mech.heat and mech.heat.is_overheated():
		power_dim = minf(power_dim, 0.45)
	gather_now()
	queue_redraw()
	var vp := get_parent() as SubViewport
	if vp:
		vp.render_target_update_mode = SubViewport.UPDATE_ONCE


func gather_now() -> void:
	if mech == null or not is_instance_valid(mech):
		return
	match kind:
		Kind.SCHEMATIC:
			data = _schematic()
		Kind.TACTICAL:
			data = _tactical()
		Kind.ANALYSIS:
			data = _analysis()
		Kind.SYSTEMS:
			data = _systems()
		Kind.COMMS:
			data = _comms()
		Kind.SUPPORT:
			data = _support()
		Kind.FEED:
			data = _feed()


func emp_active() -> bool:
	return _emp_left > 0.0


# --- gather -------------------------------------------------------------------------

func _schematic() -> Dictionary:
	var it: MechIntegrity = mech.integrity
	var parts: Dictionary = {}
	var mark_counts: Dictionary = {}
	for c: StringName in it.ids:
		parts[c] = 0.0 if it.destroyed(c) else it.fraction(c)
		mark_counts[c] = (it.marks[c] as DamageMarks).size() if it.marks.has(c) else 0
	var sel: StringName = it.menu_entry() if it.menu_open else &""
	var hov: StringName = mech.cockpit.hover_schematic_part if mech.cockpit else &""
	return {
		"parts": parts,
		"marks": mark_counts,
		"structure": it.structure / maxf(mech.stats.structure_max, 1.0),
		"repairing": it.repairing,
		"repair_left": it.repair_left,
		"repair_duration": mech.stats.repair_duration,
		"menu_open": it.menu_open,
		"menu_index": it.menu_index,
		"selected_part": sel,
		"hover_part": hov,
		"charges": it.charges,
		"damaged": mech.stats.damaged_threshold,
		"heat_warn": mech.heat.is_warning(),
		"overheated": mech.heat.is_overheated(),
	}


## Maps a pixel position on S1 SCHEMATIC to its mech component id (or &"").
## Reactor is tested before torso because its box sits inside the torso box.
static func schematic_part_at(px: Vector2) -> StringName:
	for c: StringName in [&"reactor", &"sensors", &"cockpit", &"left_arm", &"right_arm", &"legs", &"torso"]:
		var r: Rect2 = BLOCKS[c] as Rect2
		if r.grow(4.0).has_point(px):
			return c
	return &""


func _tactical() -> Dictionary:
	var yaw: float = mech.torso_world_yaw()
	var origin: Vector3 = mech.global_position
	var d: Dictionary = {
		"noise": mech.integrity.hud_degradation(),
		"blank": not mech.integrity.lock_enabled(),
		"monster": null,
		"hostiles": [],
		"friendlies": [],
		"objectives": [],
		"danger_zones": [],
		"buildings": [],
		"hazards": [],
		"fires": [],
		"mark": null,
		"weather": WeatherManager.forecast(),
		# World x, z to the radar frame _local() gives (building outlines stay in world space).
		"view": Transform2D(yaw, Vector2.ONE, 0.0, Vector2.ZERO) * Transform2D(0.0, -Vector2(origin.x, origin.z)),
	}
	if mech.support and mech.support.mark.is_finite():
		d["mark"] = _local(mech.support.mark, origin, yaw)
	var mon: Node3D = GameState.monster
	if mon and is_instance_valid(mon):
		var m_local: Vector2 = _local(mon.global_position, origin, yaw)
		d["monster"] = m_local
		d["monster_fwd"] = _local(mon.global_position - mon.global_basis.z * 30.0, origin, yaw)
		(d["hostiles"] as Array).append(m_local)
	for em: Node3D in GameState.enemy_mechs:
		if is_instance_valid(em) and not bool(em.get("destroyed")):
			(d["hostiles"] as Array).append(_local(em.global_position, origin, yaw))
	if GameState.mission and GameState.mission.beacon and is_instance_valid(GameState.mission.beacon):
		(d["objectives"] as Array).append(_local(GameState.mission.beacon.global_position, origin, yaw))
	var city := GameState.city as City
	if city:
		for b: Building in city.buildings:
			if b.grid.alive_count == 0 or _xz_dist(b.global_position, origin) > TACTICAL_REACH:
				continue
			(d["buildings"] as Array).append([b.outline(), b.destroyed])
		if city.prop_field != null:
			for p: Prop in city.prop_field.hazards:
				if not p.broken:
					(d["hazards"] as Array).append([_local(p.global_position, origin, yaw), p.stats.blast_type == DamageInfo.Type.SHOCK])
		for f: Fire in city.fires():
			(d["fires"] as Array).append(_local(f.global_position, origin, yaw))
	return d


static func _xz_dist(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


static func radar_world(px: Vector2, origin: Vector3, yaw: float) -> Vector3:
	var s := Vector2(SIZE)
	var v: Vector2 = (px - Vector2(s.x * 0.5, s.y * 0.55)) / (s.y * 0.5 / RADAR_RANGE)
	return origin + Vector3(v.x * cos(yaw) + v.y * sin(yaw), 0.0, -v.x * sin(yaw) + v.y * cos(yaw))


static func _local(world: Vector3, origin: Vector3, yaw: float) -> Vector2:
	var rel: Vector3 = world - origin
	return Vector2(rel.x * cos(yaw) - rel.z * sin(yaw), rel.x * sin(yaw) + rel.z * cos(yaw))


## S3 Analysis (spec v2.1 1.2, 1.5): scan intel, adaptation resistances,
## traits, known weak points and qualitative part states. ZERO health values,
## ZERO HP bars, ZERO percentages.
func _analysis() -> Dictionary:
	var mon := GameState.monster as Monster
	if mon == null or not is_instance_valid(mon):
		return {
			"target_name": tr("NO TARGET"),
			"size_class": "--",
			"element": "--",
			"traits": [],
			"abilities": [],
			"weak_points": [],
			"rows": [],
			"state": tr("SCANNING"),
			"phase": GameState.phase,
			"adapt": "",
			"scan_progress": 0.0,
		}
	var m: MonsterDamageModel = mon.model
	var rows: Array = []
	var weak_points: Array[String] = []
	for id: StringName in MONSTER_ROWS:
		if not m.parts.has(id):
			continue
		var vis: Dictionary = m.part_visual_state(id)
		rows.append([mon.stats.part_name(id), str(vis["label"]), int(vis["tier"])])
	rows.append([tr("PLATES"), tr("%d SHED") % m.broken_plates(), m.broken_plates()])
	var core_vis: Dictionary = m.part_visual_state(&"core")
	rows.append([tr("CORE"), tr(str(core_vis["label"])), int(core_vis["tier"])])
	if m.core_exposed():
		weak_points.append(tr("CORE"))
	if not bool(m.broken.get(&"head", false)):
		weak_points.append(tr("EYES / HEAD"))
	var state: String = tr("COLLAPSED" if m.is_collapsed() else ("STAGGERED" if m.is_staggered() else "ACTIVE"))
	var brain: MonsterBrain = mon.ai.brain
	if brain and brain.current and (brain.state == MonsterBrain.State.TELEGRAPH or brain.state == MonsterBrain.State.ATTACK):
		state = String(brain.current.id).to_upper().replace("_", " ")
	var size_lbl: String = String(mon.stats.size_class).to_upper()
	var scan_prog: float = 1.0 if RunState.scouted else 0.0
	if mech and mech.scan:
		scan_prog = maxf(scan_prog, 1.0 if mech.scan.is_scanned(&"monster") else mech.scan.progress)
	var traits: Array[String] = []
	var abilities: Array[String] = []
	if mon.stats and scan_prog >= 0.99:
		for trait_id: StringName in mon.stats.traits:
			if traits.size() < 3:
				traits.append(String(trait_id).to_upper().replace("_", " "))
		for wp: String in mon.stats.weak_points:
			if not weak_points.has(wp.to_upper()):
				weak_points.append(wp.to_upper())
		for atk: AttackStats in mon.stats.attacks:
			if atk and abilities.size() < 4:
				abilities.append(atk.label())
	return {
		"target_name": GameInfo.monster_name(),
		"size_class": size_lbl if scan_prog >= 0.5 else tr("SCANNING %d%%") % roundi(scan_prog * 100.0),
		"element": tr(("BIO-THERMAL" if mon.stats.skin_hue > 0.0 else "KINETIC") if scan_prog >= 0.99 else "ANALYSING"),
		"traits": traits,
		"abilities": abilities,
		"weak_points": weak_points,
		"rows": rows,
		"state": state,
		"phase": GameState.phase,
		"adapt": HudCanvas.adapt_text(m.adaptation),
		"scan_progress": scan_prog,
	}


func _systems() -> Dictionary:
	var w: MechWeapons = mech.weapons
	var left_str: String = "%s %s" % [String(w.left.stats.id).to_upper().left(8), w.left.status()] if w and w.left else "--"
	var right_str: String = "%s %s" % [String(w.right.stats.id).to_upper().left(8), w.right.status()] if w and w.right else "--"
	var od_text: String = tr("READY")
	if mech.overdrive:
		match mech.overdrive.state:
			Overdrive.State.ACTIVE:
				od_text = tr("ACT %.1fs") % mech.overdrive.left
			Overdrive.State.MELTDOWN:
				od_text = tr("MELTDOWN")
			Overdrive.State.COOLDOWN:
				od_text = tr("CD %d%%") % int(mech.overdrive.gauge() * 100.0)
	return {
		"alloc": mech.power.allocation,
		"mult": Vector3(mech.power.mult(0), mech.power.mult(1), mech.power.mult(2)),
		"heat": mech.heat.fraction(),
		"overheated": mech.heat.is_overheated(),
		"warning": mech.heat.is_warning(),
		"boost": mech.boost.level() / maxf(float(mech.boost.max_charges), 1.0),
		"jets": mech.jets.fuel,
		"shield": mech.shield.capacity / maxf(mech.shield.capacity_max, 1.0),
		"shield_broken": mech.shield.is_broken(),
		"ammo": int(w.ammo) if w else 0,
		"ammo_max": w.missiles.ammo_max if w and w.missiles else 0,
		"left_arm": left_str,
		"right_arm": right_str,
		"overdrive": od_text,
		"sync": mech.get(&"sync_ratio") if mech.get(&"sync_ratio") != null else 80.0,
		"emergency_left": mech.get(&"emergency_power_left") if mech.get(&"emergency_power_left") != null else -1.0,
		"weight": mech.stats.loadout_weight,
		"capacity": mech.stats.weight_capacity,
		"class": StatResolver.WeightClass.keys()[mech.stats.weight_class],
		"draw": mech.stats.power_draw,
		"output": mech.stats.reactor_output,
	}


func _comms() -> Dictionary:
	var speaker: String = "STANDBY"
	var body: String = ""
	var active: bool = not _comms_queue.is_empty()
	if active:
		speaker = str(_comms_queue[0][0])
		body = str(_comms_queue[0][1])
	var mission_status: String = ""
	var bonus_line: String = ""
	if GameState.mission and GameState.mission.objective:
		mission_status = GameState.mission.objective.status()
		if GameState.mission.bonus != &"":
			bonus_line = MissionObjective.bonus_text(GameState.mission.bonus).to_upper()
	return {
		"active": active,
		"speaker": speaker,
		"body": body,
		"full_line": comms_text(),
		"objective": _objective,
		"mission_status": mission_status,
		"bonus": bonus_line,
	}


func _support() -> Dictionary:
	var items: Array = []
	if mech.support and mech.support.deck:
		var deck: SupportDeck = mech.support.deck
		for i: int in deck.slots.size():
			var key: String = Bindings.key(StringName("support_%d" % (i + 1))) if i < 4 else "-"
			items.append({
				"key": key,
				"name": deck.slots[i].def.display_name.to_upper(),
				"status": deck.status(i),
				"ready": deck.ready(i),
			})
	return {"slots": items, "mark_set": mech.support != null and mech.support.mark.is_finite()}


func _feed() -> Dictionary:
	var mode: int = Settings.s7_feed_mode
	var dmg_frac: float = 1.0 - clampf(mech.integrity.structure / maxf(mech.stats.structure_max, 1.0), 0.0, 1.0)
	var sync_val: float = float(mech.get(&"sync_ratio")) if mech.get(&"sync_ratio") != null else 80.0
	var bpm: int = clampi(roundi(72.0 + dmg_frac * 65.0 + maxf(sync_val - 80.0, 0.0) * 0.4 + mech.heat.fraction() * 28.0), 58, 195)
	var stress: float = clampf(dmg_frac * 0.7 + mech.heat.fraction() * 0.3 + (0.2 if mech.cockpit and mech.cockpit.alert != MechIntegrity.Alert.NORMAL else 0.0), 0.0, 1.0)
	var rear_threat: bool = false
	if GameState.monster and is_instance_valid(GameState.monster):
		var to_m: Vector3 = (GameState.monster.global_position - mech.global_position).normalized()
		rear_threat = mech.aim_direction().dot(to_m) < -0.2
	return {
		"mode": mode,
		"bpm": bpm,
		"stress": stress,
		"sync": sync_val,
		"rear_threat": rear_threat,
		"cutin": _phase_cutin_text if _phase_cutin_left > 0.0 else "",
	}


# --- draw ---------------------------------------------------------------------------

static func _crt() -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = preload("res://shaders/screen_crt.gdshader")
	return m


func _draw() -> void:
	var probe_t0: int = PerfProbe.start()
	_probed_draw()
	PerfProbe.stop(&"cockpit_screen.draw", probe_t0)


func _probed_draw() -> void:
	var pal: Dictionary = Settings.hud_colors()
	var bg: Color = pal["bg"] as Color
	var fg: Color = (pal["primary"] as Color) * Settings.hud_brightness * power_dim
	var sec: Color = (pal["secondary"] as Color) * Settings.hud_brightness * power_dim
	var dim := Color(fg.r, fg.g, fg.b, 0.42)
	var warn: Color = (pal["alert"] as Color) * Settings.hud_brightness * power_dim
	var crit: Color = (pal["danger"] as Color) * Settings.hud_brightness * power_dim
	var friendly: Color = (pal["friendly"] as Color) * Settings.hud_brightness * power_dim

	HudDraw.flat(self, Rect2(Vector2.ZERO, size), bg)
	if dead:
		_text(Vector2(104, 106), tr("NO SIGNAL"), crit, 18)
		return
	if _emp_left > 0.0:
		_static(1.0, fg)
		_text(Vector2(92, 108), tr("SIGNAL LOST"), crit, 22)
		return
	_text(Vector2(8, 16), tr(TITLES[kind]), dim, 12)
	HudDraw.flat(self, Rect2(Vector2.ZERO, size).grow(-1.0), dim, false, 2.0)
	if data.is_empty():
		return
	match kind:
		Kind.SCHEMATIC:
			_draw_schematic(fg, sec, dim, warn, crit)
		Kind.TACTICAL:
			_draw_tactical(fg, sec, dim, warn, crit, friendly)
		Kind.ANALYSIS:
			_draw_analysis(fg, sec, dim, warn, crit)
		Kind.SYSTEMS:
			_draw_systems(fg, sec, dim, warn, crit, friendly)
		Kind.COMMS:
			_draw_comms(fg, sec, dim, warn, friendly)
		Kind.SUPPORT:
			_draw_support(fg, sec, dim, warn, friendly)
		Kind.FEED:
			_draw_feed(fg, sec, dim, warn, crit, friendly)


func _col(f: float, threshold: float, fg: Color, warn: Color, crit: Color) -> Color:
	if f <= 0.0:
		return crit
	return warn if f < threshold else fg


## An outline of line pieces around `r`.
func _outline(r: Rect2, col: Color, width: float = 2.0) -> void:
	HudDraw.flat(self, r, col, false, width)


## A gauge: dark track, flat fill over `f`, thin outline.
func _bar(r: Rect2, f: float, col: Color, vertical: bool = false) -> void:
	f = clampf(f, 0.0, 1.0)
	HudDraw.flat(self, r, Color(0.0, 0.0, 0.0, 0.5))
	var lit: Rect2 = Rect2(r.position.x, r.end.y - r.size.y * f, r.size.x, r.size.y * f) if vertical \
		else Rect2(r.position, Vector2(r.size.x * f, r.size.y))
	if f > 0.0:
		HudDraw.flat(self, lit, Color(col, 0.8))
	_outline(r, col, 1.0)


func _draw_schematic(fg: Color, sec: Color, dim: Color, warn: Color, crit: Color) -> void:
	var parts: Dictionary = data["parts"]
	var marks: Dictionary = data.get("marks", {})
	var menu_open: bool = bool(data.get("menu_open", false))
	var sel_part: StringName = data.get("selected_part", &"") as StringName
	var hov_part: StringName = data.get("hover_part", &"") as StringName
	var rep_part: StringName = data.get("repairing", &"") as StringName
	var pulse: bool = fmod(_clock * 4.0, 1.0) < 0.65
	for c: StringName in BLOCKS:
		if not parts.has(c):
			continue
		var f: float = float(parts[c])
		var r: Rect2 = BLOCKS[c]
		var col: Color = _col(f, float(data["damaged"]), sec, warn, crit)
		HudDraw.flat(self, r, Color(col, 0.25 + 0.5 * f))
		_outline(r, col)
		var mc: int = int(marks.get(c, 0))
		if mc > 0:
			_text(r.position + Vector2(3, 12), "x%d" % mc, warn, 10)
		if rep_part == c:
			_outline(r.grow(3.5), fg if pulse else warn)
		elif (menu_open and sel_part == c) or (not menu_open and hov_part == c):
			_outline(r.grow(3.0), fg if pulse else sec)
	var s: float = float(data["structure"])
	_bar(Rect2(256, 36, 14, 140), s, _col(s, 0.25, fg, warn, crit), true)
	_text(Vector2(246, 192), tr("STR"), dim, 11)
	_text(Vector2(8, 190), tr("REPAIR x%d") % int(data["charges"]), fg if int(data["charges"]) > 0 else crit, 13)
	if rep_part != &"":
		_text(Vector2(98, 190), tr("FIX %s %.1fs") % [tr(MechIntegrity.part_label(rep_part)), float(data.get("repair_left", 0.0))], fg, 12)
	elif menu_open:
		var lbl: String = tr("CANCEL") if sel_part == &"" else "%s %d%%" % [tr(MechIntegrity.part_label(sel_part)), roundi(float(parts.get(sel_part, 0.0)) * 100.0)]
		_text(Vector2(98, 190), tr("PICK: %s") % lbl, fg if pulse else warn, 12)
	elif hov_part != &"":
		_text(Vector2(98, 190), tr("CLICK: %s") % tr(MechIntegrity.part_label(hov_part)), sec, 12)
	elif bool(data.get("overheated", false)):
		_text(Vector2(105, 190), tr("OVERHEAT"), crit, 12)
	elif bool(data.get("heat_warn", false)):
		_text(Vector2(105, 190), tr("HEAT WARN"), warn, 12)


func _draw_tactical(fg: Color, sec: Color, dim: Color, warn: Color, crit: Color, friendly: Color) -> void:
	if bool(data["blank"]):
		_static(0.35, fg)
		_text(Vector2(96, 108), tr("NO RADAR"), crit, 20)
		return
	var c := Vector2(size.x * 0.5, size.y * 0.55)
	var k: float = (size.y * 0.5) / RADAR_RANGE
	var noise: float = float(data["noise"])
	for r: float in [0.33, 0.66, 1.0]:
		HudDraw.arc(self, c, RADAR_RANGE * r * k, 1.0, dim)
	draw_set_transform_matrix(Transform2D(0.0, Vector2(k, k), 0.0, c) * (data["view"] as Transform2D))
	for b: Array in data["buildings"]:
		HudDraw.path(self, b[0] as PackedVector2Array, 1.0 / k, Color(fg, 0.18) if bool(b[1]) else Color(fg, 0.45))
	draw_set_transform_matrix(Transform2D.IDENTITY)
	for h: Array in data["hazards"]:
		var hp: Vector2 = c + (h[0] as Vector2) * k
		HudDraw.poly(self, PackedVector2Array([hp + Vector2(0, -4), hp + Vector2(4, 3), hp + Vector2(-4, 3)]), friendly if bool(h[1]) else warn)
	for f: Vector2 in data["fires"]:
		HudDraw.dot(self, c + f * k, 2.5, warn)
	for obj: Vector2 in data.get("objectives", []):
		_outline(Rect2(c + obj * k - Vector2(4, 4), Vector2(8, 8)), friendly, 1.5)
	HudDraw.poly(self, PackedVector2Array([c + Vector2(0, -7), c + Vector2(5, 5), c + Vector2(-5, 5)]), sec)
	if data["mark"] != null:
		var mk: Vector2 = c + (data["mark"] as Vector2) * k
		HudDraw.seg(self, mk - Vector2(5, 5), mk + Vector2(5, 5), 2.0, friendly)
		HudDraw.seg(self, mk - Vector2(5, -5), mk + Vector2(5, -5), 2.0, friendly)
	if data["monster"] != null:
		var jitter := Vector2(_rng.randf_range(-1.0, 1.0), _rng.randf_range(-1.0, 1.0)) * noise * 30.0
		var mp: Vector2 = c + ((data["monster"] as Vector2) + jitter) * k
		var edge: float = minf(size.x, size.y) * 0.5 - 6.0
		if mp.distance_to(c) > edge:
			mp = c + (mp - c).normalized() * edge
		HudDraw.dot(self, mp, 6.0, crit, 14)
		HudDraw.seg(self, mp, c + (data["monster_fwd"] as Vector2) * k, 2.0, crit)
	_text(Vector2(8, 194), tr(str(data.get("weather", "")).to_upper()).left(24), dim, 10)
	if noise > 0.0:
		_static(noise * 0.5, fg)


## S3 Analysis drawing: qualitative condition tags, weak points, adaptation,
## size class and element. NEVER draws any enemy health bar or number.
func _draw_analysis(fg: Color, sec: Color, dim: Color, warn: Color, crit: Color) -> void:
	_text(Vector2(108, 16), tr("PH %d  %s") % [int(data["phase"]), str(data["size_class"])], warn, 11)
	_text(Vector2(8, 32), "%s  [%s]" % [str(data["target_name"]), str(data["state"])], fg, 12)
	var y: float = 48.0
	for row: Array in data["rows"]:
		var note: String = str(row[1])
		var tier: int = int(row[2])
		var col: Color = crit if (note == "SEVERED" or note == "EXPOSED" or tier >= 3) else (warn if tier >= 1 else sec)
		_text(Vector2(8, y), str(row[0]), dim, 11)
		_text(Vector2(128, y), tr(note), col, 11)
		y += 14.0
		if y > 162.0:
			break
	var wp: Array = data.get("weak_points", [])
	if not wp.is_empty():
		_text(Vector2(8, 178), tr("WEAK: ") + ", ".join(wp), warn, 11)
	var adapt: String = str(data.get("adapt", ""))
	if adapt != "":
		_text(Vector2(8, 193), adapt, crit, 11)


func _draw_systems(fg: Color, sec: Color, dim: Color, warn: Color, crit: Color, friendly: Color) -> void:
	var al: Vector3 = data["alloc"]
	var names: Array[String] = ["WPN", "SHD", "MOB"]
	for i: int in 3:
		var x: float = 12.0 + 30.0 * float(i)
		_bar(Rect2(x, 32, 18, 86), al[i], friendly, true)
		_text(Vector2(x - 1.0, 132), tr(names[i]), dim, 10)
	var heat: float = float(data["heat"])
	var hc: Color = crit if bool(data["overheated"]) else (warn if bool(data["warning"]) else fg)
	_bar(Rect2(108, 32, 20, 86), heat, hc, true)
	_text(Vector2(105, 132), tr("HT"), hc, 10)
	_bar(Rect2(136, 32, 14, 86), float(data["shield"]), crit if bool(data["shield_broken"]) else friendly, true)
	_text(Vector2(134, 132), tr("SH"), dim, 10)
	_bar(Rect2(158, 32, 14, 86), float(data["boost"]), sec, true)
	_text(Vector2(156, 132), tr("BS"), dim, 10)
	_bar(Rect2(180, 32, 14, 86), float(data["jets"]), fg, true)
	_text(Vector2(178, 132), tr("JT"), dim, 10)
	_text(Vector2(204, 44), "L:%s" % str(data["left_arm"]), fg, 10)
	_text(Vector2(204, 58), "R:%s" % str(data["right_arm"]), fg, 10)
	_text(Vector2(204, 74), tr("MSL %d/%d") % [int(data["ammo"]), int(data["ammo_max"])], fg if int(data["ammo"]) > 0 else crit, 11)
	_text(Vector2(204, 90), tr("OD %s") % str(data["overdrive"]), warn, 10)
	_text(Vector2(204, 106), tr("SYNC %d%%") % roundi(float(data["sync"])), sec, 11)
	var em: float = float(data.get("emergency_left", -1.0))
	if em >= 0.0:
		_text(Vector2(204, 122), tr("RES %02d:%02d") % [int(em / 60.0), int(em) % 60], crit, 11)
	var weight: float = float(data["weight"])
	var over: bool = weight > float(data["capacity"])
	_text(Vector2(12, 156), tr("WT %s %d/%dt") % [String(data["class"]).left(1), int(weight), int(data["capacity"])], crit if over else fg, 11)
	var used: float = float(data["draw"])
	_text(Vector2(12, 174), tr("PWR %d/%d") % [int(used), int(data["output"])], crit if used > float(data["output"]) else fg, 11)


func _draw_comms(fg: Color, sec: Color, dim: Color, warn: Color, friendly: Color) -> void:
	# Sound-only comms window: black box, speaker name, animated waveform, no portraits (spec 1.7).
	var active: bool = bool(data["active"])
	var box := Rect2(8, 24, 304, 62)
	HudDraw.flat(self, box, Color(0.0, 0.0, 0.0, 0.92))
	_outline(box, friendly if active else dim, 1.5)
	_text(Vector2(14, 40), tr("SOUND ONLY // ") + tr(str(data["speaker"])), friendly if active else dim, 11)
	var amp: float = 14.0 if active else 1.5
	var pts := PackedVector2Array()
	for i: int in 44:
		var wave: float = sin(_clock * 14.0 + float(i) * 0.7) * cos(_clock * 5.0 + float(i) * 0.3) * amp
		pts.append(Vector2(16.0 + float(i) * 6.6, 64.0 + wave))
	HudDraw.path(self, pts, 1.5, sec if active else dim)
	var body: String = str(data["body"])
	if body != "":
		_text(Vector2(10, 108), body.left(38), fg, 12)
		if body.length() > 38:
			_text(Vector2(10, 124), body.substr(38, 38), fg, 12)
	var obj: String = str(data["objective"])
	if obj != "":
		_text(Vector2(10, 152), tr("OBJ: ") + obj.left(34), warn, 11)
	var ms: String = str(data["mission_status"])
	if ms != "":
		_text(Vector2(10, 170), ms.left(38), friendly, 11)
	var bon: String = str(data["bonus"])
	if bon != "":
		_text(Vector2(10, 188), tr("BONUS: ") + bon.left(30), dim, 10)


func _draw_support(_fg: Color, sec: Color, dim: Color, warn: Color, friendly: Color) -> void:
	var slots: Array = data.get("slots", [])
	var y: float = 38.0
	if slots.is_empty():
		_text(Vector2(12, 60), tr("NO SUPPORTS ASSIGNED"), dim, 12)
	for entry: Dictionary in slots:
		var is_ready: bool = bool(entry["ready"])
		var col: Color = friendly if is_ready else dim
		_text(Vector2(10, y), "[%s] %s" % [str(entry["key"]), tr(str(entry["name"])).left(18)], col, 12)
		_text(Vector2(226, y), tr(str(entry["status"])), sec if is_ready else warn, 12)
		y += 30.0
	var mark_set: bool = bool(data.get("mark_set", false))
	_text(Vector2(10, 186), tr("MAP MARK: %s") % tr("SET" if mark_set else "RETICLE"), friendly if mark_set else dim, 11)


func _draw_feed(fg: Color, sec: Color, dim: Color, warn: Color, crit: Color, friendly: Color) -> void:
	var cutin: String = str(data.get("cutin", ""))
	var view := Rect2(14, 46, 292, 118)
	if cutin != "":
		HudDraw.flat(self, Rect2(8, 30, 304, 150), Color(crit, 0.25))
		_outline(Rect2(8, 30, 304, 150), crit)
		_text(Vector2(86, 112), cutin, crit, 28)
		return
	var mode: int = int(data.get("mode", 0))
	if mode == Settings.S7FeedMode.REAR_CAM:
		_text(Vector2(12, 36), tr("REAR OPTIC FEED"), friendly, 12)
		HudDraw.flat(self, view, Color(fg, 0.08))
		_outline(view, dim, 1.0)
		var rear: bool = bool(data["rear_threat"])
		_text(Vector2(76, 110), tr("HOSTILE BEHIND" if rear else "REAR SECTOR CLEAR"), crit if rear else sec, 15)
	elif mode == Settings.S7FeedMode.DRONE_CAM:
		_text(Vector2(12, 36), tr("OVERWATCH DRONE FEED"), friendly, 12)
		HudDraw.flat(self, view, Color(friendly, 0.08))
		_outline(view, friendly, 1.0)
		_text(Vector2(66, 110), tr("TELEMETRY ACTIVE"), sec, 14)
	else:
		# Pilot Vitals (spec v2.1 1.8): cosmetic HR + stress + ECG trace.
		var bpm: int = int(data["bpm"])
		var stress: float = float(data["stress"])
		var col: Color = crit if stress > 0.7 else (warn if stress > 0.4 else sec)
		_text(Vector2(12, 38), tr("PILOT VITALS"), dim, 11)
		_text(Vector2(12, 62), tr("HR %d BPM") % bpm, col, 18)
		_text(Vector2(170, 62), tr("SYNC %d%%") % roundi(float(data["sync"])), fg, 16)
		var ecg := PackedVector2Array()
		var freq: float = float(bpm) / 60.0
		for i: int in 48:
			var ph: float = fposmod(_clock * freq + float(i) * 0.08, 1.0)
			var spike: float = 0.0
			if ph > 0.44 and ph < 0.48:
				spike = -24.0
			elif ph >= 0.48 and ph < 0.52:
				spike = 12.0
			elif ph > 0.56 and ph < 0.64:
				spike = -6.0
			ecg.append(Vector2(12.0 + float(i) * 6.2, 116.0 + spike))
		HudDraw.path(self, ecg, 2.0, col)
		_text(Vector2(12, 160), tr("STRESS"), dim, 11)
		_bar(Rect2(72, 149, 226, 12), stress, col)


## Signal noise: the static pattern at a random offset, stronger with `amount`.
func _static(amount: float, fg: Color) -> void:
	var off := Vector2(_rng.randf() * 256.0, _rng.randf() * 256.0)
	HudDraw.pattern(self, &"static", Rect2(Vector2.ZERO, size), Color(fg, clampf(amount, 0.0, 1.0) * 0.8), 48.0, off)


func _text(pos: Vector2, s: String, col: Color, fs: int) -> void:
	var scaled_fs: int = maxi(roundi(float(fs) * clampf(Settings.hud_scale, 0.8, 1.35)), 8)
	draw_string(_font, pos, s, HORIZONTAL_ALIGNMENT_LEFT, -1, scaled_fs, col)
