# SPEC v2.9 ADDENDUM: Physical Blood System and Progressive Blast Damage

Working title: **IRONHEART**.
Audience: **Claude Code**, working in the existing project.

This addendum extends `MECH_KAIJU_SPEC_V2.md` (v2), the asset spec, and addenda v2.1 to v2.8. **Where it conflicts with them, this document wins.** All earlier exclusions remain: no slow motion or hit-stop, no collateral damage penalty, no coastal maps, no monster-part items or drops, **no enemy health shown or spoken anywhere** (bleeding intensity and wound state are visible only physically, never as bars, numbers, or percentages), no casualty display or mention, no flat overlay HUD during missions, removed weapons stay removed, no small enemies, free CC0/CC-BY assets only, no procedural *art* or audio (v2.4; SAM speech excepted), and the **persistence rule: nothing physical, no decal, and no mark is ever deleted during a mission** (v2.3 section 5).

---

## 0. Problem, Decisions, and Scope

**Problem (owner):** blood currently looks like **premade blobs**. The owner wants blood that **comes out of the kaiju physically, sprays over the ground and buildings, and stays there**, and that can also **spray all over the mech's front window**. The owner also wants parts of the kaiju to be **blown off bit by bit by explosions**, not whole limbs instantly.

**Decisions from the project owner:**
| Topic | Decision |
|---|---|
| Blood | **Physically simulated**, not premade blobs; sprays ground, buildings, other surfaces, and the **mech's front window**; **persists** |
| Sources | **Kaiju and other organic enemy parts** (not Seraphs, machines, vehicles, crowds, or traffic) |
| Blast damage | **Bit by bit** removal of **surface layers only: skin/armor and flesh** (no bone, no organs, no cavities from blasts) |
| Under load | The blood system **reduces drip and pooling simulation detail first** |
| Realism | Realistic red blood (v2.2), gore settings Off/Reduced/Full |

**Interpretation note ("procedural"):** the owner's word "procedurally" for blast damage means **runtime-driven by simulation**. Under v2.4, simulation output (physics, fluids, cell removal) is allowed; the **art stays real**: monster meshes, flesh/skin textures, and chunk geometry are **derived** from real assets. Blood *shapes* are produced by the simulation and shader code (not authored sprites); only utility noise and real droplet/normal textures are used as shader inputs.

---

## 1. Overrides and Interactions

