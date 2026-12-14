class_name CockpitScreen
extends Control
## One diegetic console screen (spec 7.2), drawn into a SubViewport that the
## Cockpit maps onto a quad: the damage schematic, the radar, the monster
## status or power / heat. `data` is gathered from the live game every frame
## and is all `_draw()` uses, so scenarios can read what is on screen. An
## EMP turns every screen to static; the radar gets noisy with sensor
## damage and goes blank when they are destroyed.

enum Kind { SCHEMATIC, RADAR, MONSTER, POWER }

const SIZE := Vector2i(320, 200)
## Console refresh rate: the screens gather and redraw (and their viewports
## render) this often, staggered, rather than every frame.
const REFRESH_HZ: float = 20.0
const BG := Color(0.015, 0.04, 0.035)
const FG := Color(0.55, 1.0, 0.75)
const DIM := Color(0.55, 1.0, 0.75, 0.35)
const WARN := Color(1.0, 0.7, 0.2)
const CRIT := Color(1.0, 0.25, 0.2)
const RADAR_RANGE: float = 320.0
const TITLES: Array[String] = ["STRUCTURE", "TACTICAL", "TARGET", "POWER"]
## Schematic layout: component -> rect in a 320x200 screen.
const BLOCKS: Dictionary = {
	&"sensors": Rect2(146, 28, 28, 14), &"cockpit": Rect2(136, 44, 48, 24),
	&"torso": Rect2(120, 70, 80, 52), &"reactor": Rect2(148, 86, 24, 22),
	&"left_arm": Rect2(84, 72, 32, 58), &"right_arm": Rect2(204, 72, 32, 58),
	&"legs": Rect2(128, 126, 64, 56),
}
const MONSTER_ROWS: Array[StringName] = [&"head", &"jaw", &"left_arm", &"right_arm", &"tail", &"left_leg", &"right_leg"]

var kind: int = Kind.SCHEMATIC
var mech: Mech = null
var data: Dictionary = {}
var _emp_left: float = 0.0
var _refresh: float = 0.0
var _font: Font = null
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_font = ThemeDB.fallback_font
	size = Vector2(SIZE)
	_refresh = float(kind) * 0.25 / REFRESH_HZ  # the four screens take turns
	Events.emp_hit.connect(func(d: float) -> void: _emp_left = maxf(_emp_left, d))


func _process(delta: float) -> void:
	_emp_left = maxf(_emp_left - delta, 0.0)
	_refresh -= delta
	if mech == null or not is_instance_valid(mech) or _refresh > 0.0:
		return
	_refresh = maxf(_refresh, -0.05) + 1.0 / REFRESH_HZ
	match kind:
		Kind.SCHEMATIC:
			data = _schematic()
		Kind.RADAR:
			data = _radar()
		Kind.MONSTER:
			data = _monster()
		Kind.POWER:
			data = _power()
	queue_redraw()
	var vp := get_parent() as SubViewport
	if vp:
		vp.render_target_update_mode = SubViewport.UPDATE_ONCE


func emp_active() -> bool:
	return _emp_left > 0.0


# --- gather -------------------------------------------------------------------------

func _schematic() -> Dictionary:
	var it: MechIntegrity = mech.integrity
	var parts: Dictionary = {}
	for c: StringName in it.ids:
		parts[c] = 0.0 if it.destroyed(c) else it.fraction(c)
	return {"parts": parts, "structure": it.structure / maxf(mech.stats.structure_max, 1.0),
		"repairing": it.repairing, "charges": it.charges, "damaged": mech.stats.damaged_threshold}


