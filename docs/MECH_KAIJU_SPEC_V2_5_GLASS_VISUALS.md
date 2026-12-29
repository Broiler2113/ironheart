# SPEC v2.5 ADDENDUM: Holographic On-Glass Visuals

Working title: **IRONHEART**.
Audience: **Claude Code**, working in the existing project.

This addendum extends `MECH_KAIJU_SPEC_V2.md` (v2), the asset spec, and addenda v2.1 to v2.4. **Where it conflicts with them, this document wins.** All earlier exclusions remain: no slow motion or hit-stop, no collateral damage penalty, no coastal maps, no monster-part items or drops, **no enemy health displayed anywhere**, no flat overlay HUD, no damage numbers, removed weapons stay removed, no small enemies, free CC0/CC-BY assets only, and **no procedural art or audio** (v2.4: every texture, mesh, sprite, and sound used here is a real sourced or derived asset; shaders are code).

---

## 0. Decisions and Scope

**Decisions from the project owner:**
| Topic | Decision |
|---|---|
| Look | Push the **holographic and layered** look hardest. |
| Balance | **Balanced** spectacle and readability. |
| Hologram style | **Both** 3D hologram models (targets, buildings) **and** layered flat panels with parallax. |
| Vision modes | **Thermal** and **Night vision**. |
| Glass care | The player **actively manages the glass**: wipers, defrost, and washers matter. |
| Crowds and traffic | **Highlighted in vision assist with markers and counts.** |
| Casualties | **No casualty display of any kind.** |
| Colours | **Shift with the situation only** (no player-selectable themes). |
| GPU pressure | **Refraction and glare quality scale down first.** |

**Game state note:** the game now has **crowds and traffic** (instanced ambient agents and vehicles) that can be hit and killed. Their deaths use the existing impact system, persistence, and gore settings (v2.2, v2.3). This addendum covers how they appear on the glass.

---

## 1. Overrides and Interactions

| Earlier spec | Change |
|---|---|
| v2.1 1.2 to 1.4 (glass HUD and screens) | Glass HUD becomes a **layered holographic stack** (section 3). Screens S1 to S7 are unchanged. |
| v2.1 1.9 (readability, colour-blind palettes) | Colour-blind-safe alternates stay as an **accessibility setting**, not a theme. There are **no selectable themes**; colours are driven by situation (section 8). |
| v2.1 7.3 / panel controls | Adds **Washer, Defrost, Wiper dial, Vision-mode dial**; wiper is now part of a full glass-care system (section 2). |
| v2.1 7.2 glass shader | Replaced by the `GlassMaterial` pipeline (section 2). |
| v2.1 1.6 vision assist | Crowd/traffic markers added (section 6); thermal/night modes added (section 5); structural analysis stays as the Elite-tier overlay (not a vision mode). Pulse scan is **not** included. |
| v2.3 2.2 / 2.4 (budgets, governor) | Adds a **glass GPU carve-out** and a **glass governor ladder** (section 9). |
| v2.4 (authored assets) | All glass textures, hologram meshes, flares, patterns, LUTs, and sounds must be real (section 10). |

---

## 2. Glass System

### 2.1 Architecture
Each cockpit's `GlassRegion` (v2.1 2.2) renders with one `GlassMaterial` (spatial, transparent) composed of layers, evaluated in a **single glass pass** (one screen-texture copy per frame; avoid multiple copies):
1. **Base glass:** tint, thickness feel, Fresnel, edge darkening.
2. **Interior reflection:** reflection of cockpit lights and console glow via a `ReflectionProbe` inside the cockpit (no SSR requirement on Medium); stronger at night.
3. **Condition layers:** read from the region's **`GlassStateMap`** (see 2.2).
4. **Refraction/distortion:** screen-texture offsets from droplet normals, cracks, heat shimmer, and shock ripples.
5. **Glare:** sun/flame/searchlight bloom and streaks, lens dirt interaction, polarised auto-dimming (2.6).
6. **Crack and damage layer:** real crack textures revealed by impact masks (v2.4 rule).
All texture inputs are **real sourced assets** (droplet normals, frost/ice, condensation, dust, mud, ash, oil, soot, scratches, crack patterns, lens dirt, flare sprites). Utility noise may modulate only.

