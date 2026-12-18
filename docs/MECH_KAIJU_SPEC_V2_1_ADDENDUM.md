# SPEC v2.1 ADDENDUM: Diegetic HUD, Cockpits, Enemy Mechs, Impact

Working title: **IRONHEART**.
Audience: **Claude Code**, working in the existing project.

This addendum **extends and overrides** `MECH_KAIJU_SPEC_V2.md` (the "v2 spec") and amends `MECH_KAIJU_ASSET_SPEC.md` (the "asset spec"). Where this document conflicts with either, **this document wins**. Everything not mentioned here stays as written in v2 and the asset spec, including all v2 section 1 exclusions (no slow motion of any kind, no collateral damage penalty, no coastal maps, no monster-part items, removed weapons stay removed).

---

## 0. Summary of Changes and Overrides

| Area | Change | Overrides |
|---|---|---|
| HUD | The flat screen-space overlay is **removed**. The entire HUD is diegetic: projected on the cockpit glass plus physical screens inside the cockpit. | v2 7.2 (main HUD as `CanvasLayer`), v2 M8 |
| Enemy health | **No enemy health is displayed anywhere** (no boss bar, no part HP bars, no numbers, no percentages). The player reads enemy condition from the world and from event cues. | v2 7.2 "monster status" screen, v2 M3 "derived health bar", v2 11.4 health display, v2 11.8 |
| Vision assist | Evangelion-inspired tracking frames, part frames, predictive overlays, danger zones, structural analysis, wireframe vision, tiered by sensor module. | new |
| Alert language | Warning banners, phase title cards, sound-only comms, countdowns. | new |
| Gameplay hooks | Sync ratio, emergency power countdown, analysis scan, pattern readout, briefing consensus screen. | new |
| Cockpits | Cockpit becomes its own **purchasable slot**. All cockpits contain **the same required screens**; they differ **only in window size and layout** (and the screen arrangement that follows from it). | v2 9.2 / 9.5 (cockpit variants as torso module) |
| Enemy mechs | Generic enemy mechs built from the same module system, with AI archetypes, new mission types, a recurring rival, and **rare module drops**. | v2 5.2, 5.4 (extended) |
| Impact | A central **ImpactDirector** drives camera, cockpit, audio, VFX, physics, and destruction feedback. | extends v2 7.7, 13, 15, 16 |
| Assets | New cockpit, enemy-mech, HUD, and impact asset needs; enemy mech exteriors become high priority. | asset spec 8.1, 8.6, 9.3, 13 |

**New exclusions (in addition to v2 section 1):**
- **No enemy health display** of any kind in release builds. (The F3 debug overlay may show it, compiled only in debug builds.)
- **No flat overlay HUD** during missions. Menus, hangar, shop, node map, results, and the pause menu are ordinary UI and are allowed.
- **No floating damage numbers.**

---

## 1. Diegetic HUD

### 1.1 Principles
1. Everything the pilot sees during a mission lives **inside the cockpit**: projected on the glass or shown on a screen.
2. Information is subject to the cockpit's physical state: cracked glass distorts it, shattered glass removes it, dead screens blank, sensor damage degrades it, EMP shocks blank it, power loss dims it.
3. The game stays readable: brightness, scale, contrast, colour palette, and stabilisation options exist (1.9).
4. No time scaling is ever used for HUD effects.

### 1.2 Display surfaces
- **Glass HUD:** a projection on the window glass regions (frames, reticle, warnings; see 1.4).
- **Required screens** (present in **every** cockpit; see section 2.3). All are `SubViewport` textures on 3D screen meshes:

| Id | Screen | Contents |
|---|---|---|
| S1 | **Schematic** | mech silhouette with per-component state, armor marks, repair-charge count, heat/damage warnings |
| S2 | **Tactical** | top-down map: terrain, building footprints, objective markers, friendly (cyan) and hostile blips, danger zones, weather overlay; also the **support call-in table** (v2 7.3) |
| S3 | **Analysis** | scan results on the current target: size class, element, known abilities, resistances (adaptation readout), traits, weak points known. **No health.** |
| S4 | **Systems** | power allocation, heat, weight/draw, ammo and reload state, boost/jet fuel, shield power, overdrive and emergency-power timers |
| S5 | **Comms** | subtitles and sound-only comms windows (1.7), mission objective text, evacuation/defence progress |
| S6 | **Support** | support deck status (cooldowns, charges, active supports), call-in readiness |
| S7 | **Feed** | picture-in-picture feeds: rear camera, drone camera, cut-ins at phase changes, pilot vitals (1.8) |

