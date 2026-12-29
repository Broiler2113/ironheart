class_name GlassState
extends RefCounted
## The windshield (spec 7.2, v2.5 chapter 2): what settles on it (`coats`:
## water, snow, dust, dirt, soot and what the wiper smears; `frost`; `fog` on
## the inside), what sticks to it (`film`, a GlassFilm: blood, acid, mud, oil),
## what stays until the Repair Bay (cracks, acid's etching, scratches) and what
## gets it off: the wipers, the washer and the heating. The Cockpit feeds it and
## hands it to the glass shader, which reckons `amount` for every pixel.

signal warned(what: StringName)  ## frost, washer_empty, acid_etching, wiper_worn, wiper_broken

enum Coat { WATER, SNOW, DUST, DIRT, SOOT, SMEAR }
enum Dial { OFF, INTERMITTENT, LOW, HIGH }
enum Heating { OFF, LOW, HIGH }

const COATS: Array[StringName] = [&"water", &"snow", &"dust", &"dirt", &"soot", &"smear"]
const MAX_CRACKS: int = 8
const MAX_ETCHES: int = 12
## An impact this close (UV) to a crack grows that crack.
const MERGE_DIST: float = 0.08
const WIPE_TIME: float = 0.9
## The dial: seconds a sweep takes there and back, and the rest after it.
const SWEEP: Array[float] = [WIPE_TIME, WIPE_TIME, 1.3, 0.75]
const REST: Array[float] = [0.0, 4.0, 0.5, 0.0]
const TANK: int = 30  ## sprays
const RINSE: int = 2  ## sweeps the washer sprays for
## The heating: its share of the reactor's power and the heat it adds (a second).
const DRAW: Array[float] = [0.0, 0.05, 0.12]
const WARMS: Array[float] = [0.0, 0.8, 2.0]
const WEB: float = 0.9  ## s a blow stays white in the glass
const MOST_HIDDEN: float = 0.65  ## of the view, by all that is no crack (spec max_world_obscuration)
const ETCH_AFTER: float = 6.0  ## s acid may lie there
const ETCH_GROWS: float = 0.09  ## a second
## The rubber: grit and ice wear it, below WORN it leaves streaks, at 0 it hangs.
const WORN: float = 0.5
const GRIT: float = 0.012
const ICE: float = 0.03
const HANDS_OFF: float = 8.0  ## s the automatic care leaves the controls alone once the pilot has used them
## What sticks to the glass, as Events.glass_splatter names it.
const STICKS: Dictionary[StringName, GlassFilm.Fluid] = {&"blood": GlassFilm.Fluid.BLOOD, &"acid": GlassFilm.Fluid.ACID,
	&"dirt": GlassFilm.Fluid.MUD, &"oil": GlassFilm.Fluid.OIL}

static var _defs: Dictionary[StringName, GlassConditionDef] = {}

var web := Vector4.ZERO  ## the last hit's stress in the glass: uv.x, uv.y, size, pane
var web_left: float = 0.0  ## 1..0, and gone
var cracks: Array[Vector4] = []  ## uv.x, uv.y, size 0..1, the pane + a seed 0..1
var etches: Array[Vector4] = []  ## the same
var scratches: float = 0.0
var blood: float:  ## the share of the glass under it, 1: as much as it takes
	get: return clampf(film.covered() / GlassFilm.MOST, 0.0, 1.0)
var acid: float:
	get: return film.covered(-1, GlassFilm.Fluid.ACID)
## Of each Coat: x where no blade comes, y where it will come next, z behind it.
var coats := PackedVector3Array([Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO])
var wet: float:
	get: return coats[Coat.WATER].y
var dirt: float:
	get: return coats[Coat.DIRT].y
var dust: float:
	get: return coats[Coat.DUST].y
