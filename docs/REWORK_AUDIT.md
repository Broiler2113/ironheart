# Rework audit: work after 1.0.0

Everything merged after 9a40318 (v2 M21, 1.0.0), checked against specs v2.1
to v2.4 (a later spec wins where they conflict). Verdicts:

- **keep**: meets its spec and no later spec changes it.
- **rework**: the logic stays, a later spec changes part of it; the phase that
  does it is named.
- **superseded**: a later spec replaces it; the phase that removes it is named.

The code is kept and changed in place (agreed: "audit and redo in place");
history stays. Phases: P2 S1 sizes, P3 S2 performance, P4 v2.1 rework,
P5 Q1-Q4, P6 S3-S8, P7 real assets, P8 final.

## Health of the merged main (S0 run)

`tools/check.sh` on 3431c17: import, lint, load, assets, unit tests and 35
scenarios pass; two fail.

| Scenario | Result | Cause | Fixed |
|---|---|---|---|
| monster_perch | perch never fell in 60 s | The arena grew (c24fca0: 640 m half size, 128-148 buildings), so the perch is now an 88 m, 837-cell tower. Claw swipes dug a hole under the mech's centre; its capsule rested on the rim, the centre ray found no building, `sense.perched` went false and no attack could reach. Also the monster kept striking the footprint edge where cells were already gone. | P1: `MonsterAI._perch` reads the floor the mech slid on first; `_nearest_on` targets the nearest live cell of the bottom three floors, so the monster digs in. Falls in 49 s. |
| perf_budget | mean 4.21 ms, p99 18.33 ms (budget p99 < 16.6) | `SmokeGrid.step` spiked to 18 ms on the larger map (c24fca0), and the scenario timed its own body search | P1: inlined smoke step, sampler time excluded; p99 8.6-9.4 ms (`PERF_REPORT.md`) |

## Spec v2.1 (X1-X9)

| Milestone | What landed | Verdict | Notes |
|---|---|---|---|
| X1 Impact core | `ImpactDirector`, `ImpactConfig`, 66 profiles, 7 subscribers, trauma / flash / photosensitivity budgets, Reduced Effects, Impact Lab | keep, rework content | Acceptance tests exist (profile coverage, budget stress, subscriber sequence). The effects and sounds the profiles fire are generated: real content in P7 (R2, R3). Lab is dev only. |
| X2 Diegetic HUD | flat HUD removed, glass projection with strut occlusion, `GlassRegion` viewports, S1-S7 screens, condition events, enemy-health audit | rework (P4, P7 R4) | Projection, occlusion, registry audit and debug gating are sound and tested. Every widget is drawn in code (`hud_canvas.gd` 48 draw calls, `cockpit_screen.gd` 32): v2.4 1.1 bans code-drawn HUD art. P4 moves the widgets onto textured frames and icons; R4 brings the real UI kit. |
| X3 Cockpit variants | `CockpitDef` / `CockpitBank`, 6 layouts, exposure multiplier, hangar and shop slot, save v9 | keep logic, superseded models (P7 R5) | The 6 interiors are `bpy` primitives (`tools/gen_cockpits.py`): v2.4 allows `bpy` only for derived processing and small-gap connectors. Kitbash from real pieces in R5. |
| X4 Vision assist | sensor tiers, part frames, exact `DangerZone` shapes, structural analysis, wireframe vision, degradation, pooling | keep, rework drawing (P7 R4) | Shape-equals-hit-shape test passes. Hit proxy (v2.2 2.2) and aim magnetism must show in the frames: P5 Q1. |
| X5 Alerts and hooks | banners, title cards, sound-only comms, `SyncSystem`, `EmergencyPower`, `AnalysisScan`, `PatternReadout`, `BriefingConsensus`, vitals | keep | Tests cover gain/loss, timing, determinism. Radio blips are synthesised: R2. |
| X6 Enemy mech core | `EnemyMechDef`, `PilotProfile` (5 tiers, 0.25 s reaction floor), 7 archetypes, 12-state `EnemyMechAI`, `Mech.spawn_enemy` | keep logic, superseded models (P7 R5) | 9 chassis are `bpy` silhouettes. Enemy mechs get a hit proxy in Q1 (player shots only; v2.2 2.2). Counted in the `monster_plus_4_mechs` perf scenario. |
| X7 Missions, rival, drops | Duel / Skirmish / Raid Defence / Ambush, `SquadBuilder`, `RivalState` (save v10), `DropResolver`, salvage UI | keep | Drop statistics and disarm rules tested; `enemy_mech_mission` scenario passes. |
| X8 Impact expansion | staged collapse timeline, Voronoi fracture mass, `ShockwaveManager` (cars hop, windows burst, sway, birds, aftershocks, dust columns), distance-delayed audio, ducking, concussion | rework (P3, P6) | Per-object loops in `ShockwaveManager` and `burst_windows_in_band` walk every cell of every building in range: move onto the `WorkScheduler` with budgets in S2. Collapse timeline merges into the S4 destruction sim; S3 keeps every chunk (already true: chunks bake into `DebrisPool`). |
| X9 Polish | hard-exclusion suite, 30-minute soak | keep | Exclusions extended for v2.3 (no Small class, no minions, no hive) in P2. |

