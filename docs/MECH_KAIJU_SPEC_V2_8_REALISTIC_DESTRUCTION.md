# SPEC v2.8 ADDENDUM: Realistic Building Destruction

Working title: **IRONHEART**.
Audience: **Claude Code**, working in the existing project.

This addendum extends `MECH_KAIJU_SPEC_V2.md` (v2), the asset spec, and addenda v2.1 to v2.7. **Where it conflicts with them, this document wins.** All earlier exclusions remain: no slow motion or hit-stop, no collateral damage penalty, no coastal maps, no monster-part items or drops, no enemy health shown or spoken, no casualty display or mention, no flat overlay HUD during missions, removed weapons stay removed, no small enemies, free CC0/CC-BY assets only, no procedural art or audio (v2.4; SAM speech excepted), and the **persistence rule: nothing physical, no decal, and no mark is ever deleted during a mission** (v2.3 section 5).

---

## 0. Problem, Decisions, and Scope

**Problem (owner):** buildings currently break into **huge cubic chunks** and look goofy; **everything breaks the same way**.
**Root cause to verify in the audit:** the visual chunk unit is the **structural grid cell** (box-shaped pieces), and all buildings share one fracture behaviour.

**Decisions from the project owner:**
| Topic | Decision |
|---|---|
| Realism target | **Mix** of grounded and cinematic |
| Structures that matter | **All four:** skyscrapers (concrete and glass), houses (wood and brick), industrial (steel and tanks), bridges and highways |
| Small hits | **Both, with thresholds:** bullets chip and crack locally; big impacts break structure |
| Interiors | **Full interiors** (rooms, floors, furniture) visible when broken |
| Collapse speed | **Scaled to building size** (no slow motion) |
| Gameplay uses | **Cover erodes under fire**; **toppling buildings as weapons** |
| End state | **Depends on material and damage**; **debris and all decals stay on the map and are never deleted** |
| Performance | If the PC struggles, **allow brief frame dips on huge collapses** (destruction fidelity is protected first) |

**Scope:** the destruction representation, fracture, failure modes, local damage, interiors, toppling, cover erosion, ruin end states, effects coupling, and performance policy. Not a rewrite of unrelated systems.

---

## 1. Overrides and Interactions

| Earlier spec | Change |
|---|---|
| v2 13.1 / v2.3 6 (grid-of-cells buildings, box cell meshes, L0 chunks 4 to 8 m) | **The cell grid stays only as an invisible spatial/structural lattice.** It is never the visual chunk unit. Visuals use real facade, structure, and interior pieces and **irregular fracture meshes** (section 3). L0 chunk sizes shrink (section 3.4). |
| v2.3 6.1 to 6.3 (materials, load-path stress graph, hierarchical fracture) | Kept and extended: per-material **failure modes**, richer fracture sets, damage tiers, interiors (sections 4 to 7). |
| v2.3 2.1 ("1% low at least 40 FPS in peak events") | **Override:** during `HUGE` collapses, frame rate may dip to a **30 FPS floor for up to 3 seconds** (section 10). Elsewhere the 40 FPS 1% low still applies. |
| v2.3 2.3 (300 active bodies) | During `HUGE` collapses the active-body cap may rise to **500 for up to 3 seconds**. |
| v2.3 2.4 governor order | For destruction events, the governor does **not** reduce fracture detail, dust fidelity, or persistence first (section 10.3). |
| v2.1 4.5 (staged collapse timeline) | Stage durations now scale with building size (section 5.2). |
| v2.3 4.2 prop tiers | Cover objects gain erosion (section 8). |
| v2.4 (real assets only) | Fracture meshes are `derived` from real meshes; inner fracture surfaces use real textures; interior kits are real (section 11). |

---

## 2. Destruction Architecture: Separate Structure, Skin, and Interior

Each building is a composite of four layers with different breakage rules.