var frost: float = 0.0
var fog: float = 0.0
var film: GlassFilm = null
var dial: int = Dial.OFF
var heating: int = Heating.OFF
var sprays: int = TANK
var rubber: float = 1.0
var wipe: float = -1.0  ## sweep progress 0..1 while wiping, -1 idle
var washer: bool = false  ## it sprays: this sweep takes nearly everything
var auto: float = 0.0  ## s between two looks of the automatic care, 0: the pilot does it
var _rinse: int = 0
var _rest: float = 0.0
var _look: float = 0.0
var _hands: float = 0.0
var _etch_wait: float = 0.0
var _time: float = WIPE_TIME
var _rng := RandomNumberGenerator.new()


static func def(id: StringName) -> GlassConditionDef:
	if not _defs.has(id):
		_defs[id] = load("res://data/mech/glass/%s.tres" % id) as GlassConditionDef
	return _defs[id]


func _init(p_seed: int = 1) -> void:
	_rng.seed = p_seed
	film = GlassFilm.new(p_seed)
	film.use([Vector2(4.8, 1.9)], false)  # until the Cockpit has built its panes


# --- what harms it ------------------------------------------------------------------

## A hit on the cockpit or a damaged torso. Near an existing crack (or with
## no room left, on the smallest one) the crack grows instead.
func impact(uv: Vector2, strength: float, pane: int = 0) -> void:
	web = Vector4(uv.x, uv.y, clampf(strength, 0.1, 1.0), pane)
	web_left = 1.0
	_mark(cracks, MAX_CRACKS, uv, strength, pane)


func _mark(marks: Array[Vector4], most: int, uv: Vector2, strength: float, pane: int) -> void:
	var grow: int = -1
	for i: int in marks.size():
		if int(marks[i].w) == pane and Vector2(marks[i].x, marks[i].y).distance_to(uv) < MERGE_DIST:
			grow = i
			break
	if grow < 0 and marks.size() >= most:
		grow = 0
		for i: int in marks.size():
			if marks[i].z < marks[grow].z:
				grow = i
	if grow >= 0:
		marks[grow].z = minf(marks[grow].z + strength * 0.5, 1.0)
		return
	marks.append(Vector4(uv.x, uv.y, clampf(strength, 0.1, 1.0), pane + _rng.randf() * 0.99))


## How much of the windshield is cracked open, 0..1 (half the crack slots
## fully grown is all of it): the cockpit muffles less outside sound.
func damage() -> float:
	var total: float = 0.0
	for c: Vector4 in cracks:
		total += c.z
	return clampf(total * 2.0 / float(MAX_CRACKS), 0.0, 1.0)


## Debris that hits a wiper bends it.
func strike_wiper(share: float) -> void:
	_wear(share)


func _wear(share: float) -> void:
	var was: float = rubber
	rubber = maxf(rubber - share, 0.0)
	if was >= WORN and rubber < WORN:
		warned.emit(&"wiper_worn")
	if was > 0.0 and rubber <= 0.0:
		warned.emit(&"wiper_broken")


## Acid that lies too long eats into the glass, for good.
func _etch(delta: float) -> void:
	_etch_wait -= delta
	if _etch_wait > 0.0 or acid <= 0.0:
		return
	_etch_wait = 0.5
	for k: int in film.panes.size():
		var pane: GlassFilm.Pane = film.panes[k]
		if pane.under[GlassFilm.Fluid.ACID] <= 0.0:
			continue
		var from: int = _rng.randi() % pane.cover.size()
		for i: int in pane.cover.size():  # the next old spot from anywhere
			var c: int = (from + i) % pane.cover.size()
			if pane.fluid[c] == GlassFilm.Fluid.ACID and pane.cover[c] > 0.3 and film.time - pane.born[c] > ETCH_AFTER:
				if etches.is_empty():
					warned.emit(&"acid_etching")
				@warning_ignore("integer_division")
				_mark(etches, MAX_ETCHES, Vector2((c % pane.nx + 0.5) / pane.nx, (c / pane.nx + 0.5) / pane.ny), ETCH_GROWS, k)
				break