### 2.2 Glass state (simulation data)
`GlassStateMap` per region: a low-resolution RGBA render texture (default 512x256 per region, atlas if many regions) updated by GPU passes. Channels (packed across two textures): **water droplets, frost/ice, condensation, dust/ash/sand, mud, oil/coolant, blood/acid, soot, scratches**, plus a **crack/etch mask** (persistent). It is **simulation output**, not art (v2.4 allowed).
- **Accumulation sources:** weather (rain, snow, blizzard, sandstorm, ash fall, fog; v2 12.3), speed (airflow blows droplets up the glass), fire and explosions (soot, dust), blood and fluid sprays (v2.2/v2.3), acid, oil, mud kicked up by footsteps and impacts, cold plus humidity (frost, condensation), heat (steam).
- **Removal:**
| Condition | Wiper (dry) | Wiper + washer | Defrost/defog | Notes |
|---|---|---|---|---|
| Water droplets | cleared in the sweep | cleared | evaporates slowly | airflow helps at speed |
| Snow | pushed to edges | cleared | melts | accumulates at bottom |
| Frost/ice | **not removed** | not removed | **melts (power + heat)** | forms from edges inward |
| Condensation/fog | smears | smears | **cleared** | |
| Dust/ash/sand/mud | **smears; sand/ash dry-wiping adds scratches** | **cleared safely** | no | |
| Oil/coolant/blood/soot | smears and streaks | mostly cleared | no | residual streaks remain |
| Acid | smears | cleared | no | **etches the glass if left** (permanent etch marks) |
| Scratches/etches/cracks | no | no | no | permanent until glass repair |
- **Persistence:** cracks, scratches, and etches persist across missions in run state until repaired in the Repair Bay (cost scales with severity); other conditions reset each mission.
- **Cap on playability:** non-crack conditions can obscure at most `max_world_obscuration` (default **0.65**) of the world view; the projected HUD is only mildly affected by grime (it is a projection) and distorted only by cracks and shatter.

### 2.3 Controls (physical and hotkey mirrors)
| Control | Behaviour |
|---|---|
| **Wiper dial** | Off / Intermittent / Low / High; hold for a single sweep |
| **Washer** | spray button; consumes fluid from a tank (default 30 sprays) |
| **Defrost/Defog dial** | Off / Low / High; draws power from the Systems budget (v2 7.5) and adds a little heat; faster clearing on High |
| **Vision-mode dial** | Off / Night / Thermal (section 5) |
Each is a `PanelControl` with a model, hotspot, animation, SFX, and `input_action` mirror (v2.1 7.3 rule: life-or-death actions never require the panel). Suggested hotkeys: wiper cycle `N`, hold `Shift+N` single sweep, washer `B`, defrost cycle `M`, vision-mode cycle `J`. **Gamepad:** a radial quick menu (hold Select) for these controls (no time slowing). Hotkeys-only mode works.
- **Washer fluid:** refilled free between missions; refilled mid-mission by a Supply Drop support (v2 10).
- **Wiper health:** states Normal / Worn / Broken (a debris hit can damage a wiper arm; worn wipers clear less, broken ones need the Repair Bay). Each cockpit's glass regions define **`WiperPath`** curves (sweep arcs), so wipers cover different areas per window layout (panoramic: two long arms; split: one per pane; slit: a short blade). Sweeps cannot clean areas behind struts.
- **Assist options:** (a) settings toggle **Assisted glass care** (auto wipers/defrost at reduced efficiency, for accessibility and difficulty); (b) a shop **Utility module "Auto-Clear System"** that automates wipers, washer, and defrost with a power cost.
- **Pacing target:** a typical mission needs about 3 to 6 glass interactions; severe weather or messy events more. Tuning knobs per condition in `GlassConditionDef.tres`.

### 2.4 Panel and readout feedback
- Systems screen (S4) and a small glass cluster show wiper mode, washer fluid, defrost level, and glass-condition icons (FROST, GRIME, ETCH, CRACK). Banners (v2.1 1.7) for conditions like `FROST BUILDUP`, `WASHER EMPTY`, `ACID ETCHING`. **No casualty text anywhere** (section 6).

