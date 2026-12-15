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

var _font: Font = null
var _hit_left: float = 0.0
var _hit_color: Color = Color.WHITE
var _hit_heavy: bool = false
var _target_prev: Vector3 = Vector3.INF
var _target_vel: Vector3 = Vector3.ZERO
var _blink: float = 0.0
var _comms: Array = []  ## queue of [text, seconds left]
var _banner_cooldowns: Dictionary = {}  ## event_id -> seconds left
var _target_pool: Array[Dictionary] = []
var _last_reticle_obstructed: bool = false


func _ready() -> void:
	_font = ThemeDB.fallback_font
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size = Vector2(VIEWPORT_SIZE)
	for _i: int in MAX_TRACKED_TARGETS:
		_target_pool.append({"id": &"", "pos": Vector3.ZERO, "label": "", "threat": 0, "dist": 0.0, "uv": Vector2.ZERO, "occluded": false, "edge_dir": Vector2.ZERO})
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
	_hit_left = maxf(_hit_left - delta, 0.0)
	shield_ripple = move_toward(shield_ripple, 0.0, delta * 2.5)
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
	_gather_tracked_targets()
	queue_redraw()


## Populates the pooled tracked_targets array capped at MAX_TRACKED_TARGETS (16),
## prioritised by threat and distance.
func _gather_tracked_targets() -> void:
	tracked_targets.clear()
	if mech == null or not is_instance_valid(mech):
		return
	var raw: Array[Dictionary] = []
	var mon: Node3D = GameState.monster
	if mon and is_instance_valid(mon):
		var d: float = mech.global_position.distance_to(mon.global_position)
		raw.append({"id": &"monster", "pos": mon.global_position + Vector3(0.0, 22.0, 0.0), "label": GameInfo.monster_name(), "threat": 100, "dist": d})
		if mech.target_node and is_instance_valid(mech.target_node):
			var td: float = mech.global_position.distance_to(mech.target_node.global_position)
			raw.append({"id": mech.target_id, "pos": mech.target_node.global_position, "label": _part_label(mech.target_id), "threat": 120, "dist": td})
	raw.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if int(a["threat"]) != int(b["threat"]):
			return int(a["threat"]) > int(b["threat"])
		return float(a["dist"]) < float(b["dist"]))
	var n: int = mini(raw.size(), MAX_TRACKED_TARGETS)
	for i: int in n:
		var slot: Dictionary = _target_pool[i]
		slot["id"] = raw[i]["id"]
		slot["pos"] = raw[i]["pos"]
		slot["label"] = raw[i]["label"]
		slot["threat"] = raw[i]["threat"]
		slot["dist"] = raw[i]["dist"]
		var proj: Dictionary = _project(slot["pos"] as Vector3)
		slot["uv"] = proj["uv"]
		slot["occluded"] = not bool(proj["visible"])
		slot["edge_dir"] = proj["edge_dir"]
		tracked_targets.append(slot)


func _project(world_pos: Vector3) -> Dictionary:
	if cockpit and is_instance_valid(cockpit):
		return cockpit.project_world_to_glass(world_pos)
	return {"visible": true, "uv": Vector2(0.5, 0.5), "edge_dir": Vector2.ZERO, "occluded_by_strut": false}


static func _part_label(id: StringName) -> String:
	var mon := GameState.monster as Monster
	return mon.stats.part_name(id) if mon and is_instance_valid(mon) and mon.stats else String(id).to_upper().replace("_", " ")