# --- what settles on it ---------------------------------------------------------------

func add(coat: Coat, much: float) -> void:
	coats[coat] = (coats[coat] + Vector3.ONE * much).clampf(0.0, 1.0)


## kind: blood, acid, oil, dirt, dust, soot or snow. No one parcel's: it comes from close by.
func splatter(kind: StringName, much: float) -> void:
	if COATS.has(kind):
		add(COATS.find(kind) as Coat, much)
	if not STICKS.has(kind):
		return
	for i: int in ceili(much * 6.0):
		var k: int = 0 if _rng.randf() < 0.6 else _rng.randi() % film.panes.size()
		var at: Vector2 = Vector2(_rng.randf_range(0.08, 0.92), _rng.randf_range(0.05, 0.75)) * film.panes[k].size
		film.land(k, at, Vector3(_rng.randf_range(-20.0, 20.0), _rng.randf_range(-14.0, 8.0), 20.0),
			_rng.randf_range(0.008, 0.022) * (0.6 + much), 0.5, _rng.randi() % BloodGouts.SEEDS, Basis.IDENTITY, STICKS[kind])


## The weather on the glass: water, frost and the breath inside settle toward
## their levels, sand, ash and snow come down on it. `air`: m/s along the
## glass, which dries it.
func weather(delta: float, p_wet: float, p_frost: float, dust_rate: float, snow_rate: float = 0.0, p_fog: float = 0.0, air: float = 0.0) -> void:
	var heat: float = [0.0, 0.4, 1.0][heating]
	var w: GlassConditionDef = def(&"water")
	var falls: float = (w.fades * (1.0 + air / 40.0) + w.melts * heat) * delta
	for i: int in 3:
		coats[Coat.WATER][i] = move_toward(coats[Coat.WATER][i], p_wet, delta * w.gathers if coats[Coat.WATER][i] < p_wet else falls)
	add(Coat.DUST, dust_rate * delta)
	add(Coat.SNOW, snow_rate * delta)
	if heat > 0.0 and coats[Coat.SNOW] != Vector3.ZERO:
		add(Coat.WATER, def(&"snow").melts * heat * delta * 0.5)
		add(Coat.SNOW, -def(&"snow").melts * heat * delta)
	var was: float = frost
	frost = _settle(frost, p_frost, &"frost", heat, delta)
	fog = _settle(fog, p_fog, &"fog", heat, delta)
	if was < 0.3 and frost >= 0.3:
		warned.emit(&"frost")


## The heating holds off what it is strong enough for.
func _settle(now: float, level: float, id: StringName, heat: float, delta: float) -> float:
	var d: GlassConditionDef = def(id)
	level *= clampf(1.0 - heat * 1.6, 0.0, 1.0)
	return move_toward(now, level, delta * (d.gathers if now < level else d.fades + d.melts * heat))


# --- the controls ----------------------------------------------------------------------

## One sweep there and back. False while one is on its way or the arm hangs.
func start_wipe() -> bool:
	_hands = HANDS_OFF
	return _set_out()


## The washer: two sweeps with fluid. False without any, or while it runs.
func spray() -> bool:
	_hands = HANDS_OFF
	return _spray()


func turn_dial(to: int) -> void:
	_hands = HANDS_OFF
	dial = to
	_rest = 0.0


func turn_heating(to: int) -> void:
	_hands = HANDS_OFF
	heating = to


func broken() -> bool:
	return rubber <= 0.0


func _set_out() -> bool:
	if wipe >= 0.0 or broken():
		return false
	wipe = 0.0
	_time = SWEEP[dial]
	_stroke()
	return true


func _spray() -> bool:
	if _rinse > 0 or broken():
		return false
	if sprays <= 0:
		warned.emit(&"washer_empty")
		return false
	sprays -= 1
	_rinse = RINSE
	washer = true
	add(Coat.WATER, 1.0)
	if wipe < 0.0:
		_set_out()
	return true