| Layer | Contents | Representation |
|---|---|---|
| **L-Skin** | glass panes, cladding, brick veneer, siding, roofing, signage | real facade modules (windows, panels, brick bays) assembled on the lattice; each module is individually damageable with pre-baked **damaged variants** and fracture sets |
| **L-Structure** | columns, beams, slabs, load-bearing walls, trusses, foundations | **structural element graph** (v2.3 6.2): elements have material, section, strength, damage, and failure modes; visuals from real structural pieces and fracture sets |
| **L-Interior** | floors, partitions, ceilings, stairs, furniture, equipment, MEP | **interior templates** assembled from real room modules (section 6) and instanced; revealed when skin or structure breaks |
| **L-Contents/Utilities** | gas, power, water, fuel, contents | utility graph triggers (v2.3 13.5), fires, explosions, flooding |

- The **lattice** (the old grid) is an internal spatial index and solver aid only. It must not appear as a visual unit; a lint test prohibits shipping building scenes that render lattice cells as box meshes.
- Buildings are generated from **real modules** (v2.4 6.8 allows randomised assembly from real pieces); archetypes live in `BuildingArchetype` v2 data (structure type, facade module set, interior template set, fracture sets, failure modes, ruin profile).
- **Persistence:** structure graph state, per-element damage, per-module damage marks (cracks, bullet holes, scorch), interior contents state, debris records, and stains are stored in `ChunkDelta` (v2.3 5.5) and survive streaming. Nothing is deleted.

---

## 3. Irregular, Material-Specific Fracture (fixing "cubic chunks")

### 3.1 Principles
1. **No box chunks.** Fracture pieces are irregular, jagged, tapered polyhedra with rough inner faces, not axis-aligned boxes.
2. **Many small, a few large:** chunk size follows a **heavy-tailed distribution** (lots of small pieces, fewer big ones), plus dust.
3. **Material-specific fracture styles** (3.3), so different materials look different.
4. **Hierarchical fracture:** pieces split further on impact (v2.3 6.3), with smaller sizes than before.
5. **Fracture is derived from real meshes** (v2.4 `derived`): cutting real building and structural meshes, with **inner faces textured from real material sets** (concrete aggregate, brick, wood grain, drywall, insulation).

### 3.2 Fracture bake pipeline
`tools/fracture_bake.py` (Blender headless, free) and a Godot-side fallback editor tool (if Blender is unavailable):
- Input: a real structural or facade mesh plus a `FractureStyle` (material, size parameters, seed).
- Output: a `FractureSet` resource: **fracture tree levels L0 to L3**, per-chunk convex collision hulls (at most 32 vertices each), inner-face material slots, attachment data (rebar, connection points), and metadata. Outputs are tagged `derived` in the manifest with source ids, seed, and tool version.
- Several variants per piece (at least 4) so repeated pieces do not look identical; runtime picks a variant by seeded hash.

### 3.3 Fracture styles by material
| Material | Fracture style | Visual signatures |
|---|---|---|
| **Reinforced concrete** | irregular 3D Voronoi with noise-perturbed jagged boundaries; slabs break into large polygonal plates with **rebar protruding**; columns shear along diagonal cones and **spall** their cover concrete | exposed rebar and wire, rough aggregate faces, dust |
| **Brick/masonry** | breaks along mortar lines into **clumps** of bricks (2 to 40 bricks) plus loose bricks; walls peel in sheets or fail at corners | brick patterns, mortar dust, stair-step edges |
| **Wood frame** | long splinters and planks along the grain, torn joints, shingle fields | splinters, nails, exposed studs, burns well |
| **Glass** | radial and concentric crack webs, then **shard fields**; sheets pop out of frames | glints, small shards, bent frames |
| **Steel** | **bending and tearing**, not shattering: beams bend at hinge points, buckle, tear at connections; plates peel into petals | bent persistent segments, sparks, shear tears |
| **Tanks/pipes (thin shell)** | split along welds, petal tears, buckled panels | spills, fire, steam |
| **Asphalt/concrete decks** | slab cracking into polygonal plates with rebar | road markings on broken pieces |
| **Stone/rock** | blocky-but-irregular clasts | |
| **Drywall/partitions/ceilings** | sheet tears, crumpled pieces, dust, insulation fluff | |

