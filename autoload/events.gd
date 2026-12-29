extends Node
## Global signal bus. Signals only, no state. Emitters and listeners never
## reference each other directly for cross-system events.
@warning_ignore_start("unused_signal")

# --- combat / feedback ---
## kind: &"armor", &"flesh", &"weak", &"building", &"shield"
signal hit_confirmed(kind: StringName, world_pos: Vector3, damage: float)
## Adds camera trauma; listeners attenuate by distance from world_pos.
signal camera_trauma(amount: float, world_pos: Vector3)
signal explosion(world_pos: Vector3, radius: float, damage: float)
signal impact_triggered(event: RefCounted)
signal shockwave_pulse(world_pos: Vector3, radius: float, energy: float, speed: float, aftershocks: int)

# --- mech ---
## How hectic the fight is, 0..1 (AttentionManager; the radio and the music listen).
signal intensity_changed(value: float)
signal mech_damaged(component: StringName, amount: float, damage_type: int, world_pos: Vector3)
signal mech_component_destroyed(component: StringName)
signal mech_repair_started(component: StringName)
signal mech_repaired(component: StringName)
signal mech_overheated
signal mech_shield_blocked(perfect: bool)
signal mech_shield_broken
signal mech_boosted
## The mech plowed through a building, smashing `cells`.
signal mech_plowed(building: Node, cells: int)
signal mech_footstep(world_pos: Vector3, side: int)
signal weapon_fired(weapon: StringName)
signal emp_hit(duration: float)
## uv in 0..1 glass space, strength 0..1
signal glass_impact(uv: Vector2, strength: float)
## kind: &"blood", &"acid", &"dirt"
signal glass_splatter(kind: StringName, amount: float)

# --- monster ---
signal monster_part_damaged(part_id: StringName, amount: float, hp_fraction: float)
signal monster_part_broken(part_id: StringName)
signal monster_part_severed(part_id: StringName, world_pos: Vector3)
signal monster_state_changed(old_state: int, new_state: int)
signal monster_telegraph(attack_id: StringName, world_pos: Vector3)
signal monster_attack_started(attack_id: StringName)
signal monster_staggered(collapsed: bool)
signal monster_footstep(world_pos: Vector3, strength: float)
signal monster_died
## The monster crossed a cue level of resistance to a damage category
## (MonsterAdaptation.Category); level is the meter, 0..1 of the cap.
signal monster_adapted(category: int, level: float)
signal monster_landed(world_pos: Vector3)  ## the dead body hits the ground at the end of the death sequence

# --- fight flow ---
signal phase_changed(old_phase: int, new_phase: int)
signal support_called(id: StringName, target: Vector3)
signal support_intercepted(id: StringName)
signal fight_started
signal fight_won
signal fight_lost(reason: StringName)
signal comms(text: String, duration: float)
## Weather (WeatherManager): a change is coming in `seconds`, then it is done;
## lightning struck at `pos`.
signal weather_warning(next: StringName, seconds: float)
signal weather_changed(weather: StringName)
signal lightning_strike(pos: Vector3)
signal objective_changed(text: String)
signal condition_event(event_id: StringName, subject: String)
signal enemy_lock_warning(active: bool, source_pos: Vector3)
signal enemy_mech_defeated(enemy_mech: Node, ejected: bool)
signal enemy_component_disarmed(enemy_mech: Node, component: StringName, module: RefCounted, clean: bool)
signal grapple_started(part_id: StringName)
signal grapple_finished(part_id: StringName, success: bool)

# --- city ---
signal building_damaged(building: Node, cells_destroyed: int)
signal building_collapse_started(building: Node, world_pos: Vector3, mass: float)
signal building_destroyed(building: Node)
signal hazard_triggered(kind: StringName, world_pos: Vector3)
signal power_failure(world_pos: Vector3, radius: float)
## The world moved by -by to keep the mech near the origin (WorldOrigin).
signal origin_shifted(by: Vector3)

@warning_ignore_restore("unused_signal")