- Subtitles live on S5, with an **accessibility option** to mirror them on the glass.
- The F3 debug overlay is the only screen-space overlay in missions and is compiled only in debug builds.

### 1.3 Glass projection algorithm
Each cockpit defines `GlassRegions` (meshes or quads representing each pane). Glass HUD content is drawn into a `GlassHudViewport` (a transparent `SubViewport`) and displayed on the glass surfaces via an unshaded, additive material, depth-tested so interior geometry in front occludes it.
For every world-anchored element (target frame, marker, danger zone point):
1. Cast a ray from the **eye** (`Camera_Eye`) toward the world point.
2. Intersect it with the glass region meshes. If it hits glass, convert the hit to glass UV and draw at that location in the HUD viewport.
3. If it hits a strut, the frame, or no glass: the element is **occluded** (struts create genuine blind spots) and, for tracked threats, an **edge indicator** is drawn on the nearest glass edge pointing toward the target.
Frames update every frame with smoothing. Pool all widgets; cap simultaneous tracked targets at **16** (distance and threat prioritised).
Free-look moves the pilot's head relative to the glass, so the HUD slides across the window as it would in a real cockpit; the stabilisation option (1.9) reduces this.

### 1.4 Glass HUD elements
Reticle and lead indicator; compass strip; speed readout; target frames and part frames (1.6); edge indicators; ground danger zones; structural analysis overlay; wireframe vision overlay; shield hex ripples; warning banners and phase title cards (1.7); objective and friendly markers; lock-on warnings; subtitles (optional mirror).

### 1.5 Enemy health removal (hard rules)
- No widget, screen, banner, tooltip, log, or tutorial text may show enemy health as a bar, number, fraction, or percentage. This includes bosses, parts, minions, and enemy mechs.
- **A UI audit test:** every HUD widget class declares `reveals_enemy_health: bool`; the test fails if any widget in the release widget registry is true.
- **How the player reads enemy condition instead:**
  - *Visual state:* each monster part has at least 3 distinct visible damage states (wound shader intensity, cracked or missing plates, limping, steam, ooze, exposed core). Enemy mechs show smoke, sparks, missing plates, dented armor, dangling parts, and venting coolant. Add a test that each damage tier has a distinct visual flag in the part definition.
  - *Behavioural state:* limping, slower or more desperate attacks, enraged trait triggers, collapse and stagger.
  - *Audio state:* breathing, pain sounds, mechanical failure sounds.
  - *Event cues (banner + sound, no numbers):* `ARMOR_BREACH`, `PLATE_LOST`, `PART_SEVERED`, `WEAPON_DISABLED`, `LEG_DISABLED`, `CORE_EXPOSED`, `STAGGERED`, `COLLAPSED`, `REGENERATING`, `ENRAGED`, `PHASE_SHIFT`. Defined in `ConditionEvent` data with banner text, colour, audio cue id, priority, and cooldown (to prevent spam).
- The **adaptation readout** (resistances by damage category) stays as scan intel on S3 (not health). Phase announcements ("PHASE 2") remain as title cards.

### 1.6 Vision assist (Evangelion-inspired, original design)
Tiered by the equipped **head/sensor module**:

| Tier | Features |
|---|---|
| **Basic** | angular corner-bracket target frames (type tag, size class, threat rating, distance; **no health**), reticle lead indicator, edge indicators |
| **Advanced** | part frames (head, limbs, tail, plates, weak points; locked part highlighted; frames update on break/sever), predicted movement path, incoming projectile arcs, ground danger zones, lock-on warnings |
| **Elite** | structural analysis overlay (buildings coloured by integrity, collapse warnings), wireframe vision through smoke/fog/rubble, extended scan range and speed, multi-target priority marking |

- **Target frame animation:** frames snap on with a quick scan-line animation; they use hex-pattern fills sparingly and an angular, bracketed look.
- **Danger zones:** hex-patterned ground projections (stomp ring, sweep arc, spit landing, acid pool) that **fill as the telegraph timer runs** (driven by the attack telegraph data in v2 11.3). The projected shape must match the true hit shape (tested).
- **Degradation (from sensor damage, weather, smoke, ECM):** flicker, dashed frame lines, latency in frame position, and **estimated** markers (`EST` tag, wider uncertainty) in fog/sandstorm/smoke. ECM and heavy smoke can break lock-on and hide frames.
- **Friendly and objective markers** in cyan.
- Part frames must never cover weak-point markers; frames shrink and fade when the target is close.

