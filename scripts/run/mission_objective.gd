class_name MissionObjective
extends RefCounted
## A mission's objective as logic (spec v2 5.4), fed the monster's flat
## distance to the site each step: Defend wears the site down while the
## monster is near it, Evacuation moves convoys out while it is not (and
## fails if it stalls them too long), Intercept fails when it reaches the
## landmark, Survive wins at extraction. Killing the monster always wins
## (the fight's own rule). Bonus objectives are judged at the end.

enum State { RUNNING, WON, LOST }

const BONUS_TEXT: Dictionary[StringName, String] = {&"sever": "Clean kill: sever %d parts", &"fast": "Swift kill: under %s",
	&"no_repair": "No field repairs", &"site_full": "Keep the site untouched"}

var def: MissionDef = null
var state: State = State.RUNNING
var site_hp: float = 0.0
var progress: float = 0.0
var overrun: float = 0.0
var time: float = 0.0
var distance: float = INF
var reason: StringName = &""
var hostiles_remaining: int = 0
var rival_callsign: String = ""


func _init(d: MissionDef) -> void:
	def = d
	site_hp = d.site_hp


func update(delta: float, dist: float) -> State:
	if state != State.RUNNING:
		return state
	time += delta
	distance = dist
	var near: bool = dist < def.radius
	match def.kind:
		MissionDef.Kind.DEFEND, MissionDef.Kind.RAID_DEFENCE:
			if near:
				site_hp = maxf(site_hp - def.site_dps * delta, 0.0)
			if site_hp <= 0.0:
				_lose(&"site_destroyed")
		MissionDef.Kind.EVACUATION:
			if near:
				overrun += delta
				if overrun >= def.overrun_time:
					_lose(&"evac_overrun")
			else:
				progress = minf(progress + delta / def.duration, 1.0)
				if progress >= 1.0:
					state = State.WON
		MissionDef.Kind.INTERCEPT:
			if near:
				_lose(&"landmark_reached")
		MissionDef.Kind.SURVIVE:
			progress = minf(time / def.duration, 1.0)
			if progress >= 1.0:
				state = State.WON
	return state


func complete_mech_objective() -> void:
	if state == State.RUNNING:
		hostiles_remaining = 0
		state = State.WON


func _lose(why: StringName) -> void:
	state = State.LOST
	reason = why


## The HUD line.
func status() -> String:
	match def.kind:
		MissionDef.Kind.DEFEND:
			return "DEFEND THE SITE  %d%%" % ceili(site_hp / maxf(def.site_hp, 1.0) * 100.0)
		MissionDef.Kind.EVACUATION:
			return "EVACUATION  %d%%%s" % [floori(progress * 100.0), "  STALLED" if distance < def.radius else ""]
		MissionDef.Kind.INTERCEPT:
			return "LANDMARK  %d M" % maxi(roundi(distance - def.radius), 0)
		MissionDef.Kind.SURVIVE:
			var left: int = ceili(maxf(def.duration - time, 0.0))
			return "EXTRACTION IN %d:%02d" % [floori(left / 60.0), left % 60]
		MissionDef.Kind.DUEL:
			return "DUEL: NEUTRALIZE %s" % (rival_callsign if rival_callsign != "" else "HOSTILE ACE")
		MissionDef.Kind.SKIRMISH:
			return "SKIRMISH: %d HOSTILE%s REMAINING" % [hostiles_remaining, "S" if hostiles_remaining != 1 else ""]
		MissionDef.Kind.RAID_DEFENCE:
			return "RAID DEFENCE  SITE %d%%  HOSTILES %d" % [ceili(site_hp / maxf(def.site_hp, 1.0) * 100.0), hostiles_remaining]
	return "HUNT: KILL THE MONSTER"


static func bonus_text(id: StringName) -> String:
	var cfg := RunMapConfig.get_config()
	match id:
		&"sever":
			return BONUS_TEXT[id] % cfg.sever_count
		&"fast":
			return BONUS_TEXT[id] % ("%d:%02d" % [floori(cfg.fast_time / 60.0), roundi(cfg.fast_time) % 60])
	return BONUS_TEXT.get(id, "")


## Whether bonus `id` was met by a won mission: `parts` severed, the fight
## `time`, field repairs `repairs` used, the site's HP share `site`.
static func bonus_met(id: StringName, parts: int, p_time: float, repairs: int, site: float) -> bool:
	var cfg := RunMapConfig.get_config()
	match id:
		&"sever":
			return parts >= cfg.sever_count
		&"fast":
			return p_time <= cfg.fast_time
		&"no_repair":
			return repairs == 0
		&"site_full":
			return site >= 1.0
	return false