## Positions in metres, mech at the origin, torso forward up the screen.
func _radar() -> Dictionary:
	var yaw: float = mech.torso_world_yaw()
	var origin: Vector3 = mech.global_position
	var d: Dictionary = {"noise": mech.integrity.hud_degradation(), "blank": not mech.integrity.lock_enabled(),
		"monster": null, "buildings": [], "hazards": [], "fires": [], "mark": null}
	if mech.support and mech.support.mark.is_finite():
		d["mark"] = _local(mech.support.mark, origin, yaw)
	var mon: Node3D = GameState.monster
	if mon and is_instance_valid(mon):
		d["monster"] = _local(mon.global_position, origin, yaw)
		d["monster_fwd"] = _local(mon.global_position - mon.global_basis.z * 30.0, origin, yaw)
	var city := GameState.city as City
	if city:
		for b: Building in city.buildings:
			if b.grid.alive_count == 0:
				continue
			var h: Vector2 = b.footprint_size() * 0.5
			var poly := PackedVector2Array()
			for corner: Vector2 in [Vector2(-h.x, -h.y), Vector2(h.x, -h.y), Vector2(h.x, h.y), Vector2(-h.x, h.y)]:
				poly.append(_local(b.to_global(Vector3(corner.x, 0.0, corner.y)), origin, yaw))
			d["buildings"].append([poly, b.destroyed])
		for p: Prop in city.props:
			if not p.broken and p.stats.break_mode == PropStats.Break.EXPLODE:
				d["hazards"].append([_local(p.global_position, origin, yaw), p.stats.blast_type == DamageInfo.Type.SHOCK])
		for f: Fire in city.fires():
			d["fires"].append(_local(f.global_position, origin, yaw))
	return d


## The inverse of the radar's drawing: a screen pixel back to the world.
static func radar_world(px: Vector2, origin: Vector3, yaw: float) -> Vector3:
	var s := Vector2(SIZE)
	var v: Vector2 = (px - Vector2(s.x * 0.5, s.y * 0.55)) / (s.y * 0.5 / RADAR_RANGE)
	return origin + Vector3(v.x * cos(yaw) + v.y * sin(yaw), 0.0, -v.x * sin(yaw) + v.y * cos(yaw))


static func _local(world: Vector3, origin: Vector3, yaw: float) -> Vector2:
	var rel: Vector3 = world - origin
	return Vector2(rel.x * cos(yaw) - rel.z * sin(yaw), rel.x * sin(yaw) + rel.z * cos(yaw))


func _monster() -> Dictionary:
	var mon := GameState.monster as Monster
	if mon == null or not is_instance_valid(mon):
		return {"rows": [], "state": "NO TARGET", "health": 0.0, "phase": GameState.phase, "adapt": ""}
	var m: MonsterDamageModel = mon.model
	var rows: Array = []
	for id: StringName in MONSTER_ROWS:
		if not m.parts.has(id):
			continue
		var f: float = m.fraction(id)
		var note: String = "OK"
		if bool(m.severed[id]):
			note = "SEVERED"
		elif bool(m.broken[id]):
			note = "BROKEN"
		elif f < 0.5:
			note = "DAMAGED"
		rows.append([String(id).to_upper().replace("_", " "), f, note])
	rows.append(["PLATES", 1.0 - float(m.broken_plates()) / 4.0, "%d/4 OFF" % m.broken_plates()])
	rows.append(["CORE", m.fraction(&"core"), "EXPOSED" if m.core_exposed() else "SHIELDED"])
	var state: String = "COLLAPSED" if m.is_collapsed() else ("STAGGERED" if m.is_staggered() else "HOSTILE")
	var brain: MonsterBrain = mon.ai.brain
	if brain.current and (brain.state == MonsterBrain.State.TELEGRAPH or brain.state == MonsterBrain.State.ATTACK):
		state = String(brain.current.id).to_upper().replace("_", " ") + "!"
	return {"rows": rows, "state": state, "health": mon.overall_health(), "phase": GameState.phase,
		"adapt": HudCanvas.adapt_text(m.adaptation)}


func _power() -> Dictionary:
	var w: MechWeapons = mech.weapons
	return {"alloc": mech.power.allocation, "mult": Vector3(mech.power.mult(0), mech.power.mult(1), mech.power.mult(2)),
		"heat": mech.heat.fraction(), "overheated": mech.heat.is_overheated(), "warning": mech.heat.is_warning(),
		"boost": mech.boost.level() / maxf(float(mech.boost.max_charges), 1.0), "ammo": int(w.ammo), "ammo_max": w.missiles.ammo_max,
		"weight": mech.stats.loadout_weight, "capacity": mech.stats.weight_capacity,
		"class": StatResolver.WeightClass.keys()[mech.stats.weight_class], "draw": mech.stats.power_draw, "output": mech.stats.reactor_output}


