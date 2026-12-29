extends Node
## Who says what on the radio, and when (spec v2.6 3). Something happens:
## `say(event, facts)`, here for the bus's signals and for what `_watch` sees in
## the fight, elsewhere by whoever knows. A line is picked whose conditions
## hold and that was not heard lately; one voice speaks at a time, a more
## important event cuts in, the others wait a moment or stay unsaid. The
## subtitle goes out through Events.comms, the words to Voice.

const LOOK: float = 0.25  ## s between two looks at the fight
const TELEGRAPHS: Dictionary[StringName, StringName] = {&"charge": &"charge", &"tail_sweep": &"tail", &"core_beam": &"beam",
	&"fire_breath": &"breath", &"grab": &"grab", &"acid_spit": &"acid", &"stomp": &"stomp", &"roar": &"roar"}
const CONDITIONS: Dictionary[StringName, StringName] = {&"PLATE_LOST": &"plate_lost", &"ARMOR_BREACH": &"armor_breach",
	&"LEG_DISABLED": &"leg_disabled", &"CORE_EXPOSED": &"core_exposed", &"REGENERATING": &"regenerating", &"ENRAGED": &"enraged"}
const CATEGORIES: Array[String] = ["kinetic fire", "explosives", "plasma", "fire", "shock rounds", "acid", "your fists"]  ## by MonsterAdaptation.Category
const CALLSIGNS: Array[String] = ["Falcon One", "Hammer Battery", "Wasp Three"]  ## by SupportDef.Carrier
const IDLE: Array[StringName] = [&"quiet", &"quiet", &"night", &"storm_flavor", &"mech_flavor", &"mech_flavor", &"convoy_near", &"support_ready"]
const NEAR: float = 250.0  ## m within which a falling building is worth a word

## How hectic the fight is (0..1).
var intensity: float = 0.0

var _cfg: CommsConfig = null
var _events: Dictionary[StringName, CommsEvent] = {}
var _rest: Dictionary[StringName, Vector2] = {}  ## cooldown group -> until when it keeps quiet, up to which tier
var _heard: Dictionary[CommsLine, Vector2] = {}  ## when last, and how often
var _once: Array[CommsLine] = []  ## said in this mission, and not again
var _wait: Array[Dictionary] = []  ## {event, facts, until}
var _now: CommsEvent = null
var _ends: float = -60.0
var _clock: float = 0.0
var _budget: int = 0
var _look: float = 0.0
var _was: Dictionary[StringName, bool] = {}
var _still: float = 0.0
var _hits: int = 0
var _hits_until: float = 0.0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_cfg = load(CommsConfig.PATH) as CommsConfig
	for b: CommsBank in _cfg.banks:
		for e: CommsEvent in b.events:
			_events[e.id] = e
	_rng.seed = RunRng.derive(&"fx")
	Events.intensity_changed.connect(func(v: float) -> void: intensity = v)
	Events.fight_started.connect(_on_fight)
	Events.phase_changed.connect(_on_phase)
	Events.fight_won.connect(_on_over.bind(&"won"))
	Events.fight_lost.connect(func(_r: StringName) -> void: _on_over(&"lost"))
	Events.weather_warning.connect(func(next: StringName, _s: float) -> void: say(StringName("weather_%s" % next)))
	_connect_mech()
	_connect_enemies()
	Events.power_failure.connect(func(_p: Vector3, _r: float) -> void: say(&"blackout"))
	Events.lightning_strike.connect(func(p: Vector3) -> void:
		if _away(p) < NEAR:
			say(&"lightning"))
	Events.building_collapse_started.connect(func(_b: Node, p: Vector3, _m: float) -> void:
		if _away(p) < NEAR:
			say(&"collapse", {"near": int(_away(p) < 70.0)})
			if _away(p) < 70.0:
				say(&"dust"))


