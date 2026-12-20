class_name HudCanvas
extends Control
## Diegetic Glass HUD renderer (spec v2.1 1.1–1.9).
## Draws into Cockpit's GlassHudViewport (a transparent SubViewport projected
## onto 3D GlassRegion panes via shaders/glass_hud.gdshader). Never runs as a
## flat screen-space overlay.
##
## Hard rules enforced:
## - ZERO enemy health bars, numbers, fractions or percentages.
## - ZERO floating damage numbers.
## - World-anchored elements project from the eye onto the glass panes via
##   Cockpit.project_world_to_glass(); strut occlusions draw edge indicators.
## - Widget pooling with a hard cap of MAX_TRACKED_TARGETS (16).

const VIEWPORT_SIZE := Vector2i(1920, 1080)
const MAX_TRACKED_TARGETS: int = 16
const MAX_VISIBLE_BANNERS: int = 2
const HIT_TIME: float = 0.22
const THREAT_TIME: float = 1.5
const COMPASS_SPAN: float = 120.0
const BOOT_LINES: PackedStringArray = [
	"IRONHEART MK-IV  //  DIEGETIC OPTICS INIT",
	"REACTOR IGNITION ............ OK",
	"COOLANT LOOP ................ OK",
	"ACTUATORS / GYROS ........... OK",
	"GLASS PROJECTION ............ LOCKED",
	"CONSOLES S1-S7 .............. ONLINE",
	"SENSORS ..................... ACTIVE",
	"ALL SYSTEMS NOMINAL",
]

var mech: Mech = null
var cockpit: Cockpit = null
var threats: Array = []  ## [world pos, attack id, seconds left]
var objective: String = ""
var boot: float = 1.0
## Live tracked target slots (pooled, capped at MAX_TRACKED_TARGETS).
var tracked_targets: Array[Dictionary] = []
## Active banners (priority-ordered, capped at MAX_VISIBLE_BANNERS).
var active_banners: Array[Dictionary] = []
var active_phase_card: Dictionary = {}  ## {title, subtitle, left, dur}
var lock_warning_active: bool = false
var lock_warning_pos: Vector3 = Vector3.ZERO
var shield_ripple: float = 0.0
## External ECM jamming and smoke obscuration levels (0..1; decay over time when not refreshed).
var ecm_level: float = 0.0
var smoke_level: float = 0.0
## Active enemy mechs registered in the arena (populated in X6/X7).
var enemy_mechs: Array[Node3D] = []

var _font: Font = null
var _banner_font: Font = null
var _banner_tex: Texture2D = null
var _hex_tex: Texture2D = null
var _warn_icon: Texture2D = null
var _hit_left: float = 0.0
var _hit_color: Color = Color.WHITE
var _hit_heavy: bool = false
var _target_prev: Vector3 = Vector3.INF
var _target_vel: Vector3 = Vector3.ZERO
var _mon_prev: Vector3 = Vector3.INF
var _mon_vel: Vector3 = Vector3.ZERO
var _blink: float = 0.0
var _comms: Array = []  ## queue of [text, seconds left]
var _banner_cooldowns: Dictionary = {}  ## event_id -> seconds left
var _target_pool: Array[Dictionary] = []
var _frame_snap: Dictionary = {}  ## target_id -> 0..1 snap-on animation
var _lag_pos: Dictionary = {}  ## target_id -> delayed world pos under degradation
var _vision: Dictionary = {}
var _last_reticle_obstructed: bool = false
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_font = IconLibrary.hud_font("ui.font.hud_mono")
	_banner_font = IconLibrary.hud_font("ui.font.banner_display")
	_banner_tex = IconLibrary.overlay("banner_frame")
	_hex_tex = IconLibrary.overlay("hex_pattern")
	_warn_icon = IconLibrary.get_icon(&"warning")
	_rng.seed = RunRng.derive(&"fx")
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size = Vector2(VIEWPORT_SIZE)
	for _i: int in MAX_TRACKED_TARGETS:
		_target_pool.append({
			"id": &"", "kind": &"kaiju", "pos": Vector3.ZERO, "label": "",
			"type_tag": "", "size_tag": "", "threat": 0, "threat_tag": "T1",
			"dist": 0.0, "uv": Vector2.ZERO, "occluded": false, "edge_dir": Vector2.ZERO,
			"is_part": false, "is_weak": false, "priority_rank": 0,
		})
	Events.hit_confirmed.connect(_on_hit_confirmed)
	Events.mech_shield_blocked.connect(func(_p: bool) -> void: shield_ripple = 1.0)
	Events.condition_event.connect(push_condition_event)
	Events.phase_changed.connect(func(_old: int, new_p: int) -> void:
		show_phase_card("PHASE %d" % new_p, "THREAT LEVEL ESCALATION")
		push_condition_event(&"PHASE_SHIFT", "PHASE %d" % new_p))
	Events.monster_telegraph.connect(func(id: StringName, at: Vector3) -> void:
		threats.append([at, id, THREAT_TIME])
		if threats.size() > 6:
			threats.pop_front())
	Events.enemy_lock_warning.connect(func(active: bool, pos: Vector3) -> void:
		lock_warning_active = active
		lock_warning_pos = pos)
	Events.objective_changed.connect(func(text: String) -> void: objective = text)
	Events.comms.connect(func(text: String, duration: float) -> void:
		if _comms.size() >= 4:
			_comms.remove_at(1)
		_comms.append([text, duration]))


func comms_text() -> String:
	return str(_comms[0][0]) if not _comms.is_empty() else ""


func speed_kmh() -> int:
	return roundi(mech.ground_speed() * 3.6) if mech else 0


func reticle_obstructed() -> bool:
	return _last_reticle_obstructed


func sensor_tier_def() -> SensorTierDef:
	var bank: SensorTierBank = SensorTierBank.get_bank()
	if bank == null:
		return SensorTierDef.new()
	var idx: int = bank.tier_for_stats(mech.stats) if mech and mech.stats else SensorTierDef.Tier.BASIC
	return bank.get_tier(idx)


func vision_state() -> Dictionary:
	if _vision.is_empty():
		_refresh_vision_state()
	return _vision


func _refresh_vision_state() -> void:
	var tier: SensorTierDef = sensor_tier_def()
	var sensor_deg: float = mech.integrity.hud_degradation() if mech and mech.integrity else 0.0
	var weather_obs: float = clampf(1.0 - WeatherManager.lock_range() / 700.0, 0.0, 1.0) if WeatherManager.table else 0.0
	var has_thermal: bool = mech != null and mech.stats != null and mech.stats.thermal > 0.0
	_vision = VisionDegradation.compute(sensor_deg, weather_obs, smoke_level, ecm_level, tier, has_thermal)


## The adaptation meter (spec v2 11.7 & v2.1 1.5: resistance intel, not health).
static func adapt_text(a: MonsterAdaptation) -> String:
	var c: int = a.top()
	var level: float = a.level(c)
	return "ADAPTING: %s %d%%" % [MonsterAdaptation.NAMES[c], roundi(level * 100.0)] if level >= 0.01 else ""