# --- draw ---------------------------------------------------------------------------

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), BG)
	if _emp_left > 0.0:
		_static(1.0)
		_text(Vector2(96, 108), "SIGNAL LOST", CRIT, 22)
		return
	_text(Vector2(8, 18), TITLES[kind], DIM, 14)
	if data.is_empty():
		return
	match kind:
		Kind.SCHEMATIC:
			_draw_schematic()
		Kind.RADAR:
			_draw_radar()
		Kind.MONSTER:
			_draw_monster()
		Kind.POWER:
			_draw_power()
	draw_rect(Rect2(Vector2.ZERO, size), DIM, false, 2.0)


func _col(f: float, threshold: float = 0.5) -> Color:
	if f <= 0.0:
		return CRIT
	return WARN if f < threshold else FG


func _draw_schematic() -> void:
	var parts: Dictionary = data["parts"]
	for c: StringName in BLOCKS:
		if not parts.has(c):
			continue
		var f: float = parts[c]
		var r: Rect2 = BLOCKS[c]
		var col: Color = _col(f, float(data["damaged"]))
		draw_rect(r, Color(col, 0.25 + 0.5 * f))
		draw_rect(r, col, false, 2.0)
		if data["repairing"] == c:
			draw_rect(r.grow(3.0), WARN, false, 1.5)
	var s: float = data["structure"]
	_bar(Rect2(250, 40, 14, 140), s, _col(s, 0.25), true)
	_text(Vector2(240, 194), "STR", DIM, 12)
	_text(Vector2(8, 192), "REPAIR x%d" % int(data["charges"]), FG if int(data["charges"]) > 0 else CRIT, 14)


func _draw_radar() -> void:
	if bool(data["blank"]):
		_static(0.35)
		_text(Vector2(100, 108), "NO RADAR", CRIT, 20)
		return
	var c := Vector2(size.x * 0.5, size.y * 0.55)
	var k: float = (size.y * 0.5) / RADAR_RANGE
	var noise: float = data["noise"]
	for r: float in [0.33, 0.66, 1.0]:
		draw_arc(c, RADAR_RANGE * r * k, 0.0, TAU, 40, DIM, 1.0)
	for b: Array in data["buildings"]:
		var poly := PackedVector2Array()
		for p: Vector2 in b[0] as PackedVector2Array:
			poly.append(c + p * k)
		poly.append(poly[0])
		draw_polyline(poly, Color(FG, 0.2) if bool(b[1]) else Color(FG, 0.55), 1.0)
	for h: Array in data["hazards"]:
		var hp: Vector2 = c + (h[0] as Vector2) * k
		draw_colored_polygon(PackedVector2Array([hp + Vector2(0, -4), hp + Vector2(4, 3), hp + Vector2(-4, 3)]),
			Color(0.4, 0.7, 1.0) if bool(h[1]) else WARN)
	for f: Vector2 in data["fires"]:
		draw_circle(c + f * k, 2.5, Color(1.0, 0.45, 0.1))
	draw_colored_polygon(PackedVector2Array([c + Vector2(0, -7), c + Vector2(5, 5), c + Vector2(-5, 5)]), FG)
	if data["mark"] != null:
		var mk: Vector2 = c + (data["mark"] as Vector2) * k
		draw_line(mk - Vector2(5, 5), mk + Vector2(5, 5), WARN, 2.0)
		draw_line(mk - Vector2(5, -5), mk + Vector2(5, -5), WARN, 2.0)
	if data["monster"] != null:
		var jitter := Vector2(_rng.randf_range(-1.0, 1.0), _rng.randf_range(-1.0, 1.0)) * noise * 30.0
		var mp: Vector2 = c + ((data["monster"] as Vector2) + jitter) * k
		var edge: float = minf(size.x, size.y) * 0.5 - 6.0
		if mp.distance_to(c) > edge:
			mp = c + (mp - c).normalized() * edge
		draw_circle(mp, 6.0, CRIT)
		draw_line(mp, c + (data["monster_fwd"] as Vector2) * k, CRIT, 2.0)
	if noise > 0.0:
		_static(noise * 0.5)


