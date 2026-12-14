class_name HudCanvas
extends Control
## Draws the combat HUD: head dot, weapon convergence reticle (sized by
## spread), lead indicator, target brackets with lock progress, hit markers,
## the power / heat / jets / dash / shield / ammo gauges, component damage,
## the repair menu, damage warnings, the compass strip with the speed
## readout under it, incoming-attack arrows, the objective and comms
## subtitles.

const HUD_COLOR := Color(0.55, 1.0, 0.75, 0.9)
const WARN_COLOR := Color(1.0, 0.7, 0.2, 0.95)
const CRIT_COLOR := Color(1.0, 0.25, 0.2, 0.95)
const HIT_COLORS: Dictionary = {
	&"armor": Color(0.85, 0.88, 0.95),
	&"flesh": Color(1.0, 0.3, 0.25),
	&"weak": Color(1.0, 0.85, 0.15),
	&"building": Color(0.7, 0.66, 0.6),
	&"structure": Color(0.7, 0.66, 0.6),
}
const HIT_TIME: float = 0.25
const FEED_TIME: float = 3.5
const BOSS_COLOR := Color(0.95, 0.3, 0.2, 0.9)
const THREAT_TIME: float = 1.5
const COMPASS_SPAN: float = 120.0  ## degrees shown across the strip
const BOOT_LINES: PackedStringArray = [
	"IRONHEART MK-IV  //  COMBAT FRAME BOOT",
	"REACTOR IGNITION ............ OK",
	"COOLANT LOOP ................ OK",
	"ACTUATORS / GYROS ........... OK",
	"ROTARY / MISSILES / PLASMA .. ARMED",
	"PILE BUNKER ................. ARMED",
	"SENSORS ..................... ACTIVE",
	"ALL SYSTEMS NOMINAL",
]

var mech: Mech = null
var _font: Font = null
var _hit_left: float = 0.0
var _hit_color: Color = Color.WHITE
var _hit_heavy: bool = false
var _target_prev: Vector3 = Vector3.INF
var _target_vel: Vector3 = Vector3.ZERO
var _blink: float = 0.0
var _feed: Dictionary = {}  ## key -> [text, seconds left, color]
var threats: Array = []  ## [world pos, attack id, seconds left]
var objective: String = ""
## Intro boot-up: below 1 the systems check list shows instead of the HUD.
var boot: float = 1.0
var _comms: Array = []  ## queue of [text, seconds left], current first


func _ready() -> void:
	_font = ThemeDB.fallback_font
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	Events.hit_confirmed.connect(_on_hit_confirmed)
	Events.monster_part_broken.connect(func(id: StringName) -> void: _push(id, "%s BROKEN" % _part(id), WARN_COLOR))
	Events.monster_part_severed.connect(func(id: StringName, _p: Vector3) -> void: _push(id, "%s SEVERED" % _part(id), CRIT_COLOR))
	Events.monster_staggered.connect(func(collapsed: bool) -> void: _push(&"stagger", "TARGET DOWN" if collapsed else "TARGET STAGGERED", HUD_COLOR))
	Events.mech_component_destroyed.connect(func(c: StringName) -> void: _push(c, "%s DESTROYED" % _pretty(c), CRIT_COLOR))
	Events.monster_adapted.connect(func(c: int, level: float) -> void:
		_push(&"adapt", "ADAPTING: %s %d%%" % [MonsterAdaptation.NAMES[c], roundi(level * 100.0)], WARN_COLOR))
	Events.mech_repaired.connect(func(c: StringName) -> void: _push(c, "%s REPAIRED" % _pretty(c), HUD_COLOR))
	Events.monster_telegraph.connect(func(id: StringName, at: Vector3) -> void:
		threats.append([at, id, THREAT_TIME])
		if threats.size() > 4:
			threats.pop_front())
	Events.objective_changed.connect(func(text: String) -> void: objective = text)
	Events.comms.connect(func(text: String, duration: float) -> void:
		if _comms.size() >= 4:
			_comms.remove_at(1)
		_comms.append([text, duration]))


## The comms line on screen, or "".
func comms_text() -> String:
	return str(_comms[0][0]) if not _comms.is_empty() else ""