## Pushes a ConditionEvent banner into the priority queue respecting cooldowns
## and MAX_VISIBLE_BANNERS (spec v2.1 1.5, 1.7).
func push_condition_event(event_id: StringName, subject: String = "") -> bool:
	if float(_banner_cooldowns.get(event_id, 0.0)) > 0.0:
		return false
	var bank: ConditionEventBank = ConditionEventBank.get_bank()
	var ev: ConditionEvent = bank.get_event(event_id) if bank else null
	if ev == null:
		return false
	_banner_cooldowns[event_id] = ev.cooldown
	var txt: String = ev.banner_text if subject == "" else "%s // %s" % [ev.banner_text, subject.to_upper()]
	push_banner(event_id, txt, ev.secondary_label, ev.color, ev.priority, ev.duration)
	if ev.audio_cue != &"" and AudioManager.has_event(ev.audio_cue):
		AudioManager.play(ev.audio_cue)
	return true


func push_banner(key: StringName, text: String, sub: String, color: Color, priority: int, duration: float) -> void:
	for i: int in range(active_banners.size() - 1, -1, -1):
		if active_banners[i]["key"] == key:
			active_banners.remove_at(i)
	active_banners.append({
		"key": key,
		"text": text,
		"sub": sub,
		"color": color,
		"priority": priority,
		"left": maxf(duration, 0.5),
		"dur": maxf(duration, 0.5),
	})
	active_banners.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["priority"]) > int(b["priority"]))
	while active_banners.size() > MAX_VISIBLE_BANNERS:
		active_banners.pop_back()


func show_phase_card(title: String, subtitle: String = "", duration: float = 2.2) -> void:
	active_phase_card = {"title": title, "subtitle": subtitle, "left": duration, "dur": duration}


func _on_hit_confirmed(kind: StringName, _pos: Vector3, damage: float) -> void:
	_hit_left = HIT_TIME
	var pal: Dictionary = Settings.hud_colors()
	match kind:
		&"weak", &"weakpoint":
			_hit_color = pal["alert"] as Color
			_hit_heavy = true
		&"flesh":
			_hit_color = pal["danger"] as Color
			_hit_heavy = damage >= 300.0
		_:
			_hit_color = pal["primary"] as Color
			_hit_heavy = damage >= 300.0


func _process(delta: float) -> void:
	var probe_t0: int = PerfProbe.start()
	_probed_process(delta)
	PerfProbe.stop(&"hud_canvas.process", probe_t0)


func _probed_process(delta: float) -> void:
	_hit_left = maxf(_hit_left - delta, 0.0)
	shield_ripple = move_toward(shield_ripple, 0.0, delta * 2.5)
	ecm_level = move_toward(ecm_level, 0.0, delta * 0.45)
	smoke_level = move_toward(smoke_level, 0.0, delta * 0.35)
	_blink = fmod(_blink + delta, 1.0)
	for k: StringName in _banner_cooldowns.keys():
		var left: float = float(_banner_cooldowns[k]) - delta
		if left <= 0.0:
			_banner_cooldowns.erase(k)
		else:
			_banner_cooldowns[k] = left
	for i: int in range(active_banners.size() - 1, -1, -1):
		active_banners[i]["left"] = float(active_banners[i]["left"]) - delta
		if float(active_banners[i]["left"]) <= 0.0:
			active_banners.remove_at(i)
	if not active_phase_card.is_empty():
		active_phase_card["left"] = float(active_phase_card["left"]) - delta
		if float(active_phase_card["left"]) <= 0.0:
			active_phase_card.clear()
	for i: int in range(threats.size() - 1, -1, -1):
		threats[i][2] = float(threats[i][2]) - delta
		if float(threats[i][2]) <= 0.0:
			threats.remove_at(i)
	if not _comms.is_empty():
		_comms[0][1] = float(_comms[0][1]) - delta
		if float(_comms[0][1]) <= 0.0:
			_comms.pop_front()
	if mech and is_instance_valid(mech.target_node):
		var p: Vector3 = mech.target_node.global_position
		if _target_prev.is_finite() and delta > 0.0:
			_target_vel = _target_vel.lerp((p - _target_prev) / delta, 0.2)
		_target_prev = p
	else:
		_target_prev = Vector3.INF
		_target_vel = Vector3.ZERO
	var mon: Node3D = GameState.monster
	if mon and is_instance_valid(mon):
		var mp: Vector3 = mon.global_position
		if _mon_prev.is_finite() and delta > 0.0:
			_mon_vel = _mon_vel.lerp((mp - _mon_prev) / delta, 0.2)
		_mon_prev = mp
	else:
		_mon_prev = Vector3.INF
		_mon_vel = Vector3.ZERO
	_refresh_vision_state()
	if bool(_vision.get("lock_broken", false)) and mech and mech.weapons and mech.weapons.lock:
		mech.weapons.lock.reset()
	_gather_tracked_targets(delta)
	queue_redraw()


## Populates the pre-allocated pooled tracked_targets array capped at MAX_TRACKED_TARGETS (16),
## prioritised by threat and distance without heap-allocating new target dictionaries.
func populate_targets(raw: Array[Dictionary], delta: float = 0.016) -> void:
	tracked_targets.clear()
	raw.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if int(a["threat"]) != int(b["threat"]):
			return int(a["threat"]) > int(b["threat"])
		return float(a["dist"]) < float(b["dist"]))
	var latency: float = float(_vision.get("latency", 0.0))
	var lag_alpha: float = 1.0 if latency <= 0.005 else clampf(delta / maxf(latency, 0.02), 0.05, 1.0)
	var n: int = mini(raw.size(), MAX_TRACKED_TARGETS)
	var seen: Dictionary = {}
	for i: int in n:
		var src: Dictionary = raw[i]
		var slot: Dictionary = _target_pool[i]
		var tid: StringName = src["id"] as StringName
		seen[tid] = true
		var snap: float = clampf(float(_frame_snap.get(tid, 0.0)) + delta / 0.22, 0.0, 1.0)
		_frame_snap[tid] = snap
		var true_pos: Vector3 = src["pos"] as Vector3
		var prev_pos: Vector3 = _lag_pos.get(tid, true_pos) as Vector3
		var shown_pos: Vector3 = prev_pos.lerp(true_pos, lag_alpha)
		_lag_pos[tid] = shown_pos
		slot["id"] = tid
		slot["kind"] = src.get("kind", &"kaiju")
		slot["pos"] = shown_pos
		slot["label"] = src.get("label", "")
		slot["type_tag"] = src.get("type_tag", "KAIJU")
		slot["size_tag"] = src.get("size_tag", "")
		slot["threat"] = int(src["threat"])
		slot["threat_tag"] = src.get("threat_tag", "T3")
		slot["dist"] = float(src["dist"])
		slot["is_part"] = bool(src.get("is_part", false))
		slot["is_weak"] = bool(src.get("is_weak", false))
		slot["priority_rank"] = i + 1
		var proj: Dictionary = _project(shown_pos)
		slot["uv"] = proj["uv"]
		slot["occluded"] = not bool(proj["visible"])
		slot["edge_dir"] = proj["edge_dir"]
		tracked_targets.append(slot)
	for k: StringName in _frame_snap.keys():
		if not seen.has(k):
			_frame_snap.erase(k)
			_lag_pos.erase(k)