## The heating draws this share of the reactor's power.
func draw() -> float:
	return DRAW[heating]


# --- the wipers --------------------------------------------------------------------------

## How far round the blades are after so much of the sweep: up and back.
static func blade(t: float) -> float:
	return 2.0 * t if t < 0.5 else 2.0 - 2.0 * t


## The blade sets out: what it will leave behind it.
func _stroke() -> void:
	var grip: float = 1.0 if rubber >= WORN else 0.65
	var smeared: float = 0.0
	var grit: float = 0.0
	for i: int in Coat.SMEAR:
		var d: GlassConditionDef = def(COATS[i])
		var c: Vector3 = coats[i]
		var takes: float = c.y * (d.washed_takes if washer else d.dry_takes) * grip
		coats[i] = Vector3(minf(c.x + takes * d.pushed, 1.0), c.y, c.y - takes)
		if not washer:
			smeared += c.y * d.smears * (1.0 - 0.7 * wet)  # rain rinses a little too
			grit += c.y * d.scratches * (1.0 - 0.8 * wet)
	var s: GlassConditionDef = def(&"smear")
	var old: float = coats[Coat.SMEAR].y
	coats[Coat.SMEAR] = Vector3(0.0, old, clampf(old * (1.0 - (s.washed_takes if washer else s.dry_takes)) + smeared + (0.08 if grip < 1.0 and wet > 0.1 else 0.0), 0.0, 1.0))
	fog *= 1.0 - def(&"fog").dry_takes * 0.3
	scratches = minf(scratches + grit * (2.0 - grip), 1.0)
	if not washer and (grit > 0.0 or frost > 0.3):
		_wear(GRIT * minf(grit * 20.0, 1.0) + (ICE if frost > 0.3 else 0.0))


func tick(delta: float) -> void:
	web_left = maxf(web_left - delta / WEB, 0.0)
	_hands -= delta
	if auto > 0.0 and _hands <= 0.0:
		_mind(delta)
	if wipe < 0.0 and dial != Dial.OFF:
		_rest -= delta
		if _rest <= 0.0:
			_set_out()
	if wipe >= 0.0:
		var was: float = wipe
		wipe = minf(wipe + delta / _time, 1.0)
		if was < 0.5 and wipe > 0.5:
			film.sweep(blade(was), 1.0, washer)
			was = 0.5
			_turn_round()
			_stroke()
		film.sweep(blade(was), blade(wipe), washer)
		if wipe >= 1.0:
			_turn_round()
			wipe = -1.0
			_rest = REST[dial]
			if washer:
				_rinse -= 1
				washer = _rinse > 0
				if washer:
					_set_out()
	film.tick(delta)
	_etch(delta)


func _turn_round() -> void:
	for i: int in coats.size():
		coats[i].y = coats[i].z


## The Auto-Clear System and the assisted care: what a pilot would do, a while later.
func _mind(delta: float) -> void:
	_look -= delta
	if _look > 0.0:
		return
	_look = auto
	heating = Heating.HIGH if maxf(frost, fog) > 0.35 or coats[Coat.SNOW].x > 0.4 else (Heating.LOW if maxf(frost, fog) > 0.1 else Heating.OFF)
	dial = Dial.LOW if wet > 0.6 else (Dial.INTERMITTENT if wet > 0.25 or coats[Coat.SNOW].y > 0.1 else Dial.OFF)
	if acid > 0.01 or blood > 0.15 or film.covered(-1, GlassFilm.Fluid.OIL) > 0.03 \
			or maxf(dust, maxf(dirt, maxf(coats[Coat.SOOT].y, coats[Coat.SMEAR].y))) > 0.25:
		if sprays > 0:
			_spray()
		elif dust < 0.1:
			_set_out()


# --- what is left of the view ---------------------------------------------------------------

