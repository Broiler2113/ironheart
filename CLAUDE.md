# CLAUDE.md — IRONHEART

Godot 4.8, GDScript with static typing everywhere, Forward+, Jolt physics.
1 unit = 1 meter. Spec v1 (one arena, one mech, one monster, a 4-phase
fight) was built as M0-M12 and finished at commit ffe0582. The game now
follows spec v2, a roguelike run of missions that supersedes v1, built on
top of the v1 code one v2 milestone at a time (progress below);
`docs/DEVIATIONS.md` has a section per spec.

## Spec v2 progress

- M0 skeleton: done. Autoloads RunRng, RunState, MetaState, SaveManager,
  WeatherManager (stubs where their milestone is later); section 6 InputMap;
  no time scaling anywhere; rule tests.
- Carried forward: pad vent (hold Y) with the shoulder weapons in M2; pad
  repair and wipers through panel mode in M8.
- M1 fast mech: done. Cruise 28 / sprint 45 m/s, dash charges
  (`BoostSystem`), `JumpJets`, slide (drops the body, hitboxes and cockpit),
  air slam, horizontal FOV 100, HUD speed
  readout, wind loop, F4 teleport, frame-time split in the overlay; flat
  greybox arena (`Arena.build_city = false`) for `mech_movement`.
- M2 weapons: done. `ArmWeapon` (RefCounted: AUTO, BURST, SHOTGUN, CHARGE
  behaviours and the alt-fires) per arm from a `MechLoadout`; six starter
  weapons in `MechWeapons.ARM_WEAPONS` (F1/F2 cycle them); shoulder pods
  auto-lock; `StatResolver.resolve(base, loadout)` gives the effective
  `MechStats` (weight class, overweight strain, `power_supply`);
  `Overdrive` (V) then meltdown; `Mech.equip(side, stats)` swaps an arm.
- Performance pass after M2 (DEVIATIONS v2.16).
- M3 monster parts: done (v1's monster; plasma and fire damage types).
- M4 AI: done. `AttackValidator` (fairness rules from
  `data/monster/attack_rules.tres` and a bot dodge simulation; the generator
  must run it), `MonsterAdaptation` (per-category resistance, HUD meter),
  `MonsterStats.final_phase()` (two thresholds = the 3-phase template).
- M5 mech damage: done. `MechIntegrity.to_dict` / `load_dict`; a won
  mission stores it in `RunState.mech` (save version 2, `migrate()`).
- M6 city: done. `PlowRule` (mech plows through buildings by speed and
  weight), cell damage stages (`BuildingGrid.stage`), baked
  `FracturePatterns` (`tools/gen_fracture.gd`; a test checks the bake is
  current) for debris shapes.
- M7 world sims: done. `FireGrid` (fire spread CA: fuel, moisture, wind,
  embers), `SmokeGrid` (drifting smoke; `City.smoke_between` slows and
  blocks lock-on), `UtilityGraph` (power: blackouts darken the districts a
  cut substation fed; gas: blasts chain along the mains, `Prop.detonate`).
  `City` steps them every `fire_tick`; wind and moisture come from
  `WeatherManager`.
- M6 fixes: single-cell debris stays under the hurting size, debris
  damage is capped, knockback does not plow (DEVIATIONS v2.23).
- M8 cockpit panel: done. `PanelControl` buttons, guarded switches and a
  latching lever on the console, `Cockpit.update_panel` (hand cursor,
  `pick`, `click`), `MechInput.press(action)` (a control does what its
  hotkey does), "Hotkeys only" setting, controls break on cockpit hits.
- User changes after M8: A/D strafe and the legs follow the cockpit, the
  cockpit turns 360 degrees, packed city (about 65 buildings, blocks split
  in up to four lots) (DEVIATIONS v2.25).
- M9 damage marks: done. `DamageMarks` (dent, scorch, crack, chip, wound;
  32 per plate or joint) on the mech's armor plates (`MechBody.plates`,
  `armor_plate.gdshader`; saved in `MechIntegrity.to_dict`, repair takes
  them off in proportion, a lost plate flies off as debris) and the
  monster's skin (`MonsterBody.add_mark`, per-mesh skin materials).
- M10 audio: done (v1's M10 plus rain on the hull and thunder from
  `WeatherManager.rain` / `storm`, and cockpit damage opening the External
  low-pass).
- M11 vertical slice: done. Monster part HP at 0.91 of v1's (0.7 until
  Q1's hit proxies), so the bot wins in 5 to 8 minutes (`playthrough_win` checks 4:00 to 9:00);
  `playthrough_idle` loses; `soak` runs 15 minutes of fight.
- User fixes after M11: the monster handles a mech above `reach_height`
  (ranged only, or topples the building it stands on: `MonsterBrain.reaches`,
  `monster_perch`); a mech that is `Mech.disabled()` (overheated, signal
  lost, stunned, held) locks up whole, the pilot's head too;
  debris chunks and decals never disappear: settled chunks bake into
  `DebrisPool` MultiMesh blocks, decals leaving the pool into quads
  (`VfxManager._bake`) (DEVIATIONS v2.29 to v2.31).
- M12 streaming: done. `WorldGen` (RefCounted, thread safe: chunk data
  per block seed, mesh arrays), `ChunkStreamer` (rings NEAR / FAR / NONE,
  WorkerThreadPool generation and `Building.prepare`, main-thread steps
  within `commit_budget_ms`, damage records), `WorldOrigin` (origin shift,
  `Events.origin_shifted`), `StreamWorld` scene (Free roam), zones in
  `data/world/world_layout.tres`; `stream_traverse` crosses 5 km.
- M13 weather: done. `WeatherManager` rolls a plan per fight from the
  weather stream (season, time of day, weather, maybe a change warned over
  comms and blended in) from `data/weather/weather_table.tres`
  (`WeatherDef`, `SeasonDef`, `TimeOfDayDef`); modifiers: damage by type in
  `Combat`, lock range, heat dissipation, fire spread, snow on light
  mechs, storm wind on projectiles. `WeatherView` (arena and free roam)
  draws it: sky, sun, fog, particles, windshield water/frost/dust, window
  lights dying over the fight, lightning. Scenarios pin clear summer day;
  `weather_transition` checks a change.
- M14 modules: done. `ItemCatalog` (`data/items/item_catalog.tres`:
  `ModuleDef`, `AffixDef`, `SetDef`, `RelicDef`), `ModuleInstance` (def id,
  rarity, affixes, roll seed), `Loadout` (nine slots, ammo; two-handed in
  right_arm), `StatResolver.resolve(base, loadout, relics)` (adds then
  mults; `hp_<component>`), `StatResolver.weapon/arm/shoulders`; module
  effects in `MechStats` "Module effects" read by `Mech.damage_mult`,
  `module_effects`, `_update_modules`; `RunState.loadout`, `inventory`,
  `relics`, `install` (save version 3); `Hangar` screen from the main
  menu; `MechBody.show_modules`.
- M15 economy: done. `EconomyConfig` (`data/game/economy.tres`), `Shop`
  (RefCounted: stock from hash(run seed, index), lock, rerolls, rarity
  weights with luck and pity, variety rules, Black Market slot, cursed
  affixes), `RepairBay` (static, on `RunState.mech`), consumables in the
  catalog; `RunState` money, `missions`, `region()`, `effect()` (relics),
  `buy` / `sell` / `reroll` / `win_mission` / `end_run` (save version 4);
  hangar tabs Loadout / Shop / Repair Bay; main menu New run / Continue /
  Quick fight; `FightFlow.run` (payout or run over, no restart);
  `run_mission` scenario.
- M16 supports: done. `SupportDef` (12 in the catalog, `starter_deck`),
  `SupportDeck` (RefCounted: cooldowns, charges, cooldown cuts, once per
  run), `SupportManager` (the mech's child: deck from `RunState.supports`,
  targets, `call_in`), `SupportUnit` (aircraft / shell / drone, payload
  pulses, interception by `MonsterStats` "Interception"); hotkeys
  support_1-4 and SUP switches; the TACTICAL screen marks map points
  (`Cockpit.tactical_point`, `CockpitScreen.radar_world`); HUD deck row;
  `RunState.supports` / `used_once` (save version 5); hangar Supports
  tab; shop SUPPORT items; `support_calls` scenario.
- M17 procedural monsters: done. `MonsterGenerator.generate(seed, size,
  region)` (static: size class, `BodyPlan`, `PartVariant` per slot,
  `AbilityDef`s unlocking one per phase, `TraitDef`s, behaviour profile,
  then `AttackValidator` on each attack, slowing or dropping unfair ones)
  from `data/monster/monster_gen.tres` (`MonsterGenConfig`); a run's
  mission fields `for_mission()` (`Arena.monster_stats`, else KORVAN);
  `MonsterStats` plain vars (body_scale, body_radius, plan, names, intel)
  replace `MonsterAI.BODY_RADIUS`; `MonsterBody` lays out biped, quadruped
  and serpentine and scales;
  `MonsterGenerator.intel`, hangar Briefing tab, `RunState.scouted` (save
  version 6); `generated_*` scenarios; capture "monster:<seed>,size:<i>,still".
- M18 node map and missions: done. `RunMap` (RefCounted: regions of
  rows of nodes in lanes, links, node type, mission, bonus, size class,
  seed; rebuilt from hash(run seed, "map"), saves keep `RunState.path`),
  `RunMapConfig` (`data/run/run_map.tres`: shape, node weights, payouts,
  Elite/Apex, depot, `MissionDef` contracts, bonus objectives,
  `EventDef`/`EventChoice`), `RunState` `choices` / `choose` / `current`
  (the pending node) / `clear_node` / `use_depot` / `resolve_event` /
  `market` (save version 7), `MonsterGenerator.for_node`,
  `MissionObjective` (RefCounted: Defend, Evacuation, Intercept, Survive,
  bonus checks), `MissionTracker` (the arena's: beacon, `MonsterAI.goal`,
  win via `GameState.win()` or `fight_lost`), hangar Map tab (`MapView`),
  HUD objective line; `run_full` (the bot plays a short run to the apex),
  `mission_defend` scenarios.