### 1.7 Alert language and presentation
- **Warning banners** (WARNING, TARGET LOCKED, LOCK WARNING, PHASE 2, etc.): full-width, hatched edges, heavy serif or condensed display font (SIL OFL licensed alternative only), colours escalate orange to red with danger. Priority queue with anti-spam cooldowns; maximum 2 banners visible at once.
- **Phase title cards:** bold cut-in overlay at phase changes; quick fade, **no time scaling**.
- **Mixed-language style:** short technical English labels, with optional secondary-language labels as pure decoration via localisation tables. All strings go through localisation.
- **Countdowns:** timers for timed events (evacuation, emergency power, intercept distance).
- **Sound-only comms:** a black window with speaker name and waveform; no portraits.
- **Colours:** amber primary, green secondary, red danger, cyan friendly, with an orange emphasis for alerts (palette in `data/art/palette.tres`). Colour-blind-safe alternates required.

### 1.8 Gameplay hooks
All numeric values are tunables in data.

**Sync ratio (pilot-mech synchronisation)**
- Range 0 to 150%, starts at 80% each mission.
- Gains: perfect block (+4), perfect dodge (+3), weak-point hit streaks (+1 per hit, up to +5 per streak), severing (+6), killing blows (+8), staying undamaged for 10 s (+2).
- Losses: taking damage (scaled by damage), overheating (-10), panel/system failures (-5), long idle at range (-1 per 5 s).
- Effects: below 60%: input smoothing lag (up to 80 ms aim latency) and HUD glitching; 100 to 120%: small bonuses (+5% weapon damage, +5% cooldown recovery); above 120%: stronger bonuses (+10% damage, +10% boost recharge) and a visual glow on the HUD. Shown as a gauge on S4. Unit-test the gain/loss and effect thresholds. **No time effects.**

**Emergency power countdown**
- Triggered when the reactor is below 30% HP or overdrive is active. The mech runs on a reserve with a visible countdown on S4 and a glass warning. Defaults: overdrive reserve 8 s (v2 7.5), reactor-damage reserve 5:00 minutes at reduced output; at 0 the mech shuts down for 5 s. Repairing the reactor above 30% ends it.

**Analysis scan**
- Holding the reticle on a target for `scan_time` (default 2.0 s; Basic 2.0, Advanced 1.4, Elite 0.8) fills in S3: size class, traits, known abilities, resistances. Smoke/ECM interrupt it. Scanning never slows time and does not block firing.

**Pattern readout**
- In Advanced and Elite tiers, a small label near the target frame names the monster's current attack (from `AttackPrimitive.display_name`) once its telegraph begins (Full density mode only).

**Briefing consensus screen**
- The briefing shows three analysis modules (A, B, C) each giving a confidence estimate for monster size, element, and threat. They agree more with Scout Intel purchased (v2 5.5). Values are generated deterministically from the mission seed plus noise that shrinks with scouting.

**Pilot vitals**
- A cosmetic panel on S7 (heart-rate and stress readouts reacting to damage and sync). Purely visual.

### 1.9 Density modes and readability
- **HUD density:** Minimal (reticle, warnings, essential markers), Standard (frames, edge indicators, danger zones), **Full Analysis (default)** (everything above). Changeable in settings.
- **Readability:** HUD brightness, scale (renders the glass viewport and screen text at larger sizes), contrast, outline thickness, colour-blind palettes, mirror subtitles on glass, **HUD stabilisation** (reduces glass parallax during free-look), reduced flicker/glitch effects, and a **photosensitivity limit** (no more than 3 full-screen flashes per second).

---

## 2. Cockpit System

### 2.1 Cockpit as a slot
Cockpits are a purchasable, installable item type (`CockpitDef`) in their own slot (separate from the torso). They appear in the shop and hangar and can be sold. They have no affixes or rarity-based stats; rarity/price tiers only vary by cockpit type and cosmetic finish.

### 2.2 `CockpitDef` data
`id`, `name`, `price_tier`, `scene` (interior), `glass_regions[]` (each with mesh, HP, crack seed, area), `strut_meshes`, `eye_transform`, `view_coverage` (derived horizontal/vertical degrees visible from the eye within head-turn range), `screen_layout` (see 2.3), `panel_layout` (positions of the standard v2 7.3 controls), `exposure_multiplier` (derived, see 2.5), `lights`, `cosmetic_style`.

### 2.3 Required screens (identical in all cockpits)
Every `CockpitDef` must implement **all** screens S1 to S7 and the full set of v2 7.3 panel controls, with the same hotkey mirrors. Only **positions, sizes, and arrangement** may differ, chosen to fit around the windows. **Automated tests per cockpit:**
- all required screen ids exist and have a mesh and viewport binding;
- each screen's minimum angular size is met from the default eye position (readability);
- each screen is visible from the default eye position without occlusion by struts or panels (raycast test) and within a defined comfortable look-angle limit (S1, S2, S4 within the lower-view zone; S5, S6, S7 allowed in side zones but reachable with head turn);
- every panel control is reachable by the hand cursor in panel mode.