func _gather_tracked_targets(delta: float = 0.016) -> void:
	if mech == null or not is_instance_valid(mech):
		tracked_targets.clear()
		return
	var tier: SensorTierDef = sensor_tier_def()
	var max_range: float = tier.scan_range + (mech.stats.lock_range_bonus if mech.stats else 0.0)
	var raw: Array[Dictionary] = []
	var mon_node: Node3D = GameState.monster
	var mon: Monster = mon_node as Monster
	if mon_node and is_instance_valid(mon_node) and (mon == null or not mon.dead):
		var d: float = mech.global_position.distance_to(mon_node.global_position)
		if d <= max_range:
			var sz_tag: String = String(mon.stats.size_class).to_upper() if mon and mon.stats and mon.stats.size_class != &"" else "APEX"
			var phase_n: int = mon.model.phase if mon and mon.model else 1
			var threat_t: String = "T%d" % clampi(phase_n + 2, 1, 5)
			raw.append({
				"id": &"monster", "kind": &"kaiju",
				"pos": mon_node.global_position + Vector3(0.0, 22.0, 0.0),
				"label": GameInfo.monster_name(), "type_tag": "KAIJU", "size_tag": sz_tag,
				"threat": 100 + phase_n * 10, "threat_tag": threat_t, "dist": d,
				"is_part": false, "is_weak": false,
			})
		# Advanced+ unlocks live monster part frames (head, limbs, tail, plates, weak points).
		if tier.part_frames and Settings.hud_density >= Settings.HudDensity.FULL_ANALYSIS and mon and mon.body and mon.model:
			for part_id: StringName in mon.body.aim_nodes:
				if not mon.model.alive(part_id):
					continue
				var pnode: Node3D = mon.body.aim_nodes[part_id] as Node3D
				if pnode == null or not is_instance_valid(pnode):
					continue
				var pd: float = mech.global_position.distance_to(pnode.global_position)
				if pd > max_range:
					continue
				var is_wp: bool = mon.stats.weak_points.has(part_id) or (part_id == &"core" and mon.model.core_exposed())
				var is_locked_p: bool = part_id == mech.target_id
				raw.append({
					"id": part_id, "kind": &"part",
					"pos": pnode.global_position,
					"label": _part_label(part_id),
					"type_tag": "WEAK" if is_wp else "PART",
					"size_tag": "",
					"threat": 140 if is_locked_p else (95 if is_wp else 65),
					"threat_tag": "WP" if is_wp else "PT",
					"dist": pd, "is_part": true, "is_weak": is_wp,
				})
		elif mech.target_node and is_instance_valid(mech.target_node):
			var td: float = mech.global_position.distance_to(mech.target_node.global_position)
			if td <= max_range:
				raw.append({
					"id": mech.target_id, "kind": &"part",
					"pos": mech.target_node.global_position,
					"label": _part_label(mech.target_id), "type_tag": "TGT", "size_tag": "",
					"threat": 120, "threat_tag": "TGT", "dist": td, "is_part": true, "is_weak": false,
				})
	# Enemy mechs (X6/X7) registered in GameState.enemy_mechs or explicit enemy_mechs list.
	var seen_em: Dictionary = {}
	var all_em: Array[Node3D] = []
	for em0: Node3D in GameState.enemy_mechs:
		if is_instance_valid(em0) and not seen_em.has(em0.get_instance_id()):
			seen_em[em0.get_instance_id()] = true
			all_em.append(em0)
	for em1: Node3D in enemy_mechs:
		if is_instance_valid(em1) and not seen_em.has(em1.get_instance_id()):
			seen_em[em1.get_instance_id()] = true
			all_em.append(em1)
	for em: Node3D in all_em:
		if em.get("destroyed"):
			continue
		var ed: float = mech.global_position.distance_to(em.global_position)
		if ed > max_range:
			continue
		var arch: String = str(em.get_meta(&"archetype", "MECH")).to_upper()
		var thr: int = int(em.get_meta(&"threat_rating", 3))
		raw.append({
			"id": StringName("mech_%d" % em.get_instance_id()), "kind": &"mech",
			"pos": em.global_position + Vector3(0.0, 14.0, 0.0),
			"label": str(em.get_meta(&"callsign", arch)),
			"type_tag": arch, "size_tag": str(em.get_meta(&"weapon_class", "")),
			"threat": 85 + thr * 8, "threat_tag": "T%d" % clampi(thr, 1, 5), "dist": ed,
			"is_part": false, "is_weak": false,
		})
	populate_targets(raw, delta)


func _project(world_pos: Vector3) -> Dictionary:
	if cockpit and is_instance_valid(cockpit):
		return cockpit.project_world_to_glass(world_pos)
	return {"visible": true, "uv": Vector2(0.5, 0.5), "edge_dir": Vector2.ZERO, "occluded_by_strut": false}


static func _part_label(id: StringName) -> String:
	var mon := GameState.monster as Monster
	return mon.stats.part_name(id) if mon and is_instance_valid(mon) and mon.stats else String(id).to_upper().replace("_", " ")


func _draw() -> void:
	var probe_t0: int = PerfProbe.start()
	_probed_draw()
	PerfProbe.stop(&"hud_canvas.draw", probe_t0)


func _probed_draw() -> void:
	if mech == null or not is_instance_valid(mech) or mech.rig == null:
		return
	var pal: Dictionary = Settings.hud_colors()
	var pri: Color = pal["primary"] as Color
	var sec: Color = pal["secondary"] as Color
	var alert_c: Color = pal["alert"] as Color
	var crit_c: Color = pal["danger"] as Color
	var friendly_c: Color = pal["friendly"] as Color
	var density: int = Settings.hud_density
	var tier: SensorTierDef = sensor_tier_def()
	var deg: Dictionary = vision_state()

	if GameState.flow == GameState.Flow.INTRO:
		var skip: String = "[%s] SKIP" % Bindings.key(&"skip_intro")
		_text(Vector2(size.x - 180.0, size.y - 40.0), skip, Color(pri, 0.75), 18)
	if boot < 1.0:
		_draw_boot(pri)
		return

	# Ground & world-space vision assist overlays render beneath reticle and banners.
	if density >= Settings.HudDensity.STANDARD and not bool(deg.get("hide_frames", false)):
		if tier.danger_zones:
			_draw_danger_zones(alert_c, crit_c)
	if density >= Settings.HudDensity.FULL_ANALYSIS and not bool(deg.get("hide_frames", false)):
		if tier.structural_analysis:
			_draw_structural_analysis(sec, alert_c, crit_c)
		if bool(deg.get("wireframe_active", false)):
			_draw_wireframe_vision(friendly_c, sec)
		if tier.predicted_path:
			_draw_predicted_path(pri, alert_c)
		if tier.projectile_arcs:
			_draw_projectile_arcs(alert_c, crit_c)

	_draw_reticle(pri, sec, crit_c)
	if density >= Settings.HudDensity.STANDARD:
		_draw_compass(pri, crit_c)
		_draw_speed(pri, alert_c)
		if not bool(deg.get("hide_frames", false)):
			_draw_targets(pri, alert_c, crit_c, tier, deg)
		elif _blink < 0.6:
			_text(Vector2(size.x * 0.5 - 110.0, 162.0), "SENSORS JAMMED // NO TRACK", crit_c, 16)
	_draw_threats(alert_c, crit_c, tier)
	_draw_objective_markers(friendly_c)
	if shield_ripple > 0.01:
		_draw_shield_hex(friendly_c, shield_ripple)
	_draw_banners(alert_c, crit_c)
	_draw_phase_card(crit_c)
	_draw_grapple(pri, alert_c, crit_c)
	_draw_warnings(pri, alert_c, crit_c)
	_draw_repair_menu(pri, sec, alert_c, crit_c)
	if Settings.mirror_subtitles_on_glass:
		_draw_subtitle_mirror(pri)