| Earlier spec | Change |
|---|---|
| v2.2 3.3 to 3.6 (blood effect types, decal splatter, wound layers) and v2.3 8 (spray profiles) | Replaced by the physical pipeline here. `SprayProfile` content (arcs, fans, ribbons, curtains, storms) becomes **parcel emission profiles** (section 2.4). |
| v2.2 3.10 (Reduced gore: no persistent decals) | **Override:** Reduced keeps persistence (nothing is deleted) but with lower volume and detail (section 3.8). |
| v2.3 5.6 (stain layers) | Extended: ground stain layer gets thickness/age channels and physical splat painting; adds facade tiles and a coarse volume (section 4). |
| v2.5 2.2 (glass state map) | Blood channel becomes a **droplet/film simulation** on glass (section 5). |
| v2.2 3.6 / 3.7 (layered wounds, severing) | Wounds from non-explosive hits stay as damage marks; **explosive chunking uses the surface cell shell** (section 6). **Severing remains governed by the existing joint/bone rules** and is never caused by surface chunking alone. |
| v2.7 roster | Organic parts of biomech enemies (for example the Flesh-Forge Colossus's tissue) bleed; Seraph crystal and machine parts do not. |
| v2.3 2.4 governor | For the blood system: **drip/pooling simulation detail first**, then droplet count and spray range, then surface paint resolution; persistence never (section 7.3). |
| v2.8 persistence/destruction | Blood marks on building modules and rubble persist with the building state (ChunkDelta). |

---

## 2. Physical Blood: Supply, Emission, and Ballistics

### 2.1 Pipeline overview
`Wound -> blood parcels -> ballistic prediction -> GPU droplets (visual) + splat events (paint) -> surface deposition -> flow, pooling, drips -> aging -> persistence`, plus a **glass path** (section 5).

### 2.2 Blood supply model (`BloodModel`, organic enemies only)
- Each organic enemy has a total **blood volume** scaled by body mass (default 1.2% of mass; giant monsters hold thousands of litres), **vessel zones** per part (pressure, flow capacity), and a **wound registry**: each wound has location, area, layer depth, and the vessel zone it connects to.
- **Flow rate** per wound = f(vessel pressure x wound area x flow capacity), with **pulses** (heartbeat-like, 1 to 2 Hz, decaying in amplitude over time), **clotting** (flow decays over time), and boosts from new damage.
- Volume is tracked internally for realism (bleeding stops when depleted). **It is never displayed.** Bleeding intensity is visible only as physical blood.
- Corpses keep bleeding for a duration, pooling on the ground.

### 2.3 Parcels
A **parcel** represents many droplets: `{volume, position, velocity, droplet_size_distribution, viscosity, age, source_wound, seed}`. Emission types (data in `BloodEmissionProfile.tres`, replacing `SprayProfile`):
| Type | Description |
|---|---|
| **Jet** | high-pressure coherent stream from a vessel; breaks into droplets after a breakup distance |
| **Burst** | radial fan from a blast or chunk detachment (section 6) |
| **Gush** | large-area sheets from big wounds and stumps |
| **Seep** | slow ooze that runs down the skin |
| **Mist** | fine aerosol from high-energy impacts |
| **Slug** | very large blobs from huge wounds on Large/Colossal monsters |
- **Scale rule:** droplet sizes scale with monster size (`scale_factor` by size class) so sprays from a 60 m monster look appropriately huge (centimetre droplets, metre-scale slugs).
- Droplet size distribution: log-normal per profile; mass (volume) is conserved across splitting.

### 2.4 Ballistics
Gravity, size-dependent **drag**, **wind** (weather, v2 12.3), jet **breakup** (a coherent jet splits into sub-parcels after a distance proportional to jet speed and radius; sub-parcel count budgeted), and **inherited velocity** from explosions and the body's motion. Everything uses the seeded `fx` stream for determinism.

### 2.5 Predict at emission, verify at impact (hybrid architecture)
To keep CPU cost low on the mid-range target:
1. **At emission,** the CPU computes each parcel's trajectory in **piecewise segments** (for example 8 to 16 steps) with **real ray/sphere casts** against current world geometry (destroyed buildings, rubble heightfield, vehicles, terrain, monsters, enemy mechs, and the player's mech glass regions in mech-local space). This yields a predicted **impact point, normal, time, and surface material**.
2. **GPU droplets** (`GPUParticles3D` with trails) are spawned with the **same initial velocity, gravity, drag, and seed** and a **lifetime equal to the predicted impact time**, so visuals match the physics. Droplets vanish at impact and spawn short splash sub-particles.
3. **At the predicted impact time,** a **validation cast** (one short ray) checks that the surface is still there (geometry may have collapsed or moved); if not, the parcel is re-resolved with a final cast. The result is a **`SplatEvent`**.
4. **Moving targets (the mech's glass):** impact is tested analytically in mech-local space at the impact time (section 5).
- **Budgets:** emission-time prediction at most 0.6 ms CPU average (2 ms spikes, time-sliced via the `WorkScheduler`); at most 1,500 parcel segment casts per frame at Medium; parcel queue is never dropped (spawn is spread across frames; v2.3 persistence philosophy).

### 2.6 Splat events
`SplatEvent {position, normal, impact_velocity, volume, droplet_size, material_id, surface_tier, time, seed}`. Events are batched and resolved on the GPU (section 3).

---

## 3. Surface Deposition (No Premade Blobs)

### 3.1 Physics-driven footprints
A **footprint shader function** (shader code, simulation output) computes each splat's shape from physics:
- **Ellipse eccentricity** from impact angle (more elongated at grazing angles, with a tail along the velocity direction).
- **Spread radius** from droplet size and impact speed (a Weber-number-style relation tuned by `BloodSurfaceResponse`).
- **Satellite droplets and radial spikes** at high speed; **crown-like rims** for big slugs; edge breakup using utility noise (allowed as modulation only).
- **Thickness** deposited = volume / area, accumulated additively and clamped by a **surface saturation** per material.
No authored splat sprites or premade blob textures are used for deposition (lint, section 9).

### 3.2 Surface tiers
| Tier | Surfaces | Storage and painting |
|---|---|---|
| **A: Ground** | terrain, roads, sidewalks, rubble heightfield (v2.3 5.3) | chunk **stain layer** (2D top-down, 512x512 per 256 m chunk, 1024 in the near ring) with channels **thickness, age, wetness/flow direction**; painted by batched compute |
| **B: Building facades and large static structures** | facade modules (v2.8), walls, tanks, bridges | **per-module stain tiles** in a `Texture2DArray` (default 64x64 per module face, 32 on Low, 128 on High), indexed via instance custom data; painted by splat compute; vertical flow simulated on the tile; persisted in `ChunkDelta` |
| **C: Everything else** (rubble pieces, debris, vehicles, props, interior contents) | arbitrary geometry | **coarse world-space blood volume** (sparse bricks of 8x8x8 voxels at 0.5 m) sampled by master materials with edge-breakup noise, plus a per-object `blood_amount` instance parameter for debris/wrecks |
| **D: Mechs and monsters** | player mech exterior (arms, barrels), enemies, corpses | object-space **wetness and blood maps** through the damage-mark system (v2.2/v2.5) |
| **E: Glass** | the player's windshield and side windows | glass droplet/film simulation (section 5) |
Master materials (v2.4 6.1) gain one blood sampling function that blends all tiers consistently.

### 3.3 Shading
Blood is **lit, never emissive**: **thickness-based absorption** (thin = translucent orange-red, thick = dark red-black), **wet specular** that fades with age, wet darkening of the underlying surface, **height/normal bumps** from thickness for pools and drips, and **rough dried flakes** at high age. Surface response (`BloodSurfaceResponse` per material): concrete and brick absorb and stain (low gloss), glass and metal stay glossy and run, wood absorbs moderately, asphalt darkens, cloth/organic soak.

### 3.4 Runoff, drips, and pooling (first to scale down under load)
- **Vertical surfaces:** thickness advects downward under gravity with viscosity (compute on the stain tiles), forming **rivulets** that merge; from lower edges, blood **drips**: small parcels fall to the surfaces below (sub-parcels, budgeted).
- **Ground:** thickness flows downhill along the terrain/rubble heightfield (shallow-flow compute), **pools** in low points, and spreads slowly (limited by viscosity and surface absorption); **meniscus** edges on pools.
- **LOD:** near field simulated at 15 to 30 Hz at full resolution; mid field at lower resolution and rate; far field frozen (static) until the player returns.
- **Under load:** this simulation detail (resolution, update rate, distance) is the **first thing the performance governor reduces** (section 7.3). Marks already painted always remain.

### 3.5 Aging and drying
Colour ramps from fresh (bright, glossy) to dark brown; gloss decays; thickness reduces through absorption and drying to a **stable residual stain that remains permanently**. Rain thins and streaks blood (runs, pinker tint) but **does not remove it**. All data lives in the age channel and `BloodSurfaceResponse`.

### 3.6 Persistence (never deleted)
- Ground stain layers, facade tiles, volume bricks, object blood amounts, and corpse pools are saved in `ChunkDelta` (v2.3 5.5), compressed on unload, restored identically on reload (hash-tested). There is **no recycling** of blood data. Memory budgets: stain layers 256 MB (v2.3), facade tiles at most 64 MB near-field, volume at most 48 MB; adaptive resolution is allowed, deleting marks is not.
- Far-field data is retained in compressed form; flows far away stay frozen until streamed back in.

### 3.7 Sources and scope
Only **organic** sources bleed: kaiju and other organic enemy parts. **Seraphs, machines, vehicles, crowds, and traffic never produce blood** (enforced by emitter registration lint). Enemy mechs and biomech metal parts use the same pipeline with **oil/coolant fluid profiles** (dark oil, coolant) where specified in `FluidProfile.tres`, optional.

### 3.8 Gore settings
- **Off:** no blood emission, no flesh-colour fluid, no chunk flesh detail (neutral sparks/dust, clean breaks); armour cells can still chip (section 6).
- **Reduced:** about half parcel volume and droplet counts, no jets over 20 m, no storms/curtains, **flow simulation off (stains are static)**; persistence still applies to everything that is deposited.
- **Full:** everything.

---

## 4. Blood on Buildings, Ground, and Objects: Behaviour Requirements

- Sprays that hit buildings must **leave marks at the right height and direction**, with splatter radiating from the impact and streaks running down under gravity.
- Heavy sprays from big monsters cover **city blocks**: a Large or Colossal monster's gush can reach tens of metres.
- Blood **flows into streets and pools** against kerbs and rubble; it **stains rubble and debris** as it settles; it coats **vehicles and wrecks**.
- **Collapsing buildings** keep their stains on the debris pieces (debris records inherit `blood_amount` and object-space tiles where available).
- Marks must be **consistent when the destroyed state changes** (a stained wall that later collapses leaves stained fragments, v2.8).

---

## 5. Blood on the Mech's Windshield

### 5.1 Impacts
Parcels whose predicted path reaches the mech are tested against the **glass regions** in **mech-local space at the impact time**, accounting for the relative velocity of the mech and the droplet (forward motion increases impact speed and smears streaks sideways). Impacts on the front pane, side panes, and exposed exterior parts (arms, barrels) are all handled.

### 5.2 Glass droplet and film simulation (extends v2.5 2.2)
The blood channels of the `GlassStateMap` become a compact simulation:
- **Droplets** deposit as small lenses with thickness; droplets **coalesce** when they touch; once large enough they **run** under gravity and airflow, leaving streaks; heavy hits form **films/sheets** that slide.
- **Airflow:** the mech's speed pushes droplets and streaks outward and upward (direction from velocity); hover/jump jets add turbulence.
- **Optics:** blood film reduces transmittance and tints the view red; droplets refract (existing refraction pass, v2.5 2.5); light scatters through thin blood; the projected HUD is **not obscured** but receives a slight tint at most (v2.5 readability rule).
- **Wipers, washer, defrost (v2.5 2.3):** a dry wiper **smears** fresh blood into streaks; **dried blood** (high age) needs the washer; wipers dry-smearing aged blood leave **residue streaks**; washer fluid clears film and softens dried flakes. Defrost does not clear blood.
- **Scale and drama:** big events (severing, blood storms, massive blasts at close range) can coat the whole windshield; intensity scales with parcel volume; no artificial cap beyond the **playability cap** (`max_world_obscuration` 0.65 from v2.5 applies to non-crack conditions).
- **Persistence:** blood marks on the glass stay until washed or wiped clear; dried blood stays until the washer is used; residual stains remain until repair (consistent with v2.5 persistence of glass condition).
- **Budget:** glass blood simulation at most 0.4 ms GPU at Medium (inside the v2.5 glass carve-out).

### 5.3 Mech exterior
Visible arms, barrels, and cockpit frame parts receive object-space blood and wetness (tier D), with run-off and drying. Cleaning happens only through repair/cosmetic rules, not deletion; the marks may be **chipped** by damage marks (v2.6 tally interplay unchanged).

---

## 6. Progressive Blast Damage ("Chunking")

### 6.1 Principles
1. **Explosions strip the surface bit by bit.** Skin/armour and then flesh are removed in chunks near the blast. Whole limbs never vanish instantly.
2. **Surface layers only (owner decision):** layers are **L0 skin/armour** and **L1 flesh**. Below L1 there is a **deep tissue floor** (a closed inner mesh, shown as dark, veined muscle). **Blasts never expose bone or organs and never carve cavities.**
3. **Severing is separate and unchanged:** limbs separate only through the existing joint/bone part rules (v2.2 3.7 and v2.7 part rules). Chunking never severs a limb by itself and never removes the deep tissue floor.
4. **Persistent:** removed cells stay removed; chunks become persistent debris records; wounds keep bleeding per section 2.

### 6.2 Surface cell shell
Each organic part has a **`SurfaceShell`** made of **cells** derived from the real monster mesh by `tools/shell_cells.py` (Blender headless; Godot-side fallback tool; outputs are `derived` per v2.4):
- **Outer shell cells (L0)** and **flesh shell cells (L1)** under them, plus the **deep tissue floor mesh**.
- Cell size scales with monster size: about **0.4 to 2.5 m** across, giving roughly **3,000 to 12,000 cells per monster** at LOD0 (coarser sets at far LODs).
- Cells are **irregular, jagged pieces** (not boxes): a validator limits near-box shapes to 10% and checks coverage (no gaps larger than tolerance).
- Each cell has: `layer`, `toughness` (armour plates tougher than skin; flesh softer), `adjacency` (neighbour ids), `vessel_zone`, `material_id`, and a **chunk mesh** (the piece that flies off) with inner faces textured from real flesh/armour cross-section materials.
- **Rendering:** the outer and flesh shells are skinned meshes; a per-cell **visibility bitmask texture** drives a shader **discard/hide** of removed cells (cheap), exposing the next layer; the chunk is spawned as a pooled rigid mesh. No runtime mesh boolean operations.

### 6.3 Explosion damage resolution
For each explosion with energy `E`, radius `R`, and position:
- Compute per-cell damage by **distance falloff**, **facing** (cell normal vs blast direction), and **armour multipliers**; accumulate damage per cell.
- A cell is removed when its damage exceeds its toughness. **Neighbour weakening:** removing a cell reduces neighbours' toughness slightly, so wounds **expand irregularly**.
- **Chunks:** connected removed cells form chunks of **1 to 6 cells** (variable sizes), launched outward from the blast with spin, velocity from `E` and distance; they carry **blood trails** and become persistent debris (v2.3) with flesh/armour surfaces and blood on them.
- **Bit-by-bit caps (data in `BlastChunkingConfig.tres`):** per explosion tier maximum removed cells: T1 up to 12, T2 up to 60, T3 up to 250; per-part per-second cap; and a **surface floor per part** (default: blasts alone can strip at most 70% of a part's outer cells, 60% of its flesh cells), so surfaces erode progressively instead of vanishing.
- **Triggers:** explosive damage and other high-energy impacts (monster-building collisions, falling buildings, very heavy melee); other weapons add normal damage marks and wounds (v2.2) and may chip single cells only at a minimum energy threshold (`chip_min_energy`, default above heavy rounds). Tunable.

### 6.4 Consequences
- **Armor value drops** on stripped areas (flesh takes more damage from subsequent hits), producing visible weaknesses without any health display; event banners may fire (`ARMOR_STRIPPED`, `FLESH_EXPOSED`; v2.1 1.5 condition events, no numbers).
- **Bleeding:** each exposed flesh patch becomes a wound in the `BloodModel` with flow based on exposed area and vessel zone; chunk detachment triggers a **burst** emission.
- **Behaviour:** stagger/poise effects per v2 11.4; AI reactions optional (monsters may favour the wounded side).
- **Applicability:** kaiju and other organic enemy parts. For armoured/biomech parts, outer **metal plate cells** may strip (metal chunks, sparks) while any organic cells beneath bleed. **Seraph crystal** keeps its shatter system (v2.7); enemy mechs keep their component/plate-off system.

### 6.5 Persistence and performance
- Cell states are saved in the monster's mission state and `ChunkDelta`; chunks follow the debris lifecycle (active, frozen, baked, woken; v2.3 5) and **never delete**.
- Explosion processing is time-sliced via the `WorkScheduler`; chunk spawning is queued (never dropped); active body caps apply (v2.3 2.3, v2.8 10 for huge events).
- Shader cost: one bitmask texture fetch per fragment on enemy materials; cell data update through partial texture uploads (batched).
- Budgets: cell removal and chunk spawn at most 0.5 ms CPU average (2 ms spikes), at most 0.3 ms GPU for the shell shading.

---

## 7. Performance Policy and Governor

### 7.1 Budgets (Medium, v2.3 reference machine)
| Item | Budget |
|---|---|
| Emission and prediction (CPU) | 0.6 ms avg, 2 ms spike |
| Splat painting (compute, up to 4,096 splats per frame) | 0.3 ms GPU |
| Flow/drips/pooling simulation (compute) | 0.5 ms GPU (adaptive) |
| GPU droplets and trails | 0.8 ms (up to 60k droplets at peak, 15k sustained) |
| Glass blood simulation | 0.4 ms GPU (inside the v2.5 carve-out) |
| Blood sampling overhead in master materials | 0.4 ms GPU |
| Surface shell shading and cell updates | 0.3 ms GPU, 0.5 ms CPU |
| Memory | stain 256 MB, facade tiles 64 MB, volume 48 MB, corpses/debris per v2.3 |

### 7.2 Quality tiers
Tiers scale tile resolution (32/64/128), flow update rates, droplet multipliers, and volume brick budgets (`tiers.tres`). Low: no jets over 20 m, static stains (no flow), coarse volume.

### 7.3 Governor order for blood
When the GPU/CPU budget is tight, scale down in this order (first to last), with hysteresis:
1. **Drip and pooling simulation detail** (resolution, update rate, distance; far field frozen).
2. **Droplet count and spray range** (visual droplets, sub-parcel splitting, mist).
3. **Surface paint resolution** (tile and stain resolution for new splats).
**Never reduced:** persistence of marks, parcel emission correctness (mass conservation), chunk removal state, glass blood presence. Order is data (`BloodGovernorSteps.tres`) and unit-tested. Interaction with the glass governor ladder (v2.5 9.2) and destruction dip policy (v2.8 10) is documented in `docs/PERF_REPORT.md`.

---

## 8. Data Model Additions

`BloodModel`, `VesselZone`, `Wound` (extended), `BloodEmissionProfile`, `Parcel`, `SplatEvent`, `BloodSurfaceResponse`, `FluidProfile`, `StainTile`/`FacadeStainArray`, `BloodVolumeBrick`, `SurfaceShell`, `ShellCell`, `BlastChunkingConfig`, `BloodGovernorSteps`. `ChunkDelta` gains stain tiles, volume bricks, object blood amounts; monster mission state gains cell bitmasks and wound registries.

---

## 9. Assets (v2.4 compliant) and Tools

- **Real assets:** flesh, fat, muscle, skin, scale, and armour cross-section textures (inner faces of chunks), droplet normal maps for glass, wetness masks, utility noise textures (modulation only), small chunk detail meshes where useful, real audio.
- **Derived:** surface cell shells and chunk meshes cut from real monster meshes (`tools/shell_cells.py`), with provenance `derived` and the source ids.
- **Audio (real):** wet impacts, tearing flesh, armour cracking, blood spray and splatter by surface, drips, squelching pools, chunk impacts, glass splatter, wipers smearing blood.
- **Tools:** `tools/shell_cells.py`, `tools/validate_shell.py` (coverage, irregularity, adjacency, watertight chunks), the capture tool (v2.2), and a **Blood Lab** dev scene (`scenes/dev/blood_lab.tscn`): pick a wound type and surface, fire parcels, view mass-balance and timing metrics, test the glass.
- **No premade blob textures** are used as splat art. A lint rejects any splat painting path that references authored splat/blob sprites.

---

## 10. Tests

**Blood:**
1. **Mass balance:** emitted volume = airborne + deposited + pooled + dripping (tolerance 1%), under splitting, flow, and drying.
2. **Ballistics:** predicted impact point/time matches stepped simulation within tolerance; GPU droplet lifetime equals predicted impact time; determinism by seed.
3. **Footprint physics:** ellipse eccentricity vs impact angle, spread vs speed/size, satellite droplet thresholds.
4. **Flow:** thickness flows downhill, pools at minima, drips spawn from lower edges, viscosity effects, rain streaks without removal.
5. **Aging:** colour/gloss ramps; dried residual remains non-zero forever.
6. **Persistence:** destroy, stream out, return: stain/tile/volume hashes identical; blood on collapsed building fragments; corpse pools persist; lint that blood data is never freed or recycled.
7. **Scope lint:** only organic emitters exist; none on Seraphs, machines, vehicles, crowds, traffic.
8. **Gore settings:** Off emits none; Reduced halves volume and disables flow; Full all.
9. **Glass:** parcels aimed at a moving mech hit the glass at the expected rates; droplets coalesce and run; wiper smears fresh blood and leaves residue on aged blood; washer clears; HUD remains readable; obscuration cap respected.
10. **Governor:** order, hysteresis, no deletion, budgets in perf scenarios.
11. **Provenance:** no authored splat sprites for deposition, utility noise only; v2.4 lints; no `time_scale`.
12. **No enemy health display:** audit that bleeding intensity is not exposed to any UI widget, hologram, comms, or tally.

**Blast damage:**
1. **Surface only:** no cell below L1 exists in damage logic; the deep tissue floor is never removed; bone/organ layers are absent from blast code (test).
2. **Bit by bit:** per-explosion caps, per-part per-second caps, and surface floors enforced; cumulative blasts progress steadily.
3. **Limbs:** 30 blasts on a limb do not sever it unless the existing joint/bone rules are triggered separately (test).
4. **Chunks:** variable sizes (1 to 6 cells), outward velocities, spin, blood trails, persistence as debris, irregular shapes validator.
5. **Armour value** decreases on stripped areas; events fire; no numbers shown.
6. **Determinism** by seed; time-slicing and queue behaviour; performance scenarios (`perf_blast_chunking`, `perf_blood_storm`, `perf_corpse_pool`, `perf_glass_blood`).

---

## 11. Milestones and Acceptance Criteria

Prefix **B**. Dependencies: v2.2 Q3 (gore core), v2.3 S2 to S3 (bulk architecture, persistence), v2.4 R-series, v2.5 G1 to G2 (glass care and optics), v2.8 D1 (module representation). Human review gates at B2, B4, B5, B7.

**B0. Audit and Blood Lab.** Capture the current blood (frames), document why it reads as blobs, build the Blood Lab and mass-balance harness. *Accept:* audit and lab running; baseline numbers.

**B1. Supply, parcels, prediction, droplets.** `BloodModel`, wound registry, emission profiles, parcel prediction with real casts, GPU droplets with matched lifetimes, splat events (no painting yet). *Accept:* tests 1, 2 pass; droplets visually match impacts; perf within budget.

**B2. Surface deposition.** Physics-driven footprint shader, ground stain layer upgrade, facade tiles, coarse volume, shading, material responses. *Accept:* tests 3, 5, 6 (partial), 8 pass; no premade blob lint; **human gate** on look.

**B3. Flow, drips, pooling, aging, governor ladder.** Runoff, rivulets, drips, pooling, aging and drying, rain behaviour, flow LOD, `BloodGovernorSteps`. *Accept:* tests 4, 10 pass; `perf_blood_storm` within budget; flow detail is the first thing to scale.

**B4. Mech glass blood.** Impact tests in mech space, droplet/film simulation, airflow, wiper/washer interplay, mech exterior coating. *Accept:* test 9 passes; `perf_glass_blood` within budget; **human gate**.

**B5. Surface cell shell and blast chunking.** Shell tool, cell data, visibility bitmask shader, explosion resolution, caps and floors, chunk spawn, armour weakening, events. *Accept:* all blast tests pass; **human gate** on wounds and chunks.

**B6. Integration.** Wounds to blood emission, chunk bursts, organic roster entries, comms events (`ARMOR_STRIPPED`, `FLESH_EXPOSED`), impact feel (v2.1), persistence across streaming, corpses. *Accept:* integration scenarios and persistence tests pass; scope and no-health audits pass.

**B7. Performance and polish.** Budget tuning on the reference machine, governor order verification, gore setting passes, audio, soak. *Accept:* budgets met (manual report in `docs/PERF_REPORT.md`), 30-minute soak with heavy bleeding and blasts, all exclusions verified, **human gate** on final visuals.

---

## 12. Risks and Mitigations

| Risk | Mitigation |
|---|---|
| Per-surface blood painting is expensive or complex | Tiered surfaces, per-module tiles instead of per-pixel decals, coarse volume only for odd geometry, batched compute, adaptive resolution (never deletion) |
| Predict-at-emission mismatches moving geometry | Validation cast at impact, re-resolution, short flight times, mech glass handled analytically |
| Mass-conservation bugs create floods or nothing | Mass-balance tests and the Blood Lab |
| Chunking looks like boxes or removes too much | Irregular cells, caps and floors, neighbour weakening, validators, human gate |
| Flow simulation cost | LOD, frozen far field, scales down first by decision |
| Free monster meshes are hard to cut into good shells | Derived shell tool with validators; vertical-slice monsters first; coarser cells acceptable at distance |
| Visuals are subjective | Blood Lab, capture strips, human gates |

---

## 13. Assumptions and Definition of Done

**Assumptions** (log changes in `docs/DEVIATIONS.md`):
1. Vessel zones, pressures, and flow curves are starting values to tune by feel.
2. Blast chunking triggers are explosions and high-energy impacts by default; ordinary bullets do not remove cells.
3. Reduced gore keeps persistence (a change from v2.2) but disables flow and lowers volume.
4. Cell counts and sizes scale with monster size as listed; coarser LODs are used at distance.
5. Oil/coolant for mechs is optional and uses the same pipeline.

**Definition of done**
- Blood leaves organic enemies through simulated wounds and sprays as droplets that land on ground, buildings, rubble, vehicles, and the mech's glass, with shapes produced by the simulation, never premade blobs.
- Blood flows, drips, pools, darkens, and dries, and **stays on the map forever** (persistence tests pass); crowds, traffic, Seraphs, and machines never bleed.
- The windshield collects blood physically (coalescing droplets, streaks, films) and interacts with wipers and washer.
- Explosions remove the kaiju's skin/armour and flesh **bit by bit**, never exposing bone or organs, never severing limbs on their own; chunks fly, bleed, and persist.
- Under load, drip and pooling simulation detail is reduced first; persistence is never reduced.
- No enemy health is displayed; all earlier exclusions, budgets, and tests pass; assets are real or derived.
