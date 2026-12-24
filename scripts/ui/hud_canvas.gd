class_name HudCanvas
extends Control
## Diegetic Glass HUD renderer (spec v2.1 1.1–1.9).
## Draws into Cockpit's GlassHudViewport, a canvas over the whole window that
## shaders/glass_hud.gdshader shows on the glass. Never runs as a flat
## screen-space overlay.
##
## A split window never cuts it (user request): each fixed widget sits in a zone
## that lies on one pane (`lay_out`), and world-anchored marks carry on over
## the pillars; a target behind one shows a dashed frame.
##
## Hard rules enforced:
## - ZERO enemy health bars, numbers, fractions or percentages.
## - ZERO floating damage numbers.
## - World-anchored elements project from the eye onto the glass via
##   Cockpit.project_world_to_glass(); targets off the glass draw edge arrows.
## - Widget pooling with a hard cap of MAX_TRACKED_TARGETS (16).

## The canvas without a cockpit; a cockpit sizes it to its window.
const VIEWPORT_SIZE := Vector2i(1920, 1080)
const EDGE: float = 10.0  ## widgets keep this far off a pane's edge
const GAP: float = 6.0
const RING: float = 150.0  ## threat chevrons around the reticle
const CLEAR: float = 172.0  ## no fixed widget nearer to the reticle than this, sideways
const NAV := Vector2(460.0, 82.0)  ## compass and speed
const PROMPT_H: float = 72.0
const SUBTITLE_H: float = 46.0
const BANNER_H: float = 40.0
const MIN_FONT: int = 15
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

## The intact panes' clear glass, dead ahead (the aim) and the fixed widgets'
## zones, in canvas pixels (`lay_out`).
var panes: Array[Rect2] = []
var dead: Vector2 = Vector2(VIEWPORT_SIZE) * 0.5
var nav := Rect2()  ## compass and speed
var alerts: Array[Rect2] = []  ## warnings run down these in turn
var foot := Rect2()  ## prompts, over the mirrored subtitles
var side := Rect2()  ## the repair menu

var _font: Font = null
var _banner_font: Font = null
var _warn_icon: Texture2D = null
var _hit_left: float = 0.0
var _hit_color: Color = Color.WHITE
var _hit_heavy: bool = false
var _target_prev: Vector3 = Vector3.INF
var _target_vel: Vector3 = Vector3.ZERO
var _mon_prev: Vector3 = Vector3.INF
var _mon_vel: Vector3 = Vector3.ZERO
var _blink: float = 0.0
var _reticle := Rect2()  ## where the reticle was last drawn; tags keep off it
var _comms: Array = []  ## queue of [text, seconds left]
var _banner_cooldowns: Dictionary = {}  ## event_id -> seconds left
var _target_pool: Array[Dictionary] = []
var _frame_snap: Dictionary = {}  ## target_id -> 0..1 snap-on animation
var _lag_pos: Dictionary = {}  ## target_id -> delayed world pos under degradation
var _vision: Dictionary = {}
var _rng := RandomNumberGenerator.new()
var _laid_for: Array = []
var _alert_zone: int = 0
var _alert_y: float = 0.0