func _draw_boot(pri: Color) -> void:
	var shown: int = mini(int(boot * float(BOOT_LINES.size() + 1)), BOOT_LINES.size())
	var pos := Vector2(size.x * 0.5 - 240.0, size.y * 0.28)
	for i: int in shown:
		_text(pos + Vector2(0.0, float(i) * 32.0), BOOT_LINES[i], pri, 22)
	if shown < BOOT_LINES.size() and _blink < 0.5:
		_text(pos + Vector2(0.0, float(shown) * 32.0), "_", pri, 22)


func _draw_reticle(pri: Color, sec: Color, crit_c: Color) -> void:
	var w: MechWeapons = mech.weapons
	var proj: Dictionary = _project(w.aim_point)
	var reticle: Vector2 = (proj["uv"] as Vector2) * size
	_last_reticle_obstructed = not bool(proj["visible"])
	var r: float = clampf(16.0 + w.spread_deg() * 8.0, 14.0, 96.0)
	if _hit_left > 0.0:
		r += 6.0 * (_hit_left / HIT_TIME)  # reticle reaction pulse on confirmed hit (no damage numbers)
	var col: Color = crit_c if mech.weapons_locked() else (_hit_color if _hit_left > 0.0 else pri)
	var lw: float = 2.0 * Settings.hud_outline
	draw_arc(reticle, r, 0.0, TAU, 36, col, lw, true)
	for k: int in 4:
		var d := Vector2.from_angle(float(k) * PI * 0.5)
		draw_line(reticle + d * (r + 4.0), reticle + d * (r + 14.0), col, lw)
	if _last_reticle_obstructed:
		_text(reticle + Vector2(-46.0, r + 24.0), HudStrings.primary(&"HUD_OBSTRUCTED"), crit_c, 14)
	if w.charge() > 0.0:
		draw_arc(reticle, r + 18.0, -PI * 0.5, -PI * 0.5 + TAU * w.charge(), 40, sec, 3.0 * Settings.hud_outline, true)
	if mech.scan and mech.scan.progress > 0.01 and mech.scan.progress < 1.0:
		draw_arc(reticle, r + 25.0, -PI * 0.5, -PI * 0.5 + TAU * mech.scan.progress, 36, sec, 2.2 * Settings.hud_outline, true)
		var stxt: String = "SCAN %d%%" % roundi(mech.scan.progress * 100.0)
		_text(reticle + Vector2(r + 30.0, 4.0), stxt, sec, 12)
	if _hit_left > 0.0:
		var a: float = _hit_left / HIT_TIME
		var s: float = 18.0 if _hit_heavy else 12.0
		var hc := Color(_hit_color, a)
		for k: int in 4:
			var d := Vector2.from_angle(PI * 0.25 + float(k) * PI * 0.5)
			draw_line(reticle + d * 6.0, reticle + d * (6.0 + s), hc, 3.0 if _hit_heavy else 2.0)


## Target tracking brackets + part frames + scan-line snap-on + lead indicator + edge indicators.
## NEVER draws any health bar or HP percentage (spec v2.1 1.5, 1.6).
func _draw_targets(pri: Color, alert_c: Color, crit_c: Color, tier: SensorTierDef, deg: Dictionary) -> void:
	var lock: LockOn = mech.weapons.lock
	var lw: float = 2.0 * Settings.hud_outline
	var dashed: bool = bool(deg.get("dashed", false))
	var estimated: bool = bool(deg.get("estimated", false))
	var jitter: float = float(deg.get("jitter", 0.0))
	var full_mode: bool = Settings.hud_density >= Settings.HudDensity.FULL_ANALYSIS
	var mon: Monster = GameState.monster as Monster
	var telegraph_atk: AttackStats = mon.ai.telegraph_attack() if mon and is_instance_valid(mon) and mon.ai else null
	for slot: Dictionary in tracked_targets:
		var p: Vector2 = (slot["uv"] as Vector2) * size
		if jitter > 0.2:
			p += Vector2(_rng.randf_range(-jitter, jitter), _rng.randf_range(-jitter, jitter))
		var occluded: bool = bool(slot["occluded"])
		var is_part: bool = bool(slot["is_part"])
		var is_weak: bool = bool(slot["is_weak"])
		var is_primary: bool = slot["id"] == mech.target_id and mech.target_id != &""
		var col: Color = crit_c if (is_primary and lock.is_locked()) else (alert_c if (is_primary or is_weak) else pri)
		if occluded:
			if is_part and not is_primary:
				continue
			var dir: Vector2 = (slot["edge_dir"] as Vector2).normalized()
			if dir.length_squared() < 0.01:
				dir = Vector2.RIGHT
			var side := Vector2(-dir.y, dir.x)
			draw_colored_polygon(PackedVector2Array([p, p - dir * 18.0 + side * 10.0, p - dir * 18.0 - side * 10.0]), col)
			_text(p - dir * 32.0 + Vector2(-24.0, 4.0), "%dm" % int(slot["dist"]), col, 13)
			continue
		var dist: float = maxf(float(slot["dist"]), 1.0)
		var base_half: float = 1500.0 if is_part else 2400.0
		var half: float = clampf(base_half / dist, 16.0 if is_part else 24.0, 56.0 if is_part else 82.0)
		var alpha: float = 1.0
		# Part frames shrink and fade close up and never cover weak-point centers (spec v2.1 1.6).
		if dist < 55.0:
			var close_k: float = clampf(dist / 55.0, 0.35, 1.0)
			half *= close_k
			if is_part:
				alpha = clampf(0.35 + close_k * 0.65, 0.35, 1.0)
		if estimated:
			half *= 1.25  # wider uncertainty frame for estimated targets
		var snap: float = float(_frame_snap.get(slot["id"], 1.0))
		var snap_half: float = half * (1.0 + (1.0 - snap) * 0.45)
		var draw_col := Color(col, alpha * (0.72 if dashed and _blink > 0.7 else 1.0))
		for k: int in 4:
			var sx: float = -1.0 if k % 2 == 0 else 1.0
			var sy: float = -1.0 if k < 2 else 1.0
			var corner := p + Vector2(sx, sy) * snap_half
			var leg: float = snap_half * (0.34 if is_part else 0.4)
			if dashed:
				draw_dashed_line(corner, corner - Vector2(sx * leg, 0.0), draw_col, lw, 6.0)
				draw_dashed_line(corner, corner - Vector2(0.0, sy * leg), draw_col, lw, 6.0)
			else:
				draw_line(corner, corner - Vector2(sx * leg, 0.0), draw_col, lw)
				draw_line(corner, corner - Vector2(0.0, sy * leg), draw_col, lw)
		# Scan-line snap-on sweep during acquisition animation.
		if snap < 0.99:
			var sy_scan: float = lerpf(p.y - snap_half, p.y + snap_half, snap)
			draw_line(Vector2(p.x - snap_half, sy_scan), Vector2(p.x + snap_half, sy_scan), Color(draw_col, 0.7), 1.5)
		if is_primary and lock.progress > 0.0 and not bool(deg.get("lock_broken", false)):
			draw_arc(p, snap_half * 0.74, -PI * 0.5, -PI * 0.5 + TAU * lock.progress, 32, draw_col, 2.5, true)
		var top_tag: String = "%s %s %s" % [str(slot["type_tag"]), str(slot["size_tag"]), str(slot["threat_tag"])]
		if estimated:
			top_tag = "EST // " + top_tag
		if tier.multi_priority and full_mode and not is_part:
			var rank: int = int(slot["priority_rank"])
			if rank <= 3:
				top_tag = "P%d %s" % [rank, top_tag]
		_text(p + Vector2(-snap_half, -snap_half - 6.0), "%s  %dm" % [top_tag.strip_edges(), int(dist)], draw_col, 11 if is_part else 12)
		var lbl: String = str(slot["label"])
		if is_primary and lock.is_locked() and not bool(deg.get("lock_broken", false)):
			lbl += "  LOCK x%d" % mech.weapons.salvo
		_text(p + Vector2(-snap_half, snap_half + 16.0), lbl, draw_col, 12 if is_part else 14)
		# Pattern readout during monster telegraph (spec v2.1 1.8: Advanced/Elite + Full density).
		if slot["id"] == &"monster" and telegraph_atk and tier.pattern_readout and full_mode:
			var pat: String = "%s: %s" % [HudStrings.primary(&"HUD_PATTERN"), telegraph_atk.label()]
			_text(p + Vector2(snap_half + 10.0, -4.0), pat, crit_c, 13)
	# Reticle lead indicator (Basic+).
	var t: Node3D = mech.target_node
	var speed: float = mech.weapons.lead_speed()
	if t and is_instance_valid(t) and _target_vel.length() > 0.5 and speed > 0.0 and not bool(deg.get("lock_broken", false)):
		var dist: float = mech.aim_origin().distance_to(t.global_position)
		var lead_proj: Dictionary = _project(t.global_position + _target_vel * (dist / speed))
		if bool(lead_proj["visible"]):
			var lp: Vector2 = (lead_proj["uv"] as Vector2) * size
			draw_polyline(PackedVector2Array([lp + Vector2(0, -8), lp + Vector2(8, 0), lp + Vector2(0, 8), lp + Vector2(-8, 0), lp + Vector2(0, -8)]), pri, 1.8, true)


