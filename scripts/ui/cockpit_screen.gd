class_name CockpitScreen
extends Control
## One diegetic console screen (spec v2.1 1.2, 2.3), drawn into a SubViewport
## that the Cockpit maps onto a 3D quad. Every cockpit implements all 7
## required screens S1..S7, with drawings of the game's own models (ScreenArt),
## icons and gauges rather than text:
##   S1 SCHEMATIC  - the mech, each component in its condition's colour, armor,
##                   damage marks, structure, field repairs
##   S2 TACTICAL   - top-down map: footprints, hazards, fires, danger zones, the
##                   mech and its enemies from above, support marks and aircraft
##   S3 ANALYSIS   - the target, each part by qualitative state (NO HEALTH), weak
##                   points, size, phase, attacks, adaptation
##   S4 SYSTEMS    - the two arm weapons, missiles, power, heat, shield, jets,
##                   boost, overdrive, weight and draw, sync
##   S5 COMMS      - sound-only comms waveform + subtitles, mission objective
##   S6 SUPPORT    - a card per support: icon, cooldown ring, charges, key
##   S7 FEED       - pilot vitals, phase cut-ins, rear / drone telemetry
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
## S1: where the mech stands (its drawing at one atlas pixel per screen pixel),
## the components on it, their gauges beside it, and where a gauge's leader
## line ends. The reactor's gauge is the ring around its own icon.
const MECH_BOX := Rect2(74.0, 9.5, 172.0, 186.5)
const BLOCKS: Dictionary = {
	&"sensors": Rect2(126, 36, 16, 17), &"cockpit": Rect2(142, 30, 44, 46),
	&"torso": Rect2(114, 56, 92, 52), &"reactor": Rect2(150, 82, 20, 20),
	&"left_arm": Rect2(76, 49, 38, 57), &"right_arm": Rect2(206, 49, 38, 57),
	&"legs": Rect2(84, 110, 152, 85),
}
const TAGS: Dictionary = {
	&"sensors": Rect2(10, 32, 44, 9), &"torso": Rect2(10, 52, 44, 9), &"left_arm": Rect2(10, 80, 44, 9),
	&"cockpit": Rect2(248, 32, 44, 9), &"right_arm": Rect2(248, 80, 44, 9), &"legs": Rect2(248, 140, 44, 9),
}
const LEADERS: Dictionary = {
	&"sensors": Vector2(129, 41), &"torso": Vector2(118, 54), &"left_arm": Vector2(79, 83),
	&"cockpit": Vector2(183, 41), &"right_arm": Vector2(241, 83), &"legs": Vector2(215, 137),
}
const REACTOR_AT := Vector2(160.0, 92.0)
const MECH_HEIGHT: float = 29.6
## S7: one beat of the trace (share of the beat, px down).
const ECG: Array[Vector2] = [
	Vector2(0.0, 0.0), Vector2(0.025, 4.0), Vector2(0.055, -36.0), Vector2(0.095, 14.0), Vector2(0.12, 0.0),
	Vector2(0.24, 0.0), Vector2(0.31, -8.0), Vector2(0.38, 0.0), Vector2(0.84, 0.0), Vector2(0.89, -5.0), Vector2(0.94, 0.0),
]
const SHADE := Color(0.0, 0.0, 0.0, 0.72)  ## plates under labels and icons on busy ground
## S3: the parts an attack pose uses (they flash while it winds up).
const POSE_PARTS: Dictionary = {
	&"swipe": [&"left_arm", &"right_arm"], &"grab": [&"left_arm", &"right_arm"], &"tail": [&"tail"],
	&"stomp": [&"left_leg", &"right_leg"], &"spit": [&"head", &"jaw"], &"roar": [&"head", &"jaw"],
	&"thrash": [&"head", &"jaw"], &"beam": [&"core", &"heart"], &"charge": [&"core", &"head"],
}
## S2: metres of the range rings, and the least width (px) of the machines
## and monsters on the map (true to scale above it).
const RINGS: Array[float] = [100.0, 200.0, 300.0]
const MIN_BLIP := Vector2(20.0, 34.0)  ## mech, kaiju
## Scanlines and vignette over everything a screen draws (shader code, v2.4 1.2).
static var CRT: ShaderMaterial = _crt()
const MONSTER_ROWS: Array[StringName] = [&"head", &"jaw", &"left_arm", &"right_arm", &"tail", &"left_leg", &"right_leg"]

var kind: int = Kind.SCHEMATIC
var screen_id: StringName = &"S1"
var mech: Mech = null
var data: Dictionary = {}
var dead: bool = false
var power_dim: float = 1.0

## The palette of the frame being drawn (Settings.hud_colors, dimmed by power).
var fg: Color
var sec: Color
var dim: Color
var warn: Color
var crit: Color
var friendly: Color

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
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED  # HudDraw's patterns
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
		"armor": it.armor.duplicate(),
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
		"charges_max": maxi(it.charges, GameState.difficulty.repair_charges if GameState.difficulty else 0),
		"damaged": mech.stats.damaged_threshold,
		"heat_warn": mech.heat.is_warning(),
		"overheated": mech.heat.is_overheated(),
	}


