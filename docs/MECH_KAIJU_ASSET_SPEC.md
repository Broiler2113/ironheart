# ASSET PASS SPEC: Replacing Placeholders with Real Assets

Companion to `MECH_KAIJU_SPEC_V2.md` (the "v2 spec"). Working title: **IRONHEART**.
Audience: **Claude Code**, working in the existing Godot project.

---

## 1. Purpose, Scope, and Decisions

**Goal:** replace every procedural placeholder (primitive meshes, flat/procedural materials, generated audio) from the v2 build with real textures, models, and audio, **without breaking gameplay**, and keep the result visually and sonically cohesive.

**Decisions already made by the project owner:**
1. **Sources: free libraries only (CC0 / CC-BY).** No paid packs, no AI-generated assets, no commissioned art, no assets ripped from other games.
2. **Style: a mix of "realistic and gritty" and "retro-futuristic industrial."** See section 3.
3. **Release: personal project only.** Even so, track licenses properly and avoid restrictive licenses so the option to share or release later is not lost (section 4).

**Precondition:** v2 milestones through M11 (vertical slice) should be complete before starting A2 and later. Milestone A0 and A1 can begin at any time.

**Out of scope:** new gameplay features, voice acting (see 9.5), commissioned or AI-generated content.

---

## 2. Reality Check and Strategy

Free libraries cover some categories very well and others poorly. Plan accordingly and **never block progress on a missing asset**.

| Category | Free-library coverage | Strategy |
|---|---|---|
| PBR surface textures, HDRIs, decals | Excellent | Use directly |
| General SFX, ambience, UI sounds | Good | Use directly, layer for weight |
| Music | Moderate | Use CC0/CC-BY tracks, edit into layers |
| Nature (trees, rocks, plants) | Good | Use directly, process for LOD/variants |
| City/industrial modular buildings and props | Good for generic kits, weak for destruction-ready grids | Kitbash plus adapt to the cell grid (section 8.3) |
| Vehicles, aircraft | Moderate | Use directly, simplify |
| Sci-fi hard-surface parts | Moderate | **Kitbash** into mech modules |
| Giant mech parts, cockpit, weapons for slots | Poor | **Kitbash + Blender script generation** |
| Monsters with modular, severable parts | Poor | **Procedural meshes with real materials**, plus real detail pieces |
| Voice acting | Very poor | Use radio-blip comms (9.5) |

**Four approaches, in order of preference per asset:**
1. **Direct use:** take a library asset, import and normalise it.
2. **Kitbash:** combine several library parts into one asset (hard-surface sci-fi pieces, pipes, panels, greebles).
3. **Scripted generation:** a Blender Python (`bpy`) generator creates consistent hard-surface modules (panels, bevels, panel lines, rivets, weapon bodies) from parameters, then real PBR materials and trim sheets are applied. Requires Blender (free) installed; check availability in A0. If Blender is unavailable, use Godot-side procedural meshes (the v2 generators) with real materials.
4. **Procedural with real materials:** keep v2 procedural geometry (monster bodies, terrain, buildings) and replace only textures, materials, and detail meshes.

Every content slot must always be satisfiable by **a fallback**: the v2 placeholder. The game must stay playable at every commit.

---

## 3. Art Direction Bible

Claude Code must encode these rules into the material library, lighting presets, and UI theme in A1. Where something is ambiguous, prefer rules over personal taste.

**Overall mood:** "used future." Heavy, worn, believable machines in a recognisable world, with a retro-industrial technology look.

**Realistic and gritty (world, lighting, monsters)**
- Physically based materials, filmic tonemapping, desaturated environments with warm and cold contrast.
- Dusk, haze, smoke, dust, rain, and fog as default atmosphere; hard sun only in clear daytime.
- Monsters: believable biology (scales, chitin, hide, muscle, bone), wet and scarred, never cartoonish.
- Damage everywhere: scorching, cracks, grime, rust, soot.

**Retro-futuristic industrial (mech, cockpit, UI, supports)**
- Chunky, riveted, boxy-to-rounded forms; exposed hydraulics, cables, pipes, hazard stripes, stencilled numbering, panel lines.
- **Cockpit:** analog gauges, toggle and guarded switches, levers, CRT monitors with phosphor glow and scanlines, incandescent warning lights, paper-tape or printed labels. Looks like 1980s to 1990s industrial and aerospace design, scaled up.
- **HUD and screens:** monochrome phosphor aesthetic (amber primary, green secondary, red for danger, cyan for friendly/support), vector-line graphics, scanlines, bloom, slight flicker, glitch on damage.
- **Typography:** monospaced or technical sans fonts (SIL OFL licensed only, see 4.2), all caps for HUD.
- Support vehicles and aircraft: practical military-industrial look consistent with the mech.