func _connect_mech() -> void:
	Events.mech_component_destroyed.connect(func(c: StringName) -> void: say(StringName("lost_%s" % c)))
	Events.mech_repair_started.connect(func(c: StringName) -> void: say(&"repair_started", {"component": _plain(c)}))
	Events.mech_repaired.connect(func(c: StringName) -> void: say(&"systems_restored", {"component": _plain(c)}))
	Events.mech_overheated.connect(say.bind(&"overheat"))
	Events.mech_shield_broken.connect(say.bind(&"shield_broken"))
	Events.mech_shield_blocked.connect(func(perfect: bool) -> void:
		if perfect:
			say(&"perfect_block"))
	Events.emp_hit.connect(func(_d: float) -> void: say(&"emp"))
	Events.grapple_started.connect(func(part: StringName) -> void: say(&"finisher" if part == &"core" else &"grapple"))
	Events.support_called.connect(func(id: StringName, _p: Vector3) -> void:
		say(&"support_called", {"support": ItemCatalog.get_catalog().support(id).display_name}))
	Events.weapon_fired.connect(func(w: StringName) -> void:
		if w == &"punch":
			say(&"fists"))
	Events.hit_confirmed.connect(func(kind: StringName, _p: Vector3, _d: float) -> void:
		if kind == &"weak":
			_hits = _hits + 1 if _clock < _hits_until else 1
			_hits_until = _clock + 2.0
			if _hits == 6:
				say(&"weak_streak"))


func _connect_enemies() -> void:
	Events.monster_telegraph.connect(func(id: StringName, _p: Vector3) -> void:
		if TELEGRAPHS.has(id):
			say(TELEGRAPHS[id]))
	Events.condition_event.connect(func(id: StringName, subject: String) -> void:
		if CONDITIONS.has(id):
			say(CONDITIONS[id], {} if id == &"CORE_EXPOSED" or not GameState.enemy_mechs.is_empty() else {"part": subject.to_lower()}))
	Events.monster_part_severed.connect(func(id: StringName, _p: Vector3) -> void:
		say(&"part_severed", {"part": (GameState.monster as Monster).stats.part_name(id).to_lower()} if GameState.monster is Monster else {}))
	Events.monster_staggered.connect(func(collapsed: bool) -> void: say(&"monster_down" if collapsed else &"staggered"))
	Events.monster_adapted.connect(func(c: int, _l: float) -> void:
		say(&"adapting", {"category": CATEGORIES[c]}))
	Events.hazard_triggered.connect(func(_k: StringName, _p: Vector3) -> void: say(&"hazard"))
	Events.enemy_lock_warning.connect(func(on: bool, _p: Vector3) -> void:
		if on:
			say(&"lock"))
	Events.enemy_component_disarmed.connect(func(m: Node, _c: StringName, _x: RefCounted, _clean: bool) -> void:
		say(&"rival_hurt" if m.get_meta(&"is_rival", false) else &"hostile_hit"))
	Events.enemy_mech_defeated.connect(func(m: Node, ejected: bool) -> void:
		if m.get_meta(&"is_rival", false):
			say(&"rival_defeated")
			say(&"rival_gone")
			return
		var left: int = GameState.enemy_mechs.filter(func(o: Node3D) -> bool: return is_instance_valid(o) and not (o as Mech).destroyed).size()
		say(&"hostile_ejected" if ejected else &"hostile_down", {"count": left, "more": int(left > 1)}))


func _process(delta: float) -> void:
	var probe_t0: int = PerfProbe.start()
	_probed_process(delta)
	PerfProbe.stop(&"comms.process", probe_t0)


func _probed_process(delta: float) -> void:
	_clock += delta
	if _now != null and _clock >= _ends:
		_now = null
	if _now == null and not _wait.is_empty():
		_wait = _wait.filter(func(w: Dictionary) -> bool: return float(w["until"]) > _clock)
		for w: Dictionary in _wait:  # the most important first
			if _clock - _ends >= _gap((w["event"] as CommsEvent).tier):
				_wait.erase(w)
				_speak(w["event"] as CommsEvent, w["facts"] as Dictionary)
				break
	_look -= delta
	if _look <= 0.0 and GameState.in_fight() and is_instance_valid(GameState.mech):
		_look = LOOK
		_watch(GameState.mech as Mech)


