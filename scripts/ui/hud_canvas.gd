class_name HudCanvas
extends Control
## Diegetic Glass HUD renderer (spec v2.1 1.1–1.9).
## Draws into Cockpit's GlassHudViewport, a canvas over the whole window that
## shaders/glass_hud.gdshader shows on the glass. Never runs as a flat
## screen-space overlay.
##
## It keeps to the glass (user requests): each fixed widget sits in a zone that
## lies on one pane (`lay_out`), and a mark on the world shows where all of it
## fits on glass, never on the metal between (the shader cuts lines there too).
## With the pane before the aim broken, marks on those beside it point at it.
##
## Its look (user requests): one amber, so form tells things apart and never
## hue: black slabs in heavy frames, solid blocks with black words, blinking,
## hazard stripes and triangle alarms. All of it is set in B612, the typeface
## drawn for airliner cockpits.
##
## Hard rules enforced:
## - ZERO enemy health bars, numbers, fractions or percentages.
## - ZERO floating damage numbers.
## - World-anchored elements project from the eye onto the glass via
##   Cockpit.project_world_to_glass(); targets off the glass draw edge arrows.
## - Widget pooling with a hard cap of MAX_TRACKED_TARGETS (16).

## The canvas without a cockpit; a cockpit sizes it to its window.
const VIEWPORT_SIZE := Vector2i(1920, 1080)
const INK := Color(0.015, 0.015, 0.02)  ## the slabs, and the words on a solid block
const EDGE: float = 10.0  ## widgets keep this far off a pane's edge
const GAP: float = 6.0
const RING: float = 150.0  ## threat chevrons around the reticle
const CLEAR: float = 172.0  ## no fixed widget nearer to the reticle than this, up and down
const LANE: float = 232.0  ## the same sideways: the target's tag, or the aim's marks beside a pillar, stand there
const NAV := Vector2(460.0, 82.0)  ## compass and speed
const PROMPT_H: float = 72.0
const SUBTITLE_H: float = 46.0
const BANNER_H: float = 50.0
const STUN_W: float = 170.0  ## the "controls locked" triangle's side
const NARROW: float = 0.82  ## how far its words are squeezed, to stand taller
const MIN_FONT: int = 14
const CAP: float = 0.76  ## the capitals' height, in font sizes
const LINE: float = 1.32  ## and that of a solid block round them
const MESH: float = 7.0  ## triangles side by side in one repeat of the pattern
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
## How much is shown (spec v2.6 4), and whether the pilot asks for all of it.
var attention := AttentionManager.new()
var peek: bool = false
## Live tracked target slots (pooled, capped at MAX_TRACKED_TARGETS).
var tracked_targets: Array[Dictionary] = []
## Active banners (priority-ordered, capped at MAX_VISIBLE_BANNERS).
var active_banners: Array[Dictionary] = []
var active_phase_card: Dictionary = {}  ## {title, subtitle, phase, left, dur}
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
var window := Rect2()  ## all of `panes`, and the metal between them
var glass: Array[Rect2] = []  ## the intact panes' whole openings: marks on the world keep to them
var split: bool = false  ## no pane lies round the reticle: it is broken
var dead: Vector2 = Vector2(VIEWPORT_SIZE) * 0.5
var nav := Rect2()  ## compass and speed
var alerts: Array[Rect2] = []  ## warnings run down these in turn
var foot := Rect2()  ## prompts, over the mirrored subtitles
var side := Rect2()  ## the repair menu
var stun := Rect2()  ## the "controls locked" triangle, while it shows

var _font: Font = null
var _banner_font: Font = null
var _hit_left: float = 0.0
var _hit_heavy: bool = false
var _target_prev: Vector3 = Vector3.INF
var _target_vel: Vector3 = Vector3.ZERO
var _mon_prev: Vector3 = Vector3.INF
var _mon_vel: Vector3 = Vector3.ZERO
var _blink: float = 0.0
var _reticle := Rect2()  ## where the reticle was last drawn; tags keep off it
var _line: String = ""  ## what the radio says, and for how long it is still shown
var _line_left: float = 0.0
var _banner_cooldowns: Dictionary = {}  ## event_id -> seconds left
var _target_pool: Array[Dictionary] = []
var _frame_snap: Dictionary = {}  ## target_id -> 0..1 snap-on animation
var _lag_pos: Dictionary = {}  ## target_id -> delayed world pos under degradation
var _vision: Dictionary = {}
var _rng := RandomNumberGenerator.new()
var _laid_for: Array = []
var _tags: Array[Rect2] = []  ## the labels drawn this frame
var _alert_zone: int = 0
var _alert_y: float = 0.0
var _warned: Array[Rect2] = []  ## what the warnings covered last


func _ready() -> void:
	_font = IconLibrary.hud_font("ui.font.hud_mono")
	_banner_font = IconLibrary.hud_font("ui.font.banner_display")
	_rng.seed = RunRng.derive(&"fx")
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED  # HudDraw's patterns
	if cockpit == null:
		size = Vector2(VIEWPORT_SIZE)
	for _i: int in MAX_TRACKED_TARGETS:
		_target_pool.append({
			"id": &"", "kind": &"kaiju", "pos": Vector3.ZERO, "label": "",
			"type_tag": "", "size_tag": "", "threat": 0, "threat_tag": "T1",
			"dist": 0.0, "uv": Vector2.ZERO, "tall": 0.0,
			"is_part": false, "is_weak": false, "priority_rank": 0,
		})
	Events.hit_confirmed.connect(_on_hit_confirmed)
	Events.mech_shield_blocked.connect(func(_p: bool) -> void: shield_ripple = 1.0)
	Events.condition_event.connect(push_condition_event)
	Events.phase_changed.connect(func(_old: int, new_p: int) -> void:
		show_phase_card(tr("PHASE %d") % new_p, tr("THREAT LEVEL ESCALATION"), new_p)
		push_condition_event(&"PHASE_SHIFT", tr("PHASE %d") % new_p))
	Events.monster_telegraph.connect(func(id: StringName, at: Vector3) -> void:
		threats.append([at, id, THREAT_TIME])
		if threats.size() > 6:
			threats.pop_front())
	Events.enemy_lock_warning.connect(func(active: bool, pos: Vector3) -> void:
		lock_warning_active = active
		lock_warning_pos = pos)
	Events.mech_damaged.connect(func(_c: StringName, amount: float, _t: int, _p: Vector3) -> void: attention.note(&"hurt", amount / attention.config.heavy_damage))
	Events.weapon_fired.connect(func(_w: StringName) -> void: attention.note(&"shots", 0.25))
	Events.phase_changed.connect(func(_old: int, _n: int) -> void: attention.note(&"phase"))
	Events.hazard_triggered.connect(func(_k: StringName, _p: Vector3) -> void: attention.note(&"hazard"))
	Events.objective_changed.connect(func(text: String) -> void: objective = text)
	Events.comms.connect(func(text: String, duration: float) -> void:
		_line = text
		_line_left = duration)


func _exit_tree() -> void:
	Events.intensity_changed.emit(0.0)


func comms_text() -> String:
	return _line if _line_left > 0.0 else ""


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
	push_banner(event_id, txt, tr(ev.secondary_label), ev.priority, ev.duration)
	if ev.audio_cue != &"" and AudioManager.has_event(ev.audio_cue):
		AudioManager.play(ev.audio_cue)
	return true


func push_banner(key: StringName, text: String, sub: String, priority: int, duration: float) -> void:
	for i: int in range(active_banners.size() - 1, -1, -1):
		if active_banners[i]["key"] == key:
			active_banners.remove_at(i)
	active_banners.append({
		"key": key,
		"text": text,
		"sub": sub,
		"priority": priority,
		"left": maxf(duration, 0.5),
		"dur": maxf(duration, 0.5),
	})
	active_banners.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["priority"]) > int(b["priority"]))
	while active_banners.size() > MAX_VISIBLE_BANNERS:
		active_banners.pop_back()


func show_phase_card(title: String, subtitle: String = "", phase: int = 0, duration: float = 2.2) -> void:
	active_phase_card = {"title": title, "subtitle": subtitle, "phase": phase, "left": duration, "dur": duration}


func _on_hit_confirmed(kind: StringName, _pos: Vector3, damage: float) -> void:
	_hit_left = HIT_TIME
	_hit_heavy = damage >= 300.0 or kind in [&"weak", &"weakpoint"]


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
	_line_left -= delta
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
	if mech and is_instance_valid(mech):
		attention.step(delta, attention.read(mech, self, delta))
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
		slot["tall"] = float(src.get("tall", 0.0))
		slot["is_part"] = bool(src.get("is_part", false))
		slot["is_weak"] = bool(src.get("is_weak", false))
		slot["priority_rank"] = i + 1
		slot["uv"] = _project(shown_pos)["uv"]
		tracked_targets.append(slot)
	for k: StringName in _frame_snap.keys():
		if not seen.has(k):
			_frame_snap.erase(k)
			_lag_pos.erase(k)


func _behind(at: Vector3, mon: Monster) -> bool:
	return hidden_behind(at - mon.global_position, mech.global_position - mon.global_position, mon.stats.body_radius)