### 3.4 Size and shape rules (validated by tests)
| Material | L0 max dimension | Typical median size | Notes |
|---|---|---|---|
| Concrete | 5 m (slab plates up to 8 m, thin and flat only) | 0.8 to 1.5 m | at least 60% of fracture mass in L1/L2 after the first impact |
| Brick | 3 m clumps | 0.3 to 1.0 m | |
| Wood | 4 m long members | 0.2 to 1.0 m | |
| Glass | 1.5 m sheets | 0.02 to 0.3 m shards | |
| Steel | member lengths follow real members (up to 12 m, bending, not rigid chunks) | | |
- **Irregularity metrics** (computed in `tools/validate_fracture.py`): at most **10%** of chunks may be "near-box" (oriented-bounding-box fill ratio above 0.85 and aligned within 5 degrees of an axis); minimum surface roughness (inner-face vertex density); aspect-ratio spread; at least 70% of concrete slab and column chunks carry rebar elements.
- **Collision:** each chunk uses a convex hull of at most 32 vertices (tested), so physics stays stable.

### 3.5 Dust and fine debris decouple the look from chunk shapes
Every break event spawns **fine debris** (gravel and pebbles as render-only L3 instances plus rubble-heightfield contribution, v2.3 5), **dust puffs**, spall and paint chips, glass glints, paper and insulation flutter. These are cheap and hide hard edges; they follow the v2.3 effect budgets.

---

## 4. Damage Tiers and Local Damage (small hits and big hits)

### 4.1 Tiers (`DamageTierDef.tres`, thresholds on impact energy per area)
| Tier | Sources | Effects |
|---|---|---|
| **T0 Micro** | bullets, small fragments, sparks | bullet-hole decals with depth, chips and spall particles, individual window panes cracking and popping, cladding dents, paint scorch; cumulative damage marks per module |
| **T1 Medium** | autocannon bursts, small explosions, melee | breaks facade modules, makes wall holes, shatters partitions, exposes interiors, localised rebar exposure |
| **T2 Heavy** | missiles, mech punches, monster claws, vehicle impacts | holes through walls, column damage, slab fractures; stress redistribution in the structural graph |
| **T3 Massive** | monster collisions, big explosions, falling buildings | structural failure, collapses, toppling |
- **Cumulative damage:** many T0 hits can eventually breach a module (fine-grained erosion), then escalate to T1 effects; damage accumulates per module and per structural element.
- **Crack propagation visuals:** real crack textures revealed by masks along stress lines before failure (stress web on glass, diagonal cracks on concrete); no procedural art (v2.4).
- **Decals:** bullet holes, cracks, scorch, soot are **persistent**: baked into per-module damage atlases or stain layers (v2.3 5.6), never recycled.

### 4.2 Hit resolution
Damage events carry energy, area, direction, damage type (kinetic, explosive, fire, acid, shock), and instigator. Resolution picks the module/element at the hit location, applies tier logic, and emits an `ImpactEvent` (v2.1 section 4) for feel.

---

## 5. Failure Modes ("everything breaks the same way" fix)

### 5.1 Failure mode library
`FailureMode` data defines a sequence of stages, visuals, debris types, dust amounts, audio, and interior behaviour per structure type. Each building archetype lists the modes it can enter based on damage location and magnitude.
| Structure | Failure modes and signatures |
|---|---|
| **Concrete high-rise (RC frame)** | spalling and exposed rebar -> column shear or buckling -> **progressive pancake collapse** (floors stack into each other, slabs layered with rebar) or tilt; facade glass cascades first; thick dust wave; leftover cores/stair towers sometimes stand |
| **Steel-frame tower** | beams **sag and bend**, connections pop, **top segment tilts and falls in sections** (hinge fractures), members stay **bent** (persistent skeleton); fire weakens steel over time |
| **Glass curtain wall** | stress webs -> sheets pop outward -> shard rain; frames twist and hang |
| **Brick/masonry house** | corner failure, **wall peel** (face shear), brick clumps tumble, gable collapse, chimney topples; partial walls remain |
| **Wood house** | wall racking and tilt, splintering, roof trusses **fold inward**, planks and shingles scatter, fire spread; ends as a splintered heap with framing |
| **Industrial steel/sheds** | portal-frame buckling, roof sheet peel and fly, gantry and pipe-rack folding, crane **topples** and bends at its jib |
| **Tanks/silos** | shell tears into petals, contents spill (fire, explosion, flood), buckling at the base |
| **Smokestacks/chimneys** | topple with **segmented fracture** mid-fall (sections break at weak joints), shedding rubble and bricks |
| **Bridges and elevated highways** | deck cracks and **sags**, span drops at a hinge, pier shear, cable snapping with whiplash on cable-stayed spans, guardrails twist, slabs with rebar fall as plates |
- Each mode has distinctive **dust colour and amount**, **sound set**, **debris mix**, and **visual stage timings**.
- **Mode selection** is driven by the structural solver (v2.3 6.2: load-path graph, progressive collapse, toppling), damage location (base vs mid vs top), damage type, and fire (heat weakens steel; flammable materials burn).
- **Failure signature test** (section 12) proves the modes differ measurably.