## Something happened. False when nobody has anything to say about it now.
func say(id: StringName, facts: Dictionary = {}) -> bool:
	var e: CommsEvent = _events.get(id)
	if e == null:
		return false
	var rest: Vector2 = _rest.get(e.cooldown_group, -Vector2.ONE)
	if _clock < rest.x and e.tier <= int(rest.y):
		return false
	if e.tier == CommsEvent.Tier.FLAVOR and (intensity > _cfg.no_flavor_above or _budget <= 0):
		return false
	var now: bool = e.tier == CommsEvent.Tier.CRITICAL and _cfg.cut_in.has(e.cooldown_group)
	if not now and (e.tier <= _now.tier if _now else _clock - _ends < _gap(e.tier)):
		if _cfg.patience[e.tier] <= 0.0:
			return false
		var at: int = _wait.find_custom(func(w: Dictionary) -> bool: return (w["event"] as CommsEvent).tier < e.tier)
		_wait.insert(at if at >= 0 else _wait.size(), {"event": e, "facts": facts, "until": maxf(_clock, _ends + _gap(e.tier)) + _cfg.patience[e.tier]})  # patience starts once the radio is free
		_rest[e.cooldown_group] = Vector2(_clock + e.cooldown, e.tier)
		return true
	return _speak(e, facts)


func _gap(tier: int) -> float:
	return _cfg.gaps[tier] * _cfg.chatter_gaps[Settings.chatter]


func _speak(e: CommsEvent, given: Dictionary) -> bool:
	var facts: Dictionary = _facts()
	facts.merge(given, true)
	var l: CommsLine = _pick(e, facts)
	if l == null:
		return false
	_rest[e.cooldown_group] = Vector2(_clock + e.cooldown, e.tier)
	if e.tier == CommsEvent.Tier.FLAVOR:
		_budget -= 1
	if l.once_per_mission:
		_once.append(l)
	var times: int = int(_heard.get(l, Vector2.ZERO).y)
	_heard[l] = Vector2(_clock, times + 1)
	var brief: bool = l.short != "" and intensity > _cfg.short_above
	var text: String = (l.short if brief else l.text).format(facts)
	var urgency: float = e.urgency_max if intensity > 0.5 else e.urgency_min
	var long: float = Voice.speak(e.who(l), text, e.mood(l), urgency, l.phonetic, "" if brief else e.file(l), times)
	_now = e
	_ends = _clock + long
	var tag: String = VoiceConfig.get_config().voice(e.who(l)).tag
	Events.comms.emit("%s: %s" % [tag if tag != "" else str(facts.get("callsign", "UNKNOWN")).to_upper(), text], maxf(long + _cfg.linger, _cfg.shortest))
	return true


## A line that fits, by weight: one not heard for `recency` s, else the one heard longest ago.
func _pick(e: CommsEvent, facts: Dictionary) -> CommsLine:
	var fresh: Array[CommsLine] = []
	var sum: float = 0.0
	var oldest: CommsLine = null
	for l: CommsLine in e.lines:
		if _once.has(l) or not fits(l, facts):
			continue
		var at: float = _heard.get(l, Vector2(-INF, 0.0)).x
		if _clock - at > _cfg.recency:
			fresh.append(l)
			sum += l.weight
		elif oldest == null or at < _heard[oldest].x:
			oldest = l
	var roll: float = _rng.randf() * sum
	for l: CommsLine in fresh:
		roll -= l.weight
		if roll <= 0.0:
			return l
	return oldest


func fits(l: CommsLine, facts: Dictionary) -> bool:
	for k: StringName in l.conditions:
		if not str(facts.get(String(k), "")) in l.conditions[k].split(","):
			return false
	return not l.text.format(facts).contains("{")