## Whether a part is out of sight behind the kaiju's own body, like its tail and back plates from the front
## (both seen from the middle of the body).
static func hidden_behind(part: Vector3, eye: Vector3, radius: float) -> bool:
	var to: Vector2 = Vector2(eye.x, eye.z).normalized()
	var p := Vector2(part.x, part.z)
	return p.dot(to) < -0.5 * radius and absf(p.cross(to)) < radius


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
			var tall: float = mon.stats.height if mon and mon.stats else 44.0
			var feet: float = mon_node.global_position.y + (mon.hover if mon else 0.0)
			var head: Node3D = mon.part_node(&"head") if mon and mon.body else null
			var top: Vector3 = head.global_position + Vector3(0.0, 0.1 * tall, 0.0) if head else mon_node.global_position + Vector3(0.0, tall, 0.0)
			var threat_t: String = "T%d" % clampi(phase_n + 2, 1, 5)
			raw.append({
				"id": &"monster", "kind": &"kaiju",
				"pos": top, "tall": maxf(top.y - feet, 1.0),
				"label": GameInfo.monster_name(), "type_tag": "KAIJU", "size_tag": sz_tag,
				"threat": 100 + phase_n * 10, "threat_tag": threat_t, "dist": d,
				"is_part": false, "is_weak": false,
			})
		# Advanced+ unlocks live monster part frames (head, limbs, tail, plates, weak points).
		if tier.part_frames and fade_of(&"glass.part_frames") > 0.0 and mon and mon.body and mon.model:
			for part_id: StringName in mon.body.aim_nodes:
				if not mon.model.alive(part_id):
					continue
				var pnode: Node3D = mon.body.aim_nodes[part_id] as Node3D
				if pnode == null or not is_instance_valid(pnode):
					continue
				var pd: float = mech.global_position.distance_to(pnode.global_position)
				if pd > max_range or _behind(pnode.global_position, mon):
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
		elif mech.target_node and is_instance_valid(mech.target_node) and not (mon and _behind(mech.target_node.global_position, mon)):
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
			"pos": em.global_position + Vector3(0.0, CockpitScreen.MECH_HEIGHT, 0.0), "tall": CockpitScreen.MECH_HEIGHT,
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
## repair menu left, alerts and prompts right). With panes broken the rest take
## it all. The `stunned` triangle has an upper corner to itself: the left one, or
## the right one when the compass is there.
func lay_out(p_panes: Array[Rect2], p_dead: Vector2, stunned: bool = false) -> void:
	dead = p_dead
	panes.clear()
	alerts.clear()
	window = Rect2()
	nav = Rect2()
	foot = Rect2()
	side = Rect2()
	stun = Rect2()
	var main := Rect2()
	var left: Array[Rect2] = []
	var right: Array[Rect2] = []
	for p: Rect2 in p_panes:
		if p.size.x < 220.0 or p.size.y < 100.0:
			continue
		var q: Rect2 = p.grow(-EDGE)
		window = window.merge(q) if window.has_area() else q
		panes.append(q)
		if q.position.x < dead.x - CLEAR and q.end.x > dead.x + CLEAR:
			main = q if q.get_area() > main.get_area() else main
		elif q.get_center().x < dead.x:
			left.append(q)
		else:
			right.append(q)
	if panes.is_empty():
		return
	split = not main.has_area()
	if not split:
		left = [main]
		right = [main]
	var by_height: Callable = func(a: Rect2, b: Rect2) -> bool: return a.position.y < b.position.y
	left.sort_custom(by_height)
	right.sort_custom(by_height)
	var top_left: Rect2 = left[0] if split and not left.is_empty() else Rect2()
	for i: int in left.size():
		left[i].size.x = minf(left[i].end.x, dead.x - LANE) - left[i].position.x
	for i: int in right.size():
		right[i] = right[i].grow_side(SIDE_LEFT, right[i].position.x - maxf(right[i].position.x, dead.x + LANE))
	if left.is_empty():
		left = right.duplicate()
	elif right.is_empty():
		right = left.duplicate()
	var over: float = minf(dead.y - CLEAR, main.end.y) - main.position.y if main.has_area() else 0.0
	var under: float = main.end.y - dead.y - CLEAR if main.has_area() else 0.0
	if over >= NAV.y:
		nav = Rect2(dead.x - NAV.x * 0.5, main.position.y, NAV.x, NAV.y)
		if over - NAV.y - GAP >= BANNER_H:
			var w: float = minf(minf(dead.x - main.position.x, main.end.x - dead.x) * 2.0, 900.0)
			alerts.append(Rect2(dead.x - w * 0.5, nav.end.y + GAP, w, over - NAV.y - GAP))
	else:
		var at: Rect2 = top_left if top_left.has_area() else left[0]
		var w: float = minf(NAV.x, at.size.x)
		nav = Rect2(at.end.x - w, at.position.y, w, NAV.y)
	var foot_h: float = PROMPT_H + (SUBTITLE_H if Settings.mirror_subtitles_on_glass else 0.0)
	if under >= foot_h:
		var w: float = minf(minf(dead.x - main.position.x, main.end.x - dead.x) * 2.0, 760.0)
		foot = Rect2(dead.x - w * 0.5, main.end.y - foot_h, w, foot_h)
	else:
		var last: Rect2 = right[-1]
		foot = Rect2(last.position.x, last.end.y - foot_h, last.size.x, foot_h)
		if foot.intersects(nav):  # a pane as low as one row: beside the compass
			foot = Rect2(nav.end.x + GAP, foot.position.y, foot.end.x - nav.end.x - GAP, foot_h)
	if stunned:
		var on: Rect2 = panes[0] if split else main
		var wide: float = minf(STUN_W, on.size.y / 0.866)
		stun = Rect2(on.position, Vector2(wide, wide * 0.866))
		if stun.intersects(nav):
			stun.position.x = on.end.x - wide
	alerts.append_array(right)
	alerts.append(left[-1])  # the overflow
	var above: Array[Rect2] = [nav, stun]
	for i: int in alerts.size():
		alerts[i] = _between(alerts[i], above)
		above.append(alerts[i])
	side = _between(left[-1], [nav, stun])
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
		glass = [Rect2(Vector2.ZERO, size)]
		return
	var stunned: bool = mech != null and mech.stun_left > 0.0 and mech.held_by == null
	var now: Array = [size, Settings.fov, Settings.mirror_subtitles_on_glass, cockpit.shattered_fraction(), stunned]
	if now != _laid_for:
		_laid_for = now
		glass = cockpit.hud_panes(true)
		lay_out(cockpit.hud_panes(), cockpit.hud_px(Vector2.ZERO), stunned)


## `p`, or the nearest point just inside a pane when it is off them all.
func _on_pane(p: Vector2) -> Vector2:
	var best: Vector2 = p
	var best_d: float = INF
	for r: Rect2 in panes:
		var q: Vector2 = p.clamp(r.position + Vector2(16.0, 16.0), r.end - Vector2(16.0, 16.0))
		if q.distance_squared_to(p) < best_d:
			best_d = q.distance_squared_to(p)
			best = q
	return best


## The intact pane `p` lies on, or an empty one.
func _pane_at(p: Vector2) -> Rect2:
	for g: Rect2 in glass:
		if g.has_point(p):
			return g
	return Rect2()


## All of `box` lies on one pane.
func _shown(box: Rect2) -> bool:
	for g: Rect2 in glass:
		if g.encloses(box):
			return true
	return false


## The next free place in the alert zones for a widget of size `s` (narrowed
## to fit), against the zone's side nearest the reticle; empty when all are full.
func _alert_slot(s: Vector2) -> Rect2:
	while _alert_zone < alerts.size():
		var z: Rect2 = alerts[_alert_zone]
		if _alert_y + s.y <= z.size.y:
			var w: float = minf(s.x, z.size.x)
			var r := Rect2(z.position.x + (z.size.x - w) * _lean(z), z.position.y + _alert_y, w, s.y)
			_warned.append(r)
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
	var pri: Color = Settings.hud_colors()["primary"] as Color
	var tier: SensorTierDef = sensor_tier_def()
	var deg: Dictionary = vision_state()

	_refresh_zones()
	_tags.assign([stun])
	if panes.is_empty() and cockpit != null:
		return  # every pane is broken
	if GameState.flow == GameState.Flow.INTRO:
		_key_line(foot.end - Vector2(4.0, 8.0), tr("[%s] SKIP") % Bindings.key(&"skip_intro"), pri, 16, 1.0, foot.size.x)
	if boot < 1.0:
		_draw_boot(pri)
		return

	# Ground & world-space vision assist overlays render beneath reticle and banners.
	var jammed: bool = bool(deg.get("hide_frames", false))
	if not jammed:
		if tier.danger_zones and _layer(&"glass.danger_zones"):
			_draw_danger_zones(pri)
		if tier.structural_analysis and _layer(&"glass.structural_analysis"):
			_draw_structural_analysis(pri)
		if bool(deg.get("wireframe_active", false)) and _layer(&"glass.wireframe_vision"):
			_draw_wireframe_vision(pri)
		if tier.predicted_path and _layer(&"glass.predicted_path"):
			_draw_predicted_path(pri)
		if tier.projectile_arcs and _layer(&"glass.projectile_arcs"):
			_draw_projectile_arcs(pri)
	jammed = jammed and fade_of(&"glass.danger_zones") > 0.0

	_layer(&"glass.reticle")
	if shield_ripple > 0.01:
		_draw_shield(pri, shield_ripple)
	_draw_reticle(pri)
	var it: MechIntegrity = mech.integrity
	var menu: bool = not mech.destroyed and (it.menu_open or it.repairing != &"") and not (stun.has_area() and side.intersects(stun))
	if not (menu and side.intersects(nav)):
		if _layer(&"glass.compass"):
			_draw_compass(pri)
		if _layer(&"glass.speed"):
			_draw_speed(pri)
	if not bool(deg.get("hide_frames", false)):
		_draw_targets(pri, tier, deg)
	_layer(&"glass.reticle")
	_draw_threats(pri, tier)
	_draw_objective_markers(pri)
	_draw_alerts(pri, jammed)
	_draw_prompts(pri)
	if menu:
		_draw_repair_menu(pri)
	if Settings.mirror_subtitles_on_glass:
		_draw_subtitle_mirror(pri)