### 5.2 Collapse pacing scales with building size
No slow motion; durations are physically scaled:
`collapse_duration_s = clamp(1.5 + 0.12 * height_m, 2.0, 14.0)` for total collapses (examples: 20 m house about 3.9 s, 100 m tower about 13.5 s), with per-mode stage fractions (for example for RC high-rise: crack 8%, groan 12%, shed 15%, fall 55%, settle 10%). Partial failures use scaled-down durations. Durations are tunable per archetype and covered by tests (within +/-20%). v2.1 stage naming (crack, groan, shed, fall, dust pulse, settle) is retained.

### 5.3 Style: grounded plus cinematic
`DestructionStyle.tres` with a **cinematic bias** (default 0.35, range 0 to 1) that amplifies dust volume, debris velocity spread, camera shake, light flashes, and sound weight **without breaking physical plausibility** (mass, gravity, and energy stay consistent). Not exposed to players initially; used for tuning.

---

## 6. Full Interiors

### 6.1 Interior templates
- `InteriorTemplate` per building archetype and floor type: office floors, apartments, shops, warehouses, factory floors, houses (living room, bedroom, kitchen), parking levels, plant rooms. Assembled from **real room modules** (partitions, doors, ceilings, stairs, elevators) and real furniture/equipment kits; randomised arrangement allowed (v2.4: layout from real pieces).
- **Data first:** interiors exist as per-floor instance data (MultiMesh by room type), instantiated visually only when (a) a skin or structure breach exposes the floor or (b) the player is within the near ring (about 150 m) looking at an opening. Unexposed floors cost nothing.

### 6.2 Behaviour
- **Revealing:** when a facade module breaks, the floor behind it becomes visible with lit interiors (emergency lights, flickering, fires).
- **Contents react:** furniture and props are T1 crushable props (v2.3 4.2); they **fall out of breaches and through collapsing floors**, scatter, slide, and become debris records (persistent). Floors collapse onto the floors below (pancake) carrying contents.
- **Materials inside:** drywall, ceiling tiles, insulation, wiring, pipes, ducts, carpets: real textures; fracture sets for partitions and ceilings.
- **Utilities:** broken gas lines ignite; electrical panels spark; water pipes spray; elevator shafts act as chimneys for fire and dust.
- **Budgets:** at most 6 exposed floors rendered with full interiors per building at once and at most 150,000 interior triangles in view (Medium); lower LODs for distant floors; furniture instances capped by distance. The performance governor must not remove persistent contents; it may hide distant instances (distance culling, data retained).

---

## 7. Interaction with Existing Systems