### 2.4 Initial cockpit set (window layouts)
| Cockpit | Window layout |
|---|---|
| **Panoramic canopy** | one huge curved pane with minimal struts; widest view; screens ring the lower rim |
| **Wide visor** | wide, short horizontal window; screens stacked below |
| **Split dual-pane** | two panes with a central pillar (blind spot dead ahead); screens flank the pillar |
| **Quad-pane** | four windows in a grid with heavy framing; screens fit in the frame cross |
| **Dome** | raised bubble with excellent side and upward view, small forward-lower blind area; screens arranged around the dome base |
| **Narrow slit** | tiny armored viewing slit; screens occupy most of the front console |
Target: 6 cockpits for the full game, 3 for the vertical slice (canopy, split, slit).

### 2.5 Glass behaviour
- Each glass region has HP, a procedural crack state (from v2 7.2), and a **shatter state** that removes HUD projection in that region and exposes the pilot to wind, rain, snow, dust, and splash effects.
- `exposure_multiplier` (derived from total glass area relative to a reference) scales how much impact and debris damage reaches the cockpit component via the glass: larger windows (canopy) > 1.0, smaller (slit) < 1.0. This is the **only** gameplay difference between cockpits besides view and HUD space. Cockpit component HP is identical across cockpits.
- Cracks and shattered regions distort or remove HUD content in that region.

### 2.6 View and HUD space
Window size determines how much glass HUD area exists. Targets outside the glass area are shown as edge indicators on the glass edges and as blips on S2. The reticle stays at the glass point aligned with the weapon aim (clamped to a glass region; if no glass covers it, the reticle is drawn on the nearest region edge with an "obstructed" marker).

### 2.7 Customisation
A hangar option to choose HUD density and to pick which secondary readouts show on S7 (rear camera, drone feed, vitals). Further per-widget rearrangement is a stretch goal.

### 2.8 Asset implications
6 interiors share modular parts (panel controls, screens, seat, consoles, cable runs). Per cockpit: window frame and struts, glass meshes, console arrangement, lights. Asset spec updates in section 6.

---

## 3. Enemy Mechs

### 3.1 Overview
Enemy mechs are built from the **same module, component, power, heat, and weight systems** as the player (v2 sections 7 and 9) using `EnemyMechDef` data, so combat is fair and enemy builds can be read from what they carry. They are agile gunfighters in contrast to the slow, telegraph-heavy monsters. No enemy health is displayed (1.5).

### 3.2 `EnemyMechDef`
`id`, `archetype`, `chassis_id`, `loadout_generator` (rules for picking modules by tier, depth, and tags), `pilot_profile` (AI parameters, 3.4), `faction_look` (paint, decals, silhouette variant), `ability_list` (movement kit, supports), `drop_table` (3.7).

### 3.3 Archetypes (starting set)
| Archetype | Role and loadout tendencies | Behaviour notes |
|---|---|---|
| **Skirmisher** | light chassis, SMGs/burst rifles, jump jets | fast strafing, flanks, retreats to heal |
| **Assault** | medium/heavy, shotgun or autocannon, shield arm | closes distance, pushes through damage |
| **Sniper** | marksman/anti-materiel, sensors | holds elevation and cover, repositions after firing, telegraphs with a laser sight |
| **Jammer** | ECM head, smoke launcher, light weapons | blinds your HUD frames and lock-on, supports others |
| **Flamer** | flamethrower/napalm, heat-resistant | ambushes at close range, area denial |
| **Siege** | heavy, mortar/rocket launcher, slow | long-range barrage, exposed when closed on |
| **Repair support** | repair welder, shield projector | repairs allies, high priority target |
Full game: at least 7 archetypes, 3 chassis silhouettes per weight class (9 total); vertical slice: 3 archetypes, 3 silhouettes.