## How far a widget (HudWidgetRegistry) is faded in, 0..1.
func fade_of(id: StringName) -> float:
	return attention.shown(HudWidgetRegistry.widget(id), peek)


## What is drawn from here on belongs to this widget; false when it is hidden.
func _layer(id: StringName) -> bool:
	HudDraw.fade = fade_of(id)
	var s: float = 1.0 if Settings.reduced_effects else 0.96 + 0.04 * HudDraw.fade
	draw_set_transform(dead * (1.0 - s), 0.0, Vector2(s, s))
	return HudDraw.fade > 0.01


func _draw_boot(pri: Color) -> void:
	var on := Rect2()
	for p: Rect2 in panes:
		on = p if p.get_area() > on.get_area() else on
	var w: float = minf(560.0, on.size.x)
	var step: float = minf(30.0, on.size.y / (float(BOOT_LINES.size()) + 2.0))
	var box := Rect2(on.get_center() - Vector2(w, step * (float(BOOT_LINES.size()) + 1.5)) * 0.5, Vector2(w, step * (float(BOOT_LINES.size()) + 1.5)))
	_titled(box, tr("SYSTEM START"), pri)
	var shown: int = mini(int(boot * float(BOOT_LINES.size() + 1)), BOOT_LINES.size())
	for i: int in shown:
		var words: PackedStringArray = tr(BOOT_LINES[i]).rsplit(" ", true, 1)
		var y: float = box.position.y + float(i + 2) * step
		var done: bool = words.size() == 2 and words[0].ends_with(".")
		_text(Vector2(box.position.x + 14.0, y), words[0] if done else tr(BOOT_LINES[i]), pri, 16)
		if done:
			_block(Vector2(box.end.x - 14.0, y - 17.0), words[1], Color(pri, 0.75), 16, 1.0)
	if shown < BOOT_LINES.size() and _blink < 0.5:
		HudDraw.flat(self, Rect2(box.position.x + 14.0, box.position.y + (float(shown) + 1.5) * step, 10.0, 16.0), pri)


## The aim: a ring as wide as the spread with marks that close in on it as the
## lock builds. Metal before it (a pillar): the marks stand on the panes beside
## it and point at it.
func _draw_reticle(pri: Color) -> void:
	var w: MechWeapons = mech.weapons
	var aim: Vector2 = (_project(w.aim_point)["uv"] as Vector2) * size
	var r: float = clampf(16.0 + w.spread_deg() * 8.0, 14.0, 96.0)
	if _hit_left > 0.0:
		r += 6.0 * (_hit_left / HIT_TIME)  # reticle reaction pulse on confirmed hit (no damage numbers)
	var col := Color(pri, 0.4 if mech.weapons_locked() else 1.0)
	var locked: bool = w.lock.is_locked()
	var gap: float = 12.0 + (0.0 if locked else 1.0 - w.lock.progress) * 20.0  # of the marks off the ring
	var hub: Vector2 = aim  # what the gauges run round
	var hub_r: float = r + 18.0
	var pane: Rect2 = _pane_at(aim)
	var room: float = _room(aim, pane)
	_reticle = Rect2()
	if room >= 14.0:
		r = minf(r, room)
		_reticle = Rect2(aim - Vector2(r, r), Vector2(r, r) * 2.0)
		HudDraw.glyph(self, &"ring", aim, r * 2.67, col)
		HudDraw.flat(self, Rect2(aim - Vector2(1.5, 1.5), Vector2(3.0, 3.0)), col)
		for i: int in 3:
			var out := Vector2.from_angle(-PI * 0.5 + TAU * float(i) / 3.0)
			_wedge(aim + out * (r + gap), -out, 9.0, col, locked)
		for hand: float in [-1.0, 1.0]:
			_ruler(aim + Vector2(hand * (r + 6.0), 0.0), Vector2(hand, 0.0), 84.0, col)
		if _hit_left > 0.0:
			HudDraw.glyph(self, &"hit", aim, 52.0 if _hit_heavy else 36.0, Color(pri, _hit_left / HIT_TIME))
	else:
		var spots: Array[Vector2] = []
		var nearest: float = INF
		for p: Rect2 in panes:
			var q: Vector2 = aim.clamp(p.position + Vector2(12.0, 12.0), p.end - Vector2(12.0, 12.0))
			spots.append(q)
			nearest = minf(nearest, q.distance_to(aim))
		for q: Vector2 in spots:
			if q.distance_to(aim) > nearest * 1.5:
				continue
			var out: Vector2 = aim.direction_to(q)
			var at: Vector2 = q + out * (r - 14.0)
			_wedge(at, -out, 13.0, col)
			_wedge(at + out * (gap + 8.0), -out, 10.0, col, locked)
			if absf(out.x * out.y) < 0.1:  # none across a corner
				_ruler(at + out * (gap + 20.0), out, 56.0, col)
			hub = at + out * 60.0
			hub_r = 24.0
	if w.charge() > 0.0:
		HudDraw.gauge(self, hub, hub_r, w.charge(), pri)
	if mech.scan and mech.scan.progress > 0.01 and mech.scan.progress < 1.0:
		HudDraw.gauge(self, hub, hub_r + 8.0, mech.scan.progress, pri, 32)
		_tag(hub + Vector2(hub_r + 14.0, -11.0), "%s %d%%" % [tr("SCAN"), roundi(mech.scan.progress * 100.0)], pri, 15)


## A graduated hairline from `at` along `dir`.
func _ruler(at: Vector2, dir: Vector2, length: float, col: Color) -> void:
	HudDraw.seg(self, at, at + dir * length, 1.5, Color(col, 0.55))
	for i: int in floori(length / 14.0):
		var p: Vector2 = at + dir * (float(i) + 1.0) * 14.0
		HudDraw.seg(self, p - dir.orthogonal() * (5.0 if i % 3 == 2 else 2.5), p + dir.orthogonal() * (5.0 if i % 3 == 2 else 2.5), 1.5, Color(col, 0.55))