- M19 biomes: done. `BiomeDef` (`data/world/biomes/<id>.tres`: run map
  regions and weight, `CityLayout` overrides, archetypes, colours, fog,
  season and weather weights, trait weights, then one group per mechanic),
  `RunMap.biome_for` (`MapNode.biome`), `BiomeGen` (static: `layout`,
  `plan` turns blocks into peaks, slabs, lakes, vents, mud, pipelines and
  the dam), `BiomeSim` (RefCounted: ice HP, slab triggers, eruption timers,
  lava, flood level, `move_mult`), `BiomeWorld` (the arena's node: builds
  the features, listens to blasts, footsteps and the dam's damage, runs
  eruptions and the flood; `GameState.biome`); the mech and monster AI
  read `move_mult`; `WeatherManager.roll(r, biome)`; `biome_mechanics`
  and `biome_perf` scenarios; capture "biome:<id>,aerial".
- M20 meta and apex: done. `MetaConfig` / `MetaUnlock` (`data/game/meta.tres`,
  `scripts/meta/`: chassis, perks, paints, module unlocks, Heat levels),
  `MetaState` (pilot XP, level, unlocks, `finish_run`; loaded by the main
  menu, never in an autoload), `RunState` chassis / perks / heat / paint,
  `extras()` and `heat_levels()` feeding `StatResolver.resolve(..., extras)`
  and `effect()`, `RunState.record()` on win, loss or Retire (save version
  8); `MetaMenu` (New Run setup, Pilot record); `MonsterGenerator.heat`;
  `ApexDef` (`data/monster/apex/`) through `MonsterGenerator.apex` on the
  Apex node, `ApexDirector` (the arena's: set pieces and comms per phase);
  FLYER (hover, `BodyPlan.fly_height`, `MonsterAI._fly`) and HIVE plans
  (HIVE removed in P2); content pass (variant
  weapons are `weapon_stats_<id>.tres` plus a `mount_weapon` pattern);
  biome comms; `apex_fight`, `generated_flyer` scenarios; captures "newrun", "pilot" (main menu) and "flying".
- M21 release: done. `tests/balance/balance_runs` (not in check.sh: the
  bot fights four Hunt monsters per region and reports clear time and
  survival, `docs/BALANCE.md`), `soak -- --soak=1800` (the 30-minute soak),
  `BotPilot` leads for the torso spring and punches / air-slams a monster
  under its guns, torso pitch down to -35 degrees, version 1.0.0.

## Specs v2.2-v2.4 (rework, 0.5.0+)

The other agent's v2.1 and asset-pass work is audited in
`docs/REWORK_AUDIT.md` and reworked in place. Phase order: P1 audits (v2.4
R0, v2.2 Q0, v2.3 S0), P2 S1 size classes, P3 S2 performance, P4 v2.1
rework, P5 Q1-Q4, P6 S3-S8, P7 real assets, P8 S9 / Q7 / R10.

- P1 audits: `tools/lint_procedural.py` (no-procedural-art lint;
  `tools/procedural_allowlist.txt` is empty and stays so, technical uses
  are named with their reason in `TECHNICAL`; `--report`, `--write`;
  run by `check_assets.sh`), `docs/PROCEDURAL_AUDIT.md`; `HitTelemetry`
  (debug builds: per-shot CSV rows in `ProjectileManager.telemetry`),
  `tests/balance/hit_baseline` (bot vs Small/Medium/Large, by hand),
  `tests/capture/quality_capture` (the Q0 capture set, real renderer) and
  `tools/contact_sheet.py`, `docs/QUALITY_AUDIT.md`; `PerfBudgets`
  (`data/perf/budgets.tres`), the nine `tests/perf/perf_*` scenarios
  (run by check.sh, CSVs in `user://perf/`), `docs/PERF_REPORT.md`;
  `PerfProbe` wraps every `_process`, `_physics_process` and `_draw` (a new
  one starts `var probe_t0: int = PerfProbe.start()`, calls `_probed_<name>`
  and ends `PerfProbe.stop(&"<file>.<name>", probe_t0)`; `test_rules`
  checks), so the perf scenes report cost per system. Fixes found on the
  way: the monster digs out a perched mech, the smoke step reads its
  source cells inline, effect light flashes are capped
  (`VfxManager.max_flashes`).
- P2 S1 size classes: `SizeClass` Standard (30-45 m) and Large (50-90 m) roll
  a standing height (`MonsterStats.height`); body scale is height over
  `BodyPlan.height` (measured per plan, `test_monster_generator` checks it
  against the built body); `MonsterGenerator.MIN_HEIGHT` 30 m (the mech).
  Small, the hive plan, its brood swarm and the small sidestep are gone
  (`test_rules` lints for them); no Colossal until its staged fight exists.
  `hit_rate` (scenario: `hit_baseline` short) holds the bot's hit-rate floor.
- P3 S2 performance: `Prop` is a `RefCounted` record in the city's
  `PropField` (MultiMesh tiles per kind, a `PhysicsServer3D` body per prop
  whose collider is the record, `in_ring` / `hazards` queries; only moving
  props step); `WorkScheduler` (static: `allow(queue)` before a job,
  `charge(queue, usec)` after; queues integrity, colliders, detach;
  `data/perf/work_scheduler.tres`); `PerfGovernor` (the arena's and the
  streamed world's: render scale, particles, effect LOD, shadows, mirror,
  ambient life, with hysteresis; `data/perf/governor.tres`;
  `Settings.governor` / `target_fps`; off headless; never the fog's grid: a
  new one shows the sky white for a frame);
  `QualityPreset.render_scale` (Medium 0.75 with FSR2); F3 shows measured
  vs `budgets.tres` and the governor. Cockpit screens refresh at 15 Hz and
  the tactical one draws cached `Building.outline()`s; fire and smoke step
  on different frames; window bursts use a cached wall list. Sky HDRIs:
  only `*_puresky` ones are used.
- P4 v2.1 rework (`docs/REWORK_AUDIT.md` "P4 results"): the HUD draws only
  textures through `HudDraw` (`assets/ui/hud/`, cut from Kenney packs by
  `tools/derive_hud_art.py`; `test_diegetic_hud` fails on vector draw
  calls) with labels through `tr()`; footfalls, the air slam and monster
  attacks go through `ImpactDirector.trigger` (never shake the camera or
  spawn their effects directly); aftershocks ride on
  `Events.shockwave_pulse`; a weapon's `physics_impulse` knocks back an
  enemy mech. `Arena.enemy_squad` replaces the monster with a lance;
  `tests/balance/mech_duels` (bot vs every tier and archetype) and the
  `mech_duel` scenario; `MechStats.armor_flat_cap`, `PilotProfile.fire_duty`.
- P5 Q1 hit-ability: `HitProxy` (`data/balance/hit_proxy.tres`): targets
  answer `proxy_capsule()` and `proxy_hitbox(at)` (Monster, Mech); a player
  shot that misses every hitbox but crosses a proxy before what its ray hit
  takes a sphere cast of `WeaponStats.projectile_radius`, else hits the
  nearest live part at `proxy_damage_mult` (`DamageInfo.proxy`, telemetry
  `proxy_share`); hits on broken parts redirect the same way; a missile
  still homing is never redirected. `AimAssist`
  (`data/balance/aim_assist.tres`; `Settings.aim_assist_mouse` / `_pad`,
  `using_pad`): fire-time bend and stickiness. `TorsoAim.damp` (critically
  damped, `MechStats.torso_response` <= 0.08 s). `MechWeapons.intercept`
  (HUD lead, bot aim). Burst bloom (`spread_growth_deg` per shot). F12 shows
  hitboxes and proxies; F3 shows hit rate and proxy share.
- P5 Q2 organic materials: every monster surface wears
  `shaders/master_organic.gdshader` from an `OrganicMaterialDef`
  (`data/monster/organic/*.tres`: hide per plan, belly or membrane, bone,
  claw, plate, gum, wound, core, eye) on real CC0 sets
  (`tools/fetch_organic.py`: triplanar with parallax, a detail normal,
  noise-masked scars, dirt, mucus, growths, wetness, SSS and transmittance,
  rim). Globals `weather_wetness` (WeatherView, rain) and
  `monster_under_glow` (MonsterBody, nearby fires) in `[shader_globals]`;
  `BiomeDef.organic_dirt` / `organic_wetness` and the first elemental
  ability's vein colour are the variants. Set `source_color` uniforms with
  `Color`, not `Vector3` (a duplicated material loses Vector3 ones).
  Look-dev: `scenes/lookdev/monster_lookdev.tscn` (presets day, dusk,
  night_fire, storm, overcast). Material textures import VRAM-compressed
  with mipmaps.
- P5c kaiju models (user art direction: tokusatsu body horror): a plan in
  `MonsterBody.MODELS` builds from a `KaijuModel` (`data/monster/models/`,
  written with its GLB by `tools/derive_kaiju.py` from a real sculpt and
  `tools/kaiju/<id>.json`; the biped is the Lizardman sculpt with Antlion
  Demon leg tips as back growths, the flyer the Spy Fly: abdomen as tail,
  proboscis as jaw, wings and middle legs as `rigid` raw pieces on the
  Wing0/Wing1 and Torso bones; the quadruped the upright Tortoise, bent onto
  all fours by the spec's `pose` (baked in as its rest), with Antlion `barbs`
  as tusks and horns (the biped's horns, claws and shoulder spines and the flyer's
  mandibles and fangs are `barbs` too; `gash` tears the hide round one; the flyer's
  `eyelets` are `tools/kaiju/eyelet.sculta`, its big eyes `facets` in MasterOrganic); the serpentine a naga: the Antlion's upper body on the
  Scorpion's abdomen and tail, laid along an S by the spec's `kit` / `bend`,
  its leg and tail bones a `chain` down that body, which MonsterBody keeps on
  the ground and waves as it moves (`_coiled`)). Every plan has one: the old
  primitive layout is gone. Pivots sit at the bones, `_sync_skeleton`
  poses the skeleton from them (plus crook and twitch); bind position, part
  and normal ride in UV, UV2 and CUSTOM0 for MasterOrganic (`skinned`,
  `part_damage`); marks are in bind space; detached pieces are skinned on
  the CPU (`_posed`). A top-attack missile passes the other plates' boxes.
  MasterOrganic's horror layers (tumours, pulse, fissures, flaying,
  vessels, bruises, pustules) are `OrganicMaterialDef` fields. `PostFx`
  has a pixel filter (`Settings.pixelate`, off by default). Look-dev tokens:
  `focus:head`, `hue:0.3`, `fly:1`. Every body's `maw` (a raw chest with ribs
  over a glowing heart; `RibL`/`RibR` are its hinges) and the biped's and
  quadruped's `mouth` (cut lips, fangs, tongue, spit) are parts modelled in
  Sculta. CUSTOM0.w is 0 where something is set into the skin: tumours do not
  push it off there. A piece wears the organic material its slot in
  `KaijuModel.materials` names.