func _draw_monster() -> void:
	_text(Vector2(110, 18), "PHASE %d" % int(data["phase"]), CRIT, 14)
	_text(Vector2(200, 18), str(data["state"]), WARN if str(data["state"]) != "HOSTILE" else DIM, 14)
	var y: float = 34.0
	for row: Array in data["rows"]:
		var f: float = row[1]
		var note: String = row[2]
		var col: Color = CRIT if note == "SEVERED" or note == "EXPOSED" else (WARN if note != "OK" and note != "SHIELDED" else FG)
		_text(Vector2(8, y + 11.0), row[0] as String, col, 13)
		_bar(Rect2(88, y + 2.0, 120, 9), f, col, false)
		_text(Vector2(216, y + 11.0), note, col, 13)
		y += 16.0
	_text(Vector2(8, 194), str(data["adapt"]), WARN, 13)


func _draw_power() -> void:
	var al: Vector3 = data["alloc"]
	var mult: Vector3 = data["mult"]
	var names: Array[String] = ["WPN", "SHD", "MOB"]
	for i: int in 3:
		var x: float = 16.0 + 40.0 * float(i)
		_bar(Rect2(x, 40, 22, 120), al[i], Color(0.6, 0.8, 1.0), true)
		_text(Vector2(x - 2.0, 176), names[i], DIM, 12)
		_text(Vector2(x - 4.0, 192), "%.1f" % mult[i], FG, 12)
	var heat: float = data["heat"]
	var hc: Color = CRIT if bool(data["overheated"]) else (WARN if bool(data["warning"]) else FG)
	_bar(Rect2(150, 40, 26, 120), heat, hc, true)
	_text(Vector2(146, 176), "HEAT", hc, 12)
	_bar(Rect2(200, 40, 16, 120), data["boost"], FG, true)
	_text(Vector2(192, 176), "DSH", DIM, 12)
	var ammo: int = data["ammo"]
	_text(Vector2(232, 60), "MSL", DIM, 12)
	_text(Vector2(232, 80), "%d/%d" % [ammo, int(data["ammo_max"])], FG if ammo > 0 else CRIT, 16)
	var weight: float = data["weight"]
	var over: bool = weight > float(data["capacity"])
	_text(Vector2(232, 112), "WT " + String(data["class"]).left(1), DIM, 12)
	_text(Vector2(232, 130), "%d/%dt" % [int(weight), int(data["capacity"])], CRIT if over else FG, 14)
	var used: float = data["draw"]
	_text(Vector2(232, 156), "DRAW", DIM, 12)
	_text(Vector2(232, 174), "%d/%d" % [int(used), int(data["output"])], CRIT if used > float(data["output"]) else FG, 14)


func _bar(r: Rect2, f: float, col: Color, vertical: bool) -> void:
	f = clampf(f, 0.0, 1.0)
	draw_rect(r, Color(0.0, 0.0, 0.0, 0.5))
	if vertical:
		draw_rect(Rect2(r.position.x, r.end.y - r.size.y * f, r.size.x, r.size.y * f), Color(col, 0.8))
	else:
		draw_rect(Rect2(r.position, Vector2(r.size.x * f, r.size.y)), Color(col, 0.8))
	draw_rect(r, col, false, 1.0)


func _static(amount: float) -> void:
	for i: int in int(amount * 500.0):
		var p := Vector2(_rng.randf() * size.x, _rng.randf() * size.y)
		draw_rect(Rect2(p, Vector2(2.0 + _rng.randf() * 6.0, 2.0)), Color(FG, _rng.randf() * 0.6))


func _text(pos: Vector2, s: String, col: Color, fs: int) -> void:
	draw_string(_font, pos, s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)