func _ready() -> void:
	_font = IconLibrary.hud_font("ui.font.hud_mono")
	_banner_font = IconLibrary.hud_font("ui.font.banner_display")
	_warn_icon = IconLibrary.get_icon(&"warning")
	_rng.seed = RunRng.derive(&"fx")
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED  # HudDraw's patterns
	if cockpit == null:
		size = Vector2(VIEWPORT_SIZE)
	for _i: int in MAX_TRACKED_TARGETS:
		_target_pool.append({
			"id": &"", "kind": &"kaiju", "pos": Vector3.ZERO, "label": "",
			"type_tag": "", "size_tag": "", "threat": 0, "threat_tag": "T1",
			"dist": 0.0, "uv": Vector2.ZERO, "on_glass": true, "blocked": false,
			"is_part": false, "is_weak": false, "priority_rank": 0,
		})
	Events.hit_confirmed.connect(_on_hit_confirmed)
	Events.mech_shield_blocked.connect(func(_p: bool) -> void: shield_ripple = 1.0)
	Events.condition_event.connect(push_condition_event)
	Events.phase_changed.connect(func(_old: int, new_p: int) -> void:
		show_phase_card(tr("PHASE %d") % new_p, tr("THREAT LEVEL ESCALATION"))
		push_condition_event(&"PHASE_SHIFT", tr("PHASE %d") % new_p))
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
	return TranslationServer.translate("ADAPTING: %s %d%%") % [TranslationServer.translate(MonsterAdaptation.NAMES[c]), roundi(level * 100.0)] if level >= 0.01 else ""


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
	var txt: String = tr(ev.banner_text) if subject == "" else "%s // %s" % [tr(ev.banner_text), subject.to_upper()]
	push_banner(event_id, txt, tr(ev.secondary_label), ev.color, ev.priority, ev.duration)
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
		slot["on_glass"] = proj["on_glass"]
		slot["blocked"] = proj["occluded_by_strut"]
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
			var sz_tag: String = String(mon.stats.size_class).to_upper() if mon and mon.stats else "APEX"
			var phase_n: int = mon.model.phase if mon and mon.model else 1
			var threat_t: String = "T%d" % clampi(phase_n + 2, 1, 5)
			raw.append({
				"id": &"monster", "kind": &"kaiju",
				"pos": mon_node.global_position + Vector3(0.0, 22.0 * (mon.stats.body_scale if mon and mon.stats else 1.0), 0.0),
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
					"threat": 120, "threat_tag": "", "dist": td, "is_part": true, "is_weak": false,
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
	return {"uv": Vector2(0.5, 0.5), "front": true, "on_glass": true, "visible": true, "occluded_by_strut": false}


## Gives every fixed widget a zone that lies on one pane, so no pillar or
## crossbar cuts it. On a pane that holds the aim point the compass goes over
## the reticle, alerts under the compass and prompts below the reticle, each
## where there is room. What has none there goes beside the reticle (compass and
## repair menu left, alerts and prompts right), which is also how the panes on
## either side of a pillar fill. With panes broken the rest take it all.
func lay_out(p_panes: Array[Rect2], p_dead: Vector2) -> void:
	dead = p_dead
	panes.clear()
	alerts.clear()
	nav = Rect2()
	foot = Rect2()
	side = Rect2()
	var main := Rect2()
	var left: Array[Rect2] = []
	var right: Array[Rect2] = []
	for p: Rect2 in p_panes:
		if p.size.x < 220.0 or p.size.y < 100.0:
			continue
		var q: Rect2 = p.grow(-EDGE)
		panes.append(q)
		if q.position.x < dead.x - CLEAR and q.end.x > dead.x + CLEAR:
			main = q if q.get_area() > main.get_area() else main
		elif q.get_center().x < dead.x:
			left.append(q)
		else:
			right.append(q)
	if panes.is_empty():
		return
	if main.has_area():
		left = [Rect2(main.position, Vector2(dead.x - CLEAR - main.position.x, main.size.y))]
		right = [Rect2(dead.x + CLEAR, main.position.y, main.end.x - dead.x - CLEAR, main.size.y)]
	if left.is_empty():
		left = right.duplicate()
	elif right.is_empty():
		right = left.duplicate()
	var by_height: Callable = func(a: Rect2, b: Rect2) -> bool: return a.position.y < b.position.y
	left.sort_custom(by_height)
	right.sort_custom(by_height)
	var over: float = minf(dead.y - CLEAR, main.end.y) - main.position.y if main.has_area() else 0.0
	var under: float = main.end.y - dead.y - CLEAR if main.has_area() else 0.0
	if over >= NAV.y:
		nav = Rect2(dead.x - NAV.x * 0.5, main.position.y, NAV.x, NAV.y)
		if over - NAV.y - GAP >= BANNER_H:
			var w: float = minf(minf(dead.x - main.position.x, main.end.x - dead.x) * 2.0, 900.0)
			alerts.append(Rect2(dead.x - w * 0.5, nav.end.y + GAP, w, over - NAV.y - GAP))
	else:
		var w: float = minf(NAV.x, left[0].size.x)
		nav = Rect2(left[0].end.x - w, left[0].position.y, w, NAV.y)
	var foot_h: float = PROMPT_H + (SUBTITLE_H if Settings.mirror_subtitles_on_glass else 0.0)
	if under >= foot_h:
		var w: float = minf(minf(dead.x - main.position.x, main.end.x - dead.x) * 2.0, 760.0)
		foot = Rect2(dead.x - w * 0.5, main.end.y - foot_h, w, foot_h)
	else:
		var last: Rect2 = right[-1]
		foot = Rect2(last.position.x, last.end.y - foot_h, last.size.x, foot_h)
		if foot.intersects(nav):  # a pane as low as one row: beside the compass
			foot = Rect2(nav.end.x + GAP, foot.position.y, foot.end.x - nav.end.x - GAP, foot_h)
	alerts.append_array(right)
	alerts.append(left[-1])  # the overflow
	var above: Array[Rect2] = [nav]
	for i: int in alerts.size():
		alerts[i] = _between(alerts[i], above)
		above.append(alerts[i])
	side = _between(left[-1], [nav])
	if side.size.y < 208.0:  # too low for the menu: it covers the compass
		side = left[-1]


## What is left of `z` below each of `above` and over the prompts.
func _between(z: Rect2, above: Array[Rect2]) -> Rect2:
	if z.intersects(foot):
		z.size.y = maxf(foot.position.y - GAP - z.position.y, 0.0)
	for a: Rect2 in above:
		if z.intersects(a):
			var y: float = minf(a.end.y + GAP, z.end.y)
			z = Rect2(z.position.x, y, z.size.x, z.end.y - y)
	return z


func _refresh_zones() -> void:
	if cockpit == null or not is_instance_valid(cockpit):
		return
	var now: Array = [size, Settings.fov, Settings.mirror_subtitles_on_glass, cockpit.shattered_fraction()]
	if now != _laid_for:
		_laid_for = now
		lay_out(cockpit.hud_panes(), cockpit.hud_px(Vector2.ZERO))


## `p`, or the nearest point just inside a pane when it is off them all.
func _on_pane(p: Vector2) -> Vector2:
	var best: Vector2 = p
	var best_d: float = INF
	for r: Rect2 in panes:
		var q: Vector2 = p.clamp(r.position + Vector2(8.0, 8.0), r.end - Vector2(8.0, 8.0))
		if q.distance_squared_to(p) < best_d:
			best_d = q.distance_squared_to(p)
			best = q
	return best


## The next free place in the alert zones for a widget of size `s` (narrowed
## to fit), against the zone's side nearest the reticle; empty when all are full.
func _alert_slot(s: Vector2) -> Rect2:
	while _alert_zone < alerts.size():
		var z: Rect2 = alerts[_alert_zone]
		if _alert_y + s.y <= z.size.y:
			var w: float = minf(s.x, z.size.x)
			var r := Rect2(z.position.x + (z.size.x - w) * _lean(z), z.position.y + _alert_y, w, s.y)
			_alert_y += s.y + GAP
			return r
		_alert_zone += 1
		_alert_y = 0.0
	return Rect2()


## How far along `z` its widgets sit (0 left, 1 right): toward the reticle.
func _lean(z: Rect2) -> float:
	return 0.0 if z.position.x > dead.x else (1.0 if z.end.x < dead.x else 0.5)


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

	_refresh_zones()
	if panes.is_empty() and cockpit != null:
		return  # every pane is broken
	if GameState.flow == GameState.Flow.INTRO:
		_text(foot.end - Vector2(4.0, 6.0), tr("[%s] SKIP") % Bindings.key(&"skip_intro"), Color(pri, 0.75), 18, 1.0)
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
	var it: MechIntegrity = mech.integrity
	var menu: bool = not mech.destroyed and (it.menu_open or it.repairing != &"")
	var jammed: bool = density >= Settings.HudDensity.STANDARD and bool(deg.get("hide_frames", false))
	if density >= Settings.HudDensity.STANDARD:
		if not (menu and side.intersects(nav)):
			_draw_compass(pri, crit_c)
			_draw_speed(pri, alert_c)
		if not jammed:
			_draw_targets(pri, alert_c, crit_c, tier, deg)
	_draw_threats(alert_c, crit_c, tier)
	_draw_objective_markers(friendly_c)
	if shield_ripple > 0.01:
		_draw_shield_hex(friendly_c, shield_ripple)
	_draw_alerts(pri, alert_c, crit_c, jammed)
	_draw_prompts(pri, alert_c, crit_c)
	if menu:
		_draw_repair_menu(pri, sec, alert_c, crit_c)
	if Settings.mirror_subtitles_on_glass:
		_draw_subtitle_mirror(pri)


func _draw_boot(pri: Color) -> void:
	var on := Rect2()
	for p: Rect2 in panes:
		on = p if p.get_area() > on.get_area() else on
	var shown: int = mini(int(boot * float(BOOT_LINES.size() + 1)), BOOT_LINES.size())
	var step: float = minf(32.0, on.size.y / float(BOOT_LINES.size() + 1))
	var pos := Vector2(on.get_center().x - minf(240.0, on.size.x * 0.5), on.get_center().y - step * float(BOOT_LINES.size() - 1) * 0.5)
	for i: int in shown:
		_text(pos + Vector2(0.0, float(i) * step), tr(BOOT_LINES[i]), pri, 22)
	if shown < BOOT_LINES.size() and _blink < 0.5:
		_text(pos + Vector2(0.0, float(shown) * step), "_", pri, 22)


func _draw_reticle(pri: Color, sec: Color, crit_c: Color) -> void:
	var w: MechWeapons = mech.weapons
	var proj: Dictionary = _project(w.aim_point)
	var reticle: Vector2 = (proj["uv"] as Vector2) * size
	var on_glass: bool = bool(proj["on_glass"])
	if not on_glass:
		reticle = _on_pane(reticle)
	var r: float = clampf(16.0 + w.spread_deg() * 8.0, 14.0, 96.0)
	if _hit_left > 0.0:
		r += 6.0 * (_hit_left / HIT_TIME)  # reticle reaction pulse on confirmed hit (no damage numbers)
	var col: Color = crit_c if mech.weapons_locked() else (_hit_color if _hit_left > 0.0 else pri)
	HudDraw.glyph(self, &"reticle", reticle, r * 2.6, col)
	_reticle = Rect2(reticle - Vector2(r, r), Vector2(r, r) * 2.0)
	if not on_glass:
		_text(reticle + Vector2(0.0, r + 24.0), tr("OBSTRUCTED"), crit_c, 16, 0.5)
	if w.charge() > 0.0:
		HudDraw.gauge(self, reticle, r + 18.0, w.charge(), sec)
	if mech.scan and mech.scan.progress > 0.01 and mech.scan.progress < 1.0:
		HudDraw.gauge(self, reticle, r + 26.0, mech.scan.progress, sec, 32)
		_text(reticle + Vector2(r + 32.0, 4.0), tr("SCAN %d%%") % roundi(mech.scan.progress * 100.0), sec, 12)
	if _hit_left > 0.0:
		HudDraw.glyph(self, &"hit", reticle, 52.0 if _hit_heavy else 36.0, Color(_hit_color, _hit_left / HIT_TIME))


## Target tracking brackets + part frames + scan-line snap-on + lead indicator + edge indicators.
## NEVER draws any health bar or HP percentage (spec v2.1 1.5, 1.6).
func _draw_targets(pri: Color, alert_c: Color, crit_c: Color, tier: SensorTierDef, deg: Dictionary) -> void:
	var lock: LockOn = mech.weapons.lock
	var weak_track: bool = bool(deg.get("dashed", false))
	var estimated: bool = bool(deg.get("estimated", false))
	var jitter: float = float(deg.get("jitter", 0.0))
	var lock_broken: bool = bool(deg.get("lock_broken", false))
	var full_mode: bool = Settings.hud_density >= Settings.HudDensity.FULL_ANALYSIS
	var mon: Monster = GameState.monster as Monster
	var telegraph_atk: AttackStats = mon.ai.telegraph_attack() if mon and is_instance_valid(mon) and mon.ai else null
	for slot: Dictionary in tracked_targets:
		var p: Vector2 = (slot["uv"] as Vector2) * size
		if jitter > 0.2:
			p += Vector2(_rng.randf_range(-jitter, jitter), _rng.randf_range(-jitter, jitter))
		var is_part: bool = bool(slot["is_part"])
		var is_weak: bool = bool(slot["is_weak"])
		var is_primary: bool = slot["id"] == mech.target_id and mech.target_id != &""
		var locked: bool = is_primary and lock.is_locked() and not lock_broken
		var col: Color = crit_c if locked else (alert_c if (is_primary or is_weak) else pri)
		if not bool(slot["on_glass"]):
			if not is_part or is_primary:
				_edge_arrow(p, tr("%dm") % int(slot["dist"]), col)
			continue
		var dashed: bool = weak_track or bool(slot["blocked"])
		var dist: float = maxf(float(slot["dist"]), 1.0)
		var half: float = clampf((1500.0 if is_part else 2400.0) / dist, 16.0 if is_part else 24.0, 56.0 if is_part else 82.0)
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
		var draw_col := Color(col, alpha * (0.72 if weak_track and _blink > 0.7 else 1.0))
		var frame: StringName = &"frame_dashed" if dashed else (&"frame_lock" if locked else (&"frame_part" if is_part else &"frame"))
		HudDraw.glyph(self, frame, p, snap_half * (3.2 if dashed else 2.3), draw_col)  # its picture is smaller
		# Scan-line snap-on sweep during acquisition animation.
		if snap < 0.99:
			var sy_scan: float = lerpf(p.y - snap_half, p.y + snap_half, snap)
			HudDraw.seg(self, Vector2(p.x - snap_half, sy_scan), Vector2(p.x + snap_half, sy_scan), 2.0, Color(draw_col, 0.7))
		if is_primary and lock.progress > 0.0 and not lock_broken:
			HudDraw.gauge(self, p, snap_half * 0.74, lock.progress, draw_col, 32)
		var top_tag: String = " ".join([tr(str(slot["type_tag"])), str(slot["size_tag"]), str(slot["threat_tag"])].filter(func(w: String) -> bool: return w != ""))
		if estimated:
			top_tag = tr("EST") + " // " + top_tag
		if tier.multi_priority and full_mode and not is_part and int(slot["priority_rank"]) <= 3:
			top_tag = "P%d %s" % [int(slot["priority_rank"]), top_tag]
		_tag(p + Vector2(-snap_half, -snap_half - 6.0), "%s  %dm" % [top_tag, int(dist)], draw_col, 15 if is_part else 17)
		var lbl: String = str(slot["label"])
		if locked:
			lbl += "  " + tr("LOCK x%d") % mech.weapons.salvo
		_tag(p + Vector2(-snap_half, snap_half + 18.0), lbl, draw_col, 15 if is_part else 17)
		# Pattern readout during monster telegraph (spec v2.1 1.8: Advanced/Elite + Full density).
		if slot["id"] == &"monster" and telegraph_atk and tier.pattern_readout and full_mode:
			_text(p + Vector2(snap_half + 10.0, -4.0), "%s: %s" % [tr("PATTERN"), telegraph_atk.label()], crit_c, 17)
	# Reticle lead indicator (Basic+).
	var t: Node3D = mech.target_node
	var speed: float = mech.weapons.lead_speed()
	if t and is_instance_valid(t) and _target_vel.length() > 0.5 and speed > 0.0 and not lock_broken:
		var lead_proj: Dictionary = _project(MechWeapons.intercept(mech.aim_origin(), mech.velocity, t.global_position, _target_vel, speed))
		if bool(lead_proj["on_glass"]):
			HudDraw.glyph(self, &"lead", (lead_proj["uv"] as Vector2) * size, 26.0, pri)


## An arrow on the edge of the nearest pane toward `p`, a point off the glass.
func _edge_arrow(p: Vector2, label: String, col: Color) -> void:
	var at: Vector2 = _on_pane(p)
	var dir: Vector2 = (p - at).normalized() if p.distance_squared_to(at) > 1.0 else (at - dead).normalized()
	HudDraw.glyph(self, &"caret", at, 34.0, col, dir.angle() + PI * 0.5)
	_text(at - dir * 30.0 + Vector2(0.0, 6.0), label, col, 16, 0.5 + 0.5 * dir.x)


## Projects hex-patterned ground danger zones driven by MonsterAI telegraph timer
## and active acid pools (spec v2.1 1.6; Advanced+): outline, hex fill, and the
## hatched part that fills as the telegraph runs.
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
		var outline: PackedVector2Array = _screen_polygon(z.outline_points(20))
		if outline.is_empty():
			_draw_world_polyline(z.outline_points(20), Color(col, 0.78), 2.2)
			continue
		HudDraw.fill(self, &"hex", outline, Color(col, 0.35))
		HudDraw.path(self, outline, 2.2, Color(col, 0.78), true)
		if not z.is_hazard_pool:
			var filled: PackedVector2Array = _screen_polygon(z.fill_points(z.progress, 20))
			if not filled.is_empty():
				HudDraw.fill(self, &"hatch", filled, Color(col, 0.55), 32.0)


## A world polygon on the glass (the canvas clips it), or empty when any
## corner is behind the pilot.
func _screen_polygon(pts: PackedVector3Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for w: Vector3 in pts:
		var pr: Dictionary = _project(w)
		if not bool(pr["front"]):
			return PackedVector2Array()
		out.append((pr["uv"] as Vector2) * size)
	return out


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
	for pr: Dictionary in pm.hostile_projectiles(mech, 6):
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
		var proj: Dictionary = _project(b.global_position + Vector3(0.0, b.height() * 0.65, 0.0))
		if not bool(proj["on_glass"]):
			continue
		var frac: float = b.intact_fraction()
		var col: Color = sec if frac > 0.7 else (alert_c if frac > 0.35 else crit_c)
		var p: Vector2 = (proj["uv"] as Vector2) * size
		var sz_px: float = clampf(1100.0 / maxf(d, 20.0), 10.0, 32.0)
		HudDraw.glyph(self, &"box", p, sz_px * 2.6, Color(col, 0.6))
		var tag: String = tr("COLLAPSE") if frac <= 0.35 else tr("INTACT %d%%") % roundi(frac * 100.0)
		_text(p + Vector2(-sz_px, -sz_px - 4.0), tag, Color(col, 0.8), 10)
		drawn += 1


## Wireframe vision through smoke, fog, and rubble (Elite, Full Analysis).
func _draw_wireframe_vision(friendly_c: Color, sec: Color) -> void:
	var mon: Monster = GameState.monster as Monster
	if mon == null or not is_instance_valid(mon) or mon.dead:
		return
	var half := Vector3(14.0, 22.0, 14.0) * mon.stats.body_scale
	var c: Vector3 = mon.global_position + Vector3(0.0, half.y, 0.0)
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
		_draw_world_polyline(PackedVector3Array([corners[e.x], corners[e.y]]), col, 1.6)


func _draw_world_polyline(pts: PackedVector3Array, col: Color, width: float, dashed: bool = false) -> void:
	for i: int in pts.size() - 1:
		var p0: Dictionary = _project(pts[i])
		var p1: Dictionary = _project(pts[i + 1])
		if not bool(p0["front"]) or not bool(p1["front"]):
			continue
		var a: Vector2 = (p0["uv"] as Vector2) * size
		var b: Vector2 = (p1["uv"] as Vector2) * size
		if dashed:
			HudDraw.dashed(self, a, b, width, col)
		else:
			HudDraw.seg(self, a, b, width, col)


func _draw_compass(pri: Color, crit_c: Color) -> void:
	var w: float = nav.size.x - 20.0
	var cx: float = nav.get_center().x
	var y: float = nav.position.y + 18.0
	var heading: float = fposmod(-rad_to_deg(mech.torso_world_yaw()), 360.0)
	var px: float = w / COMPASS_SPAN
	HudDraw.seg(self, Vector2(cx - w * 0.5, y), Vector2(cx + w * 0.5, y), 2.0, Color(pri, 0.45))
	var start: int = int(floor((heading - COMPASS_SPAN * 0.5) / 15.0)) * 15
	for deg: int in range(start, int(heading + COMPASS_SPAN * 0.5) + 15, 15):
		var x: float = cx + (float(deg) - heading) * px
		if absf(x - cx) > w * 0.5:
			continue
		var d: int = posmod(deg, 360)
		var major: bool = d % 45 == 0
		HudDraw.seg(self, Vector2(x, y), Vector2(x, y + (11.0 if major else 5.0)), 2.0, pri)
		if major:
			var lbl: String = tr({0: "N", 45: "NE", 90: "E", 135: "SE", 180: "S", 225: "SW", 270: "W", 315: "NW"}[d])
			_text(Vector2(x, y + 28.0), lbl, pri, 17, 0.5)
	HudDraw.seg(self, Vector2(cx, y - 6.0), Vector2(cx, y + 12.0), 2.5, pri)
	var mon: Node3D = GameState.monster
	if mon and is_instance_valid(mon):
		var rel: Vector3 = mon.global_position - mech.global_position
		var off: float = wrapf(rad_to_deg(atan2(rel.x, -rel.z)) - heading, -180.0, 180.0)
		var mx: float = cx + clampf(off, -COMPASS_SPAN * 0.5, COMPASS_SPAN * 0.5) * px
		HudDraw.glyph(self, &"caret", Vector2(mx, y - 8.0), 14.0, crit_c, PI)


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
	var at := Vector2(nav.get_center().x, nav.end.y - 6.0)
	var line: String = tr("%d KM/H") % speed_kmh()
	_text(at, line, pri, 22, 0.5)
	if mode != "":
		_text(at + Vector2(_width(line, 22) * 0.5 + 12.0, 0.0), tr(mode), alert_c, 16)


func _draw_threats(alert_c: Color, crit_c: Color, tier: SensorTierDef = null) -> void:
	var fwd: Vector3 = mech.aim_direction()
	fwd.y = 0.0
	for t: Array in threats:
		var dir: Vector2 = _ring_dir(fwd, t[0] as Vector3)
		if dir == Vector2.ZERO:
			continue
		var a: float = clampf(float(t[2]) / 0.4, 0.0, 1.0)
		var col := Color(crit_c, a if _blink < 0.8 else a * 0.4)
		HudDraw.glyph(self, &"chevron", _on_ring(dir, RING), 28.0, col, dir.angle() + PI * 0.5)
		var lbl: String = tr(String(t[1] as StringName).to_upper().replace("_", " "))
		_text(_on_ring(dir, RING - 24.0) + Vector2(0.0, 6.0), lbl, col, 16, 0.5 + 0.5 * dir.x)
	if lock_warning_active and tier and tier.lock_warnings and lock_warning_pos != Vector3.ZERO:
		var dir: Vector2 = _ring_dir(fwd, lock_warning_pos)
		if dir != Vector2.ZERO:
			HudDraw.glyph(self, &"arrow", _on_ring(dir, RING), 28.0, crit_c if _blink < 0.5 else alert_c, dir.angle())


## Which way round the reticle `at` lies (up is straight ahead).
func _ring_dir(fwd: Vector3, at: Vector3) -> Vector2:
	var rel := Vector3(at.x - mech.global_position.x, 0.0, at.z - mech.global_position.z)
	if rel.length_squared() < 1.0 or fwd.length_squared() < 0.0001:
		return Vector2.ZERO
	var ang: float = -fwd.signed_angle_to(rel, Vector3.UP)
	return Vector2(sin(ang), -cos(ang))


func _on_ring(dir: Vector2, r: float) -> Vector2:
	return (dead + dir * r).clamp(Vector2(18.0, 18.0), size - Vector2(18.0, 18.0))


func _draw_objective_markers(friendly_c: Color) -> void:
	if GameState.mission and GameState.mission.beacon and is_instance_valid(GameState.mission.beacon):
		var proj: Dictionary = _project(GameState.mission.beacon.global_position + Vector3(0.0, 16.0, 0.0))
		var p: Vector2 = (proj["uv"] as Vector2) * size
		if not bool(proj["on_glass"]):
			_edge_arrow(p, tr("OBJ"), friendly_c)
			return
		HudDraw.glyph(self, &"objective", p, 34.0, friendly_c)
		_text(p + Vector2(0.0, -22.0), tr("OBJ"), friendly_c, 16, 0.5)


## Hexes on the glass (not on the pillars) and rings around the reticle.
func _draw_shield_hex(friendly_c: Color, strength: float) -> void:
	var span: float = 340.0 + (1.0 - strength) * 140.0
	for p: Rect2 in panes:
		var on: Rect2 = p.grow(EDGE).intersection(Rect2(dead - Vector2(span, span), Vector2(span, span) * 2.0))
		if on.has_area():
			HudDraw.pattern(self, &"hex", on, Color(friendly_c, strength * 0.35), 72.0)
	for ring: int in 2:
		var rad: float = 120.0 + float(ring) * 85.0 + (1.0 - strength) * 90.0
		HudDraw.glyph(self, &"ring", dead, rad * 2.25, Color(friendly_c, strength * 0.45))


## A banner: a panel with hatched ends (spec v2.1 1.7).
func _banner_frame(rect: Rect2, col: Color, a: float) -> void:
	HudDraw.panel(self, rect, Color(0.04, 0.04, 0.05, 0.72 * a), &"panel_notches")
	var cap: float = minf(rect.size.y * 2.0, rect.size.x * 0.1)
	HudDraw.pattern(self, &"hatch", Rect2(rect.position + Vector2(4.0, 4.0), Vector2(cap, rect.size.y - 8.0)), Color(col, 0.8 * a), 24.0)
	HudDraw.pattern(self, &"hatch", Rect2(rect.end - Vector2(cap + 4.0, rect.size.y - 4.0), Vector2(cap, rect.size.y - 8.0)), Color(col, 0.8 * a), 24.0)


## Every warning, one under another through the alert zones, the most urgent
## first. A blinking one keeps its place while it is dark.
func _draw_alerts(pri: Color, alert_c: Color, crit_c: Color, jammed: bool) -> void:
	_alert_zone = 0
	_alert_y = 0.0
	if mech.destroyed:
		_alert(tr("MECH DESTROYED"), crit_c, 40)
		return
	if not active_phase_card.is_empty():
		_draw_phase_card(crit_c)
	if lock_warning_active:
		_alert(tr("LOCK WARNING"), crit_c if _blink < 0.5 else alert_c, 24)
	if mech.emergency_power and mech.emergency_power.is_active():
		var down: bool = mech.emergency_power.is_shutdown()
		var txt: String = "%s  %s" % [tr("SYSTEM SHUTDOWN" if down else "INTERNAL BATTERY"), mech.emergency_power.formatted_countdown()]
		var col: Color = crit_c if (down or _blink < 0.6) else alert_c
		var box: Rect2 = _alert_slot(Vector2(_width(txt, 24) + 36.0, 42.0))
		if box.has_area():
			HudDraw.panel(self, box, Color(0.04, 0.04, 0.05, 0.7), &"panel_notches")
			_outline(box, 2.0, col)
			_text(Vector2(box.get_center().x, box.position.y + 29.0), txt, col, 24, 0.5)
	for b: Dictionary in active_banners:
		var a: float = clampf(float(b["left"]) / 0.4, 0.0, 1.0)
		var rect: Rect2 = _alert_slot(Vector2(900.0, BANNER_H))
		if not rect.has_area():
			break
		var col := Color(b["color"] as Color, a)
		_banner_frame(rect, col, a)
		var ends: float = minf(rect.size.y * 2.0, rect.size.x * 0.1) + 14.0
		if _warn_icon != null:
			draw_texture_rect(_warn_icon, Rect2(rect.position + Vector2(ends, 7.0), Vector2(26.0, 26.0)), false, col)
		_headline(Vector2(rect.get_center().x, rect.position.y + 29.0), str(b["text"]), col, 24, rect.size.x - (ends + 32.0) * 2.0)
	if mech.heat.is_overheated():
		_alert(tr("OVERHEAT // SYSTEMS OFFLINE %.1f") % mech.heat.overheat_left, crit_c, 24)
	var it: MechIntegrity = mech.integrity
	if it.reactor_exposed():
		_alert(tr("REACTOR EXPOSED"), crit_c, 20, _blink < 0.7)
	elif it.damaged(&"reactor"):
		_alert(tr("REACTOR DAMAGED // POWER LOSS"), crit_c, 20, _blink < 0.7)
	elif it.damaged(&"cockpit"):
		_alert(tr("COCKPIT BREACH"), crit_c, 20, _blink < 0.7)
	elif it.structure < mech.stats.structure_max * 0.25:
		_alert(tr("STRUCTURE CRITICAL"), crit_c, 20, _blink < 0.7)
	if mech.venting:
		_alert(tr("VENTING"), alert_c, 20)
	elif mech.heat.is_warning():
		_alert(tr("HEAT WARNING"), pri, 20, _blink < 0.6)
	if jammed:
		_alert(tr("SENSORS JAMMED // NO TRACK"), crit_c, 18, _blink < 0.6)
	if mech.sync and mech.sync.hud_glow():
		for p: Rect2 in panes:
			_outline(p, 5.0, Color(alert_c, 0.28))
		_alert("%s  %d%%" % [tr("SYNC OVERDRIVE"), roundi(mech.sync.ratio)], alert_c, 18)
	elif mech.sync and mech.sync.aim_latency_sec() > 0.001:
		_alert("%s  %d%%" % [tr("SYNC DESYNC"), roundi(mech.sync.ratio)], crit_c, 18, _blink < 0.65)


func _alert(s: String, col: Color, fs: int, lit: bool = true) -> void:
	var r: Rect2 = _alert_slot(Vector2(_width(s, fs) + 8.0, float(fs) * 1.25))
	if lit and r.has_area():
		_headline(Vector2(r.get_center().x, r.position.y + float(fs)), s, col, fs, r.size.x)


func _outline(r: Rect2, width: float, col: Color) -> void:
	HudDraw.path(self, PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]), width, col, true)


func _draw_phase_card(crit_c: Color) -> void:
	var a: float = clampf(float(active_phase_card["left"]) / 0.5, 0.0, 1.0)
	var rect: Rect2 = _alert_slot(Vector2(900.0, 96.0))
	if not rect.has_area():
		return
	_banner_frame(rect, crit_c, a)
	var sub: String = str(active_phase_card["subtitle"])
	var inner: float = rect.size.x * 0.8 - 24.0
	_headline(Vector2(rect.get_center().x, rect.position.y + (50.0 if sub != "" else 62.0)), str(active_phase_card["title"]), Color(crit_c, a), 42, inner)
	if sub != "":
		_headline(Vector2(rect.get_center().x, rect.position.y + 78.0), sub, Color(1.0, 0.85, 0.4, a), 18, inner, _font)


## What the pilot can press now: tearing, the finisher, breaking free, offers.
func _draw_prompts(pri: Color, alert_c: Color, crit_c: Color) -> void:
	if mech.destroyed:
		return
	var g: MechGrapple = mech.grapple
	var line: String = ""
	var col: Color = alert_c
	var bar: Array = []  # label, fraction, suffix
	if mech.held_by:
		line = tr("GRABBED // MASH BOOST TO BREAK FREE")
		col = crit_c
		bar = [tr("BREAK"), mech.struggle, ""]
	elif g.state == MechGrapple.State.GRAPPLE:
		line = tr("ALTERNATE [%s] [%s]  TEAR %s") % [Bindings.key(&"melee"), Bindings.key(&"alt_fire_left"), _part_label(g.part)]
		bar = [tr("TEAR"), g.progress, "%.1fs" % g.time_left()]
	elif g.state == MechGrapple.State.FINISHER:
		col = crit_c
		line = tr("LOCKING CORE") if g.lock_progress() < 1.0 else (tr("BUNKER CHARGING") if g.charge() < 1.0 else tr("IMPACT"))
		bar = [tr("CHARGE"), g.charge(), ""]
	elif not mech.prompt.is_empty():
		line = "[%s] %s" % [Bindings.key(mech.prompt["action"] as StringName), tr(str(mech.prompt["text"]))]
		col = alert_c if _blink < 0.5 else pri
	if line == "":
		return
	var lean: float = _lean(foot)
	var fs: int = _fit(_font, line, 24, foot.size.x)
	_text(Vector2(foot.position.x + foot.size.x * lean, foot.position.y + 28.0), line, col, fs, lean)
	if not bar.is_empty():
		var w: float = minf(foot.size.x, 380.0)
		_bar(Vector2(foot.position.x + (foot.size.x - w) * lean, foot.position.y + 44.0), str(bar[0]), float(bar[1]), crit_c, str(bar[2]), w - 140.0, 18.0)


func _draw_repair_menu(pri: Color, sec: Color, alert_c: Color, crit_c: Color) -> void:
	var it: MechIntegrity = mech.integrity
	var pw: float = minf(440.0, side.size.x)
	var left_x: float = side.end.x - pw
	if it.repairing != &"":
		var dur: float = maxf(mech.stats.repair_duration, 0.1)
		var prog: float = clampf(1.0 - it.repair_left / dur, 0.0, 1.0)
		var bp := Vector2(left_x, clampf(dead.y, side.position.y, side.end.y - 70.0))
		HudDraw.panel(self, Rect2(bp, Vector2(pw, 70.0)), Color(alert_c.darkened(0.8), 0.85), &"panel_notch")
		_text(bp + Vector2(16.0, 27.0), tr("REPAIRING %s  %.1fs") % [tr(MechIntegrity.part_label(it.repairing)), it.repair_left], alert_c, 18)
		_bar(bp + Vector2(16.0, 40.0), tr("PATCH"), prog, sec, tr("WEAPONS OFF"), pw - 210.0, 16.0)
		return
	var rows: int = it.ids.size() + 1
	var row_h: float = clampf((side.size.y - 64.0) / float(rows), 18.0, 26.0)
	var ph: float = 64.0 + float(rows) * row_h
	var origin := Vector2(left_x, clampf(dead.y - ph * 0.5, side.position.y, side.end.y - ph))
	HudDraw.panel(self, Rect2(origin, Vector2(pw, ph)), Color(pri.darkened(0.85), 0.88), &"panel_notch")
	_text(origin + Vector2(16.0, 24.0), tr("FIELD REPAIR // SELECT PART  [CHARGES: %d]") % it.charges, pri, 16)
	HudDraw.seg(self, origin + Vector2(12.0, 32.0), origin + Vector2(pw - 12.0, 32.0), 2.0, Color(pri, 0.5))
	var y: float = origin.y + 36.0
	for i: int in it.ids.size():
		var c: StringName = it.ids[i]
		var sel: bool = it.menu_index == i
		var frac: float = it.fraction(c)
		var can_fix: bool = it.can_repair(c)
		var row_r := Rect2(origin.x + 8.0, y, pw - 16.0, row_h - 2.0)
		if sel:
			HudDraw.panel(self, row_r, Color(pri, 0.3), &"panel_tab")
		var row_col: Color = pri if sel else (crit_c if it.destroyed(c) else (alert_c if it.damaged(c) else sec))
		if not can_fix and not sel:
			row_col = Color(row_col, 0.62)
		_text(Vector2(row_r.position.x + 6.0, y + row_h - 8.0), "%s[%d] %-9s" % [">" if sel else " ", i + 1, tr(MechIntegrity.part_label(c))], row_col, 16)
		var bar_r := Rect2(row_r.position.x + 150.0, y + row_h * 0.5 - 6.0, pw - 324.0, 12.0)
		HudDraw.bar(self, bar_r, frac, Color(row_col, 0.9))
		var status: String
		if not can_fix:
			status = tr("%3d%% AT CAP") % roundi(frac * 100.0)
		else:
			var after: int = roundi(it.repair_preview_fraction(c) * 100.0)
			status = tr("DOWN -> %d%%") % after if it.destroyed(c) else "%3d%% -> %d%%" % [roundi(frac * 100.0), after]
		_text(Vector2(bar_r.end.x + 12.0, y + row_h - 8.0), status, row_col, 15)
		y += row_h
	# Cancel row (last index)
	var cancel_sel: bool = it.menu_index == it.ids.size()
	var cancel_r := Rect2(origin.x + 8.0, y, pw - 16.0, row_h - 2.0)
	if cancel_sel:
		HudDraw.panel(self, cancel_r, Color(alert_c, 0.28), &"panel_tab")
	_text(Vector2(cancel_r.position.x + 6.0, y + row_h - 8.0), "%s[ESC] %s" % [">" if cancel_sel else " ", tr("CANCEL")], alert_c if cancel_sel else Color(pri, 0.78), 16)
	_text(Vector2(origin.x + 16.0, origin.y + ph - 10.0), tr("[1-7 / %s / UP-DN] PICK  [%s / ENTER] REPAIR") % [Bindings.key(&"cycle_target"), Bindings.key(&"repair")], Color(pri, 0.88), 15)


func _draw_subtitle_mirror(pri: Color) -> void:
	var line: String = comms_text()
	if line == "":
		return
	var fs: int = _fit(_font, line, 20, foot.size.x - 32.0)
	var w: float = minf(_width(line, fs) + 32.0, foot.size.x)
	var box := Rect2(foot.position.x + (foot.size.x - w) * _lean(foot), foot.end.y - 40.0, w, 40.0)
	HudDraw.panel(self, box, Color(0.03, 0.03, 0.04, 0.7))
	_text(Vector2(box.get_center().x, box.position.y + 27.0), line, pri, fs, 0.5)


func _bar(pos: Vector2, label: String, frac: float, col: Color, suffix: String, width: float = 220.0, height: float = 14.0) -> void:
	_text(pos + Vector2(0.0, height - 2.0), label, col, 16)
	HudDraw.bar(self, Rect2(pos + Vector2(70.0, 0.0), Vector2(width, height)), frac, Color(col, 0.85))
	if suffix != "":
		_text(pos + Vector2(70.0 + width + 8.0, height - 2.0), suffix, col, 16)


func _width(s: String, fs: int) -> float:
	return _font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x


## The largest font up to `fs` that keeps `s` within `room` px.
static func _fit(font: Font, s: String, fs: int, room: float) -> int:
	var w: float = font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	return fs if w <= room else maxi(int(float(fs) * room / w), MIN_FONT)


## Big alert text centred on `at`, shrunk to `room` px (the banner face, or `font`).
func _headline(at: Vector2, s: String, col: Color, fs: int, room: float, font: Font = null) -> void:
	var f: Font = font if font != null else (_banner_font if _banner_font != null else _font)
	_put(f, at, s, col, _fit(f, s, fs, room), 0.5)


## A label at `pos` (its left end, or its centre or right end with `align` 0.5
## or 1), kept on the canvas.
func _text(pos: Vector2, s: String, col: Color, fs: int, align: float = 0.0) -> void:
	_put(_font, pos, s, col, maxi(fs, MIN_FONT), align)


## A frame's tag: right of the reticle where it would print across it.
func _tag(pos: Vector2, s: String, col: Color, fs: int) -> void:
	var box := Rect2(pos.x, pos.y - float(fs), _width(s, fs), float(fs) * 1.25)
	_text(Vector2(_reticle.end.x + 8.0, pos.y) if box.intersects(_reticle) else pos, s, col, fs)


func _put(font: Font, pos: Vector2, s: String, col: Color, fs: int, align: float) -> void:
	var w: float = font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var at := Vector2(clampf(pos.x - w * align, 4.0, maxf(size.x - w - 4.0, 4.0)), clampf(pos.y, float(fs), size.y - 5.0))
	draw_string_outline(font, at, s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, maxi(roundi(2.5 * Settings.hud_outline), 1), Color(0.0, 0.0, 0.0, 0.65 * col.a))
	draw_string(font, at, s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)
