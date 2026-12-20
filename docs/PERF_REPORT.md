# Performance report (spec v2.3 S0 baseline; S2 and S9 add "after")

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
| Nodes and MeshInstance3D counts | 6.8 k nodes city, 10.4 k forest, 2.4 k streamed; buildings already MultiMesh per part; debris baked into `DebrisPool` MultiMesh blocks | S2: scatter (trees, props, litter) to MultiMesh; HLOD for far chunks |
| `_process` / `_physics_process` | 33 scripts with per-frame callbacks; per-instance only on `Fire`, `AcidPool`, `SupportUnit`, and `Prop` / `Building` while moving or collapsing | S2: screens and HUD at lower rates; shockwave and sims on the WorkScheduler |
| Physics | Jolt; 9 named layers with explicit masks; sleeping on (engine default); severed parts and plates get one convex hull per mesh, unsimplified | S2: simplified hulls; CCD only on big fast chunks; collider budget counts |
| Rendering | Medium: SDFGI off, SSAO on, SSR off, volumetric fog off, glow on, 2 shadow splits to 250 m, 2048 atlas, no MSAA; `visibility_range` in 15 places; **no occlusion culling, no render scale or FSR** | S2: occluders for city blocks; render scale 0.75 with FSR; dynamic resolution in the governor |
| Materials | master materials shared and cached; 55 places still create flat `StandardMaterial3D`s at build time (`PROCEDURAL_AUDIT.md`) | R3 replaces them; no runtime material creation in gameplay (2.6 rule 7) |
| Particles | unshaded alpha billboards, sorted per emitter; 12-41 emitters live; no soft-particle depth reads | S7 and Q3: lit blood, sub-emitters within the overdraw budget |
| Memory | VRAM 351 MB at Medium; RAM 325-339 MB static; **20-mission leak loop not done** | S2: leak loop test |
| Loading | threaded chunk generation and `Building.prepare`; effects prewarmed behind the loading screen; synth sounds cached; no general shader warm-up scene | S2: shader warm-up scene for all material variants |

## Governor and tiers

There is no runtime governor or `data/perf/tiers.tres` yet; both are S2.
