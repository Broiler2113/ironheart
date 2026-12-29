# Tuning reference

Every gameplay number lives in a `Resource` saved under `data/`. Script
defaults are neutral (zero), so a value missing from a `.tres` file shows up
immediately in tests rather than silently falling back to a hidden default.
`tests/unit/test_tuning_doc.gd` fails when a tuning resource gains a field
this file does not name.

Safe ranges are design judgement around the shipped value, which is the one
the automated fight plays: inside them the system keeps working as intended
(fair telegraphs, no tunnelling through walls, budgets held). Tables without
a range column list identities, looks and layout values with no gameplay
range, or say so per row. After changing anything that sets the fight's pace,
rerun `playthrough_win` and `playthrough_idle`: they fail if the bot can no
longer win with the finisher in 4 to 20 minutes, or an idle mech stops
losing.

## Difficulty — `data/difficulty/difficulty_*.tres` (`DifficultyPreset`)

| Field | Purpose | Safe range |
|---|---|---|
| monster_damage_mult | Scales all monster damage to the mech | 0.5 – 2.0 |
| monster_hp_mult | Scales every monster part's max HP | 0.5 – 2.0 |
| telegraph_mult | Scales attack windup (telegraph) durations | 0.6 – 1.6 |
| heat_dissipation_mult | Scales mech passive and vent heat loss | 0.6 – 1.6 |
| repair_charges | Repair charges per fight | 0 – 6 |
| display_name | Preset name (the settings menu labels its options itself) | — |

## Quality tiers — `data/settings/quality_*.tres` (`QualityPreset`)

| Field | Purpose |
|---|---|
| display_name | Tier name in the debug overlay |
| sdfgi, ssao, ssr, volumetric_fog, glow, fog | Environment toggles |
| shadow_distance, shadow_atlas_size | Directional shadow reach and resolution |
| shadow_splits | Sun shadow cascades (2 or 4): each cascade draws every caster in it again |
| fineness | 0 to 3: how finely shadow edges, ambient occlusion and the light under a kaiju's skin are sampled (`EnvironmentBuilder.apply_quality`); from 2 a shadow's edge softens the farther it falls |
| mirror | Size of the mirrored picture (`MirrorView`: water, ice, wet streets) as a share of the 3D render resolution; 0: they mirror the sky alone |
| msaa | 0 = off, 1 = 2x, 2 = 4x |
| particle_mult | Scales particle amounts of every effect and the EffectBudget (spec v2.3 7.6: Low 0.35, Medium 1, High 1.5, Ultra 2.5) |
| debris_cap | Hard cap of awake rigid bodies; the debris pool gets this minus `DebrisPool.PART_RESERVE` (8) for severed monster parts and plates |
| decal_cap | Size of the projected decal pool (spec v2.2 3.4: 80 / 200 / 400 / 600); older decals bake into flat quads that stay on the map |
| texture_mipmap_bias | Runtime texture mipmap bias (positive downsizes texture mips on Low/Medium to save VRAM) |
| mesh_lod_threshold | Viewport mesh LOD pixel threshold (higher switches to coarser LODs earlier) |
| tree_detail | Trees nearer than this (m) are drawn whole, farther ones as their two far cards (`TreeKit`) |
| lamp_reach | Street lamps nearer than this (m) really light what is round them; from there on each is a point of light and a painted pool on the ground (`StreetLamps`) |
| render_scale | 3D render resolution share of the output; below 1.0 the image is upscaled with FSR2 (spec v2.3 2.1: 0.75 on Medium). The governor's ceiling |
| ambient_life | Share of `AmbientConfig`'s traffic and crowds (0.3 / 0.6 / 1 / 1); the governor's AMBIENT knob scales it further at runtime |

Shipped values (checked against the `.tres` files by `tests/unit/test_vfx.gd`,
which also checks that applying a tier sets them on the renderer and the VFX
manager):

| Tier | SDFGI | SSAO | SSR | Volumetric fog | Glow | Fog | Shadow distance | Shadow atlas | Shadow splits | MSAA | Particles | Debris cap | Decal cap | Mip bias | Mesh LOD | Render scale | Trees | Mirror | Fineness |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| Low | off | off | off | off | on | on | 150 | 2048 | 2 | 0 | 0.35 | 60 | 80 | 1.0 | 3.5 | 0.6 | 60 | 0 | 0 |
| Medium | off | on | off | on | on | on | 300 | 4096 | 2 | 0 | 1.0 | 100 | 200 | 0.5 | 2.0 | 0.75 | 110 | 0.5 | 1 |
| High | on | on | on | on | on | on | 400 | 4096 | 4 | 0 | 1.5 | 150 | 400 | 0.0 | 1.0 | 1.0 | 160 | 0.75 | 2 |
| Ultra | on | on | on | on | on | on | 600 | 8192 | 4 | 2 | 2.5 | 220 | 600 | -0.25 | 0.75 | 1.0 | 220 | 1.0 | 3 |

