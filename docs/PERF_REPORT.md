# Performance report (spec v2.3 S0 baseline, S2 after; S9 re-checks)

## How it was measured

- **Perf scenarios** (`tests/perf/perf_<kind>.tscn`, all extend
  `perf_scene.gd`; run by `tools/check.sh`): Medium tier, 30 s of fight each,
  headless at `--fixed-fps 60`. CPU frame time is wall clock between physics
  frames minus the sampler's own time. Per-system cost comes from
  `PerfProbe`, which wraps every `_process`, `_physics_process` and `_draw`
  in the game. CSVs: `user://perf/<kind>.csv` (one row per second) and
  `user://perf/summary.csv`.
- **CI gate:** the hardware-independent counts in `data/perf/budgets.tres`
  (awake bodies, particles, dynamic and shadowed lights, RAM). Headless
  Godot draws nothing, so draw calls and triangles come from real-renderer
  captures (`QUALITY=medium tools/capture.sh`).
- **Machine:** a 4-core cloud container with no GPU (lavapipe software
  Vulkan for captures). That is not the reference machine. The frame-time
  targets in v2.3 2.1 (60 FPS average, 1% low at least 40 FPS at 1080p) need
  a manual run on real hardware, and the GPU splits in `budgets.tres` cannot
  be measured here.

## Baseline (0.5.0)

| Scenario | p50 ms | p95 ms | p99 ms | Particles peak | Emitters | Lights (shadowed) | Awake bodies | Fires | Nodes | RAM MB |
|---|---|---|---|---|---|---|---|---|---|---|
| dense_downtown | 2.41 | 5.27 | 6.67 | 1,576 | 17 | 10 (0) | 0 | 0 | 6,816 | 326 |
| dense_forest | 2.50 | 6.94 | 11.25 | 1,329 | 17 | 10 (0) | 0 | 0 | 10,405 | 338 |
| mass_collapse | 3.22 | 7.61 | 10.13 | 4,715 | 20 | 12 (0) | 66 | 10 | 6,872 | 325 |
| fire_spread_forest | 2.89 | 7.65 | 10.40 | 1,329 | 37 | 20 (0) | 0 | 10 | 10,438 | 339 |
| blood_storm | 2.86 | 5.61 | 6.87 | 2,477 | 17 | 9 (0) | 2 | 0 | 6,872 | 328 |
| monster_plus_4_mechs | 7.46 | 14.64 | 17.87 | 12,211 | 41 | **27** (0) | 92 | 9 | 7,553 | 332 |
| persistent_rubble_1m (stand-in) | 2.29 | 5.11 | 6.24 | 0 | 12 | 2 (0) | 92 | 0 | 6,814 | 325 |
| streaming_sprint | 1.83 | 3.56 | 4.66 | 0 | 0 | 1 (0) | 0 | 0 | 2,401 | 274 |
| storm_weather | 2.62 | 5.64 | 6.85 | 1,587 | 18 | 10 (0) | 1 | 0 | 6,818 | 326 |

The only budget broken was dynamic lights in `monster_plus_4_mechs` (27
against 24). Muzzle and explosion flashes had no cap. Fixed in P1:
`VfxManager.max_flashes` is a third of the light budget and a new flash takes
over the oldest; that scenario now peaks at 18 lights.

`perf_budget` (the v2 scenario, High tier: three collapses and a debris
storm) failed on the merged main: mean 4.21 ms, p99 18.33 ms against 16.6
(1.0: mean 3.03, p99 8.73). Two causes, both fixed in P1:

- It counted its own whole-tree search for awake bodies (every 10th frame)
  in the frame time; it now subtracts its own time like the perf scenes.
- `SmokeGrid.step` took up to 18.3 ms in one frame. The 1.28 km arena made
  the grid larger, and several separated plumes make the active box cover
  most of it; each cell cost five GDScript calls. The wind shift is the
  same for every cell, so the bilinear weights are constants: the step now
  reads the four source cells inline (identical results, 0 mismatches
  against the old path). Worst smoke step 4-5 ms; `perf_budget` p99 8.6-9.4
  ms, mean 3.4-3.5 ms.