func _facts() -> Dictionary:
	var f: Dictionary = {"monster": GameInfo.monster_name().capitalize(), "weather": WeatherManager.weather, "time": WeatherManager.time_of_day,
		"forecast": WeatherManager.forecast(), "mission": "hunt"}
	if GameState.biome:
		f["biome"] = GameState.biome.def.id
	if GameState.mission and GameState.mission.objective:
		f["mission"] = String(MissionDef.Kind.keys()[GameState.mission.objective.def.kind]).to_lower()
	var r: Mech = _rival()
	if r:
		f["callsign"] = r.callsign.capitalize()
		f["met"] = int(RunState.rival != null and RunState.rival.encounters > 0)
		var most: int = -1
		for t: int in RunState.rival.damage_by_type if RunState.rival else {}:
			if most < 0 or float(RunState.rival.damage_by_type[t]) > float(RunState.rival.damage_by_type[most]):
				most = t
		f["cat"] = String(DamageInfo.Type.keys()[most]).to_lower() if most >= 0 else ""
	return f


func _rival() -> Mech:
	for m: Node3D in GameState.enemy_mechs:
		if is_instance_valid(m) and m.get_meta(&"is_rival", false):
			return m as Mech
	return null


func _on_fight() -> void:
	_budget = roundi(_cfg.flavor_budget * _cfg.chatter_budget[Settings.chatter])
	_once.clear()
	_was.clear()
	_wait.clear()
	_rest.clear()
	_still = 0.0
	say(&"mission_start")
	var foes: int = GameState.enemy_mechs.size()
	if _rival():
		say(&"rival_appears")
	elif foes > 0:
		say(&"squad", {"count": foes})
	_objective(1)


func _on_phase(_old: int, n: int) -> void:
	var m := GameState.monster as Monster
	if not (m and m.stats.apex != &""):  # an apex's director speaks its own
		say(StringName("phase_%d" % n))
	_objective(n)


func _on_over(id: StringName) -> void:
	_wait.clear()
	say(id)
	var r: Mech = _rival()
	if r and not r.destroyed:
		say(&"rival_retreats")


func _objective(phase: int) -> void:
	if phase >= 1 and phase <= _cfg.objectives.size():
		Events.objective_changed.emit(_cfg.objectives[phase - 1])


# --- what no signal tells ------------------------------------------------------

## Says `id` when `now` turns true.
func _turns(id: StringName, now: bool, facts: Dictionary = {}) -> void:
	if now and not _was.get(id, false):
		say(id, facts)
	_was[id] = now


func _watch(m: Mech) -> void:
	_turns(&"biome", GameState.fight_time > 8.0)
	_watch_mech(m)
	if m.cockpit:
		_watch_glass(m.cockpit)
	var mon := GameState.monster as Monster
	if mon and not mon.dead:
		var far: float = m.global_position.distance_to(mon.global_position)
		var lost: bool = far > m.lock_range() * (0.9 if _was.get(&"contact_lost", false) else 1.0)
		_turns(&"contact_back", _was.get(&"contact_lost", false) and not lost, {"distance": roundi(far / 10.0) * 10})
		_turns(&"contact_lost", lost)
		_turns(&"landed", _was.get(&"took_off", false) and mon.hover < 3.0)
		_turns(&"took_off", mon.hover > 12.0)
		_turns(&"too_close", far < 26.0 and m.speed < 5.0)
		_turns(&"too_far", far > 450.0, {"distance": roundi(far / 50.0) * 50})
	if GameState.mission and GameState.mission.objective:
		_watch_mission(GameState.mission.objective)
	var city := GameState.city as City
	if city:
		_turns(&"fires", city.fire.burning.size() > 60)
	_turns(&"wrecked_city", int(GameState.stats.get("buildings_destroyed", 0)) >= 10)
	_turns(&"long_fight", GameState.fight_time > 420.0)
	if GameState.biome:
		_turns(&"water", GameState.biome.sim.water_depth(m.global_position) > 4.0)
	var r: Mech = _rival()
	if r and not r.destroyed and _clock - _ends > 22.0:
		say(&"rival_taunt")
	elif _clock - _ends > _cfg.flavor_after * _cfg.chatter_gaps[Settings.chatter]:
		say(IDLE[_rng.randi() % IDLE.size()])