### 3.4 Pilot AI
Utility-based AI with states: `Approach`, `Strafe`, `TakeCover`, `Flank`, `Retreat`, `Reposition`, `FocusSupport`, `Evade`, `UseAbility`, `Reload/Vent`, `Disabled`, `Eject`.
**Parameters per tier** (`PilotProfile.tres`): `reaction_time`, `aim_error` (degrees, shrinking with distance and tier), `lead_skill`, `aggression`, `courage`, `evade_skill`, `coordination`, `cover_use`, `ability_use`.
**Tiers:** Rookie, Regular, Veteran, Ace, Rival.
**Rules:**
- AI uses the **same movement kit** (cruise/sprint, boost dash, jump jets, slide) with the same fuel, cooldown, heat, power, and ammo rules.
- Perception uses line of sight and sensors; smoke, fog, and ECM reduce it. AI cannot see through terrain.
- AI uses buildings for cover and may destroy cover.
- **Fairness constraints (unit-tested):** minimum `reaction_time` floor (default 0.25 s) on dodging and reacting to your fire; accuracy cap by tier and distance; **all dangerous actions are telegraphed** (lock-on warning on the glass HUD with a defined duration before a missile launch, weapon charge glow and sound before heavy shots, sniper laser, melee windup); no damage from unseen, unwarned sources beyond unavoidable ambient hazards.
- Enemy mechs can use supports at Veteran+ (limited: one airstrike or smoke per fight), always telegraphed.

### 3.5 Damage and defeat
- Same components and effects as the player (v2 7.4), without a displayed health value; condition is visual (smoke, sparks, missing plates, dangling arms) plus event cues (1.5).
- **Defeat conditions:** reactor destroyed, cockpit destroyed, or structure destroyed (mech explodes or collapses), **or** for Veteran+ non-Rival pilots at low structure: **Eject** (pilot capsule launches; the mech becomes a wreck; counts as defeated).
- **Disabled state:** if both legs are destroyed, the mech crawls and fights from where it is, or surrenders/ejects per profile.

### 3.6 Squads, missions, and the rival
- **Squads ("lances"):** 2 to 4 mechs with roles; focus fire, flank, suppress, and protect support units.
- **New mission types** (extend v2 5.4):
  - **Duel:** 1v1 in an arena-like district with cover; opponent from the rival or an Ace.
  - **Skirmish:** destroy an enemy squad.
  - **Raid Defence:** defend a convoy or site from raiders (the Defend Site rules plus mechs).
  - **Rival Hunt (stretch):** race a rival squad to a monster; they target the monster first and you when you become a threat.
  - **Ambush:** a mech squad joins mid-mission as an event.
- **Rival system:** per run, a named rival (generated name, pilot profile, chassis, paint) appears at 2 to 3 pre-set nodes. The rival's build **adapts** to the player's most-used damage categories (equips resistances/counters) and tactics (v2 11.7 style: bounded, readable). Defeating the rival yields a guaranteed drop; if the rival escapes, the next encounter is stronger.
- **Allied wingmen:** a stretch goal using the same AI.
- Mech missions use the same node map, payouts, bonus objectives, and no destruction penalty.

### 3.7 Rare module drops
Monsters **never** drop anything (v2 exclusion remains). Enemy mechs may drop **modules** they were equipped with:
- **Defeat drop chance** per mech (data): Rookie 8%, Regular 12%, Veteran 20%, Ace 35%, **Rival 100%**.
- **Clean disarm guarantee:** if a weapon-bearing component (arm, shoulder, back mount) is destroyed while the mech is still alive, **and** the killing blow deals no more than 150% of the component's remaining HP (no massive overkill), that module drops intact. (Tunable `clean_removal_overkill_limit`.) Heavy explosives that overkill destroy the module.
- Drops enter a **salvage selection** on the results screen: up to 3 candidate modules (the guaranteed ones plus rolls); the player keeps **one**; the others convert to money at sell value.
- Modules arrive as normal `ModuleInstance` data (v2 9.1) with rarity and affixes rolled from the enemy's tier and depth, limited to unlocked pool items. Legendary drops are possible only from Ace (low chance) and Rival.
- Drops are a bonus; the shop stays the main source of gear. Test statistical rates and the guarantee rules.

### 3.8 Vision assist and HUD for mechs
Target frames show archetype tag, weapon-class icon, threat rating, distance, and a **lock warning** if it is targeting you (no health). S2 shows faction blips. Missile/laser lock warnings play on the glass and audio. Jammers degrade frames (1.6).

### 3.9 Technical notes
- Enemy AI mechs reuse the mech controller (`CharacterBody3D`) driven by an AI input provider instead of player input.
- Mech vs mech hit detection uses the same component hitboxes and impact system.
- Budgets: up to 4 enemy mechs active plus the monster; AI updates are time-sliced; simulate distant squads at low rate.

### 3.10 Tests
- Pilot fairness tests (reaction floor, accuracy cap, telegraph presence for every dangerous action).
- Bot-vs-bot simulations: baseline player bot beats Rookie/Regular consistently and loses sometimes to Ace/Rival; balance reports.
- Drop rate statistics and clean-disarm rules; determinism by seed; rival adaptation bounds.
- Archetype loadout validity (weight/power limits respected).