## How much of a coat lies at `uv` of a pane: the shader's own sum (cockpit_glass `lies`).
func amount(coat: Coat, uv: Vector2, k: int = 0) -> float:
	var pane: GlassFilm.Pane = film.panes[k]
	var c: Vector3 = coats[coat]
	var out: float = c.x
	for i: int in 2:
		var q: Vector2 = pane.round_at(uv, i)
		if q.x <= 1.0 and q.y <= pane.reach():
			if wipe >= 0.0 and (q.x < blade(wipe) if wipe < 0.5 else q.x > blade(wipe)):
				return c.z
			out = c.y
	return out


## The share of the view that what sticks to the glass leaves.
func _left() -> float:
	return 1.0 - film.covered() - acid - film.covered(-1, GlassFilm.Fluid.MUD) - film.covered(-1, GlassFilm.Fluid.OIL)


## The share the coats would hide.
func _coated() -> float:
	var clear: float = (1.0 - def(&"frost").hides * frost) * (1.0 - def(&"fog").hides * fog)
	for i: int in coats.size():
		clear *= 1.0 - def(COATS[i]).hides * lerpf(coats[i].x, coats[i].y, 0.85)
	return 1.0 - clear


## How dense the shader may draw the coats, so that enough stays to see through.
func density() -> float:
	return clampf((1.0 - (1.0 - MOST_HIDDEN) / maxf(_left(), 0.001)) / maxf(_coated(), 0.001), 0.0, 1.0)


## The share of the view all of it hides, cracks aside: never more than MOST_HIDDEN (0.65, what the film may take alone).
func hidden() -> float:
	return 1.0 - _left() * (1.0 - _coated() * density())


## What the pilot is told is wrong with the glass, 0..1 each (icon ids).
func ills() -> Dictionary[StringName, float]:
	var etched: float = 0.0
	for e: Vector4 in etches:
		etched += e.z
	return {&"frost": maxf(frost, coats[Coat.SNOW].y), &"grime": hidden(), &"etch": clampf(etched * 2.0, 0.0, 1.0), &"crack": damage()}


## Everything on the glass goes (gore switched off).
func wash() -> void:
	film.clear()


func is_clean() -> bool:
	return film.covered() + film.covered(-1, GlassFilm.Fluid.ACID) + film.covered(-1, GlassFilm.Fluid.MUD) + dirt + dust + coats[Coat.SMEAR].y < 0.002


# --- what stays from mission to mission --------------------------------------------------------

## 0 (as new) to 1: what the Repair Bay has to do on glass saved as `d`.
static func wear(d: Dictionary) -> float:
	var sum: float = float(d.get("scratches", 0.0)) * 0.4 + (1.0 - float(d.get("rubber", 1.0))) * 0.3
	for c: Array in d.get("cracks", []) as Array:
		sum += float(c[2]) * 0.15
	for e: Array in d.get("etches", []) as Array:
		sum += float(e[2]) * 0.05
	return clampf(sum, 0.0, 1.0)


func mend() -> void:
	cracks.clear()
	etches.clear()
	scratches = 0.0
	rubber = 1.0


func to_dict() -> Dictionary:
	var flat := func(marks: Array[Vector4]) -> Array:
		return marks.map(func(m: Vector4) -> Array: return [m.x, m.y, m.z, m.w])
	return {"cracks": flat.call(cracks), "etches": flat.call(etches), "scratches": scratches, "rubber": rubber}


func from_dict(d: Dictionary) -> void:
	mend()
	for what: String in ["cracks", "etches"]:
		var marks: Array[Vector4] = cracks if what == "cracks" else etches
		for m: Array in d.get(what, []) as Array:
			marks.append(Vector4(float(m[0]), float(m[1]), float(m[2]), float(m[3])))
	scratches = clampf(float(d.get("scratches", 0.0)), 0.0, 1.0)
	rubber = clampf(float(d.get("rubber", 1.0)), 0.0, 1.0)