## Projects hex-patterned ground danger zones driven by MonsterAI telegraph timer
## and active acid pools (spec v2.1 1.6; Advanced+).
func _draw_danger_zones(alert_c: Color, crit_c: Color) -> void:
	var mon: Monster = GameState.monster as Monster
	if mon == null or not is_instance_valid(mon) or mon.ai == null:
		return
	var zones: Array[DangerZone] = []
	var active_z: DangerZone = mon.ai.active_danger_zone()
	if active_z:
		zones.append(active_z)
	for pool: AcidPool in mon.ai.active_pools():
		zones.append(DangerZone.from_pool(pool.global_position, pool.radius))
	for z: DangerZone in zones:
		var col: Color = alert_c if z.is_hazard_pool else crit_c
		_draw_world_polyline(z.outline_points(20), Color(col, 0.78), 2.2)
		if not z.is_hazard_pool:
			_draw_world_polyline(z.fill_points(z.progress, 20), Color(col, 0.95), 2.8)
		for hex: PackedVector3Array in z.hex_cells(16.0, 10):
			_draw_world_polyline(hex, Color(col, 0.42), 1.3)


## Projects predicted enemy ground path (Advanced+, Full Analysis).
func _draw_predicted_path(pri: Color, alert_c: Color) -> void:
	var mon: Node3D = GameState.monster
	if mon == null or not is_instance_valid(mon):
		return
	var flat_v := Vector3(_mon_vel.x, 0.0, _mon_vel.z)
	if flat_v.length() < 1.5:
		return
	var pts := PackedVector3Array()
	var base := Vector3(mon.global_position.x, 1.5, mon.global_position.z)
	for k: int in 5:
		pts.append(base + flat_v * (float(k) * 0.5))
	_draw_world_polyline(pts, Color(alert_c if flat_v.length() > 14.0 else pri, 0.7), 2.0, true)


## Projects incoming hostile projectile ballistic arcs (Advanced+, Full Analysis).
func _draw_projectile_arcs(alert_c: Color, crit_c: Color) -> void:
	var pm: ProjectileManager = GameState.projectiles
	if pm == null or not is_instance_valid(pm):
		return
	var incoming: Array[Dictionary] = pm.hostile_projectiles(mech, 6)
	for pr: Dictionary in incoming:
		var pos: Vector3 = pr["pos"] as Vector3
		var vel: Vector3 = pr["vel"] as Vector3
		var grav: float = float(pr["gravity"])
		var pts := PackedVector3Array()
		for step: int in 7:
			var t: float = float(step) * 0.25
			var pt: Vector3 = pos + vel * t + Vector3(0.0, -0.5 * grav * t * t, 0.0)
			if pt.y < 0.2:
				pt.y = 0.2
				pts.append(pt)
				break
			pts.append(pt)
		var col: Color = crit_c if int(pr["kind"]) == ProjectileManager.Kind.MISSILE else alert_c
		_draw_world_polyline(pts, Color(col, 0.85), 2.0, true)


## Structural integrity overlay for nearby standing buildings (Elite, Full Analysis).
func _draw_structural_analysis(sec: Color, alert_c: Color, crit_c: Color) -> void:
	var city: City = GameState.city as City
	if city == null or not is_instance_valid(city):
		return
	var drawn: int = 0
	for b: Building in city.buildings:
		if drawn >= 8:
			break
		if not is_instance_valid(b) or b.destroyed:
			continue
		var d: float = mech.global_position.distance_to(b.global_position)
		if d > 220.0:
			continue
		var frac: float = b.intact_fraction()
		var col: Color = sec if frac > 0.7 else (alert_c if frac > 0.35 else crit_c)
		var top_pos: Vector3 = b.global_position + Vector3(0.0, b.height() * 0.65, 0.0)
		var proj: Dictionary = _project(top_pos)
		if not bool(proj["visible"]):
			continue
		var p: Vector2 = (proj["uv"] as Vector2) * size
		var sz_px: float = clampf(1100.0 / maxf(d, 20.0), 10.0, 32.0)
		draw_rect(Rect2(p - Vector2(sz_px, sz_px), Vector2(sz_px * 2.0, sz_px * 2.0)), Color(col, 0.55), false, 1.5)
		var tag: String = "COLLAPSE" if frac <= 0.35 else "INTACT %d%%" % roundi(frac * 100.0)
		_text(p + Vector2(-sz_px, -sz_px - 4.0), tag, Color(col, 0.8), 10)
		drawn += 1