func _push(key: StringName, text: String, col: Color) -> void:
	_feed.erase(key)
	_feed[key] = [text, FEED_TIME, col]


static func _pretty(id: StringName) -> String:
	return String(id).to_upper().replace("_", " ")


## A monster part's name for its body plan (a quadruped's arms are forelegs).
static func _part(id: StringName) -> String:
	var mon := GameState.monster as Monster
	return mon.stats.part_name(id) if mon and is_instance_valid(mon) and mon.stats else _pretty(id)


func _on_hit_confirmed(kind: StringName, _pos: Vector3, damage: float) -> void:
	_hit_left = HIT_TIME
	_hit_color = HIT_COLORS.get(kind, Color.WHITE) as Color
	_hit_heavy = damage >= 300.0


func _process(delta: float) -> void:
	_hit_left = maxf(_hit_left - delta, 0.0)
	_blink = fmod(_blink + delta, 1.0)
	if not _feed.is_empty():
		for k: StringName in _feed.keys():
			var e: Array = _feed[k]
			e[1] = float(e[1]) - delta
			if float(e[1]) <= 0.0:
				_feed.erase(k)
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
	queue_redraw()


func _draw() -> void:
	if mech == null or not is_instance_valid(mech) or mech.rig == null:
		return
	if GameState.flow == GameState.Flow.INTRO:
		var skip: String = "[%s] SKIP" % Bindings.key(&"skip_intro")
		_text(Vector2(size.x - 40.0 - _font.get_string_size(skip, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x, size.y - 30.0), skip, Color(HUD_COLOR, 0.7), 15)
	if boot < 1.0:
		_draw_boot()
		_draw_comms()
		return
	var cam: Camera3D = mech.rig.camera
	var center: Vector2 = size * 0.5
	draw_circle(center, 2.0, HUD_COLOR)
	var w: MechWeapons = mech.weapons
	var reticle: Vector2 = center
	if not cam.is_position_behind(w.aim_point):
		reticle = cam.unproject_position(w.aim_point)
	var px_per_rad: float = size.y * 0.5 / tan(deg_to_rad(cam.fov) * 0.5)
	var r: float = 14.0 + w.spread_deg() * deg_to_rad(1.0) * px_per_rad
	var col: Color = CRIT_COLOR if mech.weapons_locked() else HUD_COLOR
	draw_arc(reticle, r, 0.0, TAU, 40, col, 1.5, true)
	for k: int in 4:
		var d := Vector2.from_angle(k * PI * 0.5)
		draw_line(reticle + d * (r + 3.0), reticle + d * (r + 11.0), col, 2.0)
	if w.charge() > 0.0:
		draw_arc(reticle, r + 16.0, -PI * 0.5, -PI * 0.5 + TAU * w.charge(), 48, Color(0.5, 0.85, 1.0), 3.0, true)
	if _hit_left > 0.0:
		var a: float = _hit_left / HIT_TIME
		# Hit feedback without slowing time: marker, a faint flash, sound.
		draw_rect(Rect2(Vector2.ZERO, size), Color(_hit_color, (0.07 if _hit_heavy else 0.03) * a))
		var s: float = 18.0 if _hit_heavy else 12.0
		var hc := Color(_hit_color, a)
		for k: int in 4:
			var d := Vector2.from_angle(PI * 0.25 + k * PI * 0.5)
			draw_line(reticle + d * 6.0, reticle + d * (6.0 + s), hc, 3.0 if _hit_heavy else 2.0)
	_draw_target(cam)
	_draw_gauges()
	_draw_integrity()
	_draw_warnings()
	_draw_boss()
	_draw_objective()
	_draw_feed()
	_draw_compass()
	_draw_speed()
	_drawthreats(cam)
	_draw_grapple(cam)
	_draw_comms()
	_draw_supports()
	_draw_panel()


## The support deck (spec v2 10) above the weapon list: key, name, state.
func _draw_supports() -> void:
	if mech.support == null:
		return
	var deck: SupportDeck = mech.support.deck
	var n: int = deck.slots.size()
	for i: int in n:
		var key: String = Bindings.key(StringName("support_%d" % (i + 1))) if i < 4 else "-"
		_text(Vector2(size.x - 300.0, size.y - 204.0 - 24.0 * float(n - 1 - i)),
			"%s  %s  %s" % [key, deck.slots[i].def.display_name.to_upper(), deck.status(i)],
			HUD_COLOR if deck.ready(i) else Color(HUD_COLOR, 0.45), 14)


## Panel mode: the hand cursor over the console and the control under it
## with its hotkey.
func _draw_panel() -> void:
	var c: Cockpit = mech.cockpit
	if not c.panel_active:
		return
	var p: Vector2 = c.cursor * size
	var skin := Color(0.82, 0.78, 0.7)
	draw_rect(Rect2(p + Vector2(-6.0, 9.0), Vector2(17.0, 15.0)), skin)
	draw_rect(Rect2(p + Vector2(-2.0, 0.0), Vector2(5.0, 10.0)), skin)
	draw_circle(p, 2.0, HUD_COLOR)
	if c.hover:
		var key: String = Bindings.key(c.hover.action)
		var t: String = "%s  BROKEN, USE [%s]" % [c.hover.title, key] if c.hover.broken else "%s  [%s]" % [c.hover.title, key]
		_text(p + Vector2(20.0, 4.0), t, WARN_COLOR if c.hover.broken else HUD_COLOR, 15)


func _draw_boot() -> void:
	var shown: int = mini(int(boot * float(BOOT_LINES.size() + 1)), BOOT_LINES.size())
	var pos := Vector2(size.x * 0.5 - 220.0, size.y * 0.3)
	for i: int in shown:
		_text(pos + Vector2(0.0, i * 26.0), BOOT_LINES[i], HUD_COLOR, 18)
	if shown < BOOT_LINES.size() and _blink < 0.5:
		_text(pos + Vector2(0.0, shown * 26.0), "_", HUD_COLOR, 18)


## Grapple / finisher prompt; the struggle and charge bars; lock brackets
## closing on the core during the finisher.
func _draw_grapple(cam: Camera3D) -> void:
	var g: MechGrapple = mech.grapple
	var y: float = size.y * 0.66
	var line: String = ""
	var col: Color = WARN_COLOR
	var bar := Vector2(size.x * 0.5 - 150.0, y + 14.0)
	if g.state == MechGrapple.State.GRAPPLE:
		line = "ALTERNATE [%s] [%s]  TEAR %s" % [Bindings.key(&"melee"), Bindings.key(&"alt_fire_left"), _part(g.part)]
		_bar(bar, "TEAR", g.progress, CRIT_COLOR, "%.1f s" % g.time_left(), 240.0, 18.0)
	elif g.state == MechGrapple.State.FINISHER:
		col = CRIT_COLOR
		line = "LOCKING CORE" if g.lock_progress() < 1.0 else ("BUNKER CHARGING" if g.charge() < 1.0 else "IMPACT")
		_bar(bar, "CHARGE", g.charge(), CRIT_COLOR, "", 240.0, 18.0)
		var mon: Monster = GameState.monster as Monster
		var core: Node3D = mon.part_node(&"core") if mon else null
		if core and not cam.is_position_behind(core.global_position):
			var p: Vector2 = cam.unproject_position(core.global_position)
			var half: float = lerpf(160.0, 40.0, g.lock_progress())
			draw_rect(Rect2(p - Vector2(half, half), Vector2(half, half) * 2.0), CRIT_COLOR, false, 3.0)
	elif not mech.prompt.is_empty():
		line = "[%s] %s" % [Bindings.key(mech.prompt["action"] as StringName), mech.prompt["text"]]
		col = WARN_COLOR if _blink < 0.5 else HUD_COLOR
	if line != "":
		var w: float = _font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, 24).x
		_text(Vector2((size.x - w) * 0.5, y), line, col, 24)