func _watch_mech(m: Mech) -> void:
	_turns(&"heat_ok", _was.get(&"heat_warning", false) and m.heat.fraction() < 0.35)
	_turns(&"heat_warning", (m.heat.is_warning() or _was.get(&"heat_warning", false)) and m.heat.fraction() >= 0.35 and not m.heat.is_overheated())
	_turns(&"shield_back", _was.get(&"_shield", false) and not m.shield.is_broken())
	_was[&"_shield"] = m.shield.is_broken()
	_turns(&"boost_empty", m.boost.charges == 0)
	_turns(&"emp_over", _was.get(&"_emp", false) and m.emp_left <= 0.0)
	_was[&"_emp"] = m.emp_left > 0.0
	_turns(&"stunned", m.stun_left > 0.6 and m.emp_left <= 0.0)
	_turns(&"overdrive", m.overdrive.active())
	_turns(&"low_sync", m.sync.ratio < 35.0)
	_turns(&"high_sync", m.sync.ratio > 97.0)
	_turns(&"reactor_warning", m.integrity.fraction(&"reactor") < 0.4)
	_turns(&"cockpit_warning", m.integrity.fraction(&"cockpit") < 0.35)
	_turns(&"emergency_power", m.power.pool_mult < 0.7)
	_still = _still + LOOK if m.speed < 0.5 and _clock > _hits_until else 0.0
	_turns(&"idle", _still > 25.0)
	var bad: float = (1.0 if m.emp_left > 0.0 else 0.0) + 0.6 * float(m.integrity.destroyed(&"sensors")) + 0.3 * (1.0 - m.power.pool_mult)
	Voice.trouble = clampf(bad + (0.3 * m.cockpit.shattered_fraction() if m.cockpit else 0.0), 0.0, 1.0)


func _watch_glass(c: Cockpit) -> void:
	_turns(&"glass_shattered", c.shattered_fraction() > 0.0)
	_turns(&"glass_cracked", c.glass_state.damage() > 0.2)
	var hidden: float = c.glass_state.hidden()
	_turns(&"glass_clear", _was.get(&"glass_blind", false) and hidden < 0.1)
	_turns(&"glass_blind", hidden > 0.35 or _was.get(&"glass_blind", false) and hidden >= 0.1)


func _watch_mission(o: MissionObjective) -> void:
	var near: bool = o.distance < o.def.radius
	match o.def.kind:
		MissionDef.Kind.EVACUATION:
			_turns(&"evac_moving", _was.get(&"evac_stalled", false) and not near)
			_turns(&"evac_stalled", near)
			_turns(&"evac_25", o.progress >= 0.25)
			_turns(&"evac_50", o.progress >= 0.5)
			_turns(&"evac_75", o.progress >= 0.75)
			_turns(&"evac_done", o.progress >= 1.0)
		MissionDef.Kind.DEFEND, MissionDef.Kind.RAID_DEFENCE:
			_turns(&"site_attack", near)
			_turns(&"site_half", o.site_hp < o.def.site_hp * 0.5)
		MissionDef.Kind.INTERCEPT:
			var left: float = o.distance - o.def.radius
			_turns(&"intercept_far", left < 500.0, {"distance": roundi(left / 50.0) * 50})
			_turns(&"intercept_near", left < 150.0, {"distance": maxi(roundi(left / 10.0) * 10, 10)})
		MissionDef.Kind.SURVIVE:
			for s: int in [60, 30, 10]:
				_turns(StringName("timer_%d" % s), o.def.duration - o.time <= float(s))


func _away(p: Vector3) -> float:
	return p.distance_to(GameState.mech.global_position) if is_instance_valid(GameState.mech) else INF


static func _plain(id: StringName) -> String:
	return String(id).replace("_", " ")
