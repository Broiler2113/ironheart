class_name VisionDegradation
extends RefCounted
## Pure degradation model for diegetic vision assist (spec v2.1 1.6).
## Combines sensor damage, weather obscuration, smoke, and enemy ECM jamming
## into HUD flicker/dashed/EST/latency/lock-break flags.


static func compute(sensor_deg: float, weather_obscuration: float, smoke_level: float,
		ecm_level: float, tier: SensorTierDef, has_thermal: bool) -> Dictionary:
	var res: float = tier.ecm_resistance if tier else 0.0
	var wireframe: bool = tier != null and tier.wireframe_vision
	var eff_weather: float = weather_obscuration * (0.25 if has_thermal else 1.0)
	var eff_smoke: float = smoke_level * (0.3 if has_thermal else 1.0)
	var eff_ecm: float = clampf(ecm_level * (1.0 - res), 0.0, 1.0)
	var env_obscuration: float = clampf(maxf(eff_weather, eff_smoke), 0.0, 1.0)
	var raw_env: float = clampf(maxf(weather_obscuration, smoke_level), 0.0, 1.0)
	var total: float = clampf(maxf(maxf(sensor_deg, env_obscuration), eff_ecm), 0.0, 1.0)
	var estimated: bool = (env_obscuration >= 0.35 or eff_ecm >= 0.35 or sensor_deg >= 0.45) and not wireframe
	var dashed: bool = total >= 0.3
	var lock_broken: bool = eff_ecm >= 0.72 or (eff_smoke >= 0.85 and not wireframe) or sensor_deg >= 0.95
	var hide_frames: bool = eff_ecm >= 0.85 or (eff_smoke >= 0.92 and not wireframe) or sensor_deg >= 0.98
	return {
		"total": total,
		"env_obscuration": raw_env,
		"effective_ecm": eff_ecm,
		"jitter": total * 6.0,
		"dashed": dashed,
		"estimated": estimated,
		"est_uncertainty_m": total * 22.0 if estimated else 0.0,
		"latency": clampf(total * 0.25, 0.0, 0.25),
		"lock_broken": lock_broken,
		"hide_frames": hide_frames,
		"wireframe_active": wireframe and raw_env >= 0.25 and not hide_frames,
	}