### 2.5 Optics: making it cooler
- **Refraction:** droplet lensing, crack-edge shearing, heat shimmer, shock ripples; **chromatic aberration** along pane edges and cracks.
- **Glare:** sun glare streaks, flare from fire and explosions, searchlights and headlights; bloom on bright sources; lens dirt blooms where grime sits.
- **Reflections:** console light reflections, ghost reflections of screens, brighter at night.
- **Impact response:** stress ripple and frosted "stress web" before cracks form; micro-vibration while firing heavy weapons; dust sifting after big impacts.
- **Glass flash:** brief white-out on very near explosions (short overlay, no time scaling).
- All driven by real flare/dirt/crack/droplet textures and shader code.

### 2.6 Auto-dimming
A polarised dimming effect reduces glare from bright flashes (stronger on higher-tier sensors/cockpits; disabled during EMP).

---

## 3. Holographic Layered Stack

### 3.1 Layers
`HoloLayerDef` data: `depth_m`, `parallax_factor`, `lag_s`, `max_offset_px`, `clip_mode`, `widgets[]`.
| Layer | Depth | Clip | Content |
|---|---|---|---|
| **D0 Glass** | on the glass | glass regions | **world-anchored** HUD: reticle, lead marker, target and part frames, danger zones, edge indicators, markers, warnings, banners, compass, glass-condition readouts. Alignment with world targets is preserved (v2.1 1.3 ray-to-glass projection). |
| **D1 Near holo** | about 1.2 to 2 m in front of the eye, inside the cockpit | **not clipped** by struts; depth-tested against interior | floating panels: analysis summary, comms windows, mission/objective, threat list, weather/wind, power ribbons |
| **D2 Projected holo** | about 4 to 8 m beyond the glass | **clipped to glass regions** (struts occlude) | 3D holograms: scanned target hologram, tactical mini-map hologram, structural hologram of the nearest building |
| **D3 Far holo** | about 15 to 40 m beyond | clipped to glass | large tactical overlays: evacuation routes, density map (Elite), objective rings |
- **Parallax:** D1 to D3 shift relative to the world as the pilot's head moves (camera sway, step bob, free-look) because they are **real 3D objects/viewports in cockpit space**; `parallax_factor` and `lag_s` add a subtle floaty inertia, capped by `max_offset_px`. Accessibility: **Parallax strength** slider (0 to 100%).
- **Pseudo-depth inside D0:** frames are built from sub-layers (border, plate, tag) offset by a few pixels against head offset (maximum 6 px at default), giving depth without misalignment.
- **Layer toggling by density mode** (v2.1 1.9): Minimal shows D0 essentials only; Standard adds D1; Full Analysis adds D2 and D3.
- **Readability rules:** weak-point markers and the reticle zone stay clear; holograms fade in density near the screen centre; D1 panels avoid the central 30% of the glass; priority banners always on top.

### 3.2 Hologram rendering
- A `HologramMaterial` shader (code) with: Fresnel edge glow, scanline sweep (real scanline textures), hex/grid pattern overlays (real pattern textures), vertex jitter and glitch bands, additive blending, depth fade, and flicker, tinted by the situation palette (section 8).
- **3D hologram models are derived from real assets:** LOD-reduced meshes of the actual monster, mech, building pieces, and terrain (v2.4 `derived`). No procedural geometry. Hologram LODs capped at **40k triangles total across all visible holograms** (tunable).
- **Panels** are real UI texture sets (frames, patterns, icons, fonts) rendered in `SubViewport`s onto quads.

### 3.3 Hologram content rules (no enemy health)
- Target hologram shows **silhouette, identity, scanned weak points, known abilities, resistances, and binary observable states only** (a part is *severed* or *exposed*). **No colour-coded damage severity, no per-part health, no percentages.** Shader and widget data inputs exclude health (the `reveals_enemy_health` audit in v2.1 1.5 covers hologram widgets and shaders).
- Building hologram (Elite structural analysis, v2.1 1.6) may show structural integrity of **buildings** (not enemies).