## Maps a pixel position on S1 SCHEMATIC to its mech component id (or &""):
## the gauges, then the drawing. Reactor is tested before torso because its
## box sits inside the torso box.
static func schematic_part_at(px: Vector2) -> StringName:
	for c: StringName in TAGS:
		if (TAGS[c] as Rect2).grow(4.0).has_point(px):
			return c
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
		"friendlies": [],  # [position, icon]
		"objectives": [],
		"danger_zones": [],
		"map": null,  # CityMap
		"hazards": [],
		"fires": [],
		"mark": null,
		"weather": _weather_icon(WeatherManager.weather),
		"next_weather": _weather_icon(WeatherManager.next_weather),
		"wind": Vector2(_local(origin + Vector3(WeatherManager.wind.x, 0.0, WeatherManager.wind.y), origin, yaw)),
		# World x, z to the radar frame _local() gives (the map stays in world space).
		"view": Transform2D(yaw, Vector2.ONE, 0.0, Vector2.ZERO) * Transform2D(0.0, -Vector2(origin.x, origin.z)),
	}
	if mech.support and mech.support.mark.is_finite():
		d["mark"] = _local(mech.support.mark, origin, yaw)
	var mon: Node3D = GameState.monster
	if mon and is_instance_valid(mon):
		d["monster"] = _local(mon.global_position, origin, yaw)
		var plan: StringName = &"kaiju_biped_top"
		var body_scale: float = 1.0
		var m := mon as Monster
		if m != null and m.stats != null:
			plan = StringName("%s_top" % _kaiju_art(m))
			body_scale = m.stats.body_scale
			var zones: Array[DangerZone] = []
			if m.ai != null and m.ai.active_danger_zone() != null:
				zones.append(m.ai.active_danger_zone())
			if m.ai != null:
				for pool: AcidPool in m.ai.active_pools():
					zones.append(DangerZone.from_pool(pool.global_position, pool.radius))
			for z: DangerZone in zones:
				(d["danger_zones"] as Array).append([_flat(z.outline_points(20)), _flat(z.fill_points(z.progress, 20))])
		(d["hostiles"] as Array).append(_blip(mon, plan, body_scale, MIN_BLIP.y, origin, yaw))
	for em: Node3D in GameState.enemy_mechs:
		if is_instance_valid(em) and not bool(em.get("destroyed")):
			(d["hostiles"] as Array).append(_blip(em, &"mech_top", 1.0, MIN_BLIP.x, origin, yaw))
	if mech.support:
		for u: SupportUnit in mech.support.units:
			if is_instance_valid(u) and not u.lost:
				(d["friendlies"] as Array).append([_local(u.global_position, origin, yaw), StringName("support_%s" % u.def.id)])
	if GameState.mission and GameState.mission.beacon and is_instance_valid(GameState.mission.beacon):
		(d["objectives"] as Array).append(_local(GameState.mission.beacon.global_position, origin, yaw))
	var city := GameState.city as City
	if city:
		d["map"] = city.map
		if city.prop_field != null:
			for p: Prop in city.prop_field.hazards:
				if not p.broken:
					(d["hazards"] as Array).append([_local(p.global_position, origin, yaw), p.stats.blast_type == DamageInfo.Type.SHOCK])
		for f: Fire in city.fires():
			(d["fires"] as Array).append(_local(f.global_position, origin, yaw))
	return d


## A machine or monster on the map: [position, heading, drawing, width in m].
static func _blip(node: Node3D, art: StringName, p_scale: float, min_px: float, origin: Vector3, yaw: float) -> Array:
	var ahead: Vector2 = _local(origin - node.global_basis.z, origin, yaw)
	var width: float = maxf(ScreenArt.size_of(art).x * ScreenArt.metres(art) * p_scale, min_px / (float(SIZE.y) * 0.5 / RADAR_RANGE))
	return [_local(node.global_position, origin, yaw), ahead.angle() + PI * 0.5, art, width]


static func _kaiju_art(m: Monster) -> StringName:
	return StringName("kaiju_%s" % String(BodyPlan.Style.keys()[m.stats.plan]).to_lower())


static func _weather_icon(id: StringName) -> StringName:
	if id == &"":
		return &""
	return &"weather_night" if id == &"clear" and WeatherManager.time_of_day == &"night" else StringName("weather_%s" % id)


## World points on the ground plane (x, z), as the building outlines.
static func _flat(pts: PackedVector3Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for w: Vector3 in pts:
		out.append(Vector2(w.x, w.z))
	return out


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
		return _analysis_mech()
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
	var atk_now: AttackStats = mon.ai.telegraph_attack()
	if atk_now:
		state = String(atk_now.id).to_upper().replace("_", " ")
	var art: StringName = _kaiju_art(mon)
	var tiers: Dictionary = {}
	for id: StringName in ScreenArt.parts(art):
		if m.parts.has(id) or MonsterDamageModel.PLATES.has(id):
			tiers[id] = m.part_visual_tier(id)
	var resist: Array[float] = []
	for cat: int in MonsterAdaptation.Category.size():
		resist.append(m.adaptation.level(cat))
	var attacks: Array[StringName] = []
	for atk: AttackStats in mon.stats.attacks:
		if atk and not attacks.has(atk.id):
			attacks.append(atk.id)
	var size_lbl: String = String(mon.stats.size_class).to_upper()
	var scan_prog: float = 1.0 if RunState.scouted else 0.0
	if mech and mech.scan:
		scan_prog = maxf(scan_prog, 1.0 if mech.scan.is_scanned(&"monster") else mech.scan.progress)
	var traits: Array[String] = []
	var known: Array[String] = []  # weak points the scan found, with what hurts them
	if mon.stats and scan_prog >= 0.99:
		for trait_id: StringName in mon.stats.traits:
			if traits.size() < 3:
				traits.append(String(trait_id).to_upper().replace("_", " "))
		for wp: String in mon.stats.weak_points:
			if not known.has(wp.to_upper()):
				known.append(wp.to_upper())
		weak_points.append_array(known)
	return {
		"target_name": GameInfo.monster_name(),
		"size_class": size_lbl if scan_prog >= 0.5 else tr("SCANNING %d%%") % roundi(scan_prog * 100.0),
		"element": tr(("BIO-THERMAL" if mon.stats.skin_hue > 0.0 else "KINETIC") if scan_prog >= 0.99 else "ANALYSING"),
		"traits": traits,
		"attacks": attacks,
		"attack": atk_now.id if atk_now else &"",
		"attack_parts": POSE_PARTS.get(atk_now.pose, []) if atk_now else [],
		"weak_points": weak_points,
		"known_weak": known,
		"rows": rows,
		"art": art,
		"tiers": tiers,
		"eyes_open": not bool(m.broken.get(&"head", false)),
		"core_open": m.core_exposed(),
		"height": mon.stats.height,
		"state": state,
		"phase": GameState.phase,
		"phases": mon.stats.final_phase(),
		"adapt": HudCanvas.adapt_text(m.adaptation),
		"resist": resist,
		"scan_progress": scan_prog,
	}


## S3 with no monster about: the nearest enemy mech, its parts by the same
## qualitative tiers, else no target.
func _analysis_mech() -> Dictionary:
	var d: Dictionary = {
		"target_name": tr("NO TARGET"), "size_class": "--", "element": "--", "traits": [], "attacks": [],
		"attack": &"", "attack_parts": [], "weak_points": [], "known_weak": [], "rows": [], "art": &"", "tiers": {},
		"eyes_open": false, "core_open": false, "height": 0.0, "state": tr("SCANNING"), "phase": GameState.phase,
		"phases": 0, "adapt": "", "resist": [], "scan_progress": 0.0,
	}
	var near: Mech = null
	for em: Node3D in GameState.enemy_mechs:
		var e := em as Mech
		if e != null and is_instance_valid(e) and not e.destroyed \
				and (near == null or _xz_dist(e.global_position, mech.global_position) < _xz_dist(near.global_position, mech.global_position)):
			near = e
	if near == null:
		return d
	d["target_name"] = near.callsign
	d["size_class"] = String(near.get_meta(&"archetype", "MECH")).to_upper()
	d["state"] = tr("ACTIVE")
	d["art"] = &"mech"
	d["height"] = MECH_HEIGHT
	d["scan_progress"] = 1.0
	for c: StringName in near.integrity.ids:
		var f: float = near.integrity.fraction(c)
		(d["tiers"] as Dictionary)[c] = 3 if f <= 0.0 else (2 if near.integrity.damaged(c) else (1 if f < 0.85 else 0))
	return d


func _systems() -> Dictionary:
	var w: MechWeapons = mech.weapons
	var od_text: String = ""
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
		"pods": StringName(ContentRegistry.slot_node("module.%s.mesh" % w.missiles.id)) if w and w.missiles else &"",
		"left_arm": _weapon(w.left, &"left_arm") if w and w.left else {},
		"right_arm": _weapon(w.right, &"right_arm") if w and w.right else {},
		"overdrive": od_text,
		"overdrive_gauge": mech.overdrive.gauge() if mech.overdrive else 0.0,
		"boost_max": mech.boost.max_charges,
		"washer": float(mech.cockpit.glass_state.sprays) / GlassState.TANK if mech.cockpit else 1.0,
		"wiper": int(mech.cockpit.glass_state.dial) if mech.cockpit else 0,
		"wiper_broken": mech.cockpit != null and mech.cockpit.glass_state.broken(),
		"defrost": int(mech.cockpit.glass_state.heating) if mech.cockpit else 0,
		"sync": mech.get(&"sync_ratio") if mech.get(&"sync_ratio") != null else 80.0,
		"weight": mech.stats.loadout_weight,
		"capacity": mech.stats.weight_capacity,
		"class": StatResolver.WeightClass.keys()[mech.stats.weight_class],
		"draw": mech.stats.power_draw,
		"output": mech.stats.reactor_output,
	}


