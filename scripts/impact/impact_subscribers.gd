class_name ImpactSubscribers
extends RefCounted
## Standard ImpactDirector subscribers (spec v2.1 4.1):
## CameraImpact, CockpitImpact, AudioImpact, VfxImpact, PhysicsImpact,
## DestructionImpact and HapticsImpact.


class CameraImpact extends ImpactSubscriber:
	func _init() -> void:
		id = &"camera"

	func handle(event: ImpactEvent, profile: ImpactProfile, falloff: float, facing: float, context: Dictionary) -> void:
		super.handle(event, profile, falloff, facing, context)
		var mech: Mech = GameState.mech as Mech
		if mech == null or not is_instance_valid(mech) or mech.rig == null:
			return
		var trauma_allowed: float = float(context.get("trauma_allowed", 0.0))
		var shake_scale: float = float(context.get("shake_scale", 1.0))
		var energy_scale: float = float(context.get("energy_scale", 1.0))
		var kick_deg: Vector3 = profile.camera_kick * falloff * energy_scale * shake_scale
		if profile.camera_directional > 0.0 and event.position.is_finite():
			var local_dir: Vector3 = mech.rig.global_basis.inverse() * (event.position - mech.rig.global_position).normalized()
			var dir_kick := Vector3(-local_dir.y * 2.5, -local_dir.x * 1.5, local_dir.x * 3.0) * profile.camera_directional * falloff * shake_scale
			kick_deg += dir_kick
		if event.kind == &"shot":  # recoil goes back, not up (user request)
			mech.rig.shove_back(kick_deg.x * 0.35)
			kick_deg.x = 0.0
		var fov_punch: float = profile.camera_fov_punch * falloff * facing * shake_scale
		mech.rig.apply_camera_impact(trauma_allowed, kick_deg, fov_punch)


class CockpitImpact extends ImpactSubscriber:
	func _init() -> void:
		id = &"cockpit"

	func handle(event: ImpactEvent, profile: ImpactProfile, falloff: float, facing: float, context: Dictionary) -> void:
		super.handle(event, profile, falloff, facing, context)
		var mech: Mech = GameState.mech as Mech
		if mech == null or not is_instance_valid(mech) or mech.cockpit == null:
			return
		var flash_allowed: bool = bool(context.get("flash_allowed", false))
		var flash_scale: float = float(context.get("flash_scale", 1.0))
		var flicker_scale: float = float(context.get("flicker_scale", 1.0))
		var energy_scale: float = float(context.get("energy_scale", 1.0))
		var flash_energy: float = profile.cockpit_flash_energy * falloff * facing * flash_scale if flash_allowed else 0.0
		var rattle: float = profile.cockpit_rattle * falloff * energy_scale
		var sparks: int = int(roundf(float(profile.cockpit_sparks) * falloff)) if falloff > 0.2 else 0
		var glitch: float = profile.cockpit_hud_glitch * falloff * flicker_scale
		var local_dir := Vector3.FORWARD
		if event.position.is_finite():
			local_dir = mech.cockpit.global_basis.inverse() * (event.position - mech.cockpit.global_position)
		mech.cockpit.apply_cockpit_impact(profile.cockpit_flash_color, flash_energy,
			profile.cockpit_flash_duration, rattle, sparks, glitch, local_dir)


class AudioImpact extends ImpactSubscriber:
	func _init() -> void:
		id = &"audio"

	func handle(event: ImpactEvent, profile: ImpactProfile, falloff: float, facing: float, context: Dictionary) -> void:
		super.handle(event, profile, falloff, facing, context)
		var delay_sec: float = float(context.get("distance_delay", 0.0))
		var dist: float = float(context.get("distance", 0.0))
		var is_local: bool = dist < 40.0 or not event.position.is_finite()
		for layer_id: StringName in profile.audio_layers:
			if AudioManager.has_event(layer_id):
				if is_local:
					AudioManager.play(layer_id, event.energy)
				else:
					AudioManager.play_delayed_3d(layer_id, event.position, event.energy, delay_sec)
		if profile.audio_rumble != &"" and AudioManager.has_event(profile.audio_rumble) and event.tier >= ImpactEvent.Tier.HEAVY:
			if is_local:
				AudioManager.play(profile.audio_rumble, event.energy)
			else:
				AudioManager.play_delayed_3d(profile.audio_rumble, event.position, event.energy, delay_sec)
		if profile.audio_duck_db < 0.0 and falloff > 0.25 and event.tier >= ImpactEvent.Tier.HEAVY:
			AudioManager.duck_music(profile.audio_duck_db * falloff, profile.audio_duck_duration)
		if profile.audio_concussion_radius > 0.0 and dist <= profile.audio_concussion_radius and event.tier >= ImpactEvent.Tier.MASSIVE:
			var conc_scale: float = float(context.get("concussion_scale", 1.0))
			if conc_scale > 0.05:
				AudioManager.trigger_concussion(profile.audio_concussion_duration * conc_scale)