func _draw() -> void:
	if mech == null or not is_instance_valid(mech) or mech.rig == null:
		return
	var pal: Dictionary = Settings.hud_colors()
	var pri: Color = pal["primary"] as Color
	var sec: Color = pal["secondary"] as Color
	var alert_c: Color = pal["alert"] as Color
	var crit_c: Color = pal["danger"] as Color
	var friendly_c: Color = pal["friendly"] as Color
	var density: int = Settings.hud_density

	if GameState.flow == GameState.Flow.INTRO:
		var skip: String = "[%s] SKIP" % Bindings.key(&"skip_intro")
		_text(Vector2(size.x - 180.0, size.y - 40.0), skip, Color(pri, 0.75), 18)
	if boot < 1.0:
		_draw_boot(pri)
		return

	_draw_reticle(pri, sec, crit_c)
	if density >= Settings.HudDensity.STANDARD:
		_draw_compass(pri, crit_c)
		_draw_speed(pri, alert_c)
		_draw_targets(pri, alert_c, crit_c)
	_draw_threats(alert_c, crit_c)
	_draw_objective_markers(friendly_c)
	if shield_ripple > 0.01:
		_draw_shield_hex(friendly_c, shield_ripple)
	_draw_banners(alert_c, crit_c)
	_draw_phase_card(crit_c)
	_draw_grapple(pri, alert_c, crit_c)
	_draw_warnings(pri, alert_c, crit_c)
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
		_text(reticle + Vector2(-46.0, r + 24.0), "OBSTRUCTED", crit_c, 14)
	if w.charge() > 0.0:
		draw_arc(reticle, r + 18.0, -PI * 0.5, -PI * 0.5 + TAU * w.charge(), 40, sec, 3.0 * Settings.hud_outline, true)
	if _hit_left > 0.0:
		var a: float = _hit_left / HIT_TIME
		var s: float = 18.0 if _hit_heavy else 12.0
		var hc := Color(_hit_color, a)
		for k: int in 4:
			var d := Vector2.from_angle(PI * 0.25 + float(k) * PI * 0.5)
			draw_line(reticle + d * 6.0, reticle + d * (6.0 + s), hc, 3.0 if _hit_heavy else 2.0)


## Target tracking brackets + lead indicator + off-glass edge indicators.
## NEVER draws any health bar or HP percentage (spec v2.1 1.5).
func _draw_targets(pri: Color, alert_c: Color, crit_c: Color) -> void:
	var lock: LockOn = mech.weapons.lock
	var lw: float = 2.0 * Settings.hud_outline
	for slot: Dictionary in tracked_targets:
		var p: Vector2 = (slot["uv"] as Vector2) * size
		var occluded: bool = bool(slot["occluded"])
		var is_primary: bool = slot["id"] == mech.target_id and mech.target_id != &""
		var col: Color = crit_c if (is_primary and lock.is_locked()) else (alert_c if is_primary else pri)
		if occluded:
			var dir: Vector2 = (slot["edge_dir"] as Vector2).normalized()
			if dir.length_squared() < 0.01:
				dir = Vector2.RIGHT
			var side := Vector2(-dir.y, dir.x)
			draw_colored_polygon(PackedVector2Array([p, p - dir * 18.0 + side * 10.0, p - dir * 18.0 - side * 10.0]), col)
			_text(p - dir * 32.0 + Vector2(-24.0, 4.0), "%dm" % int(slot["dist"]), col, 13)
			continue
		var dist: float = maxf(float(slot["dist"]), 1.0)
		var half: float = clampf(2200.0 / dist, 18.0, 74.0)
		if dist < 45.0:
			half *= clampf(dist / 45.0, 0.35, 1.0)  # shrink close up so weak points stay unobstructed (spec 1.6)
		for k: int in 4:
			var sx: float = -1.0 if k % 2 == 0 else 1.0
			var sy: float = -1.0 if k < 2 else 1.0
			var corner := p + Vector2(sx, sy) * half
			draw_line(corner, corner - Vector2(sx * half * 0.38, 0.0), col, lw)
			draw_line(corner, corner - Vector2(0.0, sy * half * 0.38), col, lw)
		if is_primary and lock.progress > 0.0:
			draw_arc(p, half * 0.68, -PI * 0.5, -PI * 0.5 + TAU * lock.progress, 32, col, 2.5, true)
		var lbl: String = str(slot["label"])
		if is_primary and lock.is_locked():
			lbl += "  LOCK x%d" % mech.weapons.salvo
		_text(p + Vector2(-half, half + 18.0), lbl, col, 14)
		_text(p + Vector2(-half, -half - 6.0), "%dm" % int(dist), col, 12)
	var t: Node3D = mech.target_node
	var speed: float = mech.weapons.lead_speed()
	if t and is_instance_valid(t) and _target_vel.length() > 0.5 and speed > 0.0:
		var dist: float = mech.aim_origin().distance_to(t.global_position)
		var lead_proj: Dictionary = _project(t.global_position + _target_vel * (dist / speed))
		if bool(lead_proj["visible"]):
			var lp: Vector2 = (lead_proj["uv"] as Vector2) * size
			draw_polyline(PackedVector2Array([lp + Vector2(0, -8), lp + Vector2(8, 0), lp + Vector2(0, 8), lp + Vector2(-8, 0), lp + Vector2(0, -8)]), pri, 1.8, true)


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