- **Structural solver (v2.3 6.2):** extended with element types (column, beam, slab, wall, truss, cable, pier, shell), connection capacity, fire/heat weakening, plastic deformation for steel (bent members as persistent hinged segments), and failure-mode selection.
- **Hierarchical fracture (v2.3 6.3):** uses the new `FractureSet` trees (L0 to L3); L2/L3 render-only pieces feed the rubble heightfield.
- **Persistence (v2.3 5):** all pieces become debris records and follow the lifecycle (active, frozen, baked, wake on disturbance). **Never deleted.** End states per section 9.
- **ImpactDirector (v2.1 4):** building energy events feed camera, audio, shockwave, cars hopping, windows bursting, etc.
- **Mech plowing (v2 7.1):** uses the same damage tiers; low buildings and houses fail by their failure modes when plowed.
- **Fire (v2.3 7.3):** flammable materials burn (wood houses, interiors); fire weakens steel and triggers secondary collapse.
- **Glass (v2.5):** shard rain and dust hit the cockpit glass (soot, dust, cracks); impacts near the mech shake and splash the glass condition layers.
- **Vision assist (v2.1 1.6, v2.5):** Elite structural overlay shows integrity of structural elements and **predicted failure/topple direction** (section 8.2).
- **Comms (v2.6):** events for structural failures nearby ("structure failing at your two o'clock"), no casualty language.

---

## 8. Gameplay Uses

### 8.1 Cover erosion
- Cover objects (building corners and walls, concrete barriers, vehicles, rubble heaps, fences, containers) have **material, thickness, and erosion state**. Sustained fire (T0/T1) removes material progressively: chips, cracks, holes, then collapse of the cover piece.
- **Penetration rule:** a projectile passes through a cover hole or thin remaining section with a probability/damage reduction based on **remaining thickness**; fully intact thick cover blocks it. Applies to enemy fire too (enemy mechs shoot cover, the player erodes enemy cover).
- No health bars for cover: erosion is **purely visual** (chips, holes) plus sound and spall particles.
- Persistent: erosion state is saved in chunk deltas; holes and pieces never get deleted.
- Tests: sustained-fire scenario opens a hole after a bounded number of shots (tolerance), penetration probability varies with remaining thickness, AI selects intact cover, persistence.

### 8.2 Toppling buildings as weapons
- Tall structures (chimneys, towers, skyscrapers, cranes) can be **toppled** by destroying supports on one side (explosives, heavy weapons, mech strikes). The structural solver determines hinge location and direction; the tower falls as a rigid group for the initial phase, then **breaks progressively** on contact and when stress exceeds limits.
- **Aiming control:** the fall direction follows the side where support is lost (within a tolerance); the **structural overlay (Elite tier)** shows predicted direction and a danger footprint; tutorial hints via comms.
- **Damage:** falling mass transfers energy to targets via the ImpactDirector: monsters take poise damage and structure-based damage (but still no health display), enemy mechs take component damage, the player's mech can also be hit (hazard).
- **Warnings (fairness):** structures that start to fail near the player emit stage cues: crack, **groan (at least 1.5 s before the fall for buildings over 40 m)**, dust, comms warning, and banner `STRUCTURE FAILING`.
- **AI use:** monsters and enemy mechs may deliberately push or topple buildings onto the player (opportunistic behaviours, data-driven per enemy).
- Tests: removing the base supports on one side topples within +/-15 degrees of the expected direction; footprint prediction matches within tolerance; damage transfer scales with mass and speed; warning timing; no deletions.

---

## 9. End States and Persistence (Ruin Profiles)

`RuinProfile.tres` maps **material x damage level x failure mode** to a **ruin end state**, all composed of persistent debris and standing remnants:
| Case | End state |
|---|---|
| RC high-rise, total collapse | rubble mound with layered slabs and protruding rebar; sometimes a partial core or stair tower still standing |
| RC high-rise, partial | missing floors with hanging slabs and exposed rebar, facade stripped on damaged sides |
| Steel tower | bent skeleton partially standing, fallen sections, sagging members |
| Glass curtain wall | empty twisted frame, shard field around the base |
| Brick house | partial walls (gables, chimney stubs), brick piles and clumps |
| Wood house | flattened splinter heap with framing members, burnt remains if on fire |
| Industrial shed | collapsed roof, buckled frames, scattered sheets |
| Tank/silo | ruptured shell petals, spill stains, scorch, fire damage |
| Chimney/stack | segmented fallen sections in a line, brick scatter |
| Bridge/highway | broken spans hanging or fallen, pier stubs, deck plates with rebar, guardrail wreckage |
**Rules:**
- **All debris, wrecks, decals, cracks, scorch, bullet holes, and stains remain forever (for the mission) and are never deleted** (v2.3 5.1). Cost control is by freezing/baking/merging and distance culling only.
- Ruins are **traversable** per v2.3 5.3 (rubble heightfield) and offer cover; ruin collision uses merged colliders.
- Persistence tests: destroy, stream out, return: identical (hash tests); no `queue_free` of debris/decals (lint).