func _draw_target(cam: Camera3D) -> void:
	var t: Node3D = mech.target_node
	if t == null or not is_instance_valid(t) or cam.is_position_behind(t.global_position):
		return
	var p: Vector2 = cam.unproject_position(t.global_position)
	var dist: float = cam.global_position.distance_to(t.global_position)
	var half: float = clampf(2600.0 / maxf(dist, 1.0), 14.0, 80.0)
	var lock: LockOn = mech.weapons.lock
	var col: Color = CRIT_COLOR if lock.is_locked() else WARN_COLOR
	for k: int in 4:
		var sx: float = -1.0 if k % 2 == 0 else 1.0
		var sy: float = -1.0 if k < 2 else 1.0
		var c := p + Vector2(sx, sy) * half
		draw_line(c, c - Vector2(sx * half * 0.4, 0.0), col, 2.0)
		draw_line(c, c - Vector2(0.0, sy * half * 0.4), col, 2.0)
	if lock.progress > 0.0:
		draw_arc(p, half * 0.7, -PI * 0.5, -PI * 0.5 + TAU * lock.progress, 40, col, 2.5, true)
	var label: String = _part(mech.target_id)
	if lock.is_locked():
		label += "  LOCK x%d" % mech.weapons.salvo
	_text(p + Vector2(-half, half + 16.0), label, col, 14)
	var mon: Monster = GameState.monster as Monster
	if mon:
		var frac: float = mon.part_health(mech.target_id)
		draw_rect(Rect2(p + Vector2(-half, half + 22.0), Vector2(half * 2.0, 4.0)), Color(0.0, 0.0, 0.0, 0.4))
		draw_rect(Rect2(p + Vector2(-half, half + 22.0), Vector2(half * 2.0 * frac, 4.0)), col)
	_text(p + Vector2(-half, -half - 6.0), "%dm" % int(dist), col, 12)
	var speed: float = mech.weapons.lead_speed()
	if _target_vel.length() > 0.5 and speed > 0.0:
		var lead: Vector3 = t.global_position + _target_vel * (dist / speed)
		if not cam.is_position_behind(lead):
			var lp: Vector2 = cam.unproject_position(lead)
			draw_polyline(PackedVector2Array([lp + Vector2(0, -7), lp + Vector2(7, 0), lp + Vector2(0, 7), lp + Vector2(-7, 0), lp + Vector2(0, -7)]), HUD_COLOR, 1.5, true)