## Frames round whole kaiju and mechs (`_draw_body`) and round parts, scan-line
## snap-on, lead and edge indicators. A part wears its name only, beside it; one
## that is neither aimed at nor weak is dimmer and goes without where another
## label stands.
## NEVER draws any health bar or HP percentage (spec v2.1 1.5, 1.6).
func _draw_targets(pri: Color, tier: SensorTierDef, deg: Dictionary) -> void:
	var lock: LockOn = mech.weapons.lock
	var weak_track: bool = bool(deg.get("dashed", false))
	var estimated: bool = bool(deg.get("estimated", false))
	var jitter: float = float(deg.get("jitter", 0.0))
	var lock_broken: bool = bool(deg.get("lock_broken", false))
	var full_mode: bool = fade_of(&"glass.pattern_readout") > 0.5
	var mon: Monster = GameState.monster as Monster
	var telegraph_atk: AttackStats = mon.ai.telegraph_attack() if mon and is_instance_valid(mon) and mon.ai else null
	var middle: float = (_project(mon.global_position)["uv"] as Vector2).x * size.x if mon and is_instance_valid(mon) else -INF
	for slot: Dictionary in tracked_targets:
		var p: Vector2 = (slot["uv"] as Vector2) * size
		var shake := Vector2(_rng.randf_range(-jitter, jitter), _rng.randf_range(-jitter, jitter)) if jitter > 0.2 else Vector2.ZERO
		p += shake
		if not bool(slot["is_part"]):
			var info: String = "  ".join([tr("EST") if estimated else "",
				"P%d" % int(slot["priority_rank"]) if tier.multi_priority and full_mode and int(slot["priority_rank"]) <= 3 else "",
				tr(str(slot["type_tag"])), str(slot["size_tag"]), str(slot["threat_tag"]), tr("%dm") % int(slot["dist"]),
			].filter(func(w: String) -> bool: return w != ""))
			var col := Color(pri, 0.72 if weak_track and _blink > 0.7 else 1.0)
			# The attack it winds up for (spec v2.1 1.8: Advanced/Elite + Full density).
			if slot["id"] == &"monster" and telegraph_atk and tier.pattern_readout and full_mode:
				info = "%s: %s" % [tr("PATTERN"), telegraph_atk.label()]
			var feet: Vector3 = (slot["pos"] as Vector3) - Vector3(0.0, float(slot["tall"]), 0.0)
			_draw_body(p, (_project(feet)["uv"] as Vector2) * size + shake, str(slot["label"]), info, tr("%dm") % int(slot["dist"]),
					col, weak_track, float(_frame_snap.get(slot["id"], 1.0)))
			continue
		var is_weak: bool = bool(slot["is_weak"])
		var is_primary: bool = slot["id"] == mech.target_id and mech.target_id != &""
		if not _layer(&"glass.locked_frame" if is_primary else &"glass.part_frames"):
			continue
		var locked: bool = is_primary and lock.is_locked() and not lock_broken
		var room: float = _room(p, _pane_at(p))
		if room < 16.0:
			if is_primary:
				_edge_arrow(p, tr("%dm") % int(slot["dist"]), pri)
			continue
		if nav.grow(8.0).has_point(p) or stun.grow(8.0).has_point(p):  # behind the compass or a warning
			continue
		var dist: float = maxf(float(slot["dist"]), 1.0)
		var half: float = clampf(1500.0 / dist, 16.0, 56.0)
		var alpha: float = 1.0 if is_primary or is_weak else 0.6
		# Part frames shrink and fade close up and never cover weak-point centers (spec v2.1 1.6).
		if dist < 55.0:
			var close_k: float = clampf(dist / 55.0, 0.35, 1.0)
			half *= close_k
			alpha *= clampf(0.35 + close_k * 0.65, 0.35, 1.0)
		if estimated:
			half *= 1.25  # wider uncertainty frame for estimated targets
		var snap: float = float(_frame_snap.get(slot["id"], 1.0))
		half = minf(half * (1.0 + (1.0 - snap) * 0.45), room)
		var draw_col := Color(pri, alpha * (0.72 if weak_track and _blink > 0.7 else 1.0))
		if weak_track:
			HudDraw.glyph(self, &"frame_dashed", p, half * 3.2, draw_col)  # its picture is smaller
		elif not locked:
			HudDraw.glyph(self, &"frame_part", p, half * 3.2, draw_col)
		else:
			_brackets(Rect2(p, Vector2.ZERO).grow(half), half * 0.5, draw_col, 3.0)
			for i: int in 4:
				var out := Vector2.from_angle(PI * 0.5 * float(i))
				_wedge(p + out * (half - 9.0), -out, 7.0, draw_col)
		# Scan-line snap-on sweep during acquisition animation.
		if snap < 0.99:
			HudDraw.flat(self, Rect2(p.x - half, lerpf(p.y - half, p.y + half, snap), half * 2.0, 2.0), Color(draw_col, 0.7))
		if is_primary and lock.progress > 0.0 and not locked and not lock_broken:
			HudDraw.gauge(self, p, half * 0.74, lock.progress, draw_col, 20)
		var plain: bool = not is_primary and not is_weak
		var lbl: String = str(slot["label"])
		if locked:
			lbl += "  " + tr("LOCK x%d") % mech.weapons.salvo
		var fs: int = MIN_FONT if plain else 17
		var left: bool = p.x < middle - 4.0  # names stand on the outside, off the body
		_tag(p + Vector2(-half - 6.0 if left else half + 6.0, -0.5 * LINE * float(fs)), lbl, draw_col, fs, locked or is_weak, 1.0 if left else 0.0, plain)
	# Reticle lead indicator (Basic+).
	if not _layer(&"glass.locked_frame"):
		return
	var t: Node3D = mech.target_node
	var speed: float = mech.weapons.lead_speed()
	if t and is_instance_valid(t) and _target_vel.length() > 0.5 and speed > 0.0 and not lock_broken:
		var at: Vector2 = (_project(MechWeapons.intercept(mech.aim_origin(), mech.velocity, t.global_position, _target_vel, speed))["uv"] as Vector2) * size
		if _shown(Rect2(at, Vector2.ZERO).grow(13.0)):
			HudDraw.glyph(self, &"lead", at, 26.0, pri)


## How far `p` is from the edge of `pane`, the one it lies on (0 off the glass).
static func _room(p: Vector2, pane: Rect2) -> float:
	return minf(minf(p.x - pane.position.x, pane.end.x - p.x), minf(p.y - pane.position.y, pane.end.y - p.y)) if pane.has_area() else 0.0


## The frame of a whole kaiju or mech whose head shows at `top` and feet at
## `feet`: corners round as much of it as the window shows, dashed lines when
## the track is weak, its name plate over its head; an arrow when it is out of
## sight.
func _draw_body(top: Vector2, feet: Vector2, label: String, info: String, far: String, col: Color, weak: bool, snap: float) -> void:
	var box := Rect2(top, Vector2(0.0, feet.y - top.y)).abs()
	box = box.merge(Rect2(feet, Vector2.ZERO)).grow_individual(box.size.y * 0.36, 0.0, box.size.y * 0.36, 0.0)
	var pane := Rect2()  # the one that shows most of it
	for g: Rect2 in glass:
		var part: Rect2 = g.intersection(box)
		if minf(part.size.x, part.size.y) > 16.0 and part.get_area() > pane.intersection(box).get_area():
			pane = g
	if not pane.has_area():
		if _layer(&"glass.edge_indicators"):
			_edge_arrow(box.get_center(), far, col)
		return
	if not _layer(&"glass.target_frames"):
		return
	var frame: Rect2 = box.grow(maxf(16.0 - box.size.x * 0.5, 0.0) + (1.0 - snap) * box.size.x * 0.22)
	if weak:
		var near: Rect2 = frame.intersection(Rect2(Vector2.ZERO, size).grow(30.0))  # close up it is kilometres wide
		var ring := PackedVector2Array([near.position, Vector2(near.end.x, near.position.y), near.end, Vector2(near.position.x, near.end.y)])
		for i: int in 4:
			HudDraw.dashed(self, ring[i], ring[(i + 1) % 4], 2.0, col)
	else:
		_brackets(frame, clampf(frame.size.x * 0.16, 8.0, 34.0), col, 4.0)
	if snap < 0.99:
		HudDraw.flat(self, Rect2(frame.position.x, lerpf(frame.position.y, frame.end.y, snap), frame.size.x, 2.0), Color(col, 0.7))
	var h: float = 17.0 * LINE
	var name_w: float = _width(label, 17, _banner_font) + 12.0 if label != "" else 0.0
	var plate := Vector2(name_w + _width(info, 15, _banner_font) + 12.0, h)
	pane = pane.grow(-EDGE)
	if plate.x > pane.size.x or plate.y > pane.size.y:
		return
	var keep: Rect2 = _reticle
	if not threats.is_empty() or lock_warning_active:  # their arrows stand on the ring round it
		keep = keep.expand(dead - Vector2(0.0, RING + 26.0))
	var to: Vector2 = plate_at(frame, plate, pane, [nav, stun] + _warned, keep)
	_tags.append(Rect2(to, plate))
	_slab(Rect2(to, plate), col, 2.0)
	if label != "":
		HudDraw.flat(self, Rect2(to, Vector2(name_w, h)), col)
		_put(_banner_font, to + Vector2(name_w * 0.5, 17.0 * (LINE + CAP) * 0.5), label, INK, 17, 0.5, false)
	_put(_banner_font, to + Vector2(name_w + 6.0, 0.5 * h + 15.0 * CAP * 0.5), info, col, 15, 0.0, false)


## Where the name plate of a body goes (its top left corner): over the head,
## or at the top of `pane` when that is above it; over the reticle where it would
## cover that, and beside what is `taken` (the compass, the warnings), or under
## it where there is no room. Never on the body's lower half.
static func plate_at(body: Rect2, plate: Vector2, pane: Rect2, taken: Array, reticle: Rect2) -> Vector2:
	var at := Vector2(body.get_center().x - plate.x * 0.5, body.position.y - plate.y - 5.0)
	if Rect2(at, plate).intersects(reticle):
		at.y = reticle.position.y - plate.y - 4.0
	at = at.clamp(pane.position, pane.end - plate)
	for k: int in taken.size():
		var row: Array = taken.filter(func(t: Rect2) -> bool: return t.position.y < at.y + plate.y and t.end.y > at.y)
		var spots: Array[float] = [at.x]
		for t: Rect2 in row:
			spots.append_array([t.position.x - plate.x - GAP, t.end.x + GAP])
		spots.sort_custom(func(a: float, b: float) -> bool: return absf(a - at.x) < absf(b - at.x))
		for x: float in spots:
			if x >= pane.position.x and x + plate.x <= pane.end.x and not row.any(func(t: Rect2) -> bool: return x < t.end.x and x + plate.x > t.position.x):
				return Vector2(x, at.y)
		for t: Rect2 in row:
			at.y = maxf(at.y, minf(t.end.y + GAP, pane.end.y - plate.y))
	return at


