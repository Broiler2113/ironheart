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
heat per shot by its square root. `melee` is the pile bunker, `punch` the
fists (`MechMelee`); a punch or bunker hits the monster part nearest the fist
inside a sphere `reach * 0.6` wide centred `reach * 0.45` along the aim.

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
| windup, active, recovery, reach | punch, melee | Windup to the hit (drawn back, then thrown), hit window, recovery, reach (m) from the fist |
| cooldown | punch, melee | Punch: pause after a full chain. Bunker: cooldown after a strike |
| combo_hits, combo_window, combo_finisher_mult | punch | Chain length, seconds after a punch to continue it, damage/poise multiplier of the last punch |
| hold_time | melee | Seconds the melee button is held before it drives the bunker instead of punching |
| staggered_mult, grabbed_mult | punch, melee | Damage multipliers vs. staggered / grabbed parts |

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

## Monster AI — `data/monster/monster_stats.tres` (`MonsterStats`, AI fields)

`MonsterBrain` decides (states, attack choice, phases); `MonsterAI` acts it
out. An available attack's selection weight is
`weight * variety_penalty^(uses among the last variety_memory) * (1 + stale_weight * min(time since last use / stale_time, 1))`,
then `* novelty_weight` until first used, `* in_band_weight` when the mech is
in one of its bands, `* flank_weight` (`prefers_flank`, mech more than
`flank_angle_deg` off the nose), `* (1 + pressure * pressure_gap_weight)`
(gap closers) and `* stunned_grab_weight` (grab on a stunned mech).

| Field | Purpose |
|---|---|
| walk_speed, turn_rate_deg, limp_speed_mult, avoid_distance | Movement; building-avoidance look-ahead |
| band_close, band_mid | Close below band_close, mid below band_mid, far beyond |
| intro_time, transition_time | Roar intro; phase transition (invulnerable) |
| attack_interval, attack_speed | Per phase: pause after recovery; windup/recovery speed-up |
| combo_windup_mult | Windup of each follow-up combo hit |
| replan_time | Re-roll the planned attack if its band isn't reached in time |
| variety_memory, variety_penalty, stale_time, stale_weight, novelty_weight | Repeat penalty, staleness bonus, first-use bonus |
| in_band_weight, flank_angle_deg, flank_weight, stunned_grab_weight | Situational weights |
| pressure_rise, pressure_decay, pressure_interval_mult, pressure_gap_weight | Pressure builds while the mech stays far: shorter pauses, more gap closers |
| charge_stun_time | Stun when a charge hits a tall building |
| broken_head_tracking_mult | Windup tracking once the head is broken |

## Attacks — `data/monster/attacks/*.tres` (`AttackStats`)

Listed in `MonsterStats.attacks`. Difficulty `telegraph_mult` scales every
windup, `monster_damage_mult` every hit on the mech (acid pools included).
Moveset: claw_swipe (3-hit combo from phase 3), tail_sweep, stomp (phase 1+);
acid_spit, charge, roar (2+); grab (3+); core_beam (4); wounded_rage (an arm
lost) and thrash (jaw broken).

| Field | Purpose |
|---|---|
| id, shape, pose | Identity; hit shape (arc, sweep, ring, projectile, charge, grab, beam); body animation |
| min_phase, max_phase, bands, requires, weight | When it can be picked: phases, range bands, part condition (arm, tail, jaw, arm_lost, jaw_broken, core_open), base weight |
| windup, active, recovery, cooldown | Seconds |
| tracking_deg | Turn rate toward the mech during the windup |
| combo_hits, combo_min_phase | Hits per attack from that phase on |
| damage, damage_type, knockback, mech_stagger, emp_time | Effect on the mech |
| reach, arc_deg, speed | Shape size, sweep arc, ring/projectile/charge speed |
| building_damage, dodge_by_boost | Damage to buildings in the path; boosting avoids the hit |
| prefers_flank, gap_closer | Selection hints |
| struggle_time, struggle_step, struggle_drain, escape_damage | Grab: hold time, progress per boost press, decay per second, arm damage on escape |
| pool_radius, pool_time, pool_dps | Acid pools left by the spit |
| telegraph_fx, telegraph_sfx | Windup effect and sound slots |