func _draw_gauges() -> void:
	var base := Vector2(40.0, size.y - 170.0)
	var heat: HeatSystem = mech.heat
	var heat_col: Color = HUD_COLOR
	if heat.is_overheated():
		heat_col = CRIT_COLOR
	elif heat.is_warning():
		heat_col = WARN_COLOR
	_bar(base, "HEAT", heat.fraction(), heat_col, "%d%%" % int(heat.fraction() * 100.0))
	var sh: ShieldSystem = mech.shield
	var sh_text: String = "BROKEN" if sh.is_broken() else ("UP" if sh.raised else "")
	_bar(base + Vector2(0.0, 26.0), "SHIELD", sh.capacity / maxf(sh.capacity_max, 1.0), CRIT_COLOR if sh.is_broken() else HUD_COLOR, sh_text)
	_bar(base + Vector2(0.0, 52.0), "JETS", mech.jets.fuel, HUD_COLOR if mech.jets.fuel > 0.2 else WARN_COLOR, "", 100.0)
	var b: BoostSystem = mech.boost
	var dash: Vector2 = base + Vector2(180.0, 52.0)
	_text(dash + Vector2(0.0, 12.0), "DASH", HUD_COLOR, 13)
	for i: int in b.max_charges:
		var r := Rect2(dash + Vector2(44.0 + 22.0 * float(i), 0.0), Vector2(18.0, 14.0))
		var f: float = clampf(b.level() - float(i), 0.0, 1.0)
		draw_rect(r, Color(0.0, 0.0, 0.0, 0.35))
		draw_rect(Rect2(r.position, Vector2(r.size.x * f, r.size.y)), Color(HUD_COLOR, 0.8 if f >= 1.0 else 0.3))
		draw_rect(r, HUD_COLOR, false, 1.0)
	var al: Vector3 = mech.power.allocation
	var names: Array[String] = ["WPN", "SHD", "MOB"]
	for i: int in 3:
		_bar(base + Vector2(0.0, 84.0 + 20.0 * i), names[i], al[i], Color(0.6, 0.8, 1.0, 0.9), "x%.2f" % mech.power.mult(i), 160.0, 12.0)
	var w: MechWeapons = mech.weapons
	var rbase := Vector2(size.x - 300.0, size.y - 170.0)
	var y: float = 0.0
	for side: int in [MechWeapons.LEFT, MechWeapons.RIGHT]:
		var aw: ArmWeapon = w.arm(side)
		var ok: bool = mech.arm_usable(MechWeapons.arm_id(side))
		_text(rbase + Vector2(0.0, y), "%s  %s  %s" % ["L" if side < 0 else "R", _pretty(aw.stats.id), aw.status() if ok else "OFFLINE"],
			HUD_COLOR if ok else CRIT_COLOR, 15)
		y += 24.0
	_text(rbase + Vector2(0.0, y), "MISSILES  %d / %d" % [int(w.ammo), w.missiles.ammo_max], HUD_COLOR if w.ammo >= 1.0 else CRIT_COLOR, 15)
	y += 24.0
	if w.arms.bunker:
		_text(rbase + Vector2(0.0, y), "BUNKER  %s" % ("READY" if w.arms.bunker_ready() else "CYCLING"), HUD_COLOR, 15)
		y += 24.0
	var od: Overdrive = mech.overdrive
	var od_text: String = "READY"
	match od.state:
		Overdrive.State.ACTIVE:
			od_text = "ACTIVE %.1fs" % od.left
		Overdrive.State.MELTDOWN:
			od_text = "MELTDOWN"
		Overdrive.State.COOLDOWN:
			od_text = "%d%%" % int(od.gauge() * 100.0)
	_text(rbase + Vector2(0.0, y), "OVERDRIVE  " + od_text, WARN_COLOR if od.state != Overdrive.State.READY else HUD_COLOR, 15)