Real renderer, Medium, 1280 x 720 (arena at spawn):

| View | Draw calls (main + shadows) | Objects | Primitives | VRAM |
|---|---|---|---|---|
| City | 1,386 (526 + 570) | 2,529 | 515,052 | 351 MB |
| Forest biome | 784 (228 + 401) | 2,688 | 154,066 | 348 MB |

Both are under the 2,000 draw-call and 6 M triangle budgets; shadows are 41
to 51% of the draw calls.

### Effect density baseline (v2.3 7.1 "1x")

Per-second samples over each 30 s scene (`user://perf/<kind>.csv`); this is
the 1x that S7 and S8 multiply (50x at peak events, 15x sustained for
particles and emitters, 30x / 10x for fire and smoke sources, all within the
budgets above).

| Scenario | Particles avg / peak | Emitters avg / peak | Fire sources avg | Lights avg / peak |
|---|---|---|---|---|
| monster_plus_4_mechs (sustained combat) | 3,890 / 12,162 | 18.0 / 38 | 1.7 | 8.7 / 18 |
| mass_collapse (peak event) | 394 / 3,929 | 17.9 / 20 | 9.0 | 11.0 / 12 |
| blood_storm | 1,118 / 2,367 | 1.9 / 14 | 0 | 2.7 / 9 |
| fire_spread_forest | 389 / 1,299 | 20.8 / 33 | 9.9 | 12.7 / 20 |
| dense_downtown | 432 / 1,546 | 1.0 / 13 | 0 | 2.8 / 10 |
| storm_weather | 446 / 1,550 | 2.0 / 14 | 0 | 2.9 / 10 |

Effect pixel coverage is not measured yet: it needs the real renderer and
an overdraw pass, which comes with the S7 metric tool. Against the budgets
(150,000 peak particles, 40,000 sustained), 50x the sustained-combat peak
would be about 600,000, past the budget; S7 will record the achieved
multiple in `DEVIATIONS.md` as v2.3 7.1 asks.

## Top 10 bottlenecks

Mean and worst-frame CPU ms from `PerfProbe`, over all nine scenes.

| # | Where | Mean ms | Worst frame ms | Why | S2 fix |
|---|---|---|---|---|---|
| 1 | `ShockwaveManager._physics_process` | 0.15-2.42 | **19.7** | Window bursts call `Building.burst_windows_in_band` on every building in range, which walks every cell; sway, car hops and debris pushes loop over node lists each frame | WorkScheduler queue with a per-frame budget; per-building cell lists of perimeter windows |
| 2 | `Mech._physics_process` | 0.4-0.5 per mech, 2.06 with 5 | 12.0 | Movement, weapons, lock scans, integrity effects and cockpit hooks per mech each frame; enemy mechs run the player's full path | split cockpit-only work off enemy mechs; lock scans at 10 Hz |
| 3 | `CockpitScreen._process` + `_draw` | 0.9-1.5 | **15.3** | Seven SubViewport screens gather their data and redraw every frame | redraw at 10-20 Hz, or on change |
| 4 | `HudCanvas._process` + `_draw` | 0.3-0.75 | 3.6 | Every glass widget is redrawn in immediate mode every frame | cache static layers; redraw changed widgets only (P4 moves to textured widgets) |
| 5 | `ProjectileManager._physics_process` | 0.07-0.40 | 4.4 | One ray per projectile per frame plus impact effects and telemetry | sphere casts batched per frame (Q1); cap impact effects per frame |
| 6 | `City._process` (fire and smoke tick) | 0.06-0.19 | 5.8 (18.3 before the P1 smoke fix) | The fire and smoke automata step all at once every `fire_tick`; the smoke box spans every plume | spread the step over frames on the WorkScheduler; one box per plume |
| 7 | Node count | | | 6,800 nodes in the city, 10,400 in the forest (trees and props as nodes) | MultiMesh or RenderingServer instances for scatter (2.6 rule 1) |
| 8 | `Monster._physics_process` | 0.13-0.32 | 3.5 | AI sense (rays), body pose by code, crush spheres every tick | pose at lower rate at distance; Q4 replaces the posing |
| 9 | Shadows | | | 41-51% of draw calls; 2 splits at 250 m, 2048 atlas | shadow distance by tier; casters off for small props and particles |
| 10 | Frame spikes from building collapse | | 7.3 in `mass_collapse` | Collider rebuilds and section detach in one frame | collider rebuilds on the WorkScheduler; S4 destruction sim |