func _draw_threats(alert_c: Color, crit_c: Color) -> void:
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
	for ring: int in 2:
		var rad: float = 120.0 + float(ring) * 85.0 + (1.0 - strength) * 90.0
		var pts := PackedVector2Array()
		for k: int in 7:
			var a: float = float(k) * TAU / 6.0
			pts.append(c + Vector2(cos(a), sin(a)) * rad)
		draw_polyline(pts, col, 2.5)


func _draw_banners(alert_c: Color, crit_c: Color) -> void:
	var y: float = 205.0
	for b: Dictionary in active_banners:
		var a: float = clampf(float(b["left"]) / 0.4, 0.0, 1.0)
		var col := Color(b["color"] as Color, a)
		var txt: String = str(b["text"])
		var rect := Rect2(size.x * 0.2, y, size.x * 0.6, 36.0)
		draw_rect(rect, Color(0.0, 0.0, 0.0, 0.55 * a))
		draw_rect(rect, col, false, 2.0)
		# Hatched hazard ends (spec v2.1 1.7).
		for s: int in 5:
			var ox: float = rect.position.x + 8.0 + float(s) * 10.0
			draw_line(Vector2(ox, rect.position.y + 4.0), Vector2(ox - 6.0, rect.end.y - 4.0), col, 2.0)
			var rx: float = rect.end.x - 8.0 - float(s) * 10.0
			draw_line(Vector2(rx, rect.position.y + 4.0), Vector2(rx + 6.0, rect.end.y - 4.0), col, 2.0)
		var tw: float = _font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 22).x
		_text(Vector2((size.x - tw) * 0.5, y + 25.0), txt, col if col.a > 0.1 else alert_c, 22)
		y += 44.0
	if mech.heat.is_overheated() and active_banners.is_empty():
		var msg: String = "OVERHEAT // SYSTEMS OFFLINE %.1f" % mech.heat.overheat_left
		var tw: float = _font.get_string_size(msg, HORIZONTAL_ALIGNMENT_LEFT, -1, 22).x
		_text(Vector2((size.x - tw) * 0.5, y), msg, crit_c, 22)


func _draw_phase_card(crit_c: Color) -> void:
	if active_phase_card.is_empty():
		return
	var a: float = clampf(float(active_phase_card["left"]) / 0.5, 0.0, 1.0)
	var rect := Rect2(size.x * 0.25, size.y * 0.34, size.x * 0.5, 92.0)
	draw_rect(rect, Color(0.0, 0.0, 0.0, 0.72 * a))
	draw_rect(rect, Color(crit_c, a), false, 3.0)
	var title: String = str(active_phase_card["title"])
	var tw: float = _font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, 38).x
	_text(Vector2((size.x - tw) * 0.5, rect.position.y + 46.0), title, Color(crit_c, a), 38)
	var sub: String = str(active_phase_card["subtitle"])
	if sub != "":
		var sw: float = _font.get_string_size(sub, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x
		_text(Vector2((size.x - sw) * 0.5, rect.position.y + 74.0), sub, Color(1.0, 0.85, 0.4, a), 16)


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
	if mech.venting:
		_text(Vector2(size.x * 0.5 - 48.0, 324.0), "VENTING", alert_c, 18)
	elif mech.heat.is_warning() and _blink < 0.6:
		_text(Vector2(size.x * 0.5 - 70.0, 324.0), "HEAT WARNING", pri, 18)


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