**Palette (starting point; store as `data/art/palette.tres`)**
- Mech paint: olive drab, rust orange, dull yellow, off-white, with stencilled black/white markings.
- World: concrete greys, brick browns, muted greens; biome accents (snow white, ash grey, desert ochre, volcanic red).
- UI: amber (#FFB000-like), phosphor green, danger red, support cyan on near-black.
- Emissive accents are reserved for: UI, warning lights, weapon heat glow, fire, monster weak points.

**Sound direction:** diesel, hydraulic, and analog electronic character. Heavy low-end for footsteps and impacts. Analog synth stabs, drones, and pulsing industrial percussion for music. Metallic servo whines, relay clacks, and tape-like radio static for the cockpit. Monster sounds are organic and large, pitched down and layered.

---

## 4. Licensing Policy and Asset Manifest

### 4.1 Allowed and disallowed licenses
| Tier | Licenses | Use |
|---|---|---|
| 1 (preferred) | CC0, Public Domain, Poly Haven / ambientCG style CC0 terms | Use freely |
| 2 (allowed) | CC-BY (2.0/3.0/4.0), SIL OFL (fonts), Pixabay License, other explicit permissive licenses | Allowed; **attribution recorded and shown in credits** |
| 3 (blocked by default) | CC-BY-NC, CC-BY-ND, CC-BY-SA, GPL-style asset licenses, "editorial use only," unclear or missing licenses, anything marked "no modification" | Do not use. A config flag `allow_noncommercial` (default **false**) can enable CC-NC for personal use, but its use must be logged in `docs/DEVIATIONS.md` |

Do not scrape sites in violation of their terms, do not use assets from commercial games, and do not use AI-generated assets.

### 4.2 Fonts and icons
Fonts: SIL OFL only (Google Fonts has many; monospaced and technical families suit the retro HUD). Icons: CC0 icon packs or CC-BY icon sets with attribution.

### 4.3 Manifest (`assets/ASSET_MANIFEST.json`)
Every asset file (or pack) used by the game has an entry:
`id`, `name`, `type` (model/texture/audio/font/icon/hdri), `source_name`, `source_url`, `author`, `license`, `license_url`, `date_downloaded`, `sha256`, `local_paths[]`, `modifications` (text), `used_in_slots[]`.
- `tools/gen_credits.py` generates `CREDITS.md` and an in-game credits screen from the manifest, grouping CC-BY entries with required attribution text.
- **Tests:** (1) every file under `assets/` (excluding `_inbox`, `_source`) is covered by a manifest entry; (2) no entry has a Tier 3 license (unless the NC flag is on); (3) every entry has `source_url` and `license_url`; (4) credits file is up to date with the manifest.

### 4.4 License verification
Automatic checking is not fully reliable. Process: when ingesting a pack, Claude Code reads the pack's license text/page, proposes the manifest entry, and **flags any doubt for human confirmation** in `assets/REVIEW_QUEUE.md`. Items in the review queue are not used in shipping slots until approved.

---

## 5. Technical Standards

### 5.1 Formats and folders
```
assets/
  _inbox/        # human drops downloaded zips here
  _source/       # untouched originals, read-only, kept for provenance (Git LFS)
  models/ {mech, cockpit, weapons, monsters, city, industrial, nature, vehicles, props, support}/
  textures/ {materials, decals, vfx, ui, skies}/
  audio/ {sfx, ambience, music, ui}/
  ui/ {fonts, icons}/
  ASSET_MANIFEST.json
```
- Models: **glTF 2.0 (.glb)** preferred; convert FBX/OBJ with Blender if needed.
- Textures: PNG/EXR/JPG sources; imported with VRAM compression and mipmaps (normal maps flagged as normal; roughness/metal/AO packed as ORM where possible).
- Audio: SFX as WAV (16-bit, 44.1 kHz, mono for 3D sources, stereo for UI/ambience beds); music/long ambience as OGG Vorbis (stereo).
- **Git LFS** for binary assets. The project must document repository size expectations in `README.md`.

### 5.2 Scale, pivots, orientation
- **1 unit = 1 m.** Library assets are usually human-scale; the mech is about 30 m tall. Rescale on import using per-asset scale factors recorded in the manifest or a `.import_meta` sidecar.
- Pivot at the logical attachment point (weapons at mount, building cells at corner or centre as the cell grid requires). Forward axis -Z, up +Y (Godot convention).
- All cell-grid building pieces conform to the grid defined in 8.3.

### 5.3 Texel density and large-scale surfaces
Assets designed for human scale look blurry when scaled 15x for mech use. Solutions required:
- Use **trim sheets** and **tileable PBR materials** with world/object-space **triplanar** mapping for large surfaces.
- Add a **detail normal/albedo layer** at a second, higher frequency (Godot `detail_*` slots) to avoid blur.
- Macro-variation (noise-based colour/roughness breakup) to prevent visible tiling.
- Target texel densities: cockpit interior **about 1,024 px per metre** (hero close-ups), mech weapons in view about 512 px/m, buildings about 128 to 256 px/m, terrain tiles 1 to 2 px per cm up close with detail layers, far LODs lower.

### 5.4 Budgets (per asset, LOD0 triangles)
| Asset | LOD0 tris | Notes |
|---|---|---|
| Cockpit interior (total) | up to 300k | hero; includes panels and screens |
| Arm weapon in first-person view | 30 to 60k | seen constantly |
| Shoulder/back module | 10 to 30k | peripheral in cockpit, hero in hangar preview |
| Mech full chassis (hangar view) | up to 400k | LODs for distance not needed in first person except hangar |
| Monster (assembled) | 400k to 800k | LODs required (3 levels) |
| Building cell piece | 500 to 2k | MultiMesh instanced, thousands on screen |
| Tree | 5 to 10k | plus billboard impostor beyond 300 m |
| Vehicle | 5 to 20k | |
| Prop | up to 2k | |
Use Godot's import-time mesh LOD generation, plus manual LODs for hero assets, plus impostors/HLOD for far city blocks (v2 12.4).

### 5.5 Collision and gameplay hooks
- Separate simplified collision (convex hulls or primitives). Use Godot import naming hints on collision nodes (such as `-col`/`-convcol`) or generate with the import post-processor. Never use render meshes as collision for dynamic objects.
- Required named nodes per asset type: see 7.3.

### 5.6 Material budget
Shared master materials and texture atlases to reduce draw calls and VRAM. Target: **no more than about 40 unique materials visible in a typical city view**; MultiMesh batches share one material per kit.

---

## 6. Visual Unification Pipeline (prevents a "Frankenstein" look)

Assets from different authors will clash unless forced into one look. Implement in A1 and A2:

1. **Master materials** (`StandardMaterial3D`/`ShaderMaterial` set): `MasterMetalPainted`, `MasterMetalBare`, `MasterConcrete`, `MasterBrick`, `MasterAsphalt`, `MasterGlass`, `MasterRubber`, `MasterOrganic` (monster skin), etc. An **import post-processor** re-maps imported materials onto these, preserving albedo/normal/ORM maps but allowing tint, roughness remap, and wear parameters.
2. **Wear/grime layer:** a shared shader function adds world/object-space triplanar dirt, edge wear (from vertex colour AO/curvature where available, or normal-derived), rust streaks, soot, and water stains, controlled by a few per-material parameters and by the **damage-mark system** from v2 section 14.
3. **Palette discipline:** per-material albedo tint ranges from `palette.tres`; desaturation controls by biome/weather.
4. **Decal library:** stencilled numbers/letters, hazard stripes, warning labels, scratches, scorch marks, rust patches, bullet holes, cracks. Used for mech paint, props, and buildings.
5. **Global grading:** one colour-grading LUT and tonemap setup per time-of-day/weather, defined in `data/art/grading/`.
6. **Lighting standards:** HDRIs from Poly Haven for ambient/sky variations (dawn, day, dusk, night, overcast, storm), plus the v2 weather system's fog and particle parameters.
7. **Look-dev scenes:** `scenes/lookdev/` with neutral lighting, a 1.8 m human reference and a 30 m mech reference, a grey/chrome ball, and a colour chart, so each new asset can be checked for scale, exposure, and clash.

---

## 7. Replacement Architecture

### 7.1 Content slot registry
Introduce `data/content_slots.tres` (or JSON): a registry mapping every **slot id** (e.g. `weapon.hand_cannon.mesh`, `sfx.rotary_fire`, `tex.terrain.snow`, `monster.part.head.01`) to a resource path, with:
- `status`: `placeholder` or `real`,
- `fallback_path` (the v2 placeholder),
- `manifest_ids[]`.
Game code requests assets **only through slot ids** (via `ContentRegistry.get(slot_id)`), so replacing an asset is a data change. Loading falls back to the placeholder if the real asset is missing, with a logged warning (and a test failure in CI mode).

### 7.2 Coverage report
`tools/asset_coverage.gd` prints a table: slots total / real / placeholder per category, plus a list of slots still on placeholders, ordered by priority. The report is regenerated at each milestone.

### 7.3 Required structure per asset type
- **Mech module scene:** root `Node3D`; `Visual` (mesh, LODs); `Collision` (optional hit volumes mapped to component hitboxes); `Socket_Mount` (attach point); `MuzzlePoint` nodes for weapons; `HeatGlow` (mesh surface or emissive mask for heat feedback); `EffectPoints` (steam vents, sparks). Weight/power/heat values stay in `ModuleDef` data, **not** in scenes.
- **Cockpit scene:** `Camera_Eye` position, `Glass` surface (windshield shader target), `Panel_*` nodes with `PanelControl` hotspots (v2 7.3), screen quads for SubViewports, `Light_*` nodes for warning states.
- **Monster part scene:** `Visual`, `Collision`/hitboxes, `Joint_Attach` and `Joint_Child_*` sockets, `WeakPoint_*` markers, `Wound_*` anchors, `Stump` variant mesh for severing, `DamageMaskUV` (UV set or object-space marks supported, see 8.2).
- **City cell piece:** one of wall, window wall, door wall, floor slab, pillar, corner, roof edge, in intact and damaged variants (8.3).
- **Vehicle/support scenes:** `Visual`, `Collision`, `Destroyed` variant, `EffectPoints`.

### 7.4 Import post-processor
`tools/import_post.gd` (an `EditorScenePostImport` script) applies: scale factor, pivot fix, material remap to master materials, LOD and collision generation per naming hints, sockets creation from empties named `SOCKET_*`, and registration in the manifest. Runs automatically on `.glb` import under `assets/models/`.

---

## 8. Asset Requirements by Category

Counts: **VS** = vertical-slice target (enough to replace placeholders for one city mission), **Full** = complete game per v2 content targets.

### 8.1 Mech, cockpit, and modules
- **Cockpit interior (hero):** window frame with struts, seat and harness, main console, side panels, overhead panel, floor and bulkheads, swinging charm, cables/pipes. Panel controls: toggle switches, guarded flip switches, levers, big overdrive switch, buttons, analog gauges, CRT monitors, warning lamps, wiper switch, breaker bank, extinguisher handle, reload lever. Materials: worn painted metal, rubber grips, glass. Variants per torso module (at least 3 layouts for Full).
- **Armor plates for the damage-mark system:** v2 14 requires **tessellated plate meshes** (even topology, enough vertices for vertex displacement) or normal-map-only dents. Provide a `tessellated` variant for each plate type generated at import (Blender subdivision or a Godot mesh tool).
- **Mech modules (visual meshes per slot):**
  - Arms: all weapon bases in v2 9.4 (VS: 12; Full: 40+), plus shields and melee arms; two-handed weapons as dual-socket assets.
  - Shoulders, back, torso/reactor variants, legs (all 8), head/sensors (all 8), utility: per v2 9.5.
  - Rarity can affect **visual variants** (paint, glow, wear) via material parameters, not unique meshes.
- **Chassis frame** for hangar view and cinematic reflections (the exterior is rarely seen in play; see priority note in section 13).

### 8.2 Monsters
The v2 generator assembles monsters from parts and uses procedural animation, and severing needs separable parts. Therefore **prefer segmented rigid parts over skinned meshes**.
- **Tier 1 (works with the existing generator, replaces textures first):** procedural body geometry plus real organic materials (scales, chitin, hide, rock-skin, bone, wet flesh), wound and emissive masks, normal-map detail, real **detail meshes** (teeth, claws, horns, spines, plates, eyes) placed by the generator.
- **Tier 2 (replace part geometry where good assets exist):** heads, jaws, claws, tails, back plates, legs from libraries (or sculpted/generated in Blender via script), cut into severable segments with stump variants.
- **Skinned library monsters** may be used only if they can be split into parts or serve as reference; do not depend on their baked animations.
- **Needs:** at least 3 body plans (biped, quadruped, serpentine) for VS/Full; flyer and hive later. At least 6 head variants, 6 arm/claw variants, 4 tail variants, 4 back-plate variants, 4 leg variants for Full (half for VS).
- **Materials:** 6+ skin materials (scaled, armoured, hide, chitin, rock, bone-plated) with colour variants driven by biome and ability (acid = green tint, fire = ember, electric = cyan) via material params.
- **Wound shader inputs:** wound mask, flesh reveal, glowing fluid, blood wetness. Reuse the v2 damage-mark system.

### 8.3 City and industrial (destruction-compatible)
- **Cell grid standard:** define in v2 data (default **4 m wide x 4 m deep x 3.5 m high** cell). All wall/floor/pillar pieces must fit this grid exactly. If library kits use other sizes, **rescale or re-author** to the grid (non-uniform scale only on flat panels; document in the manifest).
- **Modular pieces (intact + damaged variants):** wall, window wall (3 styles), door wall, balcony, floor slab, pillar, corner, roof edge, parapet, stair/elevator core; materials: concrete, brick, glass curtain wall, steel, prefab panels. Damage stage visuals: cracked, exposed rebar, skeletal (v2 13.1).
- **Roof props:** AC units, water tanks, antennas, helipads, billboards, solar panels.
- **Interiors (visible when walls break):** floors, ceiling tiles, desks, shelves, pipes (a small reusable set instanced by MultiMesh).
- **Industrial:** factories, storage tanks, silos, pipes and pipe racks, cranes, smokestacks, rail yards, containers, gas station, substation, refinery towers, pump stations (these are also utility-graph nodes: add `GraphNode` markers).
- **Suburbs:** houses (4+ styles), fences, garages, sheds, trees, mailboxes.
- **Roads:** asphalt, sidewalk, intersection and elevated highway pieces, road markings (decals), barriers, lamp posts, traffic lights, signs, billboards.
- **Vehicles (ambient and support):** cars (6 variants), trucks, buses, tanks, missile trucks, helicopters, jets, drones, supply planes, fire-fighting aircraft, convoy vehicles; each with a destroyed variant.
- **Civilians:** low-poly crowd agents (4 to 6 variants) for evacuation scenes.
- VS: city kit sufficient for downtown + suburbs + industrial in one map. Full: all biome kits (below).

### 8.4 Nature and biome kits
Per biome (see v2 12.2): terrain materials (splat sets), vegetation, rocks, structures, sky/HDRI, weather particles.
- **Terrain material sets:** grass, dirt, mud, rock, cliff, snow, ice, sand, ash, lava rock, asphalt/concrete; each triplanar PBR with height blending.
- **Trees:** per biome (temperate broadleaf and conifer for forest; pines for mountains/tundra; dead/burned variants; snow-covered variants; jungle/swamp trees; desert scrub). 3 LODs plus impostor billboard.
- **Rocks/cliff kit:** modular cliffs, boulders, scree.
- **Water:** river/lake shader with flow normal maps (no ocean).
- **Special:** volcano vents/lava flow materials, dam structure kit, mining town, oil derricks/pipelines, village houses, barns, bridges.
- **Skies:** HDRI set per time of day and weather state; procedural cloud layers for storms.

### 8.5 VFX textures and sprites
Flipbook atlases (2K, 8x8): smoke (light/dark/oily), fire (small/large), explosion (fireball, shockwave ring), dust cloud, sparks, steam, muzzle flashes (several types), acid splash, electric arcs, lightning bolts, debris chips. Decals: blood splats (several), blood pool, acid burn, scorch, craters, cracks, bullet holes, footprints (snow/mud/dust). Particles: rain, rain streaks, snow, ash, sand, embers. Cockpit/glass: crack patterns (multiple), blood and acid splatter masks, dirt, rain-drop normals, frost, scratches, lens dirt, CRT scanline, phosphor glow, noise textures. Shockwave distortion normal maps. All in `assets/textures/vfx/` with per-effect slot ids used by `VfxManager`.

### 8.6 UI, HUD, icons, fonts
- **HUD kit** in retro phosphor style: reticles, brackets, compass, bars, warning glyphs, radar/map symbols. Prefer **vector-style drawing in shaders and Godot `Control`/`CanvasItem` draw calls** (no heavy textures), styled by a theme resource.
- **Fonts:** 2 to 3 OFL fonts (monospaced HUD, technical heading, readable body).
- **Icons:** modules, supports, relics, weapon types, damage types, weather, biome nodes, node-map icons (CC0 packs or CC-BY with attribution). Rarity frames and colours.
- **Menu and hangar backdrops:** hangar scene (kitbashed from industrial props), briefing room, node-map table, shop counter, repair bay.
- **Cursor, loading screen, logo:** simple, in the retro-industrial style (logo can be type-based).

---

## 9. Audio Specification

### 9.1 Audio manager changes
Extend `audio_manager.gd` so each named event maps to a **list of streams** using `AudioStreamRandomizer` (random choice, pitch/volume variation). Frequent sounds need **at least 3 variants**; rare ones at least 1. Provide per-event bus, base volume, attenuation distance, and cooldown (to prevent stacking spam). Voice-count caps per bus (about 48 total on Medium; configurable).

### 9.2 Standards
- Normalise: SFX peaks around -3 dBFS and loudness-consistent within a category; music about -18 LUFS integrated; ambience beds about -24 LUFS.
- Short SFX: no leading silence; tails trimmed; loops seamless with verified loop points (test).
- Cockpit vs External buses with the v2 muffling rules; glass damage lessens the low-pass.
- **Layered design for weight:** big sounds are built from layers (sub thump + body + detail + tail) assembled in the audio manager or pre-mixed once.

### 9.3 SFX inventory (VS | Full variants)
| Category | Contents |
|---|---|
| Mech movement | footsteps by surface (concrete, dirt, snow, mud, metal, rubble), servo and hydraulic whines, boost, jump jets, slide, air slam, landing, heavy turn creaks |
| Weapons | each family: autocannon, rotary/minigun (spin-up/loop/down), rifles, coilgun, sniper, hand cannon, shotguns, grenade/rocket launch and detonations, flak, mortar, mines, plasma (charge/fire/impact), flamethrower (loop), acid sprayer, melee (buzzsaw loop, chain blade, cleaver, fist, pile bunker, hammer), harpoon, welder, shield up/hit/break, missile launch/flight/impact |
| Impacts | metal, concrete, glass, brick, wood, dirt, flesh, bone, armor plate hit, weak-point hit, armor break, plate rip-off |
| Destruction | building crack/groan, collapse (small/large), debris chunk impacts by size, glass shatter, rebar twist, dust whoosh, explosions (small/large/chain), gas fire whoosh, bridge/highway collapse, avalanche, dam break, flood rush |
| Monster | per body plan: idle growl, roar (several), attack screams, footsteps (huge), tail drag, spit, hiss, pain, limb-sever crack and wet splat, collapse thud, death throes, ability sounds (acid, electric hum, fire breath, burrow rumble, screech) |
| Cockpit | switch clicks, guarded-cover flips, lever pulls, button presses, relay clacks, gauge ticks, alarms (proximity, heat, lock-on, damage, reactor), warning beeps, CRT hum and static, glass cracks, wiper squeak, extinguisher, breaker trip/reset, system power-up/down, overdrive spool, heat-vent steam |
| Support | aircraft flybys (jet, helicopter), bomb whistles and blasts, artillery thumps, drone buzz, tank fire, missile truck launches, orbital laser charge and beam, harpoon cable twang, supply drop |
| Environment | wind (low/medium/high speed), rain (light/heavy; hull and ground), thunder (near/far), fire loops, snow wind, blizzard, sandstorm, ash hiss, lava bubbling, sirens, distant explosions, industrial hum, forest ambience, village ambience, night insects (where applicable) |
| UI | menu navigation, confirm/cancel, shop buy/sell/reroll/lock, rarity reveal stingers, node-map clicks, mission start/complete, payout counter ticks |

### 9.4 Music
Source CC0/CC-BY tracks in analogue-synth, dark ambient, industrial, and tense orchestral-electronic styles. Required: **menu/hangar/shop theme(s)**, **node-map theme**, **mission layers** (ambient, tension, combat, intense/boss stems or crossfade-able tracks of matching tempo/key), **apex boss track(s)**, victory and defeat stingers. If stems are unavailable, the audio manager crossfades between tracks tied to the intensity levels from v2 (phase and threat). Track attributions go into the manifest.

### 9.5 Comms and voice
No free voice-acting library will fit. Use **text subtitles with procedurally generated radio blips** (short pitched blips per character, plus static bursts), styled as retro radio. The system is built so recorded voice lines can be added later by slot id. Do not use text-to-speech or AI voice.

### 9.6 Weapons audio and gameplay sync
Audio events are triggered by gameplay signals (v2 event bus) only; no gameplay code depends on audio length. Telegraph cues for monster attacks (v2 11.3 requires distinct audio and visual cues) must be **clearly distinguishable**; add a test that each attack primitive's `telegraph_cue` resolves to a real audio slot.

---

## 10. Tooling and Automated Tests

| Tool | Function |
|---|---|
| `tools/ingest.py` | takes zips from `assets/_inbox/`, extracts to `_source/`, scans for license files, proposes manifest entries, adds uncertain ones to `REVIEW_QUEUE.md` |
| `tools/normalize_models.py` (Blender, headless) | converts to glb, applies scale, pivots, merges duplicates, generates tessellated armor variants |
| `tools/gen_modules.py` (Blender, headless) | the `bpy` hard-surface generator for mech modules and cockpit props |
| `tools/normalize_audio.py` | trims, normalises, converts, writes loop-point metadata |
| `tools/gen_credits.py` | credits from manifest |
| `tools/asset_coverage.gd` | coverage report |
| `tools/contact_sheets.gd` | headless renders turntables and contact sheets (see 11) |
| `tools/check_assets.sh` | runs all asset validations; part of `tools/check.sh` |

**Automated tests (asset QA):**
- Manifest completeness and license policy (4.3).
- Every slot id resolves to an existing file; `status: real` slots have manifest entries.
- Scale/pivot sanity: bounding boxes within expected ranges per asset type; origin at expected place.
- Triangle counts within budgets (5.4) and LODs present where required.
- Texture sizes and compression within budgets; normal maps flagged correctly.
- Required node names present per asset type (7.3); sockets exist.
- Cell-grid pieces fit the grid within tolerance.
- Audio: peak levels, loudness windows, loop continuity, minimum variants per frequent event, no clipping.
- Telegraph cues map to real audio and VFX slots.
- No code references `time_scale` (v2 exclusion still enforced).
- Gore setting Off still suppresses gore assets (decals, wounds, stump visuals use the safe variants).
- Performance smoke test: the vertical-slice map with real assets meets v2 budgets and the memory budgets in section 12.

---

## 11. Human-in-the-Loop Review

Claude Code cannot judge visual or audio quality reliably, so build review into the process:
1. **Contact sheets and turntables:** the tool renders each new asset in the look-dev scene (with scale references) to `assets/_review/` as images; the human approves or rejects.
2. **Audio review list:** a generated `audio_review.md` listing each new sound with a playable preview scene (`scenes/lookdev/audio_test.tscn`) where the human can trigger each event.
3. **Approval states** in the manifest: `proposed` -> `approved` -> `shipping`. Only `approved` assets can be marked `real` in the registry for release builds. Rejected assets are replaced by the next candidate or fall back.
4. **Scale walk-through scene:** one scene lets the human walk the mech through each kit to eyeball scale and clash.

---

## 12. Performance and Memory Budgets for Real Assets

- **VRAM (textures + meshes):** at most about **2.5 GB on Medium** (6 GB GPUs) and **4.5 GB on High**; measure in the performance test and record in `docs/TUNING.md`.
- **Texture streaming/size tiers:** a quality setting that downsizes texture mip levels on Low/Medium (via import presets or runtime mip bias).
- **Audio memory:** streamed music; SFX preloaded in grouped banks per biome/mission to avoid hitches.
- **Draw calls/materials:** per v2 section 18 and 5.6.
- **Load times:** a mission loads in under about 15 seconds on a typical SSD; use background loading.
- **Repository size:** keep `_source` in Git LFS; document expected size; prune unused assets with a tool (`tools/prune_unused.py`) that checks the slot registry.

---

## 13. Milestones and Acceptance Criteria

Priority logic: **materials and audio first** (cheap, huge perceived upgrade), then the **cockpit and arm weapons** (always on screen; the mech exterior is rarely seen in first person except in the hangar), then the **city**, then **monsters**, then VFX and biomes.

**A0. Asset infrastructure.** Folder structure, Git LFS, manifest + credits tools, ingest tool, license tests, `ContentRegistry` and slot registry (all v2 placeholders registered as slots), coverage report, import post-processor skeleton, look-dev scenes, asset test scripts; check Blender availability and record it. *Accept:* `tools/check_assets.sh` passes with zero real assets; coverage report shows 100% placeholder; game runs unchanged.

**A1. Art direction lock.** `palette.tres`, master materials, wear/grime shader, grading LUT presets, font and UI theme, style test scene using a handful of real materials and one HDRI. *Accept:* look-dev screenshots generated; human approves the look before bulk replacement.

**A2. Materials, textures, decals.** Terrain and surface PBR library, trim sheets, decal library, windshield textures, HDRI set, detail-texture layers; replace all flat materials in the vertical-slice map. *Accept:* texture budgets and tests pass; scale/tiling check scene approved; frame time within budget.

**A3. Audio core.** Ingest and normalise SFX for mech movement, weapons (VS set), impacts, destruction, cockpit, UI; update audio manager with variant lists, cooldowns, voice caps; basic mix. *Accept:* audio tests pass; every VS event has real audio; review list approved.

**A4. Cockpit and HUD.** Cockpit interior and panel controls (kitbash and/or `bpy` generator), CRT-style HUD and screens, fonts and icons, windshield assets. *Accept:* required nodes/hotspots present; panel controls still work with hotkey mirrors (v2 tests pass); screens styled; budgets met.

**A5. Mech modules.** Replace arm weapons (VS 12), shoulders, back, legs, head, torso, utility visuals; tessellated armor plates for damage marks; heat glow; hangar preview. *Accept:* each module scene passes structure tests; muzzle/sockets verified by scenario; module swap in hangar updates visuals correctly.

**A6. City and industrial kit.** Grid-compliant modular pieces with damage variants, roof props, interiors, industrial, suburbs, roads, vehicles, civilians, utility-graph markers. *Accept:* grid fit tests; destruction scenario (v2 M6) passes with real pieces; draw calls and materials within budgets; stage visuals (cracked/rebar/skeletal) present.

**A7. Monsters.** Tier 1 materials and detail meshes for all three body plans; Tier 2 part replacements where assets allow; severing stumps; wound shader assets; monster audio. *Accept:* generator validity tests unchanged; severing works with real parts; monster LODs and budgets pass; human approves silhouettes at three size classes.

**A8. VFX assets.** Flipbooks, decals, particles, glass effects, shockwave distortion. *Accept:* each VFX slot real; gore Off test passes; particle/decal caps unaffected; performance within budget.

**A9. Biome kits and weather visuals.** Forest and Mountains first (terrain sets, trees, rocks, villages), then Tundra, Volcanic, Desert oil fields, Swamp/Jungle, Dam/Canyon; sky set; weather particles and surface wetness/snow cover. *Accept per biome:* coverage 100% for that biome; generation tests pass; performance within budget; human approval of look-dev.

**A10. Music, ambience, comms.** Music set and adaptive layering, environment beds, thunder/rain/wind, monster voices, support sounds, radio-blip comms. *Accept:* music transitions without gaps (test), ambience matches weather states, loudness tests pass.

**A11. Lighting, post, and optimisation.** Look-dev pass per biome/weather/time of day, tonemap and exposure tuning, texture and mesh LOD tuning, impostors/HLOD, load-time and VRAM measurements, prune unused assets. *Accept:* v2 performance budgets and section 12 budgets met on Medium and High; no missing-asset warnings in a 30-minute soak.

**A12. Final audit and credits.** Full license audit, credits screen, README asset section, coverage report at 100% real (or documented intentional placeholders), regression run of all v2 and asset tests. *Accept:* all tests pass; credits correct; deviations documented.

---

## 14. Risks and Mitigations

| Risk | Mitigation |
|---|---|
| Free assets look inconsistent | Master materials, grading, palette discipline, decals, human review (section 6, 11) |
| Missing mech/monster assets | Kitbash, `bpy` generator, procedural geometry with real materials; always keep fallbacks |
| Scale mismatch (human-scale assets on a 30 m mech) | Triplanar/detail textures, trim sheets, per-asset scale factors, look-dev scenes |
| Skinned animated monsters conflict with severing and procedural animation | Segmented rigid parts, Tier 1/Tier 2 approach (8.2) |
| Destruction needs grid-compliant kits | Cell grid standard (8.3), rescale or re-author pieces, tests |
| License mistakes | Manifest, tests, review queue, human confirmation, no unclear licenses |
| Repo and VRAM bloat | LFS, budgets, texture tiers, pruning tool |
| Claude Code cannot see or hear the result | Contact sheets, audio review scenes, approval states, human sign-off at A1, A4, A7, A9 |
| Claude Code environment may lack internet access | `_inbox` workflow: the human downloads packs, Claude Code ingests locally |

---

## 15. Assumptions and Definition of Done

**Assumptions** (log changes in `docs/DEVIATIONS.md`):
1. Blender (free) may be installed for scripted model work; if not, procedural Godot geometry plus real materials is the fallback.
2. The human downloads or approves large pack downloads and confirms licenses flagged in the review queue.
3. Voice acting is not part of this pass.
4. Gameplay values stay in data; no asset determines balance.
5. Mech exterior detail beyond the arms, shoulders, hangar, and shop preview is lower priority because the game is first person.

**Definition of done**
- Every content slot is `real` and `approved`, or intentionally left as a documented placeholder.
- `tools/check.sh` and `tools/check_assets.sh` pass, including license, budget, grid, audio, and coverage tests.
- A 30-minute soak with real assets shows no missing-asset warnings and meets performance and memory budgets.
- Credits screen and `CREDITS.md` are accurate and generated from the manifest.
- The v2 exclusions remain intact (no slow motion, no collateral penalty, no coastal maps, no monster-part items, removed weapons stay removed).

---

## Appendix A: Candidate Source Types (verify licenses at download time)

| Need | Where to look | Notes |
|---|---|---|
| PBR textures, HDRIs, some models | Poly Haven, ambientCG | CC0 |
| Stylised/modular kits, UI, icons, some audio | Kenney | CC0 |
| Low-poly models, nature, sci-fi, monsters | Quaternius | CC0 |
| Community models | Sketchfab (filter CC0/CC-BY), OpenGameArt, BlenderKit free tier | Check each item's license individually; avoid NC/ND/SA |
| Space/industrial reference models | NASA and similar public-domain repositories | Public domain; useful for retro-tech kitbashing |
| SFX | Freesound (filter CC0/CC-BY), OpenGameArt, Kenney audio, Pixabay audio, free sound-design bundles that allow game use | Check each file's license; avoid NC |
| Music | Incompetech, Free Music Archive, OpenGameArt, Pixabay music | CC-BY needs attribution; verify per track |
| Fonts | Google Fonts / other SIL OFL sources | OFL only |
| Icons | Game-Icons.net (CC-BY), Kenney icon packs (CC0) | Attribution for CC-BY |
Availability and terms change; Claude Code must read the license on the download page at ingestion time and record it.

## Appendix B: Search Keywords by Need
Cockpit: "sci-fi console", "control panel", "toggle switch", "analog gauge", "CRT monitor", "industrial lever", "hazard stripes". Mech: "mech", "robot arm", "hydraulic piston", "sci-fi weapon", "cannon", "armor plate", "greeble", "sci-fi panels", "pipes". City: "modular building", "city kit", "industrial", "factory", "storage tank", "billboard", "road kit". Monsters: "creature", "kaiju", "dragon head", "claws", "teeth", "spikes", "chitin texture", "scales texture", "flesh texture". Nature: "pine", "birch", "dead tree", "cliff", "rock kit", "snow", "volcano". Audio: "servo", "hydraulic", "heavy footstep", "metal impact", "explosion", "building collapse", "rubble", "monster roar", "growl", "relay click", "toggle switch", "alarm", "radio static", "industrial ambience".

## Appendix C: Naming Conventions
`category_name_variant_lod` (e.g. `wpn_handcannon_a_lod0.glb`). Slot ids use dotted paths (`weapon.hand_cannon.mesh`). Empties: `SOCKET_*`, `MUZZLE_*`, `WEAKPOINT_*`, `FX_*`, `PANEL_*`. Collision hints via Godot import suffixes or post-processor tags. Texture suffixes: `_albedo`, `_normal`, `_orm`, `_emissive`, `_height`.
