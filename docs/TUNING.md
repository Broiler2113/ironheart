# Tuning reference

Every gameplay number lives in a `Resource` saved under `data/`. Script
defaults are neutral (zero), so a value missing from a `.tres` file shows up
immediately in tests rather than silently falling back to a hidden default.

## Difficulty — `data/difficulty/difficulty_*.tres` (`DifficultyPreset`)

| Field | Purpose | Safe range |
|---|---|---|
| monster_damage_mult | Scales all monster damage to the mech | 0.5 – 2.0 |
| monster_hp_mult | Scales every monster part's max HP | 0.5 – 2.0 |
| telegraph_mult | Scales attack windup (telegraph) durations | 0.6 – 1.6 |
| heat_dissipation_mult | Scales mech passive and vent heat loss | 0.6 – 1.6 |
| repair_charges | Repair charges per fight | 0 – 6 |

## Quality tiers — `data/settings/quality_*.tres` (`QualityPreset`)

| Field | Purpose |
|---|---|
| sdfgi, ssao, ssr, volumetric_fog, glow, fog | Environment toggles |
| shadow_distance, shadow_atlas_size | Directional shadow reach and resolution |
| msaa | 0 = off, 1 = 2x, 2 = 4x |
| particle_mult | Scales particle amounts of every pooled effect |
| max_gpu_particles | Budget of simultaneously emitting particles |
| debris_cap | Hard cap of pooled debris rigid bodies |
| decal_cap | Size of the blood/crack decal pool |

## Mech — `data/mech/mech_stats.tres` (`MechStats`)

Grouped in the inspector: Movement, Torso and head, Boost, Camera, Power,
Heat, Shield, Repair, City collisions. Power multipliers follow
`0.5 + 0.5 * share * pool_mult / (1/3)`: a balanced split gives 1.0 on every
system, a 0.55 share gives about 1.33, a 0.2 share 0.8.

| Field | Purpose |
|---|---|
| preset_weapons / _shield / _mobility / _balanced | Weapons, shield, mobility shares per preset (normalised) |
| preset_transition_time | Seconds to blend between presets (spec: 0.6) |
| fine_step | Share moved by Ctrl + 1/2/3 |
| heat_max, heat_warning | Overheat point and warning threshold |
| heat_dissipation, vent_dissipation_mult | Passive heat loss per second; multiplier while venting |
| overheat_duration, heat_after_overheat | Shutdown length and heat level after it |
| vent_move_mult | Walk/turn multiplier while venting |
| shield_capacity, shield_regen, shield_regen_delay, shield_drain | Shield pool, regen per second (scaled by shield power), delay after use, drain while raised |
| shield_arc_deg, shield_radius | Front arc covered and bubble radius around the torso |
| shield_melee_absorb | Share of melee damage the shield absorbs |
| shield_break_recharge | Seconds offline after an overload |
| perfect_block_window | Seconds after raising during which a block is perfect |

## Weapons — `data/mech/weapon_stats_*.tres` (`WeaponStats`)

Weapons power scales rotary fire rate and plasma charge speed linearly and
heat per shot by its square root.

| Field | Used by | Purpose |
|---|---|---|
| damage, damage_type, poise | all | Hit damage, `DamageInfo.Type`, stagger build-up |
| building_mult, sever_mult | all | Multipliers vs. buildings and severable parts |
| heat_per_shot | all | Heat per round / missile / full-charge bolt / strike |
| projectile_speed, max_range, blast_radius | rotary, missiles, plasma | Travel speed (m/s), range (m), splash radius (m) |
| fire_rate, spin_up | rotary | Rounds per second at full spin; spin-up seconds |
| spread_min_deg, spread_max_deg, spread_growth_deg, spread_recovery_deg | rotary | Cone growth under sustained fire and recovery |
| ammo_max, ammo_regen_time | missiles | Magazine and seconds per regenerated missile |
| salvo_min, salvo_max, salvo_grow_time | missiles | Salvo size grows while the lock is held |
| lock_time, lock_cone_deg | missiles | Seconds to lock (times sensor penalty); cone the part must stay in |
| homing_turn_rate, launch_interval | missiles | Turn rate (rad/s); stagger between launches |
| charge_time, min_charge, cooldown | plasma | Full charge seconds; minimum charge to fire; cooldown |
| windup, cooldown, reach | melee | Strike delay, recovery, reach (m) |
| staggered_mult, grabbed_mult | melee | Damage multipliers vs. staggered / grabbed parts |

## Monster — `data/monster/monster_stats.tres` (`MonsterStats`)

Each part is a `MonsterPartStats` sub-resource. Damage to a part:
`raw = amount * type_mult * zone_mult * (sever_mult if severable) * (core_mult if core) * (vs_staggered_mult if melee on a downed monster)`,
then `max(raw * (1 - armor_pct) - armor_flat, raw * min_damage_share)`.
Difficulty `monster_hp_mult` scales every part's `max_hp`.

| Part field | Purpose |
|---|---|
| max_hp | Part HP before the difficulty multiplier |
| armor_pct, armor_flat | Percentage then flat reduction per hit |
| mult_kinetic / _acid / _explosive / _shock | Per-damage-type multipliers |
| weight | Share of the overall health bar (all parts sum to 100) |
| severable | Detaches as a rigid body at 0 HP (arms, tail) |
| armored | Hits read as armor (plates) |
| regenerates | Legs: regrow after a quiet spell and after a collapse |

| Monster field | Purpose |
|---|---|
| min_damage_share | Chip damage that always passes armor |
| core_protected_mult, core_exposed_mult | Core multiplier with all plates intact (ramps to 1 as plates break) and once exposed |
| eye_mult, torso_mult | Weak-point eyes; hide hits that go to the core |
| poise_threshold, poise_recovery, poise_recovery_delay | Stagger build-up and decay |
| stagger_time, sever_stagger_time, tailless_poise_mult | Stagger lengths; balance after losing the tail |
| collapse_time, leg_restore_after_collapse | Collapse on leg loss and the HP the leg regrows to |
| leg_regen_rate, leg_regen_delay, leg_regen_cap, limp_threshold | Slow leg regrowth and limping |
| phase_thresholds | Overall health where phases 2, 3 and 4 begin |
