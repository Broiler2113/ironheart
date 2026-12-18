class_name ImpactProfile
extends Resource
## Impact feedback profile per weapon, enemy attack, explosion or movement
## event (spec v2.1 4.1, 4.2). Defaults are neutral (0); real values live in
## data/impact/impact_bank.tres (or per-profile overrides in data/impact/profiles/).
## See docs/TUNING.md.

@export var id: StringName = &""
@export var category: StringName = &""
@export var weapon_class: StringName = &""
@export var base_energy: float = 0.0
@export var tier: int = 0

@export_group("CameraImpact")
@export var camera_trauma: float = 0.0
@export var camera_kick: Vector3 = Vector3.ZERO  ## pitch, yaw, roll kick (deg)
@export var camera_fov_punch: float = 0.0
@export var camera_duration: float = 0.0
@export var camera_directional: float = 0.0
@export var camera_falloff_range: float = 0.0

@export_group("CockpitImpact")
@export var cockpit_flash_color: Color = Color.BLACK
@export var cockpit_flash_energy: float = 0.0
@export var cockpit_flash_duration: float = 0.0
@export var cockpit_rattle: float = 0.0
@export var cockpit_sparks: int = 0
@export var cockpit_hud_glitch: float = 0.0

@export_group("AudioImpact")
@export var audio_layers: Array[StringName] = []
@export var audio_rumble: StringName = &""
@export var audio_duck_db: float = 0.0
@export var audio_duck_duration: float = 0.0
@export var audio_concussion_radius: float = 0.0
@export var audio_concussion_duration: float = 0.0

@export_group("VfxImpact")
@export var vfx_muzzle: StringName = &""
@export var vfx_impact: StringName = &""
@export var vfx_shockwave: StringName = &""
@export var vfx_scale: float = 0.0
@export var vfx_dust_blast: float = 0.0

@export_group("PhysicsImpact")
@export var physics_impulse: float = 0.0
@export var physics_knockback: float = 0.0
@export var physics_joint_kick: float = 0.0

@export_group("DestructionImpact")
@export var shockwave_radius: float = 0.0
@export var shockwave_speed: float = 0.0
@export var aftershocks: int = 0

@export_group("HapticsImpact")
@export var haptics_weak: float = 0.0
@export var haptics_strong: float = 0.0
@export var haptics_duration: float = 0.0


## True when every profile field sits within sane, safe operational bounds.
func is_sane() -> bool:
	if id == &"":
		return false
	if tier < ImpactEvent.Tier.LIGHT or tier > ImpactEvent.Tier.MASSIVE:
		return false
	if base_energy < 0.0 or base_energy > 100000.0:
		return false
	if camera_trauma < 0.0 or camera_trauma > 1.5:
		return false
	if absf(camera_fov_punch) > 25.0 or camera_duration < 0.0 or camera_duration > 5.0:
		return false
	if camera_directional < 0.0 or camera_directional > 1.0 or camera_falloff_range < 0.0:
		return false
	if cockpit_flash_energy < 0.0 or cockpit_flash_energy > 20.0 or cockpit_flash_duration < 0.0 or cockpit_flash_duration > 2.0:
		return false
	if cockpit_rattle < 0.0 or cockpit_rattle > 10.0 or cockpit_sparks < 0 or cockpit_sparks > 64:
		return false
	if cockpit_hud_glitch < 0.0 or cockpit_hud_glitch > 2.0:
		return false
	if audio_duck_db > 0.0 or audio_duck_db < -24.0 or audio_duck_duration < 0.0 or audio_duck_duration > 5.0:
		return false
	if audio_concussion_radius < 0.0 or audio_concussion_duration < 0.0 or audio_concussion_duration > 5.0:
		return false
	if vfx_scale < 0.0 or vfx_scale > 10.0 or vfx_dust_blast < 0.0 or vfx_dust_blast > 5.0:
		return false
	if physics_impulse < 0.0 or physics_knockback < 0.0 or physics_joint_kick < 0.0 or physics_joint_kick > 10.0:
		return false
	if shockwave_radius < 0.0 or shockwave_speed < 0.0 or aftershocks < 0 or aftershocks > 6:
		return false
	if haptics_weak < 0.0 or haptics_weak > 1.0 or haptics_strong < 0.0 or haptics_strong > 1.0 or haptics_duration < 0.0 or haptics_duration > 3.0:
		return false
	return true