## An arm weapon on S4: its drawing, how ready it is (0..1: shells or the
## reload, charge, spin, cooldown), in how many cells, and its state line.
func _weapon(a: ArmWeapon, arm: StringName) -> Dictionary:
	var st: WeaponStats = a.stats
	var fill: float = 1.0
	var cells: int = 1
	match st.behavior:
		WeaponStats.Behavior.SHOTGUN:
			cells = maxi(st.magazine, 1)
			fill = float(a.shells) / float(cells) if a.shells > 0 else 1.0 - a.reload_left / maxf(st.reload_time, 0.01)
		WeaponStats.Behavior.CHARGE:
			cells = 12
			fill = a.charge if a.charge > 0.0 else 1.0 - a.cooldown / maxf(st.cooldown, 0.01)
		WeaponStats.Behavior.AUTO:
			cells = 12
			fill = a.spin if a.spin > 0.0 and st.spin_up > 0.0 else 1.0
		WeaponStats.Behavior.BURST:
			cells = maxi(st.burst_count, 1)
	return {
		"art": StringName(ContentRegistry.slot_node("module.%s.mesh" % st.id)),
		"fill": clampf(fill, 0.0, 1.0),
		"cells": cells,
		"state": a.status(),
		"firing": a.firing,
		"reloading": st.behavior == WeaponStats.Behavior.SHOTGUN and a.shells <= 0,
		"usable": st.behavior != WeaponStats.Behavior.NONE and mech.integrity.arm_usable(arm),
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
	var icon: StringName = &""
	var progress: float = -1.0  # below 0: the mission has none
	if GameState.mission and GameState.mission.objective:
		var o: MissionObjective = GameState.mission.objective
		mission_status = o.status()
		icon = StringName("mission_%s" % String(MissionDef.Kind.keys()[o.def.kind]).to_lower())
		match o.def.kind:
			MissionDef.Kind.DEFEND, MissionDef.Kind.RAID_DEFENCE:
				progress = o.site_hp / maxf(o.def.site_hp, 1.0)
			MissionDef.Kind.EVACUATION:
				progress = o.progress
			MissionDef.Kind.SURVIVE:
				progress = o.time / maxf(o.def.duration, 1.0)
		if GameState.mission.bonus != &"":
			bonus_line = MissionObjective.bonus_text(GameState.mission.bonus).to_upper()
	return {
		"active": active,
		"speaker": speaker,
		"body": body,
		"full_line": comms_text(),
		"objective": _objective,
		"mission_status": mission_status,
		"mission_icon": icon,
		"mission_progress": progress,
		"bonus": bonus_line,
	}


func _support() -> Dictionary:
	var items: Array = []
	if mech.support and mech.support.deck:
		var deck: SupportDeck = mech.support.deck
		for i: int in deck.slots.size():
			var key: String = Bindings.key(StringName("support_%d" % (i + 1))) if i < 4 else "-"
			var sl: SupportDeck.Slot = deck.slots[i]
			items.append({
				"key": key,
				"name": sl.def.display_name.to_upper(),
				"icon": StringName("support_%s" % sl.def.id),
				"status": deck.status(i),
				"ready": deck.ready(i),
				"cooled": 1.0 - sl.cooldown_left / maxf(sl.def.cooldown, 0.01),
				"seconds": ceili(sl.cooldown_left),
				"charges": sl.charges_left,
				"charges_max": sl.def.charges,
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
		"cutin_art": _kaiju_art(GameState.monster as Monster) if is_instance_valid(GameState.monster) and GameState.monster is Monster else &"",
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
	var lum: float = Settings.hud_brightness * power_dim
	fg = (pal["primary"] as Color) * lum
	sec = (pal["secondary"] as Color) * lum
	dim = Color(fg, 0.42)
	warn = (pal["alert"] as Color) * lum
	crit = (pal["danger"] as Color) * lum
	friendly = (pal["friendly"] as Color) * lum

	HudDraw.flat(self, Rect2(Vector2.ZERO, size), pal["bg"] as Color)
	if dead:
		_text(Vector2(0, 106), tr("NO SIGNAL"), crit, 18, size.x)
		return
	if _emp_left > 0.0:
		_static(1.0)
		_text(Vector2(0, 108), tr("SIGNAL LOST"), crit, 22, size.x)
		return
	HudDraw.flat(self, Rect2(Vector2.ZERO, size).grow(-1.0), dim, false, 2.0)
	if data.is_empty():
		_title()
		return
	match kind:
		Kind.SCHEMATIC:
			_draw_schematic()
		Kind.TACTICAL:
			_draw_tactical()
		Kind.ANALYSIS:
			_draw_analysis()
		Kind.SYSTEMS:
			_draw_systems()
		Kind.COMMS:
			_draw_comms()
		Kind.SUPPORT:
			_draw_support()
		Kind.FEED:
			_draw_feed()
	_title()


func _title() -> void:
	if kind == Kind.TACTICAL:
		HudDraw.flat(self, Rect2(2, 2, 84, 18), SHADE)
	_text(Vector2(8, 16), tr(TITLES[kind]), dim, 12)


## Good above the threshold, a warning under it, lost at nothing.
func _cond(f: float, threshold: float, good: Color) -> Color:
	if f <= 0.0:
		return crit
	return warn if f < threshold else good


## The colour of a monster part's qualitative state (0 intact .. 3 gone).
func _tier(t: int) -> Color:
	return [sec, warn, warn.lerp(crit, 0.6), crit][clampi(t, 0, 3)]


## On for the first `share` of every 1 / `hz` seconds.
func _flash(hz: float = 4.0, share: float = 0.65) -> bool:
	return fmod(_clock * hz, 1.0) < share


## `n` cells along `r`, lit up to `f` of them.
func _cells(r: Rect2, f: float, n: int, col: Color, vertical: bool = false) -> void:
	var gap: float = 1.5
	var step: float = ((r.size.y if vertical else r.size.x) + gap) / float(n)
	for i: int in n:
		var c: Rect2 = Rect2(r.position.x, r.end.y - step * float(i + 1) + gap, r.size.x, step - gap) if vertical \
			else Rect2(r.position.x + step * float(i), r.position.y, step - gap, r.size.y)
		HudDraw.flat(self, c, Color(col, 0.18 + 0.77 * clampf(f * float(n) - float(i), 0.0, 1.0)))


## A round gauge with its icon in the middle.
func _dial(c: Vector2, r: float, f: float, col: Color, id: StringName) -> void:
	HudDraw.gauge(self, c, r, 1.0, Color(col, 0.2), 28, 4.0)
	HudDraw.gauge(self, c, r, f, col, 28, 4.0)
	HudDraw.icon(self, id, c, r * 1.15, col)


## The mech, every component in its condition's colour.
func _draw_schematic() -> void:
	var parts: Dictionary = data["parts"]
	var marks: Dictionary = data["marks"]
	var armor: Dictionary = data["armor"]
	var menu_open: bool = bool(data["menu_open"])
	var fixing: StringName = data["repairing"] as StringName
	var focus: StringName = fixing if fixing != &"" else (data["selected_part"] if menu_open else data["hover_part"]) as StringName
	var xf: Transform2D = ScreenArt.fit(&"mech", MECH_BOX)
	for c: StringName in BLOCKS:
		if not parts.has(c):
			continue
		var f: float = float(parts[c])
		var col: Color = _cond(f, float(data["damaged"]), sec if f > 0.75 else fg)
		var lit: bool = c == focus and _flash()
		if c == &"reactor":
			HudDraw.dot(self, REACTOR_AT, 13.0, SHADE, 20)
			_dial(REACTOR_AT, 12.0, f, fg if lit else col, &"reactor")
			continue
		# A lost component is an empty outline.
		ScreenArt.draw(self, &"mech", c, xf, Color(fg if lit else col, 0.4 if f <= 0.0 else 1.0),
			Color(fg if lit else col, 0.0 if f <= 0.0 else (0.75 if lit else 0.42)))
		var tag: Rect2 = TAGS[c]
		var on_left: bool = tag.position.x < size.x * 0.5
		var a := Vector2(tag.end.x + 2.0 if on_left else tag.position.x - 2.0, tag.position.y + 3.0)
		var b: Vector2 = LEADERS[c]
		var knee := Vector2(b.x + absf(b.y - a.y) * (-1.0 if on_left else 1.0), a.y)
		HudDraw.path(self, PackedVector2Array([a, knee, b]), 1.0, Color(col, 0.6))
		HudDraw.dot(self, b, 2.0, col)
		_cells(Rect2(tag.position, Vector2(tag.size.x, 6.0)), f, 10, fg if lit else col)
		HudDraw.flat(self, Rect2(tag.position + Vector2(0.0, 7.5), Vector2(tag.size.x * float(armor.get(c, 0.0)), 1.5)), friendly)
	for c: StringName in marks:  # dents, burns and holes on the plates
		var r: Rect2 = BLOCKS[c]
		for i: int in mini(int(marks[c]), 6):
			var at: Vector2 = r.get_center() + Vector2.from_angle(float(i) * 2.4 + 0.5) * r.size * (0.24 + 0.03 * float(i))
			HudDraw.glyph(self, &"cross", at, 9.0, crit, PI * 0.25)

	_cells(Rect2(300, 30, 11, 148), float(data["structure"]), 20, _cond(float(data["structure"]), 0.25, fg), true)
	_text(Vector2(290, 192), tr("STR"), dim, 11, 30.0)
	for i: int in int(data["charges_max"]):
		HudDraw.icon(self, &"repair", Vector2(19.0 + float(i % 3) * 19.0, 184.0 - floorf(float(i) / 3.0) * 19.0), 16.0, fg if i < int(data["charges"]) else Color(fg, 0.18))
	if bool(data["overheated"]) or bool(data["heat_warn"]):
		HudDraw.icon(self, &"heat", Vector2(270, 176), 34.0, (crit if bool(data["overheated"]) else warn) if _flash(3.0) else dim)

	var line: String = ""
	if fixing != &"":
		var k: float = 1.0 - clampf(float(data["repair_left"]) / maxf(float(data["repair_duration"]), 0.01), 0.0, 1.0)
		var at: Vector2 = (BLOCKS[fixing] as Rect2).get_center()
		HudDraw.dot(self, at, 17.0, SHADE, 20)
		_dial(at, 15.0, k, fg, &"repair")
		line = "%s %.1fs" % [tr(MechIntegrity.part_label(fixing)), float(data["repair_left"])]
	elif menu_open:
		line = tr("CANCEL") if focus == &"" else "%s %d%%" % [tr(MechIntegrity.part_label(focus)), roundi(float(parts.get(focus, 0.0)) * 100.0)]
	elif focus != &"":
		line = tr("CLICK: %s") % tr(MechIntegrity.part_label(focus))
	elif bool(data["overheated"]):
		line = tr("OVERHEAT")
	if line != "":
		_text(Vector2(204, 18), line, fg, 11, 108.0)


func _draw_tactical() -> void:
	if bool(data["blank"]):
		_static(0.35)
		_text(Vector2(0, 108), tr("NO RADAR"), crit, 20, size.x)
		return
	var c := Vector2(size.x * 0.5, size.y * 0.55)
	var k: float = (size.y * 0.5) / RADAR_RANGE
	var noise: float = float(data["noise"])
	var view: Transform2D = data["view"]
	# The sweep, the pilot's field of view, range rings and compass.
	var sweep: float = _clock * 1.6
	for i: int in 10:
		HudDraw.poly(self, PackedVector2Array([c, c + Vector2.from_angle(sweep - float(i) * 0.07) * 300.0 * k, c + Vector2.from_angle(sweep - float(i + 1) * 0.07) * 300.0 * k]), Color(sec, 0.16 * (1.0 - float(i) / 10.0)))
	for side: float in [-1.0, 1.0]:
		HudDraw.seg(self, c, c + Vector2.from_angle(-PI * 0.5 + side * deg_to_rad(50.0)) * 300.0 * k, 1.0, Color(fg, 0.3))
	var to_px: Transform2D = Transform2D(0.0, Vector2(k, k), 0.0, c) * view
	var map: CityMap = data["map"]
	if map != null:
		draw_set_transform_matrix(to_px * Transform2D(0.0, map.origin))
		map.tint(fg)
		draw_multimesh(map.mesh, HudDraw.tex(&"line"))
		for foot: PackedVector2Array in map.fallen.values():
			HudDraw.fill(self, &"hatch", foot, Color(fg, 0.3), 26.0)
	draw_set_transform_matrix(to_px)
	for z: Array in data["danger_zones"]:
		HudDraw.poly(self, z[0] as PackedVector2Array, Color(crit, 0.2))
		if (z[1] as PackedVector2Array).size() > 2:
			HudDraw.poly(self, z[1] as PackedVector2Array, Color(crit, 0.3))
		HudDraw.path(self, z[0] as PackedVector2Array, 1.5 / k, crit, true)
	draw_set_transform_matrix(Transform2D.IDENTITY)
	for r: float in RINGS:
		HudDraw.arc(self, c, r * k, 1.0, dim)
		_tag(c + Vector2.from_angle(PI * 0.75) * r * k, "%d" % int(r), dim, 8)
	for i: int in 4:
		var way: Vector2 = view.basis_xform([Vector2.UP, Vector2.RIGHT, Vector2.DOWN, Vector2.LEFT][i])
		_tag(c + way * 82.0, tr(["N", "E", "S", "W"][i]), fg if i == 0 else dim, 12)

	for h: Array in data["hazards"]:
		HudDraw.icon(self, &"dmg_shock" if bool(h[1]) else &"dmg_explosive", c + (h[0] as Vector2) * k, 11.0, friendly if bool(h[1]) else warn)
	for f: Vector2 in data["fires"]:
		HudDraw.icon(self, &"dmg_fire", c + f * k, 10.0, warn if _flash(6.0, 0.7) else crit)
	for obj: Vector2 in data["objectives"]:
		HudDraw.glyph(self, &"objective", c + obj * k, 15.0, friendly)
	if data["mark"] != null:
		var mk: Vector2 = c + (data["mark"] as Vector2) * k
		HudDraw.glyph(self, &"reticle", mk, 18.0 if _flash(2.0, 0.5) else 14.0, friendly)
	for u: Array in data["friendlies"]:
		HudDraw.icon(self, u[1] as StringName, c + (u[0] as Vector2) * k, 14.0, friendly)

	var edge: float = minf(size.x, size.y) * 0.5 - 8.0
	for h: Array in data["hostiles"]:
		var jitter := Vector2(_rng.randf_range(-1.0, 1.0), _rng.randf_range(-1.0, 1.0)) * noise * 30.0
		var mp: Vector2 = ((h[0] as Vector2) + jitter) * k
		var dist: String = "%dm" % roundi((h[0] as Vector2).length())
		if mp.length() > edge:  # off the map: an arrow on its rim
			var out: Vector2 = mp.normalized()
			HudDraw.glyph(self, &"arrow", c + out * edge, 16.0, crit, out.angle())
			_tag(c + out * (edge - 20.0), dist, crit, 10)
			continue
		var w: float = float(h[3]) * k
		_top(h[2] as StringName, c + mp, float(h[1]), w, crit, 0.55)
		_tag(c + mp + Vector2(w * 0.5 + 16.0, 0.0), dist, crit, 10)
	_top(&"mech_top", c, 0.0, MIN_BLIP.x, sec, 0.5)

	HudDraw.dot(self, Vector2(299, 20), 16.0, SHADE, 24)
	HudDraw.icon(self, data["weather"] as StringName, Vector2(299, 20), 22.0, fg)
	if data["next_weather"] != &"":
		HudDraw.glyph(self, &"caret", Vector2(299, 37), 8.0, dim)
		HudDraw.icon(self, data["next_weather"] as StringName, Vector2(299, 50), 16.0, warn if _flash(1.0, 0.6) else dim)
	var wind: Vector2 = data["wind"]
	if wind.length() > 1.0:
		HudDraw.dot(self, Vector2(274, 20), 9.0, SHADE, 16)
		HudDraw.glyph(self, &"arrow", Vector2(274, 20), 9.0 + minf(wind.length(), 20.0) * 0.4, fg, wind.angle())
	if noise > 0.0:
		_static(noise * 0.5)


## A short label on a dark plate, centred on `at`.
func _tag(at: Vector2, s: String, col: Color, fs: int) -> void:
	var w: float = float(s.length() * _fs(fs)) * 0.55 + 4.0
	HudDraw.flat(self, Rect2(at.x - w * 0.5, at.y - float(fs) * 0.55, w, float(fs) * 1.1), SHADE)
	_text(at + Vector2(-20.0, float(fs) * 0.36), s, col, fs, 40.0)


## A drawing from above, turned by `angle`, `w` px wide.
func _top(art: StringName, at: Vector2, angle: float, w: float, col: Color, p_fill: float) -> void:
	var full: Vector2 = ScreenArt.size_of(art)
	var k: float = w / full.x
	ScreenArt.draw(self, art, &"", Transform2D(angle, Vector2(k, k), 0.0, at) * Transform2D(0.0, full * -0.5), col, Color(col, p_fill))


## S3: the target's parts by qualitative state, what it is doing and what it
## has adapted to. NEVER draws any enemy health bar or number.
func _draw_analysis() -> void:
	var art: StringName = data["art"]
	_text(Vector2(8, 34), str(data["target_name"]), fg, 14)
	var acting: bool = data["attack"] != &""
	_text(Vector2(8, 47), tr(str(data["state"])), (crit if _flash(5.0, 0.6) else warn) if acting else dim, 11)
	if art == &"":
		HudDraw.gauge(self, Vector2(160, 112), 46.0, 1.0, Color(dim, 0.25), 36, 4.0)
		HudDraw.gauge(self, Vector2(160, 112), 46.0, fposmod(_clock * 0.5, 1.0), dim, 36, 4.0)
		HudDraw.glyph(self, &"reticle", Vector2(160, 112), 52.0, dim)
		return
	var scan: float = float(data["scan_progress"])
	var tiers: Dictionary = data["tiers"]
	var busy: Array = data["attack_parts"]
	var xf: Transform2D = ScreenArt.fit(art, Rect2(6, 42, 206, 146))
	for id: StringName in ScreenArt.parts(art):
		var t: int = int(tiers.get(id, 0))
		var col: Color = _tier(t)
		if id == &"eyes" or id == &"heart":
			var shown: bool = bool(data["eyes_open"] if id == &"eyes" else data["core_open"])
			if shown:
				ScreenArt.draw(self, art, id, xf, crit if _flash(2.0) else warn, Color(crit, 0.7))
			continue
		if id == &"core":
			col = fg
		if busy.has(id) and t < 3 and _flash(5.0, 0.5):
			ScreenArt.draw(self, art, id, xf, crit, Color(crit, 0.8))
		elif t >= 3:
			ScreenArt.draw(self, art, id, xf, Color(crit, 0.4))
		else:
			ScreenArt.draw(self, art, id, xf, col, Color(col, 0.3 + 0.12 * float(t)))
	for id: StringName in tiers:  # a cross where a part is gone
		if int(tiers[id]) >= 3 and id != &"core":
			HudDraw.glyph(self, &"cross", ScreenArt.point(art, id, xf), 13.0, crit, PI * 0.25)
	var aim: Array[Vector2] = []
	if bool(data["eyes_open"]):
		aim.append(ScreenArt.point(art, &"eye_l", xf))
	if bool(data["core_open"]):
		aim.append(ScreenArt.point(art, &"heart", xf))
	for at: Vector2 in aim:
		HudDraw.glyph(self, &"reticle", at, 22.0 + 3.0 * sin(_clock * 5.0), warn)
	if scan > 0.0 and scan < 1.0:
		var y: float = lerpf(188.0, 42.0, scan)
		for i: int in 6:
			HudDraw.flat(self, Rect2(6, y + 5.0 * float(i), 206, 5), Color(friendly, 0.16 * (1.0 - float(i) / 6.0)))
		HudDraw.flat(self, Rect2(6, y, 206, 1.5), friendly)
	var known: Array = data["known_weak"]
	for i: int in mini(known.size(), 2):
		HudDraw.glyph(self, &"reticle", Vector2(13.0, 57.0 + 13.0 * float(i)), 9.0, warn)
		_text(Vector2(20.0, 60.5 + 13.0 * float(i)), str(known[i]), warn, 10)

	# The column on the right: phase, size, attacks, adaptation.
	var x: float = 220.0
	for i: int in int(data["phases"]):
		HudDraw.flat(self, Rect2(x + float(i) * 24.0, 9, 20, 7), Color(crit, 0.95 if i < int(data["phase"]) else 0.2))
	var tall: float = maxf(float(data["height"]), 1.0)
	var top: float = 44.0 / maxf(tall, MECH_HEIGHT)
	ScreenArt.draw(self, &"mech", &"", ScreenArt.fit(&"mech", Rect2(x, 24.0 + 44.0 - MECH_HEIGHT * top, 34, MECH_HEIGHT * top)), Color.TRANSPARENT, sec)
	ScreenArt.draw(self, art, &"", ScreenArt.fit(art, Rect2(x + 30.0, 24.0 + 44.0 - tall * top, 64, tall * top)), Color.TRANSPARENT, crit)
	HudDraw.flat(self, Rect2(x, 68.5, 92, 1), dim)
	_text(Vector2(x, 80), str(data["size_class"]).left(16), dim, 10)

	var attacks: Array = data["attacks"]
	var now: StringName = data["attack"]
	for i: int in mini(attacks.size(), 8):
		var at := Vector2(x + 10.0 + 24.0 * float(i % 4), 97.0 + 23.0 * floorf(float(i) / 4.0))
		var is_now: bool = attacks[i] == now
		if is_now:
			HudDraw.flat(self, Rect2(at - Vector2(11.5, 11.0), Vector2(23, 22)), Color(crit, 0.5 if _flash(5.0, 0.5) else 0.15))
		if scan >= 0.99 or is_now:
			HudDraw.icon(self, StringName("attack_%s" % attacks[i]), at, 19.0, crit if is_now else fg)
		else:  # not scanned yet
			HudDraw.glyph(self, &"box", at, 15.0, dim)
	var resist: Array = data["resist"]
	for i: int in resist.size():
		var at := Vector2(x + 10.0 + 24.0 * float(i % 4), 147.0 + 27.0 * floorf(float(i) / 4.0))
		var f: float = float(resist[i])
		var col: Color = crit if f >= 1.0 else (warn if f > 0.01 else dim)
		HudDraw.icon(self, StringName("dmg_%s" % MonsterAdaptation.NAMES[i].to_lower()), at, 16.0, col)
		HudDraw.flat(self, Rect2(at.x - 9.0, at.y + 10.0, 18, 3), Color(col, 0.25))
		HudDraw.flat(self, Rect2(at.x - 9.0, at.y + 10.0, 18.0 * clampf(f, 0.0, 1.0), 3), col)


func _draw_systems() -> void:
	_draw_weapon(data["left_arm"], Rect2(6, 22, 116, 54), true)
	_draw_weapon(data["right_arm"], Rect2(198, 22, 116, 54), false)
	var ammo: int = int(data["ammo"])
	var ammo_col: Color = fg if ammo > 0 else crit
	var pods: StringName = data["pods"]
	if ScreenArt.has(pods):
		ScreenArt.draw(self, pods, &"", ScreenArt.fit(pods, Rect2(129, 14, 62, 46)), ammo_col, Color(ammo_col, 0.35))
		_text(Vector2(130, 76), "%d" % ammo, ammo_col, 14, 60.0)
		_cells(Rect2(132, 79, 56, 5), float(ammo) / maxf(float(data["ammo_max"]), 1.0), 12, ammo_col)

	# Power split, then a dial each for heat, shield, jets and overdrive.
	var al: Vector3 = data["alloc"]
	for i: int in 3:
		var x: float = 12.0 + 23.0 * float(i)
		_cells(Rect2(x, 98, 16, 40), al[i], 8, friendly, true)
		HudDraw.icon(self, [&"dmg_kinetic", &"shield", &"mobility"][i], Vector2(x + 8.0, 148), 14.0, friendly)
	var heat: float = float(data["heat"])
	var hc: Color = crit if bool(data["overheated"]) else (warn if bool(data["warning"]) else fg)
	_dial(Vector2(113, 122), 25.0, heat, hc if not bool(data["warning"]) or _flash(3.0) else dim, &"heat")
	var broken: bool = bool(data["shield_broken"])
	_dial(Vector2(168, 122), 21.0, float(data["shield"]), crit if broken else friendly, &"shield_broken" if broken else &"shield")
	_dial(Vector2(218, 122), 21.0, float(data["jets"]), sec, &"jets")
	var od: String = str(data["overdrive"])
	_dial(Vector2(268, 122), 21.0, float(data["overdrive_gauge"]), crit if od == tr("MELTDOWN") else warn, &"overdrive")
	if od != "":
		_text(Vector2(244, 152), od, warn, 9, 48.0)

	# Dash charges, sync, the frame's load and the reactor's; the windshield's
	# washer tank, and what its wiper and its heating are set to.
	_gauge_row(Vector2(17, 171), &"boost", float(data["boost"]), maxi(int(data["boost_max"]), 1), sec)
	_gauge_row(Vector2(17, 188), &"sync", float(data["sync"]) / 100.0, 14, sec)
	var weight: float = float(data["weight"]) / maxf(float(data["capacity"]), 1.0)
	_gauge_row(Vector2(121, 171), &"weight", weight, 14, crit if weight > 1.0 else fg)
	var load_f: float = float(data["draw"]) / maxf(float(data["output"]), 1.0)
	_gauge_row(Vector2(121, 188), &"reactor", load_f, 14, crit if load_f > 1.0 else fg)
	var tank: float = float(data["washer"])
	_gauge_row(Vector2(225, 171), &"washer", tank, 10, friendly if tank > 0.2 else crit)
	_gauge_row(Vector2(225, 188), &"wiper", float(data["wiper"]) / 3.0, 3, crit if bool(data["wiper_broken"]) else sec, 28.0)
	_gauge_row(Vector2(276, 188), &"defrost", float(data["defrost"]) / 2.0, 2, warn, 20.0)


func _gauge_row(at: Vector2, id: StringName, f: float, n: int, col: Color, wide: float = 78.0) -> void:
	HudDraw.icon(self, id, at, 14.0, col)
	_cells(Rect2(at.x + 12.0, at.y - 3.5, wide, 7), f, n, col)


## An arm weapon: its drawing (the pilot's left one points left), its cells and state.
func _draw_weapon(w: Dictionary, box: Rect2, on_left: bool) -> void:
	if w.is_empty() or not ScreenArt.has(w["art"] as StringName):
		_text(box.position + Vector2(0.0, 32.0), "--", dim, 16, box.size.x)
		return
	var usable: bool = bool(w["usable"])
	var col: Color = crit if not usable else (warn if bool(w["reloading"]) else fg)
	var xf: Transform2D = ScreenArt.fit(w["art"] as StringName, box, not on_left)
	ScreenArt.draw(self, w["art"] as StringName, &"", xf, Color(col, 1.0 if usable else 0.4), Color(col, 0.0 if not usable else (0.8 if bool(w["firing"]) else 0.35)))
	if not usable:
		HudDraw.glyph(self, &"cross", box.get_center(), 30.0, crit, PI * 0.25)
	elif bool(w["firing"]):
		HudDraw.glyph(self, &"hit", ScreenArt.point(w["art"] as StringName, &"muzzle", xf), 20.0, warn)
	_cells(Rect2(box.position.x, 79, box.size.x, 5), float(w["fill"]), int(w["cells"]), col)
	if str(w["state"]) != "READY":
		_text(Vector2(box.position.x, 94), str(w["state"]), col, 9, box.size.x)


## Sound-only comms (spec 1.7: a black box, speaker name, waveform, no
## portraits) over the mission's objective.
func _draw_comms() -> void:
	var active: bool = bool(data["active"])
	var col: Color = friendly if active else dim
	var box := Rect2(8, 24, 304, 62)
	HudDraw.flat(self, box, Color(0.0, 0.0, 0.0, 0.92))
	HudDraw.flat(self, box, col, false, 1.5)
	HudDraw.icon(self, &"speaker" if active else &"speaker_off", Vector2(33, 60), 34.0, col)
	_text(Vector2(16, 37), tr("SOUND ONLY // ") + tr(str(data["speaker"])), col, 10)
	for i: int in 58:
		var x: float = float(i) / 57.0
		# Syllables (slow) under pitch (fast), fading out at both ends.
		var amp: float = absf(sin(_clock * 9.0 + x * 7.0) * sin(_clock * 3.1 - x * 4.0)) * (0.5 + 0.5 * absf(sin(float(i) * 12.9898 + floorf(_clock * 15.0)))) if active else 0.03
		var h: float = 2.0 + 38.0 * amp * sin(PI * clampf(x * 1.1 - 0.05, 0.0, 1.0))
		HudDraw.flat(self, Rect2(58.0 + float(i) * 4.3, 62.0 - h * 0.5, 2.8, h), sec if active else dim)
	if str(data["body"]) != "":
		draw_multiline_string(_font, Vector2(10, 102), str(data["body"]), HORIZONTAL_ALIGNMENT_LEFT, 300.0, _fs(12), 3, fg)
	var left: float = 12.0
	if data["mission_icon"] != &"":
		HudDraw.icon(self, data["mission_icon"] as StringName, Vector2(29, 165), 38.0, friendly)
		left = 56.0
	if str(data["objective"]) != "":  # two lines at most, the last one always here
		var room: float = 308.0 - left
		var rows: float = _font.get_multiline_string_size(str(data["objective"]), HORIZONTAL_ALIGNMENT_LEFT, room, _fs(11), 2).y
		draw_multiline_string(_font, Vector2(left, 155.0 - rows + _font.get_height(_fs(11))), str(data["objective"]), HORIZONTAL_ALIGNMENT_LEFT, room, _fs(11), 2, warn)
	_text(Vector2(left, 169), str(data["mission_status"]), friendly, 11)
	if float(data["mission_progress"]) >= 0.0:
		_cells(Rect2(left, 174, 308.0 - left, 6), float(data["mission_progress"]), 24, friendly)
	if str(data["bonus"]) != "":
		_text(Vector2(left, 193), tr("BONUS: ") + str(data["bonus"]), dim, 10)


func _draw_support() -> void:
	var slots: Array = data["slots"]
	if slots.is_empty():
		_text(Vector2(0, 100), tr("NO SUPPORTS ASSIGNED"), dim, 12, size.x)
	var w: float = minf(100.0, (size.x - 14.0) / maxf(float(slots.size()), 1.0))
	for i: int in slots.size():
		var e: Dictionary = slots[i]
		var card := Rect2((size.x - w * float(slots.size())) * 0.5 + w * float(i) + 3.0, 26, w - 6.0, 146)
		var is_ready: bool = bool(e["ready"])
		var spent: bool = not is_ready and float(e["cooled"]) >= 1.0
		var col: Color = friendly if is_ready else dim
		HudDraw.flat(self, card, Color(col, 0.08))
		HudDraw.flat(self, card, col, false, 1.5 if is_ready else 1.0)
		HudDraw.flat(self, Rect2(card.position + Vector2(5, 5), Vector2(17, 16)), col)
		_text(card.position + Vector2(5, 17.5), str(e["key"]), Color.BLACK, 12, 17.0)
		for k: int in maxi(int(e["charges_max"]), 0):
			HudDraw.flat(self, Rect2(card.end.x - 11.0 - 9.0 * float(k), card.position.y + 6.0, 6, 12), Color(col, 0.95 if k < int(e["charges"]) else 0.2))
		var at := Vector2(card.get_center().x, 86)
		var r: float = minf(card.size.x * 0.5 - 5.0, 34.0)
		HudDraw.gauge(self, at, r, 1.0, Color(col, 0.2), 32, 4.0)
		HudDraw.gauge(self, at, r, float(e["cooled"]) if not spent else 0.0, col if is_ready else warn, 32, 4.0)
		HudDraw.icon(self, e["icon"] as StringName, at, r * 1.25, Color(col, 1.0 if is_ready else 0.3))
		if not is_ready:
			_text(at + Vector2(-30.0, 7.0), "%d" % int(e["seconds"]) if not spent else tr("SPENT"), warn if not spent else dim, 20 if not spent else 12, 60.0)
		draw_multiline_string(_font, Vector2(card.position.x + 2.0, 137), tr(str(e["name"])), HORIZONTAL_ALIGNMENT_CENTER, card.size.x - 4.0, _fs(11), 2, col)
	var mark_set: bool = bool(data["mark_set"])
	HudDraw.glyph(self, &"reticle", Vector2(20, 185), 15.0, friendly if mark_set else dim)
	_text(Vector2(32, 189), tr("MAP MARK: %s") % tr("SET" if mark_set else "RETICLE"), friendly if mark_set else dim, 11)


func _draw_feed() -> void:
	var cutin: String = str(data["cutin"])
	if cutin != "":
		HudDraw.flat(self, Rect2(8, 24, 304, 168), Color(crit, 0.12 if _flash(3.0) else 0.28))
		HudDraw.flat(self, Rect2(8, 24, 304, 168), crit, false, 2.0)
		var art: StringName = data["cutin_art"]
		if art != &"":
			ScreenArt.draw(self, art, &"", ScreenArt.fit(art, Rect2(20, 32, 280, 120)), Color(crit, 0.8), Color(crit, 0.35))
		_text(Vector2(0, 182), cutin, crit, 28, size.x)
		return
	var view := Rect2(14, 46, 292, 118)
	var mode: int = int(data["mode"])
	if mode == Settings.S7FeedMode.REAR_CAM:
		_text(Vector2(12, 36), tr("REAR OPTIC FEED"), friendly, 12)
		HudDraw.flat(self, view, Color(fg, 0.08))
		HudDraw.flat(self, view, dim, false)
		var rear: bool = bool(data["rear_threat"])
		_text(Vector2(0, 110), tr("HOSTILE BEHIND" if rear else "REAR SECTOR CLEAR"), crit if rear else sec, 15, size.x)
	elif mode == Settings.S7FeedMode.DRONE_CAM:
		_text(Vector2(12, 36), tr("OVERWATCH DRONE FEED"), friendly, 12)
		HudDraw.flat(self, view, Color(friendly, 0.08))
		HudDraw.flat(self, view, friendly, false)
		_text(Vector2(0, 110), tr("TELEMETRY ACTIVE"), sec, 14, size.x)
	else:
		_draw_vitals()


## The pilot (spec v2.1 1.8, cosmetic): the heart at its rate, the ECG,
## breath, stress and sync.
func _draw_vitals() -> void:
	var bpm: int = int(data["bpm"])
	var stress: float = float(data["stress"])
	var col: Color = crit if stress > 0.7 else (warn if stress > 0.4 else sec)
	var beat: float = fposmod(_clock * float(bpm) / 60.0, 1.0)
	var squeeze: float = exp(-beat * 7.0)
	HudDraw.icon(self, &"heart", Vector2(56, 74), 74.0 + 12.0 * squeeze, Color(col, 0.7 + 0.3 * squeeze))
	_text(Vector2(8, 140), "%d" % bpm, col, 26, 96.0)
	_text(Vector2(8, 154), tr("BPM"), dim, 10, 96.0)
	# The trace scrolls left, its newest point at the right edge.
	var ecg := PackedVector2Array()
	for n: int in range(3, -1, -1):
		for p: Vector2 in ECG:
			var ago: float = beat + float(n) - p.x  # beats
			if ago >= 0.0 and ago * 68.0 <= 192.0:
				ecg.append(Vector2(304.0 - ago * 68.0, 74.0 + p.y))
	ecg.insert(0, Vector2(112, 74))
	for i: int in ECG.size() - 1:
		if beat >= ECG[i].x and beat < ECG[i + 1].x:
			ecg.append(Vector2(304, 74.0 + remap(beat, ECG[i].x, ECG[i + 1].x, ECG[i].y, ECG[i + 1].y)))
	for i: int in 9:
		HudDraw.flat(self, Rect2(112.0 + 24.0 * float(i), 30, 1, 78), Color(fg, 0.12))
	for i: int in 4:
		HudDraw.flat(self, Rect2(112, 30.0 + 26.0 * float(i), 192, 1), Color(fg, 0.12))
	HudDraw.path(self, ecg, 2.0, col)
	HudDraw.dot(self, ecg[ecg.size() - 1], 3.0, col)
	var breath: float = 0.5 + 0.5 * sin(_clock * (1.6 + 2.4 * stress))
	_dial(Vector2(140, 152), 25.0, breath, sec, &"lungs")
	_dial(Vector2(208, 152), 25.0, stress, col, &"stress")
	_dial(Vector2(276, 152), 25.0, float(data["sync"]) / 100.0, fg, &"sync")


## Signal noise: the static pattern at a random offset, stronger with `amount`.
func _static(amount: float) -> void:
	var off := Vector2(_rng.randf() * 256.0, _rng.randf() * 256.0)
	HudDraw.pattern(self, &"static", Rect2(Vector2.ZERO, size), Color(fg, clampf(amount, 0.0, 1.0) * 0.8), 48.0, off)


## The drawings' font sizes in B612 Mono, whose letters are big for their size.
func _fs(fs: int) -> int:
	return maxi(roundi(float(fs) * 0.9 * clampf(Settings.hud_scale, 0.8, 1.35)), 8)


## A line of text, its baseline at `pos`; with a `width`, centred in it.
func _text(pos: Vector2, s: String, col: Color, fs: int, width: float = -1.0) -> void:
	draw_string(_font, pos, s, HORIZONTAL_ALIGNMENT_LEFT if width < 0.0 else HORIZONTAL_ALIGNMENT_CENTER, width, _fs(fs), col)