## Four square corners of `box`, each where it is on the glass.
func _brackets(box: Rect2, arm: float, col: Color, width: float) -> void:
	for x: float in [0.0, 1.0]:
		for y: float in [0.0, 1.0]:
			var corner: Vector2 = box.position + box.size * Vector2(x, y)
			if not _shown(Rect2(corner, Vector2.ZERO).expand(corner + Vector2(1.0 - 2.0 * x, 1.0 - 2.0 * y) * arm)):
				continue
			HudDraw.flat(self, Rect2(corner - Vector2(x * arm, y * width), Vector2(arm, width)), col)
			HudDraw.flat(self, Rect2(corner - Vector2(x * width, y * arm), Vector2(width, arm)), col)


## An arrow on the edge of the nearest pane toward `p`, a point past the
## window's edge; none for one that only a pillar hides or that lies just past
## the reticle (in a low window).
func _edge_arrow(p: Vector2, label: String, col: Color) -> void:
	var at: Vector2 = _on_pane(p)
	if window.grow(-24.0).has_point(p) or at.distance_to(dead) < 120.0:
		return
	var compass: Rect2 = nav.grow(20.0)
	if compass.has_point(at):  # beside it
		at.x = compass.position.x if at.x < compass.get_center().x else compass.end.x
	if stun.grow(20.0).has_point(at):  # under it
		at.y = stun.end.y + 20.0
	var dir: Vector2 = (p - at).normalized() if p.distance_squared_to(at) > 1.0 else (at - dead).normalized()
	_wedge(at, dir, 13.0, col)
	_tag(at - dir * 18.0 + Vector2(0.0, -10.0), label, col, 15, true, 0.5 + 0.5 * dir.x)


## Projects the ground danger zones driven by MonsterAI's telegraph timer and
## the active acid pools (spec v2.1 1.6; Advanced+): an outline full of
## triangles, and in an attack's the hatched part that fills as it nears.
func _draw_danger_zones(pri: Color) -> void:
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
		var outline: PackedVector2Array = _screen_polygon(z.outline_points(20))
		if outline.is_empty():
			_draw_world_polyline(z.outline_points(20), Color(pri, 0.8), 2.5)
			continue
		HudDraw.fill(self, &"triangles", outline, Color(pri, 0.35), 28.0 * MESH)
		HudDraw.path(self, outline, 2.5, Color(pri, 0.8), true)
		if not z.is_hazard_pool:
			var filled: PackedVector2Array = _screen_polygon(z.fill_points(z.progress, 20))
			if not filled.is_empty():
				HudDraw.fill(self, &"hatch", filled, Color(pri, 0.55), 32.0)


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
func _draw_predicted_path(pri: Color) -> void:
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
	_draw_world_polyline(pts, Color(pri, 0.7), 3.5 if flat_v.length() > 14.0 else 2.0, true)


## Projects incoming hostile projectile ballistic arcs (Advanced+, Full Analysis).
func _draw_projectile_arcs(pri: Color) -> void:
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
		_draw_world_polyline(pts, Color(pri, 0.85), 3.5 if int(pr["kind"]) == ProjectileManager.Kind.MISSILE else 2.0, true)


## Structural integrity overlay for nearby standing buildings (Elite, Full Analysis).
func _draw_structural_analysis(pri: Color) -> void:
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
		var p: Vector2 = (_project(b.global_position + Vector3(0.0, b.height() * 0.65, 0.0))["uv"] as Vector2) * size
		var frac: float = b.intact_fraction()
		var sz_px: float = clampf(1100.0 / maxf(d, 20.0), 10.0, 32.0)
		if not _shown(Rect2(p, Vector2.ZERO).grow(sz_px)):
			continue
		HudDraw.glyph(self, &"box", p, sz_px * 2.6, Color(pri, 0.6))
		_tag(p + Vector2(-sz_px, -sz_px - 22.0), tr("COLLAPSE") if frac <= 0.35 else tr("INTACT %d%%") % roundi(frac * 100.0), Color(pri, 0.85 if frac <= 0.7 else 0.55), MIN_FONT, frac <= 0.35)
		drawn += 1


## Wireframe vision through smoke, fog, and rubble (Elite, Full Analysis).
func _draw_wireframe_vision(pri: Color) -> void:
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
	for e: Vector2i in edges:
		_draw_world_polyline(PackedVector3Array([corners[e.x], corners[e.y]]), Color(pri, 0.7), 1.6)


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


func _draw_compass(pri: Color) -> void:
	var w: float = nav.size.x - 20.0
	var cx: float = nav.get_center().x
	var y: float = nav.position.y + 25.0
	var heading: float = fposmod(-rad_to_deg(mech.torso_world_yaw()), 360.0)
	var px: float = w / COMPASS_SPAN
	HudDraw.flat(self, Rect2(cx - w * 0.5, y, w, 2.0), Color(pri, 0.6))
	for deg: int in range(ceili((heading - COMPASS_SPAN * 0.5) / 5.0) * 5, floori(heading + COMPASS_SPAN * 0.5) + 1, 5):
		var x: float = cx + (float(deg) - heading) * px
		var d: int = posmod(deg, 360)
		HudDraw.flat(self, Rect2(x - 1.0, y, 2.0, 11.0 if d % 45 == 0 else (8.0 if d % 15 == 0 else 4.0)), pri if d % 15 == 0 else Color(pri, 0.55))
		if d % 45 == 0:
			_put(_banner_font, Vector2(x, y + 28.0), tr({0: "N", 45: "NE", 90: "E", 135: "SE", 180: "S", 225: "SW", 270: "W", 315: "NW"}[d]), pri, 19, 0.5)
		elif d % 15 == 0:
			_put(_font, Vector2(x, y + 24.0), "%03d" % d, Color(pri, 0.7), MIN_FONT, 0.5)
	var ahead: bool = false  # the heading's box is solid with the target dead ahead
	var mon: Node3D = GameState.monster
	if mon and is_instance_valid(mon):
		var rel: Vector3 = mon.global_position - mech.global_position
		var off: float = wrapf(rad_to_deg(atan2(rel.x, -rel.z)) - heading, -180.0, 180.0)
		off = clampf(off, -COMPASS_SPAN * 0.5, COMPASS_SPAN * 0.5) * px
		if absf(off) < 30.0:
			ahead = true
		else:
			_wedge(Vector2(cx + off, y - 5.0), Vector2.DOWN, 9.0, pri)
	_block(Vector2(cx, nav.position.y), "%03d" % (roundi(heading) % 360), pri, 16, 0.5, ahead)


func _draw_speed(pri: Color) -> void:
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
	var y: float = nav.end.y - 22.0
	var cx: float = nav.get_center().x
	_block(Vector2(cx - 32.0, y), tr("SPEED"), pri, 15, 1.0)
	_slab(Rect2(cx - 32.0, y, 54.0, 15.0 * LINE), pri, 2.0)
	_put(_banner_font, Vector2(cx + 15.0, y + 15.6), str(speed_kmh()), pri, 15, 1.0, false)
	_put(_banner_font, Vector2(cx + 28.0, y + 15.6), tr("KM/H"), pri, 15, 0.0)
	if mode != "":
		_block(Vector2(cx + 76.0, y), tr(mode), pri, 15)
	if mech.cockpit:  # what is wrong with the glass, solid once it is bad
		var x: float = cx - 118.0
		var ills: Dictionary[StringName, float] = mech.cockpit.glass_state.ills()
		for id: StringName in ills:
			if ills[id] < 0.25:
				continue
			var r := Rect2(x - 11.0, y, 22.0, 15.0 * LINE)
			if ills[id] > 0.6:
				HudDraw.flat(self, r, pri)
			else:
				_slab(r, pri, 2.0)
			HudDraw.icon(self, id, r.get_center(), 18.0, INK if ills[id] > 0.6 else pri)
			x -= 28.0


func _draw_threats(pri: Color, tier: SensorTierDef = null) -> void:
	var fwd: Vector3 = mech.aim_direction()
	fwd.y = 0.0
	for t: Array in threats:
		var a: float = clampf(float(t[2]) / 0.4, 0.0, 1.0) * (1.0 if _flash(0.8) else 0.4)
		_threat(_ring_dir(fwd, t[0] as Vector3), tr(String(t[1] as StringName).to_upper().replace("_", " ")), Color(pri, a))
	if lock_warning_active and tier and tier.lock_warnings and lock_warning_pos != Vector3.ZERO:
		_threat(_ring_dir(fwd, lock_warning_pos), tr("LOCK"), Color(pri, 1.0 if _flash(0.5) else 0.4))