## Wireframe vision through smoke, fog, and rubble (Elite, Full Analysis).
func _draw_wireframe_vision(friendly_c: Color, sec: Color) -> void:
	var mon: Monster = GameState.monster as Monster
	if mon == null or not is_instance_valid(mon) or mon.dead:
		return
	var c: Vector3 = mon.global_position + Vector3(0.0, 22.0, 0.0)
	var half := Vector3(14.0, 22.0, 14.0) * mon.stats.body_scale
	var corners: Array[Vector3] = []
	for sx: float in [-1.0, 1.0]:
		for sy: float in [-1.0, 1.0]:
			for sz: float in [-1.0, 1.0]:
				corners.append(c + Vector3(sx * half.x, sy * half.y, sz * half.z))
	var edges: Array[Vector2i] = [
		Vector2i(0, 1), Vector2i(2, 3), Vector2i(4, 5), Vector2i(6, 7),
		Vector2i(0, 2), Vector2i(1, 3), Vector2i(4, 6), Vector2i(5, 7),
		Vector2i(0, 4), Vector2i(1, 5), Vector2i(2, 6), Vector2i(3, 7),
	]
	var col := Color(friendly_c.lerp(sec, 0.5), 0.72)
	for e: Vector2i in edges:
		var p0: Dictionary = _project(corners[e.x])
		var p1: Dictionary = _project(corners[e.y])
		if bool(p0["visible"]) and bool(p1["visible"]):
			draw_line((p0["uv"] as Vector2) * size, (p1["uv"] as Vector2) * size, col, 1.4)


func _draw_world_polyline(pts: PackedVector3Array, col: Color, width: float, dashed: bool = false) -> void:
	if pts.size() < 2:
		return
	for i: int in pts.size() - 1:
		var p0: Dictionary = _project(pts[i])
		var p1: Dictionary = _project(pts[i + 1])
		if not bool(p0["visible"]) or not bool(p1["visible"]):
			continue
		var a: Vector2 = (p0["uv"] as Vector2) * size
		var b: Vector2 = (p1["uv"] as Vector2) * size
		if dashed:
			draw_dashed_line(a, b, col, width, 8.0)
		else:
			draw_line(a, b, col, width)


func _draw_compass(pri: Color, crit_c: Color) -> void:
	var w: float = 460.0
	var cx: float = size.x * 0.5
	var y: float = 76.0
	var heading: float = fposmod(-rad_to_deg(mech.torso_world_yaw()), 360.0)
	var px: float = w / COMPASS_SPAN
	draw_line(Vector2(cx - w * 0.5, y), Vector2(cx + w * 0.5, y), Color(pri, 0.45), 1.5)
	var start: int = int(floor((heading - COMPASS_SPAN * 0.5) / 15.0)) * 15
	for deg: int in range(start, int(heading + COMPASS_SPAN * 0.5) + 15, 15):
		var x: float = cx + (float(deg) - heading) * px
		if absf(x - cx) > w * 0.5:
			continue
		var d: int = posmod(deg, 360)
		var major: bool = d % 45 == 0
		draw_line(Vector2(x, y), Vector2(x, y + (11.0 if major else 5.0)), pri, 1.5)
		if major:
			var lbl: String = {0: "N", 45: "NE", 90: "E", 135: "SE", 180: "S", 225: "SW", 270: "W", 315: "NW"}[d]
			_text(Vector2(x - 5.0 * float(lbl.length()), y + 26.0), lbl, pri, 14)
	draw_line(Vector2(cx, y - 6.0), Vector2(cx, y + 12.0), pri, 2.0)
	var mon: Node3D = GameState.monster
	if mon and is_instance_valid(mon):
		var rel: Vector3 = mon.global_position - mech.global_position
		var off: float = wrapf(rad_to_deg(atan2(rel.x, -rel.z)) - heading, -180.0, 180.0)
		var mx: float = cx + clampf(off, -COMPASS_SPAN * 0.5, COMPASS_SPAN * 0.5) * px
		draw_colored_polygon(PackedVector2Array([Vector2(mx, y - 2.0), Vector2(mx - 6.0, y - 12.0), Vector2(mx + 6.0, y - 12.0)]), crit_c)


func _draw_speed(pri: Color, alert_c: Color) -> void:
	var mode: String = ""
	if mech.boost.is_active():
		mode = "DASH"
	elif mech.slamming:
		mode = "SLAM"
	elif mech.jets.active:
		mode = "JETS"
	elif mech.sliding():
		mode = "SLIDE"
	elif mech.input.sprint and mech.input.move > 0.0:
		mode = "SPRINT"
	var line: String = "%d KM/H" % speed_kmh()
	var w: float = _font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, 20).x
	_text(Vector2(size.x * 0.5 - w * 0.5, 130.0), line, pri, 20)
	if mode != "":
		_text(Vector2(size.x * 0.5 + w * 0.5 + 12.0, 130.0), mode, alert_c, 14)


func _draw_threats(alert_c: Color, crit_c: Color, tier: SensorTierDef = null) -> void:
	var c: Vector2 = size * 0.5
	var fwd: Vector3 = mech.aim_direction()
	fwd.y = 0.0
	for t: Array in threats:
		var rel: Vector3 = (t[0] as Vector3) - mech.global_position
		rel.y = 0.0
		if rel.length_squared() < 1.0 or fwd.length_squared() < 0.0001:
			continue
		var ang: float = -fwd.signed_angle_to(rel, Vector3.UP)
		var dir := Vector2(sin(ang), -cos(ang))
		var a: float = clampf(float(t[2]) / 0.4, 0.0, 1.0)
		var col := Color(crit_c, a if _blink < 0.8 else a * 0.4)
		var tip: Vector2 = c + dir * 185.0
		var side := Vector2(-dir.y, dir.x)
		draw_colored_polygon(PackedVector2Array([tip, tip - dir * 22.0 + side * 14.0, tip - dir * 22.0 - side * 14.0]), col)
		var lbl: String = String(t[1] as StringName).to_upper().replace("_", " ")
		_text(c + dir * 148.0 - Vector2(36.0, -4.0), lbl, col, 13)
	if lock_warning_active:
		var col: Color = crit_c if _blink < 0.5 else alert_c
		_text(Vector2(size.x * 0.5 - 92.0, 180.0), "LOCK WARNING", col, 24)
		if tier and tier.lock_warnings and lock_warning_pos != Vector3.ZERO:
			var lrel: Vector3 = lock_warning_pos - mech.global_position
			lrel.y = 0.0
			if lrel.length_squared() > 1.0 and fwd.length_squared() > 0.0001:
				var lang: float = -fwd.signed_angle_to(lrel, Vector3.UP)
				var ldir := Vector2(sin(lang), -cos(lang))
				draw_line(c + ldir * 120.0, c + ldir * 175.0, col, 3.0)


func _draw_objective_markers(friendly_c: Color) -> void:
	if GameState.mission and GameState.mission.beacon and is_instance_valid(GameState.mission.beacon):
		var pos: Vector3 = GameState.mission.beacon.global_position + Vector3(0.0, 16.0, 0.0)
		var proj: Dictionary = _project(pos)
		var p: Vector2 = (proj["uv"] as Vector2) * size
		draw_rect(Rect2(p - Vector2(10.0, 10.0), Vector2(20.0, 20.0)), friendly_c, false, 2.0)
		_text(p + Vector2(-18.0, -14.0), "OBJ", friendly_c, 13)


func _draw_shield_hex(friendly_c: Color, strength: float) -> void:
	var c: Vector2 = size * 0.5
	var col := Color(friendly_c, strength * 0.45)
	if _hex_tex != null:
		var span: float = 340.0 + (1.0 - strength) * 140.0
		draw_texture_rect(_hex_tex, Rect2(c - Vector2(span, span), Vector2(span * 2.0, span * 2.0)), true, Color(friendly_c, strength * 0.35))
	for ring: int in 2:
		var rad: float = 120.0 + float(ring) * 85.0 + (1.0 - strength) * 90.0
		var pts := PackedVector2Array()
		for k: int in 7:
			var a: float = float(k) * TAU / 6.0
			pts.append(c + Vector2(cos(a), sin(a)) * rad)
		draw_polyline(pts, col, 2.5)