## Component list with HP bars above the gauges, the structure bar, repair
## charges, and the repair menu or progress.
func _draw_integrity() -> void:
	var it: MechIntegrity = mech.integrity
	var n: int = it.ids.size()
	var base := Vector2(40.0, size.y - 190.0 - 18.0 * float(n + 2))
	var s_frac: float = it.structure / maxf(mech.stats.structure_max, 1.0)
	_bar(base, "STRUCT", s_frac, _health_color(s_frac, false), "%d%%" % int(s_frac * 100.0), 160.0, 12.0)
	_text(base + Vector2(270.0, 11.0), "REPAIR x%d" % it.charges, HUD_COLOR if it.charges > 0 else CRIT_COLOR, 13)
	for i: int in n:
		var c: StringName = it.ids[i]
		var f: float = it.fraction(c)
		var y: float = 22.0 + 18.0 * float(i)
		var col: Color = _health_color(f, it.destroyed(c))
		var sel: bool = it.menu_open and it.menu_index == i
		if sel:
			draw_rect(Rect2(base + Vector2(-6.0, y - 2.0), Vector2(330.0, 16.0)), Color(HUD_COLOR, 0.18))
		_text(base + Vector2(0.0, y + 10.0), ("> " if sel else "") + _pretty(c), col, 12)
		var r := Rect2(base + Vector2(96.0, y), Vector2(120.0, 10.0))
		var cap_x: float = r.position.x + r.size.x * mech.stats.repair_cap
		draw_rect(r, Color(0.0, 0.0, 0.0, 0.35))
		draw_rect(Rect2(r.position, Vector2(r.size.x * f, r.size.y)), Color(col, 0.75))
		draw_line(Vector2(cap_x, r.position.y - 1.0), Vector2(cap_x, r.end.y + 1.0), Color(1.0, 1.0, 1.0, 0.35), 1.0)
		var note: String = "DESTROYED" if it.destroyed(c) else "%d%%" % int(f * 100.0)
		if it.burns.has(c):
			note += " ACID"
		if it.repairing == c:
			note = "REPAIR %.1fs" % it.repair_left
		_text(r.position + Vector2(r.size.x + 8.0, 10.0), note, col, 12)
	if it.menu_open:
		var cancel_sel: bool = it.menu_index >= n
		_text(base + Vector2(0.0, 32.0 + 18.0 * float(n)), ("> " if cancel_sel else "") + "CANCEL", HUD_COLOR, 12)
		_text(base + Vector2(0.0, -10.0), "REPAIR: %s SELECT, %s CONFIRM" % [Bindings.key(&"cycle_target"), Bindings.key(&"repair")], WARN_COLOR, 13)
	elif it.repairing != &"":
		var t: float = 1.0 - it.repair_left / maxf(mech.stats.repair_duration, 0.01)
		_bar(base + Vector2(0.0, -24.0), "REPAIR", t, WARN_COLOR, _pretty(it.repairing), 160.0, 10.0)


