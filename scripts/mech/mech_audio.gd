class_name MechAudio
extends Node
## The mech's continuous sounds, driven from its state every frame (spec
## 10.3): reactor hum (pitch with power and heat), servos (with walking and
## torso turning), the rotary's spin-up and fire, the jets of flame and acid, the plasma charge whine,
## the vents, the jump jets, wind rising with ground speed (spec v2 7.1),
## and the heat, critical and lock-on alarms.

const LOOPS: Array[StringName] = [&"reactor_hum", &"servo_whine", &"rotary_spin", &"rotary_fire", &"plasma_whine",
	&"vent_hiss", &"jets_roar", &"speed_wind", &"alarm_heat", &"alarm_critical", &"lock_tone", &"lock_solid",
	&"weapon_flamethrower", &"weapon_chain_flamer", &"weapon_acid_sprayer"]
const JETS: Array[StringName] = [&"flamethrower", &"chain_flamer", &"acid_sprayer"]

var mech: Mech = null


func _process(_delta: float) -> void:
	var probe_t0: int = PerfProbe.start()
	_probed_process(_delta)
	PerfProbe.stop(&"mech_audio.process", probe_t0)


func _probed_process(_delta: float) -> void:
	if mech.destroyed:
		_silence()
		return
	var w: MechWeapons = mech.weapons
	var hot: float = mech.heat.fraction()
	var overheated: bool = mech.heat.is_overheated()
	var down: bool = overheated or mech.emp_left > 0.0
	var critical: bool = mech.cockpit.alert == MechIntegrity.Alert.CRITICAL
	var servo: float = clampf(absf(mech.speed) / mech.stats.cruise_speed + absf(mech.torso.yaw_vel) * 0.5, 0.0, 1.5)
	var wind: float = clampf((mech.ground_speed() - 12.0) / 60.0, 0.0, 1.0)
	AudioManager.loop(&"reactor_hum", 0.6 + 0.4 * hot, (0.55 if down else 0.8 + 0.2 * mech.power.pool_mult) + 0.35 * hot)
	AudioManager.loop(&"servo_whine", minf(servo, 1.0), 0.8 + 0.4 * servo)
	var spin: float = w.spin()
	var charge: float = w.charge()
	AudioManager.loop(&"rotary_spin", spin, 0.5 + 0.9 * spin)
	AudioManager.loop(&"rotary_fire", 1.0 if w.streaming() else 0.0)
	for id: StringName in JETS:
		AudioManager.loop(StringName("weapon_%s" % id), 1.0 if w.pouring(id) else 0.0)
	AudioManager.loop(&"plasma_whine", 1.0 if charge > 0.0 else 0.0, 0.6 + 1.2 * charge)
	AudioManager.loop(&"vent_hiss", 1.0 if mech.venting or overheated else 0.0)
	AudioManager.loop(&"jets_roar", 1.0 if mech.jets.active else 0.0)
	AudioManager.loop(&"speed_wind", wind, 0.8 + 0.6 * wind)
	AudioManager.loop(&"alarm_heat", 1.0 if mech.heat.is_warning() and not critical else 0.0)
	AudioManager.loop(&"alarm_critical", 1.0 if critical else 0.0)
	AudioManager.loop(&"lock_tone", 1.0 if w.lock.state == LockOn.State.LOCKING else 0.0)
	AudioManager.loop(&"lock_solid", 1.0 if w.lock.state == LockOn.State.LOCKED else 0.0)


func _exit_tree() -> void:
	_silence()


func _silence() -> void:
	for id: StringName in LOOPS:
		AudioManager.loop(id, 0.0)