---

## 4. Impact System

Goal: weapon, hit, and destruction **feel**, without any time scaling.

### 4.1 `ImpactDirector` architecture
An autoload/service. Every shot, hit, explosion, collapse, footfall, and enemy attack emits an **`ImpactEvent`**:
`{kind, energy (float), tier (0 light, 1 medium, 2 heavy, 3 massive), position, direction, source_id, target_kind (armor|flesh|weakpoint|ground|building|glass|shield), instigator}`.
Subscribers react according to an **`ImpactProfile.tres`** (per weapon, enemy attack, explosion type):
- `CameraImpact`: trauma add, kick vector, FOV punch, duration, directionality.
- `CockpitImpact`: interior light flash (colour/intensity), rattle (charm swing, dust shed, screen jitter), spark showers, HUD glitch burst.
- `AudioImpact`: layered sound ids, duck settings, concussion settings.
- `VfxImpact`: effect ids (muzzle blast, impact burst, shockwave ring).
- `PhysicsImpact`: impulses on bodies, knockback, ragdoll-lite spring kicks on monster joints.
- `DestructionImpact`: shockwave propagation (4.5).
- `HapticsImpact`: gamepad rumble pattern.
Falloff by distance and facing; **budgets** cap simultaneous camera trauma, flash lights, and shake to protect readability and photosensitivity.

### 4.2 Weapon signatures (starting values to tune)
| Class | Signature |
|---|---|
| Gatling / rotary | rising rumble with spin-up, rolling camera shudder, steady muzzle strobe, shell patter; trauma ramps with sustained fire |
| Cannon / autocannon | single hard kick, large muzzle flare and light flash in the cockpit, shockwave ring and ground dust blast |
| Shotgun | sharp punch, wide dust fan, short heavy recoil with arm kick |
| Rifles / burst | crisp recoil per round, small kicks accumulating over a burst |
| Sniper / gauss | long charge hum, massive single crack, strong FOV punch, tracer streak, heavy light flash |
| Plasma | pressure-hum build, searing flash, heat shimmer, scorched impact |
| Missiles / rockets | launch whoosh, smoke trail, interior rumble, bright impact flash |
| Flame | continuous roar, flickering interior light, heat shimmer |
| Melee | windup ramp (arm pull-back, camera dip), forward camera drive on contact, crunch sound, big impact burst |
- Every weapon fires with: **muzzle flash that lights the cockpit interior**, visible **arm/weapon kick**, interior rattle scaled by energy, shell eject effects where relevant, and a **blast of dust/debris/vegetation** on nearby surfaces.
- Projectiles have **visible tracers**, whistle passes, and bright impact flashes so shots can be followed at speed.

### 4.3 Hits on enemies
- **Monsters:** parts receive impulses through spring joints, so limbs recoil and bodies visibly flinch; armor plates ring and pop off at thresholds; wound sprays and impact bursts scale with energy; staggers and knockback come from poise (v2 11.4).
- **Enemy mechs:** knockback impulses on the body, plates fly off, sparks and fluids spray, limbs jolt; destroyed components visibly detach.
- **Hit-type feedback:** distinct sounds and flashes for armor, flesh, weak point, shield, ground, and glass. Weak-point hits get a unique crunch, a bright flash, and a body convulsion. **No damage numbers.** The reticle reacts (brief expansion or colour pulse) to confirmed hits.

### 4.4 Hits on the player
Heavy camera shake with directional bias, spark shower from the cockpit ceiling and panels, light flicker, glass crack growth, HUD glitch burst (diegetic via shader on the glass and screens), a physical stagger (impulse on the mech and a camera lurch), audio muffling, and low-frequency thump. Intensity scales with energy tier.

### 4.5 Destruction feel
- **Staged collapse timeline** (data per building archetype): *crack* (first sound and dust puff) -> *groan* (creaks, subtle sway) -> *shed* (glass and facade fall) -> *fall* (main collapse) -> *dust pulse(s)* -> *settle* (rubble, lingering dust and fires).
- **Shockwave propagation:** a collapse or big explosion emits an expanding ring (radius from energy). On passing: cars hop (impulses), windows burst in a cascade (building cells flagged `window` shatter into glass particles), lamp posts and trees sway, birds scatter, ground tremor adds camera trauma, nearby small debris is displaced.
- **Debris showers:** falling chunks near the mech create impact pings, camera tremor, and dust; **aftershocks:** 1 to 3 secondary low-energy events after big collapses.
- **Readability at distance:** tall dust columns and smoke plumes are visible from kilometres.
- **Fracture quality:** pre-baked patterns (v2 13.2) must produce a size distribution with at least 50% of mass in large chunks and many small shards; hero set pieces use runtime Voronoi (v2 13.2).
- Destruction events feed the ImpactDirector (building mass and drop height determine energy).