## Asset pass (A0-A12)

| Milestone | What landed | Verdict | Notes |
|---|---|---|---|
| A0 Infrastructure | folders, Git LFS, `ContentRegistry`, 508 slots, `check_assets.sh`, `gen_credits.py`, look-dev scenes | keep, extended (P1 R0) | Provenance fields, the procedural lint and honest slot status added in R0. |
| A1 Art lock | `ArtPalette`, `master_surface.gdshader`, grading presets, OFL fonts, `CreditsMenu` | keep | Fonts are sourced (real). Grading LUT ramps are utility (allowed as shader inputs, v2.4 1.2). |
| A2 Materials, skies, decals | 18 Poly Haven sets and HDRIs; trim sheets, decals, windshield maps, detail normals from `gen_a2_textures.py` | keep sourced, superseded generated (R3) | 22 generated texture files to replace. |
| A3 Audio core | 172 WAVs, 106 events, randomizer pools, voice caps | keep pipeline, files replaced (R2, P7e) | Every file came from `gen_a3_audio.py` (DSP synthesis). The "zero generated audio" claim was wrong under v2.4. |
| A4 Cockpit and HUD | 6 cockpit GLBs, 26 game-icons, fonts | keep icons, superseded GLBs (R5) | See X3. |
| A5 Mech modules | 37 GLBs (weapons, modules, 9 chassis) | superseded (R5) | `bpy` primitives. Socket and muzzle conventions are kept for the real kits. |
| A6 City kit | 27 GLBs on the 4 x 3.5 x 4 m grid | superseded (R6) | v2.3 3.2 rescales cities (towers 60-180 m); the grid size is re-checked in S5. |
| A7 Monsters | 6 skin sets, 15 part GLBs, lineup scene | superseded (P5 Q2, P7 Q5/Q6/R7) | Skins are PIL noise; parts are `bpy`. `MasterOrganic` (Q2) replaces the skin shader path. Lineup shows the Small class, removed in S1. |
| A8 VFX | 11 flipbooks, shockwave ring and normal | superseded (R3) | `gen_a8_vfx.py`. The shockwave distortion shader stays (shader effect). |
| A9 Biome kits | 12 nature and landmark GLBs, river shader | superseded models (R6) | Trees must grow to 15-45 m (v2.3 3.2). |
| A10 Music, ambience, comms | 3 stems, 4 stingers, 5 ambience events, 3 blips | replaced (R2, P7e) | `gen_a10_audio.py`, deleted. |
| A11 Lighting, LOD, budgets | grading in `WeatherView`, mip bias and LOD per tier, `Building.prewarm()` | keep | Budgets move into `PerfBudgets` (S0) and the governor (S2). |
| A12 Audit and credits | `gen_credits.py --check`, credits test | keep tool, corrected claim | Coverage was 508/508 "real"; honest count is 14 real, 494 generated (see `PROCEDURAL_AUDIT.md`). |

## Later commits

| Commit | What | Verdict |
|---|---|---|
| b6afa56 | Field repair component selector on the glass, S1 schematic sync, number and arrow keys | keep; drawing moves with X2 (R4) |
| c24fca0 | 1.28 km arena, denser city, `HorizonWorld` skyline skirt, kaiju anatomy, smoke grid bounds | keep the horizon skirt (agreed); the arena becomes the streamed 3 / 5 / 8 km maps in S5; anatomy goes to the Q5 part library; caused the two failures above |