## Where a threat comes from: a wedge on the ring round the reticle that points
## its way, its name beside it (under it at the side, short of the alerts).
## With a pillar before the reticle it stands in the lane beside that, over or
## under the aim's marks, its name outside.
func _threat(dir: Vector2, label: String, col: Color) -> void:
	if dir == Vector2.ZERO:
		return
	var at: Vector2 = dead + dir * RING
	if split:
		at.x += dir.x * (LANE - RING - 24.0)
		at.y = dead.y + minf(dir.y * RING, -46.0) if dir.y < 0.5 else maxf(at.y, dead.y + 46.0)
	at = _on_pane(at)
	if _reticle.grow(22.0).has_point(at):  # a window as low as a slit
		at.x = _reticle.get_center().x + (_reticle.size.x * 0.5 + 40.0) * (1.0 if dir.x >= 0.0 else -1.0)
	_wedge(at, dir, 16.0, col)
	_wedge(at - dir * 15.0, dir, 12.0, Color(col, col.a * 0.6), false)
	var hand: float = 1.0 if dir.x >= 0.0 else -1.0
	if split:
		_tag(at + Vector2(0.0, -46.0 if dir.y < 0.5 else 26.0), label, col, 15, true, 0.5)
	elif absf(dir.x) > 0.7:
		_tag(at + Vector2(hand * 16.0, 22.0), label, col, 15, true, 1.0 if hand > 0.0 else 0.0)
	else:
		_tag(at + Vector2(hand * 22.0, -10.0), label, col, 15, true, 0.0 if hand > 0.0 else 1.0)


## Which way round the reticle `at` lies (up is straight ahead).
func _ring_dir(fwd: Vector3, at: Vector3) -> Vector2:
	var rel := Vector3(at.x - mech.global_position.x, 0.0, at.z - mech.global_position.z)
	if rel.length_squared() < 1.0 or fwd.length_squared() < 0.0001:
		return Vector2.ZERO
	var ang: float = -fwd.signed_angle_to(rel, Vector3.UP)
	return Vector2(sin(ang), -cos(ang))


func _draw_objective_markers(pri: Color) -> void:
	if GameState.mission and GameState.mission.beacon and is_instance_valid(GameState.mission.beacon):
		var p: Vector2 = (_project(GameState.mission.beacon.global_position + Vector3(0.0, 16.0, 0.0))["uv"] as Vector2) * size
		if _room(p, _pane_at(p)) < 20.0:
			_edge_arrow(p, tr("OBJ"), pri)
			return
		HudDraw.glyph(self, &"lead", p, 40.0, pri)
		_tag(p + Vector2(0.0, -40.0), tr("OBJ"), pri, 15, true, 0.5)


## The shield taking a hit: a mesh of triangles on the glass and bigger ones
## that open from the reticle.
func _draw_shield(col: Color, strength: float) -> void:
	var span: float = 340.0 + (1.0 - strength) * 140.0
	for p: Rect2 in panes:
		var on: Rect2 = p.grow(EDGE).intersection(Rect2(dead - Vector2(span, span), Vector2(span, span) * 2.0))
		if on.has_area():
			HudDraw.pattern(self, &"triangles", on, Color(col, strength * 0.25), 40.0 * MESH)
	for ring: int in 5:
		var rad: float = (66.0 + float(ring) * 78.0) * (1.6 - strength * 0.6)
		var pts := PackedVector2Array()
		for i: int in 3:
			pts.append(dead + Vector2.from_angle(TAU * float(i) / 3.0 - PI * 0.5) * rad)
		HudDraw.path(self, pts, 7.0 - float(ring), Color(col, strength * (0.8 - float(ring) * 0.13)), true)


## Every warning, one under another through the alert zones, the most urgent
## first. A blinking one stays readable: its block turns into a frame.
func _draw_alerts(pri: Color, jammed: bool) -> void:
	_alert_zone = 0
	_alert_y = 0.0
	_warned.clear()
	if mech.destroyed:
		_alert(tr("MECH DESTROYED"), pri, 36)
		_alarm_tiles(pri)
		return
	if stun.has_area():
		_draw_stunned(pri)
	if mech.heat.is_overheated():
		_alert(tr("OVERHEAT // CONTROLS LOCKED  %.1f") % mech.heat.overheat_left, pri, 26)
	var grave: bool = not active_phase_card.is_empty()
	if grave:
		_draw_phase_card(pri)
	if lock_warning_active:
		_alert(tr("LOCK WARNING"), pri, 22, _flash(0.5))
	for b: Dictionary in active_banners:
		if not _draw_banner(b, pri):
			break
	var it: MechIntegrity = mech.integrity
	if it.reactor_exposed():
		_alert(tr("REACTOR EXPOSED"), pri, 20, _flash(0.7))
	elif it.damaged(&"reactor"):
		_alert(tr("REACTOR DAMAGED // POWER LOSS"), pri, 20, _flash(0.7))
	elif it.damaged(&"cockpit"):
		_alert(tr("COCKPIT BREACH"), pri, 20, _flash(0.7))
	elif it.structure < mech.stats.structure_max * 0.25:
		_alert(tr("STRUCTURE CRITICAL"), pri, 20, _flash(0.7))
	if mech.venting:
		_alert(tr("VENTING"), pri, 18)
	elif mech.heat.is_warning() and not mech.heat.is_overheated():
		_alert(tr("HEAT WARNING"), pri, 18, _flash(0.6))
	if jammed:
		_alert(tr("SENSORS JAMMED // NO TRACK"), pri, 18, _flash(0.6))
	if mech.sync and mech.sync.hud_glow():
		for p: Rect2 in panes:
			_outline(p, 5.0, Color(pri, 0.28))
		_alert("%s  %d%%" % [tr("SYNC OVERDRIVE"), roundi(mech.sync.ratio)], pri, 18)
	elif mech.sync and mech.sync.aim_latency_sec() > 0.001:
		_alert("%s  %d%%" % [tr("SYNC LOW"), roundi(mech.sync.ratio)], pri, 18, _flash(0.65))
	if grave or it.alert(false, mech.heat.is_overheated()) == MechIntegrity.Alert.CRITICAL:
		_alarm_tiles(pri)


## On for `duty` of every second (always, with flicker reduced).
func _flash(duty: float, phase: float = 0.0) -> bool:
	return Settings.reduced_flicker or Settings.reduced_effects or fposmod(_blink + phase, 1.0) < duty


## A warning plate: a warning triangle on black, its words on a solid block (`lit`).
func _alert(s: String, col: Color, fs: int, lit: bool = true) -> void:
	var h: float = float(fs) * 1.47
	var left: float = h * 1.25
	var r: Rect2 = _alert_slot(Vector2(left + _width(s, fs, _banner_font) + float(fs), h))
	if not r.has_area():
		return
	_slab(r, col)
	var words := Rect2(r.position.x + left, r.position.y, r.size.x - left, h)
	if lit:
		HudDraw.flat(self, words, col)
	_tile(r.position + Vector2(h * 0.16, h * 0.1), 0, h * 0.92, col, true, "!")
	_headline(Vector2(words.get_center().x, r.position.y + (h + float(fs) * CAP) * 0.5), s, INK if lit else col, fs, words.size.x - 8.0, _banner_font, false)


## Stunned: a small solid triangle on its point (user request), where it is
## widest at the top: the news in black, each word as tall as fits there.
func _draw_stunned(col: Color) -> void:
	var tip := Vector2(stun.get_center().x, stun.end.y)
	var pts := PackedVector2Array([stun.position, Vector2(stun.end.x, stun.position.y), tip])
	HudDraw.poly(self, pts, col)
	HudDraw.path(self, pts, 3.0, Color(INK, 0.8), true)
	draw_set_transform(Vector2(tip.x, stun.position.y), 0.0, Vector2(NARROW, 1.0))
	for line: Array in [[tr("STUNNED"), 0.214, 0.217], [tr("CONTROLS"), 0.363, 0.153], [tr("LOCKED"), 0.505, 0.158]]:  # word, foot and size as shares of its height
		var foot_y: float = float(line[1]) * stun.size.y
		var fs: int = _fit(_banner_font, str(line[0]), roundi(float(line[2]) * stun.size.y), ((stun.size.y - foot_y) / 0.866 - 10.0) / NARROW)
		draw_string(_banner_font, Vector2(-0.5 * _width(str(line[0]), fs, _banner_font), foot_y), str(line[0]), HORIZONTAL_ALIGNMENT_LEFT, -1, fs, INK)
	draw_set_transform(Vector2.ZERO)


## A condition banner between hazard stripes (spec v2.1 1.7); false when no
## zone has room for it.
func _draw_banner(b: Dictionary, pri: Color) -> bool:
	var a: float = clampf(float(b["left"]) / 0.4, 0.0, 1.0)
	var r: Rect2 = _alert_slot(Vector2(760.0, BANNER_H))
	if not r.has_area():
		return false
	var col := Color(pri, a)
	_slab(r, col)
	var stripe: float = minf(40.0, r.size.x * 0.06)
	for x: float in [r.position.x + 5.0, r.end.x - 5.0 - stripe]:
		HudDraw.pattern(self, &"hatch", Rect2(x, r.position.y + 5.0, stripe, r.size.y - 10.0), col, 24.0)
	var at: float = r.position.x + stripe + 11.0
	_tile(Vector2(at, r.position.y + 7.0), 0, 41.0, col, true, "!")
	at += 52.0
	var room: float = r.end.x - stripe - 11.0 - at
	var text: String = str(b["text"])
	var sub: String = str(b["sub"])
	_put(_banner_font, Vector2(at, r.position.y + (27.0 if sub != "" else 34.0)), text, col, _fit(_banner_font, text, 24, room), 0.0, false)
	if sub != "" and _width(sub, MIN_FONT) <= room:
		_put(_font, Vector2(at, r.end.y - 8.0), sub, Color(col, a * 0.85), MIN_FONT, 0.0, false)
	return true