---

## 10. Performance Policy: Brief Dips Allowed on Huge Collapses

### 10.1 Policy
- `HUGE` events (collapses of buildings above a mass/height threshold, bridge failures, tank farm chains) may use extra budget for a short time:
| Budget | Normal | During `HUGE` (max 3 s) |
|---|---|---|
| Destruction CPU (v2.3 2.2) | 2.0 ms | up to 6.0 ms (extra worker threads allowed) |
| Frame rate | 60 avg, 1% low at least 40 | floor **30 FPS** for at most 3 s |
| Active bodies | 300 | up to 500 |
| Single-frame cap | n/a | **no frame above 50 ms** |
- Only **one** `HUGE` event gets the extra budget at a time (others queue).
- Work is spread by the `WorkScheduler` (v2.3 2.6) so dips are smooth, not hitches: time-sliced fracture splitting, spawn queues, pre-warmed object pools and shaders for destruction effects.

### 10.2 Protected fidelity
The following are **not reduced** under pressure: chunk irregularity and fracture levels, dust and fine-debris fidelity, interior contents, persistence, failure-mode correctness.

### 10.3 Governor order for destruction events
If the dip policy is exceeded, reduce in this order: (1) non-destruction work (ambient life, distant effects), (2) temporary render-scale reduction, (3) far effect LOD; **never** fracture detail, debris counts, or persistence. After the event, quality returns smoothly.

### 10.4 Budgets and tests
- Perf scenarios: `perf_huge_collapse_tower`, `perf_bridge_failure`, `perf_tank_farm_chain`, `perf_toppling_stack`, `perf_house_block_collapse`, `perf_interior_reveal`.
- Assertions: no frame above 50 ms, dip floor and duration within policy, body caps respected, no deletions, destruction scheduler within the raised budget, recovery to normal budgets after 3 s.
- Hardware measurements are reported manually on the reference machine in `docs/PERF_REPORT.md`; counts-based checks run in CI (v2.3 2.5).

---

## 11. Assets (v2.4 compliant)

- **Facade modules** (real): window bays (several styles), curtain-wall panels, cladding, brick bays, siding, roofing, doors, balconies; each with **damaged variants** (cracked, missing panes) or fracture sets.
- **Structural pieces** (real): columns, beams, slabs, rebar bundles, steel I-beams, trusses, connection plates, wood studs and joists, cables, bridge piers and decks, tank shells, pipes.
- **Interior kits** (real): partitions, doors, ceilings, stairs, elevators, desks, chairs, shelves, beds, sofas, kitchen items, machinery, lockers, shop fittings, parking items, pipes and ducts, light fixtures.
- **Textures** (real): concrete (outer and fractured aggregate), brick, mortar, wood grain and splinters, plaster/drywall, insulation, rust, charred wood, scorch, soot, cracks, bullet holes, chip masks, glass crack webs, paint chips.
- **VFX sprites** (real): dust (several), spall, plaster puffs, glass glints, paper/insulation flutter, rebar sparks, smoke; shard and gravel meshes (small real sets).
- **Audio** (real): layered creaks, cracks, rebar twang, steel groan and screech, glass cascades, brick tumbling, wood splintering, concrete slab crash, distant collapse rumble, debris showers by size, tank rupture, bridge deck drop, chimney topple.
- **Derived outputs:** fracture sets cut from real meshes (`derived`), damaged variants (`derived`), LODs. Gaps follow the v2.4 closest-real-asset ladder (for example substituting a close real window bay) and the small-gap policy (not for hero building kits).

---

## 12. Tests and Tools