## Optimisation checklist (v2.3 2.7)

| Item | Before (0.5.0) | Plan |
|---|---|---|
| Nodes and MeshInstance3D counts | 6.8 k nodes city, 10.4 k forest, 2.4 k streamed; buildings already MultiMesh per part; debris baked into `DebrisPool` MultiMesh blocks | **S2 done:** props and trees are `PropField` records (MultiMesh tiles, server bodies): 3.6 k city, 2.7 k forest. Rubble, stains and HLOD: S3 / S6 |
| `_process` / `_physics_process` | 33 scripts with per-frame callbacks; per-instance only on `Fire`, `AcidPool`, `SupportUnit`, and `Prop` / `Building` while moving or collapsing | **S2 done:** props step from `PropField` only while moving; screens at 15 Hz; collider rebuilds, detach and structural passes on `WorkScheduler`. The glass HUD still redraws every frame (P4 reworks it) |
| Physics | Jolt; 9 named layers with explicit masks; sleeping on (engine default); severed parts and plates get one convex hull per mesh, unsimplified | **S2:** props are `PhysicsServer3D` bodies sharing one box shape per kind. Simplified hulls and CCD move to S4 with the destruction sim |
| Rendering | Medium: SDFGI off, SSAO on, SSR off, volumetric fog off, glow on, 2 shadow splits to 250 m, 2048 atlas, no MSAA; `visibility_range` in 15 places; **no occlusion culling, no render scale or FSR** | **S2 done:** occlusion culling with a box occluder per intact building; render scale 0.75 with FSR2 on Medium; the governor scales it from 0.6 to the tier's value |
| Materials | master materials shared and cached; 55 places still create flat `StandardMaterial3D`s at build time (`PROCEDURAL_AUDIT.md`) | R3 replaces them; no runtime material creation in gameplay (2.6 rule 7) |
| Particles | unshaded alpha billboards, sorted per emitter; 12-41 emitters live; no soft-particle depth reads | S7 and Q3: lit blood, sub-emitters within the overdraw budget |
| Memory | VRAM 351 MB at Medium; RAM 325-339 MB static; **20-mission leak loop not done** | RAM 316-324 MB after S2. The 20-mission leak loop is an S9 acceptance item (spec 11) and lands there |
| Loading | threaded chunk generation and `Building.prepare`; effects prewarmed behind the loading screen; synth sounds cached; no general shader warm-up scene | **S2:** no separate scene. Godot 4.8 compiles pipelines with ubershaders, so a first-use material draws at once while its specialised pipeline builds in the background; every effect still fires once behind the loading screen. Materials created during play (R3's list) go when R3 replaces them |

## After S2 (0.7.0)

Same scenes, same container, same Medium tier (headless; the governor is
off headless, so it changes none of these numbers).

| Scenario | p50 ms | p95 ms | p99 ms | Particles peak | Emitters | Lights (shadowed) | Awake bodies | Fires | Nodes (before) | RAM MB |
|---|---|---|---|---|---|---|---|---|---|---|
| dense_downtown | 1.93 | 3.39 | 4.40 | 1,576 | 17 | 10 (0) | 0 | 0 | 3,627 (6,816) | 318 |
| dense_forest | 2.25 | 3.16 | 3.59 | 1,329 | 17 | 10 (0) | 0 | 0 | 2,706 (10,405) | 317 |
| mass_collapse | 2.70 | 4.68 | 6.30 | 4,715 | 20 | 12 (0) | 66 | 10 | 3,683 (6,872) | 317 |
| fire_spread_forest | 2.36 | 3.92 | 5.92 | 1,329 | 37 | 20 (0) | 0 | 10 | 2,739 (10,438) | 318 |
| blood_storm | 1.79 | 2.75 | 3.76 | 2,477 | 17 | 9 (0) | 2 | 0 | 3,683 (6,872) | 319 |
| monster_plus_4_mechs | 5.16 | 10.36 | 12.43 | 12,211 | 41 | 18 (0) | 92 | 9 | 4,364 (7,553) | 324 |
| persistent_rubble_1m (stand-in) | 2.72 | 4.08 | 4.66 | 0 | 12 | 2 (0) | 92 | 0 | 3,625 (6,814) | 316 |
| streaming_sprint | 1.64 | 2.92 | 3.56 | 0 | 0 | 1 (0) | 0 | 0 | 2,401 (2,401) | 275 |
| storm_weather | 2.09 | 3.26 | 4.26 | 1,587 | 18 | 10 (0) | 1 | 0 | 3,629 (6,818) | 316 |

Every count budget holds. p99 fell in all nine scenes (dense_forest 11.25
to 3.59 ms, monster_plus_4_mechs 17.87 to 12.43 ms).

Worst frame per system, before and after (PerfProbe peaks over the nine
scenes):

| System | Before | After | What changed |
|---|---|---|---|
| `ShockwaveManager` | 19.7 ms | 3.2 ms | props come from `PropField.in_ring` (only the tiles the ring crosses); window bursts walk a cached wall list with one `to_local` per building instead of `to_global` per cell |
| `CockpitScreen._process` | 15.3 ms | 4.7 ms (mean 0.12-0.30) | 15 Hz instead of 20; the tactical gather fell from 0.68 to 0.20 ms mean: buildings off the screen skipped, outlines cached per building and drawn through one canvas transform, a short list of explosive props instead of all of them |
| `City._process` (fire, smoke) | 5.8 ms | 3.2 ms | fire and smoke step on different frames |
| collider rebuilds, section detach, structural passes | 7.3 ms (collapse spike) | within 2 ms a frame | `WorkScheduler` queues share the 2 ms simulation budget |
| `Mech._physics_process` (five mechs) | 12.0 ms | 8.4 ms | unchanged code: sub-probes found no hot spot (weapons 0.66, movement 0.43, controller 0.22 ms mean for five mechs); DEVIATIONS v2.3.12 |

Real renderer, Medium, 1600 x 900, the arena at spawn with the weather
pinned (clear summer day), 0.6.0 and 0.7.0 captured the same way:

| Build | Draw calls (main + shadows) | Objects | Primitives |
|---|---|---|---|
| 0.6.0 | 1,075 (526 + 257) | 2,081 | 381,066 |
| 0.7.0 | 1,040 (688 + 87) | 1,747 | 355,386 |
| 0.7.0 forest | 632 (390 + 85) | 1,298 | 469,064 |

Props drawn by MultiMesh tiles cost 47 main-view draws against 18 when they
were nodes (Forward+ had merged same-mesh nodes into instanced draws); 256 m
tiles and an unlit-lamp MultiMesh that draws nothing until a lamp goes dark
keep that small. The rest of the main-view rise came with a larger drop in
shadow draws; it is not from the props (both builds measured without them:
508 + 238 before, 646 + 75 after) and is not yet explained. Totals, objects
and primitives went down, all far under the 2,000 budget. Intact buildings
carry box occluders (occlusion culling on).

## After S3 (0.10.0 work)

`persistent_rubble_1m` now loads what its name says: a million debris
records (5% big enough for their own colliders) spread over the 1.2 km
arena before sampling, then the bot fighting over them with five debris
storms on top.

| What | Value |
|---|---|
| Fill a million records | 3.6 s (once, before sampling; a mission never makes them at once) |
| Build every cell's MultiMeshes, heightfields and ring colliders | 0.76 s |
| Records in RAM | 63 MB (64 bytes each, a 1.6 MB budget per 25k) |
| Colliders | 17,800 at fill, 18,645 peak (budget 25,000) |
| Frame p50 / p95 / p99 | 4.4 / 8.6 / 11.3 ms (no records: 3.7 / 6.6 / 8.4) |
| `debris_pool.physics_process` | 0.52 ms mean, 4.9 ms worst |
| RAM | 540 MB (no records: 375 MB) |

Counts hold: created = active + frozen + baked in every frame of the unit
tests and at the end of every perf scene. The worst frame in this scene is
`projectile_manager.physics_process` (38 ms once, 18 ms without records):
a shot's sweep ray tests a cell's ring colliders; to watch in S4.

## After S7 (0.10.0 work)

Each perf scene now prints its effect density next to the S0 baseline
above (Medium, headless, 30 s, per-second samples; coverage and overdraw
from `EffectMetrics`, DEVIATIONS P6.33) and fails if the p95 overdraw peak
passes `budgets.overdraw_layers` (6).

| Scenario | Particles avg / peak | x S0 avg / peak | Emitters avg / peak | Coverage avg / peak | Overdraw p95 peak |
|---|---|---|---|---|---|
| monster_plus_4_mechs | 9,761 / 14,672 | 2.5 / 1.2 | 15.3 / 33 | 4.5% / 13.2% | 2.8 |
| mass_collapse | 1,533 / 6,220 | 3.9 / 1.6 | 20.5 / 29 | 5.1% / 7.5% | 5.5 |
| blood_storm | 2,484 / 5,631 | 2.2 / 2.4 | 1.6 / 20 | 0.2% / 4.7% | 0.0 |
| fire_spread_forest | 2,266 / 5,152 | 5.8 / 4.0 | 27.7 / 55 | 1.3% / 17.4% | 2.8 |
| dense_downtown | 2,010 / 11,266 | 4.7 / 7.3 | 2.7 / 17 | 0.2% / 1.6% | 0.7 |
| storm_weather | 4,441 / 11,363 | 10.0 / 7.3 | 3.7 / 17 | 0.2% / 1.5% | 1.1 |

Frame p95 in these runs: 6.5 to 11.6 ms. What holds it there:
`EffectBudget` grants every spawn against per-category shares of the
sustained and peak caps (a scale-2 blast is HIGH, one behind the camera
LOW) and thins far ones by distance; attached emitters thin by distance
every 0.1 s; `LightBudget` keeps 24 lights (2 shadowed) on by priority
over distance; neighbouring fires share a smoke column and far fires drop
their flames. blood_storm's sprays are S8's.

## After S8 (0.10.0)

The full check at 0.10.0 (Medium, headless, 30 s each). Blood sprays now
fill `perf_blood_storm`: bursts of every kind every 0.1 s around the
monster, an arterial jet on it every 4 s (14 s each) and a blood storm
every 8 s. It gates the blood category: 15,000 particles sustained and
60,000 at peak (spec v2.3 8.3).

| Scenario | Frame p50 / p95 / p99 (ms) | Particles avg / peak | x S0 avg / peak | Overdraw p95 peak |
|---|---|---|---|---|
| blood_storm | 4.2 / 8.0 / 10.7 | 13,498 / 20,268 (blood 12,529 / 19,530) | 12.1 / 8.6 | 3.0 |
| monster_plus_4_mechs | 8.9 / 15.4 / 18.2 | 10,063 / 15,395 | 2.6 / 1.3 | 3.2 |
| mass_collapse | 4.3 / 8.9 / 11.5 | 1,538 / 6,220 | 3.9 / 1.6 | 5.6 |
| fire_spread_forest | 4.6 / 8.4 / 11.5 | 4,153 / 7,218 | 10.7 / 5.6 | 2.8 |
| dense_downtown | 3.7 / 8.9 / 13.4 | 3,545 / 13,130 | 8.2 / 8.5 | 1.2 |
| dense_forest | 4.0 / 6.3 / 7.4 | 3,038 / 5,908 | — | 1.4 |
| storm_weather | 4.6 / 10.1 / 14.9 | 5,952 / 14,949 | 13.3 / 9.6 | 1.1 |
| persistent_rubble_1m | 5.9 / 10.7 / 12.9 | 2,067 / 4,608 | — | 0.0 |
| streaming_sprint | 2.9 / 7.4 / 9.7 | 0 / 0 | — | 0.0 |

`EffectMetrics` now spreads a box emitter (storms, curtains) over its box
(DEVIATIONS P6.34); before, a storm's 5,000 drops counted as one point and
read 28.7 layers. Particle counts differ from "After S7" where fires and
weather drew more in these runs (fire spread, storm timing vary between
runs).

## Physical blood and blasts (v2.9)

Blood never runs out and no mark is ever deleted, so its cost must not grow
with the fight. The first 30-minute soak (a storm fight in the city, the bot in
god mode) showed that it did: every walk over all painted tiles, marks or pools
cost more with each minute. Now such walks are cut up over frames (400 tiles a
frame), and pools and small rests that lie on each other merge.

| Soak, highest frame time of a second at | 1 min | 5 min | 10 min | 14 min | 30 min |
|---|---|---|---|---|---|
| before | 4.9 ms | 11.2 | 20.6 | 30.3 | 44.0 |
| now | 5.3 | 8.4 | 9.2 | 15.8 | 17.6 |

(Headless, on the shared 2.1 GHz build machine with other work beside it; the
second row's peaks above 12 ms fall together with that work.) After 18 minutes
6,060 m3 had been poured, 114,959 marks lay and memory stood at 1,052 MB.

| Scene (headless) | Frame p50 / p95 / p99 (ms) | Drops in the air avg / peak |
|---|---|---|
| perf_blood_storm | 4.7 / 13.7 / 19.3 | 12,370 / 15,312 |
| perf_glass_blood | 5.0 / 14.5 / 23.4 | 11,736 / 14,208 |
| perf_corpse_pool | 3.1 / 9.8 / 14.6 | 3,954 / 15,360 |
| perf_blast_chunking | 5.5 / 8.0 / 10.6 | 13,296 / 14,592 |

The first three ran side by side, so their times are too high. The governor gives
up, in this order: how finely rivulets are followed (`BLOOD_FLOW`), then the
number of drops; never a mark, a chunk's state or the blood on the glass. The
painted tiles' resolution is fixed (it is what the marks are kept in).

## Governor and tiers

- **Tiers** are `data/settings/quality_*.tres` (`QualityPreset`, DEVIATIONS
  v2.3.9) with `render_scale`: Low 0.6, Medium 0.75, High and Ultra 1.0;
  below 1.0 FSR2 upscales.
- **Governor** (`PerfGovernor`, `data/perf/governor.tres`): steps render
  scale (to 0.6), particle spawns (to 0.4), small-effect reach, shadow
  distance, the mirror and ambient life in that order, back in
  reverse; dead band 0.8-1.08 x target, 0.6 s to step down, 4 s to step
  up, 1 s cooldown. Settings: on/off, 30/45/60 FPS. Unit tests hold the
  order, the reverse restore, the dead band, spike tolerance and
  convergence without see-sawing on a load that reacts to it.
- **F3** shows physics, scripts, simulation, render CPU and GPU against
  `budgets.tres`, the count budgets, and the governor's knobs.