### 3.4 Degradation, emitters, and signature moments
- **Emitters:** holograms depend on `HoloEmitter` hardware in the cockpit (an assembly with HP tied to the cockpit component). Sensor damage adds noise, flicker, and lower resolution; EMP/shock **collapses holograms flat then glitches** (depth collapse) for the EMP duration; low power dims and removes D3, then D2; emitter loss removes layers in order D3, D2, D1.
- **Signature moments (no time scaling):** mission **boot-up** (layers scan in depth by depth, D0 last), **phase change** (a brief hologram re-scan of the monster with interference), **system failure cascade** (layers drop out in order with static), **recovery** (layers re-expand with a short resync), **overdrive** (palette shift and hologram flare).
- **Shattered glass:** D0 in that region is lost; D1 floats unaffected; D2/D3 clipped regions that remain visible still show.

---

## 4. Glass Interaction with Weather, Weapons, and Events

- Rain, snow, ash, and sand feed the glass state with intensities from `WeatherDef` (v2 12.3); speed and wind modify droplet motion.
- Fires and explosions add soot and dust; blood storms and sprays (v2.3 8) add blood layers; acid attacks add acid; oil and coolant from mech hits add oil.
- Heavy weapon recoil triggers micro-vibration; shockwaves (v2.1 4.5) trigger ripple distortion; EMP triggers glitch and hologram collapse.
- Cockpit damage events increase crack stress and shed dust particles inside (real particle sprites).

---

## 5. Vision Modes: Thermal and Night

Modes are gated by the head/sensor module tier (v2.1 1.6), cost a little power, and are selected by the **vision-mode dial/hotkey** (Off, Night, Thermal).

| Tier | Available |
|---|---|
| Basic | Night vision |
| Advanced | Night vision, Thermal |
| Elite | both, with longer range, better smoke penetration, faster mode-switch, auto-dimming |

### 5.1 Night vision
Light amplification: bright monochrome green-phosphor look (real grain/noise and vignette textures), scanline and gain shader, bloom on light sources, **flare blinding** (explosions and searchlights cause a short white-out and veiling glare, reduced by Elite and auto-dimming), edge-sharpening. Better visibility at night and in dark interiors; glare-limited near fires. HUD palette shifts to green monochrome (section 8).

### 5.2 Thermal
- **Heat sources:** monsters, mechs (reactor, vents, weapons heat), fires, explosions, engines, vehicles, crowds (low), hot debris, lava. Each object exposes a `heat` value (instance parameter or per-material), and fires/explosions contribute emissive heat.
- **Implementation:** a low-resolution **heat pass** (a secondary `SubViewport` rendering thermal-flagged objects with simple unshaded heat materials) composited into the glass view with a real **thermal ramp LUT** (iron-like palette; optional white-hot/black-hot polarity toggle in the mode settings), blur, and noise; budget in section 9. Alternative approaches allowed if cheaper and within budget, documented in `docs/DEVIATIONS.md`.
- **Gameplay:** thermal sees through **smoke, dust, and fog** better than normal vision; fire and explosions cause **bloom washout** locally; rain and snow reduce range; cold-blooded or cooling-down monsters show weaker signatures; mech hot spots hint at vents and reactor; thermal reveals crowds and traffic clusters (section 6).
- HUD palette shifts to amber/white-hot (section 8).

### 5.3 Details
- Mode switch has a short **boot transition** (about 0.4 s, no time scaling).
- Sensor damage degrades noise, range, and adds dropouts; EMP forces Off briefly.
- Night/thermal tint the glass layers (droplets and condensation still apply).

---

## 6. Crowds and Traffic in Vision Assist

Crowds and vehicles are instanced ambient agents (v2.3 4.4). Vision assist **highlights them with markers and counts**:

### 6.1 Marker design
| Entity | Marker |
|---|---|
| **Crowd clusters** | soft circular area markers with a **count** ("1,240") and an animated density halo; colour distinct from support (see section 8) |
| **Traffic** | animated **flow lines** (chevrons) along roads; vehicle cluster markers with counts at congestion points |
| **Evacuation convoys** | triangle markers with route lines to the evac zone; progress shown on objective panels |
| **Zones** | zone outlines with "PRESENT" counts at plazas, stadiums, bridges |
Markers are **world-anchored on D0** (alignment preserved); route/density overlays use D2/D3 holograms.

### 6.2 Tiers
| Tier | Features |
|---|---|
| Basic | nearest crowd cluster markers and counts |
| Advanced | clusters, traffic flow lines, convoy markers |
| Elite | full **density map hologram** (heat-map style) and predictive flow lines |