**Tools:** `tools/fracture_bake.py`, `tools/validate_fracture.py`, `scenes/dev/destruction_lab.tscn` (a dev scene: pick an archetype and a damage tier, apply impacts, view metrics such as chunk-size histogram, collapse duration, failure mode, dust volume; capture frames), and the capture tool (v2.2).

**Automated tests:**
1. **Fracture validators:** size caps by material and level (3.4), heavy-tailed distribution (at least 60% of mass in L1/L2 after the first impact), near-box fraction at most 10%, convex hull vertex limit, watertight pieces, inner-face materials assigned, rebar presence on concrete slab/column chunks, variants per piece at least 4.
2. **Failure modes:** for each archetype, standard impact scenarios reach the expected `FailureMode` stage sequence (event log), including progressive pancake, steel sag and segmented topple, glass sheet pop, brick peel, wood racking and roof fold, tank petal rupture, stack segmented topple, bridge span drop.
3. **Variety ("not everything the same"):** run standardised impacts on each archetype; compute a **failure signature** (chunk-size histogram, duration, dust amount, topple vs pancake vs peel flags, fire involvement); the pairwise distance between archetype families must exceed a threshold.
4. **Damage tiers:** bullets produce only T0 effects until cumulative thresholds; T1/T2/T3 thresholds behave; cumulative erosion eventually breaches a module; crack/bullet-hole/scorch marks persist.
5. **Cover erosion:** hole formation within expected shot counts; penetration depends on remaining thickness; persistence.
6. **Toppling:** direction, footprint prediction, warning timing (at least 1.5 s for buildings over 40 m), energy transfer, AI toppling behaviour.
7. **Interiors:** exposure logic (render only exposed floors), contents fall and persist, floor pancaking carries contents, budgets, culling keeps data.
8. **Pacing:** collapse duration within +/-20% of the size-scaled formula.
9. **Persistence:** all earlier v2.3 persistence tests, plus cracks and decals through chunk unload and reload; no deletion lint; ruin profile outcomes for each material and damage case.
10. **Performance:** section 10.4 scenarios.
11. **Lints:** no box-cell building meshes in shipping scenes (lattice not rendered), fracture meshes and inner textures have `derived`/`sourced` provenance, banned classes (v2.4), no `time_scale`.
12. **Human review:** frame strips for each archetype across T0 to T3 and each failure mode, approved at gates.

---

## 13. Data Model Additions

`BuildingArchetype` v2, `StructuralElementDef`, `StructureTypeDef`, `FailureMode`, `FractureStyle`, `FractureSet`, `FractureTree`, `MaterialDef` (extended: fracture style, inner surface textures, debris types, dust profile, burn behaviour), `DamageTierDef`, `ModuleDamageState`, `CoverDef`, `CoverState`, `InteriorTemplate`, `RoomModule`, `FurnitureDef`, `RuinProfile`, `DestructionStyle`, `HugeEventPolicy`. Save data: per-chunk building state (graph element states, module damage, interior contents state, cover states) inside `ChunkDelta`.

---

## 14. Milestones and Acceptance Criteria

Prefix **D**. Dependencies: v2.3 S3 to S5 (persistence, destruction core, scheduler), v2.4 R7 (real city kit), v2.1 X8 (impact expansion). Human review gates at D2, D4, D5, D6, D10.

**D0. Audit and Destruction Lab.** Capture current destruction (frames, chunk-size histograms, collapse timings), document root causes in `docs/DESTRUCTION_AUDIT.md`, build the Destruction Lab and metrics tools. *Accept:* audit documents the cubic-chunk cause and the single failure behaviour; lab runs headless with metrics export.

**D1. Layered building representation.** `BuildingArchetype` v2, structure/skin/interior separation, lattice made invisible, building generation from real modules, data migration of existing buildings, lattice-render lint. *Accept:* existing city maps generate with the new representation; persistence round trip passes; no box cells visible.

**D2. Fracture pipeline.** Blender fracture bake tool and Godot fallback, fracture styles, trees L0 to L3, validators, concrete and glass first. *Accept:* validator tests pass for concrete and glass; frame strips approved at the **human gate**.