## The new phase as a title card on black, cut in, faded out, beside a
## triangle for each of the monster's phases, solid up to this one.
func _draw_phase_card(pri: Color) -> void:
	var a: float = clampf(float(active_phase_card["left"]) / 0.4, 0.0, 1.0)
	var r: Rect2 = _alert_slot(Vector2(900.0, 96.0))
	if not r.has_area():
		return
	var age: float = float(active_phase_card["dur"]) - float(active_phase_card["left"])
	if age < 0.12:  # it opens from its middle line
		r = r.grow_individual(0.0, (age / 0.12 - 1.0) * 46.0, 0.0, (age / 0.12 - 1.0) * 46.0)
	HudDraw.flat(self, r, Color(INK, 0.92 * a))
	for y: float in [r.position.y, r.end.y - 5.0]:
		HudDraw.flat(self, Rect2(r.position.x, y, r.size.x, 5.0), Color(pri, a))
	if age < 0.12:
		return
	var col := Color(pri, a)
	var at: float = r.position.x + 18.0
	var phase: int = int(active_phase_card["phase"])
	if phase > 0:
		var mon := GameState.monster as Monster
		var all: int = maxi(mon.stats.final_phase() if mon and is_instance_valid(mon) and mon.stats else phase, phase)
		var side_px: float = clampf(r.size.x * 0.09, 34.0, 68.0)
		for i: int in all:
			_tile(Vector2(at, r.get_center().y - side_px * 0.433), i, side_px, col, i < phase - 1 or (i == phase - 1 and _flash(0.6)))
		at += side_px * 0.5 * float(all + 1) + 14.0
		HudDraw.flat(self, Rect2(at, r.position.y + 18.0, 2.0, r.size.y - 36.0), Color(col, a * 0.5))
		at += 16.0
	var room: float = r.end.x - 18.0 - at
	var title: String = str(active_phase_card["title"])
	var sub: String = str(active_phase_card["subtitle"])
	_put(_banner_font, Vector2(at, r.position.y + (54.0 if sub != "" else 64.0)), title, col, _fit(_banner_font, title, 42, room), 0.0, false)
	if sub != "":
		_put(_banner_font, Vector2(at, r.end.y - 17.0), sub, col, _fit(_banner_font, sub, 18, room), 0.0, false)


## The alarm, a letter to a triangle, in what the warnings left of their zone:
## in its corner away from the aim; one after another they all go black, then
## all come back (user request).
func _alarm_tiles(col: Color) -> void:
	if _alert_zone >= alerts.size():
		return
	var z: Rect2 = alerts[_alert_zone]
	var word: String = "!%s!" % tr("ALERT")
	var n: int = word.length()
	var side_px: float = minf(minf((z.size.y - _alert_y) / 0.866, z.size.x * 2.0 / float(n + 1)), 84.0)
	if side_px < 40.0:
		return
	var x: float = z.position.x if z.end.x < dead.x else z.end.x - side_px * 0.5 * float(n + 1)
	for i: int in n:
		_tile(Vector2(x, z.position.y + _alert_y), i, side_px, col, _flash(0.5, -0.5 * float(i) / float(n)), word[i])


## Triangle `i` of a strip whose top left is `at`: `width` wide, every other
## one on its point; solid (`lit`) or an outline, `mark` in its middle.
func _tile(at: Vector2, i: int, width: float, col: Color, lit: bool, mark: String = "") -> void:
	var high: float = width * sqrt(3.0) * 0.5
	var up: bool = i % 2 == 0
	var c := Vector2(at.x + width * 0.5 * float(i + 1), at.y + high * (2.0 if up else 1.0) / 3.0)
	var pts := PackedVector2Array()
	for k: int in 3:  # a little short of its neighbours
		pts.append(c + Vector2.from_angle(TAU * float(k) / 3.0 + (-PI if up else PI) * 0.5) * (width / sqrt(3.0) - 3.0))
	HudDraw.poly(self, pts, col if lit else Color(INK, 0.8 * col.a))
	HudDraw.path(self, pts, 2.5, col, true)
	if mark != "":
		var fs: int = roundi(width * 0.46)
		_put(_banner_font, c + Vector2(0.0, float(fs) * CAP * 0.5), mark, Color(INK, col.a) if lit else col, fs, 0.5, false)


func _outline(r: Rect2, width: float, col: Color) -> void:
	HudDraw.flat(self, r.grow(-width * 0.5), col, false, width)


## What the pilot can press now: tearing, the finisher, breaking free, offers.
func _draw_prompts(pri: Color) -> void:
	if mech.destroyed:
		return
	var g: MechGrapple = mech.grapple
	var line: String = ""
	var col: Color = pri
	var bar: Array = []  # label, fraction, suffix
	if mech.held_by:
		line = tr("GRABBED  MASH [%s] TO BREAK FREE") % Bindings.key(&"boost")
		bar = [tr("HELD"), mech.struggle, ""]
	elif g.state == MechGrapple.State.GRAPPLE:
		line = tr("ALTERNATE [%s] [%s]  TEAR %s") % [Bindings.key(&"melee"), Bindings.key(&"alt_fire_left"), _part_label(g.part)]
		bar = [tr("GRAPPLE"), g.progress, "%.1f" % g.time_left()]
	elif g.state == MechGrapple.State.FINISHER:
		line = tr("LOCKING CORE") if g.lock_progress() < 1.0 else (tr("BUNKER CHARGING") if g.charge() < 1.0 else tr("IMPACT"))
		bar = [tr("CORE"), g.charge(), ""]
	elif not mech.prompt.is_empty():
		line = "[%s] %s" % [Bindings.key(mech.prompt["action"] as StringName), tr(str(mech.prompt["text"]))]
		col = Color(pri, 1.0 if _flash(0.5) else 0.6)
	if line == "":
		return
	var lean: float = _lean(foot)
	_key_line(Vector2(foot.position.x + foot.size.x * lean, foot.position.y + 27.0), line, col, 22, lean, foot.size.x)
	if not bar.is_empty():
		var w: float = minf(foot.size.x, 400.0)
		_bar(Vector2(foot.position.x + (foot.size.x - w) * lean, foot.position.y + 42.0), str(bar[0]), float(bar[1]), col, str(bar[2]), w)


func _draw_repair_menu(pri: Color) -> void:
	var it: MechIntegrity = mech.integrity
	var pw: float = minf(460.0, side.size.x)
	var left_x: float = side.end.x - pw
	if it.repairing != &"":
		var prog: float = clampf(1.0 - it.repair_left / maxf(mech.stats.repair_duration, 0.1), 0.0, 1.0)
		var r := Rect2(left_x, clampf(dead.y, side.position.y, side.end.y - 78.0), pw, 78.0)
		_titled(r, "%s  %.1f" % [tr("REPAIRING %s") % tr(MechIntegrity.part_label(it.repairing)), it.repair_left], pri)
		_bar(r.position + Vector2(12.0, 34.0), "", prog, pri, "", pw - 24.0)
		_put(_banner_font, Vector2(r.position.x + 12.0, r.end.y - 8.0), tr("WEAPONS OFF"), pri, 15, 0.0, false)
		return
	var rows: int = it.ids.size() + 1
	var row_h: float = clampf((side.size.y - 58.0) / float(rows), 18.0, 27.0)
	var ph: float = 58.0 + float(rows) * row_h
	var box := Rect2(left_x, clampf(dead.y - ph * 0.5, side.position.y, side.end.y - ph), pw, ph)
	_titled(box, "%s  %d" % [tr("FIELD REPAIR // CHARGES"), it.charges], pri)
	var y: float = box.position.y + 28.0
	for i: int in rows:
		var sel: bool = it.menu_index == i
		var row := Rect2(box.position.x + 6.0, y, pw - 12.0, row_h - 2.0)
		var base: float = y + row_h * 0.5 + 5.0
		y += row_h
		if i == it.ids.size():
			if sel:
				HudDraw.flat(self, row, pri)
			_put(_banner_font, Vector2(row.position.x + 8.0, base), tr("CANCEL"), INK if sel else pri, 15, 0.0, false)
			continue
		var c: StringName = it.ids[i]
		var frac: float = it.fraction(c)
		var can_fix: bool = it.can_repair(c)
		if sel:
			HudDraw.flat(self, row, pri)
		var ink: Color = INK if sel else Color(pri, 1.0 if can_fix else 0.6)
		_put(_banner_font, Vector2(row.position.x + 8.0, base), "%d  %s" % [i + 1, tr(MechIntegrity.part_label(c))], ink, 15, 0.0, false)
		var bar := Rect2(row.position.x + 136.0, row.get_center().y - 5.0, pw - 300.0, 10.0)
		_cells(bar, frac, ink)
		var status: String
		if not can_fix:
			status = tr("%3d%% AT CAP") % roundi(frac * 100.0)
		else:
			var after: int = roundi(it.repair_preview_fraction(c) * 100.0)
			status = tr("DOWN -> %d%%") % after if it.destroyed(c) else "%3d%% -> %d%%" % [roundi(frac * 100.0), after]
		_put(_font, Vector2(bar.end.x + 12.0, base), status, ink, MIN_FONT, 0.0, false)
	_key_line(Vector2(box.position.x + 12.0, box.end.y - 9.0), tr("[1-7] PICK  [%s] REPAIR  [ESC] CANCEL") % Bindings.key(&"repair"), pri, 15, 0.0, pw - 24.0)