### 6.3 Counts and data
- Counts come from the ambient-life system by **spatial hashing**; clusters computed at 4 Hz on a worker thread; multi-level clustering (street, block, district) by distance; markers pooled.
- **Budgets:** at most 24 cluster markers, 12 flow lines, and 6 convoy markers on D0; clustering cost at most 0.3 ms CPU per frame amortised.
- Counts show **people/vehicles present or evacuating** and evacuation progress ("EVACUATED 62%"). **No UI element displays casualties, deaths, losses, or "killed/lost" counts.** Population counts naturally change; they are never labelled as losses.
- **Audit tests:** a UI string audit fails the build on any casualty-related text in HUD, banners, screens, results, or tutorials; a data audit ensures no widget subscribes to a casualty counter.
- Deaths of crowds and traffic follow the gore setting (Off/Reduced/Full from v2.2/v2.3) and the persistence rules (v2.3 5); no new feedback is added to the glass for them.

---

## 7. Interaction with Existing HUD Systems

- Target frames, part frames, danger zones, predictive overlays, edge indicators, and banners (v2.1 1.6, 1.7) are D0 widgets and keep their rules.
- Enemy-mech lock warnings (v2.1 3.8) remain D0 banners with audio.
- Condition events (v2.1 1.5) remain event banners, never numbers.
- Subtitles remain on S5 with the optional glass mirror (D0).
- The structural analysis overlay remains Elite-tier D0/D2.

---

## 8. Situation Palette (Colours Shift with the Situation Only)

**No player-selectable themes.** A pure function `palette(state) -> PaletteColours` drives all glass HUD tints, hologram tints, and glow colours, blending smoothly over 0.4 s.
| Situation | Primary | Notes |
|---|---|---|
| Normal | amber, green secondary | baseline |
| Caution | orange pulse | rising threat or system warnings |
| Danger / critical | red | imminent hits, reactor/cockpit critical |
| Support/friendly | cyan | support units and objectives |
| Civilians/traffic | soft pale teal-white | **must be visually distinct from support cyan** (different shape language too) |
| Night vision | green monochrome | |
| Thermal | amber/white-hot with dark outlines | |
| Overdrive / emergency power | red-orange shift with flicker | |
| EMP / glitch | white static with magenta fringe | |
| Low power | dim amber with heavy scanlines | |
- **Accessibility exception:** colour-blind-safe variants of these situation palettes remain available as an accessibility setting (not a theme selector), plus brightness/contrast and flicker limits.
- Tests: `palette(state)` is deterministic and depends only on game state inputs; no setting except the accessibility variant changes hue.

---

## 9. Performance and Governor

### 9.1 Budgets (Medium, GTX 1660 reference, v2.3 2.2)
The glass system gets a **GPU carve-out of 2.0 ms** (taken from the transparents and post budgets) and **0.6 ms CPU**:
| Component | GPU budget |
|---|---|
| Glass pass (base, reflection, refraction, glare, wear) | 0.9 ms |
| Glass-state map updates | 0.2 ms |
| HUD/panel `SubViewport` rendering | 0.5 ms |
| 3D holograms (D1 to D3) | 0.3 ms |
| Thermal heat pass (when active) | +0.8 ms (replaces night-vision cost; either mode at most 0.8 ms) |
The thermal/night mode cost is counted outside the base 2.0 ms **only while active**; the total frame budget must still hold (governor adjusts).

### 9.2 Glass governor ladder
When the GPU budget is tight, scale down in this order (first to last), with hysteresis:
1. **Refraction quality** (resolution of distortion sampling, fewer taps, simpler normals).
2. **Glare quality** (fewer flare/streak samples, lower resolution bloom, simpler lens dirt).
3. The global v2.3 governor steps (render scale, particle multipliers, effect LOD, and so on).
4. **Wear and weather effect density** (fewer droplet layers, simpler frost).
5. **3D hologram complexity** (lower LODs, fewer scan effects, flatten D2/D3 to panels) **last**.
Never changes gameplay results (glass condition simulation stays accurate; only rendering quality drops). Order is data in `GlassGovernorSteps.tres`. Unit-test the ladder order and hysteresis.