func _health_color(f: float, dead: bool) -> Color:
	if dead or f <= 0.0:
		return CRIT_COLOR
	return WARN_COLOR if f < mech.stats.damaged_threshold else HUD_COLOR


## Most urgent damage warning (reactor and cockpit first), or "".
func _damage_warning() -> String:
	var it: MechIntegrity = mech.integrity
	if it.reactor_exposed():
		return "REACTOR EXPOSED"
	if it.damaged(&"reactor"):
		return "REACTOR DAMAGED - POWER LOSS"
	if it.damaged(&"cockpit"):
		return "COCKPIT BREACH - PILOT AT RISK"
	if it.structure < mech.stats.structure_max * 0.25:
		return "STRUCTURE CRITICAL"
	if it.destroyed(&"legs"):
		return "LEGS DESTROYED - BOOST OFFLINE"
	if it.destroyed(&"sensors"):
		return "SENSORS DESTROYED - NO LOCK"
	return ""


func _draw_warnings() -> void:
	if mech.destroyed:
		var big: String = "MECH DESTROYED"
		var sub: String = {&"reactor": "REACTOR BREACH", &"cockpit": "COCKPIT BREACH", &"structure": "STRUCTURAL FAILURE"}.get(mech.integrity.loss_reason(), "") as String
		var bw: float = _font.get_string_size(big, HORIZONTAL_ALIGNMENT_LEFT, -1, 40).x
		var sw: float = _font.get_string_size(sub, HORIZONTAL_ALIGNMENT_LEFT, -1, 22).x
		_text(Vector2((size.x - bw) * 0.5, size.y * 0.42), big, CRIT_COLOR, 40)
		_text(Vector2((size.x - sw) * 0.5, size.y * 0.42 + 36.0), sub, CRIT_COLOR, 22)
		return
	var dmg: String = _damage_warning()
	if dmg != "" and _blink < 0.7:
		var dw: float = _font.get_string_size(dmg, HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x
		_text(Vector2((size.x - dw) * 0.5, size.y * 0.3 + 28.0), dmg, CRIT_COLOR, 18)
	if mech.held_by:
		var grab_msg: String = "GRABBED - MASH BOOST TO BREAK FREE"
		var gw: float = _font.get_string_size(grab_msg, HORIZONTAL_ALIGNMENT_LEFT, -1, 24).x
		_text(Vector2((size.x - gw) * 0.5, size.y * 0.62), grab_msg, CRIT_COLOR, 24)
		_bar(Vector2(size.x * 0.5 - 170.0, size.y * 0.62 + 14.0), "BREAK", mech.struggle, CRIT_COLOR, "", 240.0, 18.0)
	var msg: String = ""
	var col: Color = WARN_COLOR
	if mech.heat.is_overheated():
		msg = "OVERHEAT - SYSTEMS OFFLINE %.1f" % mech.heat.overheat_left
		col = CRIT_COLOR
	elif mech.venting:
		msg = "VENTING"
	elif mech.heat.is_warning():
		msg = "HEAT WARNING"
	if msg != "" and (_blink < 0.6 or mech.venting):
		var fs: int = 22
		var width: float = _font.get_string_size(msg, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		_text(Vector2((size.x - width) * 0.5, size.y * 0.3), msg, col, fs)


func _draw_boss() -> void:
	var mon: Monster = GameState.monster as Monster
	if mon == null:
		return
	var w: float = minf(680.0, size.x * 0.5)
	var r := Rect2((size.x - w) * 0.5, 40.0, w, 12.0)
	_text(r.position + Vector2(0.0, -8.0), GameInfo.monster_name(), BOSS_COLOR, 16)
	var phase_text: String = "PHASE %d" % GameState.phase
	_text(r.position + Vector2(w - _font.get_string_size(phase_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x, -8.0), phase_text, BOSS_COLOR, 14)
	draw_rect(r, Color(0.0, 0.0, 0.0, 0.45))
	draw_rect(Rect2(r.position, Vector2(w * mon.overall_health(), r.size.y)), BOSS_COLOR)
	for t: float in mon.stats.phase_thresholds:
		var x: float = r.position.x + w * t
		draw_line(Vector2(x, r.position.y - 3.0), Vector2(x, r.end.y + 3.0), Color(1.0, 1.0, 1.0, 0.8), 2.0)
	draw_rect(r, BOSS_COLOR, false, 1.0)
	var adapt: String = adapt_text(mon.model.adaptation)
	if adapt != "":
		var aw: float = _font.get_string_size(adapt, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
		_text(Vector2(r.end.x - aw, r.end.y + 16.0), adapt, WARN_COLOR if adapt.ends_with("100%") else BOSS_COLOR, 13)
	if mon.model.is_down():
		var state: String = "COLLAPSED" if mon.model.is_collapsed() else "STAGGERED"
		_text(Vector2(size.x * 0.5 - 40.0, r.end.y + 20.0), state, WARN_COLOR, 15)


## A run mission's objective and bonus (spec v2 5.4), top left under the
## phase objective.
func _draw_objective() -> void:
	var m: MissionTracker = GameState.mission
	if m == null:
		return
	var o: MissionObjective = m.objective
	var danger: bool = o.distance < o.def.radius or (o.def.kind == MissionDef.Kind.DEFEND and o.site_hp < o.def.site_hp)
	_text(Vector2(40.0, 86.0), o.status(), WARN_COLOR if danger and _blink < 0.6 else HUD_COLOR, 18)
	if m.bonus != &"":
		_text(Vector2(40.0, 106.0), "BONUS: " + MissionObjective.bonus_text(m.bonus).to_upper(), Color(HUD_COLOR, 0.7), 13)


## The adaptation meter (spec v2 11.7): the most-resisted category and its
## level, "" while nothing is adapting.
static func adapt_text(a: MonsterAdaptation) -> String:
	var c: int = a.top()
	var level: float = a.level(c)
	return "ADAPTING: %s %d%%" % [MonsterAdaptation.NAMES[c], roundi(level * 100.0)] if level >= 0.01 else ""


func _draw_feed() -> void:
	if mech.destroyed:
		return
	var y: float = size.y * 0.36
	for k: StringName in _feed:
		var e: Array = _feed[k]
		var text: String = e[0]
		var a: float = clampf(float(e[1]) / 0.5, 0.0, 1.0)
		var fs: int = 20
		var width: float = _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		_text(Vector2((size.x - width) * 0.5, y), text, Color(e[2] as Color, a), fs)
		y += 28.0


## Heading strip under the boss bar (0 = north = -z), with the monster's
## bearing.
## Speed readout (spec v2 7.2): the mech's real ground speed.
func speed_kmh() -> int:
	return roundi(mech.ground_speed() * 3.6)


func _draw_speed() -> void:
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
	_text(Vector2(size.x * 0.5 - w * 0.5, 126.0), line, HUD_COLOR, 20)
	if mode != "":
		_text(Vector2(size.x * 0.5 + w * 0.5 + 10.0, 126.0), mode, WARN_COLOR, 13)


func _draw_compass() -> void:
	var w: float = 420.0
	var cx: float = size.x * 0.5
	var y: float = 92.0
	var heading: float = fposmod(-rad_to_deg(mech.torso_world_yaw()), 360.0)
	var px: float = w / COMPASS_SPAN
	draw_line(Vector2(cx - w * 0.5, y), Vector2(cx + w * 0.5, y), Color(HUD_COLOR, 0.4), 1.0)
	var start: int = int(floor((heading - COMPASS_SPAN * 0.5) / 15.0)) * 15
	for deg: int in range(start, int(heading + COMPASS_SPAN * 0.5) + 15, 15):
		var x: float = cx + (float(deg) - heading) * px
		if absf(x - cx) > w * 0.5:
			continue
		var d: int = posmod(deg, 360)
		var major: bool = d % 45 == 0
		draw_line(Vector2(x, y), Vector2(x, y + (10.0 if major else 5.0)), HUD_COLOR, 1.5)
		if major:
			var label: String = {0: "N", 45: "NE", 90: "E", 135: "SE", 180: "S", 225: "SW", 270: "W", 315: "NW"}[d]
			_text(Vector2(x - 5.0 * label.length(), y + 26.0), label, HUD_COLOR, 13)
	draw_line(Vector2(cx, y - 6.0), Vector2(cx, y + 12.0), HUD_COLOR, 2.0)
	var mon: Node3D = GameState.monster
	if mon and is_instance_valid(mon):
		var rel: Vector3 = mon.global_position - mech.global_position
		var off: float = wrapf(rad_to_deg(atan2(rel.x, -rel.z)) - heading, -180.0, 180.0)
		var mx: float = cx + clampf(off, -COMPASS_SPAN * 0.5, COMPASS_SPAN * 0.5) * px
		draw_colored_polygon(PackedVector2Array([Vector2(mx, y - 2.0), Vector2(mx - 6.0, y - 12.0), Vector2(mx + 6.0, y - 12.0)]), BOSS_COLOR)


## Incoming attacks: arrows on a ring round the centre, pointing where the
## telegraph came from.
func _drawthreats(cam: Camera3D) -> void:
	var c: Vector2 = size * 0.5
	var fwd: Vector3 = -cam.global_basis.z
	fwd.y = 0.0
	for t: Array in threats:
		var rel: Vector3 = (t[0] as Vector3) - cam.global_position
		rel.y = 0.0
		if rel.length_squared() < 1.0 or fwd.length_squared() < 0.0001:
			continue
		var ang: float = -fwd.signed_angle_to(rel, Vector3.UP)
		var dir := Vector2(sin(ang), -cos(ang))
		var a: float = clampf(float(t[2]) / 0.4, 0.0, 1.0)
		var col := Color(CRIT_COLOR, a if _blink < 0.8 else a * 0.4)
		var tip: Vector2 = c + dir * 170.0
		var side := Vector2(-dir.y, dir.x)
		draw_colored_polygon(PackedVector2Array([tip, tip - dir * 22.0 + side * 14.0, tip - dir * 22.0 - side * 14.0]), col)
		var label: String = _pretty(t[1] as StringName)
		var lw: float = _font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
		_text(c + dir * 140.0 - Vector2(lw * 0.5, -4.0), label, col, 13)


func _draw_comms() -> void:
	if objective != "":
		_text(Vector2(40.0, 40.0), "OBJECTIVE", Color(HUD_COLOR, 0.6), 12)
		_text(Vector2(40.0, 58.0), objective, HUD_COLOR, 15)
	var line: String = comms_text()
	if line == "":
		return
	var fs: int = 18
	var tw: float = _font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var pos := Vector2((size.x - tw) * 0.5, size.y * 0.74)
	draw_rect(Rect2(pos + Vector2(-12.0, -22.0), Vector2(tw + 24.0, 32.0)), Color(0.0, 0.0, 0.0, 0.55))
	_text(pos, line, Color(0.85, 0.95, 1.0), fs)


func _bar(pos: Vector2, label: String, frac: float, col: Color, suffix: String, width: float = 220.0, height: float = 14.0) -> void:
	_text(pos + Vector2(0.0, height - 2.0), label, col, 13)
	var r := Rect2(pos + Vector2(60.0, 0.0), Vector2(width, height))
	draw_rect(r, Color(0.0, 0.0, 0.0, 0.35))
	draw_rect(Rect2(r.position, Vector2(width * clampf(frac, 0.0, 1.0), height)), Color(col, 0.75))
	draw_rect(r, col, false, 1.0)
	if suffix != "":
		_text(r.position + Vector2(width + 8.0, height - 2.0), suffix, col, 13)


func _text(pos: Vector2, s: String, col: Color, fs: int) -> void:
	draw_string_outline(_font, pos, s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 3, Color(0.0, 0.0, 0.0, 0.6))
	draw_string(_font, pos, s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)