### 4.6 Sound as impact
- **Distance delay:** impact sounds arrive after `distance / (343 * delay_scale)` seconds, with `delay_scale` default 4 (so 1 km is about 0.7 s), capped at 1.5 s.
- **Low-frequency layer** (rumble) on heavy and massive events.
- **Music ducking:** -6 dB for about 0.4 s on heavy impacts, with fast recovery.
- **Concussion effect:** after a massive-tier event within a radius, apply a brief low-pass plus ringing tone for about 1.5 s (no time scaling). Settings option: reduced concussion.
- **Contrast beats:** ambient and music dip about 6 dB during telegraphs of heavy monster attacks so the hit lands harder.

### 4.7 Accessibility
Sliders for camera shake, flash intensity, flicker, haptics, concussion audio, and a **Reduced Effects** preset. Gore setting is separate (v2 15). Photosensitivity limits from 1.9 apply.

### 4.8 Impact Lab (dev tool)
Scene `scenes/dev/impact_lab.tscn`: pick a weapon, target dummy (monster part types, enemy mech, building, glass, ground), and tweak every `ImpactProfile` field live with sliders; export values back to `.tres`.

### 4.9 Tests
- Every weapon, enemy attack primitive, and explosion type has an `ImpactProfile` (test).
- Profile values within sane ranges; trauma and flash budgets enforced (test with a stress scenario).
- Shockwave events trigger the expected subscribers (cars, windows, sway).
- Distance delay and ducking math tests.
- Lint test: no `time_scale` usage; no hit-stop utility present.

---

## 5. Data Model Additions (summary)

`CockpitDef`, `ScreenLayout`, `GlassRegion`, `ConditionEvent`, `SensorTierDef` (Basic/Advanced/Elite vision features), `HudWidgetDef` (with `reveals_enemy_health`), `EnemyMechDef`, `PilotProfile`, `RivalState` (saved in run state), `SalvageOffer`, `ImpactProfile`, `SyncConfig`, `EmergencyPowerConfig`. Save-game additions: installed cockpit, rival state, sync is per-mission (not saved).

---

## 6. Updates to the Asset Spec

1. **Cockpits (asset spec 8.1):** replace "cockpit variants" with the 6 cockpit interiors above sharing modular parts (panel controls, screen bezels, seats, consoles) with unique window frames, struts, and glass meshes. Required nodes: `Camera_Eye`, `GlassRegion_*`, `Strut_*`, `Screen_S1..S7` (each with a mesh and viewport binding), `Panel_*` hotspots, `Light_*`. Add them to the asset tests (7.3 in the asset spec).
2. **HUD (asset spec 8.6):** the HUD is shader and `SubViewport` based: widget art is vector/shader-drawn; textures needed: hex pattern, hatching, scanline, phosphor glow, glass dirt/crack overlays for HUD distortion, banner backgrounds, icons for archetypes, weapon classes, damage categories, threat ratings. Fonts: SIL OFL heavy serif or condensed display face for banners, monospaced for data.
3. **Enemy mechs:** the exterior is now on screen constantly, so **mech exteriors move up in priority**: promote asset spec milestone A5 before A6 and make enemy chassis (9 silhouettes full, 3 vertical slice), faction paint sets, and wreck variants part of A5. The same module meshes serve the player and enemies.
4. **Impact assets:** shockwave ring and distortion textures, cockpit spark particles, glass shatter particles and window-burst effects, shell casings, muzzle flash variants per weapon class, dust column flipbooks, plus SFX: layered weapon sounds per class, concussion ring tone, lock-warning tones, scan sounds, banner stingers, impact layers (armor/flesh/weak point/shield), glass burst, rumble layers.
5. **Audio:** add lock warning, scan, banner, and countdown sounds to asset spec 9.3.
6. **Coverage report** adds categories: cockpits, enemy mechs, HUD widgets, impact profiles.

---

## 7. Milestones and Acceptance Criteria

Milestones continue the v2 numbering style with an **X** prefix. Dependencies reference v2 milestones. Each must pass headless load and tests.

**X1. Impact system core** (after v2 M2). `ImpactDirector`, `ImpactProfile`, camera/cockpit/audio/VFX/physics/haptics subscribers (with placeholder content), profiles for all starter weapons, Impact Lab, budgets. *Accept:* profile coverage test, budget stress test, no-time-scale lint, subscribers fire for a scripted shot sequence.

