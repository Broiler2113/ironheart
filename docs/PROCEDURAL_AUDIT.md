# Procedural audit (spec v2.4 R0)

Everything visible or audible that code or a generator script makes rather
than a real source asset. Two halves: procedural content built at runtime
(found by `tools/lint_procedural.py`) and generated files in `assets/`
(the manifest's `provenance: generated` entries). Both must be gone at R10:
the lint allowlist (`tools/procedural_allowlist.txt`) only ever shrinks, and
a generated slot never counts as real.

**Now (P8):** the allowlist is empty (technical uses the spec allows are named
in the lint with their reasons), all 526 slots are real, and the manifest holds
no generated entry: 326 sourced, 24 derived, 5 modelled by hand in Sculta.
What follows is how it stood.

Snapshot at the start of the rework (v0.5.0). Re-run with
`python3 tools/lint_procedural.py --report` and `godot --headless --path .
--script res://tools/asset_coverage.gd`.

## Correction to the asset pass claim

`CLAUDE.md` and `README.md` said 508/508 slots ship real assets. Under v2.4
1.1 that is not true: 494 slots are bound to files our own scripts made
(Blender `bpy` primitives, NumPy/PIL textures, DSP audio), which v2.4 calls
**generated**, allowed only with a logged reason and never counted as real.
Real coverage is **14 / 508 (2.8 %)**: the Poly Haven materials and HDRIs
and the three OFL fonts. Every slot now carries its honest status in
`data/content_slots.json` (`real` / `generated` / `placeholder`).

| Category | Slots | Real | Generated | Placeholder |
|---|---|---|---|---|
| all | 508 | 14 | 494 | 0 |

## 1. Runtime procedural content (lint)

306 hits in 73 places at the audit (304 after P2 removed the hive), all on the allowlist. Primitive meshes and code-drawn
HUD are the bulk; dev and look-dev scenes (`scripts/dev`, `scripts/lookdev`,
`scenes/dev`, `scenes/lookdev`) and the F3 debug overlay are out of scope
(dev tools, never in a shipping scene; DEVIATIONS v2.4.1).

| Category | Hits | Files | Replacement |
|---|---|---|---|
| primitive_mesh | 155 | 22 | real or kitbashed models (R5-R9) |
| hud_draw | 83 | 3 | real UI kit art; shaders keep scanline/glow/glitch (R4) |
| flat_material | 55 | 22 | master materials with real PBR sets (R3) |
| gradient_texture | 8 | 7 | utility ramps only (particle colour), or sourced textures |
| code_geometry | 3 | 3 | real meshes; runtime merging of real pieces stays (derived) |
| sky | 1 | 1 | Poly Haven HDRI skies (R3) |
| audio | 1 | 1 | real recordings (R2) |

**audio**: `scripts/audio/sound_synth.gd` (1; deleted in P7e, every sound is a recording)

**code_geometry**: `scripts/city/building.gd` (1), `scripts/util/mesh_util.gd` (1), `scripts/world/weather_view.gd` (1)

**flat_material**: `scripts/mech/cockpit.gd` (7), `scripts/combat/projectile_manager.gd` (5), `scripts/monster/monster_body.gd` (5), `scripts/mech/panel_control.gd` (4), `scripts/city/prop.gd` (3), `scripts/util/mesh_util.gd` (3), `scripts/world/biome_world.gd` (3), `scripts/support/support_unit.gd` (3), `scripts/mech/mech_body.gd` (3), `scripts/city/debris_pool.gd` (2), `scripts/combat/target_dummy.gd` (2), `scripts/world/stream_world.gd` (2), `scripts/vfx/effect_library.gd` (2), `scripts/monster/monster_ai.gd` (2), `scripts/run/mission_tracker.gd` (2), `scripts/city/building.gd` (1), `scripts/world/weather_view.gd` (1), `scripts/world/chunk_streamer.gd` (1), `scripts/world/horizon_world.gd` (1), `scripts/monster/acid_pool.gd` (1), `scripts/enemy_mech/enemy_mech_ai.gd` (1), `autoload/vfx_manager.gd` (1)

**gradient_texture**: `scripts/vfx/effect_library.gd` (2), `data/art/grading/dawn.tres` (1), `data/art/grading/overcast.tres` (1), `data/art/grading/dusk.tres` (1), `data/art/grading/day.tres` (1), `data/art/grading/night.tres` (1), `data/art/grading/storm.tres` (1)

**hud_draw**: `scripts/ui/hud_canvas.gd` (48), `scripts/ui/cockpit_screen.gd` (32), `scripts/ui/map_view.gd` (3)

**primitive_mesh**: `scripts/mech/mech_body.gd` (44), `scripts/monster/monster_body.gd` (42), `scripts/mech/cockpit.gd` (22), `scripts/city/building.gd` (6), `scripts/mech/panel_control.gd` (6), `scripts/support/support_unit.gd` (5), `scripts/util/mesh_util.gd` (4), `scripts/world/horizon_world.gd` (4), `scripts/vfx/effect_library.gd` (3), `scripts/run/mission_tracker.gd` (3), `scripts/combat/target_dummy.gd` (2), `scripts/combat/projectile_manager.gd` (2), `scripts/world/stream_world.gd` (2), `scripts/monster/monster_ai.gd` (2), `scripts/city/city.gd` (1), `scripts/city/debris_pool.gd` (1), `scripts/city/prop.gd` (1), `scripts/game/arena.gd` (1), `scripts/monster/acid_pool.gd` (1), `scripts/mech/mech.gd` (1), `scripts/enemy_mech/enemy_mech_ai.gd` (1), `autoload/vfx_manager.gd` (1)

**sky**: `scripts/game/environment_builder.gd` (1)

## 2. Generated asset files (manifest)

26 manifest entries, 338 files, all made by scripts in `tools/`.

| Entry | Files | Made by | Replace with | Phase |
|---|---|---|---|---|
| authored_sfx_weapons | 45 | gen_a3_audio.py (DSP) | Freesound / OpenGameArt CC0 recordings, layered (derived) | R2: done (P7e, `tools/fetch_audio.py`, `tools/derive_audio.py`) |
| authored_sfx_monsters | 40 | gen_a3_audio.py | animal and foley recordings pitched and layered (derived) | R2: done (P7e, `tools/fetch_audio.py`, `tools/derive_audio.py`) |
| authored_sfx_impacts | 29 | gen_a3_audio.py | Freesound CC0 impacts, metal, concrete | R2: done (P7e, `tools/fetch_audio.py`, `tools/derive_audio.py`) |
| authored_sfx_destruction | 24 | gen_a3_audio.py | Freesound CC0 collapse, glass, debris | R2: done (P7e, `tools/fetch_audio.py`, `tools/derive_audio.py`) |
| authored_sfx_mech | 16 | gen_a3_audio.py | servo, hydraulic, engine recordings | R2: done (P7e, `tools/fetch_audio.py`, `tools/derive_audio.py`) |
| authored_sfx_cockpit | 15 | gen_a3_audio.py | switch, alarm, cockpit foley | R2: done (P7e, `tools/fetch_audio.py`, `tools/derive_audio.py`) |
| authored_sfx_ui | 3 | gen_a3_audio.py | Kenney UI audio (CC0) | R2: done (P7e, `tools/fetch_audio.py`, `tools/derive_audio.py`) |
| authored_radio_comms | 3 | gen_a10_audio.py | radio squelch recordings (CC0) | R2: done (P7e, `tools/fetch_audio.py`, `tools/derive_audio.py`) |
| authored_ambience_beds | 9 | gen_a10_audio.py | Freesound CC0 city, wind, rain ambience | R2: done (P7e, `tools/fetch_audio.py`, `tools/derive_audio.py`) |
| authored_music_stems | 7 | gen_a10_audio.py | Incompetech (CC-BY) / FMA CC0 tracks | R2: done (P7e, `tools/fetch_audio.py`, `tools/derive_audio.py`) |
| authored_decal_library | 10 | gen_a2_textures.py (PIL) | ambientCG / Poly Haven decals; the blood splat replaced in P5d by the sourced `blood_set` | R3: done (P7b, `vfx_texture_set`) |
| authored_detail_and_glass | 4 | gen_a2_textures.py | ambientCG detail normals, glass dirt | R3: done (P7b, `vfx_texture_set`) |
| authored_windshield_maps | 5 | gen_a2_textures.py | ambientCG cracks, splatter, grime | R3: done (P7b, `vfx_texture_set`) |
| authored_trim_industrial | 3 | gen_a2_textures.py | ambientCG trim sheets | R3: done (P7b, `vfx_texture_set`) |
| authored_vfx_flipbooks | 13 | gen_a8_vfx.py | Unity Labs' filmed fire and smoke (CC0), Keith333's flame photographs (CC-BY), Kenney's sparks; the blood mist replaced in P5d by OpenGameArt blood sprites (`blood_set`) | R3: done (P7b, `vfx_texture_set`) |
| authored_hud_overlays | 6 | (deleted) | Kenney UI pack frames, game-icons (CC-BY) | R4: done (P4a, `kenney_hud_art`; icons by `tools/fetch_icons.py`, `game_icons_cc_by`) |
| authored_cockpit_kits | 6 | gen_cockpits.py (bpy) | kitbashed real sci-fi interior pieces | R5: done (P7d, `cockpit_kit`) |
| authored_mech_modules | 12 | gen_mech_assets.py (bpy) | Quaternius / Kenney mech and robot parts, kitbashed | R5: done (P7d, `mech_kit`: UNIT 666 and Poly Haven machinery) |
| authored_weapon_kit | 14 | gen_mech_assets.py | Quaternius sci-fi weapons, scaled | R5: done (P7d, `mech_kit`) |
| authored_enemy_chassis | 11 | gen_mech_assets.py | kitbashed real mech parts | R6: done (P7d: enemies are the real chassis, `mech_chassis`) |
| authored_city_modular | 13 | gen_city_kit.py (bpy) | Kenney City Kit / Quaternius buildings (CC0) | R7: done (P7c, `city_kit`: Poly Haven modular facades) |
| authored_industrial_hazards | 5 | gen_city_kit.py | Kenney / Quaternius industrial props | R7: done (P7c, `city_kit`) |
| authored_vehicles_props | 9 | gen_city_kit.py | Kenney Car Kit, City Kit props | R7: car and lamp done (P7c, `city_kit`); support craft done (P7d, `support_kit`), the unused truck, wreck and barrier deleted; tree R8 |
| authored_biome_kits | 12 | gen_biome_kits.py (bpy) | Quaternius nature packs, Poly Haven rocks | R8: done (P7f, `tools/fetch_nature.py`) |
| authored_monster_parts | 15 | gen_monster_parts.py (bpy) | replaced in P5c: four kaiju derived from OpenGameArt sculpts (CC-BY), the parts and their generator deleted | R7: done (P5c) |
| authored_monster_skins | 9 | gen_a7_monster_skins.py (PIL) | ambientCG / Poly Haven organic sets | R7: done (P5 Q2, `tools/fetch_organic.py`) |

Sourced and kept: 23 entries, 75 files (Poly Haven PBR sets and HDRIs,
Google Fonts OFL, game-icons CC-BY).

## 3. Plan

- R1 (policy): small-gap caps, compromise log, release builds refuse a
  placeholder slot; `has_asset` already treats generated as bound for dev.
- R2 to R9 replace by category in the order above; each lowers the allowlist
  and flips slots to `real` with sourced or derived manifest entries.
- Freesound and Sketchfab need API keys saved as network secrets on the
  environment (not in chat); everything else (Poly Haven, ambientCG, Kenney,
  Quaternius, OpenGameArt, Incompetech) downloads without one.
- R10: the allowlist is empty, `generated` count is 0, the generator scripts
  move out of the shipping path.