- P5d Q3 gore v2: a `FluidProfile` (`data/vfx/blood_profile.tres`,
  `oil_profile.tres`: fresh, venous, dried colour and gloss by age) colours
  blood, oil and acid; the sprites of the last two and of water come from
  `tools/fetch_blood.py` (`assets/textures/blood/`). Organic effects are lit sprite layers (atlas
  frames or a flipbook; drops are velocity-stretched quads drawn by
  `particle_streak.gdshader`) whose `splash` layers burst on collision with a
  camera-following heightfield; oil and acid decals pick a splat or pool
  variant with its normal map and dry (`VfxManager._dry`); Reduced drops
  `EffectLibrary.GIBS` and halves particles; decal caps 80 / 200 / 400 /
  600. MasterOrganic layers wounds (fat,
  muscle, bone) and draws cross-sections on cut faces (`instance uniform
  cap`, set from `MonsterBody._cut_disc`; `Cap_*` go with the severed
  piece); `stump.glb` (`tools/kaiju/stump.sculta`) stands out of both
  (`_tear`). A layer with a `gib` is a mesh of torn pieces (`gibs.glb`); both
  come from `tools/derive_gibs.py`. `MonsterBody.life` puts a dead one's
  lights out. Big mech hits spray oil (`MechStats.oil_spray_damage`,
  `VfxManager.oil_splat`). `quality_capture -- --only=gore` captures the
  gore set alone.
- P5e Q4 monster animation: `MotionProfile` per plan
  (`data/monster/motion/<plan>.tres`). `MonsterBody.walk(delta, velocity)`
  runs the gait cycle by distance (a quadruped's forelegs a quarter cycle off
  its hind legs), plants standing feet on the ground or rubble, swings the
  others to their next spot, steps feet back under itself when it stops, and
  returns the leg that touched down (footfalls and their impact come from
  that); `_reach` is planar two-bone IK about each leg's X. `pose()` adds
  weight shift, breathing by hurt, tail lag and jaw springs, a knee buckle
  on leg hits, idle head wander (`idle`) and a rage stance (`rage`).
  `AttackMotion.weights` blends `MonsterAI._pose`'s rest and strike poses
  (anticipation, strike on the hit frame, follow-through, recovery);
  `test_monster_motion` checks foot slide and hit-frame timing.