Medium is the default tier (the spec's 60 FPS target on a mid-range GPU).
Every tier also uses the cheaper renderer settings in `project.godot`
(half-resolution GI, 8 SDFGI probe rays, no SSR roughness blur, 48^3
volumetric fog) and `EnvironmentBuilder`'s coarse SDFGI cells
(0.8 m, no occlusion) and 32 SSR steps.

`debris_cap` is a performance budget (at most 150 awake rigid bodies on High,
60 on Low); live particles are the EffectBudget's (`data/vfx/effect_budget.tres`:
`PerfBudgets` sustained and peak times `particle_mult`);
raise them only together with the target hardware. `tests/scenarios/perf_budget.tscn`
fights on High through three building collapses and a debris storm and fails
if either budget, the 2 ms integrity and collider budgets, or the frame-time
limits are broken (see the README's Performance section).

## Mech — `data/mech/mech_stats.tres` (`MechStats`)

Grouped in the inspector: Movement, Torso and head, Boost, Jump jets, Slide
and air slam, Camera, Power, Heat, Shield, Damage, Repair, City collisions,
Grapple and finisher. The movement numbers are spec v2 7.1's starting
values (cruise 28, sprint 45, dash 100 m/s for 0.35 s with 3 charges and 4 s
recharge, jets to 40 m, legs 120°/s); `mech_movement` checks the HUD
readout against them. Power multipliers follow
`0.5 + 0.5 * share * pool_mult / (1/3)`: a balanced split gives 1.0 on every
system, a 0.55 share gives about 1.33, a 0.2 share 0.8.

| Field | Purpose | Safe range |
|---|---|---|
| cruise_speed, sprint_speed | Top speed on the legs and holding sprint (forward only), m/s at balanced mobility power | 20 – 35, 35 – 55 |
| accel_time, sprint_accel_time, decel_time | Seconds from standstill to cruise, from cruise to sprint (slower, spec), and from cruise to a stop: the mech's weight | 0.6 – 1.4, 1 – 2.5, 0.6 – 1.4 |
| seize_time | Seconds from cruise to a stop once the mech is disabled (overheated, signal lost, stunned, held) and its legs lock | 0.1 – 0.6 |
| air_control | Share of that acceleration left in the air | 0.15 – 0.6 |
| leg_turn_rate_deg | Leg (heading) turn rate, degrees per second | 80 – 150 |
| gravity | Fall acceleration (m/s²); above g so the mech lands heavily | 20 – 40 |
| stride_length | Metres per step: footstep sound, shake and crush rhythm, leg swing | 10 – 18 |
| torso_yaw_limit_deg, torso_pitch_min_deg, torso_pitch_max_deg | How far the torso aims off the legs; 180 or more turns the cockpit all the way round (the default, 360) | 90 – 360, -35 – -15, 25 – 45 |
| torso_response, heavy_torso_mult | Seconds the torso trails a steady aim turn (critically damped; spec v2.2 2.4 caps baseline builds at 0.08), and its multiplier for heavy builds | 0.04 – 0.08, 1.0 – 1.33 |
| mouse_deg_per_px, stick_deg_per_sec | Aim speed before the settings menu's sensitivity | 0.04 – 0.15, 70 – 160 |
| head_yaw_limit_deg, head_pitch_limit_deg, head_return_speed | Free look (Alt) limits and how fast the head recentres | 50 – 90, 25 – 50, 3 – 10 |
| panel_pitch_deg, panel_ease_time | Panel mode (hold Ctrl): how far the head looks down at the console, and how fast | 20 – 40, 0.15 – 0.4 |
| panel_cursor_speed | Hand cursor speed on the stick (screen heights per second) | 0.5 – 1.5 |
| panel_break_damage | A cockpit hit this big breaks a random panel control (its hotkey still works) | 60 – 250 |
| boost_speed, boost_duration | Dash burst speed (m/s, easing to 55% by the end) and length (s) | 70 – 120, 0.25 – 0.5 |
| boost_charges, boost_recharge, boost_damaged_regen_mult | Dash charges, seconds to rebuild one (one at a time, scaled by mobility power), the rebuild rate with damaged legs | 2 – 4, 2.5 – 6, 0.3 – 0.8 |
| boost_invuln_window, boost_invuln_enabled | I-frames at the start of a dash (the bot pilot's dodges rely on them) | 0.1 – 0.25 |
| jet_climb_speed, jet_accel | Jump-jet climb speed (m/s) and how fast thrust reaches it (no gravity while firing) | 15 – 30, 30 – 70 |
| jet_max_height | Most height gained over the takeoff point; the climb eases into a hover over its last 10 m | 25 – 60 |
| jet_burn_time, jet_refill_time | Seconds of thrust in a full tank; seconds to refill it, on the ground only | 1.5 – 4, 2 – 5 |
| slide_time, slide_friction, slide_cooldown | Slide length (s), speed it loses per second (m/s²; it keeps the rest), seconds before the next | 0.6 – 1.4, 3 – 12, 0.6 – 2 |
| slide_drop | How far the body drops in a slide (m): the hitboxes and the cockpit go with it | 4 – 8 |
| slam_dive_speed, slam_radius, slam_damage, slam_cooldown | Air slam (slide in the air): dive speed, landing shockwave radius and damage (Combat.explode falloff), cooldown | 40 – 70, 20 – 40, 150 – 400, 3 – 8 |
| step_bob, step_roll_deg, breathing_amp, boost_fov_kick | Camera bob and roll per step, idle breathing, FOV kick on a dash in horizontal degrees (all scaled by the head-bob setting where it applies) | 0 – 0.15, 0 – 1.5, 0 – 0.02, 0 – 14 |
| shake_max_deg, shake_max_offset, trauma_decay | Screen shake at full trauma, trauma lost per second (step shake is the `footstep_mech` impact profile) | 2 – 7, 0.1 – 0.3, 0.8 – 2 |
| preset_weapons, preset_shield, preset_mobility, preset_balanced | Weapons, shield, mobility shares per preset (normalised) | each share 0.15 – 0.6 |
| preset_transition_time | Seconds to blend between presets (spec: 0.6) | 0.3 – 1 |
| fine_step | Share moved by Ctrl + 1/2/3 | 0.05 – 0.15 |
| heat_max, heat_warning | Overheat point and warning threshold | 100, 70 – 90 |
| heat_dissipation, vent_dissipation_mult | Passive heat loss per second; multiplier while venting | 8 – 18, 2 – 5 |
| overheat_duration, heat_after_overheat | Shutdown length and heat level after it | 2 – 5, 40 – 70 |
| vent_move_mult | Walk/turn multiplier while venting | 0.25 – 0.6 |
| shield_capacity, shield_regen, shield_regen_delay, shield_drain | Shield pool, regen per second (scaled by shield power), delay after use, drain while raised | 200 – 500, 30 – 70, 0.8 – 2, 3 – 10 |
| shield_arc_deg, shield_radius | Front arc covered and bubble radius around the torso | 110 – 180, 12 – 18 |
| shield_melee_absorb | Share of melee damage the shield absorbs | 0.4 – 0.8 |
| shield_emp_mult | EMP duration multiplier when the raised shield faces the source | 0.2 – 0.7 |
| shield_break_recharge | Seconds offline after an overload | 4 – 9 |
| perfect_block_window | Seconds after raising during which a block is perfect | 0.12 – 0.3 |
| rubble_move_mult, low_building_move_mult | Speed multiplier on rubble and while it breaks through a building | 0.5 – 0.85, 0.4 – 0.75 |
| low_building_height | Buildings lower than this (m) are LOW_BUILDINGS: they do not hold the mech up; taller ones do until their wall has given way | 15 – 25 |
| building_bump_damage, building_bump_cell_damage | Walking into a tall building: damage to the mech's nearest part; of a footstep, to the props under it | 5 – 25, 100 – 400 |
| crush_radius | Footsteps crush props within 60% of it; how wide a dash plows | 4 – 8 |
| bump_speed, bump_cooldown | Speed into a wall (m/s) that counts as a bump; seconds between bumps | 3 – 6, 0.5 – 1.5 |
| plow_min_speed, plow_base_height, plow_height_per_speed, plow_weight_bonus | Plowing (`PlowRule`): from this speed the mech smashes through buildings up to base height plus height per m/s over it, times 1 + bonus at full weight capacity; a damaged building counts as tall as its standing share | 35 – 50, 20 – 40, 0.2 – 0.6, 0 – 0.5 |
| plow_speed_loss_per_cell, plow_min_speed_kept | Speed lost per cell smashed, and the least kept | 0.002 – 0.01, 0.4 – 0.8 |
| plow_damage_per_cell, plow_damage_max, plow_top | Mech damage per cell smashed, capped per contact (a frame can smash hundreds of cells); height of the path cleared (m). Only the mech's own drive plows: a shove (knockback) bumps | 0.5 – 3, 60 – 200, 25 – 35 |
| grapple_range | A downed monster's targeted arm, tail, jaw or leg (and the core, for the finisher) within this distance of the cockpit can be grappled (spec: about 18 m) | 14 – 24 |
| grapple_gain, grapple_decay, grapple_time_limit | Struggle progress per alternating melee / left alt-fire press, decay per second, seconds before the grip slips (0.09, 0.12, 6: about 3 to 5 s of steady presses) | 0.06 – 0.14, 0.05 – 0.2, 4 – 9 |
| finisher_lock_time, finisher_charge_time, finisher_recover_time | Finisher stages: lock onto the core, bunker charge, hold after the thrust | 0.5 – 1.2, 1 – 2, 1 – 2.5 |
| finisher_push | How fast (m/s) the thrust throws the mech back, so that the body does not fall on it (40 m/s2 stop it: 50 is about 30 m) | 30 – 60 |

### Weight, power and overdrive (spec v2 7.1, 7.5) — `StatResolver`, `Overdrive`

`StatResolver.resolve(base, loadout, relics)` sums the installed modules'
`weight` and `power_draw` (see Items) into a resolved copy of these stats;
the class comes from weight / `weight_capacity` (modules may change the
capacity too).

| Field | Purpose | Safe range |
|---|---|---|
| weight_capacity | Chassis capacity (t); past it, overweight strain | 80 – 140 |
| light_below, heavy_above | Weight ratio under which the mech is Light, over which it is Heavy | 0.5 – 0.7, 0.8 – 0.95 |
| light_accel_mult, heavy_accel_mult | Multiplier on the acceleration times (lower is faster) | 0.6 – 0.85, 1.2 – 1.6 |
| light_turn_mult, heavy_turn_mult | Multiplier on the leg turn rate | 1.05 – 1.25, 0.75 – 0.95 |
| class_boost_charges | Dash charges a Light mech gains and a Heavy one loses | 0 – 1 |
| light_stagger_mult, heavy_stagger_mult | Knockback and stun multiplier from monster hits | 1.1 – 1.5, 0.5 – 0.9 |
| overweight_penalty | Speed share lost per unit over capacity, growing with the excess (capped at 75%) | 0.3 – 1 |
| reactor_output | Power the modules may draw; above it every system scales by output / draw | 80 – 140 |
| overdrive_duration, overdrive_cooldown | Seconds of overdrive (V); seconds after the meltdown before it is ready again | 6 – 10, 30 – 90 |
| overdrive_speed_mult, overdrive_fire_rate_mult, overdrive_dissipation_mult | Speed, fire rate (and charge / reload) and heat dissipation while active | 1.1 – 1.3, 1.2 – 1.5, 1.5 – 3 |
| meltdown_heat | Heat added when the overdrive ends, as a share of max heat (a hot mech overheats) | 0.3 – 0.7 |
| meltdown_duration, meltdown_dissipation_mult | Seconds of slow dissipation after the meltdown, and its multiplier | 4 – 8, 0.3 – 0.7 |

### Module effects (spec v2 9) — `Mech.damage_mult`, `Mech._update_modules`

0 on the chassis; modules, affixes, sets and relics set them.

| Field | Purpose |
|---|---|
| damage_bonus | Damage dealt + this share |
| fire_damage_bonus | Fire damage + this share |
| still_damage_bonus | + this share while the mech stands still |
| rain_damage_bonus | + this share times the rain (0 – 1) |
| last_stand | + this times the structure share lost |
| reactor_rage | + this times the reactor HP share lost |
| weak_damage_bonus | Weak points take + this share more |
| aura_dps, aura_radius | Shock damage per second to monster parts within the radius (m), every 0.5 s |
| stomp_damage | Extra footstep damage to the buildings under the feet |
| repair_regen | Component HP repaired per second (most damaged working component) |
| extra_repair_charges | Repair charges on top of the difficulty's |
| phoenix | Fatal hits survived per mission (back at 15% reactor, cockpit and structure) |
| fire_resist | Share of fire damage ignored |
| thermal | 1: locks through smoke and weather, the monster glows and fog stops hiding it |
| lock_range_bonus | Lock range (m) added to the weather's |
| boost_on_break | 1: breaking a monster part refills the dash charges |
| lightning_assist | Share of storm lightning that strikes the monster instead |
| ignite_chance | Chance a fire hit sets the ground alight |
| missile_ammo_bonus | Missiles carried on top of the racks' (share; the ammo pack) |

### Damage and repair (spec 7.3) — `MechIntegrity`

Each component is a `MechComponentStats` sub-resource (`components`), with ids
matching the mech hitboxes. A hit loses `armor_pct` of its damage, then
`armor_flat`; acid scales both by the armor left after corrosion. What gets
through drains the component and the total structure. Effects start below
`damaged_threshold` and grow linearly to their full value at 0 HP.

| Component | max_hp | armor_pct | armor_flat | Below threshold | Destroyed |
|---|---|---|---|---|---|
| cockpit | 700 | 0.25 | 6 | Glass cracks, warning | Fight lost |
| sensors | 350 | 0 | 0 | HUD distortion, slower lock-on | Lock-on off, HUD fully distorted |
| torso | 1200 | 0.3 | 10 | Glass cracks, sparks in the cockpit | Hits go to the exposed reactor |
| reactor | 800 | 0.35 | 10 | Smaller power pool, slower cooling | Fight lost |
| left_arm / right_arm | 650 | 0.2 | 6 | Weapon spread | Weapon unusable |
| legs | 1000 | 0.25 | 8 | Slower travel and turn, slower dash recharge, more shake | Crawl, no dash or jets |

Hits on a destroyed arm, leg or sensor go to the torso. SHOCK damage always
lands on the sensors.

| Field | Purpose | Safe range |
|---|---|---|
| structure_max | Total structure; every hit that gets through armor drains it, 0 loses the fight | 2000 – 5000 |
| damaged_threshold | HP fraction where component effects start | 0.3 – 0.7 |
| arm_spread_mult | Arm weapon spread multiplier at 0 HP | 1.5 – 5 |
| legs_move_mult, legs_crawl_mult | Walk/turn multiplier at 0+ HP and with the legs destroyed | 0.4 – 0.8, 0.15 – 0.4 |
| legs_shake_mult | Footstep shake multiplier at 0 HP | 1 – 4 |
| boost_damaged_regen_mult | Boost regen multiplier with the legs below the threshold | 0.3 – 0.8 |
| sensor_lock_mult | Lock-on time multiplier at 0 HP | 1.5 – 4 |
| reactor_pool_mult, reactor_heat_mult | Power pool and heat dissipation multipliers at 0+ HP | 0.4 – 0.8 |
| exposed_crit_chance, exposed_crit_mult | Torso destroyed: chance a hit crits the reactor, and its multiplier | 0.1 – 0.5, 1.5 – 3 |
| acid_corrode | Armor lost per point of acid damage | 0.002 – 0.01 |
| armor_flat_cap | Largest share of a hit (after armor_pct) that flat armor can stop | 0.3 – 0.8 |
| acid_burn_dps, acid_burn_time | Burn after an acid hit (armor does not help) | 5 – 20, 2 – 6 |
| oil_spray_damage | A hit this big (before armor) on a limb or the torso sprays hydraulic oil (`oil_profile.tres`) and leaves a splat | 80 – 300 |
| repair_duration | Seconds per repair; no firing meanwhile (spec: about 4) | 3 – 6 |
| repair_amount | Max HP share one repair restores (the structure gets as much) | 0.25 – 0.5 |
| repair_cap | HP fraction a repair never goes past (nothing is fully restored) | 0.7 – 0.95 |

Repair charges per fight come from the difficulty preset. The lose triggers
are reactor at 0, cockpit at 0, or structure at 0.

## Weapons — `data/mech/weapon_stats_*.tres` (`WeaponStats`)

Arm weapons (`ArmWeapon`) fire by `behavior` and alt-fire by `alt`.
Weapons power and overdrive scale fire rate, charge speed and reloads; power
also scales heat per shot by its square root. `melee` is the pile bunker
(the plasma bunker's alt-fire), `punch` the fists (`MechMelee`); a punch or
bunker hits the monster part nearest the fist inside a sphere `reach * 0.6`
wide centred `reach * 0.45` along the aim. The six starter arm weapons are
`rotary`, `plasma`, `burst_rifle`, `marksman`, `autocannon` and `shotgun`
(`MechWeapons.ARM_WEAPONS`); the item catalog adds `minigun`, `gauss`,
`hand_cannon`, `grenade_launcher`, `flamethrower`, `acid_sprayer`, the
two-handed `siege_cannon` and the legendary `equalizer`. `missiles`,
`swarm_rack` and `cluster_rack` are shoulder pods (two racks add their
ammo and salvo).

| Field | Used by | Purpose |
|---|---|---|
| damage, damage_type, poise | all | Hit damage, `DamageInfo.Type`, stagger build-up |
| building_mult, sever_mult | all | Multipliers vs. buildings and severable parts |
| heat_per_shot | all | Heat per round / pellet blast / missile / full-charge bolt / strike |
| weight, power_draw | modules | Tonnes toward the weight class; power drawn from the reactor |
| recoil_deg | arm weapons | Camera kick per shot (degrees) |
| behavior | arm weapons | `WeaponStats.Behavior`: AUTO (held stream), BURST (bursts of `burst_count`; 1 for single shots), SHOTGUN (pellet blasts from a magazine), CHARGE (charge on hold, fire on release) |
| projectile_kind | arm weapons | `ProjectileManager.Kind` drawn and how it detonates: BULLET, MISSILE, PLASMA, ACID, SHELL (shells explode on impact and at the end of their life) |
| projectile_speed, max_range, blast_radius | firing weapons | Travel speed (m/s; spec v2.2 2.5: rifles and coilguns about 800, autocannon about 600, rotary about 700; rockets, mortars and plasma stay slow), range (m), splash radius (m) |
| projectile_radius | firing weapons | Sphere radius of the shot's precise test near a target (m): rifles 0.15, cannons and shells 0.35, pellets and coilguns 0.2, bolts 0.5-0.6, flames 1.0 |
| pierce | firing weapons | Share of the monster's armor ignored (0 – 0.8) |
| projectile_gravity | lobbed rounds | Drop (m/s²); 0 flies straight |
| nth_shot, nth_mult | firing weapons | Every nth_shot-th round deals nth_mult times the damage (0: off) |
| fire_rate, spin_up | firing weapons | AUTO: rounds per second (at full spin); BURST: bursts per second; SHOTGUN: blasts per second; spin-up seconds (0: fires at once) |
| spread_min_deg, spread_max_deg, spread_growth_deg, spread_recovery_deg | firing weapons | Cone growth under sustained fire (per second for AUTO, per shot for BURST: bursts start at `spread_min_deg`) and recovery per second; a shotgun's pellets use `spread_max_deg` |
| burst_count, burst_interval | BURST | Rounds per burst and seconds between them |
| pellets, magazine, reload_time | SHOTGUN | Pellets per blast; blasts before the reload; reload seconds |
| alt | arm weapons | `WeaponStats.Alt` on the alt button: FOCUS (a tight burst), ZOOM (held: narrower view, tighter and harder shots), AIRBURST (a shell bursting short of the aim point), SLUG (one pellet worth the whole blast), BUNKER (the pile bunker in `alt_stats`) |
| alt_count | FOCUS, AIRBURST, SLUG | Rounds one alt press queues |
| alt_damage_mult, alt_spread_mult, alt_heat_mult | alt-fire | Damage (per pellet for a slug), cone and heat multipliers of alt rounds |
| alt_blast_radius | AIRBURST | Burst radius (m); the shell bursts half of it short of the aim point |
| zoom_fov_mult | ZOOM | Field of view multiplier while zoomed |
| alt_stats | BUNKER | The strike the alt-fire drives (`weapon_stats_melee.tres`) |
| ammo_max, ammo_regen_time | missiles | Magazine and seconds per regenerated missile |
| salvo_min, salvo_max, salvo_grow_time | missiles | Salvo size grows while the lock is held |
| lock_time, lock_cone_deg | missiles | Seconds to lock (times sensor penalty); cone the part must stay in |
| homing_turn_rate, launch_interval | missiles | Turn rate (rad/s); stagger between launches |
| charge_time, min_charge, cooldown | CHARGE | Full charge seconds; minimum charge to fire; cooldown |
| windup, active, recovery, reach | punch, melee | Windup to the hit (drawn back, then thrown), hit window, recovery, reach (m) from the fist |
| cooldown | punch, melee | Punch: pause after a full chain. Bunker: cooldown after a strike |
| combo_hits, combo_window, combo_finisher_mult | punch | Chain length, seconds after a punch to continue it, damage/poise multiplier of the last punch |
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
| mult_kinetic, mult_acid, mult_explosive, mult_shock, mult_plasma, mult_fire | Per-damage-type multipliers (plasma: the plasma bunker; fire: burning ground) |
| weight | Share of the overall health bar (all parts sum to 100) |
| severable | Detaches as a rigid body at 0 HP (arms, tail) |
| armored | Hits read as armor (plates) |
| regenerates | Legs: regrow after a quiet spell and after a collapse |

| Monster field | Purpose |
|---|---|
| min_damage_share | Chip damage that always passes armor |
| core_protected_mult, core_exposed_mult | Core multiplier with all plates intact (ramps to 1 as plates break) and once exposed |
| eye_mult, torso_mult | Weak-point eyes; hide hits that go to the core |
| plate_missile_climb | Locked missiles on a back plate climb this many m per m of ground distance before diving onto it |
| poise_threshold, poise_recovery, poise_recovery_delay | Stagger build-up and decay |
| stagger_time, sever_stagger_time, tailless_poise_mult | Stagger lengths; balance after losing the tail |
| collapse_time, leg_restore_after_collapse | Collapse on leg loss and the HP the leg regrows to |
| leg_regen_rate, leg_regen_delay, leg_regen_cap, limp_threshold | Slow leg regrowth and limping |
| finisher_window | Seconds the monster stays down when a phase 4 hit takes the core to its 1 HP floor (the finisher window; a grapple or finisher in progress holds it down) |
| phase_thresholds | Overall health where phases 2, 3 (and 4) begin: two values make the 3-phase template, three an apex fight; the last phase opens the core for the finisher |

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
| reach_height | Highest the mech's feet can be above the monster's for melee, grabs, charges and ground waves to land; above it the monster uses ranged attacks or topples the building the mech stands on |
| band_close, band_mid | Close below band_close, mid below band_mid, far beyond |
| intro_time, transition_time | Roar intro; phase transition (invulnerable) |
| transition_smash_range, transition_smash_damage | Phase 2 set piece: the nearest standing building within range takes this damage at its point nearest the monster |
| attack_interval, attack_speed | Per phase: pause after recovery; windup/recovery speed-up |
| combo_windup_mult | Windup of each follow-up combo hit |
| replan_time | Re-roll the planned attack if its band isn't reached in time |
| variety_memory, variety_penalty, stale_time, stale_weight, novelty_weight | Repeat penalty, staleness bonus, first-use bonus |
| in_band_weight, flank_angle_deg, flank_weight, stunned_grab_weight | Situational weights |
| pressure_rise, pressure_decay, pressure_interval_mult, pressure_gap_weight | Pressure builds while the mech stays far: shorter pauses, more gap closers |
| charge_stun_time | Stun when a charge hits a tall building |
| crush_radius, crush_ahead | The rubble it wades through while it moves: how far around, how far ahead (what stands breaks on its limbs whatever these say: `Contact`) |
| broken_head_tracking_mult | Windup tracking once the head is broken |

## Monster adaptation — `data/monster/monster_stats.tres` (`MonsterStats`, "Adaptation")

Damage taken per category (kinetic, explosive, plasma, fire, shock, acid,
melee) over a rolling window; a category above the threshold share fills its
meter, which drains once it drops (`MonsterAdaptation`). Only a full meter
cuts that category's damage, by `adapt_cap`. The HUD and the monster screen
show the fullest meter as a percentage.

| Field | Purpose | Safe range |
|---|---|---|
| adapt_window | Seconds of damage history | 15 to 60 |
| adapt_threshold | Share of that damage a category needs to build resistance | 0.4 to 0.7 |
| adapt_build | Meter per second at a share of 1 (in resistance units: full at adapt_cap) | 0.01 to 0.05 |
| adapt_decay | Meter lost per second under the threshold (same units) | 0.01 to 0.05 |
| adapt_cap | Damage cut in a fully adapted category; nothing before it is full | 0.2 to 0.5 |
| adapt_min_damage | Window damage before anything adapts | 300 to 2000 |
| adapt_cues | Meter levels (fractions of the cap) that play the cue | 0.25 to 1 |

## Monster gore and death — `data/monster/monster_stats.tres` (`MonsterStats`, "Gore and death")

Hit gore scale is `clamp(sqrt(damage / gore_ref_damage), 0.3, 3)`: a rotary
round gives about 0.3, a punch 1, the pile bunker 2, a plasma bolt 3. The
wound shader opens each part by `1 - hp fraction`.

| Field | Purpose |
|---|---|
| gore_ref_damage | Damage that gives a scale-1 blood puff |
| gore_heavy_damage | From this damage a hit adds a spray, bone shards and a ground splat |
| heart_hz | Heartbeats a second its wounds surge with |
| clot_time | Seconds until a wound has closed to a third (big ones take longer) |
| death_bursts, death_burst_interval | Death: wounds burst open one by one (the third tears a limb off) |
| death_fall_start, death_fall_time | When the body starts to topple sideways, and how long the fall takes |
| death_crush_damage, death_crush_radius | Damage to buildings and props at four points along the fall line on landing |

Effect pools, light flashes and particle layers are in
`scripts/vfx/effect_library.gd` (`SPECS`, `CONTINUOUS`); the gore setting's
Reduced ratio is `VfxManager.REDUCED_RATIO`.

### Fluids — `data/vfx/blood_profile.tres`, `oil_profile.tres` (`FluidProfile`)

A fluid's look by age (spec v2.2 3.2): its particles (lit sprites from
`assets/textures/blood/`), decals, pools and the windshield's blood take
these colours; decals darken and lose their gloss as they dry. Blood is
always red: monster skin tints never reach it.

| Field | Purpose |
|---|---|
| fresh, venous, dried | Colour when it lands, once it has spread, once dry |
| venous_time | Seconds from fresh to venous |
| dry_time | Seconds from venous to dried (30 to 90 for blood) |
| fresh_roughness, dry_roughness | Gloss wet and dry (decals switch at half dry) |
| specular | Specular of the lit particles |

## Attacks — `data/monster/attacks/*.tres` (`AttackStats`)

Listed in `MonsterStats.attacks`. Difficulty `telegraph_mult` scales every
windup, `monster_damage_mult` every hit on the mech (acid pools included).
Moveset: claw_swipe (3-hit combo from phase 3), tail_sweep, stomp (phase 1+);
acid_spit, charge, roar (2+); grab (3+); core_beam (4); wounded_rage (an arm
lost) and thrash (jaw broken). Generated monsters' abilities add
fire_breath (a beam from the jaw, pose breath, fire) and shock_aura (a ring
from the head, pose aura, shock); their phases are clamped to the 3-phase
template.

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
| armor_check | Cover or the shield is the answer: the validator asks for no dodge (core_beam) |
| prefers_flank, gap_closer | Selection hints |
| struggle_time, struggle_step, struggle_drain, escape_damage | Grab: hold time, progress per boost press, decay per second, arm damage on escape |
| pool_radius, pool_time, pool_dps, pool_building_dps | Acid pools left by the spit; damage per second to cells and props in them |
| telegraph_fx, telegraph_sfx | Windup effect and sound slots |

## Monster generator — `data/monster/monster_gen.tres` (`MonsterGenConfig`, `BodyPlan`, `SizeClass`, `PartVariant`, `AbilityDef`, `TraitDef`)

Spec v2 11.1-11.2 (M17), sizes from spec v2.3 3.1. A run's mission fields its map node's monster
(`MonsterGenerator.for_node`, see Run map); Quick fight keeps the
hand-made monster. Steps: size class (by region weights),
body plan, one part type per slot, abilities, traits, behaviour profile,
then every attack through `AttackValidator` at the hardest telegraph
(unfair ones are slowed by `repair_step` up to `repair_tries` times, then
dropped). Abilities unlock one per phase (the first from phase 1; ones
whose attacks need the core open come last). Every plan keeps the twelve
part ids; a body of scale 1 is the 65 m hand-made monster. A monster's
standing height is rolled from its size class (never under the mech's
30 m, `MonsterGenerator.MIN_HEIGHT`) and its body scale is that height
over its plan's `height`.

| MonsterGenConfig field | Purpose | Safe range |
|---|---|---|
| base | The `MonsterStats` every monster starts from (parts, AI, gore) | monster_stats.tres |
| moveset | Attacks any monster may have (plans and sizes ban some) | — |
| plans, sizes, parts, abilities, traits | The libraries below | — |
| ability_count, trait_count | How many of each (inclusive) | 1 – 3, 1 – 2 |
| phase_thresholds | The 3-phase template (overall health at which phases 2 and 3 start) | 0.65, 0.3 |
| aggression | Range rolled; divides the attack interval, multiplies pressure_rise | 0.7 – 1.4 |
| patience | Range rolled; multiplies replan_time | 0.6 – 1.6 |
| preferred_band_weight | Weight multiplier for attacks from the rolled favourite range band | 1 – 2 |
| min_reach_margin | Shortest melee reach past body_radius + mech radius (m) | 4 – 10 |
| repair_step, repair_tries | Windup and recovery growth per repair, and how many before an attack is dropped | 1.05 – 1.25, 4 – 12 |
| name_first, name_last | Name syllables | — |

| BodyPlan field | Purpose | Safe range |
|---|---|---|
| id, display_name | Name in the briefing | — |
| style | BIPED, QUADRUPED (torso level, arms as forelegs), SERPENTINE (upright torso on two ground coils that are its legs, nine tail segments), FLYER (biped frame with wings; hovers between attacks) | — |
| part_names | Part id -> name on the HUD and status screen | — |
| banned | Attack ids it cannot make (quadruped: grab; serpent: stomp) | — |
| hp_mult, walk_speed_mult | Part HP and pace against the size class | 0.8 – 1.3 |
| weight | Roll weight | 0 – 2 |
| height | Standing height of the plan's layout at body scale 1 (m), the lowest over its part variants; `test_monster_generator` measures the built body against it | biped 65, quadruped 52.5, serpentine 47, flyer 59.5 |
| fly_height | FLYER: hover height in metres at body scale 1 (times the body scale); it lands to melee | 20 – 40 |

| SizeClass field | Purpose | Safe range |
|---|---|---|
| id, display_name | Name in the briefing | — |
| height_min, height_max | Standing height range (m): Standard 30-45, Large 50-90 | spec v2.3 3.1 |
| reach_scale | Range bands, melee and ring reach, charge length, reach_height, avoid_distance | 0.4 – 1.3 |
| walk_speed, turn_rate_deg | Pace (spec: standard ~22, large ~12 m/s) and turning | 10 – 30, 40 – 120 |
| hp_mult, damage_mult, building_damage_mult | Part HP, attack damage, damage to buildings (attacks and crush) | 0.2 – 1.5 |
| attack_interval_mult | Pause between attacks | 0.6 – 1.2 |
| banned | Attack ids it cannot make | — |
| region_weights | Roll weight per region (`RunState.region()`, the last repeats) | 0 – 1 |

| PartVariant field | Purpose | Safe range |
|---|---|---|
| id, display_name, slot | Name in the intel; slot head, jaw, arm, tail, plate or leg | — |
| hp_mult, armor_add | Part HP multiplier and armor_pct added (capped at 0.75) | 0.7 – 1.3, 0 – 0.15 |
| weak_type, weak_mult | A `DamageInfo.Type` it is weak to (-1 none) and that type's multiplier (listed as a weak point) | —, 1.2 – 1.5 |
| look_scale | Model size of the slot (legs and a quadruped's forelegs keep theirs) | 0.8 – 1.25 |
| weight | Roll weight within its slot | 0 – 2 |

| AbilityDef field | Purpose | Safe range |
|---|---|---|
| id, display_name | Name in the intel | — |
| element | `DamageInfo.Type` hint shown in the partial intel | — |
| attacks | Attacks it adds (fire_breath and shock_aura exist only as abilities) | — |
| weight | Roll weight | 0 – 2 |

| TraitDef field | Purpose | Safe range |
|---|---|---|
| id, display_name, description | Name in the intel | — |
| stat_mult | `MonsterStats` field -> multiplier (float arrays: every entry) | 0.7 – 3 |
| attack_weight | Attack id -> selection weight multiplier | 1 – 3 |
| attacks | Attacks it adds (unless banned) | — |
| part_hp_mult, part_armor_add | Every part's HP multiplier and armor_pct added | 1 – 1.3, 0 – 0.15 |
| weight | Roll weight | 0 – 2 |

## Attack fairness — `data/monster/attack_rules.tres` (`AttackRules`)

`AttackValidator` checks a moveset against these at the hardest difficulty's
telegraph and the fastest phase each attack is used in (`test_attack_validator`
runs it on the moveset). Per-shape arrays follow `AttackStats.Shape`: arc,
sweep, ring, projectile, charge, grab, beam.

| Field | Purpose | Safe range |
|---|---|---|
| min_telegraph | Shortest windup per shape (s) | 0.3 to 1 |
| min_recovery | Shortest recovery per shape (s) | 0.4 to 1 |
| min_combo_telegraph | Shortest windup of a combo follow-up (s) | 0.15 to 0.4 |
| max_combo_hits | Longest combo before a recovery | 2 to 5 |
| reaction_time | The dodge bot's reaction after a telegraph starts (s) | 0.2 to 0.4 |
| distance_samples | Mech distances tried per range band | 3 to 10 |

## City — `data/city/city_layout.tres` (`CityLayout`)

No grid (user request): `StreetPlan` cuts the land in two with a street, then
each piece again, a little off square every time, until a piece is a block, so
every street ends on another one and no two blocks are alike. A building
stands in a row along its block's sides, turned to its street
(`CityGenerator.fill`); what stands there, how close and how high is the
zone's (`ZoneDef`, below). `clear_zones` (x/z rects) are kept free of
buildings: the default keeps the boulevard (|x| < 40, |z| < 240) and the
monster's plaza clear. The landmark takes the block nearest `landmark_pos`.

| Field | Purpose | Safe range |
|---|---|---|
| layout_seed | The city of scenarios and captures; in the game every fight and every run node has its own | not 0 |
| highway, highway_x, highway_z | The elevated highway's archetype; it runs along x = highway_x from z = highway_z.x to highway_z.y, over a street cut there first | inside the arena |
| half_size | Half extent (m) of the district round the middle, with its special sites, street props and fire grid | 640 |
| cell_size | Width of one building cell (m) | 4 – 6 |
| block_size, block_vary | A piece of land longer than block_size to block_size × block_vary (m, rolled for each) is cut again | 70 – 160, 1.3 – 2 |
| block_min | No side of a block comes out shorter (m) | 25 – 60 |
| street_width | Streets' widths (m): between the smallest pieces of land, and between the biggest and on the avenues (x = 0 and z = 0) | 12 – 20, 22 – 34 |
| street_tilt | How far off square a street runs (degrees, a standard deviation) | 0 – 12 |
| lot_margin | The sidewalk: buildings start this far in from the kerb (m) | 1 – 3 |
| lamp_spacing | Metres of paved street to a street lamp, on its two sides in turn (`WorldGen.lamps`; a lamp lights about 30 m round it) | 20 – 45 |
| collision_interval | Frames between collision rebuilds of one building | 3 – 10 |
| section_floors | Floors of a falling part that are looked at together | 2 – 4 |
| rubble_fill, rubble_max_ratio | Share of collapsed volume left as rubble; height cap as a share of the short side | 0.1 – 0.25, 0.2 – 0.4 |
| collapse_damage_per_cell, collapse_poise_per_cell | Explosive damage and monster poise per cell of a landing section, around its footprint (a 3-floor landmark band is about 190 cells) | 2 – 6, 1 – 5 |
| destroyed_ratio | A building counts as destroyed with this share of cells left | 0.1 – 0.4 |
| stage_cracked_below, stage_rebar_below | Damage stages: a cell under this share of its HP shows cracked, under the next exposed rebar | 0.5 – 0.8, 0.2 – 0.4 |
| fracture | Pre-baked shard sets for debris (`tools/gen_fracture.gd` bakes `fracture_patterns.tres`) | — |
| blast_core | Metres round a blast where cells go to pieces; further out they tear loose in whole sections | 6 – 12 |
| debris_per_cell, debris_per_section | Chance a shot-out cell throws a chunk; chunks per landing section | 0.1 – 0.5, 2 – 10 |
| debris_life, debris_life_per_m | Longest a chunk stays a rigid body (base plus per metre of size); then, or when it comes to rest, it is baked onto the map for good | 5 – 15, 2 – 6 |
| debris_damage_size, debris_damage_speed, debris_damage, debris_damage_max | Chunks at least this big and fast hurt the mech/monster: size × speed/10 × damage, at most debris_damage_max a chunk (a tail sweep bats chunks at 60–100 m/s). Chunks of a single broken cell stay under 2.4 m (under debris_damage_size), so only landing sections' chunks hurt | 2 – 3, 8 – 16, 15 – 50, 100 – 250 |
| debris_damage_every | Seconds until another chunk or falling section can hurt the same mech: a shower of them hurts as one (towers drop many); a kaiju takes them all | 0.5 – 2 |

### Buildings — `data/city/building_archetype_*.tres` (`BuildingArchetype`)

`structure` and `facade` are `MaterialDef`s (see Materials): offices and the
landmark are steel frames with glass, residential blocks concrete with
masonry, houses wood with masonry, warehouses steel with masonry, the
highway and dam concrete throughout.

| Field | Purpose |
|---|---|
| kind | TOWER (piers, window walls, slabs) or ELEVATED (deck on a row of pillars) |
| weight | How often it is picked for a lot (0 = only as landmark/highway) |
| display_name | Name in debug output |
| footprint_min, footprint_max, floors_min, floors_max, floor_height | Size in cells and floors; floor height (m) |
| column_spacing, max_span | Columns every N cells; how many cells a floor reaches from a grounded column |
| setbacks | Floor shares above which the floors step in by one more cell on every side, as often as the footprint allows |
| kit | Facade kit, `assets/models/city/kit_<kit>.glb`: "apartments" (plaster), "factory" (brick), "house" (each picks one of three walls and roofs), "dam" (cast concrete), or a tower's sheet of window bays, "glass", "stone", "fins" (`BuildingArchetype.SHEETS`) |
| facade_color, facade_paints, color_jitter, glass_color, windows_per_cell, lit_chance | Look: facade_color multiplies the kit's textures (above 1 lightens; far buildings show up to 4), or one of facade_paints per building does (alpha: how much of the texture's own colour stays under it); no windows (0) draws plain walls |
| rooms, ground_rooms | What its cells hold behind their windows, by the names of `tools/furnish.py` ROOMS (office, meeting, living, bedroom, kitchen, shop, works, plant, stairs), one picked per cell; `ground_rooms` on the floor of its doors. A name twice is twice as likely. Empty: nothing (dams, tanks) |
| roof | FLAT, WATER_TOWER, ANTENNA or PITCHED (tiled, over a house up to 4 cells deep: kit "house" only) |
| door_floor, door_middle | The floor its doors are on (0; -1 the top one: a dam's sluice gates); only in the middle of its front and its back (a house) rather than in every cell |
| weakness | Damage multiplier for its cells |
| column_hp, wall_hp, slab_hp | Cell HP (±15% seeded jitter) |
| hero_shards | Spec v2.3 6.3 hero set piece: a landed section shatters at runtime into up to this many Voronoi shards (0 = baked patterns; the landmark 60) |
| contents | A storage tank's: the `PropStats` of what goes off `blast_delay` after its shell is breached (`storage_tank.tres`; null: nothing) |

| Archetype | Footprint | Floors × height | Columns / span | Cell HP (column/wall/slab) | Weakness |
|---|---|---|---|---|---|
| tower_glass | 5–8 | 30–44 × 4 m | 3 / 3, setback 0.82 | 650 / 120 / 300 | 1.0 |
| tower_stone | 5–9 | 26–38 × 4 m | 3 / 3, setbacks 0.45, 0.7, 0.88 | 650 / 120 / 300 | 1.0 |
| tower_fins | 5–8 | 24–36 × 4 m | 3 / 3, setback 0.6 | 650 / 120 / 300 | 1.0 |
| office | 5–10 | 12–20 × 4 m | 3 / 3, setback 0.7 | 500 / 120 / 300 | 1.0 |
| residential | 4–10 | 6–12 × 3.5 m | 2 / 2 | 380 / 100 / 240 | 1.2 |
| warehouse | 6–9 | 2–4 × 5 m | 3 / 3 | 300 / 80 / 200 | 1.3 |
| landmark | 8 | 55–57 × 4.2 m (user request: taller than the spec's 20 – 90 m) | 3 / 3, setbacks 0.5, 0.75 | 700 / 150 / 350 | 0.8 |
| highway | 96 × 2 | 4 × 4 m | 5 / 3 | 900 / – / 500 | 1.0 |

Buildings under `MechStats.low_building_height` are on the LOW_BUILDINGS
layer: the mech wades through them and the monster's charge ploughs through
them; a charge that meets a taller one at full speed stops and stuns it. Damage to a cell is `amount * building_mult * weakness`, with
falloff `1 - 0.75 * d / radius` for area hits.

### Structure — `CityLayout` "Structure" group (spec v2.3 6.1-6.2, `StressGraph`)

| Field | Meaning | Range |
|---|---|---|
| stress_step_time | s between a building's structural passes while columns fail or buckle | 0.2 – 0.6 |
| stress_failures_per_pass | columns that may fail in one pass (each after another solve) | 1 – 2 |
| stress_cells_per_job | cells a structural solve covers in one integrity job, in whole floors (a tall building solves over several jobs; ~1.2 µs a cell) | 200 – 800 |
| damaged_strength | share of its strength a column keeps as its HP runs out (strength runs from it at 0 HP to 1 at full) | 0.3 – 0.8 |
| fire_floors | floors whose columns a fire under the building heats | 1 – 5 |
| topple_angle | rad of lean where it lets go and falls | 0.4 – 1.2 |
| rebar_chance | share of reinforced cells whose chunk hangs from rebar | 0.1 – 0.6 |
| rebar_hold_min | s a chunk hangs at least | 0.5 – 3 |
| rebar_hold_max | s at most | 2 – 10 |
| cascade_reach | cells from a broken panel that burst | 1 – 5 |
| cascade_step | s per cell of distance before a panel bursts | 0.03 – 0.15 |

### Set pieces — `CityLayout` "Set pieces" group (spec v2.3 6.3, 6.5)

| Field | Meaning | Range |
|---|---|---|
| span_sag | m a highway span sinks over its pre-fall stages before it drops | 0.5 – 3 |
| hero_spread | m/s a hero shatter's shards fly apart | 2 – 8 |

### Props and hazards — `CityLayout` "Props and hazards" group, `data/city/props/*.tres` (`PropStats`)

The generator puts `cars` cars along random block sides, `trees_min`–`trees_max` trees per park, the gas station on the block
nearest `gas_station_pos` and the substation on the block nearest
`substation_pos`. A prop at 0 HP flattens, topples or explodes; area hits of
at least `throw_damage` throw it as a debris chunk. Blasts reach the mech,
the monster, buildings and other props, so fuel tanks and pumps chain.

| Field | Purpose | Safe range |
|---|---|---|
| ambient | Traffic and crowds on its streets (`AmbientConfig`, below) | — |
| max_fires, fire_dps | Fires burning at once (the oldest goes out); damage per second to mech, monster and props in a fire | 6 – 16, 5 – 25 |
| collapse_fire_chance, collapse_fire_time, collapse_fire_radius | Fire on a destroyed building's rubble | 0.3 – 1 |
| gas_line_chance, gas_line_fire_time | Chance a shot-out ground-floor cell breaks a gas line and starts a fire | 0.01 – 0.1 |
| phase_fires, phase_fire_time, phase_fire_radius | Phase 2: the arena starts burning, fires at the foot of random standing buildings | 3 – 8 |
| hp, size, break_mode | Prop HP, collision box, FLATTEN / TOPPLE / EXPLODE | — |
| explode_chance, blast_delay | Chance a flattened prop (car) blows up; fuse before a blast | 0 – 0.5, 0.1 – 0.8 |
| blast_damage, blast_radius, blast_poise, blast_type | The explosion | — |
| fire_time, fire_radius, blackout_radius | Fire it leaves; blackout_radius is only announced (the utility graph decides what goes dark) | — |
| throw_damage | Area hit that throws the prop (0 = never) | — |
| casts_shadow | Whether the prop's mesh casts shadows; off for cars, lamp posts and pumps, whose shadows cost draw calls and barely show (tree, canopy, shop, transformer and fuel tank keep theirs) | — |

| Prop | HP | Break | Blast (damage / radius / poise) | Leaves |
|---|---|---|---|---|
| car | 150 | flatten, 35% explode | 260 / 10 / 30 explosive | fire 15 s |
| lamp_post | 60 | topple (light out) | – | – |
| tree | 80 | topple | – | – |
| fuel_tank | 300 | explode | 900 / 28 / 250 explosive | fire 45 s |
| storage_tank (a building's `contents`) | – | – | 1000 / 32 / 250 explosive | fire 60 s |
| fuel_pump | 100 | explode | 220 / 9 / 40 explosive | fire 20 s |
| canopy, shop | 300, 500 | flatten | – | – |
| transformer | 250 | explode | 350 / 20 / 120 shock | blackout 160 m, fire 20 s |

A neighbour's blast must beat a part's HP for a chain: transformers stand
9 m apart (350 × 0.85 > 250), fuel tanks 7 m.

### World sims — `CityLayout` "World sims" group (`FireGrid`, `SmokeGrid`, `UtilityGraph`)

Fire spreads over a grid of `fire_cell` cells from each fire started;
smoke from fires, landing sections and blasts drifts with
`WeatherManager.wind` and slows lock-on; the substation's transformers feed
the districts (blocks) within `substation_range`; a fuel tank or pump going
off sets off its neighbours on the gas mains.

| Field | Purpose | Safe range |
|---|---|---|
| fire_cell, fire_tick | Fire grid cell (m) and seconds per step | 3 – 6, 0.1 – 0.5 |
| fire_spread_rate | Ignition chance per second of a dry, fuelled neighbour in still air (with fuel 0.9 and burn rate 0.04 a building block burns through; sidewalks barely carry it) | 0.03 – 0.15 |
| fire_burn_rate | Fuel burnt per second; a full cell burns 1 / this seconds | 0.02 – 0.1 |
| fire_wind_factor | Spread multiplier per m/s of wind along the spread (against it: down to 0.05) | 0.05 – 0.3 |
| fire_ember_chance, fire_ember_range | Ember chance per second per m/s of wind from each burning cell; cells they fly downwind | 0 – 0.01, 2 – 8 |
| fuel_building, fuel_park, fuel_ground | Fuel by ground (0 = firebreak): under buildings, in parks, everywhere else | 0 – 1 |
| smoke_cell, smoke_keep | Smoke grid cell (m) and the share left after a second; only cells touched by smoke are advected, so the 1.28 km grid costs the same as a small one | 8 – 20, 0.9 – 0.99 |
| smoke_per_fire, smoke_per_collapse, smoke_per_blast | Smoke added per step by a burning cell, by a landing section, by a blast (a cell holds up to 1) | 0.01 – 0.1, 0.3 – 1, 0.2 – 0.8 |
| smoke_lock_mult, smoke_lock_block | Lock time grows by this per density-metre of smoke between the mech and the monster; at smoke_lock_block no lock holds | 0.005 – 0.05, 40 – 150 |
| substation_range | Districts farther than this from every substation are fed straight from the plant (a blackout never reaches them) | 250 – 600 |
| gas_chain_hops, gas_chain_delay | Gas nodes a gas blast sets off along the mains, and the delay | 1 – 2, 0.3 – 1.5 |

## Horizon — `data/world/horizon.tres` (`HorizonDef`)

What stands past a mission map's edge: `HorizonWorld` wraps a ring of real
mountains (its `RANGES` say which range, ground and woods a biome gets) and,
round a city, a skyline of far buildings.

| Field | Purpose | Safe range |
|---|---|---|
| ground_margin | Ground past the mission map's edge, under the mountains' foot (m) | 1200 – 2500 |
| skyline_count, skyline_radius, skyline_height, skyline_width | Distant towers: count round a Small map (more round a larger one), distance past the edge (m), height range (m), width range (m) | 80 – 600, 80 – 700, 30 – 280, 20 – 120 |

## Large city — `data/world/world_layout.tres` (`WorldLayout`, `ZoneDef`)

The streamed city: the 5 x 5 km one of free roam, and what a mission's map
holds round the fight. Block and street sizes and the cell size come from
`CityLayout`.

| Field | Meaning | Safe range |
|---|---|---|
| map_half | The map is 2 x map_half metres square; walls stand at the edge | 1500 – 3000 |
| chunk_size | Side of one streamed chunk (m) | 192 – 384 |
| edge_margin | No block this close to the map edge (m) | 40 – 100 |
| centre_radius | Blocks within this distance of the middle are the centre, with its towers | 300 – 600 |
| downtown_radius, industrial_from | Blocks within this distance of the middle are downtown; blocks east of this x industrial; the rest suburbs | 600 – 1200, 900 – 1500 |
| centre, downtown, suburbs, industrial | The city's zones (`ZoneDef`, below) | — |
| wild | A biome's blocks; `BiomeDef` sets their buildings, parks and dressing | — |
| near_radius | Chunks this close (or this close to where the mech will be in prefetch_time) get real buildings, physics and destruction | 250 – 400 |
| far_radius | Chunks this close show their paving and one merged box mesh (HLOD); beyond, nothing | 1200 – 2500 |
| prefetch_time | Seconds of travel ahead that also count as near | 2 – 4 |
| commit_budget_ms | Main-thread loading work started per frame (one step can overrun it; spec budget 4 ms a frame, `stream_traverse`) | 0.5 – 2 |
| max_tasks | Chunk generations running on worker threads at once | 2 – 8 |
| shift_distance | The origin moves back when the mech is this far from it (m) | 1000 – 4000 |

`ZoneDef` (inline in the world layout):

| Field | Meaning | Safe range |
|---|---|---|
| id | Zone name | — |
| archetypes | Building archetypes its blocks pick from, by their `weight` as often as they are listed | — |
| park_chance, park_under | A block is a park; and always when it is smaller than this (m²) | 0 – 0.3, 400 – 2000 |
| fill_chance | A building stands in its place in the row | 0.4 – 1 |
| gap, setback | Least and most metres between neighbours, and from the sidewalk to the front | 0.4 – 14, 0 – 14 |
| turn | How far a building may stand off its street's line (degrees) | 0 – 10 |
| pad | What fills its blocks' slabs inside the kerb and sidewalk (`Ground.Layer`; -1: no slabs) | -1 – 11 |
| scatter | Its dressing (`ScatterDef`s): kerbs, yards, parks, roofs | — |

### Ambient life — `data/city/ambient.tres` (`AmbientConfig`)

Spec v2.3 4.4 and user requests: `AmbientSim` runs cars and people on the
streets round the player (plain data, stepped on a worker thread; everybody
moves in short straight legs the GPU follows), `AmbientLife` draws them, near
ones with a finer model, and `StreetRemains` keeps the wrecks, the dead and
the blood, which nothing ever takes away. The counts are at full density:
times `QualityPreset.ambient_life`, `BiomeDef.traffic` and the governor's
AMBIENT knob. All of it is within `reach` of the player and comes and goes out
of sight.

| Field | Purpose | Safe range |
|---|---|---|
| cars, people | Driving cars and walking people round the player at full density (spec: 25+ vehicles a km of road; these make about 100) | 400 – 1800, 1000 – 6000 |
| drivers | More people, kept back to step out of cars and run out of houses | 200 – 600 |
| crowd | People walk in groups of 1 to this many, who take the same turns | 1 – 8 |
| reach, unseen, behind | All of it is this near the player (m), and appears no nearer than `unseen` in front and `behind` at the back | 300 – 600, 250 – 450, 60 – 150 |
| car_speed, car_accel, turn_speed | A calm driver's speed (m/s), its change (m/s²), and the speed round a corner | 8 – 16, 2 – 4, 4 – 8 |
| headway | Seconds a calm driver stays behind the car in front | 1 – 2.5 |
| car_lanes | The middles of the inner and the outer lane, as shares of the street's width off its own middle | 0.08 – 0.15, 0.25 – 0.33 |
| walk_speed, run_speed | m/s | 1 – 2, 3 – 7 |
| sidewalk | How far in from the kerb people walk (m; lots start `lot_margin` in) | 0.4 – 1.2 |
| turn_chance | Chance of turning at a crossing when all is well | 0 – 0.6 |
| light_green, light_clear | Traffic lights: seconds of green for the street that goes on and for the one that ends on it, and of red for both between | 8 – 30, 2 – 5 |
| flee_radius, mech_radius, blast_radius | How far off the monster frightens (m), a mech (m), and a blast (in times its own radius) | 200 – 600, 30 – 100, 4 – 12 |
| flee_speed, flee_accel | A fleeing driver's (m/s, m/s²): any lane, any side, the sidewalk, no lights | 14 – 25, 4 – 9 |
| nerve | How much faster or slower than that somebody may be (share) | 0 – 0.5 |
| crash_chance | A racing driver does not look where the next leg takes the car, and hits what is there; else they brake or go round | 0.02 – 0.2 |
| ruthless | Share of the fleeing drivers who stop for nobody | 0 – 0.2 |
| dodge | Share of the people in such a car's way who leap aside in time (from the other drivers all do) | 0.3 – 0.9 |
| patience | Seconds a driver sits in a jam before trying another way, and then before leaving the car | 4 – 20 |
| abandon_radius, abandon_chance | Drivers this close to the danger (m) may leave the car at once | 60 – 150, 0 – 0.6 |
| hide_chance, hide_reach | Chance to run into the nearest house, and how far off it may be (m) | 0 – 0.6, 4 – 15 |
| stragglers | How many still come to where there is something to run from, of those who would when all is well | 0 – 0.5 |
| evacuees | People a second who run out of the houses round the monster | 0 – 50 |
| calm_time | Seconds without a danger in reach until they mind the rules again | 6 – 30 |
| walk_rate, run_rate | Animation cycles a second | 0.8 – 1.2, 1.2 – 2 |
| car_models | Which of `prop_car.glb`'s nine cars drive about, each as often as it is listed | — |
| car_colors | Paints for the models that take one (at most 8) | — |
| skin_tones, hair_colors, tops, trousers | People's colours, each as often as it is listed | — |

### Dressing — `data/world/scatter/*.tres` (`ScatterDef`)

Spec v2.3 4.1 / 4.2: listed per `ZoneDef.scatter` or `BiomeDef.density`.
`ScatterGen` throws points at a block for each kind by its rule, as many as
`density` asks and a low-frequency density map (`clump`) wants there, and
drops those within `spacing` of one before or in a building,
and `ScatterField` draws one MultiMesh per kind and 256 m group. Downtown
targets 40 street pieces per 100 m of street (both kerbs), suburbs 3 trees a
lot, forest parks 8,000 trees a km² (8 per 1,000 m²).

| Field | Purpose | Safe range |
|---|---|---|
| id | Names it (and seeds its placement, so a new kind leaves the others where they were) | — |
| model, tree | A derived GLB (`tools/derive_scatter.py`, origin at the base), or the biome's tree | — |
| tier | DRESSING (T0: crushed flat) or CRUSHABLE (T1: tips over into a wreck) | — |
| rule | SIDEWALK (along the kerbs), LOT (yards), PARK, ROOF | — |
| density | SIDEWALK: per 100 m of kerb; LOT: per building; PARK: per 1,000 m²; ROOF: per roof | 0.5 – 40 |
| spacing | Nothing stands closer than this (m; the Poisson-disc radius) | 1 – 20 |
| clump | How much the density map clusters it: 0 even, 1 clumps and gaps | 0 – 1 |
| scale | Uniform scale range | 0.5 – 20 |
| shadow | Casts shadows (keep off for small dressing) | — |
| visibility | Drawn out to this (m); in a streamed chunk past the near ring only if farther | 80 – 700 |

## Weather — `data/weather/weather_table.tres` (`WeatherTable`, `WeatherDef`, `SeasonDef`, `TimeOfDayDef`)

A mission's season, time of day and weather are rolled from the weather
stream (same seed, same plan); the weather may change part-way through.

| Field | Meaning | Safe range |
|---|---|---|
| weathers, seasons, times | Every weather state, season and time of day (below) | — |
| change_chance | Share of missions whose weather changes mid-mission | 0 – 0.6 |
| change_window | When the change starts (mission seconds, x to y) | 60 – 300 |
| warning_time | Comms warning this long before the change (s) | 15 – 60 |
| transition_time | The old weather blends into the new over this long (s) | 10 – 40 |
| lightning_mech_chance | Share of strikes that hit the mech; the rest hit the tallest building near it | 0.1 – 0.4 |
| lightning_radius | Buildings this close to the mech draw strikes (m) | 100 – 300 |
| lightning_damage | Shock damage of a strike (before the weather's shock multiplier) | 80 – 250 |
| lights_out_share, lights_out_time | This share of lit windows is dark after this many seconds of fight | 0.5 – 1, 240 – 900 |

`WeatherDef` (one per state: clear, overcast, rain, storm, fog, snow, blizzard, sandstorm, ash, heat_wave):

| Field | Meaning | Safe range |
|---|---|---|
| id, display_name | Name in plans and in the forecast | — |
| fog_density, fog_color | Exponential fog (visibility about 3 / density m); above 0.002 it shows on every quality tier | 0.0005 – 0.03 |
| light_mult | Sun and sky light (overcast skies also lose their colour) | 0.2 – 1.2 |
| lock_range | Missile lock range (m) | 150 – 2000 |
| shock_mult, fire_mult | Damage multipliers for shock and fire hits, on the mech and the monster alike (rain: shock 1.3) | 0.5 – 1.5 |
| fire_spread_mult | Fire spread rate | 0.3 – 2 |
| heat_dissipation_mult | Mech cooling | 0.6 – 1.3 |
| snow_slow | Speed a light mech loses (medium half, heavy none) | 0 – 0.2 |
| moisture, wind | Ground moisture for fires (0..1) and wind speed (m/s) | 0 – 1, 0 – 20 |
| projectile_drift | Push on projectiles per m/s of wind (m/s²) | 0 – 0.5 |
| rain, storm | Rain on the hull and thunder (audio, 0..1) | 0 – 1 |
| lightning_interval | Mean seconds between strikes (0 none) | 5 – 30 |
| particles, particle_amount | Effect falling around the mech (`rain`, `snow`, `sand`, `ash`) and its share | 0 – 1 |
| glass_wet, glass_frost, glass_fog | Water, frost and breath on the windshield (levels 0..1; what the heating holds off comes less far) | 0 – 1 |
| glass_dust, glass_snow | Sand or ash, snow settling on it (share per s; the wipers push it off, the washer cleans it) | 0 – 0.03 |

`SeasonDef`:

| Field | Meaning | Safe range |
|---|---|---|
| id, weight | Name and roll weight | 0 – 3 |
| weathers | Weather id -> roll weight; only these happen in the season | 0 – 5 each |
| moisture_add | Added to the weather's moisture | 0 – 0.3 |
| fire_spread_mult | Fire spread (times the weather's) | 0.5 – 1.3 |
| foliage | Tree and grass colour | — |
| snow_cover | How white grounds, pavements and trees are | 0 – 1 |

`TimeOfDayDef`:

| Field | Meaning | Safe range |
|---|---|---|
| id, weight | Name and roll weight | 0 – 3 |
| sun_pitch, sun_color, sun_energy | Sun angle (degrees, negative above the horizon), colour and energy | -70 – -5, —, 0.1 – 2 |
| ambient_energy | Ambient light | 0.1 – 1 |
| air | How thick the air is that beams of light show in (volumetric fog density, a metre); the weather's own fog adds a tenth of itself (`WeatherView.AIR_FOG`) | 0 – 0.002 |
| window_glow | Lit window brightness (2.2 reads as dusk) | 0 – 4 |
| street_light | How bright the street lamps burn (0: off, and no lamp costs a light) | 0 – 1.5 |
| rim_color, rim_energy | The light the outlines of mechs and kaiju catch, strongest on the sun's side (rim_light.gdshaderinc); past about 1.6 it blooms | any, 0 – 4 |
| glow_from | What is brighter than this blooms, fully from 1 above it (`EnvironmentBuilder.set_glow`); a day needs it above its sky | 0.5 – 4 |

## Biomes — `data/world/biomes/*.tres` (`BiomeDef`)

Spec v2 12.2 (M19). Each run map node rolls a biome from those listing its
region, by weight (`RunMap.biome_for`, seeded by the node). The arena city
is built from the district layout with the biome's overrides
(`BiomeGen.layout`), then `BiomeGen.plan` turns blocks into its features
and `BiomeWorld` runs them. A feature whose count is 0 is absent; the
numbers below are the shipped biomes'.

| BiomeDef field | Purpose | Safe range |
|---|---|---|
| id, display_name, description | File name, and the briefing's name and text | — |
| regions, weight | Run map regions (0-based) that can roll it, and its weight there | city 3, others 1 – 2 |
| layout | `CityLayout` fields set over the district's (null drops the landmark or highway) | — |
| archetypes | Building archetypes instead of the city's zones (empty keeps the zones) | — |
| park_chance, fill_chance | With archetypes: chance a block is left to nature, and that a building stands in its place in the row | 0.6 – 0.95, 0.2 – 0.6 |
| traffic | Share of the city's cars and people on its roads | 0.02 – 0.2 |
| density | Its dressing (`ScatterDef`s) instead of the district's (empty keeps it) | — |
| fog_add | Fog density added to the weather's | 0 – 0.004 |
| seasons | Season weights instead of the table's (empty keeps them) | — |
| weathers | Weather weights set over the season's; sandstorm and ash only come this way | 0 – 4 |
| moisture_add | Added to ground moisture (fire spread) | -0.1 – 0.4 |
| trait_weights | Monster trait weight multipliers | 1 – 4 |
| organic_dirt | Grime on the monsters' hide here: rgb colour, alpha amount (MasterOrganic dirt layer) | a 0 – 0.6 |
| organic_wetness | Wetness added to the hide (swamp 0.4, desert -0.08) | -0.1 – 0.5 |
| step_force | Impact force of a full monster footstep (times body scale) on ice and slabs | 45 – 70 |
| peaks, peak_height, peak_top | Rock peaks (outermost blocks first), height range (m), top's share of the base | 10 – 12, 30 – 80, 0.3 – 0.4 |
| slabs, slab_size | Snow slabs per peak, their size (m) | 2, 12 × 2.5 × 9 |
| avalanche_reach, avalanche_force | A blast within reach dealing this much (or a footstep this strong) releases a slab | 30, 80 – 120 |
| avalanche_chunks, avalanche_speed | Debris chunks a slab breaks into and their speed down the slope (m/s) | 4 – 8, 18 – 26 |
| lakes, ice_cell | Frozen lakes (open ponds where ice_hp is 0; a city has one, on its plaza), their ice cell size (m) | 6, 8 |
| ice_hp, ice_force | HP per ice cell (cracked below half); hits under ice_force do nothing | 150, 40 |
| water_move_mult | Movement in broken ice water | 0.5 – 0.7 |
| vents, eruption_interval, eruption_warning | Vents, seconds between eruptions, warning seconds (comms, smoke) | 4, 50 – 90, 6 – 10 |
| eruption_radius, eruption_damage, eruption_rocks | Eruption blast (fire damage, hits buildings) and rocks thrown | 30, 100 – 150, 8 |
| lava_radius, lava_grow, lava_max, lava_dps | Lava pool start radius, growth per eruption, cap (m), damage per second | 18, 3, 30, 20 – 30 |
| mud, mud_radius, mud_move_mult | Mud patches, radius range (m), movement in them | 14, 14 – 28, 0.5 – 0.6 |
| pipelines, pipe_spacing | Fuel tank lines along streets, the tank spacing (m) | 2, 22 – 30 |
| dam, dam_breach | Dam archetype across the north end; share of its cells lost that breaches it (its 3,050 cells are concrete right through) | 0.02 – 0.08 |
| flood_depth, flood_rise | Flood depth (m) and seconds to reach it | 4 – 6, 30 – 50 |
| flood_dps, flood_move_mult | Damage per second while it rises (armor takes its share), movement at full depth | 20 – 40, 0.4 |

## Economy and shop — `data/game/economy.tres` (`EconomyConfig`)

Spec v2 5.6 and 8. `RunState` holds the money and the `Shop`; `RepairBay`
prices repairs. Each node cleared on the run map (`RunMapConfig`) is one
depth; regions come from the map.

| Field | Purpose | Safe range |
|---|---|---|
| starting_money | Credits at the start of a run | 300 – 800 |
| payout_base, payout_per_depth, payout_jitter | Mission payout: (base + per depth × depth) × a roll within ±jitter | 800 – 1200, 80 – 200, 0 – 0.3 |
| interest_cap | Most the interest relic pays a mission | 100 – 500 |
| scrap_per_building | Scrap relic: credits per building destroyed | 5 – 30 |
| price_min, price_max | Module price range by rarity, Common .. Legendary (fixed per module by its seed) | spec 8.9 |
| relic_price | Price of a relic | 600 – 1500 |
| price_inflation | Prices grow by this share per depth | 0 – 0.08 |
| sell_share | Share of an item's price paid when selling | 0.3 – 0.6 |
| shop_slots | Slots per shop | 5 |
| relic_chance, support_chance, consumable_chance | Chance a slot holds a relic, a support or a consumable (one slot always holds one of them) | 0 – 0.15, 0.05 – 0.3, 0.05 – 0.3 |
| max_same_slot, max_legendary | Variety: modules of one slot type, and legendaries, per shop | 2, 1 |
| base_reroll, reroll_growth, reroll_depth | reroll_cost(n) = round(base × growth^n × (1 + reroll_depth × depth)); n counts paid rerolls since the last automatic refresh | 75, 1.4, 0.08 |
| auto_refresh_regions | Region changes per automatic refresh (entering a region refreshes the shop unless locked) | 1 – 2 |
| black_market_discount | Price multiplier of the Black Market's cursed slot | 0.4 – 0.8 |
| weights_start, weights_end, weights_depth | Module rarity weights at depth 0 and from weights_depth on (lerped) | spec 8.7 |
| pity_bonus | Weight added to Rare+ (in proportion) per shop without a Rare+ module | 2 – 8 |
| pity_max | Shops without a Rare+ module before the next is certain to have one | 3 – 8 |
| repair_hp_price, repair_depth | Repair Bay credits per HP restored, and its growth per depth | 0.3 – 1, 0 – 0.1 |
| full_repair_discount | A full repair costs this share of repairing each part | 0.7 – 0.9 |
| scout_price, scout_depth | Scout Intel (the full monster summary in the hangar's Briefing tab) and its growth per depth | 40 – 120, 0 – 0.3 |

Relic effects (`RelicDef.effects`, summed; `*_mult` ones multiply):
price_mult (shop prices), reroll_mult (reroll cost), luck (share of the
Common weight moved to Rare+), heal_after_mission (HP share back after a
win), interest (share of unspent credits paid after a win), scrap (scrap
from destroyed buildings).

## Run map and missions — `data/run/run_map.tres` (`RunMapConfig`, `MissionDef`, `EventDef`, `EventChoice`)

Spec v2 5.2 to 5.4 (M18). `RunMap.generate(hash(run seed, "map"))` builds
the map: `regions` of `rows` rows, each row `width` nodes in `lanes`
lanes, each node linked to the next row's nodes in its own or a
neighbouring lane (else the nearest; a node nothing reaches gets the
nearest way in), then one Apex Hunt row. Saves keep only the path taken.
A mission's monster is `MonsterGenerator.for_node`: the node's size class
(rolled by region weights; an Elite one class up), Elite and Apex tougher,
Survive relentless. The weather is rolled from the node's seed, so the
briefing's forecast is the mission's.

| RunMapConfig field | Purpose | Safe range |
|---|---|---|
| regions, rows | Regions, and rows per region (inclusive range; the Apex Hunt row comes after) | 3, 4 – 5 |
| lanes, width | Lanes across the map; nodes per row (inclusive) | 3 – 4, 2 – 3 |
| region_names | Region names on the map and in the preview | — |
| type_weights | Node type weights: Hunt, Elite, Contract, Repair Depot, Black Market, Event (the first row is all Hunts) | 45, 12, 25, 7, 5, 10 |
| elite_row, service_row | First row with Elite Hunts, and with depots, markets and events | 2 – 4, 1 – 2 |
| payout_mult | Mission payout multiplier by node type (same order, then Apex) | 1, 1.5, 1.25, -, -, -, 2.5 |
| elite_hp_mult, elite_damage_mult, elite_relic_chance | Elite monster part HP and attack damage, and the chance of a relic on a win | 1.2 – 1.5, 1 – 1.3, 0.2 – 0.6 |
| apex_size | Apex Hunt node's size class on the map (index into the generator's sizes; the monster is an `ApexDef`) | 1 (Large) |
| depot_heal | Repair Depot: share of every part's max HP restored, free | 0.3 – 0.6 |
| map_half | Half the side of a mission map (m) for Small, Medium, Large: the region picks the size (spec v2: 3, 5, 8 km) | 1500, 2500, 4000 |
| elite_map_step | Sizes an Elite Hunt's map goes up from its region's (the Apex is always the largest) | 0 – 1 |
| missions | The Hunt first, then the contracts | — |
| bonus_pay, bonus_depth | A met bonus objective pays bonus_pay × (1 + bonus_depth × depth) | 150 – 400, 0 – 0.2 |
| sever_count | Clean kill bonus: parts severed | 2 – 4 |
| fast_time | Swift kill bonus: fight seconds | 240 – 420 |
| events | The Event library | — |

| MissionDef field | Purpose | Safe range |
|---|---|---|
| id, kind, display_name, description | HUNT, DEFEND, EVACUATION, INTERCEPT or SURVIVE; name and briefing text | — |
| weight | Weight among the contracts | 0 – 2 |
| site | The site, convoy point or landmark in the arena (the mech starts at z 170, the monster at z -60) | behind the mech |
| radius | Within this of the site the monster wrecks it, stalls the convoys, or has reached the landmark (m) | 30 – 80 |
| site_hp, site_dps | Defend: the site's HP and what the monster within radius takes off it per second | 100, 3 – 8 |
| engage_range | The monster heads for the site while the mech is farther than this (m) | 80 – 150 |
| duration | Evacuation: seconds of convoys; Survive: seconds to extraction | 180 – 420 |
| overrun_time | Evacuation: seconds the monster may stall the convoys before it fails | 15 – 40 |
| aggression | Survive: divides the monster's attack interval (0 = 1) | 1 – 1.5 |
| bonuses | Bonus objectives it can roll: sever, fast, no_repair (no field repairs), site_full (Defend only) | — |
| start_distance | The monster starts this far from the mech, a range in m (Hunt: found by radar and its trail); 0 = its usual spot | 1000 – 3000 |

| EventDef field | Purpose | Safe range |
|---|---|---|
| id, title, text | Name and story text | — |
| weight | Pick weight | 0.5 – 2 |
| choices | Its choices (`EventChoice`) | 2 – 3 |

| EventChoice field | Purpose | Safe range |
|---|---|---|
| label | Button text | — |
| cost | Credits paid up front (refused if short) | 0 – 500 |
| chance | Success chance (drawn from the loot stream) | 0.4 – 1 |
| money, heal, relic | On success: credits, share of every part's HP back, a relic not yet held | 0 – 600, 0 – 0.4, — |
| win_text, lose_text | The outcome shown | — |
| lose_money, lose_damage | On failure: credits lost, share of every part's max HP lost (never below 1 HP) | 0 – 300, 0 – 0.2 |

## Meta-progression — `data/game/meta.tres` (`MetaConfig`, `MetaUnlock`)

Pilot XP outlives runs (`MetaState`, kept in the meta save). A run pays
`xp_node` per node cleared, `xp_kill` per monster killed, `xp_region` per
region entered past the first and `xp_win` for winning, all times
1 + `xp_heat` × Heat.

| MetaConfig field | Purpose | Safe range |
|---|---|---|
| xp_node, xp_kill, xp_region, xp_win | XP per run event | 5 – 300 |
| xp_heat | Extra XP share per Heat level | 0 – 0.5 |
| level_xp | XP from level n to n+1 is level_xp × (n + 1) | 50 – 300 |
| perk_slots | Pilot perks picked per run | 1 – 3 |
| unlocks | Every `MetaUnlock`, in display order | — |

`MetaUnlock` is a `RelicDef` (id, display_name, description, stat_add,
stat_mult and effects as for relics) plus:

| MetaUnlock field | Purpose | Safe range |
|---|---|---|
| kind | CHASSIS (stats), PERK (stats or run effects), PAINT (armor colour), MODULE (the module whose `unlock_id` is this id enters the shop pool), HEAT (a Heat level: its effects are the penalties) | — |
| level | Pilot level that unlocks it; for a Heat level its number, opened by winning a run at the Heat below | 0 – 12 |
| color | PAINT: the armor colour | — |

Heat effects the run reads: `monster_hp_mult`, `monster_damage_mult`,
`monster_speed_mult`, `adapt_build_mult` (`MonsterGenerator.heat`; the
adaptation cap stays 50%), `luck` (negative: that share of Rare+ shop stock
turns Common), `repair_mult`, `start_money_mult`. Perk effects:
`start_money_mult`, `reroll_mult`, `scrap`, `heal_after_mission`, `luck`,
`price_mult`.

## Apex monsters — `data/monster/apex/*.tres` (`ApexDef`)

An Apex Hunt node fights a hand-authored apex (`ApexDef.pick(node seed)`)
in four phases, with a set piece at each phase change (`ApexDirector`).

| ApexDef field | Purpose | Safe range |
|---|---|---|
| id, display_name, title | Identity; "NAME, title" in the briefing | — |
| plan, size, height, skin_hue | BodyPlan id, size class index, standing height in m (0: rolled), hue | size 1, height 50 – 90 |
| parts | Part slot -> PartVariant id (a slot left out is rolled) | — |
| abilities, traits | AbilityDef and TraitDef ids it always has | 2 – 3, 1 |
| phase_thresholds | Overall health that starts phases 2, 3, 4 | 0.75, 0.5, 0.25 |
| hp_mult, damage_mult | Part HP and attack damage on top of the size class | 1.2 – 1.5, 1 – 1.2 |
| set_pieces | One per phase change: quake, firestorm, barrage, emp | — |
| phase_lines, intro_line | Control's comms at each phase change and at the start | — |
| quake_range, quake_buildings | quake: buildings within range of the monster (up to the count) lose their ground floors | 100 – 200, 2 – 5 |
| fire_ring, fires | firestorm: fires on a ring this far around the mech | 50 – 90, 6 – 12 |
| rocks, rock_range, rock_warning, rock_damage, rock_radius | barrage: rocks land between rock_range x and y metres from the mech after smoke marks the spots for rock_warning s | 6 – 14, 30 – 110, 2 – 3.5 s |
| emp_time | emp: seconds of signal lost | 1.5 – 3 |

## Audio — `data/audio/sound_bank.tres` (`SoundBank`, `SoundEvent`)

Each event: `bus`, `volume_db`, `pitch_jitter` and `volume_jitter` (fraction
and dB each way, rolled anew each time), `min_interval` (s before it
may play again), `max_voices` (per-event concurrent voice cap; 0 unlimited),
`filler` (glass, rubble, rumble: when every voice is taken these are cut off
first, and they never cut anything else off),
`loop`, 3D `unit_size` (m at full volume) and
`max_distance`, and size scaling: `play(id, size)` scales the volume by
size / `size_ref` and the pitch by (`size_ref` / size) ^ `size_pitch`;
sizes under `min_size` stay silent. `stream` is its recording, `variants`
several takes, shuffled so that none plays twice in a row (what repeats a
lot has six). The recordings are cut and layered by the
recipes in `tools/derive_audio.py`.
`SoundBank.events` holds them all, keyed by name.

| Field | Value | Purpose |
|---|---|---|
| muffled_cutoff_hz | 4000 | External bus low-pass with the windshield intact |
| open_cutoff_hz | 20000 | ... with it fully cracked (`GlassState.damage()` 1); exponential in between |
| proximity_alarm_range | 90 m | A telegraph closer than this sounds `alarm_proximity` |
| max_sfx_voices | 48 | Global concurrent 2D + 3D SFX voice cap (Medium 48, High 64) |
| music_levels | calm (1, 0, 0); phase 1 (1, 0.7, 0); 2 (0.8, 1, 0.45); 3 (0.6, 1, 0.85); 4 (0.5, 1, 1) | Ambient, percussion and full layer levels |
| music_fade_time | 4 s | Time for a layer to fade fully in or out |
| siren_interval | 25-45 s | Between far sirens (one also sounds at each phase change) |
| boom_interval | 12-30 s | Between distant explosions |
| thunder_interval | 10-25 s | Between thunderclaps at full storm (`WeatherManager.storm`; a lighter storm stretches it) |
| growl_interval | 7-14 s | Between monster growls while it lives |
| ambient_distance | 180-400 m | How far from the mech sirens and booms sound |

Sizes passed by the game: building collapse (mass, ref 3000 m³), section
landing (cells, ref 40), building cracks (cells, ref 6), explosions (radius,
ref 10 m), debris chunks on the mech or monster (size, ref 3 m), mech hits
(damage, ref 200, silent under 10), monster pain (damage, ref 600, silent
under 120), monster footsteps (gait), glass cracks (strength).

## Fight flow — `data/game/flow_stats.tres` (`FlowStats`)

| Field | Purpose |
|---|---|
| intro_time | Intro length (s); Enter skips |
| intro_monster_from | Where the monster starts its walk in (it walks to `Arena.MONSTER_START`) |
| boot_time | Seconds of the cockpit boot-up text at the start of the intro |
| intro_cues | Comms key -> second of the intro it plays at |
| victory_delay, defeat_delay | Seconds of aftermath (time keeps its normal speed) before the end screen |

## Attention — `data/ui/attention.tres` (`AttentionConfig`)

How hectic the fight is (`AttentionManager`) and how much of the glass HUD that leaves.

| Field | Purpose |
|---|---|
| weights | What makes it hectic (hurt, telegraph, lock, near, shots, turning, phase, hazard, low_sync, emergency) -> its share; they add up as 1 - (1 - a)(1 - b)... |
| attack, release | Seconds to follow a rise and a fall |
| memory | Seconds a hit, a shot, a phase change and a hazard are remembered |
| heavy_damage, fast_turn | Damage taken, and degrees a second of the aim, that count in full |
| near | Metres at which an enemy counts in full, and not at all |
| bands, slack | Density under which only the essentials stay and above which all is shown; how far past the edge it must go to come back |
| dwell, fade, stagger | Seconds a band lasts before more is shown again, a fade takes, and one layer waits for the other |
| glass_cost, sight_cost | Density lost behind a covered window and in bad sight |
| speeds | What the "HUD adapts" setting (slowly, normal, fast) makes of attack and release |

## Comms — `data/comms/comms.tres` (`CommsConfig`), `data/comms/banks/*.tres` (`CommsEvent`, `CommsLine`)

How to write lines: `docs/COMMS_STYLE.md`. After a change run `tools/sam_render.gd`.

| Field | Purpose |
|---|---|
| banks | The lines by kind: mission, combat, player, world, support, rival, desk |
| gaps, patience | Per tier (flavor, tactical, warning, critical): seconds of silence before such a line, and seconds it waits once the radio is free and the gap has passed |
| cut_in | Cooldown groups whose critical lines cut into any other |
| recency | Seconds before the same words come again, while there are others |
| flavor_budget, flavor_after | Idle talk a mission at most, and the seconds of silence that bring it |
| no_flavor_above, short_above | Intensity (0 to 1) above which nobody chats, and above which short variants are used |
| chatter_gaps, chatter_budget | What the Radio chatter setting (low, normal, high) makes of the gaps and of the budget |
| linger, shortest | Seconds a subtitle outlasts the voice, and shows at least |
| objectives | Objective text per phase |
| `CommsEvent`: tier, character, reaction | How much it matters, who speaks and how, unless the line says otherwise |
| urgency_min, urgency_max | 0 to 1: the reaction's strength when all is calm, and at the height of the fight |
| cooldown_group, cooldown | Events of one group stay silent for `cooldown` seconds after a line |
| lines | What can be said |
| `CommsLine`: text, short, phonetic | The words with {facts}, the hectic variant, SAM's sounds where it reads them wrong |
| conditions, weight, once_per_mission | Facts that must hold, how likely the line is, and whether it comes once a mission |

## Voices — `data/voice/voices.tres` (`VoiceConfig`, `VoiceProfile`, `ReactionProfile`)

SAM's knobs are 1 to 255: speed (72; more is slower), pitch (64; more is deeper), mouth and throat (128).

| Field | Purpose |
|---|---|
| voices | Speakers: tag (before the subtitle), knobs, radio (over the radio or from a speaker in the room) |
| reactions | Moods: knobs added at full urgency, monotone, wobble, tremble, vowels and pauses (length), cut (s off the end), drive, echo, dropouts and crackle (the radio) |
| urgency_curve | Power from urgency to the share of a reaction |
| vary | Most that speed and pitch move when a line is said again |
| patience, cache_mb | Seconds a line may take to be spoken before it stays a subtitle; memory for spoken lines |
| words | Word -> sounds, where the dictionary has none or the wrong ones |

## Loadout — `data/mech/loadout_default.tres` (`MechLoadout`)

| Field | Purpose |
|---|---|
| slots | The starting loadout: a module id (from the item catalog) per slot name in `Loadout.SLOTS` (head, torso, left_arm, right_arm, shoulder_l, shoulder_r, back, legs, utility), installed at Common without affixes. The left arm's alt is on Mouse 4, the right's on Mouse 5 |

## Items — `data/items/item_catalog.tres` (`ItemCatalog`, `ModuleDef`, `AffixDef`, `SetDef`, `RelicDef`)

Spec v2 9. A run owns `ModuleInstance`s (a module id, a rarity, affix ids and
a roll seed) and installs them in a `Loadout`; `StatResolver.resolve` turns
the chassis, the installed modules, their affixes, set bonuses and the
run's relics into the mech's stats: every `stat_add` first, then every
`stat_mult`. A key names a `MechStats` field, or `hp_<component>` /
`hp_all` for component HP (`test_items` checks every key).
`StatResolver.weapon` gives a weapon module's `WeaponStats`: damage times
the rarity quality, the affixes, and the ammo type on ballistic arm weapons.

| ItemCatalog field | Purpose | Safe range |
|---|---|---|
| modules, affixes, sets, relics, consumables, supports | Everything that can drop, roll or be bought | — |
| starter_deck | A new run's supports, and the deck in a Quick fight | 1 – 3 ids |
| affix_count | Affixes rolled per rarity, Common to Legendary | 0 – 3 each |
| quality_per_rarity | Weapon damage added per rarity step above Common | 0.03 – 0.1 |
| quality_jitter | Seeded spread on that (±) | 0 – 0.04 |

| ModuleDef field | Purpose |
|---|---|
| id, display_name, description | Name in saves (a weapon module shares its weapon's id) and in the hangar |
| slot | `ModuleDef.Slot`: HEAD, TORSO, ARM, SHOULDER, BACK, LEGS, UTILITY |
| two_handed | Takes both arms (sits in right_arm) |
| weight, power_draw, heat_cost | Tonnes and power on top of its weapon's; heat per second while installed |
| tags | Groups for the shop and synergies (weapon, fire, armor...) |
| stat_add, stat_mult | What it changes (see above) |
| weapon | Its `WeaponStats` (arm and shoulder weapons) |
| rarity_min, rarity_max | Rarities it can roll at; a legendary is 4 to 4 |
| set_id | The `SetDef` it is a piece of |
| shop_weight | Relative chance to be offered (M15) |
| unlock_id | Meta unlock that makes it appear; empty: always |

| AffixDef field | Purpose |
|---|---|
| id, display_name, slots, tags | Name, the module slots it can roll on, groups |
| stat_add, stat_mult | Mech stat changes, like a module's |
| weapon_mult | Multipliers on the module's `WeaponStats` fields |
| sets_type, damage_type | Turns the weapon's damage into `damage_type` |
| pierce, blast_add | Armor share ignored; blast radius added (m) |
| weight_mult | Multiplies the module's weight (0 leaves it) |
| rarity_weight | Relative chance to roll |
| exclusive_with | Affixes it never rolls with (the four elements) |
| cursed | Black Market only: never rolled on ordinary modules (Unstable, Overheating, Dead-Weight, Volatile, Sluggish, Power Hungry) |

| SetDef field | Purpose |
|---|---|
| id, display_name | Matches modules' `set_id` |
| two, three, four | Stat adds at 2, 3 and 4 pieces installed (each on top of the last) |

| RelicDef field | Purpose |
|---|---|
| id, display_name, description | Name and hangar text |
| stat_add, stat_mult | Mech stat changes for the whole run |
| effects | Run effects read by name: price_mult, reroll_mult, luck, heal_after_mission, interest, scrap (the economy, M15), repair_mult (Repair Bay costs) |

Extra Support Slot is a relic with `stat_add` `support_slots` 1.

Content (M20 pass): 84 modules (24 arm, 8 shoulder, 12 back, 11 torso,
8 legs, 9 head, 12 utility; 10 legendaries), 28 affixes (6 cursed),
5 sets, 33 relics, 10 consumables. New arm and shoulder weapons are
variants of existing ones (`weapon_stats_<id>.tres`; the base weapon's
sound and arm model). Eight modules carry an `unlock_id` (a MODULE
`MetaUnlock`).

| ConsumableDef field | Purpose |
|---|---|
| id, display_name, description | Name and shop text |
| price | Shop price before inflation |
| stat_add | Mech stat adds for the next mission (then used up) |

## Supports — `data/items/item_catalog.tres` (`SupportDef`), `MechStats` "Support", `MonsterStats` "Interception"

Spec v2 10. A call (hotkey or cockpit switch) spends a deck slot and
sends a `SupportUnit`: an aircraft that flies over the target along the
line of sight, a shell that falls on it, or a drone that flies out from
the mech. After `call_delay` the payload goes off in `count` pulses over
its window (the line's length at 140 m/s, or `duration`). Blasts are
`Combat.explode` at the ground under each point and hurt the mech only
when `danger_close`.

| SupportDef field | Purpose | Safe range |
|---|---|---|
| id, display_name, description | Name in saves, the HUD and the hangar | — |
| rarity, price | Shop rarity (display and card colour) and price before inflation | 150 – 3000 |
| effect | `SupportDef.Effect`: LINE (bombs or napalm along a line), STRIKE (the targeted part), BARRAGE (shells over a zone), SMOKE, EMP (staggers the monster), FLARE (light), DRONES (shots at the target part), REPAIR, SUPPLY | — |
| target_mode | RETICLE, MAP (the tactical table's mark, else the reticle) or SELF | — |
| carrier | AIRCRAFT, SHELL or DRONE: how it gets there | — |
| cooldown | Seconds before the slot can call again | 30 – 120 |
| charges | Calls per mission, 0 = no limit | 0 – 3 |
| call_delay | Seconds from the call to the payload | 2 – 8 |
| interceptable | The monster can shoot its carrier down (aircraft, drones) | — |
| danger_close | Its blasts hurt the mech too | — |
| once_per_run | Once a run, and it spends the whole deck for the mission (Hail Mary) | — |
| damage, damage_type, radius | Each blast or shot | 60 – 4000, —, 4 – 90 |
| spread | Line length (LINE), zone radius (BARRAGE, EMP, SMOKE), light range (FLARE) | 0 – 200 |
| count | Bombs, shells or drone shots | 1 – 20 |
| duration | BARRAGE and DRONES window, EMP stagger, FLARE light, napalm fire | 0 – 40 |
| amount | HP repaired (REPAIR), repair charges (SUPPLY), smoke (SMOKE) | 1 – 400 |

| MechStats field | Purpose | Safe range |
|---|---|---|
| support_slots | Supports carried into a fight (the first owned ones) | 3 – 4 |
| support_cdr_sever, support_cdr_stagger, support_cdr_perfect_block | Share of every running cooldown cut by a sever, a stagger, a perfect block | 0.03 – 0.2 |

| MonsterStats field | Purpose | Safe range |
|---|---|---|
| intercept_range | An interceptable carrier this close (m) gets one roll | 150 – 400 |
| intercept_chance | Chance that roll shoots it down | 0 – 0.6 |
| intercept_time | Seconds until the spit lands (the carrier keeps going until then) | 0.4 – 1.5 |

Ammo types (`Loadout.Ammo`, `StatResolver` constants) change bullet and
shell arm weapons only: armor-piercing adds `AP_PIERCE` pierce;
high-explosive turns rounds into `HE_BLAST` m shells at `HE_DAMAGE`;
incendiary makes them fire damage at `INCENDIARY_DAMAGE`.

## Impact system (`data/impact/impact_config.tres`, `data/impact/impact_bank.tres`)

### `ImpactConfig` (`scripts/impact/impact_config.gd`)

| Field | Purpose | Safe range |
|---|---|---|
| max_trauma_cap | Maximum instantaneous camera trauma allowed | 0.5 – 1.0 |
| max_trauma_per_sec | Sliding 1-second cap on accumulated trauma added | 1.0 – 3.0 |
| max_flash_lights | Simultaneous active impact interior flashes | 1 – 6 |
| max_flashes_per_sec | Photosensitivity limit on high-energy flashes per second | 1 – 3 |
| max_shake_cap | Ceiling on camera shake scaling | 0.5 – 1.5 |
| default_falloff_range | Default quadratic distance attenuation range (m) | 150 – 800 |
| facing_bias | Strength bonus for frontal vs rear impacts | 0.0 – 0.6 |
| reduced_effects_mult | Shake/flash/flicker/haptics/concussion multiplier under Reduced Effects | 0.2 – 0.6 |
| energy_scale_min | Lower clamp on per-event energy scaling | 0.2 – 0.6 |
| energy_scale_max | Upper clamp on per-event energy scaling | 1.5 – 3.0 |
| impulse_to_speed | Knockback speed (m/s) per unit of weapon `physics_impulse` on a struck enemy mech | 0.05 – 0.2 |
| delay_scale | Speed-of-sound divisor multiplier (`distance / (343 * delay_scale)`) | 1.0 – 8.0 |
| max_distance_delay | Cap on acoustic distance delay (s) | 0.5 – 2.5 |
| duck_recovery_speed | Music duck recovery speed (dB/s) | 6.0 – 30.0 |
| concussion_cutoff_hz | Low-pass cutoff during concussion audio effect (Hz) | 300 – 1200 |
| contrast_dip_db | Music/ambience dip before heavy monster attacks (dB) | -12 – -2 |
| contrast_dip_duration | Duration of telegraph contrast dip (s) | 0.2 – 2.0 |

### `ImpactBank` (`scripts/impact/impact_bank.gd`)

| Field | Purpose | Safe range |
|---|---|---|
| profiles | Array of `ImpactProfile` resources indexed by `id` | — |

### `ImpactProfile` (`scripts/impact/impact_profile.gd`)

| Field | Purpose | Safe range |
|---|---|---|
| id | Profile key matching weapon id, attack id, explosion or hit kind | — |
| category | Profile category (`weapon`, `attack`, `explosion`, `movement`, `hit`) | — |
| weapon_class | Weapon signature family (`rotary`, `cannon`, `shotgun`, `rifle`, `sniper`, `plasma`, `missile`, `flame`, `melee`) | — |
| base_energy | Reference physical energy for scaling impulses and loudness | 10 – 5000 |
| tier | Severity tier (`0` light, `1` medium, `2` heavy, `3` massive) | 0 – 3 |
| camera_trauma | Camera trauma added at zero distance | 0.0 – 1.0 |
| camera_kick | Rotational pitch/yaw/roll kick (deg) | 0 – 8 |
| camera_fov_punch | Instantaneous horizontal FOV kick (deg) | -6 – 8 |
| camera_duration | Nominal camera impulse duration (s) | 0.05 – 1.0 |
| camera_directional | Weight of impact-direction bias on camera kick | 0.0 – 1.0 |
| camera_falloff_range | Distance falloff range for this profile (m; 0 = default) | 0 – 800 |
| cockpit_flash_color | Interior flash tint | — |
| cockpit_flash_energy | Interior OmniLight flash intensity | 0.0 – 10.0 |
| cockpit_flash_duration | Interior flash decay time (s) | 0.0 – 0.5 |
| cockpit_rattle | Charm/hanger impulse and screen jitter strength | 0.0 – 6.0 |
| cockpit_sparks | Overhead spark burst count | 0 – 24 |
| cockpit_hud_glitch | Diegetic HUD glitch burst strength | 0.0 – 1.0 |
| audio_layers | Layered sound event ids played by `AudioImpact` | — |
| audio_rumble | Optional low-frequency rumble sound event for heavy/massive tiers | — |
| audio_duck_db | Music duck amount on heavy impacts (dB) | -12 – 0 |
| audio_duck_duration | Music duck hold duration (s) | 0.0 – 1.0 |
| audio_concussion_radius | Radius (m) within which massive impacts trigger concussion | 0 – 120 |
| audio_concussion_duration | Concussion low-pass and ring duration (s) | 0.0 – 2.5 |
| vfx_muzzle | Muzzle VFX id spawned on shot | — |
| vfx_impact | Impact burst VFX id | — |
| vfx_shockwave | Shockwave ring VFX id | — |
| vfx_scale | VFX spawn scale multiplier | 0.2 – 4.0 |
| vfx_dust_blast | Ground dust blast scale near low-altitude shots | 0.0 – 3.0 |
| physics_impulse | Weapons: knockback on an enemy mech this weapon hits (times `impulse_to_speed`) | 0 – 250 |
| physics_knockback | Player hit profiles: push on the player mech (m/s) | 0 – 20 |
| physics_joint_kick | Monster spring-joint flinch impulse | 0.0 – 3.0 |
| shockwave_radius | Expanding destruction shockwave ring radius (m) | 0 – 200 |
| shockwave_speed | Shockwave ring expansion speed (m/s; 0 = `ShockwaveManager.RING_SPEED`) | 0 – 250 |
| aftershocks | Aftershocks scheduled after this event (one batch per site while pending) | 0 – 3 |
| haptics_weak | Gamepad weak motor intensity | 0.0 – 1.0 |
| haptics_strong | Gamepad strong motor intensity | 0.0 – 1.0 |
| haptics_duration | Gamepad rumble duration (s) | 0.0 – 1.0 |

## Diegetic HUD & Condition Events (`data/ui/condition_events.tres`)

### `HudWidgetDef` (`scripts/ui/hud_widget_def.gd`)

| Field | Purpose | Safe range |
|---|---|---|
| id | Widget identifier (`glass.*` or `screen.*`) | — |
| display_name | Human-readable widget name | — |
| surface | Target surface (`glass` or `S1`..`S7`) | — |
| min_density | Minimum HUD density mode (`0` Minimal, `1` Standard, `2` Full Analysis) | 0 – 2 |
| reveals_enemy_health | Hard UI audit flag; must always be `false` for release widgets | `false` |

### `ConditionEventBank` (`scripts/ui/condition_event_bank.gd`)

| Field | Purpose | Safe range |
|---|---|---|
| events | Array of `ConditionEvent` entries | — |

### `ConditionEvent` (`scripts/ui/condition_event.gd`)

| Field | Purpose | Safe range |
|---|---|---|
| id | Condition cue key (`ARMOR_BREACH`, `PLATE_LOST`, `PART_SEVERED`, `WEAPON_DISABLED`, `LEG_DISABLED`, `CORE_EXPOSED`, `STAGGERED`, `COLLAPSED`, `REGENERATING`, `ENRAGED`, `PHASE_SHIFT`) | — |
| banner_text | Primary non-numeric banner headline | — |
| secondary_label | Optional secondary technical subtitle, small under the headline | — |
| audio_cue | SoundEvent id played when the banner triggers | — |
| priority | Higher priority sorts ahead in the 2-banner visible queue | 1 – 10 |
| cooldown | Anti-spam cooldown before the same event may re-trigger (s) | 0.5 – 10.0 |
| duration | Banner display duration (s) | 1.0 – 5.0 |

## The windshield (`data/mech/glass/*.tres`, `GlassConditionDef`, `GlassState`)

What lies on the glass is counted at three places each: where no blade goes,
ahead of the blades and behind them. One file per condition.

| GlassConditionDef field | Purpose | Safe range |
|---|---|---|
| id | water, snow, dust, dirt, soot, smear, frost or fog | – |
| hides | Share of the view a full coat hides (all together at most `GlassState.MOST_HIDDEN`, .65) | 0 – 0.9 |
| dry_takes, washed_takes | Share one sweep takes off, dry and with the washer | 0 – 1 |
| pushed | Share of that left lying where the blades turn round | 0 – 0.2 |
| smears | Share a dry blade spreads into a film (SMEAR) | 0 – 0.7 |
| scratches | Scratches a dry sweep over a full coat leaves for good | 0 – 0.1 |
| gathers, fades, melts | Share per second it comes, goes by itself, and goes under the heating | 0 – 0.3 |

`GlassState` constants: `TANK` sprays of washer fluid, `WIPE_TIME` a sweep,
`REST` the pause per setting of the dial, `DRAW` and `WARMS` what the heating
costs the reactor and adds in heat, `ETCH_AFTER` seconds until acid eats in,
`WORN` wiper health below which the blades leave streaks. `MechStats.auto_clear`
(1 with the Auto-Clear System) runs all of it; `Settings.glass_assist` does so
more slowly.

## Cockpit Variants (`data/mech/cockpit_bank.tres`)

### `CockpitBank` (`scripts/mech/cockpit_bank.gd`)

| Field | Purpose | Safe range |
|---|---|---|
| cockpits | Array of purchasable `CockpitDef` layouts (`panoramic_canopy`, `wide_visor`, `dome`, `narrow_slit`) | 4 entries |

### `CockpitDef` (`scripts/mech/cockpit_def.gd`)

| Field | Purpose | Safe range |
|---|---|---|
| id | Unique cockpit identifier | — |
| display_name | Display name shown in shop and hangar | — |
| description | Short cockpit trade-off summary | — |
| price_tier | Cosmetic/price tier (no stat bonuses or affixes) | 1 – 3 |
| price | Base credit cost before depth inflation and relic discounts | 300 – 1200 |
| scene_path | Optional exterior/interior mesh scene path (empty uses procedural placeholder interior) | — |
| eye_position | Default pilot eye offset inside cockpit local space (m) | `Vector3(0, 0.35..0.55, -0.4..-0.2)` |
| glass_panes | Array of pane dictionaries (`id`, `center`, `size`, `rot_deg`, `opening`, `more_glass`, `hp`, `seed`); `opening` is the clear glass the eye sees in the pane, in tangents of the view (x right, y up), where the glass HUD puts its widgets and marks; `more_glass` (optional) is a second box of clear glass that only its lines on the world reach: `test_cockpit_variants` casts rays through both | 1 – 4 panes |
| hud_rect | The glass HUD's canvas: the whole window from the eye, pillars included, in tangents of the view; must hold every `opening` | within ±1.75 × -0.7..1.0 |
| struts | Array of physical strut bounding boxes (`center`, `size`, `rot_deg`) creating genuine blind spots | 1 – 6 struts |
| screen_layout | Mapping of all 7 required screens (`S1`..`S7`) to `{pos, size, rot_deg, look_at_eye}` | S1 – S7 |
| panel_origin | Console deck origin for the 12 physical `Panel_*` controls (m) | `Vector3(0, -0.7..-0.4, -1.8..-1.3)` |
| panel_rot_deg | Console deck tilt in degrees | `Vector3(15..40, 0, 0)` |
| panel_spacing | Spacing between adjacent panel controls (m) | 0.16 – 0.24 |
| light_positions | Positions for `Light_Interior` and `Light_ImpactFlash` | 2 positions |
| cosmetic_style | Style identifier for cockpit trim and finish | — |
| reference_area | Reference glass area (m²) where derived `exposure_multiplier` equals `1.0` | 5.0 – 8.0 |

## Vision Assist Sensor Tiers (`data/mech/sensor_tiers.tres`)

### `SensorTierBank` (`scripts/mech/sensor_tier_bank.gd`)

| Field | Purpose | Safe range |
|---|---|---|
| tiers | Array of `SensorTierDef` resources for Basic (0), Advanced (1), and Elite (2) | 3 entries |
| advanced_head_ids | Head module ids granting Advanced vision assist | — |
| elite_head_ids | Head module ids granting Elite vision assist | — |

### `SensorTierDef` (`scripts/mech/sensor_tier_def.gd`)

| Field | Purpose | Safe range |
|---|---|---|
| tier | Tier index (`0` Basic, `1` Advanced, `2` Elite) | 0 – 2 |
| id | Tier identifier (`basic`, `advanced`, `elite`) | — |
| display_name | Human-readable optics tier label | — |
| scan_time | Reticle hold time (s) required to complete an Analysis Scan onto S3 | 0.5 – 3.0 |
| scan_range | Maximum target tracking and scan range (m) | 300 – 1500 |
| part_frames | Enables individual monster part tracking frames | `false` / `true` |
| predicted_path | Enables predicted target movement path overlay | `false` / `true` |
| projectile_arcs | Enables incoming hostile projectile arc trajectories | `false` / `true` |
| danger_zones | Enables ground danger zones matched to attack hit shapes | `false` / `true` |
| lock_warnings | Enables directional incoming lock-on vector indicators | `false` / `true` |
| pattern_readout | Enables attack pattern display near target frames during telegraphs | `false` / `true` |
| structural_analysis | Enables Elite building integrity overlay and collapse warnings | `false` / `true` |
| wireframe_vision | Enables Elite wireframe enemy silhouette through smoke/fog/rubble | `false` / `true` |
| multi_priority | Enables Elite multi-target priority (`P1`..`P3`) tagging | `false` / `true` |
| dimming | How far the polarised glass darkens in a flash or against the sun (off during EMP) | 0.0 – 0.7 |
| ecm_resistance | Fractional reduction applied to incoming ECM jamming strength | 0.0 – 0.75 |

## Gameplay Hooks (`data/mech/sync_config.tres`)

### `AttackStats` addition (`scripts/monster/attack_stats.gd`)

| Field | Purpose | Safe range |
|---|---|---|
| display_name | Human-readable attack name shown by the diegetic Pattern Readout during telegraphs (falls back to formatted `id`) | — |

### `SyncConfig` (`scripts/mech/sync_config.gd`)

| Field | Purpose | Safe range |
|---|---|---|
| min_ratio, max_ratio, start_ratio | Sync bounds and mission start ratio (%) | 0, 150, 80 |
| gain_perfect_block | Sync gained on a perfect shield block | 2 – 8 |
| gain_perfect_dodge | Sync gained on a boost i-frame dodge | 2 – 6 |
| gain_weak_hit, gain_weak_streak_cap, weak_streak_window | Weak-point streak sync per hit, cap per streak, and decay window (s) | 1, 5, 3 – 6 |
| gain_sever, gain_kill | Sync gained on severing a monster part or landing a killing blow | 4 – 10, 6 – 12 |
| undamaged_interval, gain_undamaged | Interval (s) without damage and sync gained | 8 – 15, 1 – 4 |
| damage_loss_per_100, damage_loss_cap | Sync lost per 100 damage taken and per-hit cap | 0.5 – 3.0, 6 – 20 |
| loss_overheat, loss_system_failure | Sync lost on overheat or component destruction | 5 – 15, 3 – 10 |
| idle_range_m, idle_interval, loss_idle | Long-range idle distance (m), interval (s), and sync lost | 180 – 300, 4 – 8, 0.5 – 2.0 |
| low_threshold, max_aim_latency_sec | Sync ratio below which aim smoothing latency ramps up (max 80 ms) | 50 – 70, 0.04 – 0.10 |
| high_threshold, peak_threshold | Sync thresholds for +5% and +10% combat bonuses & HUD glow | 95 – 105, 115 – 130 |
| high_damage_bonus, high_cooldown_bonus | Damage and cooldown recovery bonus at `high_threshold` | 0.03 – 0.10 |
| peak_damage_bonus, peak_boost_bonus | Damage and boost recharge bonus above `peak_threshold` | 0.08 – 0.15 |

## Enemy Mechs (`data/enemy_mech/enemy_mech_bank.tres`)

### `EnemyMechBank` (`scripts/enemy_mech/enemy_mech_bank.gd`)

| Field | Purpose | Safe range |
|---|---|---|
| profiles | Array of `PilotProfile` tiers (Rookie, Regular, Veteran, Ace, Rival) | 5 entries |
| archetypes | Array of `EnemyMechDef` archetypes (Skirmisher, Assault, Sniper, Jammer, Flamer, Siege, Repair Support) | 7 entries |
| silhouettes | Map of 9 chassis silhouette ids (3 Light, 3 Medium, 3 Heavy) to body scale vectors | 9 entries |

### `PilotProfile` (`scripts/enemy_mech/pilot_profile.gd`)

| Field | Purpose | Safe range |
|---|---|---|
| tier, id, display_name | Pilot skill tier (`0` Rookie .. `4` Rival) and labels | 0 – 4 |
| reaction_time | Reaction delay before dodging/evading (enforced floor `>= 0.25 s`) | 0.25 – 0.70 |
| aim_error_deg, min_aim_error_deg | Base angular aim scatter and fairness accuracy floor (deg) | 1.5 – 10.0, 0.7 – 4.5 |
| lead_skill | Target velocity lead compensation skill | 0.2 – 0.95 |
| aggression, courage, evade_skill, coordination, cover_use, ability_use | Utility AI tactical personality weights | 0.1 – 0.95 |
| fire_duty | Share of each 3 s cycle the pilot holds the trigger on normal weapons (telegraphed shots aside) | 0.3 – 0.95 |
| can_eject, eject_structure_frac | Enables Veteran/Ace non-Rival ejection capsule below structure threshold | `false`/`true`, 0.1 – 0.3 |
| can_use_support | Enables Veteran+ single telegraphed tactical support per fight | `false` / `true` |
| telegraph_duration | Mandatory warning duration before sniper, heavy charge, or missile salvo (s) | 0.8 – 1.8 |
| drop_chance | Base defeat module drop chance (Rookie 8% .. Rival 100%) | 0.08 – 1.0 |

### `EnemyMechDef` (`scripts/enemy_mech/enemy_mech_def.gd`)

| Field | Purpose | Safe range |
|---|---|---|
| id, display_name, archetype | Archetype identifier and labels | — |
| chassis_id, weight_class, threat_rating | Chassis silhouette id, weight class (0..2), and HUD threat rating (1..5) | 0 – 2, 1 – 5 |
| preferred_range_min, preferred_range_max | Preferred engagement distance band (m) | 25 – 350 |
| faction_color, accent_color | Faction paint and trim colors | — |
| arm_pool, shoulder_pool, head_pool, torso_pool, back_pool, legs_pool, utility_pool | Module id pools sampled from player `ItemCatalog` respecting weight & power | — |
| is_sniper, is_jammer, is_repair_support, is_siege, uses_shield | Archetype special role flags | `false` / `true` |
| weapon_class_tag | Weapon-class tag shown on diegetic target frames | — |

### `DropConfig` (`data/enemy_mech/drop_config.tres`)

Enemy-mech module drops, the run Rival's adaptation, and mid-mission ambushes (v2.1 X7). Monsters never drop anything; only enemy mechs drop modules.

| Field | Purpose | Safe range |
|---|---|---|
| clean_removal_overkill_limit | A weapon-bearing component destroyed with post-armor overkill ≤ this multiple of its remaining HP guarantees its module as a salvage candidate | 1.0 – 2.5 (1.5) |
| max_candidates | Salvage candidates offered after a fight (the player keeps one, the rest sell for credits) | 1 – 5 (3) |
| defeat_drop_rates | Defeat drop chance per `PilotProfile.Tier` (Rookie, Regular, Veteran, Ace, Rival) | 0.0 – 1.0 (Rival 1.0) |
| ace_legendary_chance | Chance an Ace drop is upgraded to Legendary | 0.0 – 0.2 (0.08) |
| rival_legendary_chance | Chance a Rival drop is upgraded to Legendary | 0.0 – 0.5 (0.25) |
| rival_max_resist | Hard cap on any Rival damage-category resistance | 0.1 – 0.5 (0.35) |
| rival_resist_step | Resistance gained per encounter against the player's top damage category | 0.05 – 0.2 (0.12) |
| rival_escape_bonus | Strength (HP) multiplier added each time the Rival escapes | 0.05 – 0.3 (0.15) |
| rival_max_escape_bonus | Cap on the cumulative escape strength bonus | 0.2 – 0.6 (0.45) |
| ambush_chance | Chance a non-mech combat node past row 0 schedules a mid-mission lance ambush | 0.0 – 0.4 (0.22) |
| ambush_delay_s | Seconds into the fight before the ambush lance arrives | 10 – 60 (22) |

## Art Direction & Look-Dev (Asset Pass A1)

### `ArtPalette` (`data/art/palette.tres`)

Canonical "used future" retro-industrial palette locked in Milestone A1.

| Field | Purpose | Safe range |
|---|---|---|
| mech_olive_drab, mech_rust_orange, mech_dull_yellow, mech_off_white | Primary retro-industrial mech hull and trim paints | desaturated mid-value sRGB |
| mech_stencil_dark, mech_stencil_light | Stencilled hull numbering and hazard markings | high-contrast dark/off-white |
| world_concrete, world_brick, world_muted_green, world_asphalt | Gritty city base surface tones | desaturated world tones |
| biome_snow, biome_ash, biome_ochre, biome_volcanic_red | Per-biome environmental accent tones | biome-disciplined sRGB |
| ui_amber, ui_green, ui_danger_red, ui_support_cyan, ui_near_black | Retro phosphor HUD and UI theme palette (`#FFB000` amber primary) | phosphor accents on near-black |
| emissive_warning, emissive_heat_glow, emissive_weakpoint | Strictly reserved emissive accent colours | warning / heat / weakpoint only |
| grime_tint, rust_tint | Unified world-space wear/grime/rust shader tints | dark soot & iron oxide |

### `GradingPreset` (`data/art/grading/{dawn,day,dusk,night,overcast,storm}.tres`)

Filmic tonemapping, colour-grading 1D LUT, fog, and directional light presets per time of day / weather.

| Field | Purpose | Safe range |
|---|---|---|
| id, display_name | Preset identifier and human label | — |
| tonemap_exposure, tonemap_white | Filmic exposure and white-point | 0.8 – 1.3, 4.0 – 8.0 |
| brightness, contrast | Global colour grading adjustments | 0.85 – 1.2, 0.95 – 1.25 |
| saturation | The film look: colour left in everything but blood, fire and what glows | 0.6 – 0.9 |
| color_correction | 1D colour-correction `GradientTexture1D` LUT | 64-px gradient |
| fog_enabled, fog_color, fog_density, fog_sky_affect | Atmospheric haze and sky blend | density 0.0004 – 0.003 |
| ambient_energy | Ambient light of the style test | 0.2 – 1.2 |
| sky_energy | How bright the preset's sky panorama is drawn (each photograph has its own exposure) | 0.1 – 1.2 |
| sun_color, sun_energy, sun_pitch_deg, sun_yaw_deg | Key directional light hue, strength, and elevation/azimuth | energy 0.4 – 2.5 |

## Real-Asset Performance & Memory Budgets (Asset Pass A11)

Measured with 508/508 real assets active (PBR materials, HDRIs, 119 audio events, 6 cockpits, 37 mech GLBs, 27 city GLBs, 15 monster GLBs + 6 skin sets, 13 VFX flipbooks/maps, 12 biome GLBs) on Godot 4.8 Forward+ (`llvmpipe` Vulkan for real renderer VRAM/draw calls; `--headless --fixed-fps 60` for CPU frame time, streaming, and soak):

| Metric | Budget (Asset Spec §12 / v2 §18) | Measured |
|---|---|---|
| VRAM — Medium (textures + meshes + targets) | <= 2,500 MB (2.5 GB) | **349.4 MB** (textures 271.8 MB, buffers 33.0 MB) |
| VRAM — High (incl. SDFGI, SSR, volumetric fog, 4K shadows) | <= 4,500 MB (4.5 GB) | **732.7 MB** (textures 616.5 MB, buffers 68.8 MB) |
| Draw calls — City dusk Medium / High | <= 1,500 main view on High | Medium **1,120** (main 379 + shadows 532); High **1,782** total (**379** main + 1,194 4-split shadows) |
| Draw calls — Biomes aerial (volcanic / tundra / forest, Medium) | <= 1,500 | **571** / **545** / **556** |
| Mission cold load time (`arena.tscn`) | < 15.0 s | **4.36 s** |
| CPU frame time (`perf_budget`, High, 3 collapses + debris storm) | mean < 8.0 ms, p99 < 16.7 ms, max < 33.3 ms | mean **4.71 ms**, p99 **15.35 ms**, max **25.89 ms** (bodies 142/150, particles 18,090/20,000, integrity 1.57 ms, collider 1.04 ms) |
| Biome CPU frame time (`biome_perf`, all biomes) | mean < 8.0 ms, p99 < 16.7 ms | mean **3.15–3.45 ms**, p99 **5.81–9.98 ms**, max **12.7–14.8 ms** |
| Chunk-stream commit peak (`stream_traverse`, 5 km sprint) | <= 4.0 ms | **2.65 ms** (slowest step 2.25 ms after `Building.prewarm()`) |
| 30-minute soak (`soak -- --soak=1800`) | 0 errors/warnings, bounded nodes | **OK** (`0` warnings/errors, 295 attacks, nodes `3244 -> 3213`) |
| Repository asset footprint (`assets/`, `prune_unused.py`) | 0 unreferenced assets | **115 MB** (`0` unreferenced files) |


## Performance budgets — `data/perf/budgets.tres` (`PerfBudgets`)

Spec v2.3 2.2 targets on the reference machine at Medium, 60 FPS. The perf
scenarios (`tests/perf/`) fail on the count budgets; frame-time splits are
reported (headless runs have no GPU timings, so the GPU rows are checked by
hand on real hardware).

| Field | Purpose | Safe range |
|---|---|---|
| frame_ms | Whole frame (60 FPS) | 16.6 |
| physics_ms, scripts_ms, simulation_ms, render_cpu_ms | CPU splits: physics step, game scripts, world sims (fire, smoke, integrity), render submission | 2 – 5 each |
| gpu_opaque_ms, gpu_shadows_ms, gpu_transparent_ms, gpu_post_ms | GPU splits by pass | 2 – 6 each |
| draw_calls, triangles | Main view plus shadows, and triangles drawn | 1500 – 3000, 3M – 10M |
| active_bodies | Awake rigid bodies (debris, props, vehicles) | 150 – 400 |
| debris_records | Persistent debris kept by the persistence layer (baked, not bodies) | 500k – 3M |
| static_colliders, dynamic_colliders | Collision shapes in the loaded area, static and moving | 10k – 40k, 150 – 500 |
| particles_peak, particles_sustained | Live particles at a spike and held over seconds | 50k – 250k, 20k – 80k |
| lights_shadowless, lights_shadowed | Dynamic lights at once, without and with shadows | 16 – 48, 1 – 4 |
| overdraw_layers | Transparent layers deep at the worst pixel (smoke, fire, blood) | 4 – 8 |
| vram_mb, ram_mb | Memory at Medium | 3000 – 6000, 6000 – 12000 |

## Performance governor — `data/perf/governor.tres` (`GovernorConfig`)

Spec v2.3 2.4. `PerfGovernor` measures each frame (the slower of CPU and
GPU) against `Settings.target_fps` (30, 45 or 60; the governor is a setting,
on by default, off in headless runs) and steps its knobs in this order when
it is over, and back up in reverse when it has room: how the glass bends
light, its glare, render scale, running blood, particle spawns, effect LOD,
shadow distance, the mirror, ambient life, what lies on the glass. Each
knob runs from the tier's value (render scale: `QualityPreset.render_scale`
is the ceiling) to its floor in `steps` steps. It changes nothing persistent
and no gameplay. `tests/unit/test_perf_governor.gd` holds the order and the
hysteresis.

| Field | Purpose | Safe range |
|---|---|---|
| smoothing | Weight of a new frame in the smoothed frame time | 0.05 – 0.2 |
| over_ratio | Smoothed frame above target x this counts as over | 1.03 – 1.15 |
| under_ratio | Below target x this counts as room to restore | 0.7 – 0.9 |
| degrade_hold, restore_hold | Seconds over (under) before one step down (up); restore is slower on purpose | 0.3 – 1, 2 – 8 |
| cooldown | Seconds after any step before the next | 0.5 – 2 |
| steps | Steps from a knob's tier value to its floor | 3 – 6 |
| order | The knobs (`PerfGovernor.Knob`), the first to go first (spec v2.5 9.2) | each once |
| refraction_min, glare_min, wear_min | Floors of the glass: fineness of its lenses, streaks and glare, layers of drops and frost | 0 – 0.5 |
| render_scale_min | Render scale floor (spec: 0.6) | 0.5 – 0.7 |
| blood_flow_min | Share of the rivulets of blood followed, and how often (`BloodFlow.detail`); blood that is not followed lies still, none is lost | 0.2 – 0.6 |
| particles_min | Particle spawn multiplier floor (spec: 0.4) | 0.3 – 0.6 |
| effect_lod_min | Lowest effect LOD: the effect budget's distances (`lod_near`, `lod_far`, `flames_far`) are divided by it, so effects thin and drop out sooner | 0.3 – 0.7 |
| shadow_min | Share of the tier's shadow distance | 0.4 – 0.8 |
| mirror_min | Share of the tier's mirror size (`QualityPreset.mirror`) | 0.3 – 0.7 |
| ambient_min | Ambient life density (birds, traffic; read once S6 adds them) | 0.2 – 0.5 |

## Effect budget — `data/vfx/effect_budget.tres` (`EffectBudgetConfig`)

Spec v2.3 7.2: `VfxManager.budget` (`EffectBudget`) counts live particles by
category (smoke, fire, dust, sparks, trails, blood, weather; effects map to
one in `EffectLibrary.CATEGORY`). The sustained and peak counts are
`PerfBudgets` `particles_sustained` / `particles_peak` times the tier's
`particle_mult`. A burst may run between them for `peak_time`; effects out
of view are low priority, ones spawned at scale 2+ high. Emitters attached to
an owner (fires, stumps, thrusters, weather) are counted but never refused.
`VfxManager.lights` (`LightBudget`) keeps `lights_shadowless` on, flashes
first, then registered lights by priority over distance; the nearest fires
take the `lights_shadowed` shadows.

| Field | Purpose | Safe range |
|---|---|---|
| shares | Each category's share of the cap (they may add up past 1) | 0.1 – 0.5 each |
| peak_time | Seconds a burst may stay over the sustained budget | 2 – 8 |
| low_share | Out-of-view effects stop once live particles pass this share of sustained | 0.4 – 0.8 |
| min_grant | A thinned effect below this share of its particles is refused | 0.1 – 0.5 |
| lod_near, lod_far | Full count within lod_near; past lod_far only high-priority effects (m, over the governor's effect LOD) | 50 – 250, 600 – 1200 |
| lod_min | Particle share at lod_far | 0.2 – 0.5 |
| smoke_merge | A fire this close (m) to one with its own smoke column shares that column | 15 – 50 |
| flames_far | Past this distance (m, times the governor's effect LOD) a fire shows only its smoke column and light | 150 – 500 |

The blood share is 0.375: 15,000 sustained and 56,250 at peak on Medium
(spec v2.3 8.3: 15,000 and up to 60,000).

## Blood — `data/vfx/sprays/<id>.tres` (`BloodEmissionProfile`)

Spec v2.9 2 and 3. `VfxManager.spray(id, pos, dir, scale, carry, shooter)` throws a
burst: `scale` is the wound and the hit's energy (the monster passes its height over 40 m times the hit's); its volume grows with
the square, its speed with the square root. What flies are parcels
(`BloodGouts`), what lies are marks (`BloodField`), what runs, drips and
pools is `BloodFlow`; the sum is always what was poured. `BloodModel` keeps
a body's wounds, which bleed by the `arterial` jet until they clot; the body
itself never runs dry.
Gore Off removes all of it; Reduced halves it, throws no `gush` or `slug`,
no jet over 20 m, and lets nothing run. Try them in
`scenes/dev/blood_lab.tscn`. Profiles: `arterial` (every open wound),
`puff` (light hits), `fan` (heavy flesh hits, broken jaw, head and legs),
`exit` (weak points; a fan back at a shooter in range), `strands`,
`curtain` (severings, death bursts, the finisher), `mist`, `chunk_shower`,
`blood_storm` (Large deaths and severings: thrown up, it rains down).

| Field | Purpose | Safe range |
|---|---|---|
| kind | jet, burst, gush, slug or mist (Reduced gore leaves out gush and slug) | — |
| pool | Pooled copies of its aerosol and torn flesh | 1 – 16 |
| volume | m3 at scale 1 | 0.02 – 10 |
| parcels | How many parts it leaves in; each breaks up into 48 drops | 3 – 80 |
| arc_length | m it carries on flat ground at 45 degrees without the air (launch speed) | 6 – 44 |
| spread | Cone (deg) at scale 1; widens with sqrt(scale) up to 85 | 5 – 70 |
| stray | m/s with which a parcel's drops part from each other | 1 – 5 |
| leave | Seconds it takes to leave the wound: longer ropes | 0.1 – 1.5 |
| sheet | Curtain width (m): it leaves along a line across its way | 0 – 40 |
| pulse_hz | A jet's heartbeats a second | 1 – 2 |
| aimed | Share of it thrown at the mech from close by, less the farther it is (none from 110 m) | 0.2 – 0.5 |
| mist | Aerosol cards | 0 – 20 |
| chunks | Torn flesh | 0 – 40 |
| back_splash | Exit sprays: scale of the fan thrown back at a shooter within back_range | 0.3 – 0.8 |
| back_range | m | 30 – 100 |

## Work scheduler — `data/perf/work_scheduler.tres` (`WorkSchedulerConfig`)

Spec v2.3 2.6 rule 3. Non-critical work asks `WorkScheduler.allow(queue)`
before a job and `charge(queue, usec)` after; a queue's first job in a
physics frame always runs, later ones only within its budget. Queues:
`integrity` (structural passes, `City`), `colliders` (building collider
rebuilds), `detach` (collapsing building sections), `rubble` (rubble cell
meshes, heightfields and colliders, `DebrisPool`). Their sum is the spec's
2 ms destruction/simulation budget (`PerfBudgets.simulation_ms`; the unit
test checks).

| Field | Purpose | Safe range |
|---|---|---|
| budgets_ms | Queue name to milliseconds a physics frame | 0.2 – 2 each |
| default_ms | Budget of a queue not listed | 0.5 |


## Blast chunking — `data/monster/blast_chunking.tres` (`BlastChunkingConfig`)

How blasts strip a kaiju's hide and flesh (spec v2.9 chapter 6; `ShellDamage`).
Its cells come from `tools/shell_cells.py` (about 5,000 a kaiju).

| Field | Value | What it does | Safe range |
|---|---|---|---|
| `tier_damage` | 130, 700 | damage from which a blast is T2, T3 | rising |
| `tier_cells` | 12, 60, 250 | most cells one blast of T1, T2, T3 takes off | the spec's caps |
| `chip_min_energy` | 400 | what is no explosion strips hide only from this damage on | 200-1000 |
| `chip_cells` | 3 | and at most this many cells (heavy melee: T1's) | 1-6 |
| `part_per_second` | 90 | most cells a part loses in a second | 30-200 |
| `skin_share`, `flesh_share` | .7, .6 | most of a part's hide and flesh that blasts ever take | the spec's floors |
| `skin_toughness`, `horn_toughness`, `wing_toughness`, `flesh_toughness` | 24, 60, 18, 48 | blast damage a cell stands (each its own .6 to 1.5 of it; it adds up) | 10-300 |
| `loosened` | .12 | share of its toughness a cell loses with each neighbour gone (at most .6) | 0-.2 |
| `shreds_per_cell`, `shreds_most` | 3.5, 160 | shreds that fly per cell torn off, and at most from one blast | 1-6, 50-300: each stays on the map |
| `shred_size` | .42 | m, a middling shred (.4 to 3 times that) | .2-.8: bigger ones look like plates |
| `chunk_speed` | 27 | m/s they fly at from T1; half as much again from T3 | 10-40: slower ones never leave the smoke |
| `skinless_armor`, `fleshless_armor` | .4, .15 | share of a part's armor left where hide, flesh is gone | 0-1 |
| `bare_damage` | 1.15 | what bare flesh takes of a hit | 1-1.5 |
| `tell_share` | .2 | share of a part's hide gone when ARMOR STRIPPED shows (half of it for flesh) | .1-.5 |

## Rubble — `data/city/rubble.tres` (`RubbleConfig`)

Spec v2.3 5.2-5.4. Debris pieces are Active bodies until they rest, then
records in `DebrisRegistry` (Frozen: own collider; Baked: the cell's rubble
heightfield) for the rest of the mission. Blasts and footsteps wake records
back into bodies.

| Field | Meaning | Range |
|---|---|---|
| settle_speed | m/s under which a piece is settling | 0.2 – 0.5 |
| settle_spin | rad/s under which a piece is settling | 0.3 – 1 |
| settle_time | s settling before it freezes into a record | 0.3 – 1.5 |
| big_piece | m: a resting piece this wide keeps its own static collider; smaller ones raise the heightfield | 1 – 3 |
| collider_ring | m: cells this near the mech have colliders | 200 – 600 |
| small_range | m: draw distance of pieces under big_piece | 200 – 500 |
| big_range | m: draw distance of bigger pieces | 600 – 1800 |
| spawn_per_frame | queued spawns started a physics frame | 8 – 64 |
| queue_age | s a queued spawn waits before it is laid straight onto the surface below | 2 – 8 |
| wake_per_frame | records woken a physics frame (spec 5.4: 400) | 100 – 400 |
| heap_slope | heightfield ramp around heaps, rise per metre (1 = 45 degrees) | 0.6 – 1.2 |
| full_slow_depth | m of rubble at which the mech's `rubble_move_mult` applies in full | 1 – 4 |
| monster_slow | monster speed multiplier on full_slow_depth of rubble | 0.7 – 1 |
| recover_below | m: a piece under this fell out of the world and is put back on the surface | -50 – -10 |
| blast_wake | wake speed (m/s) per point of blast damage | 0.02 – 0.1 |
| blast_wake_max | m/s | 10 – 40 |
| footstep_wake | m/s a footstep kicks small pieces | 2 – 8 |
| footstep_pieces | small pieces one footstep may kick | 0 – 12 |
| material | `MaterialDef` id debris breaks as (density, fracture energy) | reinforced_concrete |
| l0_size | m: pieces this big and up break into L1 bodies | 3 – 6 |
| l1_size | m: pieces this big and up break into L2 pebble records; smaller ones never break | 0.6 – 1.5 |
| l1_toughness | times the material's fracture energy an L1 piece needs | 1 – 4 |
| fracture_spread | m/s the children of a broken L0 piece fly apart | 1 – 6 |
| fracture_per_frame | pieces broken a physics frame (the rest wait their turn) | 2 – 12 |
| blast_fracture | J/m^3 of blast per point of its damage at the centre (falls off to 0 at its radius) | 400 – 2000 |
| rebar_color | colour of the bars a hanging chunk dangles from | dark rust |
| rebar_bars | bars drawn per hanging chunk | 2 – 4 |
| crater_damage | blast damage at ground level that leaves a crater (0 = never) | 100 – 600 |
| crater_pieces | rubble records in a crater's rim | 6 – 16 |
| crater_piece_size | m, rim pieces (jittered) | 0.6 – 1.5 |
| crater_color | rim rubble colour | dark grey |

## Materials — `data/city/materials/*.tres` (`MaterialDef`)

Spec v2.3 6.1. What a building's structure (columns, slabs) and facade
(walls) are made of; `BuildingArchetype.structure` / `facade` pick them,
`RubbleConfig.material` is the debris'. Mass and design loads come from
density and fill; a column fails when its load passes its capacity (design
load times safety_factor, scaled by its HP and fire weakening).

| Field | Meaning | Range |
|---|---|---|
| id | the file's name | |
| density | kg/m^3 of the solid material | 500 – 7850 |
| fill | share of a cell's volume that is solid | 0.02 – 0.3 |
| safety_factor | capacity over the intact design load | 1.2 – 2.5 |
| ductility | how far over capacity a column buckles instead of breaking (0 brittle) | 0 – 0.5 |
| crush | floors of its own kind that each falling floor breaks | 0.4 – 1.5 |
| racks | a low building of it shears over sideways as a frame; without it the wall that was hit topples outwards and stubs of the others stay | – |
| buckle_time | s a buckling column holds before it gives | 1 – 8 |
| energy_per_hp | J of debris impact per point of cell damage | 3000 – 20000 |
| fracture_energy | J/m^3 that breaks a debris piece of it | 2e4 – 6e5 |
| rebar | reinforced: broken chunks may hang from bars | |
| cascade | panels: one broken bursts its neighbours in turn | |
| break_effect | VfxManager effect where a cell breaks | |
| break_scale | its scale | 0.5 – 2 |
| dust_amount | rubble puff scale too (0 none) | 0 – 2 |
| dust_color | its dust | |
| break_sound | AudioManager event when columns fail | |
| fall_sound, land_sound | The same for a building of it coming down, and for each part of it that lands | |
| fire | NONE, BURNS, WEAKENS (heat takes strength), EXPLODES | |
| fire_weaken_rate | strength lost per second of fire under it | 0.001 – 0.02 |
| fire_loss_max | most strength fire takes | 0.3 – 0.8 |


## Hit proxy — `data/balance/hit_proxy.tres` (`HitProxyConfig`)

Spec v2.2 2.2 with v2.3 3.3's sizes. A player shot whose ray misses every
hitbox but passes through the target's proxy capsule (the bounds of its
hitboxes, along their longest side) hits the nearest live, non-weak part at
`proxy_damage_mult`. A hit on a broken part's hitbox does the same. Enemy
shots at the player are never inflated.

| Field | Meaning | Range |
|---|---|---|
| min_angular_deg_standard, min_angular_deg_large, min_angular_deg_mech | Smallest angular size of the proxy seen from the shooter (degrees): Standard 0.7, Large 0 (no inflation), enemy mechs 0.7 | 0 – 1.2 |
| fade_near, fade_far | No inflation under `fade_near` m, full from `fade_far` m (close combat stays precise) | 20 – 30, 40 – 80 |
| proxy_damage_mult | Damage of a proxy hit (precise hits and weak points deal full damage) | 0.6 – 0.85 |

## Aim assist — `data/balance/aim_assist.tres` (`AimAssistConfig`)

Spec v2.2 2.3 with v2.3 3.3's cones. Applied at fire time to the player's
arm weapons (never homing, never enemy shots). Levels Off / Low / Medium /
High are settings per device (`Settings.aim_assist_mouse` default Low,
`aim_assist_pad` default Medium).

| Field | Meaning | Range |
|---|---|---|
| cone_deg_standard, cone_deg_large, cone_deg_mech | Cone around the reticle a target's centre must be in (degrees) | 0.5 – 3 |
| max_deg | Largest bend toward the target's centre per level (degrees; Medium 1.5) | 0 – 2.5 |
| sticky | Share of aim input removed while the reticle is on a target, per level | 0 – 0.35 |

## Organic materials — `data/monster/organic/*.tres` (`OrganicMaterialDef`)

Spec v2.2 4.5. Every monster surface wears `shaders/master_organic.gdshader`
built from one of these (`hide_scaled`, `hide_rock`, `hide_volcanic`,
`hide_membrane`, `belly`, `bone`, `claw`, `plate`, `gum`, `wound`, `torn`,
`core`, `eye`). Texture sets are real CC0 maps in `assets/textures/materials/`
(`tools/fetch_organic.py`); `base_color` is the set's mean colour (the
shader divides the map by its 1x1 mip). The skin hue replaces `base_color` on the hide
and belly; the biome adds dirt and wetness, an elemental ability recolours
the wound veins. Tune them in `scenes/lookdev/monster_lookdev.tscn`.

| Field | Meaning | Range |
|---|---|---|
| texture_set | Map set slug (`croc_scales`, `rock_face_03`, `flesh_hide`...); "" = colour only | — |
| detail_set | Set whose normal is layered over at `detail_uv_scale` | — |
| base_color, tint_strength | Colour and how much it tints the albedo map | tint 0.4 – 0.9 |
| roughness, specular | Base roughness (the ORM map spreads it) and dry specular | 0.3 – 0.95, 0.4 – 0.6 |
| uv_scale, detail_uv_scale, detail_strength, normal_strength | Tiling per metre of the body's object space; detail normal weight | 0.05 – 0.4, 0.3 – 1.5, 0.2 – 0.6, 0.6 – 1.4 |
| parallax_depth | Parallax shift from the height map (UV units) | 0 – 0.05 |
| scar_amount, dirt_amount, dirt_color, mucus_amount, growth_amount, growth_color | Layer masks: pale scars, grime in cavities and low on the body, glossy mucus, lichen-like growths | 0 – 1 |
| wetness, cavity_wetness | Base wetness and extra wetness in folds (rain adds `weather_wetness` on top faces) | 0 – 1 |
| sss_strength, sss_color, sss_depth | Subsurface scattering, transmittance colour and the thickness (m) light still passes (membranes 2.5) | 0 – 0.9, —, 0.3 – 3 |
| rim, rim_tint | Rim light from each light (backlit sun, fires) | 0 – 0.4, 0 – 1 |
| emission_color, emission_energy | Glow (eyes 4.5, core 1.4) | 0 – 5 |
| wounds | Open wounds show the `flesh_hide` set | — |
| tumor_amount, tumor_scale | Body horror: lumps pushed out of the mesh in bind space (height in model units, lumps per unit), in clusters, throbbing with the beat | 0 – 3.5, 0.1 – 0.3 |
| pulse_rate, pulse_swell, pulse_glow | Heartbeats per second; whole-surface swell per beat (the core 0.5); how much glow follows the beat | 0.5 – 1.2, 0 – 0.6, 0 – 1 |
| fissure_amount, fissure_scale, fissure_glow | Hide torn along warped cell borders onto raw flesh; cracked plates per model unit; glow deep in the cracks in the vein colour (the element's) | 0 – 0.8, 0.2 – 0.5, 0 – 2.5 |
| flay_amount | Share of the hide peeled off in ragged patches of fibrous muscle | 0 – 0.5 |
| vessel_amount, vessel_color | Dark vessel network under the skin | 0 – 1 |
| bruise_amount, bruise_color | Bruised mottling | 0 – 0.6 |
| pustule_amount, pustule_color | Clusters of glossy pustules; a few are wet black eyes with a glowing pupil in this colour | 0 – 0.6 |


## Monster motion — `data/monster/motion/<plan>.tres` (`MotionProfile`)

Spec v2.2 4.6, one per body plan (biped, quadruped, serpentine, flyer).
Lengths are in the plan's leg lengths, so bigger monsters step farther at a
slower cadence; the gait cycle runs by distance walked, standing feet stay
where they landed (`MonsterBody.walk`, two-bone IK in `_reach`). Steps are
capped by what every leg can reach; a plan whose legs are sculpted straight
crouches a little (at most 15% of its hip height) to get the bend.
`test_monster_motion` checks no foot slides.

| Field | Meaning | Range |
|---|---|---|
| stride | One step's length in leg lengths (a cycle is two steps) | 0.4 – 0.65 |
| swing | Share of a cycle each foot is in the air | 0.3 – 0.45 |
| lift | Foot lift mid-swing, in leg lengths | 0 – 0.2 |
| bob, sway | Pelvis drop mid-step and sideways shift over the carrying foot, in leg lengths | 0 – 0.06 |
| accel_time, brake_time | Seconds from a stand to walk speed and back at body scale 1 (times sqrt(scale)) | 0.5 – 1.2 |
| breath_rate, breath_rate_hurt | Breaths per second unhurt and with half its parts' HP gone | 0.15 – 0.35, 0.5 – 0.8 |
| tail_lag, tail_hz | Tail swing behind a turn (rad per rad/s) and its spring frequency (Hz) | 0.3 – 0.7, 0.6 – 1.3 |
| tail_curl | How far each tail joint bends aside at rest (rad) | 0 – 0.25 |
| tail_lift | How far each tail joint lifts at rest (rad), for a sculpt whose tail hangs between its legs | 0 – 0.25 |
| idle_look | How far the head wanders while idle (rad) | 0.2 – 0.5 |