func _draw_subtitle_mirror(pri: Color) -> void:
	var line: String = comms_text()
	if line == "":
		return
	var tab: float = _width(tr("COMMS"), 18, _banner_font) + 16.0
	var fs: int = _fit(_font, line, roundi(18.0 * Settings.subtitle_scale), foot.size.x - tab - 24.0)
	var w: float = minf(_width(line, fs) + tab + 24.0, foot.size.x)
	var box := Rect2(foot.position.x + (foot.size.x - w) * _lean(foot), foot.end.y - 38.0, w, 36.0)
	_slab(box, pri, 2.0)
	HudDraw.flat(self, Rect2(box.position, Vector2(tab, box.size.y)), pri)
	_put(_banner_font, Vector2(box.position.x + tab * 0.5, box.position.y + 25.0), tr("COMMS"), INK, 18, 0.5, false)
	_put(_font, Vector2(box.position.x + tab + 10.0, box.position.y + 25.0), line, pri, fs, 0.0, false)


# --- pieces -------------------------------------------------------------------

## A black slab in a `col` frame.
func _slab(r: Rect2, col: Color, width: float = 2.5) -> void:
	HudDraw.flat(self, r, Color(INK, 0.8 * col.a))
	_outline(r, width, col)


## A slab under a solid title bar: words left, three triangles right.
func _titled(r: Rect2, title: String, col: Color) -> void:
	_slab(r, col)
	HudDraw.flat(self, Rect2(r.position, Vector2(r.size.x, 23.0)), col)
	_put(_banner_font, r.position + Vector2(9.0, 18.0), title, INK, _fit(_banner_font, title, 17, r.size.x - 66.0), 0.0, false)
	for i: int in 3:
		_wedge(r.position + Vector2(r.size.x - 14.0 - 14.0 * float(i), 11.5), Vector2.RIGHT, 7.0, INK)


## `s` in black on a solid block (not `lit`: in `col` on a framed slab), its top
## at `at.y`, its left end, middle or right end at `at.x` by `align`.
func _block(at: Vector2, s: String, col: Color, fs: int, align: float = 0.0, lit: bool = true) -> void:
	var w: float = _width(s, fs, _banner_font) + float(fs) * 0.6
	var r := Rect2(at.x - w * align, at.y, w, float(fs) * LINE)
	if lit:
		HudDraw.flat(self, r, col)
	else:
		_slab(r, col, 2.0)
	_put(_banner_font, Vector2(r.get_center().x, r.position.y + float(fs) * (LINE + CAP) * 0.5), s, Color(INK, col.a) if lit else col, fs, 0.5, false)


## A mark's label: a block moved onto the pane it starts on and off the
## reticle; nothing where that is metal or has no room for it, or (`shy`) where
## another label stands.
func _tag(at: Vector2, s: String, col: Color, fs: int, lit: bool = true, align: float = 0.0, shy: bool = false) -> void:
	var box := Vector2(_width(s, fs, _banner_font) + float(fs) * 0.6, float(fs) * LINE)
	var pane: Rect2 = _pane_at(at)
	if not pane.has_area():  # its pane ends between the mark and its label
		pane = _pane_at(at + Vector2(0.0, 40.0))
	if not pane.has_area():
		pane = _pane_at(at - Vector2(0.0, 40.0))
	pane = pane.grow(-4.0)
	if box.x > pane.size.x or box.y > pane.size.y:
		return
	var to := Vector2(at.x - box.x * align, at.y).clamp(pane.position, pane.end - box)
	if Rect2(to, box).intersects(_reticle):
		to.x = _reticle.end.x + 8.0 if align < 1.0 else _reticle.position.x - 8.0 - box.x
		if to.x + box.x > pane.end.x or to.x < pane.position.x:
			return
	if shy and _tags.any(func(r: Rect2) -> bool: return r.intersects(Rect2(to, box))):
		return
	_tags.append(Rect2(to, box))
	_block(to, s, col, fs, 0.0, lit)


## A triangle on `at` that points along `dir`, solid or drawn as a line; left
## out where some of it would lie on metal.
func _wedge(at: Vector2, dir: Vector2, s: float, col: Color, solid: bool = true) -> void:
	if not _shown(Rect2(at, Vector2.ZERO).grow(s)):
		return
	var wide: Vector2 = dir.orthogonal() * s * 0.8
	var pts := PackedVector2Array([at + dir * s, at - dir * s * 0.6 + wide, at - dir * s * 0.6 - wide])
	if solid:
		HudDraw.poly(self, pts, col)
	else:
		HudDraw.path(self, pts, 2.0, col, true)


## A line in which each [KEY] is a solid key cap, shrunk to `room` px.
func _key_line(at: Vector2, s: String, col: Color, fs: int, align: float, room: float) -> void:
	var parts: Array = []  # text, is a key
	for piece: String in s.split("["):
		var halves: PackedStringArray = piece.split("]", true, 1)
		if halves.size() == 2:
			parts.append([halves[0], true])
		if halves[-1].strip_edges() != "":
			parts.append([halves[-1].strip_edges(), false])
	var width: Callable = func(f: int) -> float:
		return parts.reduce(func(sum: float, p: Array) -> float: return sum + _width(str(p[0]), f, _banner_font) + float(f) * (1.0 if p[1] else 0.4), 0.0)
	fs = fs if width.call(fs) <= room else maxi(int(float(fs) * room / float(width.call(fs))), MIN_FONT)
	var x: float = at.x - float(width.call(fs)) * align
	for p: Array in parts:
		var w: float = _width(str(p[0]), fs, _banner_font)
		if p[1]:
			_block(Vector2(x, at.y - float(fs) * (LINE + CAP) * 0.5), str(p[0]), col, fs)
			x += w + float(fs)
		else:
			_put(_banner_font, Vector2(x, at.y), str(p[0]), col, fs, 0.0)
			x += w + float(fs) * 0.4


## A gauge of solid cells between its label and a number, `width` px in all.
func _bar(at: Vector2, label: String, frac: float, col: Color, suffix: String, width: float) -> void:
	var left: float = 0.0
	if label != "":
		left = _width(label, 19, _banner_font) + 10.0
		_put(_banner_font, at + Vector2(0.0, 16.2), label, col, 19, 0.0)
	var right: float = _width("88.8", 19, _banner_font) + 8.0 if suffix != "" else 0.0
	_cells(Rect2(at.x + left, at.y, width - left - right, 18.0), frac, col)
	if suffix != "":
		_put(_banner_font, at + Vector2(width, 16.2), suffix, col, 19, 1.0)


func _cells(r: Rect2, frac: float, col: Color) -> void:
	var n: int = maxi(floori(r.size.x / 11.0), 1)
	var step: float = r.size.x / float(n)
	var lit: int = ceili(clampf(frac, 0.0, 1.0) * float(n))
	for i: int in n:
		HudDraw.flat(self, Rect2(r.position.x + float(i) * step, r.position.y, step - 2.5, r.size.y), col if i < lit else Color(col, col.a * 0.2))


func _width(s: String, fs: int, font: Font = null) -> float:
	return (font if font else _font).get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x


## The largest font up to `fs` that keeps `s` within `room` px.
static func _fit(font: Font, s: String, fs: int, room: float) -> int:
	var w: float = font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	return fs if w <= room else maxi(int(float(fs) * room / w), MIN_FONT)


## Words centred on `at`, shrunk to `room` px.
func _headline(at: Vector2, s: String, col: Color, fs: int, room: float, font: Font, halo: bool = true) -> void:
	_put(font, at, s, col, _fit(font, s, fs, room), 0.5, halo)


## A label at `pos` (its left end, or its centre or right end with `align` 0.5 or 1).
func _text(pos: Vector2, s: String, col: Color, fs: int, align: float = 0.0) -> void:
	_put(_font, pos, s, col, maxi(fs, MIN_FONT), align)


## Every word the HUD writes goes through here; none lands on metal.
func _put(font: Font, pos: Vector2, s: String, col: Color, fs: int, align: float, halo: bool = true) -> void:
	col.a *= HudDraw.fade
	var w: float = font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var at := Vector2(pos.x - w * align, pos.y)
	if not _shown(Rect2(at.x, at.y - float(fs) * CAP, w, float(fs) * (CAP + 0.05))):
		return
	if halo:
		draw_string_outline(font, at, s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, maxi(roundi(2.5 * Settings.hud_outline), 1), Color(0.0, 0.0, 0.0, 0.65 * col.a))
	draw_string(font, at, s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)