func _draw_banners(alert_c: Color, crit_c: Color) -> void:
	var y: float = 205.0
	var bfont: Font = _banner_font if _banner_font != null else _font
	for b: Dictionary in active_banners:
		var a: float = clampf(float(b["left"]) / 0.4, 0.0, 1.0)
		var col := Color(b["color"] as Color, a)
		var txt: String = str(b["text"])
		var rect := Rect2(size.x * 0.2, y, size.x * 0.6, 38.0)
		if _banner_tex != null:
			draw_texture_rect(_banner_tex, rect, false, Color(col.r, col.g, col.b, 0.85 * a))
		else:
			draw_rect(rect, Color(0.0, 0.0, 0.0, 0.55 * a))
			draw_rect(rect, col, false, 2.0)
		if _warn_icon != null:
			draw_texture_rect(_warn_icon, Rect2(rect.position.x + 28.0, rect.position.y + 6.0, 26.0, 26.0), false, col)
		var tw: float = bfont.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 24).x
		draw_string(bfont, Vector2((size.x - tw) * 0.5, y + 27.0), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 24, col if col.a > 0.1 else alert_c)
		y += 46.0
	if mech.heat.is_overheated() and active_banners.is_empty():
		var msg: String = "OVERHEAT // SYSTEMS OFFLINE %.1f" % mech.heat.overheat_left
		var tw: float = bfont.get_string_size(msg, HORIZONTAL_ALIGNMENT_LEFT, -1, 24).x
		draw_string(bfont, Vector2((size.x - tw) * 0.5, y), msg, HORIZONTAL_ALIGNMENT_LEFT, -1, 24, crit_c)


func _draw_phase_card(crit_c: Color) -> void:
	if active_phase_card.is_empty():
		return
	var a: float = clampf(float(active_phase_card["left"]) / 0.5, 0.0, 1.0)
	var bfont: Font = _banner_font if _banner_font != null else _font
	var rect := Rect2(size.x * 0.25, size.y * 0.34, size.x * 0.5, 96.0)
	if _banner_tex != null:
		draw_texture_rect(_banner_tex, rect, false, Color(crit_c.r, crit_c.g, crit_c.b, 0.9 * a))
	else:
		draw_rect(rect, Color(0.0, 0.0, 0.0, 0.72 * a))
		draw_rect(rect, Color(crit_c, a), false, 3.0)
	var title: String = str(active_phase_card["title"])
	var tw: float = bfont.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, 42).x
	draw_string(bfont, Vector2((size.x - tw) * 0.5, rect.position.y + 48.0), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 42, Color(crit_c, a))
	var sub: String = str(active_phase_card["subtitle"])
	if sub != "":
		var sw: float = _font.get_string_size(sub, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x
		_text(Vector2((size.x - sw) * 0.5, rect.position.y + 76.0), sub, Color(1.0, 0.85, 0.4, a), 16)


func _draw_grapple(pri: Color, alert_c: Color, crit_c: Color) -> void:
	var g: MechGrapple = mech.grapple
	var y: float = size.y * 0.68
	var line: String = ""
	var col: Color = alert_c
	if g.state == MechGrapple.State.GRAPPLE:
		line = "ALTERNATE [%s] [%s]  TEAR %s" % [Bindings.key(&"melee"), Bindings.key(&"alt_fire_left"), _part_label(g.part)]
		_bar(Vector2(size.x * 0.5 - 150.0, y + 14.0), "TEAR", g.progress, crit_c, "%.1fs" % g.time_left(), 240.0, 16.0)
	elif g.state == MechGrapple.State.FINISHER:
		col = crit_c
		line = "LOCKING CORE" if g.lock_progress() < 1.0 else ("BUNKER CHARGING" if g.charge() < 1.0 else "IMPACT")
		_bar(Vector2(size.x * 0.5 - 150.0, y + 14.0), "CHARGE", g.charge(), crit_c, "", 240.0, 16.0)
	elif not mech.prompt.is_empty():
		line = "[%s] %s" % [Bindings.key(mech.prompt["action"] as StringName), mech.prompt["text"]]
		col = alert_c if _blink < 0.5 else pri
	if line != "":
		var w: float = _font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, 24).x
		_text(Vector2((size.x - w) * 0.5, y), line, col, 24)