### 9.3 Upscaler note
The glass HUD is rendered in 3D space and may soften under FSR. Mitigations: high-resolution HUD viewports with mipmaps and anisotropic filtering, FSR sharpening, crisp vector-ish fonts. **If sharpness is unacceptable**, a documented deviation may render D0 text through a canvas layer **masked exactly by the glass regions and cockpit silhouette** (still not a flat overlay: it respects window shape and shatter state); decide by measurement and human review.

### 9.4 Counts
Glass regions at most 6; `GlassStateMap` total at most 8 MB per cockpit; hologram triangles at most 40k; HUD viewports at most 3 simultaneous large ones; no per-frame allocations.

---

## 10. Assets (all real, per v2.4)

- **Glass textures:** droplet normals and masks, rain streaks, snow, frost/ice patterns, condensation, dust/ash/sand/mud, oil, soot, scratches, etch patterns, cracks (several families), lens dirt, flare and streak sprites, bokeh/ghost sprites.
- **Hologram and HUD textures:** scanline, hex/grid, hatching, interference, noise utility, icon packs, panel frames, fonts (OFL).
- **LUTs:** thermal ramps and night-vision grading (real or utility LUT textures).
- **Models:** real wiper arms and blades, washer nozzles, hologram emitters, cockpit dial/switch models (kitbash), plus LOD-reduced derived hologram models of monsters, mechs, buildings, and terrain.
- **Audio (real samples):** wiper motor and squeak, washer spray, defrost fan/hiss, droplet taps, ice crackle, glass stress and crack, glass shatter, hologram boot/hum/glitch/collapse, vision-mode switch, night-vision whine, thermal tone, flare blind ring, dial clicks.
- Any gaps follow the v2.4 closest-real-asset ladder and the small-gap policy (for example no generated crack textures).
- Manifest entries, credits, and reviews per the asset spec.

---

## 11. Data Model Additions

`GlassConditionDef`, `GlassStateMap` (runtime), `WiperPath`, `WiperState`, `GlassSystemStats`, `HoloLayerDef`, `HoloEmitterDef`, `HologramMaterialConfig`, `VisionModeDef` (Night, Thermal), `SensorTierDef` (extended with vision modes and marker tiers), `CrowdMarkerConfig`, `PaletteStateDef`, `GlassGovernorSteps`. Run state adds persistent glass damage (cracks, scratches, etches) and wiper health.

---

## 12. Tests

- **Glass state:** CPU reference model of one region (small grid) validates: wiper sweep clears droplets along its path, defrost clears frost at the specified rate with power and heat cost, washer fluid consumption, dry wiping in sand/ash adds scratches, acid etch accumulates if uncleaned, obscuration cap respected, persistence of cracks/scratches/etches across a save/load and cleared by repair, wiper health states.
- **Controls:** every new panel control has a hotkey mirror; reachability tests in panel mode; hotkeys-only mode works; radial menu for gamepad.
- **Holograms:** layer ordering, clipping modes, parallax caps, collapse/restore on EMP, emitter loss order, **no enemy-health data in hologram widgets or shaders** (audit), triangle cap.
- **Vision modes:** tier gating, power draw, mode switching, flare-blind duration with and without auto-dimming, thermal heat inputs for each source type.
- **Crowd markers:** cluster counts match underlying agent counts in the region (tolerance), marker caps respected, no casualty strings or subscriptions (audit tests), traffic flow line generation along roads.
- **Palette:** `palette(state)` determinism and state coverage.
- **Governor:** ladder order, hysteresis, no gameplay effect, budgets met in perf scenarios (add `perf_glass_storm`: heavy rain at night with fires, blood storm, cracks, all holograms on; and `perf_thermal_city`).
- **Lints:** v2.4 no-procedural-art lint passes for all glass assets; no `time_scale` usage; existing exclusions.

---

## 13. Milestones and Acceptance Criteria

Prefix **G**. Dependencies: v2.1 X2 (diegetic HUD core) and X3 (cockpit variants), v2.3 S2 (bulk architecture and governor), v2.4 R0 and R1 (asset policy). Human review gates at G2, G4, G5, and G7.

**G0. Baseline and glass pipeline.** Measure the current glass cost; set the 2.0 ms carve-out and perf scenarios; implement `GlassMaterial` skeleton, `GlassStateMap` plumbing, and instrumentation. *Accept:* perf scenes run; budgets file updated; glass pass renders with real base textures.