- Mech redesign (user art direction: a sci-fi industrial mech): `MechBody`
  builds on `assets/models/mech/chassis.glb` (`tools/fetch_mech.py`, then
  `tools/derive_mech.py`: UNIT 666's hull, pelvis and legs with the Mech
  Character's forearms, punch rods and thigh struts and the fists of
  `tools/mech/fist.sculta`; one node per piece with its origin on its
  pivot). Pieces wear `armor_plate.gdshader` on
  their texture set (`assets/textures/mech/<set>_<map>.png`) tinted by the
  paint. `MechBody.plates` wear a component's marks, `MechBody.armor` flies
  off when its armor is gone, `hull_meshes` are on `Layers.RENDER_OWN_HULL`
  for the player (the pilot's camera leaves them out). The arms pitch at the
  shoulders; the hull only turns. Look-dev: `monster_lookdev` token
  `mech:1` (or `mech:<hex paint>`, with `punch`, `pitch`, `twist`).
- P6a S3 persistent world: `DebrisPool` (the live bodies; `spawn`, `wake`,
  `depth_at`, `stream_in` / `stream_out`) over `DebrisRegistry` (RefCounted:
  every settled piece a 64-byte record in 32 m cells, frozen big pieces with
  box colliders, baked small ones raising a per-cell heightfield; ZSTD
  packing per chunk), tuning in `data/city/rubble.tres` (`RubbleConfig`),
  `WorkScheduler` queue `rubble`. Nothing is ever deleted: created = active
  + frozen + baked. Ground stains: `StainLayer` (`VfxManager.stains`, one
  tile per 256 m chunk; `VfxManager.ground_stain`). `ChunkStreamer` packs
  both when a chunk leaves the near ring. `perf_persistent_rubble_1m` fills
  a million records; `stream_persistence` checks a 2 km round trip.
  Settled rubble colliders are on `Layers.RUBBLE` (the monster's body wades
  through, its feet plant on them).
- P6b S4 destruction sim: `MaterialDef` (`data/city/materials/`:
  density, fill, safety factor, ductility, fracture energy, rebar, glass
  cascade, fire weakening); `BuildingArchetype.structure` / `facade`.
  `StressGraph` (RefCounted, a building's `stress`): column capacities from
  the intact grid, `solve()` routes loads to the ground, `failures(dt, n)`
  breaks the worst (steel buckles first), `warm()` for fire,
  `topple()` for sections resting on one side. `Building.run_integrity`
  runs it every `stress_step_time` (progressive collapse), then the support
  pass; `Building.burn` (from `City._fire_step`). `DebrisPool.fracture`
  (L0 to L1 bodies, L1 to L2 records, `FracturePatterns.split` keeps
  volume), `hang` (rebar pins), building hits by energy; `structural_collapse`
  scenario, `test_destruction`. `WorkScheduler` runs a queue's next job in a
  frame only if one like its last still fits. Capture token "collapse".
- P6c S5 set pieces: `VoronoiShatter` (static: convex cells of a box from
  bisector planes, meshes, volumes) and `HeroShatter` (a node cutting a
  landed landmark section a few shards a frame, `WorkScheduler` "detach");
  `BuildingArchetype.hero_shards`; spans sag (`CityLayout.span_sag`,
  `Building.max_sag`) and hinge at the tear; `DebrisPool` craters
  (`RubbleConfig` "Craters"); `Prop.scorch` from `City._add_fire`;
  `set_pieces` scenario, `test_set_pieces`; capture token "shatter".
- P6d S6a mission maps: `RunMapConfig.map_half_for(node)` (Small, Medium,
  Large: 1.5, 2.5, 4 km half), `Arena.map_half` (capture token "map:<m>"),
  `GameState.map_half`; the arena's `streamer` (`Arena._build_streamer`)
  fills the whole map from the plan the fight core stands on;
  `ChunkStreamer.set_focus(..., extra)` keeps real buildings
  around the monster, `near_ready()` holds the loading screen, `load_now(s)`
  then spends up to `s` seconds behind it on the far rings;
  `MissionDef.start_distance` puts a Hunt's monster 1 to 3 km off
  (`Arena.monster_start`); `mission_map` scenario.
- P6d S6b dense dressing: `ScatterDef` kinds (`data/world/scatter/`; models
  from Poly Haven by `tools/fetch_scatter.py`, decimated by
  `tools/derive_scatter.py` into `assets/models/scatter/`) listed per
  `ZoneDef.scatter`, `CityLayout.scatter` and `BiomeDef.density`;
  `ScatterGen` (static, thread safe) places them per block by rule (kerbs,
  yards, parks, roofs: Poisson-disc thinned by a simplex density map);
  `ScatterField` (the city's `scatter`) draws a MultiMesh per kind and 256 m
  group, crushes T0 flat and tips T1 over (feet, blasts, landings, the mech's
  legs), drops roof pieces with their cells, never deletes. Chunk workers
  make a chunk's dressing; `ScatterField.request` loads the models on the
  loader's threads (a load from a pool worker leaks its token at exit).
  `test_scatter` counts the density targets.
- P6d S6c ambient life: `AmbientSim` (RefCounted, stepped on a worker: cars
  and people in straight legs from `t` at `since` along the `StreetPlan`'s
  streets; `row(i)` is what the GPU gets) and `AmbientLife` (the city's
  `ambient`: four MultiMeshes, near and far cars and people, whose shaders
  move each agent on the `ambient_now` global, `ambient_motion.gdshaderinc`;
  the crowd's poses baked from `civilian.glb`, `tools/derive_civilian.py`),
  tuned in `data/city/ambient.tres` (`AmbientConfig`), shown at
  `QualityPreset.ambient_life` times the governor's AMBIENT knob. See "the
  city and its streets" below. Capture tokens "street" (calm) and "panic".
  `perf_streaming_sprint` is the 100 m/s hitch test; `perf_dense_*` gate
  main-view draw calls and triangles only under a display (`xvfb-run godot
  --path . <scene>`). Captures turn the governor off (software rendering
  would degrade it all).
- P6e S7 effects core: `EffectBudget` (`VfxManager.budget`: live particles
  by category against per-category shares of the sustained and peak caps,
  priority (behind the camera is LOW, scale 2+ HIGH), distance LOD, a peak
  allowance of `peak_time`; `data/vfx/effect_budget.tres`) grants or thins
  every `spawn`; attached emitters are counted (by instance id) and thinned
  by distance every 0.1 s; `LightBudget` (`VfxManager.lights`) switches
  registered lights (fires, flares, the core) by priority over distance
  within the 24 + 2 budget, `VfxManager.hazes` the heat haze cards.
  Quality tiers' `particle_mult` 0.35 / 1 / 1.5 / 2.5. Effect layers take
  `streak` (glowing velocity-aligned quads, `particle_streak_glow`), `flat`
  (ground rings), `bounce`, `fb` (flipbook override), `puff` (filmed fire and
  smoke, see "the shooting" below). Explosions are fireball, smoke, streak
  sparks, bouncing debris, embers, a column and a dust skirt; a fire is core, tongues, embers, a smoke column (one per
  `smoke_merge` cluster), heat haze and a light, only smoke and light past
  `flames_far`; a collapse rolls a `dust_wave` and four `dust_surge`s down
  the streets. `EffectMetrics` estimates coverage and overdraw from the live
  emitters (headless too); each perf scene prints effect density against
  the S0 baseline and gates overdraw (6 layers). Capture token "effects"
  (fires, an explosion, sparks) and "after:<frames>" (when the staged setup
  runs); pass `--fixed-fps 60` to `capture.sh` for one-shot effects, or a
  slow software frame skips their whole life.
- v2.9 physical blood: wound -> parcels -> what they land on. `VfxManager.spray(id,
  pos, dir, scale, carry, shooter)` lets off a `BloodEmissionProfile`
  (`data/vfx/sprays/<id>.tres`), `squirt` one parcel. `BloodGouts`
  (`VfxManager.gouts`) flies parcels on the CPU (drag, wind, gravity; none is
  ever dropped, they wait, but `KEPT` places are a kaiju's own: a dying crowd took
  them all) and draws each as 48 drops (`blood_drops.gdshader`);
  `BloodFlow` (`.flow`) decides what a landing leaves, runs, drips and pools;
  `BloodField` (`.blood`) keeps every mark (only ever added to) and paints
  them on the GPU (`blood_field.glsl`) into 8 m tiles which one full-screen
  overlay lays over the world (`blood_overlay.gdshader`): no surface shader
  knows of blood. Both grow all fight long: whatever walks over all marks, tiles
  or pools must be cut up over frames (the soak's peaks went 5 -> 44 ms once). All shapes come from `blood_shapes.gdshaderinc` (the same
  numbers on CPU and GPU, `BloodGouts.pattern`): never a drawn splat sprite.
  Volumes are m3 and add up (`BloodLab.balance`, `test_blood`). `BloodModel`
  keeps a monster's wounds: `open` makes one that bleeds until it clots. A body
  never runs dry (the user's word against the spec). Kaiju and crowds bleed (the
  user's word against the spec), machines never. All blood is one dark colour
  (`blood_profile.tres`). Look at it in `scenes/dev/blood_lab.tscn`.
  On the mech: `Mech.splash_blood` (a BLOOD damage mark, drawn by
  `armor_plate` in the same shapes) and, where a parcel crosses a pane,
  `Cockpit.splash` -> `GlassFilm.land`; nothing else may put blood on the
  glass. `GlassFilm` (`GlassState.film`) keeps 5 cm cells and running beads per
  pane on the CPU (all that rules and tests read) and paints the picture on
  the GPU (`glass_film.glsl`): drops join, run with gravity and the airflow,
  dry; the wiper smears what is fresh, a second press during the sweep washes.
  It is heard as it lands (`Cockpit._hear_glass`): the film adds up how hard the
  drops hit (`struck`) and what runs off the edge (`dripped`), so nothing else
  plays `glass_splat`, `glass_patter`, `glass_grit` or `glass_drip`; blood on
  the hull is `hull_splat`. Torn flesh meets the mech too (`ShredFlight` asks
  `Mech.in_the_way`, then `slapped`): it slaps on, bleeds there and drops off,
  never into the cabin (scenario `cockpit_hud`).
  A change of `blood_shapes.gdshaderinc` does not reimport the two `.glsl`
  files that include it: delete their `.godot/imported/*.glsl-*` first.
  Rain thins and streaks blood outdoors as it is drawn, without changing a mark;
  what lies on the hull dries like the rest.
  `Monster.spray_scale()` (height / 40 m) sizes them; weak points spray
  exit wounds, heavy flesh hits fans, severings jets + curtain + chunks
  (Large: a storm too), deaths jets + curtain + mist (Large: a storm).
  Gore Off: none; Reduced: halved, no strands, curtains, storms or
  chunks. `test_blood`; `perf_blood_storm`, `perf_corpse_pool` and
  `perf_glass_blood` gate 15,000 / 60,000 drops in the air (`BloodGouts.MAX`), capture token "sprays".
- v2.9 blast chunking: explosions strip a kaiju's hide, then its flesh, cell by
  cell (about 5,000 cells of ~1 m2, two layers), never down to bone and never a
  limb. `tools/shell_cells.py` (Blender; run it again after every
  `derive_kaiju.py`) writes each vertex's cell and room into the GLB
  (`CUSTOM1`) and the cells into `data/monster/shells/<model>.tres`
  (`SurfaceShell`; `tools/validate_shell.py`). `MonsterBody.shell`
  (`ShellDamage`) keeps what is gone; `master_organic` sinks those cells, so
  one closed mesh shows hide, flesh and the pit's walls. `Monster.take_hit` first
  moves a hit from its hitbox onto the skin (`MonsterBody.skin_at`; a blast
  near by, `DamageInfo.splash`, stays where it is), `_strip` queues it, `_shed`
  works the queue off in `WorkScheduler`'s share &"shell", `_tear_off` opens the
  wounds and throws the shreds. By the user's word they are small and soaked in
  blood, not plates: `torn.glb` (`tools/derive_gibs.py`, from the shapes in
  `tools/kaiju/gibs.sculta`) with `torn_piece.gdshader`. `ShredFlight` flies them
  on the GPU without bodies (a ray every few frames), then they are records of
  `DebrisRegistry` like any rubble (`Look`, one `Lot` a look and cell) and stay.
  Tuning: `data/monster/blast_chunking.tres`. `test_blast_chunking`,
  `perf_blast_chunking`.
- P7a R1 asset policy: `tools/asset_policy.py` (small-gap caps and fields,
  forbidden categories; `--write` rebuilds `docs/ASSET_COMPROMISES.md` and
  `docs/GENERATED_ASSETS.md` from the manifest's `compromise` and generated
  entries, `--release` is the R10 gate); release builds never fall back to
  a placeholder (`ContentRegistry.strict`).
- P7b R3 VFX and textures: `tools/fetch_vfx.py` (sourced particle sprites,
  windshield maps, decals, detail normals; manifest `vfx_texture_set`);
  `EffectLibrary.FLIPBOOKS` (sparks, arcs, shards, chips: kind -> texture,
  grid, plays over life or one random frame per particle); the glass shader stamps `glass_cracks.png`;
  the windshield (v2.5): `GlassState` (coats at three places each: off, ahead of, behind the blades), `data/mech/glass/*.tres`,
  maps by `tools/derive_glass.py`, arms `shaders/wiper.gdshaderinc` = `GlassFilm.Pane.round_at`, controls `Cockpit.mind_glass`;
  an effect that goes off dozens of times in a step is one emitter (a spec's `shared`: window glass);
  capture token "cracks" (arena).
- P7c R7 city kit: `tools/fetch_city.py` then `tools/derive_city_kit.py`
  (Blender) make `assets/models/city/`: `kit_<kit>.glb` (Building parts cut
  from Poly Haven's modular facades for a 5 x 3 m cell, scaled to the grid
  by `Building._mesh`; `BuildingArchetype.kit`; a kit's opaque texture sets
  are slices of `kit_<kit>_albedo/_normal/_orm.jpg` texture arrays, UV2.x
  the slice, `kit_facade.gdshader`), roof dressing, `prop_*.glb`
  (street props at their PropStats size; `prop_car.glb` holds
  `Prop.CAR_VARIANTS` cars, picked by seed), `rubble.glb` (DebrisPool's
  chunk and rebar, unit cube) and `hlod_facades.png` (far buildings);
  `fetch_city.py --derived` writes the `city_kit` entry and binds the slots.
  `MeshUtil.from_scene(path, node, xform)` merges a GLB a surface per
  material and generates its LODs. A rerun of the derive that leaves a GLB's
  bytes the same does not reimport it: delete its `.import` to re-extract
  its textures.
- P7d R5/R6 mech kit and supports: `tools/fetch_mech_kit.py` then
  `tools/derive_mech_kit.py` (Blender) make `assets/models/mech/mech_kit.glb`,
  one root per weapon (`weapon_<model>`) and module (`mod_<model>`) kitbashed
  from UNIT 666's guns and Poly Haven machinery, children `<root>__Visual`,
  `__Barrels`, `__Spike`, `__HeatGlow`, `__MuzzlePoint`, `__Socket_Mount`,
  `__EffectPoints`. A slot's `"node"` (`ContentRegistry.slot_node`) names its
  piece; `ContentRegistry.instantiate_piece(slot)` gives it with the prefixes
  dropped. Surfaces are dressed by material name (`MechBody._dress`: the
  texture sets, `hull` / `dark` / `accent` paints, bare `pipe` steel). A
  corner's second UV says how hot it gets, the `heat` instance uniform how
  hot the gun is now (below 0 a plasma coil's blue). Enemy mechs are
  the real chassis; a destroyed mech burns out (`MechBody.burn_out`) and
  slumps (`Mech._pose`). Supports fly `assets/models/support/support_kit.glb`
  (`tools/fetch_support.py`, `tools/derive_support.py`: `aircraft`, `drone`,
  `shell`, spinning `Rotor` / `TailRotor`); a downed one falls as its charred
  model. Look-dev tokens `arms:gauss+plasma`, `mods:<id>+<id>`, `wreck:1`.
- P7d R5 cockpits: `tools/fetch_cockpit.py` then `tools/derive_cockpit_kit.py`
  (Blender) make `assets/models/cockpit/cockpit_kit.glb` from the CC0
  megakit and Poly Haven props: `cockpit_<id>` (its `__Shell` cut open
  along each pane's view, `__Dressing`, the required empties), the shared
  `cockpit_dressing` and the runtime parts (`cockpit.part.*` slots: bezel,
  lamp, hangers, control base, button, switch, guard, lever).
  `Cockpit.build` mounts them as `CockpitKitMesh`; `PanelControl` builds
  from the parts; `MeshUtil.retint` lights a kit material. Capture token
  `cockpit:<id>`.
- User request: the console screens draw the old flat look through
  `HudDraw.flat` / `poly` / `dot` / `arc` (the solid line piece), render
  at 2x (`Cockpit.SCREEN_SUPERSAMPLE`) and are kept out of the pixel filter
  (`PostFx._send_screens`). They show pictures, not text rows: `ScreenArt`
  (`data/art/screen_art.tres` and its atlas, traced from the game's models by
  `tools/render_screen_art.tscn` + `tools/derive_screen_art.py`; rerun both
  after a mech, weapon or kaiju model changes) and `HudDraw.icon` (icons
  named by content id, `tools/fetch_icons.py`; new content needs one,
  `test_assets` checks). `tests/capture/cockpit_capture.tscn` shoots the
  cockpits and all seven screens (`-- --state=battle,stunned --cockpits=<id>
  --capture-out=<dir>`, ~75 s).
- User requests on the glass HUD (whole in split windows, nothing on metal,
  Evangelion's screen grammar without its names or marks, one amber hue,
  triangles, English only, set in B612): `HudCanvas` is
  one canvas over the whole window (`CockpitDef.hud_rect`), laid over the
  finished picture by `PostFx` through `Cockpit.hud_projection`; each fixed
  widget draws inside a zone on one pane (`HudCanvas.lay_out`: `nav`,
  `alerts`, `foot`, `side`, and `stun`, the stunned mech's triangle, which the
  others keep off), warnings through `_alert_slot`. What is not
  wholly on one intact pane is not drawn (`_put`, `_shown`; the shader masks
  lines on the world with `panes`); where a pillar hides the reticle, wedges
  beside it point at the aim. A new widget goes in a zone, never at a fixed
  spot, and draws through `_slab`, `_titled`, `_block`, `_tag`. A pane's
  `opening` (and `more_glass`) in the bank is what the eye sees of it:
  `test_cockpit_variants` checks it against the built cockpit. Danger is
  told by solid, blinking and striped blocks, never by a second colour. A
  kaiju or enemy mech wears one plate with its name over its head
  (`_draw_body`, `plate_at` keeps it off everything else), never on the body.
- User request: the cockpits are dark and grimy inside. The kit's textures
  are repainted by `tools/derive_cockpit_kit.py` (`PAINT`, `PROP_PAINT`:
  how bright each paint's middle tone may be). The cabin is on
  `Layers.RENDER_CABIN`, which the sun leaves out, and takes no ambient
  light; `Cockpit._update_light` lights it: a dim lamp in the alert's
  colour, the screens' glow, and daylight through the window that follows
  the sky (`daylight` also dims what sticks to the glass).
- User requests, the city and its streets (DEVIATIONS has the why):
  `StreetPlan` (RefCounted, thread safe: `streets`, `blocks`, `within(area)`)
  cuts the land into uneven blocks at odd angles; `WorldGen` (one for the
  core and the chunks: `generate(c)`, `within`, `lamps`, `scatter`) fills
  them with lots turned to their street, `CityGenerator.plan` adds the
  core's landmark, highway and hazards. Nothing may assume a grid or an
  upright box: use `Building.outline()` and a street's `point(t, across)`,
  nor a fixed plan: each fight builds its own (`Arena.city_seed`, from the
  run's node); only scenarios and captures keep `CityLayout.layout_seed`
  (another: `-- --city=<seed>`, a capture's `city:<seed>`).
  Towers are archetypes `tower_glass / _stone / _fins` and `landmark` in
  `WorldLayout.centre`, on kits made by `fetch_city.py` and
  `derive_city_kit.py`. Street life: traffic keeps lanes, lights and
  headways until a danger alarms it (`AmbientSim._alarmed`), then drivers
  race and crash (`_race`, `_crash`, `_bail`) and people run, hide or
  freeze. No car goes through another: `_leg` looks out along the whole leg
  (`_look_out`, `_meets`) and ends it where they touch (`Then.CRASH`), a hard
  hit wrecks and dents both (`State.WRECKED`, `dent`); the sim runs
  `AmbientLife.AHEAD` before the picture so that nobody is seen past the
  impact. `StreetRemains` keeps every wreck, body and blood mark for good (only
  added to: never pool or remove them). `StreetLamps` (the city's `lamps`):
  a real shadowless light per lamp post near the player, by
  `TimeOfDayDef.street_light` and `QualityPreset.lamp_reach`, dark once its
  post falls or its district loses power; cars get lights at night
  (`AmbientLife._with_lights`). What the lit streets throw up at whatever
  stands in them, and into the haze, is the global `street_up` (`WeatherView`;
  `street_glow` in `rim_light.gdshaderinc`): strong in cities, little in the wild.
- User request, nothing comes through the glass: the cabin is drawn in front
  of the world (`Cockpit.IN_FRONT`, set on every cabin material in
  `Cockpit.build`; a shader of its own needs `Z_CLIP_SCALE`), kaiju skin
  flattens on the outside of the window (`pressed` in `master_organic`,
  globals `pilot_at`, `pilot_ahead`), and the player's mech has a second
  collision ball round its cabin. Inside, what dangles hangs on a cord from
  metal and swings back off the pane (`Cockpit.HANGERS`).
- User request, nothing walks through anything: `Contact` (`scripts/impact/`,
  one per mech and kaiju, `touch` once a tick after the pose) turns hitboxes,
  arms, guns and the mech's own capsule into rows of balls and breaks at once
  what they reach by the next tick: cells, stumps and falling sections
  (`Building.touch`), props, scatter, traffic. It asks each building once whether it
  is in reach (`reaches`), then only those ball by ball. The wreckage flies ahead of who
  pushes. Whatever moves a limb must do so before `touch`; whatever stands in the
  world must break in it. `walk_through` (scenario) looks after every frame.
  See it: `destruction_lab -- kaiju=13 film=...` or `mech=1`.
- Nothing of a ruin hangs in the air: `fracture_bake.py` writes per fragment what
  it touches (`near`) and which cell sides it reaches (`sides`); `Wreckage.strip`
  leaves a living cell enough to join its neighbours, `loosen` drops the rest.
  A tower that lost more than 1 - `Building.FLOOR_HOLDS` of a floor goes whole,
  over the side that was hit (`_with_it`). Rubble that lands beside the footprint
  heaps up along the street (`_lane`, in the record). Dust rolls out per landing.
- User requests, buildings fall on each other and to scale: a `FallingPart`
  that meets another building spends its energy in it (`Building.rammed`), so
  weight and speed decide, never a flat number; a tall one goes over the side
  its foot was cut on (`_cut_side`). Broken pieces must differ in size: `BIG` in
  `tools/fracture_bake.py` (checked by `validate_fracture.py`), and stretches of
  up to 2 x 2 rooms that fly as one (`Wreckage.burst`, `off`). See it:
  `destruction_lab -- kind=residential floors=16 cells=5:5
  next=residential:-34:0:9:5:5 do=0.3:base:0.6 film=...`.
- Modelled kits (`tools/city/kits.sculta`: highway, shed, stack, tank): a storage
  tank is 2 x 2 cells, each a quarter of its round shell; what an archetype has
  as `contents` goes off once its shell is breached (`Building._burst`), and
  `City.blow_up` is every hazard's blast, a prop's too.
- Rooms (spec v2.8 6): a cell's room and who is in it are `Building.room_of(i)`,
  from its archetype's `rooms`. Closed windows show it as a picture with depth
  (`room.gdshaderinc`, the code in `INSTANCE_CUSTOM.a`), a breach stands the same
  room there for real (`_lay_open`, `_furnish`; slot `i + 2 * grid.size()` of the
  building's `Wreckage`, kit "rooms"). Lit or dark is `Building._lamp(i)`, in the
  shader `lamp_of(seed)`: change both (`Building._own` lights offices storey by storey). Furniture: `tools/city/furniture.sculta`,
  table and pictures `tools/furnish.py` (a new or changed room needs `rooms`,
  `pictures` and `sheet`, or the window shows another room than the breach).
- User request, people in buildings: `Occupants` (one per City) moves whoever has
  left the picture: `Building.alarm()` tells it, `despair(b)` is how many jump (none
  out of a whole building; all have left after `Building.EMPTY`), `_climb_out` opens the sash or
  breaks the pane, `harm(height)` decides how a fall ends, survivors join the crowd
  (`AmbientLife.newcomers`), the dead stay (`StreetRemains.lay`). Whoever is gone is
  in `Building._left`, saved with the map. Nobody counts them.
- User request, limbs: `StreetRemains.torn(hard)` picks what a blast tears off (a bit for
  each part of the body, `PARTS` in `tools/derive_civilian.py`), `tear` flings it. A crowd row's
  shape is its cycle + 16 x that mask; cycle 9 is a limb by itself (`crowd.gdshader`).
  See it: `destruction_lab -- kind=residential floors=9 cells=5:4
  do=0.3:hit:400:11:0:0.9 film=...`.
- Low buildings go as one (`Building._gives_way`): frames shear over
  (`MaterialDef.racks`: timber `house`, `shed`, `warehouse`), masonry
  (`cottage`) drops the hit wall outwards and leaves `stubs`. A new kind of
  building needs its way to fall in `test_low_buildings_each_fall_in_their_own_way`.
- P7f R8 nature and biome kits: `Ground` (what maps stand on: slices of the
  `ground_*` texture arrays), `HorizonWorld` (real mountain rings, on volcanic maps turned so that a burning
  `crater` with its plume stands ahead,
  `tools/derive_terrain.py`), `TreeKit` (`tools/derive_nature.py`; whole
  near, cards far), photo skies (`sky_panorama.gdshader`, picked by
  `WeatherView`), the rock kit `terrain_kit.glb` with `crag`, `ice_lake`,
  `lava_pool`, `bog` and `river_water` shaders. Village houses and the dam
  are Building kits ("house": `BuildingArchetype.Roof.PITCHED`, wall and
  roof picked per house by `Building.look`; "dam"). A kit's UV2.y says how
  `kit_facade` paints a face (0 painted, 1 its own colour, 2 a house's wall,
  3 its roof, 4 cast concrete; glTF turns it over, hence `1.0 - UV2.y`).
  `BiomeWorld` keeps the dam's reservoir (`BiomeGen.RESERVOIR`, `RIM`;
  `BiomeSim.reservoir_level`). Globals `snow_cover`, `tree_detail`.
- User request, the graphics update (DEVIATIONS has the why): all of it on
  Medium. `MirrorView` (built by `EnvironmentBuilder.build`) draws the world
  upside down for the nearest water or ice, or wet streets
  (`in_mirror` / `ground_mirror` in `mirror.gdshaderinc`); what should be
  mirrored wears `Layers.RENDER_MIRROR`. `noise`, `caustics` and `rim_light`
  `.gdshaderinc` hold the wear, the ponds' caustics, the rim light and the
  street lamps' light on what is far too big for them (`street_glow`).
  `WeatherView` sets air, rim, grading and bloom from `TimeOfDayDef` and
  `GradingPreset`; `QualityPreset.fineness` / `mirror` are the tiers' knobs.
- User request, ripples: `BiomeWorld.splash(p, size)` is what falls into the
  water (1: a mech's foot), `Ripples.stir` what moves through it; the waves
  run on the graphics card (`shaders/ripples.glsl`) and every water shader
  reads them with `ripple()` (`ripples.gdshaderinc`).
  `BiomeWorld.surface(p)` is the water's height, `BiomeSim.bed(p)` how far a
  pond's bed lies below the land; `Ground.solid` and `DebrisRegistry.land`
  follow it. An effect that raises dust needs its splash in
  `EffectLibrary.WET`.
- User requests, the shooting: judge it from the cockpit. A layer with `puff`
  wears filmed footage (`EffectLibrary.PUFFS`, `fx_*.png` by
  `tools/fetch_vfx.py`: red smoke's light and dark, green heat, alpha cover;
  `fx_puff.gdshader`); `heat` makes it burn in the colours of its gas
  (`GASES`: white-hot heart, coloured ends), `cool` when that fire goes out.
  Shots in flight are `SHOTS` with trails (`ProjectileManager.TRAILS`).
  Whatever burns carries a light (`EffectLibrary.lamp`: a spec's `light`, a
  jet's `light` with `at`, `ProjectileManager.LIT`), never on the cabin,
  which has `Cockpit.fire_outside`. The bloom is
  `EnvironmentBuilder.set_glow`: what is brighter than
  `TimeOfDayDef.glow_from`. Whatever leaves a moving thing starts with its
  speed: pass `spawn` its `carry` (`MechWeapons._speed_at`); attached puffs
  take it from the body they are on (a spec's `carry`, 1 by default); a moving
  body gets a `VfxManager.wake` that parts smoke and fire. A running ring
  (stomp, roar, shock aura) is `shock_ring`: dust, not a mesh. No effect bends
  the picture in a sphere. A layer's `drip` (a second) leaves `drips` behind
  each of its particles: at most one per drawn frame. A gun recoils straight
  back along its barrel (`MechBody.kick_arm_recoil`), never up.
- User request, the film look: `MotionBlur` (a `CompositorEffect` on the pilot's
  camera only, `motion_blur.glsl`; the cabin is masked by its depth) and the
  muted grade: `GradingPreset.saturation` goes to the global `film_colour`,
  which `post_fx.gdshader` (`film`) applies to all but blood, fire, what glows
  and the console screens. Never use `Environment.adjustment_saturation`.
  A MultiMesh whose rows are added while it is drawn goes through `MotionBlur.fill`
  (rows that lie still or move by the clock; `stir` its node while they move) or `lay`
  (rows changed one by one later): with a plain `buffer =` a new row counts as having
  come from the node's origin and is smeared over the picture for two frames.
- `DebrisPool.crater(at, r, burnt)` digs a hole that stays (`CraterField`: only the
  picture is deep, never the ground's collision). A gun or a window frame gets its
  small parts from `tools/greebles.py` when its kit is derived. The cabin's sun
  (`Cockpit.sun_beam`) follows the light in group `sun`.
- Broken pieces are dirty from the moment they fly: `wreck_soil` and `soil`
  (`dirt.gdshaderinc`). A material falls with its own `break_sound`,
  `fall_sound` and `land_sound` (`MaterialDef`).
- P7e R2 audio: every sound is a recording. `tools/fetch_audio.py` lists the
  sources (Freesound CC0 / CC-BY, Kevin MacLeod's music; `assets/_source/`),
  `tools/derive_audio.py` holds a recipe per sound (cuts, speeds, layers),
  writes `assets/audio/` and the manifest entries (`derive_audio.py <name>`
  redoes one; then `--import`). A new sound is a recipe, a `SoundEvent` and
  a slot. The synth is gone. `min_interval` runs on game time, so a film rendered
  frame by frame sounds like the game. What lands or goes off is listed in `HITS` (it
  starts at its hardest moment); glass, rubble and rumble are `filler` events,
  cut off first when the voices run out. Every arm weapon needs its
  `weapon_<id>` event or a loop (`test_audio`).

## Run / test

```bash
tools/check.sh          # import + lint + headless load + unit tests + scenarios
tools/check.sh --fast   # same without the scenario scenes
godot --headless --path . -s addons/gut/gut_cmdln.gd -gconfig=res://.gutconfig.json   # unit tests only
godot --headless --path . --fixed-fps 60 res://tests/scenarios/<name>.tscn             # one scenario
godot --headless --path . --fixed-fps 60 res://tests/balance/balance_runs.tscn        # balance report (~25 min)
godot --headless --path . --fixed-fps 60 res://tests/balance/mech_duels.tscn          # bot vs enemy mech tiers (user://mech_duels.md)
godot --headless --path . --script res://tools/gen_input_map.gd                       # regenerate [input] in project.godot
xvfb-run -a godot --path . --resolution 1280x720 res://tests/capture/quality_capture.tscn -- --capture-out=user://audit/after   # v2.2 capture set
python3 tools/lint_procedural.py --report                                              # procedural art/audio inventory
tools/capture.sh res://scenes/arena/arena.tscn res://tests/screens/x.png 120 [setup]   # real-renderer screenshot (Xvfb + lavapipe, ~1 min; setup "weather:fog,time:night,season:winter" pins the weather)
godot --headless --path . --export-release "Linux" build/linux/ironheart.x86_64        # also "Windows Desktop" (.exe), "macOS" (.zip)
```

Game arguments go after `--`: `--start` skips the main menu (release builds
refuse a scene path), `--quality=low|medium|high|ultra` sets the tier for one
run. `QUALITY=high tools/capture.sh ...` passes it to a capture, which also
prints the frame's draw calls (main view and shadows). Export templates live
in `~/.local/share/godot/export_templates/4.8.stable/`, outside the repo.
Never pipe Godot's output into `head`: SIGPIPE kills it (an export then
leaves an `.tmp` file and fails).

`check.sh` fails on any non-zero exit or any `ERROR`/`WARNING`/`SCRIPT ERROR`
line in Godot's output. GDScript warnings never print in headless runs, so
`project.godot` raises every warning to an error; `tools/lint.gd` loads every
script, scene and resource so they all get parsed.

## Conventions

- The player only ever sees the game from the cockpit (user request): spend no work
  on parts of the own mech that cannot be seen from there (no thruster flames, no
  back or leg detail); judge every look from the pilot's seat.
- Modelling (user request): a new model is made in Sculta, the tool once called
  Forma: a `.sculta` file kept with the script that uses it
  (`tools/kaiju/*.sculta`), `npx -y sculta-3d@0.5.1 eval --scene --no-strict
  --out x.glb --render x.png --view quad <file>` (`spec` prints the language).
  It is dressed in sourced materials; skinning and cutting stay in Blender
  (`tools/sculta.py` loads the parts there). A model of its own is "modelled"
  in the manifest, its `generator` the `.sculta` file.
- After a derived model is imported run `python3 tools/compress_textures.py`
  and import again: Godot unpacks a model's textures uncompressed
  (`check_assets.sh` fails on one).
- `snake_case` files/functions/variables, `PascalCase` classes and nodes,
  `class_name` for reusable classes. Static types everywhere (enforced).
- All gameplay numbers live in `.tres` resources under `data/`; resource class
  defaults are neutral (0) on purpose. Every exported field of a tuning
  resource is named in `docs/TUNING.md` (`test_tuning_doc` checks).
- Cross-system communication goes through the `Events` autoload (signals only).
- Time always runs at normal speed: `time_scale` must not appear anywhere
  under `scripts/` or `autoload/` (`test_rules`). Impact feedback is camera
  kick and trauma, sound, particles and screen effects.
- Randomness: gameplay draws from `RunRng.stream(&"<name>")` (map, monster,
  shop, loot, weather, fx, combat) or seeds a generator it keeps with
  `RunRng.derive(&"<name>")`; never the global random functions
  (`test_rules`). Every scenario starts its run from seed 1.
- Saves: `SaveManager` writes `RunState` and `MetaState` as versioned JSON
  (`migrate()` upgrades old versions); stream states go in as strings
  because JSON numbers round 64-bit ints.
- All input through InputMap actions. Defaults are defined in
  `tools/gen_input_map.gd`; regenerate rather than hand-edit `[input]`.
- Scenes are tiny `.tscn` roots with a script; content is built in code.
  Never hand-write `uid://` references.
- In a `.tres`, fields go after its `script = ` line: Godot drops the ones
  above it without a warning.
- Pure logic (damage, heat, power, integrity, AI selection...) lives in
  `RefCounted` classes so it can be unit tested without a scene.
- Damage goes through colliders: a hitbox carries meta `damage_target` (the
  node with `take_hit(info: DamageInfo, collider) -> DamageInfo.Hit`) and
  `part_id` / `component`. Use `Combat.hit` / `Combat.explode`.
- Projectiles are data in `ProjectileManager` (`GameState.projectiles`), swept
  with rays each physics frame. Collision layers live in `Layers`.
- Monster AI: `MonsterBrain` (RefCounted: states, attack choice, phases)
  decides, `MonsterAI` (node) acts it out. Attacks are `AttackStats` `.tres`
  in `data/monster/attacks/`, listed in `MonsterStats.attacks`.
- Mech damage: `MechIntegrity` (RefCounted: component HP/armor, structure,
  effects, lose triggers, repair menu) decides; `Mech` feeds it hits and
  reads effects through its hooks (`arm_usable`, `mobility_mult`,
  `lock_enabled`...). Component tuning is in `mech_stats.tres`.
- City: `BuildingGrid` (RefCounted: cells, HP, support pass, merged boxes)
  decides; `Building` draws it with MultiMeshes, rebuilds collision, and
  breaks unsupported cells off in falling sections. `City` builds the
  `CityGenerator` plan, owns the `DebrisPool` and time-slices integrity
  passes. Keep per-cell lists in plain Arrays: appending to a
  `PackedInt32Array` read out of a Dictionary or Array changes a copy.
  Props (`Prop` records + `PropStats` `.tres` in `data/city/props/`, drawn
  and given bodies by `City.prop_field`; add one with `prop_field.add` then
  `build()`) are breakables on the PROPS layer; hazard blasts go through
  `Combat.explode`, which is what chains them. Fires are `Fire` nodes placed by `City.start_fire`
  and where `FireGrid` spreads.
- Cockpit panel: a new panel control is a `Cockpit.PANEL` row whose action
  `MechInput.press` handles; `test_cockpit_panel` checks it matches the
  hotkey.
- Cockpit: `Cockpit` builds the interior, the console screens
  (`CockpitScreen` in SubViewports; each gathers `data` from the live game
  and draws only that, so tests read what is on screen) and the windshield
  (`GlassState` holds cracks, films and the wiper, its `film` what sticks to
  the glass; the `cockpit_glass` shader draws both). Lighting follows `MechIntegrity.alert()`. 
- Radio (spec v2.6): `Comms.say(&"event", facts)` (autoload, called like
  `AudioManager.play`) picks a line from `data/comms/banks/*.tres` and decides
  who may speak; it also watches the fight itself (`_watch`). `Voice` (autoload)
  speaks it with `SamSynth` on a worker, or plays the take that
  `tools/sam_render.gd` wrote; `Events.comms` carries the subtitle. A new or
  changed line: `docs/COMMS_STYLE.md`, then the tool, `--import`,
  `tools/asset_policy.py --write`. `test_comms` fails on an event nobody says.
- Adaptive glass HUD (v2.6 U2): `HudCanvas.attention` (`AttentionManager`,
  tuned in `data/ui/attention.tres`) turns the fight's load into a density;
  draw a widget through `HudCanvas._layer(id)` so it fades with its layer, and
  mark it `critical` in `HudWidgetRegistry` if it must always show. Peek (J),
  `Settings.hud_pins` and the fixed densities override it.
- Performance: a model's pieces are merged by `MeshUtil.from_scene`.
  Everything a fight can put into the world for the first time (effects, broken
  pieces, wrecks, stains) is shown once behind the `LoadingScreen`
  (`VfxManager.prewarm`, `City.warm`), so no shader compiles mid-fight: add new
  materials there. Nothing is read back from the graphics card in a fight (a
  ground stain's brush is made by `prewarm`: `VfxManager.GROUND_STAINS`). Medium is
  the default tier.
- VFX: spawn named effects through `VfxManager` (`spawn`, `attach`,
  `decal`, `spray`, `oil_splat`); never instance
  particles directly.
  Particle materials keep their particles' scale (`billboard_keep_scale`;
  without it every billboard draws at 1 m).
  Organic effects are listed in `EffectLibrary.ORGANIC`; anything else that
  shows gore (glass blood, the wound shader, stumps) scales by
  `VfxManager.gore_scale()`. The monster's skin meshes wear
  `master_organic.gdshader` (each its own material copy);
  `MonsterBody.set_wound(part, amount)` opens them by HP, damage marks
  open them where hits land. Mech hits mark `MechBody.plates` through
  `Mech._mark_plate`.
- Audio: play named events through `AudioManager` (`play`, `play_3d`,
  `loop` for sounds held at a level each frame); every event is a
  `SoundEvent` in `data/audio/sound_bank.tres` with a recorded `stream` or
  `variants`. An unknown name prints a warning (which fails
  check.sh). Buses are in `default_bus_layout.tres`; mech sounds are driven
  by `MechAudio`, most others by `Events` hookups in `AudioManager`.
- Fight flow: `Arena` builds `FightFlow` last (intro, pause, end screens via
  `FightMenu`, which embeds `SettingsMenu`; the main menu uses it too).
  `GameState.flow` is MENU, INTRO, FIGHT, FINISHER, WON, LOST; `fight_time`
  only runs in FIGHT. Intro timing and comms cues are in
  `data/game/flow_stats.tres`. `Bindings` turns InputMap events into key
  names for prompts and the settings menu.
- Grapple and finisher: `MechGrapple` (RefCounted) runs the struggle and the
  finisher stages; `Mech._update_grapple` offers the prompt (`mech.prompt`,
  drawn by the HUD), holds the monster down and applies the result
  (`Monster.kill_part`, `Monster.finish`).
- Mech weapons (spec v2 7.7): `Mech.stats` is the resolved copy of
  `base_stats` (never edit `mech_stats.tres` values through it).
  `Mech.loadout` is the run's (`RunState.loadout` when a run is active),
  else the starter (`data/mech/loadout_default.tres`). A new module is a
  catalog entry (an arm weapon module also a `WeaponStats` `.tres` with the
  same id); a new stat effect is a `MechStats` "Module effects" field that
  `Mech` reads.
  `MechWeapons.left` / `right` are `ArmWeapon`s; `arm(side)` with
  `MechWeapons.LEFT` (-1) / `RIGHT` (1). `MechBody.mount_weapon` mounts the
  kit piece of the weapon's `module.<id>.mesh` slot and its `Mount.muzzle`.
  A weapon's `behavior`, `alt` and `projectile_kind` drive everything; a new
  weapon is a `.tres` (plus a slot binding a `mech_kit.glb` node).
- Mech movement (spec v2 7.1): `Mech._update_movement` reads `MechInput`
  (`sprint`, `jets` held, `boost_pressed` and `slide_pressed` impulses;
  `PlayerInput` turns a tap of boost into the dash and a hold into jets).
  The player drives in `strafe_mode`: the legs follow the cockpit, `move`
  and `strafe` (A/D) are relative to where it faces, and the torso turns
  freely (`torso_yaw_limit_deg` 360). Bots and `ScriptedPilot` steer the
  legs with `turn` as before.
  `ground_speed()` is what the HUD readout shows.
- `BotPilot` (`scripts/mech/bot_pilot.gd`) is a mech controller that plays the
  whole fight (dodges, plates, grapples, finisher) for the playthrough
  scenarios; it reads the fight state directly. Each playthrough takes
  about 2 minutes of real time.
- Scenarios extend `Scenario` (`tests/scenarios/scenario.gd`): it loads the
  arena, awaits `run()`, and `check()` results set the exit code. Drive the
  mech with `ScriptedPilot`. Lint before running one by hand: a scenario whose
  script fails to parse never quits (check.sh caps it with `--quit-after`).
  A scenario that isn't about the AI sets `monster.ai.frozen = true`; one
  that runs the AI but isn't about the mech dying sets `GameState.god_mode`.
  A scenario's fight is a run's mission only if it sets `in_run` in
  `_init` (`run_mission`); scenario saves go to `user://test_saves/`.
  `Scenario` turns the intro off (`arena.play_intro = false`), so the fight
  starts at once, and pins the weather to clear summer day
  (`WeatherManager.set_plan`; set another in `configure_arena`).
- Performance: `perf_budget` (scenario) holds the spec budgets on High:
  awake rigid bodies (`DebugOverlay.awake_rigid_bodies()`; Jolt's monitor
  reads 0), emitting particles, integrity slice and collider rebuilds
  (`Building.rebuild_usec_peak`), CPU frame time from wall-clock deltas
  (the `Performance.TIME_*` monitors are not per-frame times headless).
- Unit tests that step a `CharacterBody3D` by hand await a physics frame
  first: outside one, `move_and_slide()` uses the idle frame's delta.

## Folder map

- `scripts/world/`, `data/world/` — the large streamed city (WorldGen, ChunkStreamer, WorldOrigin, StreamWorld) and biomes (`BiomeDef`, `BiomeGen`, `BiomeSim`, `BiomeWorld`, `data/world/biomes/`)
- `scripts/items/`, `data/items/` — modules, affixes, sets, relics, consumables, loadout (`ItemCatalog`, `ModuleInstance`, `Loadout`)
- `scripts/run/`, `data/game/economy.tres`, `data/run/` — shop, Repair Bay, economy, run map, missions, events (`Shop`, `RepairBay`, `EconomyConfig`, `RunMap`, `MissionObjective`)
- `scripts/support/` — support calls (`SupportDef` entries live in the item catalog)
- `scripts/monster/gen/`, `data/monster/monster_gen.tres` — the monster generator and its library; apex monsters (`ApexDef`, `data/monster/apex/`, `scripts/monster/apex_director.gd`)
- `scripts/meta/`, `data/game/meta.tres` — meta-progression (`MetaConfig`, `MetaUnlock`; `MetaState`, `MetaMenu`)
- `data/weather/` — weather states, seasons, times of day (`scripts/world/weather_*.gd`, `WeatherManager`, `WeatherView`)
- `autoload/` — Events, GameState, RunRng, RunState, MetaState, SaveManager, Settings, WeatherManager, AudioManager, VfxManager, DebugOverlay
- `data/` — tuning resources (`mech/`, `monster/`, `city/`, `difficulty/`, `settings/`, `audio/`, `comms/`, `game/`)
- `scenes/` — scene roots; `scripts/` — code by system; `shaders/`
- `tests/unit/` — GUT tests (`test_*.gd`); `tests/scenarios/` — headless scripted scenes that quit with an exit code; `tests/balance/` — balance bot runs (by hand)
- `tools/` — check script, lint, input map generator
- `docs/` — `DEVIATIONS.md`, `TUNING.md`

## Known issues

- Headless fights are not fully deterministic even with fixed seeds
  (physics and city effects drift), so the playthrough's fight time varies
  between runs (about 5 to 8 minutes).

## Spec v2.1 Addendum (X1–X9)

- **X1 Impact system core:** `ImpactDirector` autoload (`autoload/impact_director.gd`), `ImpactConfig`, `ImpactBank` (`data/impact/impact_bank.tres`, 66 profiles), 7 subscribers (`CameraImpact`, `CockpitImpact`, `AudioImpact`, `VfxImpact`, `PhysicsImpact`, `DestructionImpact`, `HapticsImpact`), trauma/flash/photosensitivity (<=3 flashes/s) budgets, accessibility sliders & Reduced Effects preset, `scenes/dev/impact_lab.tscn`.
- **X2 Diegetic HUD:** Flat overlay HUD removed (`Hud` is a `Node`, F3 `DebugOverlay` gated to debug builds only); glass projection (`Cockpit.project_world_to_glass`), `HudCanvas` over the whole window, 7 screens S1..S7 (`CockpitScreen`), `ConditionEventBank` (12 events), strict zero-enemy-health audit (`HudWidgetRegistry`).
- **X3 Cockpit variants:** `CockpitDef` / `CockpitBank` (`data/mech/cockpit_bank.tres`) with 4 layouts (the two whose window was divided before the aim are gone by user request, save v11), `GlassRegion` hit exposure multiplier, Hangar/Shop slot integration, save v9.
- **X4 Vision assist:** `SensorTierDef` / `SensorTierBank` (`data/mech/sensor_tiers.tres`), tiered target/part frames, exact attack-shape `DangerZone` overlays, structural analysis, smoke/fog wireframe vision, ECM/weather/sensor degradation, pooling & frame cap.
- **X5 Alert language & gameplay hooks:** Priority banners with anti-spam cooldowns, phase title cards, sound-only comms (`Comms`), `SyncSystem` (0–100% sync ratio), `AnalysisScan` (tiered weak-point/structural reveal), `PatternReadout`, deterministic `BriefingConsensus` (3-node vote), live S7 pilot vitals.
- **X6 Enemy mech core:** `EnemyMechDef`, `PilotProfile` (5 tiers, >=0.25 s reaction floor, accuracy caps, mandatory telegraphs), 7 archetypes, 9 chassis silhouettes, 12-state `EnemyMechAI`, `Mech.spawn_enemy` reusing player damage/heat/power/ammo rules on `ENEMY_MECH_HITBOX`, qualitative visual damage flags, zero enemy health display.
- **X7 Mech missions, Rival, drops:** `MissionDef` Duel / Skirmish / Raid Defence + deterministic mid-mission Ambush, `SquadBuilder` (2–4 mech lances), persistent `RivalState` (2–3 nodes, bounded adaptation & escape escalation, save v10), `DropResolver` & `DropConfig` (tier rates, <=1.5x clean-disarm guarantee, Legendary Ace/Rival only, unlocked pool, zero monster drops), keep-one `SalvageOffer` + `FightMenu` UI, `BotPilot._poll_enemy_mechs`.
- **X8 Impact expansion:** `BuildingArchetype` collapse timeline stages (`crack -> groan -> shed -> fall -> dust_pulse -> settle`), weighted Voronoi `FracturePatterns` (>=50% large-chunk mass + small shards), `ShockwaveManager` (cars hop, windows burst cascade, lamp/tree sway, birds scatter, ground tremor, debris displacement, 1–3 aftershocks, kilometre-scale dust columns), audio distance delay (`d/(343*4)` cap 1.5 s), LF `impact_rumble`, music ducking, `concussion_ring` honoring `Settings.concussion_audio`, heavy-telegraph contrast beats.
- **X9 Polish & verification:** Hard-exclusion test suite (`test_v21_exclusions.gd`), full `tools/check.sh`, 30-min soak clean.
- Additional folders: `scripts/impact/`, `data/impact/`, `scripts/enemy_mech/`, `data/enemy_mech/`, `scenes/dev/`, `scripts/dev/`.

## Asset Pipeline Pass (A0–A12)

The asset pass bound every slot in `data/content_slots.json` with models,
textures and sounds our own scripts made. The v2.4 R phases replaced them all:
every slot is real now (`docs/PROCEDURAL_AUDIT.md`), so what the list below
says about generated or `bpy` files is history. Manifest entries carry
`provenance` (sourced / derived / modelled / generated / placeholder) and
`derived_from`; `ContentRegistry.is_real(slot)` is true for real ones.
Attributions are generated into `CREDITS.md` and `data/art/credits.json`
(`CreditsMenu`). What each A milestone added:

- **A0–A1 Infrastructure & Art Lock:** `ContentRegistry` autoload, `tools/check_assets.sh`, `tools/gen_credits.py`, `tools/prune_unused.py`, `tools/asset_coverage.gd`, `ArtPalette` (`data/art/palette.tres`), `GradingPreset` (`data/art/grading/{dawn,day,dusk,night,overcast,storm}.tres`), `ui_theme.tres` with OFL-1.1 fonts (B612 and B612 Mono, the one typeface of the game), `scenes/lookdev/style_test.tscn`.
- **A2 Materials, Skies & Decals:** 8 Poly Haven CC0 PBR surface sets (`worn_asphalt`, `hangar_concrete_floor`, `rock_face_03`, `metal_plate_02`, `sparse_grass`, `sand_01`, `snow_02`, `volcanic_rock_tiles`, `brown_mud_02`, `brown_leather`), 6 Poly Haven CC0 1K HDRIs, detail normal maps, trim sheets, impact decals, and windshield crack/splatter/grime maps.
- **A3 Audio Core:** 106 combat/mech/monster/cockpit/UI SFX events (172 44.1 kHz 16-bit PCM WAV files, -3 dBFS peak, 33 frequent events with 3-variant `AudioStreamRandomizer` pools, 48-voice cap; the files are recordings since P7e).
- **A4 Cockpit & HUD:** 6 Blender-authored cockpit interior GLBs (`assets/models/cockpit/`) with required mounts/hotspots + 26 CC-BY-3.0 Game-Icons SVG/PNG HUD glyphs.
- **A5 Mech Modules:** 37 hard-surface GLBs (arm weapons, shoulder/back/torso/head/leg modules, 9 enemy chassis silhouettes) with muzzle/socket nodes and tessellated damage-mark armor plates.
- **A6 City & Industrial Kit:** 27 modular grid-compliant (4 × 3.5 × 4 m) city/roof/industrial/vehicle/prop GLBs + PBR concrete/facade/rubble materials.
- **A7 Monsters:** generated kaiju skin sets (`scaled`, `chitin`, `bone`; replaced by real CC0 sets in P5 Q2), 10 sculpted part GLBs + 5 body-plan showcase GLBs (`assets/models/monsters/`; all deleted in P5c, replaced by the kaiju models), `monster_skin.gdshader` (now `master_organic.gdshader`, P5 Q2), Gore-Off safe caps, and 3-size-class lineup (`scenes/lookdev/monster_lineup.tscn`).
- **A8 VFX Assets:** 11 animated 8×8 flipbook sprite sheets (`assets/textures/vfx/fb_*.png`; the fire, smoke and dust ones are filmed `fx_*` sheets now), `shockwave_distort_normal.png` (the heat haze's), `EffectLibrary` integration.
- **A9 Biome Kits & Weather:** 12 low-poly inland tree (with `LOD_Billboard`) and biome landmark GLBs (`assets/models/nature/`), `shaders/river_water.gdshader`, biome-keyed ground/edge/peak/vent PBR materials.
- **A10 Music, Ambience & Comms:** 3 looping stereo OGG music pieces + 4 stingers (-18 LUFS), 5 weather/world ambience events (-24 LUFS, multi-variant `thunder`/`distant_boom`), 3 radio-squelch WAV variants (-3 dBFS, zero TTS); recordings since P7e.
- **A11 Lighting, LOD & Budgets:** `GradingPreset` LUTs wired into `WeatherView`, `QualityPreset.texture_mipmap_bias` & `mesh_lod_threshold` applied per tier in `EnvironmentBuilder`, `Building.prewarm()` eliminating chunk-streaming PBR load hitches (`stream_traverse` 2.65 ms), VRAM 349.4 MB (Medium) / 732.7 MB (High), 4.36 s cold arena load, 30-min soak 0 warnings, 0 unreferenced assets.
- **A12 Audit & Credits:** `tools/gen_credits.py --check`, `CreditsMenu` unit test, full unit + scenario regression suite clean.
- Additional folders: `assets/`, `scripts/art/`, `scripts/lookdev/`, `scenes/lookdev/`, `data/art/`.