func _draw_warnings(pri: Color, alert_c: Color, crit_c: Color) -> void:
	if mech.destroyed:
		var big: String = "MECH DESTROYED"
		var bw: float = _font.get_string_size(big, HORIZONTAL_ALIGNMENT_LEFT, -1, 40).x
		_text(Vector2((size.x - bw) * 0.5, size.y * 0.44), big, crit_c, 40)
		return
	if mech.held_by:
		var grab_msg: String = "GRABBED // MASH BOOST TO BREAK FREE"
		var gw: float = _font.get_string_size(grab_msg, HORIZONTAL_ALIGNMENT_LEFT, -1, 24).x
		_text(Vector2((size.x - gw) * 0.5, size.y * 0.62), grab_msg, crit_c, 24)
		_bar(Vector2(size.x * 0.5 - 150.0, size.y * 0.62 + 14.0), "BREAK", mech.struggle, crit_c, "", 240.0, 16.0)
	var it: MechIntegrity = mech.integrity
	var dmg: String = ""
	if it.reactor_exposed():
		dmg = "REACTOR EXPOSED"
	elif it.damaged(&"reactor"):
		dmg = "REACTOR DAMAGED // POWER LOSS"
	elif it.damaged(&"cockpit"):
		dmg = "COCKPIT BREACH"
	elif it.structure < mech.stats.structure_max * 0.25:
		dmg = "STRUCTURE CRITICAL"
	if dmg != "" and _blink < 0.7:
		var dw: float = _font.get_string_size(dmg, HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x
		_text(Vector2((size.x - dw) * 0.5, 298.0), dmg, crit_c, 18)
	if mech.emergency_power and mech.emergency_power.is_active():
		var ep_key: StringName = &"HUD_SHUTDOWN" if mech.emergency_power.is_shutdown() else &"HUD_EMERGENCY_POWER"
		var ep_txt: String = "%s  %s" % [HudStrings.primary(ep_key), mech.emergency_power.formatted_countdown()]
		var ew: float = _font.get_string_size(ep_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 24).x
		var ep_col: Color = crit_c if (mech.emergency_power.is_shutdown() or _blink < 0.6) else alert_c
		draw_rect(Rect2((size.x - ew) * 0.5 - 14.0, 336.0, ew + 28.0, 34.0), Color(0.0, 0.0, 0.0, 0.65))
		draw_rect(Rect2((size.x - ew) * 0.5 - 14.0, 336.0, ew + 28.0, 34.0), ep_col, false, 2.0)
		_text(Vector2((size.x - ew) * 0.5, 361.0), ep_txt, ep_col, 24)
	if mech.sync and mech.sync.hud_glow():
		draw_rect(Rect2(14.0, 14.0, size.x - 28.0, size.y - 28.0), Color(alert_c, 0.28), false, 4.0)
		_text(Vector2(28.0, 46.0), "%s  %d%%" % [HudStrings.primary(&"HUD_SYNC_PEAK"), roundi(mech.sync.ratio)], alert_c, 14)
	elif mech.sync and mech.sync.aim_latency_sec() > 0.001 and _blink < 0.65:
		_text(Vector2(28.0, 46.0), "%s  %d%%" % [HudStrings.primary(&"HUD_SYNC_LOW"), roundi(mech.sync.ratio)], crit_c, 14)
	if mech.venting:
		_text(Vector2(size.x * 0.5 - 48.0, 324.0), "VENTING", alert_c, 18)
	elif mech.heat.is_warning() and _blink < 0.6:
		_text(Vector2(size.x * 0.5 - 70.0, 324.0), "HEAT WARNING", pri, 18)


func _draw_repair_menu(pri: Color, sec: Color, alert_c: Color, crit_c: Color) -> void:
	var it: MechIntegrity = mech.integrity
	if it == null or mech.destroyed:
		return
	var left_x: float = maxf(size.x * 0.14, 180.0)
	if it.repairing != &"":
		var dur: float = maxf(mech.stats.repair_duration, 0.1)
		var prog: float = clampf(1.0 - it.repair_left / dur, 0.0, 1.0)
		var bw: float = 360.0
		var bh: float = 64.0
		var bp := Vector2(left_x, size.y * 0.56)
		draw_rect(Rect2(bp, Vector2(bw, bh)), Color(0.02, 0.03, 0.04, 0.82))
		draw_rect(Rect2(bp, Vector2(bw, bh)), alert_c, false, 1.8)
		_text(bp + Vector2(12.0, 22.0), "REPAIRING %s  %.1fs" % [MechIntegrity.part_label(it.repairing), it.repair_left], alert_c, 16)
		_bar(bp + Vector2(12.0, 32.0), "PATCH", prog, sec, "WEAPONS OFF", 170.0, 14.0)
		return
	if not it.menu_open:
		return
	var rows: int = it.ids.size() + 1
	var row_h: float = 26.0
	var pw: float = 440.0
	var ph: float = 64.0 + float(rows) * row_h
	var origin := Vector2(left_x, clampf(size.y * 0.38, 130.0, size.y - ph - 90.0))
	draw_rect(Rect2(origin, Vector2(pw, ph)), Color(0.02, 0.03, 0.04, 0.82))
	draw_rect(Rect2(origin, Vector2(pw, ph)), pri, false, 2.0)
	_text(origin + Vector2(12.0, 22.0), "FIELD REPAIR // SELECT PART  [CHARGES: %d]" % it.charges, pri, 15)
	draw_line(origin + Vector2(10.0, 30.0), origin + Vector2(pw - 10.0, 30.0), Color(pri, 0.5), 1.0)
	var y: float = origin.y + 36.0
	for i: int in it.ids.size():
		var c: StringName = it.ids[i]
		var sel: bool = it.menu_index == i
		var frac: float = it.fraction(c)
		var can_fix: bool = it.can_repair(c)
		var row_r := Rect2(origin.x + 8.0, y, pw - 16.0, row_h - 2.0)
		if sel:
			draw_rect(row_r, Color(pri, 0.26))
			draw_rect(row_r, pri, false, 1.6)
		var row_col: Color = pri if sel else (crit_c if it.destroyed(c) else (alert_c if it.damaged(c) else sec))
		if not can_fix and not sel:
			row_col = Color(row_col, 0.62)
		var prefix: String = ">" if sel else " "
		_text(Vector2(row_r.position.x + 6.0, y + 17.0), "%s[%d] %-9s" % [prefix, i + 1, MechIntegrity.part_label(c)], row_col, 14)
		var bar_r := Rect2(row_r.position.x + 158.0, y + 6.0, 92.0, 12.0)
		draw_rect(bar_r, Color(0.0, 0.0, 0.0, 0.55))
		draw_rect(Rect2(bar_r.position, Vector2(bar_r.size.x * clampf(frac, 0.0, 1.0), bar_r.size.y)), Color(row_col, 0.9))
		draw_rect(bar_r, Color(row_col, 0.85), false, 1.0)
		var status: String
		if not can_fix:
			status = "%3d%% AT CAP" % roundi(frac * 100.0)
		else:
			var after: int = roundi(it.repair_preview_fraction(c) * 100.0)
			status = "DOWN -> %d%%" % after if it.destroyed(c) else "%3d%% -> %d%%" % [roundi(frac * 100.0), after]
		_text(Vector2(bar_r.end.x + 12.0, y + 17.0), status, row_col, 13)
		y += row_h
	# Cancel row (last index)
	var cancel_sel: bool = it.menu_index == it.ids.size()
	var cancel_r := Rect2(origin.x + 8.0, y, pw - 16.0, row_h - 2.0)
	if cancel_sel:
		draw_rect(cancel_r, Color(alert_c, 0.24))
		draw_rect(cancel_r, alert_c, false, 1.5)
	_text(Vector2(cancel_r.position.x + 6.0, y + 17.0), "%s[ESC] CANCEL" % (">" if cancel_sel else " "), alert_c if cancel_sel else Color(pri, 0.78), 14)
	var rep_key: String = Bindings.key(&"repair")
	var cyc_key: String = Bindings.key(&"cycle_target")
	_text(Vector2(origin.x + 12.0, origin.y + ph - 8.0), "[1-7 / %s / UP-DN] PICK  [%s / ENTER] REPAIR" % [cyc_key, rep_key], Color(pri, 0.88), 12)


func _draw_subtitle_mirror(pri: Color) -> void:
	var line: String = comms_text()
	if line == "":
		return
	var tw: float = _font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, 20).x
	var pos := Vector2((size.x - tw) * 0.5, size.y * 0.82)
	draw_rect(Rect2(pos + Vector2(-12.0, -24.0), Vector2(tw + 24.0, 34.0)), Color(0.0, 0.0, 0.0, 0.6))
	_text(pos, line, pri, 20)


func _bar(pos: Vector2, label: String, frac: float, col: Color, suffix: String, width: float = 220.0, height: float = 14.0) -> void:
	_text(pos + Vector2(0.0, height - 2.0), label, col, 13)
	var r := Rect2(pos + Vector2(64.0, 0.0), Vector2(width, height))
	draw_rect(r, Color(0.0, 0.0, 0.0, 0.45))
	draw_rect(Rect2(r.position, Vector2(width * clampf(frac, 0.0, 1.0), height)), Color(col, 0.82))
	draw_rect(r, col, false, 1.2)
	if suffix != "":
		_text(r.position + Vector2(width + 8.0, height - 2.0), suffix, col, 13)


func _text(pos: Vector2, s: String, col: Color, fs: int) -> void:
	var scaled_fs: int = maxi(roundi(float(fs) * clampf(Settings.hud_scale, 0.8, 1.4)), 10)
	var outline_px: int = maxi(roundi(2.5 * Settings.hud_outline), 1)
	draw_string_outline(_font, pos, s, HORIZONTAL_ALIGNMENT_LEFT, -1, scaled_fs, outline_px, Color(0.0, 0.0, 0.0, 0.65))
	draw_string(_font, pos, s, HORIZONTAL_ALIGNMENT_LEFT, -1, scaled_fs, col)