**G1. Glass care system.** Condition layers, accumulation and removal rules, wipers (paths, health), washer, defrost, controls and hotkeys, readouts, assist options, Auto-Clear utility module, persistence of permanent damage and Repair Bay integration. *Accept:* section 12 glass-state and controls tests pass; pacing target verified by bot over sample missions.

**G2. Optics pass.** Refraction, chromatic aberration, glare/flare, reflections, impact ripples and stress webs, glass flash, auto-dimming, glass governor steps 1 and 2. *Accept:* optics render per tier; budgets met; governor ladder tests; before/after captures approved at the **human gate**.

**G3. Holographic stack.** Layers D0 to D3, parallax and lag, pseudo-depth sub-layers, clip modes, panel hologram widgets (D1), emitters and degradation, signature moments, layer toggling by density mode. *Accept:* layer/clipping/parallax tests; degradation tests; budgets.

**G4. 3D holograms.** Derived hologram meshes, hologram shader, target hologram (no health), tactical hologram tied to S2, structural/building hologram, D2/D3 content. *Accept:* no-health audit passes; triangle cap enforced; hologram LOD derivation tool works from real models; **human gate**.

**G5. Vision modes.** Night and thermal (heat pass, LUTs, tier gating, power draw, flare blinding, mode switch, sensor degradation), palette integration. *Accept:* vision tests; thermal and night budgets; visual review at the **human gate**.

**G6. Crowd and traffic markers.** Clustering, flow lines, convoy markers, density hologram (Elite), counts, tiers, audit tests for no casualty display. *Accept:* section 12 crowd tests; marker budgets; perf scenario with dense crowds.

**G7. Situation palette, audio, polish.** `palette(state)` driving all tints, accessibility variants, real audio set, readability and parallax settings, tuning of balance between spectacle and readability, FSR sharpness check. *Accept:* palette tests; audio events all real; readability review at the **human gate**.

**G8. Integration and soak.** Full perf scenarios on the reference machine (manual report), 30-minute soak with weather cycles, 20-mission glass-persistence loop, regression of all earlier tests. *Accept:* budgets met, no errors, all exclusions verified.

---

## 14. Risks

| Risk | Mitigation |
|---|---|
| Glass pass and holograms exceed the 2.0 ms carve-out | Single glass pass, low-res state maps, governor ladder (refraction and glare first), measured budgets |
| Glass care becomes a chore | Capped obscuration, pacing target, assist options, Auto-Clear module, HUD barely affected by grime |
| Thermal pass too expensive | Low-res heat pass, alternative implementations allowed, mode cost counted only while active |
| FSR softens the HUD | High-res viewports, sharpening, documented masked-canvas fallback |
| Holograms hurt readability | Layer toggling, density modes, clear-zone rules, parallax caps, human review |
| Free assets lack some glass textures | v2.4 closest-asset ladder and small-gap policy (not for cracks) |
| Hologram of monsters leaking health | Binary observable states only; audit tests |

---

## 15. Assumptions and Definition of Done

**Assumptions** (log changes in `docs/DEVIATIONS.md`):
1. Crowds and traffic exist as instanced ambient agents that can be killed; their death handling is already covered by earlier specs.
2. Structural analysis remains an Elite-tier vision-assist overlay, not a vision mode; pulse scan is not included.
3. Colour-blind-safe palettes are an accessibility setting, not a theme choice.
4. The thermal white-hot/black-hot polarity is a mode setting, not a colour theme.
5. All numbers are starting values to tune by feel and by the budgets.

**Definition of done**
- The glass shows a layered holographic stack (D0 to D3) with parallax, 3D holograms, and panels, balanced against readability, and degrading believably with sensor, emitter, power, and EMP states.
- Glass care works: wipers, washer, defrost, and the persistent damage model, with assist options.
- Thermal and night vision work, tier-gated, within budget.
- Crowds and traffic are highlighted with markers and counts; no casualty information appears anywhere.
- HUD colours are driven only by situation (with the accessibility variant); no theme selector exists.
- Refraction and glare scale down first under GPU pressure, with the ladder tested.
- All assets are real (v2.4 lint passes), all budgets and earlier exclusions hold, and the soak and persistence loops pass.