**X2. Diegetic HUD core** (replaces the HUD part of v2 M8). Glass projection, `GlassHudViewport`, screens S1 to S7 with live data, flat overlay removed, edge indicators, degradation effects, readability options, condition events, enemy-health removal audit. *Accept:* UI audit test (no enemy health widgets), glass projection correctness test (a world point maps to expected UV and is occluded by a strut), screens show live data, degradation tests (sensor damage, glass crack), debug overlay only in debug builds.

**X3. Cockpit variants and slot** (after X2, v2 M14 for the slot UI). `CockpitDef`, 3 vertical-slice cockpits then all 6, per-cockpit layouts, glass regions and exposure multiplier, required-screen tests, shop/hangar integration. *Accept:* all cockpit tests in 2.3 pass for every cockpit, exposure math tests, cockpit swap in hangar updates view and HUD space, save/load of installed cockpit.

**X4. Vision assist** (after X2 and v2 M4). Sensor tiers, target/part frames, predictive overlays, danger zones matched to hit shapes, structural analysis (after v2 M6), wireframe vision, ECM and weather degradation, density modes. *Accept:* danger zone shape equals attack hit shape test, tier feature gating tests, degradation tests, frame cap and pooling tests, performance within budget.

**X5. Alert language and gameplay hooks** (after X2). Banners with priority/anti-spam, title cards, sound-only comms, countdowns, sync ratio, emergency power, analysis scan, pattern readout, briefing consensus screen, pilot vitals. *Accept:* sync gain/loss/effect tests, emergency power timing tests, scan timing by tier tests, banner queue tests, consensus determinism test.

**X6. Enemy mech core** (after v2 M5). `EnemyMechDef`, AI input provider, pilot profiles, 3 archetypes, lock warnings and telegraphs, fairness tests, mech target frames. *Accept:* fairness tests pass, bot-vs-bot balance smoke, archetype loadout validity, enemy mechs obey heat/power/ammo, no enemy health shown.

**X7. Enemy mech missions, rival, drops** (after X6 and v2 M18). Remaining archetypes, squads, Duel/Skirmish/Raid Defence/Ambush missions, Rival system with adaptation, drop and clean-disarm rules, salvage selection UI, results integration. *Accept:* drop rate statistics, clean-disarm rule tests, rival adaptation bounds, run-state persistence of the rival, end-to-end bot run including a mech mission.

**X8. Impact expansion (destruction and sound)** (after v2 M6 and M7). Staged collapse timelines, shockwave propagation, window bursts, debris showers, aftershocks, dust columns, distance delay, ducking, concussion, contrast beats. *Accept:* shockwave subscriber tests, delay/ducking math tests, collapse timeline ordering test, performance within budget during a large collapse scenario.

**X9. Polish and balance.** Tune impact profiles in the Impact Lab, tune enemy AI tiers, HUD density defaults, accessibility presets, soak tests. *Accept:* 30-minute soak with no errors, budgets met, all v2.1 tests green, all exclusions verified.

Update the asset spec milestones accordingly (A4 cockpit uses the six cockpit interiors; A5 includes enemy chassis and wrecks).

---

## 8. Assumptions (log changes in `docs/DEVIATIONS.md`)

1. **Default HUD density is Full Analysis**, with Minimal and Standard available in settings.
2. Cockpits differ only in window size/layout and the resulting screen arrangement; the only gameplay effect of a cockpit is its view coverage, HUD space, and glass `exposure_multiplier`.
3. The F3 debug overlay is the only flat overlay and exists only in debug builds.
4. Enemy mechs use the same module pool as the player, restricted to what the generator and unlock state allow.
5. All numbers (sync gains, drop rates, delays, budgets) are starting values to tune by feel.
6. Rival Hunt and allied wingmen are stretch features; the architecture must not block them.

---

## 9. Definition of Done

- No enemy health is shown anywhere in a release build (audit test green); the entire in-mission HUD is diegetic.
- Every cockpit has all required screens and controls and differs only by windows and layout; all cockpit tests pass.
- Enemy mechs play fairly (fairness tests pass), appear in the new mission types and as the rival, and drop modules under the documented rules.
- The impact system drives all weapon, hit, and destruction feedback, with profiles for every weapon, enemy attack, and explosion, and budgets/accessibility options honoured.
- No time scaling, hit-stop, collateral penalty, coastal maps, monster-part items, or removed weapons exist in the build.
- `tools/check.sh` passes with all v2, asset, and v2.1 tests; 30-minute soak shows no errors; performance budgets are met.