## P4 results (0.8.0)

| Clause | Finding | Done in P4 | Left |
|---|---|---|---|
| X1 every impact through `ImpactDirector` | Footfalls (mech and monster), the air slam, most monster attacks, the roar and the transition smash shook the camera or spawned effects directly; enemy-mech hits knocked back by a hardcoded amount | All go through `ImpactDirector.trigger`; a struck enemy mech is knocked back by the weapon's `physics_impulse` (`ImpactConfig.impulse_to_speed`); duplicate trauma in building and prop collapses removed; `ai_fight` checks footfalls and that every landed attack raised an impact event | Sounds and effects the profiles fire are generated (R2, R3) |
| X1 profile fields read | `shockwave_speed` and `aftershocks` were read nowhere (buildings scheduled their own aftershocks); attack profiles carried physics fields nothing read; Reduced Effects and the energy clamp were constants | `Events.shockwave_pulse` carries speed and aftershocks; `ShockwaveManager` schedules them (at most 3, none twice for one site); dead fields dropped from attack profiles; the constants are `ImpactConfig` fields | |
| X2 no code-drawn HUD | 80 vector draw calls in `hud_canvas.gd` and `cockpit_screen.gd`; labels hardcoded | `HudDraw` draws the HUD from 25 textures cut from Kenney's CC0 crosshair, sci-fi UI and pattern packs (`tools/derive_hud_art.py`); scanlines and glow are `screen_crt.gdshader`; labels go through `tr()`; a test fails on any `draw_line` / `draw_arc` / `draw_polygon` etc. in the HUD | A dedicated cockpit UI kit (R4); translations (no CSV yet) |
| X6 tiers measurable | The bot never fought an enemy mech: the balance smoke test only built both | `tests/balance/mech_duels` fights the bot against every tier and archetype (5 x 5, `docs/BALANCE.md`); `mech_duel` scenario (Rookie) in check.sh. Fixes it found: armor no longer cancels small hits (`armor_flat_cap`), pierce counts on mechs, enemy pilots fire in duty cycles (`fire_duty` by tier), low tiers aim wider, the bot shields, dodges lock warnings and closes on siege and sniper mechs | Ace and Rival beat the starter build 4 times in 5: tuned again with Q4 (TTK) |
| X7 mission tested for real | `enemy_mech_mission` disarmed the lance by script and won by god-hits | The bot fights the lance (god mode on the player only) to a win within 600 s | |

## P7 results (0.11.0)

Every "superseded" row above has its replacement; nothing our scripts drew or
synthesised is left (`docs/PROCEDURAL_AUDIT.md`: 0 hits, empty allowlist).

| Was | Is now | Made by |
|---|---|---|
| A2 decals, trims, windshield maps; A8 flipbooks | Photographed and drawn sprite sets, filmed fire and smoke | `fetch_vfx.py`, `fetch_blood.py` |
| A3, A10 synthesised sound and music | Recordings (Freesound), music by Kevin MacLeod | `fetch_audio.py`, `derive_audio.py` |
| A4, X3 cockpit primitives | Six interiors kitbashed from CC0 machinery | `derive_cockpit_kit.py` |
| A5, X6 modules and chassis | UNIT 666 and Poly Haven parts; fists and shield modelled in Sculta | `derive_mech.py`, `derive_mech_kit.py`, `derive_shield.py` |
| A6 city boxes | Modular facades, towers, houses, dam, street props, rubble, window glass | `derive_city_kit.py`, `derive_gibs.py` |
| A7 monster parts and skins | Four sculpted kaiju, `master_organic`; maw, mouth, stumps and torn pieces modelled in Sculta | `derive_kaiju.py`, `derive_gibs.py` |
| A9 trees, landmarks, terrain | Real tree, rock and mountain models, photographed skies | `derive_nature.py`, `derive_terrain.py` |
| X2 code-drawn HUD | One texture-drawn canvas over the whole window | `derive_hud_art.py`, `fetch_icons.py` |

## Tests

The v2.1 suites map one-to-one onto the acceptance lists but are coarse
(2 to 7 functions each, several asserting many things at once). P4 splits
the ones it touches so a failure names the rule that broke.