**D3. Damage tiers and local damage.** T0 to T3 logic, bullet holes, chips, window popping, panel damage, cumulative erosion, crack propagation visuals, persistent marks, cover erosion. *Accept:* sections 12.4 and 12.5 tests pass; visuals reviewed.

**D4. Concrete and steel high-rise failure modes.** RC progressive pancake, steel sag and segmented topple, glass curtain wall cascade, collapse pacing, dust waves coupling, audio. *Accept:* failure-mode and variety tests for these archetypes; pacing tests; **human gate**.

**D5. Houses, industrial, and bridges.** Brick and wood houses, industrial sheds, tanks and silos, stacks/chimneys, cranes, bridges and highways. *Accept:* failure-mode tests for each; fracture validators for brick, wood, steel, shells, decks; **human gate**.

**D6. Interiors.** Room modules, interior templates, exposure logic, contents physics, lighting and utilities, budgets and culling. *Accept:* section 12.7 tests; `perf_interior_reveal` within budget; **human gate**.

**D7. Toppling as weapons.** Hinge/direction control, prediction overlay, warnings, damage transfer, AI toppling. *Accept:* section 12.6 tests; fairness checks.

**D8. Ruin profiles and persistence integration.** End states by material and damage, rubble integration, decal/crack persistence verification. *Accept:* ruin profile tests and persistence tests pass; no deletion lint green.

**D9. Huge-collapse performance policy.** Dip policy, scheduler budgets, pools and pre-warming, caps, governor order. *Accept:* section 10.4 scenarios pass; no frame above 50 ms; dips within policy; manual report on the reference machine.

**D10. Polish and soak.** Audio and effects tuning, style bias tuning, comms events, balance of destruction in missions, 30-minute soak with heavy destruction, regression of all earlier tests. *Accept:* all exclusions verified, budgets met, **human gate** on final visuals.

---

## 15. Risks and Mitigations

| Risk | Mitigation |
|---|---|
| Free libraries lack facade, interior, and structural pieces | Closest-real-asset ladder, kitbashing, derived fracture and damaged variants, vertical-slice archetypes first (RC tower, brick house, steel shed, bridge) |
| Blender not available | Godot-side editor fracture tool operating on real meshes (still `derived`) |
| Physics instability with irregular chunks | Convex hull limits, lazy L1/L2 spawning, CCD only for large fast pieces, active body caps |
| Interiors are expensive | Data-first, expose-only rendering, instancing, culling, caps |
| Frame dips annoy players | Smooth spreading, 50 ms single-frame cap, 3 s limit, pre-warming; protected fidelity as chosen |
| Too many archetypes to author | Data-driven failure modes and fracture styles shared across archetypes; start with 6 archetypes, expand |
| Toppling feels unfair | Prediction overlay, warnings, comms cues, tests |

---

## 16. Assumptions and Definition of Done

**Assumptions** (log changes in `docs/DEVIATIONS.md`):
1. Starting archetype set: RC tower, steel tower, glass curtain-wall tower, brick house, wood house, industrial shed, tank/silo, smokestack, highway bridge. More later.
2. Fracture bake output is `derived` from real meshes under v2.4.
3. Bridge traps and rubble-as-gameplay were not selected as new gameplay uses; rubble traversal from v2.3 stays as is.
4. Numeric values (sizes, durations, thresholds, budgets) are starting values to tune by feel and by the budgets.

**Definition of done**
- No building breaks into cubic box chunks; fracture pieces are irregular, material-specific, and follow the size and irregularity rules.
- Each structure family collapses in its own recognisable way, proven by the failure-signature test and human review.
- Small hits chip and erode with thresholds; big impacts break structure; cover erodes; tall structures topple as weapons with predictions and warnings.
- Broken buildings show full interiors that react; collapse durations scale with building size.
- Ruins end up according to material and damage; all debris, decals, cracks, and marks stay and are never deleted; persistence tests pass.
- Huge collapses may dip briefly within policy while fidelity is protected; budgets and earlier exclusions pass; all assets real and provenance-correct.