class VfxImpact extends ImpactSubscriber:
	func _init() -> void:
		id = &"vfx"

	func handle(event: ImpactEvent, profile: ImpactProfile, falloff: float, facing: float, context: Dictionary) -> void:
		super.handle(event, profile, falloff, facing, context)
		if not event.position.is_finite():
			return
		var scale: float = maxf(profile.vfx_scale, 0.2)
		if event.kind == &"shot":
			if profile.vfx_muzzle != &"" and EffectLibrary.has_effect(profile.vfx_muzzle):
				VfxManager.spawn(profile.vfx_muzzle, event.position, event.direction, scale)
			if profile.vfx_dust_blast > 0.0 and event.position.y < 32.0:
				var ground_pos := Vector3(event.position.x, 0.2, event.position.z)
				VfxManager.spawn(&"footstep_dust", ground_pos, Vector3.UP, profile.vfx_dust_blast)
		else:
			if profile.vfx_impact != &"" and EffectLibrary.has_effect(profile.vfx_impact):
				VfxManager.spawn(profile.vfx_impact, event.position, -event.direction, scale)
			if profile.vfx_shockwave != &"" and EffectLibrary.has_effect(profile.vfx_shockwave):
				VfxManager.spawn(profile.vfx_shockwave, event.position, Vector3.UP, scale)


class PhysicsImpact extends ImpactSubscriber:
	func _init() -> void:
		id = &"physics"

	func handle(event: ImpactEvent, profile: ImpactProfile, falloff: float, facing: float, context: Dictionary) -> void:
		super.handle(event, profile, falloff, facing, context)
		if profile.physics_joint_kick > 0.0 and (event.target_kind == &"flesh" or event.target_kind == &"weakpoint" or event.target_kind == &"armor"):
			var mon: Monster = GameState.monster as Monster
			if mon and is_instance_valid(mon) and mon.body:
				var part: StringName = context.get("part_id", &"") as StringName
				mon.body.apply_joint_kick(part, event.direction, profile.physics_joint_kick)
		if profile.physics_knockback > 0.0 and event.kind == &"player_hit":
			var mech: Mech = GameState.mech as Mech
			if mech and is_instance_valid(mech):
				mech.apply_push(event.direction * profile.physics_knockback * falloff)
		# A struck enemy mech is shoved by the weapon's own impulse (spec v2.1 4.3).
		var target: Mech = context.get("target") as Mech
		var weapon: ImpactProfile = ImpactDirector.get_profile(context.get("weapon", &"") as StringName)
		if target and is_instance_valid(target) and weapon and weapon.physics_impulse > 0.0:
			target.knockback(event.direction * weapon.physics_impulse * ImpactDirector.config.impulse_to_speed, 0.0)


class DestructionImpact extends ImpactSubscriber:
	func _init() -> void:
		id = &"destruction"

	func handle(event: ImpactEvent, profile: ImpactProfile, falloff: float, facing: float, context: Dictionary) -> void:
		super.handle(event, profile, falloff, facing, context)
		if profile.shockwave_radius > 0.0 and event.position.is_finite():
			Events.shockwave_pulse.emit(event.position, profile.shockwave_radius, maxf(event.energy, profile.base_energy),
				profile.shockwave_speed, profile.aftershocks)


class HapticsImpact extends ImpactSubscriber:
	func _init() -> void:
		id = &"haptics"

	func handle(event: ImpactEvent, profile: ImpactProfile, falloff: float, facing: float, context: Dictionary) -> void:
		super.handle(event, profile, falloff, facing, context)
		if DisplayServer.get_name() == "headless":
			return
		var scale: float = float(context.get("haptics_scale", 1.0)) * falloff
		if scale <= 0.01 or profile.haptics_duration <= 0.0:
			return
		var weak: float = clampf(profile.haptics_weak * scale, 0.0, 1.0)
		var strong: float = clampf(profile.haptics_strong * scale, 0.0, 1.0)
		if weak > 0.01 or strong > 0.01:
			Input.start_joy_vibration(0, weak, strong, profile.haptics_duration)
