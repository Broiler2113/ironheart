# Deviations from the spec

Each entry: what the spec asked for, what was built instead, and why.

## Spec v2

- **v2.1 Built on the v1 game.** Spec v2 is written for an empty folder; it
  is being built on top of the finished v1 fight (same title and
  systems), changing what v2 changes, milestone by milestone. The v1
  entries below still describe the parts v2 has not reworked yet.
- **v2.2 Controls additions.** Section 6 names no key for repair, or for the
  wipers (a panel switch, whose hotkey mirror it leaves open): repair = H
  and wipers = B on the keyboard; on the pad both wait for panel mode
  (M8). The pad's vent (hold Y) comes with the shoulder weapon rework
  (M2), because Y also fires the shoulder weapon. Free look and target
  cycling share the right stick click: a tap cycles, a hold free-looks.
  A pad alt-fire (LB, RB) fires when the button is released, unless it
  was part of the LB + RB shield chord or an LB + D-pad preset chord.
  Fine power adjustment is Ctrl (panel mode) + 1/2/3.
- **v2.3 One more random stream.** RunRng has the spec's six named streams
  plus `combat` (weapon spread, missile offsets, damage rolls), so firing
  never shifts the monster's or the map's numbers. Debris spin draws from
  `fx`, because how much debris spawns depends on the quality tier.
- **v2.4 Folder layout.** `data/`, `scenes/` and `scripts/` keep their v1
  layout (for example `data/city/`, not `data/world/`) until the
  milestone that reworks a system moves its files.
- **v2.5 Movement stats file.** Section 7.1's `MechBaseStats.tres` is still
  `data/mech/mech_stats.tres` (`MechStats`); the module stat resolver
  (M14) will read it as the base.
- **v2.6 Dash on release.** Space (pad A) is a tap-dash or a held jump jet;
  the dash fires as a tap is released (under 0.2 s), so a press that turns
  into a hold never dashes first. This adds the length of the tap (about
  0.1 s) to the dash. Sprint is held (pad: hold the left stick click).
- **v2.7 Movement details the spec leaves open.** Dash charges rebuild one at
  a time (4 s each, slower with damaged legs or low mobility power). Jets
  climb at 22 m/s, easing into a hover over the last 10 m below 40 m above
  the takeoff point; they need fuel, refill on the ground only and share
  the dash's limits (not while venting or with the legs destroyed). The
  air slam needs a quarter second in the air, so stepping off a kerb does
  not slam. Air control is 30% of the ground acceleration. Weight classes
  (which modify acceleration, turn rate and charges) come with weight in
  M2 and the leg modules in M14; plowing with the 7.1 rules in M6.
- **v2.8 Field of view.** The setting is the horizontal field of view on a
  16:9 screen (100 by default, 60 to 120); the camera keeps its height,
  so wider screens see more at the sides. It is saved under a new key, so
  v1's vertical value is not read as horizontal.
- **v2.9 Motion blur.** In (user request, `MotionBlur`): the world smears in
  dashes, fast turns and big swings as on film (1/50 s shutter at any frame
  rate); the cabin, the glass and the smoke stay sharp. A setting turns it
  off; Ultra's MSAA resolves too late for it.
- **v2.10 Greybox arena.** M1's flat arena is the v1 arena without the city
  (`Arena.build_city = false`) with the target dummy; `mech_movement` runs
  there.
- **v2.11 Rigid-body budget.** The quality preset's `debris_cap` now caps
  every awake rigid body, not just the debris pool: the pool gets the cap
  minus `DebrisPool.PART_RESERVE` (8), the most the monster can shed (two
  arms, the tail, four back plates). v1 let these go over the cap by a few.
- **v2.12 Starter arm weapons.** Section 7.7 lists weapon families, not a
  starter set; M2 ships six, each with one alt-fire: rotary cannon (alt:
  focus burst, 14 tight rounds), plasma bunker (charged plasma; alt: the
  pile bunker), burst rifle and marksman rifle (alt held: zoom, tighter and
  harder rounds), autocannon (alt: an airburst shell fused half its blast
  radius short of the crosshair) and double-barrel shotgun (alt: a slug
  worth the whole blast). The plasma bunker is v1's left arm, so the pile
  bunker moved from its own button to the left alt-fire (Mouse 4 / LB),
  where section 6 puts alt-fires; the grapple struggle and the finisher
  still use melee and the left alt-fire. Until the hangar (M14), F1 and F2
  cycle the arms through the six.
- **v2.13 Shoulder pods lock by themselves.** Missiles lock onto the
  targeted part while it stays in the lock cone and the salvo grows while
  locked; E (a tap of pad Y) fires, homing if locked. Holding pad Y vents.
  The part under the crosshair becomes the target; a Tab pick holds inside
  the lock cone, and for 1.5 s anywhere so Tab can step through parts out
  of view.
- **v2.14 Weight, power and overdrive numbers.** The spec gives the rules
  but not the numbers: capacity 100 t (Light under 60%, Heavy over 85%),
  acceleration x0.7 / x1.4, turn rate x1.15 / x0.85, one dash charge more /
  less, stagger x1.3 / x0.7; over capacity, an escalating strain cuts top
  speed (10% at 110%, 30% at 120%, at most 75%). Reactor output 100; a draw
  above it scales every power multiplier by output / draw. Overdrive lasts
  8 s (speed x1.2, fire rate x1.35, dissipation x2), then the meltdown adds
  half of max heat and halves dissipation for 6 s; the spec's "partial
  shutdown risk" is the overheat that heat spike causes on a hot mech.
  The spec sets no recharge; it is 45 s.
- **v2.15 Sweeps against closing surfaces.** Projectile sweeps start
  `ProjectileManager.CLOSING_SPEED` (100 m/s) times the frame behind the
  round after its first frame, so a surface closing at up to 100 m/s
  cannot pass a round between two sweeps. A round that bursts at the end of
  its life (airburst, a missile that lost its target) damages monster and
  mech hitboxes in its radius; a round that struck something still splashes
  only the world around it, as in v1.
- **v2.16 Performance pass.** Measured on lavapipe (Spec v1 item 47): a steady
  frame on the old default (High) took 463 ms, the first arena frame 10.5 s.
  - Medium is the default tier (the spec's 60 FPS mid-range target); the
    tier is saved under `video/tier`, so a saved High from before starts on
    Medium once.
  - High drops MSAA and depth of field and keeps SDFGI, SSR, SSAO and
    volumetric fog. (Far depth of field is gone from Ultra
    too since 2026-12-28: it cut straight edges through smoke.) Low and Medium use two
    shadow splits, High and Ultra four (`QualityPreset.shadow_splits`).
  - Cheaper renderer settings in `project.godot`: half-resolution GI, SDFGI
    probe rays and cell size, SSAO and SSR roughness quality, a 48-cell
    volumetric fog grid, 32 SSR steps, no SDFGI occlusion.
  - Console screens redraw at 20 Hz, staggered, not every frame.
  - The windshield shader skips each film while its amount is zero, and
    neither screen-space shader builds mipmaps of the screen any more (the
    lens dirt samples four wide taps instead).
  - Static pieces that share a material are merged into one mesh
    (`MeshUtil.batch`; `from_scene` since the models are real): cockpit, mech body and weapon mounts, roof props.
    Props stop drawing past 450 m.
  - Start shows a loading screen; the arena fills every effect pool and
    fires each effect once behind it, so shaders compile before the fight
    rather than at the first hit. (The synth sounds baked at the first start
    are gone: every sound is a recording since P7e.)
  After: 174 ms steady on Medium (318 ms on High), first frame 3.7 s.
- **v2.17 M3 is v1's monster plus two damage types.** v1 already had parts
  with HP, armor, weak-point zones, severing into rigid bodies, poise and
  stagger, leg collapse and a weighted overall health. v2 adds plasma (the
  plasma bunker) and fire (burning ground) damage with per-part
  multipliers; melee counts as its own category for adaptation. The
  `on_broken` / `on_severed` behaviours stay rules in `MonsterDamageModel`
  keyed by part role (severable, regenerates, core, plates) rather than
  per-part data, until the generator (M17) needs other plans.
- **v2.18 Attack fairness.** `AttackValidator` checks a moveset at the
  hardest telegraph and the fastest phase: telegraph and recovery minimums
  per shape (`attack_rules.tres`), combos of at most 4 hits with a minimum
  follow-up windup, a distinct sound and pose/effect per telegraph, and a
  bot dodge simulation (react after 0.3 s, dash then sprint, five
  directions, any start time). The spec's "telegraph scaled by relative
  speed" is the simulation itself, which uses the real distances and
  speeds. The dash's invulnerability window is not counted. It runs in tests
  (no generator yet); the core beam is the explicit armor check (cover or
  the shield). It found three unfair attacks, now retuned: the roar can be
  boosted through like the stomp, the wounded rage winds up 0.9 s (was
  0.7), and combo follow-ups wind up at 0.6 of the first hit (was 0.45).
- **v2.19 Adaptation and phases.** Damage adaptation follows 11.7 with a
  30 s window, a 50% share threshold, 0.025/s build, 0.02/s decay and a 40%
  cap; the HUD and monster screen show the meter and a cue plays at half
  and full. Behaviour adaptation (feints) is not built; the v1 pressure
  meter already closes in on a player who camps at range. Phase rules key
  on `MonsterStats.final_phase()`, so two thresholds make the 3-phase
  template; the hand-made monster keeps v1's four (apex-style).
- **v2.20 Mech damage between missions.** After a won mission the run keeps
  component HP, armor, structure and repair charges (`RunState.mech`, save
  version 2); acid burns and a repair in progress end with the mission, and
  carried damage starts without the destruction effects. Nothing starts a
  multi-mission run until the node map (M18).
- **v2.21 M6 on top of v1's city.** v1 already had cell buildings, the
  time-sliced connectivity pass, debris caps and rubble. v2 adds damage
  stages (cracked and exposed rebar tint the cell; a building down to its
  columns and slabs is the skeletal frame), fracture patterns baked by
  `tools/gen_fracture.gd` (8 Voronoi-style sets of 9 shards, shared by all
  archetypes) that size the debris of broken cells and landing sections,
  and plowing (`PlowRule`): from 40 m/s the mech smashes through buildings
  up to 30 m plus 0.4 m per m/s over that, up to 30% more with a full
  load; a damaged building counts as tall as its standing share. A boost
  plows about 65 m; downtown towers block. Not built then: interiors behind
  broken walls (since 2026-12-28 they are, see "Rooms and people"), and runtime Voronoi shatter for hero set pieces.
- **v2.22 M7 world sims on the CPU.** Fire is a 2D cellular automaton
  (`FireGrid`, 4 m cells, stepped 4 times a second); a newly burning cell
  away from the drawn fires gets a `Fire` node, so the visible and damaging
  fires stay capped at `max_fires`. Smoke is a CPU 2D density grid
  (`SmokeGrid`, 12 m cells, wind advection) drawn with the existing
  particle smoke and FogVolume dust, not a compute shader and froxel
  volume; lock-on integrates it between the mech and the monster. Utilities
  (`UtilityGraph`): the plant is off the map's west edge, the substation's
  transformers are the only substations, so districts farther than 250 m
  from them are fed straight from the plant and never go dark; gas mains
  join the fuel tanks and pumps. No traffic: parked cars only. Burning does
  not damage building cells (fires hurt what stands in them).
- **v2.23 M6 fixes found by the playthrough.** Fracture-shaped chunks of a
  single broken cell mostly came out at the old 2.8 m maximum, over the
  2.5 m size at which debris hurts, and a tail sweep batted them into the
  mech at 60 to 100 m/s (3000 damage in 0.2 s). Single-cell chunks now stay
  under 2.4 m and one chunk deals at most `debris_damage_max`. A shove
  (knockback) no longer plows; only the mech's own drive does, and plowing
  costs at most `plow_damage_max` per contact.
- **v2.24 M8 panel.** Panel mode (hold Ctrl / Back) eases the head down to
  the console and moves a hand cursor (mouse or right stick); LMB or A
  clicks; neither fires nor dashes meanwhile. The panel has the four power
  presets, repair, wipers (guarded switch), coolant vent (latching lever)
  and overdrive (guarded switch), each labelled with its hotkey and doing
  exactly what the hotkey does (`MechInput.press`). Not on the panel yet:
  support switches and the tactical table (support is M16), power sliders
  (Ctrl+1/2/3 fine adjustment stays a hotkey), a reload lever (no weapon
  reloads by hand), the breaker panel (an EMP clears by itself) and the
  extinguisher. A cockpit hit of `panel_break_damage` breaks a random
  control until the mission ends; its hotkey works with no penalty. Sensor
  damage already degraded the HUD (v1's distortion shader).
- **v2.25 Controls and city density (user request).** Spec section 6 has
  A/D turn the legs, with the torso twisting up to 120 degrees off them. On
  request A/D now walk the mech left and right, W/S walk where the cockpit
  faces, the legs swing round under the cockpit at their turn rate, and the
  cockpit turns all the way round (`torso_yaw_limit_deg` 360; under 180
  restores a limit). The actions are `strafe_left` / `strafe_right`. Bots
  keep the legs-and-torso model. The city is packed: 56 m blocks, 22 m
  streets, blocks split into one, two or four lots, 50 to 64 buildings
  (was 14 to 24) and fewer parks; the central avenue and plaza stay clear
  for the fight. On Medium the opening view went from 742 to 1090 draw
  calls; `perf_budget` still passes.
- **v2.26 M9 damage marks.** The gore, decal, stump, glass gore and
  quality-tier parts of M9 were v1's M9 (`test_vfx` covers gore Off and the
  pool caps). New: `DamageMarks` (32 marks a plate or joint, merging when
  full) on seven mech armor plates (one per component, thin slabs over the
  body) and on the monster's skin meshes, keyed by the joint a hitbox
  rides on rather than by part, so marks stay put while limbs bend. Mech
  plates fly off as debris (a chunk never hurts the mech that shed it)
  when their part loses its armor or is destroyed, since mech armor has no
  HP of its own; they come back with a repair. Plates are BoxMesh slabs
  subdivided every 0.5 m, not tessellated: a dent near an edge can open a
  seam. Monster back plates already detached (v1). Mark sizes are visual
  constants in code, not tuning. Marks show only where the hit point is
  near the mesh surface (hitbox shapes follow the meshes).
- **v2.27 M10 audio.** v1's M10 already had the manager, buses, synth
  placeholders, music layers, comms static and the glass low-pass (M1 added
  wind with speed). New: rain on the hull (`rain_hull`, Cockpit bus) and
  thunder, driven by `WeatherManager.rain` and `storm`, which stay 0 until
  M13's weather states set them; the External low-pass opens with cockpit
  damage as well as with broken glass (whichever is worse).
- **v2.28 M11 vertical slice.** The slice is the existing city mission. To
  bring the fight to 5 to 8 minutes every monster part's `max_hp` is 0.7
  of v1's (the bot won in 9 to 12 minutes before; now about 5 to 8).
  Headless runs vary, so `playthrough_win` accepts 4:00 to 9:00. "The bot
  can lose" is `playthrough_idle` (a bot that does nothing) and
  `mech_death`; the bot pilot itself plays to win. The 15-minute soak is a
  scenario (`soak`, about 2.5 minutes of real time in `check.sh`) with the
  mech in god mode and the monster at six times the HP, so the fight never
  ends early.
- **v2.29 A mech out of the monster's reach (user report).** The AI sensed
  and hit by flat distance, so with the mech on a tall roof it stood below
  swinging ground blows that still landed through the air. Now blows,
  grabs, charges and ground waves only land while the mech's feet are
  within `reach_height` (20 m) above the monster's. Higher up, the brain
  only picks spit, beam or the EMP roar (`MonsterBrain.reaches`). If the
  mech stands on a building, the monster goes up to that building's wall
  and claws, stomps or charges it until it falls. In phase 1, with nothing
  that reaches the air, it waits under a mech on its jets.
  `monster_perch` checks this.
- **v2.30 Signal lost (user request).** An EMP used to lock only the
  weapons and blank the screens. Now it takes all control, as a stun does
  (movement, aim, jets, shield, wiper), until the signal comes back.
- **v2.31 Debris and marks stay (user request).** Debris chunks (building
  chunks, broken props, shed plates) and decals no longer disappear. A
  chunk that comes to rest, reaches `debris_life` or is recycled at the cap
  is baked into a static MultiMesh (1024 per block, no collision), and its
  body goes back to the pool. One still moving is laid on whatever is below
  it. A decal pushed out of the pool becomes a flat textured quad (512 per
  block per kind). The cap still limits moving bodies and projected
  decals. Known limit: a chunk or mark baked on a roof stays where it was
  if that building later falls.
- **v2.32 M12 streaming prototype.** The large city is its own scene
  (`stream_world.tscn`, "Free roam" in the main menu): a 5 x 5 km map of
  downtown, suburbs and industry around two open avenues, with the mech and
  no monster, fight flow or mission yet (M17 brings missions to it). What
  it leaves out for now: the world sims (fire, smoke, utilities), props
  and cars, terrain (flat ground), and the simplified mid-ring collision
  (spec 12.4); between near and far there is only the HLOD, which has no
  collision. Unloaded chunks keep their data; a damaged building keeps a
  `BuildingGrid` record (cell HP and alive flags) and comes back as it was,
  without its rubble pile or loose sections. Generation and each
  building's grid and instance buffers (`Building.prepare`) run on the
  WorkerThreadPool; the main thread only adds nodes, a step at a time
  within `commit_budget_ms` (peak about 2 ms a frame in
  `stream_traverse`). Roof props are made once per kind and instanced.
- **v2.33 M13 weather.** All ten weather states, four seasons and four
  times of day are data (`data/weather/weather_table.tres`). Until the
  node map (M18) and biomes (M19) exist: each fight rolls its own plan from
  the weather stream (scenarios pin clear summer day); the city's seasons
  decide which weathers happen, so sandstorm and ash fall are defined but
  only come up with the desert and volcanic biomes; the forecast is a comms
  line in the intro (and on the debug overlay), not a briefing screen.
  Night has no flares or thermal vision yet: those are a support (M16) and
  a head module (M14); night is dark but the windows, lamps and the
  monster's eyes stay lit. "Monster silhouette hidden until close" is the
  fog itself; lock range is the gameplay part. Damage multipliers by type
  apply to every hit (`Combat.hit`, `Combat.explode`), so the monster's
  fire attacks are weaker in rain and shock is stronger for both sides.
  Lightning strikes the mech or the tallest building near it. Snow cover
  and foliage tint the arena's grounds, pavements, parks and trees (free
  roam: its parks only); there is no snow on roofs or ice yet (tundra,
  M19). The free-roam map has no fight clock, so its weather plan runs
  from the start.
- **v2.34 M14 modules.** Every module, affix, set and relic is data in
  one `data/items/item_catalog.tres` (41 modules: 13 arm weapons, 4
  shoulder, 4 back, 3 legs, 3 torso, 3 head, 5 utility, 6 of them
  legendaries; 12 affixes; 3 sets; 10 relics). Until the shop (M15) and
  loot exist, a new run's inventory holds one of every module, its rarity
  and affixes rolled from the loot stream, so the hangar has something to
  install; relics are in the save and the resolver but nothing grants one
  yet, and their economy effects wait for M15. The hangar is a screen over
  the main menu (slots, the modules that fit, stats, ammo, Launch), not a
  3D bay with the mech in it; modules show on the mech as coloured boxes
  on their slot (arm and shoulder modules as their weapon and pod). The
  flamethrower fires short-lived burning plasma (the PLASMA projectile
  with fire damage) rather than a flame stream; the acid sprayer uses the
  ACID projectile. Thermal vision makes the monster's hide glow and drops
  fog on it (a copy of its skin shader with fog off) and locks through
  smoke and weather; there is no separate thermal screen mode. Sets are
  three (Pyro, Siege, Stormcaller) of four pieces each. Ammo types change
  bullet and shell arm weapons; missiles and energy weapons ignore them.
  Two shoulder racks fire as one pod (the first rack's missiles with both
  racks' ammo and salvo). The new arm weapons reuse the existing trigger
  behaviours and alt-fires: the hand cannon and the Equalizer reload by
  themselves (no cockpit lever, no fan burst), the gauss rifle's and the
  siege cannon's alt is a zoom (no overcharge), the minigun has no
  spin-hold alt, and grenades lob but do not bounce or stick (airburst
  alt). Module tags use the spec's list plus acid. Scrap (a relic effect
  for M15) comes from destroyed buildings, never from monster parts.
- **v2.35 M15 economy and shop.** Until the node map (M18, v2.39): every won
  mission is one step deeper, three missions make a region (the shop
  refreshes on entering one), and the main menu's New run / Continue lead
  to the hangar, whose Launch starts the next mission in the one arena.
  "Quick fight" is a fight outside any run. A run's mission cannot be
  restarted; quitting mid-mission goes back to the last save (before the
  mission). Repair charges come anew each mission (only damage carries).
  The reroll counter `n` counts paid rerolls since the last automatic
  refresh (spec 8.5 says it resets "on any refresh", which would keep every
  paid reroll at the base cost). The Black Market is a `Shop` with
  `black_market` set (a sixth, cursed slot at a discount, no rerolls); it
  is generated and tested but only a node (M18) opens one. Support calls
  (M16) are not in the shop yet; its non-module items are relics and five
  consumables (repair kit, coolant, ammo pack, power cell, armor patch),
  which work as stat bonuses for the next mission rather than items used
  during it. Shop cards compare against the equipped module in text (no 3D
  hangar preview). Loadout presets (5.5) are not done. Relics count as
  Rare and consumables as Common for display only; pity counts modules.
- **v2.36 Adaptation is all or nothing (user request).** Spec 11.7 lets
  resistance build gradually up to 40%. Now the meter still fills and
  drains the same way, but a category takes full damage until its meter is
  full, then 50% (`adapt_cap` 0.5), and back to full damage once it drains.
- **v2.37 M16 supports.** The twelve vertical-slice supports are Carpet
  Bomb, Napalm Pass, Precision Strike, Artillery Barrage, Smoke Shells, EMP
  Shell, Flare Shells, Attack Drone Swarm, Repair Drone, Supply Drop, Danger
  Close and Hail Mary. Not built yet: the ground/trap category (harpoon
  helicopters, demolition charges, missile trucks, tanks, mines,
  barricades), the orbital laser, kinetic rod, scout, shield, sniper and
  decoy drones, the lure, jammer, seismic scan, fire-fighting aircraft and
  the Evacuation call (no evacuation missions before M18). Support mods
  (affix-like upgrades) are not built; a support's rarity is fixed in the
  catalog, not rolled. `cockpit_control` is not a field: every slot is a
  guarded switch (SUP 1-4) mirroring its hotkey. The monster damages
  supports only by intercepting (spitting down) aircraft and drones; ground
  units would be its other targets once there are any. A fourth slot (the
  Extra Support Slot relic) gets a fourth action, support_4 (T), with no pad
  binding (the D-pad holds three). The deck is the first support_slots of
  the supports owned, so the hangar's Supports tab reorders rather than
  equips. Map placement marks a point on the TACTICAL screen at the
  mech's height; MAP supports fall back to the reticle without a mark.

- **v2.38 M17 procedural monsters.** Every body plan keeps the hand-made
  monster's twelve part ids (head, jaw, arms, tail, four plates, legs,
  core): a plan changes the layout (a quadruped's arms are its forelegs, a
  serpent's legs are two ground coils), the names on the HUD and the
  banned attacks, so the damage model, AI conditions, grapple and bot need
  no per-plan code. Severing a quadruped's foreleg does not topple it. Body
  plans are sub-resources of `data/monster/monster_gen.tres`, not separate
  `BodyPlan.tres` files, and there is no `AttackPrimitive.tres`: the
  generator works from the existing `AttackStats` attacks (two new:
  fire_breath and shock_aura) and validates each one it builds. Built:
  biped, quadruped, serpentine; Small, Medium and Large; six abilities
  (acid, fire breath, electric aura, EMP screech, rampage charge, plasma
  core) and seven traits. Not built: flyer, hive and amphibious plans, the
  Colossal class (stages, climbing), and the burrow, leap, summon and spore
  abilities, which need AI sub-states. A part type's weak point is a
  damage-type weakness on the whole part, not a new hit zone. Small
  monsters "dodge" by sidestepping across the line of fire every few
  seconds, not by reacting to shots. Until the node map (M18) the size
  class is rolled from the region's weights, not the node's difficulty.
  Generated monsters are not saved: a run regenerates the mission's monster
  from hash(run seed, mission). Quick fight and the scenarios keep KORVAN,
  the hand-made 4-phase monster (the apex template). Scout Intel is a
  hangar tab (Briefing) until the briefing screen of M18.

- **v2.39 M18 node map and missions.** The map is generated from
  hash(run seed, "map") (the map stream's own seed) and rebuilt on load, so
  a save keeps only the path taken. Its lanes are linked to the same or a
  neighbouring lane (paths can cross). Every mission is fought in the one
  arena city (about 600 m across), not on maps of 3 to 8 km with the
  monster 1 to 3 km away: a Hunt's monster walks in during the intro and
  the radar tracks it (no destruction trails). A contract's site, convoy
  point or landmark is a beacon behind the mech; the monster heads for it
  whenever the mech is farther than the contract's `engage_range`, and
  wrecks a site or stalls convoys just by standing within its radius (no
  attack animations against the site, no convoy vehicles). The Evacuation
  support call does not exist yet (M16 deferred it), so nothing speeds the
  convoys. Survive's "relentless" monster attacks more often. Bonus
  objectives are one per mission, from clean kill (sever 2 parts), swift
  kill, no field repairs, and a Defend site kept whole; there is no
  "no repairs used" across missions. The node preview's biome is always
  the city until M19. Size class follows the node: rolled from the
  region's weights, an Elite one class up, the Apex the large class (the
  Colossal class and the hand-made 4-phase apex monsters are M20), Elite
  and Apex monsters tougher by multipliers. Events are four text events
  with money, repair, relic and damage outcomes; their damage never takes
  a part below 1 HP. The briefing screen is the hangar's Map tab (preview
  of any node) and Briefing tab (the pending mission and Scout Intel); the
  hangar's other tabs stay open at every node. Winning the Apex Hunt ends
  the run as complete (no run summary screen or meta rewards before M20).
  Grapple and finisher reach is now measured from the mech's upright line
  (cockpit down to the feet) instead of the cockpit alone: a downed
  Medium or Small monster lies below the cockpit's 18 m reach, so its
  finisher could never be offered. The bot scales its stand-off, flank
  and close-in distances to the monster's size; against the smaller
  generated monsters it hits far less often (about 20% against KORVAN's
  80%), so their fights run longer than their HP suggests. It does not
  beat Medium serpents (it cannot wear the coils down) or large monsters
  with the Armored, Thick hide or Regenerator traits, even in 25 minutes
  of god mode; the end-to-end `run_full` scenario therefore plays in god
  mode against large bipeds without those traits and without the Apex
  multipliers: it checks the run's flow, not the bot's odds (balance, M21).
  Fixed in passing: generating a monster scaled the generator's shared
  base stats' attack intervals and crush heights in place (each monster
  after the first came out faster), and shop cards for supports crashed
  the card text.

- **v2.40 M19 biomes.** All seven biomes of 12.2 exist (`BiomeDef` per
  biome in `data/world/biomes/`), but every one is fought in the arena
  city (about 600 m across) rebuilt with the biome's layout overrides,
  not on a heightfield terrain: there are no hills, dunes, cliffs, rivers
  or canyon corridors. Mountain and canyon peaks are rock frustums
  standing on city blocks (the outermost blocks first, so the canyon's
  walls flank the map), and the mining town, village and oil town are the
  same street grid with fewer, smaller buildings. The streamed free-roam
  world stays a city. Forest is houses, dense park trees, a little fog and
  drier ground (fire spread through `FireGrid`); its trees break like any
  prop (no felled physics trunks), and villages carry whatever mission the
  node rolled (no forest-only evacuations). Mountains: snow slabs on the
  peaks' slopes slide as debris chunks when a blast or a heavy footstep
  reaches `avalanche_force` (no avalanche path left in the terrain).
  Monster AI does not plan routes around peaks; it walks around them like
  buildings. Tundra: frozen lakes are grids of ice cells that crack and
  break under impacts; broken ice is water that slows (nothing falls
  through). Cold heat dissipation and blizzards come from the winter
  weather it always rolls. Volcanic: eruptions are timed per vent, warned
  over comms, throw rocks and burn; lava pools are discs that grow with
  each eruption (no flowing lava); ash fall is a weather the biome rolls.
  Desert oil fields: pipelines are rows of fuel tanks along streets, so a
  blast chains along them; no derricks, refinery or dunes; sandstorms and
  heat waves through its weather weights. Swamp: mud patches slow both
  sides; denser fog and wet ground stand for the canopy and fire
  resistance; ambusher monsters are four times as likely. Dam and canyon:
  the dam is a building across the north end; losing `dam_breach` of its
  cells floods everything south of it to `flood_depth` over `flood_rise`
  seconds, a flat level rather than a shallow-water sim. The rising water
  slows both sides, damages them while it rises (armor takes its share, so
  it is a surge, not a steady drain) and puts out fires; debris does not
  float. Region pools: city everywhere; forest and swamp in regions 1 to 2;
  mountains and tundra in 2 to 3; desert in 2; volcanic and dam in 3.
  Captures got an "aerial" setup token. Fixed in passing: the shared
  frustum mesh (rubble piles, the map edge rubble, now the peaks and vent
  cones) was wound inside out, so its faces were culled from outside.

- **v2.41 M20 meta, Heat, apex, flyer/hive, content.** Meta-progression
  (`MetaConfig`, `MetaUnlock` in `data/game/meta.tres`, `MetaState`): pilot
  XP per node, kill, region and win, times the Heat bonus; levels unlock
  two more chassis (stat packages, no new body), eight pilot perks (two picked
  per run), six paints (the hull colour), eight modules entering the shop
  pool, and Heat levels 1 to 8 (each opened by winning at the one below).
  The meta save loads when the main menu opens, not in an autoload, so
  unit tests and scenarios start from a clean pilot (scenarios write theirs
  to `user://test_saves/`). A run ends into the meta record on a win, a
  loss or the hangar's new Retire button (press twice). Heat modifiers are
  run penalties stacked one per level: monster HP (twice), speed and damage,
  thinner shop rarity, dearer repairs, less starting money, and faster
  adaptation; Heat never raises the adaptation cap, which stays at the
  user's 50% (v2.36). No cosmetic cockpit trinkets or pilot portraits.
  Apex monsters: three hand-authored `ApexDef`s (Vorgath biped, Skarn
  serpent, Gravemaw quadruped) on the Large size class (no Colossal size
  class exists), four phases at 75/50/25%, each phase change setting off a
  set piece (quake: the nearest buildings lose their ground floors;
  firestorm: a ring of fires around the mech; barrage: smoke-marked rock
  falls; emp) with its own comms line, replacing the generic phase line.
  The Apex Hunt node no longer scales a generated monster
  (`apex_hp_mult` / `apex_damage_mult` removed from `RunMapConfig`).
  Flyer plan: a biped frame with membrane wings that hovers at
  `fly_height` between attacks and for ranged attacks (its movement
  collider is off while airborne, so it passes over buildings) and lands
  to melee; it never fights fully airborne and does not dive-bomb. Hive
  plan: a quadruped frame whose armour plates are glowing brood sacs that
  fire `brood_swarm`, a volley of homing missiles; it does not spawn
  minion monsters. Content pass toward 9.3's full targets: 84 modules
  (24 arm, 8 shoulder, 12 back, 11 torso, 8 legs, 9 head, 12 utility),
  10 legendaries, 28 affixes, 5 sets, 33 relics, 10 consumables. Short of
  the targets (40 arm bases, 40 relics, 30 legendaries, 40 affixes, 6
  sets). New weapons are number variants of existing behaviours, sharing
  the base weapon's model and sound. Comms got a line per biome at the
  fight start. The pilot's level and unlocks show on RUN COMPLETE / RUN
  OVER and on the main menu's Pilot screen.

- **v2.42 M21 polish, balance and release (1.0.0).** Balance runs
  (`tests/balance/balance_runs`, report in `docs/BALANCE.md`) use the
  starter build at every depth (no shop purchases between fights, so deeper
  regions test an under-built mech) and a bot tuned on the v1 large biped:
  it beats every large monster, in 3 to 7 minutes (once under the 5 to 8
  minute target; no HP was retuned on that basis, since a bot's clear time
  against a generated monster is not a player's), and fails against small
  and medium ones. The runs found small monsters fighting under the mech's
  guns (the torso could only pitch 25 degrees down, and a 6 to 12 m monster
  at 30 m sits 35 degrees below the cockpit): the pitch limit is now -35
  degrees, and the bot keeps a longer stand-off, leads for the torso
  spring's lag and punches or air-slams a monster below its guns, but it
  still rarely beats small monsters. Spec 19's depth scaling is the size
  class roll per region (bigger monsters deeper), Elite and Apex nodes and
  Heat; there are no per-depth HP, damage or speed multipliers and no extra
  traits or abilities with depth. The 30-minute soak runs the existing
  `soak` scenario with `-- --soak=1800` by hand (`check.sh` keeps 15
  minutes). Profiling found the spec budgets still met on High (CPU frame
  about 3 ms mean, 1205 draw calls in a Large flyer fight), so there was no
  further optimisation pass. The exports are the three existing presets;
  only the Linux build was run.

## Spec v1 (IRONHEART v1.0, commit ffe0582)

1. **Controls additions.** The controls table has no bindings for repair, the
   windshield wipers, intro skip or fine power adjustment, so these were added:
   repair = G / Back, wipe = C / B, skip intro = Enter / A, fine power = Ctrl +
   1/2/3. The spec also maps both free-look and target cycling to the right
   stick click on gamepad: a tap cycles targets, a hold (over 0.2 s) free-looks.

2. **Unguided missile salvo.** Releasing the missile trigger without a lock
   still fires the minimum salvo, unguided, at the crosshair, so a tap is
   never wasted input. With a lock the salvo grows from 6 to 12 while held.
3. **Main HUD distortion.** The HUD is drawn into a transparent SubViewport
   and composited through a shader on a TextureRect inside the CanvasLayer,
   so sensor damage and EMP distort the HUD without touching the 3D view.
4. **Monster hide and core.** The spec lists no torso part. Hits on the
   monster's hide (torso, hips) count against the core at `torso_mult` (0.5)
   and read as armor. The core multiplier ramps from 0.2 (all four plates on)
   to 1.0 as plates break, and is 1.5 (a weak point) once exposed. The core
   cannot drop below 1 HP before phase 4, so the four phases always play out.
5. **Head break.** The spec gives the jaw a break effect but not the head.
   A broken head staggers the monster and darkens its eyes (in M4 it also
   tracks worse). Severing applies to the arms and tail; the head is only
   taken in the finisher.
6. **Leg regrowth.** "Regenerates a little if the player is slow": after
   10 s without damage a leg regrows 1% per second, up to 60%. A leg at 0
   collapses the monster for 7 s, after which it stands up on the leg
   regrown to 30%.
7. **No burrow.** The spec marks the burrow attack optional; it was left out.
8. **Desperation burst.** Phase 4 has no separate flurry attack: the flurry
   comes from phase 4's attack speed (×1.5) and short pause (0.6 s) with the
   claw's three-hit combo, next to the sweeping core beam.
9. **Phase transition set pieces.** M4 makes transitions invulnerable, roars,
   shakes the camera and (into phase 2) fires the EMP roar. M7 adds the
   phase 2 building smash (the nearest standing building, hit as the
   transition starts) and the burning arena (`phase_fires` fires); comms
   (M8) and music escalation (M10) hang off `Events.phase_changed` in their
   milestones. Weather changes are not built.
10. **Limb-loss variants from phase 1.** The phase table lists limb-loss
    variants under phase 3, the part-loss rules add them when the limb goes.
    Wounded rage and thrash become available as soon as an arm is lost or the
    jaw broken, in any phase.
11. **Mech facing.** Attack selection reads "mech facing" as where the mech
    stands relative to the monster's nose: a mech on the flank favours the
    tail sweep.
12. **Variety memory extended.** Besides penalising recent repeats, an
    attack's weight grows the longer it goes unused and gets a large bonus
    until first used, so every available attack shows up in a fight. A
    windup cut short by a stagger refunds the attack's cooldown and variety.
13. **Arms you fight with (added on request).** The arms are articulated
    (shoulder, elbow, fist) and carry the rotary cannon on the right forearm
    and the plasma cannon over the pile bunker on the left. The melee action
    (F / X) punches, alternating fists in a left-right-left combo whose last
    punch hits twice as hard. The pile bunker, which strikes from the left
    fist, gets its own button: V / left stick click. An arm that is punching
    holds its weapon's fire.
14. **Total structure.** The spec's third lose trigger, "total structure at
    0 HP", is a separate pool (the STRUCT bar). Every hit that gets through
    armor drains both it and the component. A sum of component HP would
    always hit the reactor or cockpit trigger first. A repair restores the
    structure by as much as it restores the part, up to the same cap.
15. **Damage routing.** Hits on a destroyed arm, leg or sensor pass to the
    torso. With the torso destroyed ("reactor exposed"), torso hits go to the
    reactor with a 30% chance of a 2.5× crit. SHOCK damage always lands on
    the sensors; its blackout comes from the attack's EMP time. Acid corrodes
    armor in proportion to its damage and sets the part burning for 4 s.
16. **Where blows land.** The spec maps hit positions to the nearest
    component hitbox. Monster blows pick a point on the side of the mech
    facing the monster: chest high (15–23 m) with up to 5 m of sideways
    spread, or low for sweeps and ground rings. Frontal blows therefore reach
    the arms and cockpit as well as the torso, and blows from behind find
    the reactor.
17. **Repair menu.** G opens the menu on the most damaged part, Tab moves
    the selection (Tab returns to target cycling once it closes), and G again
    confirms. The last row cancels, which costs no charge. Destroyed parts
    can be repaired. Taking hits does not interrupt a repair.
18. **Staged effects.** Torso and cockpit damage send
    `Events.glass_impact` from M5. The windshield layer that draws the cracks
    arrives in M8, as do the radar screen (noise and blank from sensor damage)
    and cockpit lighting states. The lose sequence is an explosion, dead
    controls and a "MECH DESTROYED" banner; the defeat screen with Retry is
    M11. Until the finisher (M11), the monster dying wins the fight.

19. **Landmark, not stadium.** The spec allows "a small stadium or large
    landmark"; the city has a landmark tower (the tallest building, about
    88 m, inside the spec's 20 – 90 m) on the block nearest (135, −45).
20. **City scope by milestone.** M6 builds the blocks, streets, parks (plain
    grass), the elevated highway, the landmark, rubble walls at the edge
    (the barrier) and the destructible buildings. M7 adds the substation,
    gas station, cars, lamp posts, trees and fires. The debris cap is
    read from the quality tier when the fight starts. Throwing debris
    (optional stretch in 9.3) is not built.
21. **Support model.** The ground floor rests on the ground. Above it, only
    column stacks that reach the ground hold floors up; each floor then
    spans `max_span` cells from a grounded column through its live cells. A
    wall cell carries its strip of floor, so it conducts span but never
    holds anything up. Columns run from the ground to the corners of a
    setback.
22. **Collapse in one body.** (v1 text, replaced by spec v2.8.) Cells that
    lose support leave the structure at once and fall as one `FallingPart`
    of the kit's own fragments, which crushes, leans or racks by what it is
    built of. Nothing that fell is recycled or faded.
    A building counts as destroyed once `destroyed_ratio` of it is left.
23. **Breakables.** Billboards and fences (9.4) are not built: cars, lamp
    posts and trees cover the simple breakables. Thrown cars become plain
    debris chunks and don't explode when they land.
24. **Low buildings are waded through.** Buildings under 22 m (warehouses,
    the highway deck) don't block the mech: it wades through at reduced
    speed, crushing cells at knee and hip height. The monster's charge
    ploughs through them too; only taller buildings met at full speed stop
    and stun it (5 in 8.3).
25. **Fires.** Fires are fixed-radius areas (`Fire`) that burn for a while
    and damage what stands in them; they don't spread. At most `max_fires`
    burn at once.
26. **Windshield layer.** The glass is a world-space quad in the cockpit
    with its own shader rather than a full-screen pass. There is no rain
    (see 33), so the streak overlay is dust only. With no day/night cycle
    (the fight is at dusk) the interior light always reflects faintly, and
    more strongly when it flashes. Heat shimmer starts at 75% heat and is
    full while overheated.
27. **Screens and HUD both.** The four diegetic screens repeat information
    the HUD overlay also shows (gauges, component health): the screens are
    for glancing down, the HUD for readability.
28. **Comms.** Subtitle placeholders from `data/comms/comms_script.tres`,
    one line per event key with a cooldown, with radio static (M10).
29. **Blood decals.** GPU particles can't report where droplets land, so a
    heavy hit's spray drops one splat decal where a ray from just past the
    hit meets the ground or a roof, rather than one per droplet.
30. **Wound mask.** Each skin mesh has a per-instance `damage` value (its
    part's lost HP) that opens noise-shaped wounds in object space; wounds
    don't sit exactly where the shots landed. Armor plates don't wear the
    wound shader: they break off instead.
31. **Gore Off.** Severed limbs still fall off (they change the fight), but
    the stumps are capped grey carapace, there are no fountains or chunks,
    wounds show cracks and scorching only, and the windshield takes no
    blood. Blood effects become pale sparks (`pale_sparks`, `spark_fountain`).
32. **Death fall.** The body topples sideways (towards the side with more
    standing buildings) onto the city; the fall crushes buildings and props
    but not the mech, so the fight can't be lost after it is won.
33. **Weather.** The weather setting adds falling ash around the mech; rain
    isn't built (spec 10.2 allows rain or ash).
34. **Lens dirt** is a fixed procedural smudge pattern lit by a blurred
    bright pass of the frame, so it glows around any bright area (fires,
    explosions, the sun) rather than only at light sources.
35. **Placeholder audio** is baked once at startup into 22 kHz mono
    AudioStreamWAVs on worker threads (about 4.5 s of CPU spread over the
    cores); a sound needed before its bake finishes is baked on the spot.
    The bus layout is `default_bus_layout.tres`.
36. **Music** is three synced 8-second loops (ambient, percussion, full)
    whose levels follow the phase, plus four stingers, rather than composed
    tracks.
37. **Hit sounds** (armor, flesh, weak point, building) play in the
    cockpit, not at the hit position: they are feedback, and the hit is often
    too far away to hear.
38. **Debris impacts** sound for falling sections when they land (by size)
    and for chunks that hit the mech or the monster; loose chunks landing
    elsewhere are silent (only those bodies report contacts).
39. **Monster growls** play on a random timer while it lives (and on a
    stagger) rather than following AI states. The monster's walking
    footsteps are new in M10 (`Events.monster_footstep` at each footfall).
40. **Reaching the back plates.** The plates face away from a monster that
    turns to face the mech, so rounds from the front hit the head, jaw or
    hide. They are stripped from the flank (while the monster is down or
    mid-attack) or with missiles: a part picked with Tab stays the missile
    target while it is in the lock cone (otherwise the trigger picks the
    part under the crosshair), and missiles locked on a plate climb over
    the body and dive onto it ("arcing trajectories"). From straight in
    front some still clip the head.
41. **Grapple.** The struggle is alternating presses of punch (F) and pile
    bunker (V); a win rips the part off outright: arms and tail sever, the
    jaw breaks, a leg drops to 0 and the monster collapses again. Any one
    working arm can grapple; holding a grapple keeps the monster down.
42. **Finisher trigger.** In phase 4 the core keeps its 1 HP floor: the
    blow that would kill it knocks the monster down for `finisher_window`
    (12 s) instead, and the finisher (lock, charge, thrust) is the only way
    to win. It does not need a working arm, so the fight can always be won
    once the monster is down in phase 4.
43. **Intro.** A 20 s scripted intro rather than a cutscene: the HUD boots
    up with a systems check, Control and the pilot talk over the radio and
    the monster walks in from 270 m. The mech is held until it ends; Enter
    (A) skips it. Phase transitions keep their M4 to M10 set pieces.
44. **Victory stats** add accuracy (shots hit / shots fired) to the time,
    damage taken, buildings destroyed and parts severed the spec lists.
45. **Playthrough test.** "A player can fight through all 4 phases and win
    or lose" is checked by a bot pilot (`BotPilot`) that plays through the
    same `MechInput` as a player but reads the fight state directly. It wins
    with the finisher in about 11 to 14 minutes of fight time; an idle mech
    loses in about 5. Headless runs are not fully deterministic (physics
    and city effects drift), so the time varies between runs.
46. **Motion blur** came later (v2.9 below): Godot 4's renderer has none, so
    a `CompositorEffect` reads the engine's motion vectors.
47. **Performance measured without a GPU.** The build machine has no GPU
    (the real renderer runs on lavapipe, a software Vulkan, at a few frames
    a second), so the 60 FPS targets at 1080p Medium and 1440p High could
    not be measured. What was measured instead (README, Performance): draw
    calls of real frames on High, the CPU time of a headless High-tier fight
    with collapses and a debris storm (`perf_budget`), awake rigid bodies,
    emitting particles, and the integrity and collider budgets. GPU frame
    time on the target cards is unverified.
48. **Shadows off for small props and debris.** Cars, lamp posts, fuel
    pumps and debris chunks cast no shadows (`PropStats.casts_shadow`):
    every caster is drawn again in each directional shadow cascade, and a
    heavy battle view needed 1540 draw calls on High. Now 1388.
49. **Small per-event allocations remain.** The paths that run every frame
    (HUD, cockpit glass, comms, audio loops, integrity effects) no longer
    allocate; events that happen a few times a second (a strike's sphere
    query, a decal's ray, an effect spawn) still build their query objects
    and dictionaries each time.
50. **Severed limbs use unsimplified convex hulls.** Simplifying the hulls
    took about 230 ms per arm and hitched the frame; one plain hull per
    primitive mesh takes about 1 ms and collides the same at that size.
51. **Exports.** Linux, Windows and macOS presets embed the game data. The
    Linux build was run: the main menu, and a 15-minute (game time) soak with
    `-- --start` that ended without an error or warning. That soak's mech is
    idle, so it loses after about 5 minutes and the rest is the defeat
    screen; the full fight is covered by `playthrough_win` in `check.sh`,
    which fails on any error or warning. The Windows and macOS builds were
    exported but not run (no such machine here). The Windows exe keeps
    Godot's icon and version info (rcedit not set up); the macOS app is
    signed ad hoc and not notarized. Release builds refuse a scene path on
    the command line, so `-- --start` skips the main menu instead.

## Spec v2.1 Addendum (X1–X9)

- **v2.1.1 Default HUD density is Full Analysis.** Per spec v2.1 Section 8,
  `Settings.hud_density` defaults to `FULL_ANALYSIS`, with `STANDARD` and
  `MINIMAL` selectable in Settings.
- **v2.1.2 Four purchasable cockpits (save v9).** The window layouts
  (`panoramic_canopy`, `wide_visor`, `dome`, `narrow_slit`; the spec's split
  dual-pane and quad pane had metal before the aim and were removed by user
  request, a saved run in one goes on in the wide visor, save v11) share S1–S7 screens and panel hotspots and differ solely in
  view coverage, HUD glass space, and `exposure_multiplier`.
- **v2.1.3 Persistent Rival and enemy-mech drops (save v10).** `RivalState`
  is persisted per run (save v10 migrates older saves cleanly); monsters never
  drop modules, while defeated enemy mechs drop from the unlocked `ItemCatalog`
  pool via `DropResolver` and keep-one `SalvageOffer`.
- **v2.1.4 Staged collapse timing within existing 10 s tower budget.** Pre-fall
  stages (`crack` 0.2 s, `groan` 0.35 s, `shed` 0.25 s) total 0.8 s before
  gravity drop so tall towers visibly execute all six stages (`crack -> groan
  -> shed -> fall -> dust_pulse -> settle`) while still completing well under
  the 10 s collapse scenario threshold.
- **v2.1.5 Prop shockwave impulses without extra RigidBody3D pools.** Parked
  cars hop and lamp posts/trees sway via damped visual spring/ballistic motion
  in `Prop._physics_process` so shockwaves never break the strict `debris_cap`
  active RigidBody3D budget.

## Asset Pass (A0+)

- **A0.1 Blender availability recorded.** Headless Blender 4.0.2 (`/usr/bin/blender`),
  `ffmpeg`, `sox`, and `git-lfs` 3.4.1 are installed on the build host and wired into
  `tools/normalize_models.py` and `tools/gen_modules.py`.
- **A0.2 JSON content slot registry.** `data/content_slots.json` (generated by
  `tools/gen_content_slots.py` and loaded by the `ContentRegistry` autoload) is stored
  as JSON per Asset Spec 7.1 ("`data/content_slots.tres` (or JSON)") so Python and
  Godot pipeline tools share one canonical file.
- **A2.1 Hybrid third-party + deterministic authoring.** Real-world surface PBR maps
  and HDRIs (Poly Haven, CC0-1.0), HUD iconography (Game-Icons.net, CC-BY-3.0), and
  fonts (SIL OFL-1.1) are sourced from verified open repositories; hard-surface mech
  weapons/modules/chassis, cockpit shells, modular city props, kaiju anatomical parts,
  biome kits, VFX flipbooks, and combat audio/music/ambience/radio blips are generated
  reproducibly via headless Blender 4.0.2 (`tools/gen_*.py`), deterministic Python
  image/DSP pipelines, and FFmpeg/SoX mastering (all CC0-1.0, zero AI-generated
  assets, zero TTS, zero Tier 3 licenses).
- **A4.1 26 verified Game-Icons HUD glyphs.** Out of 40 candidate Game-Icons slugs,
  26 verified crisp glyphs were ingested and mapped cleanly across all 37 `hud_widgets`
  slots with full CC-BY-3.0 attribution in `CREDITS.md` and `CreditsMenu`.
- **A6.1 MultiMesh city buildings + GLB kit & props.** Destructible city towers retain
  `Building`'s high-throughput MultiMesh cell architecture upgraded with unified PBR
  concrete/rubble materials and weathered facade shaders (keeping High-tier battles
  well within draw-call and CPU budgets), while street/industrial/roof props load
  merged 2-surface Blender GLBs (`assets/models/city/`) and modular kit GLBs pass
  exact 4 × 3.5 × 4 m grid-fit tests.
- **A7.1 Segmented rigid kaiju parts & head-scale preservation.** Kaiju parts mount as
  rigid sculpted GLBs on procedural joints (Tier 1+2) with `monster_skin.gdshader`
  triplanar texturing so severing, damage marks, and procedural body plans stay intact;
  `MonsterBody._look()` preserves `head_scale` so Small-class monsters keep proper
  head-to-body proportions.
- **A10.1 Bar-aligned synced music stems & retro VHF radio blips.** Adaptive combat
  music ships as three 16.0 s (120 BPM, 8-bar D-minor) seamless OGG Vorbis stems
  (`ambient`, `percussion`, `full`) plus four outcome/phase stingers mastered to
  -18.0 LUFS, weather/world ambience to -24.0 LUFS, and retro VHF squelch + pitched
  telemetry blips (now `radio_open_01..03.wav`). Voices came with v2.6: SAM's.
- **A11.1 Runtime mipmap/LOD tiers and `Building.prewarm()`.** Texture quality tiers
  downsize texture mips on Low/Medium via `Viewport.texture_mipmap_bias` (1.0 / 0.5 /
  0.0 / -0.25) alongside `Viewport.mesh_lod_threshold` (3.5 / 2.0 / 1.0 / 0.75).
  `Building.prewarm()` preloads shared concrete/facade/rubble/roof-prop PBR materials
  at startup so `ChunkStreamer` traversal avoids first-touch disk texture hitches
  (reducing `stream_traverse` commit peak from 108.9 ms to 2.65 ms).

## Post-release boundless map & kaiju anatomy pass

- **MAP.1 1.28 km arena with no visible edge.** `Arena.HALF_SIZE` and
  `CityLayout.half_size` are 640 m, with 128–148 destructible buildings and a
  central boulevard bounded at z = ±240 m. The old rectangular rubble wall and
  natural-biome edge ring are gone; `HorizonWorld` paints a data-driven 360°
  skyline and mountain skirt past the playable city, and the invisible physics
  bounds sit behind it (`data/world/horizon.tres`, `HorizonDef`). The ground
  plane covers the whole horizon and the aerial capture camera frames the
  larger map.
- **MAP.2 Smoke simulation scales with the plume, not the map.** `SmokeGrid`
  tracks an active cell rectangle and only advects cells touched by smoke,
  leaving the remaining ~13k cells of the 1.28 km grid untouched; `City` uses
  `active_count()` instead of a full density scan to decide when the grid is
  clear.
- **MON.1 Kaiju anatomy sculpt pass.** The Blender part kit and `MonsterBody`
  now share the same anatomical reads: recessed dark gums under conical
  crocodilian fangs, swept needle horns, inward-raking forepaws and claws,
  overlapping osteoderm plates, tusks angled forward/up, a glowing core set
  behind the ribcage, and four dorsal plate hitboxes shortened below their
  5.6 m spacing so adjacent plates never overlap.


## Specs v2.2-v2.4: rework and quality, scale and real-asset passes (0.5.0+)

Order agreed with the owner: audits first (v2.4 R0, v2.2 Q0, v2.3 S0), then
S1, S2, the v2.1 rework, Q1-Q4, S3-S8, the real assets as they land, then
S9 / Q7 / R10. Versions restart at 0.5.0 and step one minor per phase.

- **v2.4.1 The procedural lint skips dev tools.** `tools/lint_procedural.py`
  does not scan `scripts/dev`, `scripts/lookdev`, `scenes/dev`,
  `scenes/lookdev` or `autoload/debug_overlay.gd`: those are dev and look-dev
  tools (the look-dev stage's reference spheres and chart are primitives by
  design) and never in a shipping scene. Everything else is on the allowlist
  until replaced.
- **v2.4.2 Slot status is honest.** The asset pass marked all 508 slots
  "real"; 494 are bound to files our own scripts generated, so they are now
  `generated` (v2.4 1.1). Generated assets still load in dev builds
  (`ContentRegistry.has_asset`); release gating comes with R1.
- **v2.2.1 Hit telemetry measures a sphere.** `HitTelemetry` records the
  miss distance as the closest approach of the shot's path to a sphere of
  `MonsterStats.body_radius` on the monster's origin, not to the nearest
  part hitbox: cheap, and the same for every body plan. A hit is any part
  hitbox of the live monster.
- **v2.2.2 The bot baseline caps fights at 300 s.** `tests/balance/hit_baseline`
  runs 2 generated monsters per size class for at most 300 s each and records
  the monster's health left; no starter-loadout fight kills one in that time,
  so the "before" time-to-kill is "none in 300 s" plus the health left.
- **v2.3.1 `perf_persistent_rubble_1m` is a stand-in until S3.** Before the
  persistence layer exists it fills the debris pool with five debris storms;
  S3 makes it load one million debris records.
- **v2.3.2 Draw calls and triangles are 0 in headless perf runs.** Headless
  Godot renders nothing; the perf scenarios log them as 0 and the counts are
  taken from the real-renderer captures (`tools/capture.sh` prints them).
  The CI gate checks bodies, particles, lights and RAM headless.
- **v2.3.3 The monster digs out a perched mech.** Against a perch the
  monster targets the nearest live cell of the tower's bottom three floors
  (it used to aim at the footprint edge, where the cells were already gone),
  and the mech counts as perched by the floor it last slid on as well as a
  ray down from its centre (its capsule can rest on the rim of a hole).
- **v2.3.4 Size classes are heights.** `SizeClass` rolls a standing height
  (Standard 30-45 m, Large 50-90 m) and the body scale is that height over
  the plan's measured `BodyPlan.height`, so the 30 m minimum holds by
  construction; `ApexDef.height` replaces its scale (the three apexes are
  Large, 61-88 m). The hand-made monster is Large (65 m).
- **v2.3.5 No Colossal class yet.** Spec v2 already deferred Colossal
  (staged fights: limbs, climbing, a finishing blow; see v2 M17 above);
  v2.3 keeps it "apex and rare". Until that fight exists no node rolls it,
  so the generator has two classes and Elite nodes cap at Large.
- **v2.3.6 Taller towers wait for S6.** S1's world scale (downtown towers
  60-180 m, taller trees) multiplies building cells; it lands with the
  dense world generation in S6, after the S2 performance architecture
  (v2.3 11: "do S0 to S2 before adding any density or effect load").
  Office towers stay 48-80 m and the landmark 84-88 m until then.
- **v2.3.7 The bot hit-rate floor runs short in CI.** `hit_rate` is
  `hit_baseline` with one 60 s fight per class; it holds 55% vs Standard and
  70% vs Large. A hit on an already-broken part still counts (Q1 fixes what
  such hits do).
- **v2.3.8 Props are records, not nodes.** `Prop` is a `RefCounted` record
  in a `PropField` (one per city): MultiMesh tiles of 256 m per kind draw
  them (lamps twice, lit and unlit), each has a `PhysicsServer3D` static
  body whose collider is the record (meta `damage_target`), and only moving
  props (falling, hopping, swaying, a lit fuse) are stepped. The city went
  from 5,838 nodes to 2,633 and the forest from 9,427 to 1,710. Trees in
  the forest biome are props, so they moved too; rubble and stains move in
  S3.
- **v2.3.9 The quality tiers stay in `data/settings/quality_*.tres`.** Spec
  2.1 names `data/perf/tiers.tres` and a `QualityTierDef`; `QualityPreset`
  already is that (one file per tier, the documented values, a test that
  the renderer gets them), so it gained `render_scale` (Low 0.6, Medium
  0.75, High and Ultra 1.0; below 1.0 FSR2 upscales) instead of a second
  copy of the tiers.
- **v2.3.10 WorkScheduler hands out budgets instead of holding jobs.** A
  job asks `WorkScheduler.allow(queue)` and reports `charge(queue, usec)`;
  the first job of a queue in a physics frame always runs. Structural
  passes, collider rebuilds and section detach go through it (their budgets
  add up to the 2 ms simulation budget). The chunk streamer keeps its own
  commit budget until S6 rebuilds streaming for the 3/5/8 km maps.
- **v2.3.11 The governor is off in headless runs and has no ambient life
  yet.** Headless runs have no GPU timing, and the perf scenarios must
  count the same particles every run. The ambient life knob exists and
  steps last; S6 adds the birds and traffic that read it. Render scale
  never goes above the tier's value.
- **v2.3.12 Enemy mechs keep the player's update path.** S0 listed it as
  bottleneck 2; profiled with sub-probes in `perf_monster_plus_4_mechs`,
  the five mechs cost 1.7 ms a frame together, spread over weapons (0.66),
  movement (0.43) and the controller (0.22), with no single hot spot, so
  nothing was split off. The cockpit screens were the real cost (below).
- **v2.3.13 Only sky-only HDRIs are used as the sky.** Five of the six
  sky HDRIs bound in the asset pass are ground-level panoramas (a night
  street, an industrial courtyard), whose buildings showed in the sky
  behind the city. `WeatherView` now uses an HDRI only if it is a Poly
  Haven `*_puresky` panorama (today: day) and draws the procedural sky
  otherwise; R-phase assets replace the others with sky-only ones.
- **v2.3.14 No separate shader warm-up scene.** Spec 2.6 rule 7 asks for
  one. Godot 4.8 compiles pipelines with ubershaders: a material seen for
  the first time draws at once with the generic pipeline while its
  specialised one builds in the background, so there is no first-use
  hitch to hide. Every effect still fires once behind the loading screen
  (`VfxManager.prewarm`). Materials created during play are R3's to
  remove.
- **P4.1 The HUD is arranged from texture pieces.** v2.4 bans code-drawn
  HUD art; there is no cockpit HUD kit in the agreed sources yet, so
  `HudDraw` builds every widget (reticles, frames, bars, arrows, hatching)
  from 25 pieces cut out of Kenney's CC0 crosshair, sci-fi UI and pattern
  packs (`tools/derive_hud_art.py`, provenance `derived`). The bar track is
  the fill texture at low alpha. A dedicated kit replaces them in R4.
- **P4.2 HUD labels go through `tr()` without a translation file.** Every
  label is a `tr()` key equal to its English text; with no CSV loaded Godot
  returns the key. Translations come with the R4 UI pass.
- **P4.3 Flat armor caps at half a hit.** `MechIntegrity.apply` took flat
  armor off every hit, so a rotary round (9) did nothing to an enemy mech
  with 6-10 flat armor. Flat armor now removes at most
  `MechStats.armor_flat_cap` (0.5) of what gets through, and a weapon's
  `pierce` scales both armor terms down on mechs as it already did on the
  monster.
- **P4.4 Enemy pilots fire in duty cycles.** Spec v2.1 X6 gives tiers
  reaction, accuracy and telegraphs; with those alone every tier fired
  without pause through its shield and the Rookie beat the starter build.
  `PilotProfile.fire_duty` is the share of each 3 s cycle a pilot keeps
  its normal weapons firing (Rookie 0.3 to Rival 0.9), and Rookie and
  Regular aim wider (9 / 6.5 degrees). Telegraphed heavy weapons ignore
  the cycle.
- **P4.5 Attack profiles carry no physics fields.** A monster attack's
  knockback and damage come from its `AttackStats`; the profiles'
  `physics_impulse` / `physics_knockback` and shockwave fields on
  breath, beam, spit, swipe and grab were never read and are gone. On
  weapon profiles `physics_impulse` is the knockback a struck enemy mech
  takes (`ImpactConfig.impulse_to_speed`).
- **P4.6 Aftershocks come from the profile.** Buildings used to schedule
  their own aftershocks when they settled; now the collapse profile's
  `aftershocks` count rides on `Events.shockwave_pulse` and
  `ShockwaveManager` schedules them (at most 3, not twice for one site).
- **P4.7 Ace and Rival mostly beat the starter build.** `mech_duels`
  (5 tiers x 5 archetypes): Rookie 5/5, Regular 5/5, Veteran 2/5, Ace 1/5,
  Rival 1/5 wins for the bot. Spec X6 asks that top tiers be beatable,
  not easy; with the starter loadout they are beatable rarely, mainly
  because the siege cannon (1600 damage, 18 m blast) kills a starter mech
  in 10-20 s. Duel contracts always field an Ace, also in region 1.
  Q4 (time to kill) retunes this with the monster side.
- **P4.8 The playthrough fight is shorter than 5 minutes.** Headless
  `playthrough_win` runs took 3:55 to 4:30 against KORVAN in 0.8.0 (spec
  v2 M11: 5 to 8 minutes; the scenario accepted 3:30 to 9:00). Q1 (P5)
  raised KORVAN's part HP by 1.3 (0.91 of v1's): the fight takes 5:53 and
  the window is back to 4:00 to 9:00.
- **P5.1 The hit proxy is one capsule per target.** Spec v2.2 2.2 calls it
  "an invisible volume"; `HitProxy.local_capsule` fits a capsule around the
  bounds of the target's hitboxes along their longest side, measured once
  in the pose the body was built in. It turns with the body but does not
  bend with a serpent's coils or a raised arm.
- **P5.2 A shot's radius is tested only near a target.** v2.2 2.5 asks for
  sphere casts with a per-weapon radius. A sphere cast costs several rays,
  so each projectile step stays a ray; only a player shot that passes
  through a target's hit proxy is swept again as a sphere of its
  `projectile_radius` against the hitboxes (a precise hit) before it
  counts as a proxy hit. Walls and the ground take zero-width rays, and
  enemy shots at the player keep the existing rules (v2.2 2.2).
- **P5.3 Broken parts are proxy targets too.** A hit on a broken part's
  hitbox goes to the nearest live, non-weak part at `proxy_damage_mult`
  (QUALITY_AUDIT 1.1: 33-42% of hits used to do nothing).
- **P5.4 Aim magnetism skips shots already on target.** A shot whose aim
  ray is on a monster or enemy-mech hitbox leaves straight; bending it
  toward the centre would only pull it off the part the player chose.
- **P5.5 Lock-on is unchanged.** Part-level lock already applied to every
  monster and the pods' cones (12-16 degrees) are wider than v2.2's 4
  degree small-target cone, so v2.3's "lock cone defaults adjusted" needed
  no change. The Small-only rules (body lock, duelists, `anti_small`, the
  shop guarantee, the briefing hint) are gone with the class (v2.3).
- **P5.6 Hit telemetry covers the monster only.** Proxy hits on enemy mechs
  work the same way but are not in the CSV or the overlay's hit line.
- **P5.7 The organic sets are leather and stone stand-ins.** Poly Haven and
  ambientCG have no CC0 creature skins, so Q2's "scales, hide, chitin,
  rock-skin, bone, flesh" are: scales ambientCG Leather008 (crocodile
  leather), chitin Leather026 (smooth black leather), bone Travertine009,
  claws and teeth Ivory001A, flesh Poly Haven leather_red_02, hide
  brown_leather, rock-skin rock_face_03 and volcanic_rock_tiles. The
  generated `kaiju_*` sets and their generator are gone. Real creature
  scans come with the part library (Q5/Q6, P7).
- **P5.8 Layer masks are shader noise.** Scars, dirt and soot, mucus and
  growths (v2.2 4.5 "layered details") are noise masks in
  `master_organic.gdshader` that blend over the real maps; v2.4 bans
  procedural art assets, not masks in a shader.
- **P5.9 Fire glow from below is a uniform, not a light.** The monster sums
  the city's fires within 90 m twice a second into the global
  `monster_under_glow`, which the hide adds on downward faces and the low
  body. Dust and smoke on the body stay the existing particles.
- **P5.10 Material textures were never VRAM-compressed.** Every map in
  `assets/textures/materials/` was imported lossless with no mipmaps (the
  editor's "detect 3D" step never runs headless), so surfaces shimmered at
  range and cost full RGBA8 memory. They are now VRAM-compressed with
  mipmaps (normal maps as two-channel BC5, z rebuilt in the shaders).
- **P5.11 Parallax is one offset per projection.** Each triplanar plane
  shifts its UVs once by the height map (no steep or occlusion parallax),
  enough at kaiju scale.
- **P5.12 Subsurface scattering shows on thin parts.** Godot's screen-space
  SSS works at centimetre scale, so on a 40 m body the visible part is
  transmittance: flyer wing membranes glow when backlit. It follows the
  project's SSS quality setting rather than a tier of its own.

- **P5.13 Art direction from the user: tokusatsu body horror.** After Q2
  the user asked for kaiju that look like real monsters, not blocky
  primitives, then for the game in a tokusatsu style (a sci-fi industrial
  mech; realistic city, effects and destruction) with kaiju that read as
  body horror, not rubber suits. The kaiju model rework (P5c) came ahead of
  Q3/Q4 for it.
- **P5.14 Kaiju bodies are derived from real sculpts.** The biped is
  sunburn's Lizardman sculpt (OpenGameArt, CC-BY 3.0) put through
  `tools/derive_kaiju.py` (`tools/kaiju/<id>.json`): joined,
  voxel-remeshed, decimated, scaled, rigged to MonsterBody's pivot names,
  arms and tail end cut with caps; eyes, core and ribs are copies of its
  own faces (its mouth and chest have since been cut open and set with parts
  modelled in Sculta, see the user requests at the end). MonsterBody drives the skeleton from its pivots
  (`_sync_skeleton`), so animation, hitboxes (capsules along the bones) and
  the AI are unchanged. Each vertex carries its bind position, part and
  normal, so MasterOrganic's textures, wounds and marks stay on the skin
  as it bends; severed pieces are skinned on the CPU at the cut
  (`_posed`). The quadruped, serpentine and flyer still use the primitive
  layout until their sculpts are derived.
- **P5.15 The back plates are kitbashed bone growths.** Each plate is two
  or three barbed leg tips of sunburn's Antlion Demon sculpt (CC-BY 3.0)
  splayed out of the back, with the skin around each root copied as a raw
  gash that stays when the plate is shot off. A plate's hitbox keeps to its
  band of the back so neighbours never overlap.
- **P5.16 The horror is in the shader.** No CC0 flesh, tumour or disease
  sets exist on Poly Haven or ambientCG, so MasterOrganic draws it: tumours
  pushed out of the mesh in bind space that throb with a heartbeat,
  bruising, a dark vessel network, the hide torn along warped cell borders
  onto raw muscle (the flesh set) that glows deep in the cracks, flayed
  patches, pustule clusters with a few eyes among them. The body holds a
  crooked asymmetric posture and twitches with spasms that grow with its
  wounds (model only; hitboxes stay on the pivots).
- **P5.17 A slight pixel filter over the 3D view.** At the user's request
  `PostFx` snaps the view to 2-pixel blocks (3 above 1080p), with a
  "Pixel filter" switch in the video settings (off by default since the
  graphics update below). Menus stay sharp.
- **P5.18 Missiles and the spiked back.** The biped's plates stack up an
  upright back with spikes several metres long, so a diving salvo would
  meet the plates above its target: a top-attack missile passes the other
  plates' spike boxes (sparse growths, not a wall). HitProxy no longer
  redirects a guided shot that is still homing; it only forgives misses.
  A detached model piece gets a convex hull from about 100 of its points
  (the full-mesh hull cost 60-90 ms in one frame).
- **P5.19 The flyer is a giant fly.** The flyer plan wears the Spy Fly
  sculpt (sunburn, CC-BY 3.0, camera rig left out): its front legs are the
  "arms", its hind legs the legs, its abdomen the tail and its proboscis the
  jaw; the wings and middle legs stay raw (no remesh) on their own bones.
  The plan's part names follow (forelegs, hind legs, abdomen), its standing
  height is 36 m with the back spikes, and it wears the biped's hides by hue
  (the membrane is for the wings). The primitive wings are gone.
- **P5.20 The quadruped is a posed tortoise.** The quadruped plan wears the
  Tortoise sculpt (sunburn, CC-BY 3.0), which stands upright: the derive's
  `pose` step tips its torso forward onto its arms (now forelegs), crouches
  its hind legs, lowers and shrinks its head, and bakes that in as the rest
  pose. Antlion Demon leg tips (`barbs`) make its tusks and brow horns. Its
  standing height with the spikes puts the plan at 33 m.
- **P5.21 The serpentine is a kitbashed naga.** No free serpent sculpt fit
  the CC0 / CC-BY rule (the few on OpenGameArt are low-poly, share-alike or
  GPL), so the serpentine plan joins two real sculpts by sunburn (CC-BY 3.0):
  the Antlion Demon's upper body, cut at the waist, and the Scorpion's plated
  abdomen and tail, laid by the derive's `kit` / `bend` step along an S on the
  ground (widening it so the body tapers from the waist to the stinger). Its
  chain of leg and tail bones runs down that body (`chain`, `parents`,
  `next`), and MonsterBody keeps a sculpted serpent's pelvis on the ground
  and runs a yaw wave down the chain as it moves (`_coiled`, `_wave`).
  Antlion Demon leg tips (`barbs`, placed on the skin `near` a point) give
  it tusks, horns, talons, a row of dorsal spines and side claws; barbs on a
  severable limb's bones leave with it.
- **P5.22 No primitive monster layout.** With a sculpted model for every
  plan, MonsterBody's capsule-and-box layout (and its rest angles, per-joint
  marks and stump spheres) is deleted, with the asset pass's ten generated
  part GLBs, their slots and generator, the claw and gum skins only they
  wore, and an ambientCG set (Leather 026) nothing used.
- **P5.23 Gore v2 was drawn from a sourced blood set.** Since spec v2.9 blood
  is simulated and has no art at all (see there); `tools/fetch_blood.py`
  (`blood_set`) still derives the marks and sprites of oil, acid and water from
  OpenGameArt sets as grey shade with alpha that a `FluidProfile` colours.
  Short of v2.2 3.3's required set: one splash flipbook (3x2) and one burst
  sprite instead of 4 sprays and 4 bursts (no more CC0/CC-BY ones were
  realistic enough). Gibs are meshes since the user requests at the end. Wound normal and height maps are the flesh set's.
- **P5.24 No flaps or exposed-anatomy meshes.** v2.2 3.5 asks for hanging
  skin flaps and exposed organs; no sourced model of either fits, so wounds
  show depth in the shader (fat, muscle, bone) and cut faces show a
  cross-section (hide, fat, muscle, bone, marrow) on the `Cap_` and `Stump_`
  meshes `tools/derive_kaiju.py` slices out of the sculpt.
- **P5.25 Decals land by raycast, not per droplet.** GPU particle collisions
  do not report back to scripts, so `VfxManager.blood_splat` casts where a
  spray comes down and places the splat (and a streak along a big one);
  particles collide with a heightfield that follows the camera
  (`HEIGHTFIELD_STEP` snaps), so after a collapse or a monster step they hit
  stale heights until it next moves. No blood rain.
- **P5.26 Windshield blood is up to 16 splats.** Each runs down the glass as
  it ages and darkens along the profile; older splats make way. No
  refraction through the film.
- **P5.27 Particle sizes were never applied.** Billboard particle materials
  ignore a particle's scale unless `billboard_keep_scale` is on, and
  `EffectLibrary` never set it, so since M9 every effect drew 1 m quads
  whatever its `scale` said. It is on now: effects draw at the sizes their
  specs give (muzzle flashes and dust bigger, cockpit sparks and rain
  smaller), which also raises their overdraw. Drops are tall quads aligned
  to their velocity (`shaders/particle_streak.gdshader`, as a
  StandardMaterial3D picks atlas frames only for billboards).
- **P5.28 Monster animation is procedural, on the pivots.** No sourced
  sculpt ships clips for its rig, so there is no `AnimationTree`: the pose
  library is `MonsterAI._pose` (a rest and a strike pose per attack act),
  blended by `AttackMotion`'s curves (smoothstep anticipation, a quadratic
  strike landing on the hit frame, a sine follow-through, smoothstep
  recovery), and `MonsterBody.pose` adds the gait, springs and reactions.
  The hit frame is the end of `AttackStats.windup` (which includes the
  telegraph), so `test_monster_motion` checks the strike against that.
- **P5.29 Foot IK is planar.** Each leg solves in the plane of its pivots'
  X axis; sideways offsets are left to the sculpt, so the weight-shift sway
  moves a standing foot a few centimetres sideways (well under the
  foot-slide test's 5% of walk speed). Steps are capped by what every leg
  can reach; the tortoise's forelegs are sculpted straight, so the
  quadruped crouches up to 15% of its hip height to step with them. A
  standing foot that falls behind its reach (setting off, pushed, turned)
  lifts early.
- **P5.30 Secondary motion and idles are a subset.** Springs on the tail
  (lag behind turns) and jaw, breathing in the pelvis and rib cage (faster
  hurt), a knee buckle and head snap on hits, idle head wander and a rage
  stance (lower, shoulders spread). No muscle jiggle, loose-plate or sac
  springs (the sculpts have no separate pieces for them), no idle flex or
  roar, and no turning radius in `MotionProfile` (turning stays
  `MonsterStats.turn_rate_deg`).
- **P5.31 The mech is a kitbash of two sourced models (user art direction:
  a sci-fi industrial mech).** `tools/derive_mech.py` builds
  `assets/models/mech/chassis.glb` from UNIT 666 (CC-BY 4.0: hull, pelvis,
  legs, shoulder pads; scaled x3 to 26.6 m, its guns left out) and the Mech
  Character model (CC0: forearms, upper arms as the punch rods, thighs as
  the struts under UNIT 666's thigh shells); the closed iron fists are our
  own, modelled in Sculta (`tools/mech/fist.sculta`). The
  hull is cut at its waist (15 m) into the turning hull and the fixed
  pelvis. The rig follows the model: hips 10.8 m (were 14), knees 5.9 m,
  shoulders 10.85 m out at 19.6 m (were 7.4 m out at 23.3 m); the cockpit
  anchor, the torso pivot and the elbow and fist offsets are unchanged.
  The hull no longer pitches: the cockpit (upper pivot) pitches and the arms
  pitch at their shoulders, so the pads stay on their sockets. A punch
  swings the arm 0.5 rad inward and 0.22 rad up, so a thrown fist crosses the
  windshield, and turns the forearm over (`MechBody.PUNCH_ROLL`), or the gun on
  it would hide the fist from the pilot. The legs and hull are wider than the
  5.5 m collision capsule, which is unchanged (the mech plows through
  buildings, and a wider capsule would change how it moves in the packed
  streets).
- **P5.32 Marks and flying armor are separate pieces.** `MechBody.plates`
  is the piece that wears a component's marks (the hull carries cockpit,
  torso and reactor marks together, up to the shader's 32), `MechBody.armor`
  what flies off when the component's armor is gone (shoulder pads, thigh
  shells, the front hose cluster, the sensor mast; the cockpit and reactor
  have none). A mark lands where the hit's line meets the piece
  (`TriangleMesh.intersect_ray`). Dents shade and tilt the surface in the
  fragment shader instead of pushing vertices (the low-poly pieces have too
  few to bend).
- **P5.33 Enemy chassis kits are no longer mounted.** The nine generated
  silhouette kits (boxes stacked on the hull) clashed with the real model
  and are generated art under v2.4; enemy mechs differ by paint (the texture
  tint) and chassis scale. The kit GLBs stay until the P7 purge.
- The pilot's camera leaves out the own hull, sensor mast and front hoses
  (`Layers.RENDER_OWN_HULL`), which would fill the windows; they still cast
  shadows.

### P6a S3 persistent world core (v2.3 section 5)

- **P6.1 Debris records.** `DebrisRegistry` (RefCounted) keeps every settled
  piece as one 64-byte record (MultiMesh layout: 3x4 transform + colour) in
  32 m cells; `DebrisPool` keeps the live rigid bodies (cap from
  `budgets.tres`), turns a resting one into a record, and wakes records back
  into bodies on blasts and footsteps (`data/city/rubble.tres`,
  `RubbleConfig`). Pieces of `big_piece` (1.5 m) and up are *frozen*: drawn
  in 128 m blocks (16 cells, for the draw-call budget) with their own box
  colliders; smaller ones are *baked*: drawn per cell and raising a
  heightfield. Colliders only exist within `collider_ring` (400 m) of the
  mech. Counters: created = active + frozen + baked, never anything else
  (checked by the unit tests, `city_collapse` and the perf scenes).
- **P6.2 Heightfield at 1 m, not 0.5 m.** Each cell's baked rubble is a
  33 x 33 `HeightMapShape3D` (1 m samples, 45 degree chamfered ramps,
  `heap_slope`); at 0.5 m the shapes for a 1.2 km city took 4x the memory
  for footing nobody can tell apart at mech scale.
- **P6.3 Size LOD by visibility range.** Small pieces stop drawing past
  `small_range` (320 m), big ones past `big_range` (1.1 km), instead of
  merged meshes and impostors.
- **P6.4 Full pool: spawns queue, nothing freezes in flight.** At the body
  cap a new piece takes the slot of the one that has rested longest, else
  waits in a queue (`spawn_per_frame` drained a frame); a queued piece older
  than `queue_age` (4 s) is laid straight on the surface as a record.
- **P6.5 Recovery.** A piece that falls below `recover_below` or leaves the
  map is put back on the surface above where it left (`recovered` counts
  them), never deleted.
- **P6.6 Stains are composited colour, baked dry.** `StainLayer` keeps one
  256 m tile per chunk (512 px, so 0.5 m a texel) drawn as a quad with
  `stain_tile.gdshader`. A ground decal leaving the decal pool paints its
  dried colour into the tile (no separate blood / scorch / oil channels, no
  wet-to-dry shader on baked stains: the live decal already dried). Decal
  textures do not refresh after `ImageTexture.update()` in this renderer, so
  tiles are quads, not decals. Roof and wall decals still bake into quads
  (`VfxManager._bake`). Over `budget_bytes` the farthest highest-resolution
  tile halves; nothing is dropped. Rubble does not sample the stains.
- **P6.7 Streaming deltas stay in RAM.** A chunk leaving the near ring packs
  its cells' records and its stain tile (ZSTD) and unpacks them on return
  (`stream_persistence` checks identical hashes after a 2 km round trip).
  Spill-to-disk is not built: a million records pack to 63 MB.
- **P6.8 Gore lowered mid-mission** keeps blood already baked into stains.
- **P6.9 Severed monster parts** stay their own nodes outside the pool.
- **P6.10 Wake order.** A blast wakes the largest pieces within 1.3 times
  its radius first, at `blast_wake` m/s per point of damage (capped at
  `blast_wake_max`), as many as free bodies and `wake_per_frame` allow;
  footsteps kick only small pieces (`footstep_pieces`).
- **P6.11 Rubble slows by depth.** The mech's rubble penalty and the
  monster's `monster_slow` scale by the heap depth under them over
  `full_slow_depth` (2.5 m).

### P6b S4 destruction sim core

- P6.12 Load paths (6.1): `StressGraph` per building, built from the intact
  grid. A column's capacity is its intact design load times the structure's
  `safety_factor` (the spec gives no section sizes to compute one from).
  Load runs down each floor along a distance field from its grounded
  columns, split evenly between the nearer neighbours: no beam bending or
  moments.
- P6.13 Progressive collapse (6.2): at most `stress_failures_per_pass`
  columns fail a pass, worst ratio first, passes `stress_step_time` apart;
  then the support pass drops what lost its path to the ground. A ductile
  column (steel) buckles within `1 + ductility` of capacity and gives after
  `buckle_time`; buckling shows as a darkened cell and dust, not a bent mesh
  (no bendable column asset until P7).
- P6.14 Toppling: a falling section whose cells still rest on part of the
  floor below pivots about the far edge of that support (`StressGraph.topple`)
  until `topple_angle`, then falls on with what it gained. (What it then
  meets it breaks since 2026-12-28, see the end of this file.)
- P6.15 Fracture (6.3): one debris material for the pool (`RubbleConfig
  .material`, concrete); a piece breaks when its energy per cubic metre
  (landing: 0.5 rho dv^2; a blast: damage times `blast_fracture`, falling
  off to the radius) passes the material's `fracture_energy` (L1 pieces
  `l1_toughness` times it). L0 children are bodies, L1 children are L2
  pebbles laid as records on the surface below; children fill the parent's
  volume exactly (`FracturePatterns.split`), so L2 sizes come from the
  pattern scale, not a fixed 0.3 m.
- P6.16 Debris energy (6.4) is applied only to buildings a chunk hits
  (`energy_per_hp` of the building's structure); the mech and monster keep
  the capped hit from M6.
- P6.17 Rebar (6.1): a broken reinforced cell's chunk may hang on a pin
  joint at the face it shared with a live neighbour, and snaps after `rebar_hold_min`-`max` s.
- P6.18 Glass cascades (6.1) burst panels within `cascade_reach` cells,
  nearest first, with the sourced shard effect and the existing glass
  burst sound; material break sounds reuse the bank's events.
- P6.19 Fire (6.2 secondary collapse): burning `FireGrid` cells under a
  steel-frame building heat its lower `fire_floors` columns (`MaterialDef
  .fire_weaken_rate`), which can then fail under their own load.
- P6.20 Settled rubble colliders moved to their own layer (`Layers.RUBBLE`):
  the mech, debris, shots and ground rays hit them; the monster's body
  wades through (its feet still plant on them), so heaps no longer stop it
  from digging out a perched mech.
- P6.21 `WorkScheduler` admits a queue's next job in a frame only if one as
  long as its last job still fits the budget (the first job always runs),
  so a frame overruns by at most one job.
- P6.22 `BotPilot` keeps clear of intact hazards whose blast would reach
  it: its own footfalls set off a gas station under it, and the chain
  killed it in `playthrough_win`.

### P6c S5 destruction set pieces

- P6.23 Hero set pieces (6.3): only the landmark (`hero_shards` 60) shatters
  at runtime, one section at a time (`HeroShatter.busy`); its convex shards
  are their own bodies that freeze where they rest. They are not registry
  records (those are boxes), so they are not packed by the streamer. The
  shatter holds its body slots in the debris cap (`DebrisPool.reserve`,
  which freezes the longest-resting pieces to make room; under 8 slots it
  falls back to the baked patterns); a shard freezes after resting 1 s, or
  after 15 s awake.
- P6.24 Craters (6.5) are a scorch and crack stain plus a rim of rubble
  records; the ground itself is not deformed.
- P6.25 Bridges and elevated highways (6.5): a span sinks `span_sag` m
  through its pre-fall stages, and a section with live deck beside it
  hinges at the tear (`StressGraph.topple` counts same-floor neighbours).
- P6.26 Tanks spill as a scorch stain under the fire they start; props in a
  fire char (vehicles become dark wrecks, trees burn through and fall); a
  lit lamp post that falls throws sparks. No separate pole prop.
- P6.27 A structural solve runs over several integrity jobs: `StressGraph`
  `begin` / `step(cells)` solve whole floors top down into scratch arrays and
  swap them in when done (`CityLayout.stress_cells_per_job`), so a 1,000-cell
  tower no longer takes 1.5 ms in one job; one column fails per finished solve
  and the next solve starts at once, up to `stress_failures_per_pass`.
  Collider rebuilds replace only the boxes that changed. Scenarios count jobs
  over the simulation budget (`WorkScheduler.jobs_fit`: one in 200, none over
  three times it) instead of failing on one wall-clock outlier. The flood
  puts out fires lit in its water every frame, not once.
- P6.28 Mission maps (spec v2 "Small 3x3, Medium 5x5, Large 8x8 km"):
  `RunMapConfig.map_half` by the node's region (an Elite one size up, the
  Apex Large); quick fights and scenarios outside a run are Small. The fight
  core (`City.build`, 1.28 km: props, fire, smoke, utilities, biome
  features) sits in the middle; a `ChunkStreamer` over `WorldGen` fills the
  rest of the map, in WorldLayout's zones for the city or the biome's
  archetypes elsewhere. Both take their streets, blocks and lots from the
  same plan (`StreetPlan`, "User requests: the city and its streets").
  Fire, smoke and the utility grids stay core-sized. The streamer keeps
  real buildings around the monster as well as the mech, and the loading
  screen waits for them. The ground runs `HorizonDef.ground_margin` past the
  edge, the containment is the edge, the horizon rings start past it. A
  Hunt's monster starts `MissionDef.start_distance` (1 to 3 km, kept on the
  map, on a street crossing) from the mech and walks in, shown at the
  radar's rim; it starts no attack farther off than its longest reach.
- P6.29 Dense dressing (spec v2.3 4.1 to 4.3): `ScatterDef` kinds
  (`data/world/scatter/`, 23 Poly Haven CC0 models derived by
  `tools/derive_scatter.py`) listed per `ZoneDef.scatter`,
  `CityLayout.scatter` and `BiomeDef.density`; `ScatterGen` places them per
  block by rule (kerbs, yards, parks, roofs) as Bridson Poisson-disc sets
  thinned through a simplex density map; `ScatterField` draws one
  MultiMesh per kind and 256 m group with fading visibility ranges and no
  physics. T1 crushables tip over into wrecks rather than waking as rigid
  bodies; T0 flattens. Feet, blasts, landing sections and the mech's legs
  crush them; roof pieces fall with their cells. A streamed chunk's dressing
  is made once on its worker and kept (hidden out of range). Targets counted
  in `test_scatter` on the streamed zones: downtown 40+ street pieces per
  100 m of street, 120+ buildings a km², footprints 60 to 75% of built
  blocks, a roof piece or more per roof; suburbs 150+ houses a km² and 3+
  trees a lot; forest parks 8,000+ trees a km². The fight core holds 200 to
  220 buildings (122 to 134 a km²) but keeps open lots for the fight, so its
  coverage is below 60%. Industrial yards carry barrels, tanks and crates:
  no free shipping containers, silos or cranes were found (P7). Trees are
  the real ones of P7f (`TreeKit`).
- P6.30 Ambient life (spec v2.3 4.4): `AmbientSim` (RefCounted) runs the
  traffic and the crowds, `AmbientLife` draws them as MultiMeshes the GPU
  moves (`ambient_motion`: each instance is an anchor, a velocity and a
  start time on the `ambient_now` clock), so the CPU touches an agent only
  where its leg ends. People are a CC0 animated human posed by
  `tools/derive_civilian.py` into a pose texture (vertex animation, no
  skeletons). Counts scale with `QualityPreset.ambient_life` and the
  governor's AMBIENT knob, which hide agents but never wrecks. How they
  behave and die, and how many there are, is under "User requests: the city
  and its streets".
- P6.31 Impostors (spec v2.3 4.3): a tree is drawn whole up to
  `QualityPreset.tree_detail` and as two cards of its own picture past it,
  each tree by its own distance, dithered over (`TreeKit`, P7f). HLOD
  (chunk merges) and visibility ranges were already in place; city
  occluders are the intact buildings' own boxes (`Building._add_occluder`).
- P6.32 Performance after S6 (spec v2.3 2.1 budgets in `perf_budget`): the
  denser city and its streamed buildings pushed the integrity slice and the
  frame time over. Shockwave rings collect their buildings once at spawn;
  fire weakening skips buildings away from burning cells and caches column
  positions; rubble colliders rebuild once a cell has been quiet for 20
  frames (`DebrisPool.BODY_WAIT`, `flush()` builds them all); a finished
  stress solve applies its result in its own integrity job;
  `stress_cells_per_job` is 200; the arena re-ranks streamed chunks every
  sixth frame. The integrity budget is gated on the 99th percentile of the
  frames that ran integrity work (1.0 ms), reporting the worst single job
  (2.6 ms, one floor's solve or a collapse), since one job cannot be split.
  `perf_streaming_sprint` gates the 100 m/s streaming hitch (4 ms).
  Draw calls are the main view's, as the budget table counts them; the
  dense scenes gate them and triangles when run under a display
  (`xvfb-run`), headless they read 0. `perf_dense_downtown` on Medium
  peaked at 871 main-view draw calls and 2.8 M triangles (budget 2,000 and
  6 M). With the real trees a forest seen from the cockpit's height takes 244
  draws and 1.04 M triangles, a swamp 269 and 1.10 M (1280x720, Medium): near
  trees are whole, far ones four-triangle cards, which cast every tree's shadow.
- P6.33 Effect density (spec v2.3 7.1, S7): the literal multiples are not
  met. Against the S0 baseline on Medium, particles reach 2.2x to 10x on
  average and 1.2x to 7.3x at peak (table in `PERF_REPORT.md` "After S7"),
  not 15x sustained and 50x at peak; emitters stay about 1x to 2.7x. The
  budgets bind first: 50x the sustained-combat peak (12,162) would be about
  600,000 particles against the 150,000 peak budget, 15x its average about
  58,000 against the 40,000 sustained one, and the overdraw cap (6
  transparent layers at p95) is what stops more cards in collapses and
  fires (mass_collapse sits at 5.5). So the density went where it reads:
  layered explosions (fireball, smoke, glowing streak sparks that bounce,
  colliding debris, embers, a column and a ground skirt), fires in four
  layers with heat haze, the collapse dust wave and street surges. Fire and
  smoke sources are not multiplied either: neighbouring fires share one
  smoke column (`smoke_merge`, 45 m) and fires past `flames_far` (250 m)
  show only their column and light, which is what kept fire_spread_forest
  under the layer cap. Effect pixel coverage has no S0 value to multiply
  (the baseline did not measure it); it is now 4.5% average and 13% peak in
  sustained combat. Coverage and overdraw are estimated on the CPU from the
  live emitters (`EffectMetrics`: each emitter a screen disc, its cards
  averaged over a 64x36 grid), not read back from the GPU, so they also run
  headless; S9 re-checks them on hardware. Emitter counts leave out
  sub-emitters, which the S0 count included, so the emitter multiples read
  low. `perf_budget`'s hitch gate is flaky on this VM (29 to 65 ms worst
  frame across runs of the same commit, before and after S7).
- P6.34 Blood sprays (spec v2.3 8, S8): drops collide with the GPU's
  camera-following heightfield and burst into splash sub-emitters, but the
  splats they leave come from the CPU, not from GPU collision callbacks
  (Godot has none): each spray throws `gouts` (`BloodGouts`: gravity, wind),
  drawn as strands that stretch and break, and what each one meets gets its
  ground splat (baked into the stain layer when it leaves the decal pool),
  pool at the lowest point nearby from 7 m, streak running down a wall, BLOOD
  mark on the mech's plates or splat on the glass. Arterial arcs reach 20 m at scale 1 and 40 m for a Large monster
  (scale 2 doubles the launch energy). Reduced also turns chunk showers'
  chunks off, with strands, curtains and storms. The blood share of the
  effect budget is 0.375: 15,000 sustained and 56,250 at peak on Medium
  (spec: up to 60,000). `perf_blood_storm` peaks at about 15,000 blood
  particles, as its sprays fall and are replaced; the peak allowance is
  room for a Large death on top. Rain spreads pools (`RAIN_SPREAD`) rather
  than mixing fluids. `EffectMetrics` now counts box emission (storms,
  curtains) in an emitter's screen disc; it treated them as points.

### P7a R1 asset policy (v2.4 sections 3, 4, 7)

- P7.1 `tools/asset_policy.py` holds the small-gap rules (5% of a
  category's files and 2% of shipping bytes generated, the generated
  fields, none in a forbidden category, no placeholder) and builds
  `docs/ASSET_COMPROMISES.md` and `docs/GENERATED_ASSETS.md` from the
  manifest; `check_assets.sh` runs its selftest and fails on stale logs.
  The `--release` gate (every slot real) is reported, not enforced, until
  R10 (509 problems at R1: every generated entry and slot). The spec's
  `approval: human` is the field `gen_approval`, because `approval` already
  holds the review state (proposed / approved / shipping). Categories for
  the caps go by manifest type (HDRIs count as textures, icons and fonts as
  UI). Release builds (`ContentRegistry.strict`, not a debug build) resolve
  a placeholder or missing slot to nothing with an error rather than its
  v2 fallback.

### P7b R3 VFX and texture sets (v2.4 6.2, 6.4)

- P7.2 `tools/fetch_vfx.py` replaces the generated flipbooks, decal library,
  windshield maps, detail normals and the industrial trim with sourced sets
  (Kenney's particle pack, StumpyStrust's explosion, highwizard's
  fire, ohyhei's smoke, Keith333's cracked glass (CC-BY), ambientCG surface
  imperfections, ice and asphalt damage, Poly Haven burned ground) and
  the `vfx_texture_set` derived from them. Most of Kenney's sprites are
  single frames, so `EffectLibrary.FLIPBOOKS` gives each kind its own grid
  and whether it plays over the particle's life or keeps one random frame
  per particle. Fire, smoke, dust and explosions are filmed footage now ("the
  shooting" below). Closest-asset choices: sparks are Kenney's traces,
  glass shards its star glints, rubble chips its dirt; acid splashes use the
  blood set's splash frames; the windshield frost is the crystal edges of
  ambientCG's ice; rain drops on the glass are the blood sheet's drop shapes
  laid on a wrapping tile (a layout of sourced pieces); the ground crack
  decal is Keith333's radial cracks darkened. The windshield's cracks are
  the two photographed impacts (`glass_cracks.png`), turned and sized per
  crack, instead of the shader's drawn star. The industrial trim is Poly
  Haven's Metal Plate 02. The soft particle dot is Kenney's circle 05, not
  a gradient. `ProceduralTextures` (runtime decal fallback), the unused
  decals (hazard stripe, stencil, rust, road markings) and the two A2/A8
  generators are gone.

### P7c R7 city kit (v2.4 6.1, R7)

- P7.3 Buildings: `tools/fetch_city.py` fetches Poly Haven's two modular
  facade kits (urban apartments: plaster; factory: brick; CC0, 3 m modules)
  and `tools/derive_city_kit.py` (Blender) cuts them into the Building
  parts for a 5 x 3 m cell (`kit_<kit>.glb`: `panel` a window module
  between two strips cut from the plain wall, `door`, `wall`, `block`,
  `pillar`, `pillar_floor`, `plate`; walls get their thickness from
  Solidify, the slab is the wall laid flat). `Building._mesh` scales a piece
  to the grid's cell and floor height (`MeshUtil.from_scene`: a surface per
  material, LODs generated after the merge). Each kit's opaque texture sets
  (and the hangar concrete for the slab) are slices of three texture arrays
  (`kit_<kit>_albedo / _normal / _orm.jpg`, UV2.x a face's slice,
  `kit_facade.gdshader`, tinted by the instance colour: building tint,
  damage stages), so a piece is two surfaces, not up to six: one draw call
  per building part, plus the glass, which wears `building_facade.gdshader`
  (now only the glass: glossy, lit at night by the instance seed). At the
  arena's street view (Medium, software renderer) that is 1,218 main-view
  draw calls and 2.4 M primitives, 721 MB of VRAM (city and scatter
  textures now import VRAM-compressed), against 2,070, 10.6 M and 1.3 GB
  before the LODs, the arrays and the compression.
  `BuildingArchetype.kit` picks the kit (apartments: residential, house,
  landmark; factory: office, warehouse, dam, highway) and `facade_color`
  now multiplies its textures. The ground floor of a windowed building is
  `Part.DOOR`. The procedural window grid (windows per cell) is gone: a
  panel is one kit module; `windows_per_cell` 0 still means plain walls.
- Roof dressing is real: the wooden bucket on four utility poles (water
  tower), a utility pole preset scaled to the antenna height (mast), two
  rusted air conditioners; the beacon sphere is gone.
- Street props are real models sized to their PropStats (`prop_*.glb`):
  cars are GGBotNet's PSX Style Cars (CC0, OpenGameArt; seven models plus
  a grey sedan, the ambient traffic's, painted per car) and Mehozavr's
  UAZ-452 van, 4.6 m long, a model per prop by seed (`Prop.variant`); the
  lamp is Poly Haven's street lamp with its pole stretched to 10 m; the
  pump and transformer are its utility boxes (the transformer two back to
  back under the pole transformer and insulators); the fuel tank is the
  explosive barrel scaled to 3.6 m (now upright, 5.6 m tall: no sourced
  horizontal tank); the canopy a kit slab on utility poles; the shop 12 x 6
  m of apartment kit walls round a door. Props keep their own textures;
  instance colour is white (char and burn darken it), so `City.CAR_PAINTS`
  and `PROP_COLORS` are gone (trees keep the foliage tint until R8).
- Debris and rebar are real meshes fitted to the unit cube (`rubble.glb`:
  Poly Haven rock 07, a threaded bolt from the utility pole set), scaled to
  each piece's box; their texture is tinted to the piece colour.
- Far buildings (`WorldGen` HLOD boxes) wear the kits' panels as rendered
  head-on by the derive (`hlod_facades.png`, `hlod_facade.gdshader`), a
  cell and a floor per tile, instead of flat colour.
- Left for R8 (terrain surface): the sidewalk and park slabs (`City`,
  `WorldGen` pads), the horizon, biome features and the streamed world's
  ground; trees stay on R8's list too.
- `tools/gen_city_kit.py` and its generated buildings, industrial props, car
  and lamp are deleted.

### P7d R5/R6 mech kit, enemy mechs and supports (v2.4 R5, R6)

- Every arm weapon and module look is a piece of one real kit,
  `assets/models/mech/mech_kit.glb` (`tools/fetch_mech_kit.py`, then
  `tools/derive_mech_kit.py`): UNIT 666's rotary gun and cannon (left off the
  chassis before) as receivers, barrels and the plasma's stake, its shoulder
  pad as torso armor, its back dome as the shield generator; Poly Haven
  machinery for the rest (duct and pipe barrels, the ammo box magazines and
  utility pod, the searchlight as scope and visor, the crane's rails on the
  gauss, gas tanks and torch nozzles on the sprayers, the air conditioner
  heat sinks, the compressor tread, the generator reactor, the security
  camera radar, the utility cabinet missile pod, a power box tesla coil).
  The Poly Haven parts wear the mech's paints (`hull` matches UNIT 666's
  blue-grey plate under the run's tint, `dark`, `accent`; object-space
  triplanar so they do not swim), not their own colours: a yellow generator
  and red gas bottles read as junk bolted on. Barrels, hoses and muzzle
  rings are the industrial pipes in their own worn steel (see "User requests:
  the shooting").
- A slot binds a kit node (`"node"` in `content_slots.json`,
  `ContentRegistry.slot_node`); `ContentRegistry.instantiate_piece(slot)`
  returns the node freed of the rest with its `<node>__` prefixes dropped
  (Godot makes node names unique across a glTF). MechBody's primitive
  weapon and module fallbacks and `ModuleDef.look_size` / `look_color` are
  gone; a weapon or module whose slot has no piece shows nothing.
- `weapon_melee_bunker` had no slot and is not rebuilt. `mod_utility_pod` is
  the ammo box (the toolbox was fetched, then dropped).
- Enemy mechs were already MechBody on the real chassis at their
  silhouette's scale; the nine generated silhouettes, the wreck husk and the
  subdivided plate are deleted and the silhouette slots bind `chassis.glb`.
  The destroyed variant is the same body: `MechBody.burn_out()` (soot over
  every texture set, glows dead) and the wreck slump in `Mech._pose` (down
  `WRECK_DROP` 9 m to its knees, the hull pitched to `WRECK_PITCH`). An
  ejected pilot's mech slumps without the soot.
- Supports fly real models (`tools/fetch_support.py`, `tools/derive_support.py`,
  `assets/models/support/support_kit.glb`): Geibu3D's attack helicopter
  (CC-BY 4.0) for air strikes, 16 m, rotors spinning; one of its missiles,
  5 m and nose down with a missile trail, for the artillery round (no
  sourced artillery shell); SunixDev's bicopter (CC-BY 4.0), 3 m, for the
  drones. A downed carrier's wreck is its own model, charred, tumbling to
  the ground and burning (the debris box is gone). No CC0/CC-BY jet came
  in a format we can open (the OpenGameArt jets are `.blend` only), so the
  air strike is a gunship run.
- `tools/gen_mech_assets.py`, `tools/gen_modules.py` and the generated
  support heli, jet and tank, truck, car wreck and barrier are deleted.
- The cockpits are one kit, `assets/models/cockpit/cockpit_kit.glb`
  (`tools/fetch_cockpit.py`, then `tools/derive_cockpit_kit.py`), from
  Quaternius' Modular Sci-Fi MegaKit (CC0, OpenGameArt) and Poly Haven
  props. Each `cockpit_<id>` is a closed room (megakit floor, ceiling and
  walls by `cosmetic_style`) with its panes framed by the megakit's floor
  window; the walls are cut away wherever the eye looks through a pane
  (bisected by each pane's view frustum), so nothing blocks the glass and
  nothing opens elsewhere. Its struts are megakit columns at the bank's
  boxes (which still occlude the glass HUD), the console a centre plate,
  apron and dash; S5 and S6 stand on computer pedestals, S7 hangs from a
  post. What every cockpit shares (pipe racks with the spacecraft
  instrument, multimeter and radio, the power box, a circuit board,
  fluorescent tubes, the barber chair on a hollow column as the seat) is one
  `cockpit_dressing` piece mounted with it. The runtime parts are kit pieces
  too: screen bezels (the window frame at screen size), warning lamps (the
  megakit light, its lens retinted per alert by `MeshUtil.retint`), the
  hanging gas mask and cable, and the panel controls (an item holder base
  whose red inset lights in the control's colour; a multimeter dial as the
  button, a morse key under the multimeter's handle as the guarded switch,
  the drill press feed handle as the lever), all moved by the same tweens.
  `ContentRegistry.instantiate_piece` keeps a template per slot and returns
  duplicates. `tools/gen_cockpits.py`, the six generated GLBs and the
  cockpit's and controls' primitive boxes are deleted. The seat cannot be
  seen from the eye; it is there for the hull-less exterior shots.

### P7e R2 audio (v2.4 R2)

- All 295 files under `assets/audio/` are cut from real recordings: 172 from
  Freesound (CC0 or CC-BY, its high quality previews) and seven pieces by
  Kevin MacLeod (CC-BY). `tools/fetch_audio.py` lists and downloads them into
  `assets/_source/`; `tools/derive_audio.py` holds one recipe per sound
  (which recordings, from where, how fast, how loud), so any of them can be
  changed and rebuilt alone. No file is synthesised and `SoundSynth`, its
  startup bake and its cache are deleted: a sound event is a `stream` or
  `variants`, nothing else.
- Kaiju voices are animals slowed down and layered (lions, tigers, pigs,
  elephants, bison), their bodies wet foley; the mech is hydraulics, servos,
  robots and heavy machinery.
- Loops are crossfaded onto their own start in the file and carry their loop
  mode in the import settings; `test_audio` checks each looping event loops.
- The recordings are far apart in level from the synth's sounds, so each
  event's `volume_db` was moved by the measured difference, and a limiter on
  the Master bus catches the peaks of a full fight.
- Music is no longer three bar-aligned stems of one piece: no free set of
  matching stems with this mood was found. A drone, drums and a full piece
  fade over each other by phase (`SoundBank.music_levels`), and each is long
  enough not to wear out (114 to 138 s against 16 s).
- Comms stay sound-only: radio squelch and handset clicks, no speech.
- User request (a sound designer's reel): nothing that repeats may sound like
  a machine gun of one sample. What is heard often (steps, shots, blows, hits,
  splats on the glass, debris, explosions) has six takes, made of different
  recordings and different hits of one, shuffled so that none follows itself
  (`AudioStreamRandomizer`), and every such sound rolls its pitch and its
  volume anew (`pitch_jitter`, `volume_jitter`). Alarms and the interface keep
  their exact sound: those are signals.

### P7f R4/R8 nature, terrain and biome kits (v2.4 R8)

- Skies: six 2K photographs of open sky (Poly Haven `*_puresky`), one per
  time of day and one each for overcast and storm, drawn by
  `sky_panorama.gdshader`; the generated gradient is gone. Below the horizon
  the haze goes on, so no dark band shows past the edge.
- Horizon: real mountains. `tools/derive_terrain.py` bends USGS elevation
  data (public domain) of four places into rings round the map (`hills`,
  `alps`, `volcano`, `mesa`); the city has a skyline of far buildings in its
  own facades besides.
- Ground: every map stands on real sets (`Ground`: 13 slices of one pair of
  texture arrays, two per biome in patches). Streets, kerbs, slabs and road
  paint are laid on it by the shader in metres; only their layout is
  generated, which v2.4 allows for terrain.
- Rock: peaks, vents, heaps and pool shores are cut from a scanned cliff
  (`terrain_kit.glb`). Ice, lava, slime and lightning are photographs.
- Trees: a fir, a broadleaf, a swamp tree, a quiver tree and a burnt fir
  from Poly Haven (`tools/derive_nature.py`): the real trunk, and the crown
  as cards rendered from the tree's own boughs (the originals have
  millions of triangles). The two largest sources (the fir, 487 MB, and the
  street tree, 100 MB) are not kept in the repository; `fetch_nature.py`
  downloads them again.
- Village houses (kit "house"): Poly Haven's apartment walls and windows in
  stone, plaster or weathered boards, tiled gable roofs in three kinds, a
  brick chimney. Each house picks its wall, roof and paint by its seed. No
  free barn, silo or cottage kit fitted: those found are share-alike or GPL.
- The dam (kit "dam") is concrete right through, stepped, with sluice gates
  on its crest, stained by the leaks of a photographed wall. Its 3,050 cells
  make `dam_breach` a smaller share than before (0.033).
- The dam holds a reservoir (user-visible gap: it stood on an open plain):
  a lake ringed by crags, level with the crest, 44 m deep. A breach lets
  water fall through the hole, the level sinks as the valley floods, and
  whoever is in the lake wades on a footing 4 m under the surface
  (`Layers.SHALLOWS`; chunks and wrecks sink through it). Roads end at the
  dam. The lake has no swimming and no current.
- Snow lies on roofs and ledges by the season (`snow_cover`).

### User request: a darker, gloomier cockpit

- The CC0 kit is a clean white spaceship. `tools/derive_cockpit_kit.py` now
  repaints its textures: near-black worn steel with rust from the project's
  `metal_plate_02`, dried red where the stripes were, dark brown padding;
  the occlusion is baked into the colour, and the metal is rough and dull.
  The shapes are untouched.
- The sun lit the cabin through its walls (they cast no shadows), and the
  sky's ambient light filled every corner. The cabin is on its own render
  layer that the sun leaves out and takes no ambient light. It is lit from
  inside: a dim lamp in the alert's colour, the amber glow of the console
  screens (which dims with their power), and daylight through the window
  that follows the time of day, the weather and lightning.
- Dirt, dust, frost and scratches on the glass shone at night, as they are
  drawn unlit; they follow the daylight now. The films also mixed as if the
  tinted glass were solid, which drew a pale rim round every pane; they
  composite properly, and the rim is grime.
- `cockpit_capture` takes `--time=night` (dawn, day, dusk).

### User request: sharper console screens, the old look

- The console screens S1-S7 are back to their look before P4a: flat filled
  blocks with thin outlines, outlined gauges on a dark track, radar rings,
  dots and triangles, a plain frame. They still draw only through
  `HudDraw`: its new `flat` (a rectangle, filled or outlined), `poly`,
  `dot` and `arc` are made of the same solid line piece as `seg`, so no
  vector shapes come back (`test_diegetic_hud`, the procedural lint).
- They render at twice their layout size (`Cockpit.SCREEN_SUPERSAMPLE`,
  `size_2d_override`), so text and lines are sharp; the CRT shader works in
  screen UV at any resolution.
- The pixel filter leaves the console screens alone: `PostFx` sends their
  projected corners every frame and `post_fx.gdshader` samples those pixels
  unblocked. The world and the cockpit around them keep it.

### User request: more visual console screens

- S1 to S7 show pictures and gauges where they had rows of text; the flat
  look, the double resolution and the unfiltered pixels stay. The drawings
  are line traces of the game's own models: `tools/render_screen_art.tscn`
  photographs the mech, the four kaiju, the weapons and the shoulder pods,
  `tools/derive_screen_art.py` traces them into one atlas
  (`assets/ui/screens/screen_art.png`) with a line and a fill sprite per
  body part (`ScreenArt`, `data/art/screen_art.tres`). Rerun both after a
  model changes.
- S1 is the mech, each part in its condition's colour (green, amber,
  orange, red outline when destroyed) with an HP and an armor gauge beside
  it, structure as a column, repair charges as wrenches. S2 draws mech and
  kaiju from above, supports and hazards as icons, the next weather as an
  icon. S3 is the kaiju itself: a severed part is a dashed outline, the
  attacking parts flash, known weak points carry a reticle; its size beside
  the mech, its attacks and resistances are icons. Still no health on it
  (spec v2.1): the parts' colours are the same three states the frames on
  the glass use. S4 is the equipped weapons and dials, S5 a speaker with
  the voice's trace (sound only, no portraits), S6 a card per support, S7 a
  beating heart, the ECG and dials for lungs, stress and sync.
- Icons are 70 Game-Icons.net SVGs named by what they stand for
  (`assets/ui/icons/<id>.svg`, `tools/fetch_icons.py`, CC-BY 3.0): the ids
  come from the data (`weather_<id>`, `support_<id>`, `attack_<id>`,
  `mission_<kind>`, `dmg_<category>`), and `test_assets` fails when content
  is added without one. They replace the 26 of the asset pass, of which one
  was in use.

### User requests: the HUD on the glass

Spec v2.1 1.3 draws the HUD additively on each pane's quad, depth-tested, so
pillars and crossbars cut it in half and whatever met one became an edge
arrow. The user asked for a HUD that split windows don't ruin, then for no
mark on the cockpit's metal at all, then for a look closer to Evangelion,
then for that look without Japanese, all in amber, with triangles for its
hexagons, and in a more serious typeface.

- The HUD is one flat canvas over the whole window (`CockpitDef.hud_rect`;
  one canvas pixel is one screen pixel at 1080p in the default view).
  `PostFx` lays it over the finished picture through the pilot's camera
  (`Cockpit.hud_projection`, `glass_hud.gdshader`), so it still stays put on
  the window as the head moves, but neither the upscaler nor the pixel
  filter blurs it. Console screens in front of the window still hide it. It
  is ordinary alpha with a dark halo: additive amber vanished on a bright
  sky and on white frames.
- Every fixed widget (compass and speed, warnings, prompts, repair menu) has
  a zone that lies on one pane (`HudCanvas.lay_out`). With one wide pane they
  stand over, under and beside the reticle; with split panes the left ones
  take the compass and the repair menu, the right ones warnings and prompts.
  A pane that shatters shows nothing and the others take its widgets.
  Warnings are one list, the most urgent first, that runs through the zones,
  so two never overlap.
- Nothing is drawn on metal. A mark, frame or label whose box does not lie
  on one intact pane is left out (`_shown`, `_put`, `_wedge`), and lines that
  belong to the world behind the glass (danger zones, projectile arcs) are
  cut at the pane's edge by the shader's mask (`panes`, two boxes a pane:
  `opening` and, where the glass is no rectangle, `more_glass`).
- Where a pillar hides the reticle (the split and the quad window) wedges
  and rulers on the glass beside it point at the aim from each side, and
  threats stand in the same lane, clear of the warnings.
- What the eye sees of each pane is measured, not derived (neighbouring
  frames and side screens cover parts of some). `test_cockpit_variants`
  casts rays through every opening of the built cockpits, checks each
  widget's zone lies on one pane, with a pane broken too, that no box reaches
  over metal, and that the shader and the drawing agree on where things are.
- The look is that of the show's command screens, by its grammar and not by
  any of its names, marks or logos: black slabs with a heavy headline and a
  small line under it, hazard stripes at both ends, triangle alarms, a
  compass as a ruler, a phase card. All of it is one amber (or the chosen
  colour-blind hue), so danger shows by form: solid blocks instead of
  outlines, blinking, hazard stripes. The console screens keep their colours.
- One typeface throughout, B612 (OFL): the glass, the console screens (B612
  Mono) and the menus. It was drawn for airliner cockpits, so its figures
  stay apart at a glance; it replaces Barlow Condensed, Chakra Petch and
  Share Tech Mono of the asset pass.
- A body part's frame carries its name only; one that is neither aimed at
  nor weak goes without where another label stands (the best sensors track
  every part, and their labels covered the monster).
- The narrow slit's three upper screens stood on pedestals and a post in
  front of its window and other screens; they hang on arms from the front
  wall now, and its window sits 0.1 m lower so the reticle is on the glass.
- Short of power the glass dims to half, not to a third, so its warnings stay
  readable. The hatched and triangle patterns repeat now; they never had, so
  banner ends and danger zones were solid blocks.

### User requests: a mech out of action

- **No control at all while disabled.** Overheated, hit by an EMP, stunned
  or held (`Mech.disabled`), the mech locks up as it stands: legs (to a stop
  in `seize_time`), hull, arms in mid-punch, the hand cursor and the pilot's
  head. Spec v2 7.5 calls an overheat a forced shutdown; ours took only the
  weapons and the shield, and v2.30 above left the pilot free to look
  round. A held player can still mash boost to break free, which is all
  there is to do then. Bots and enemy mechs live by the same rule.
- **No internal battery.** Spec v2.1 1.8's reserve (five minutes at reduced
  output once the reactor is nearly gone, then a shutdown; eight seconds in
  overdrive) is gone. A damaged reactor still lowers the power there is to
  share out, as in spec v2, and overdrive keeps its own gauge.

### User requests: the city and its streets

Asked for: a city off the grid, more tall buildings, more people and
traffic that panic realistically, people who bleed and cars that plough
into crowds, street lamps that light the streets.

- Streets come from `StreetPlan` (RefCounted, pure data): a street cuts the
  map in two, others cut the halves, a little off the middle and up to
  `street_tilt` degrees off square, until blocks of 34 to 150 m are left. So
  blocks are uneven, streets differ in width and meet at T-junctions at odd
  angles. Only the two middle avenues and the street under the elevated
  highway are set. `WorldGen` cuts blocks into lots along their own edges
  and turns every building to its street, so no two rows line up. The fight
  core and the streamed outskirts are the same plan: no seam between them.
  A lot may stay open and a block be a park (`fill_chance`, `park_chance` of
  a zone or biome). The core keeps two clear zones for the fight's start.
- What towers brought to the fight: a mech is hurt at most once every
  `debris_damage_every` seconds by whatever falls on it, chunks and landing
  sections alike (a tower comes down in a dozen sections and dozens of
  chunks: 2,000 damage in one fight). A kaiju takes them all. Rubble that lay
  on a floor falls with it and raises no hill in the street below. The kaiju
  digs through a heap that covers the mech, and steers round towers.
  Missiles turn in tighter for their dive on the back plates.
- Every fight has its own city: a run's node seeds it (the same again when
  the run is continued), a quick fight draws a new one (`Arena.city_seed`).
  In half of them the landmark, the elevated highway, the gas station and the
  substation stand on the other side of the middle avenue
  (`CityLayout.for_seed`). Until now `randomise` was off, so every fight had
  the plan of seed 1337. Scenarios and captures still do (`layout_seed`;
  `-- --city=<seed>` or a capture's `city:<seed>` for another).
- Towers: a centre zone (`WorldLayout.centre_radius`) of 24 to 44 floors
  (`tower_glass`, `tower_stone`, `tower_fins`; three facade kits from
  ambientCG's CC0 sets) and a landmark of 55 to 57, up to 235 m, with
  setbacks. Towers have wider cells than houses, so a 200 m one costs about
  what a 60 m block did. Support aircraft climb over the roofs on their way
  (`SupportUnit._altitude`), a kilometre of skyline was raised to match.
- Traffic obeys lanes, lights and headways until something frightens it.
  Then drivers leave their lanes, run the lights, pass on the wrong side and
  over the kerb, crash, or abandon the car and run; people run from what
  they fled, hide in doorways, or stand (`AmbientConfig`: `nerve`,
  `ruthless`, `dodge`, `patience`, `abandon_chance`, `hide_chance`). A few
  drivers do not brake for a crowd. Everyone lived in 1,000 cars and 3,400
  people within 450 m of the player, the first crowds thickest round them (265
  people in the window's view of the main crossing instead of 130, for the same
  cost); who falls behind is brought back ahead,
  out of sight. The far rings have none.
- A person run over, stepped on or blown up leaves a body, a pool and
  splats, a car that hits one trails blood behind its wheels
  (`StreetRemains`, blocks of 128 per 128 m tile, only ever added to). None
  of it is pooled, faded or removed. Since v2.9 their blood goes through the
  same system as a kaiju's (by the user's word); with gore off the dead lie
  clean.
- Street lamps (spec v2.3 2.3 caps lights at 24 + 2) are outside that
  budget, which is the effects': about 800 a km², static, without shadows,
  one to two reaching any spot, switched off past `QualityPreset.lamp_reach`
  (some 60 burn at once on Medium). They light at dusk
  (`TimeOfDayDef.street_light`), fall with their pole and go dark with the
  district's power. Traffic drives with its lights on after dark
  (`car_lights.gdshader`: glows and the light on the road, drawn with the
  cars, no real lights). Their light on what towers over them is not theirs
  but one global colour (`street_up`), fading over 30 m of height.
- Trees cast their shadows from their two far cards, near ones too: whole
  they were about a million triangles of a forest's shadow map.
- Quitting while several chunks were queued hung the game (Godot's worker
  pool waits for low-priority jobs that no thread takes):
  `GameState._exit_tree` finishes them first.

### User request: the graphics update

Asked for: procedural noise, normal and roughness maps, ambient occlusion,
sun shadows, subsurface scattering, planar reflections, volumetric fog, rim
light, bloom on all shooting, ACES tone mapping and water caustics, cheap
enough for 60 FPS on an RTX 2070 at the default tier.

- Everything runs on Medium, the default; Low leaves out the mirror, the
  occlusion and the volumetric fog. `QualityPreset.fineness` sets how finely
  shadows, occlusion and scattering are sampled, `mirror` how large the
  mirrored picture is; `PerfGovernor` can shrink the mirror under load.
- Noise (`noise.gdshaderinc`) lays damp, dirt and wear over the sourced
  texture sets in the shaders; it makes no picture of its own. Far buildings
  get no normal map: it could not be seen.
- Planar reflections (`MirrorView`, `mirror.gdshaderinc`) are one half-size
  picture of the world upside down, taken for the nearest water or ice, or
  for the streets when it rains, and only while such a surface is in sight.
  Near buildings stand in it as their simple far shapes. The dam is left out
  of its own reservoir's picture (it hides what stands behind it).
- Forest and mountain maps have ponds (`BiomeGen`, `pond.gdshader`), and a
  city has one on its plaza, where the fight starts, so that reflections and
  caustics are seen in play; wading slows the mech a little.
  Caustics are thrown on what stands at the water's edge too.
- The sun's shadows reach 300 m on Medium in two cascades. The cabin takes
  no sun, no ambient light and none of the effects' lights: its own lamps
  light it.
- Tone mapping is ACES with a grading ramp per hour and weather
  (`data/art/grading/`). The ramps tint the bright tones but let the very
  brightest go to white, or fire could never look hot at dusk or at night.
- Godot's specular occlusion is off: it took the reflections of lit windows
  from wet streets at night.
- The pixel filter is off by default, but still in the video settings.

### User requests: the shooting

Asked for: fire and smoke on every shot that look real ("this genuinely looks
AI" of glowing tracers), epic and cool from the cockpit, with the emissive
bloom of an Instagram reel (a flame white in its heart, its colour in the
ragged ends, a tight halo, and light on everything around it).

- Fire, smoke, dust and explosions are filmed footage: Unity Labs' free VFX
  flipbooks (Thomas Iche, CC0) and Keith333's flame photographs (CC-BY),
  packed by `tools/fetch_vfx.py` into sheets that hold how light the smoke
  is, how hot it is and how much it covers. `fx_puff.gdshader` turns the heat
  into light (`EffectLibrary.GASES`: white, yellow, orange, red as it cools)
  and lights the smoke by the sun, the lamps and the city. A gun spits a
  flame, rolls it into smoke and leaves the smoke hanging; rockets burn and
  trail; the flamethrower and a kaiju's fire breath are jets of burning fuel
  (the breath used to be drawn as a laser).
- The mech holds its arms up, guns on top (`MechBody.ELBOW`, `GUN`): from the
  pilot's seat the old pose hid every muzzle behind the console. It does so
  outside and in enemy mechs too; the arms' hitboxes follow.
- Bloom (`EnvironmentBuilder.set_glow`) adds the fire's own light back to it
  through blurs of rising width. Only what is brighter than
  `TimeOfDayDef.glow_from` takes part, a higher bar by day than at night, so
  that a bright sky does not swim and the console screens stay sharp.
- What burns lights the world (`EffectLibrary.lamp`): flashes, explosions,
  jets while they pour, rockets and plasma bolts in flight
  (`ProjectileManager.LIT`), within the light budget. The falloff is gentler
  than nature's, so that a shot lights the street without bleaching the smoke
  at the muzzle. The flash setting scales all of it. Fast guns' lights
  overlap into a steady one: no flicker.
- A muzzle ring is two steel pipe flanges with their bolts, eight studs
  across the gap and a core between them, all cut from one real pipe
  (`ring` in `tools/derive_mech_kit.py`); it was a bent sheet of air duct
  that looked half transparent. The core glows white when the gun is held
  long, the flanges and the barrel's end only redden; plasma coils glow blue
  as they charge. The guns' paints reflected under one percent of the light
  and are brighter now, so that the metal shows its wear.
- The smoke of the Smoke Shells support and the flame of the ejecting capsule
  were spawned as continuous effects, which `VfxManager.spawn` cannot do, so
  they were never seen. Both show now, and such a call warns.
- Asked for next: fire and smoke that behave accordingly while the mech moves.
  What a gun lets off starts with the muzzle's own speed, its swing included
  (`carry`), and the air takes it away: smoke is thrown ahead of a running
  mech, slows, and streams back past the window. Flames shorter than
  `RIDE_TIME` and their light stay on the muzzle instead of slipping off it. A
  jet's tongues keep the way the nozzle pointed when they left it, so that
  fire bends behind a turning gun. A mech or a kaiju pushes the smoke, dust
  and flames it runs through aside (`VfxManager.wake`, a particle attractor
  that grows with the square of its speed). The engine's own emitter speed is
  no use here: it reads 0 for what moves in physics steps and nonsense for a
  pooled emitter that was just put somewhere else.
- The flamethrower's rolling fire and black smoke never lit: switching the jet
  on stopped at its lamp with a script error.

### User request: nothing comes through the cockpit's glass

Up close, a kaiju's arm or a wall could stick through the window into the
cabin. Three things keep the outside out now:

- The cabin is drawn in front of the world whatever the distances
  (`Cockpit.IN_FRONT`, the engine's z clip scale): panes, frames, consoles,
  lamps, labels and the sparks inside take the first tenth of the depth range.
  A new piece of the cabin gets it in `Cockpit.build`;
  `test_cockpit_variants` checks every piece.
- A kaiju's skin gives way (`pressed` in `master_organic.gdshader`): what comes
  nearer than 2 m to the pilot's eye flattens against the outside of the
  window, and round the hull further aside. It looks like flesh pressed on
  glass. Only the picture bends: hitboxes stay where they are. Skin that runs
  on behind the pilot is stretched from there through the cabin, and is not
  drawn.
- The player's mech has a second collision shape round its cabin (a 7.2 m
  ball). Looking down tips the whole upper hull forward, and the old capsule
  let a wall come within 0.3 m of the pilot's eye. Buildings now stop the mech
  about 1.7 m sooner, at that height only.

### User request: ripples, and murkier water

What walks into the water, falls into it or hits it makes waves now, and the
water no longer shows its whole bed.

- One square of water (256 m, half a metre a cell) is simulated on the graphics
  card (`Ripples`, `shaders/ripples.glsl`): two sheets of waves of different
  speed lie over each other, so that a step's rings spread and break up as
  real ones do. The square follows what stirs the water and sleeps 12 s after the last
  push. Every water shader reads it through `ripple()`: waves tilt the
  surface, bend what is mirrored in it as strongly as real slopes would,
  gather the light on the bed, and leave foam where the water was beaten.
- Ponds are basins now, 4 m deep in the middle with shores to walk up
  (`BiomeSim.bed`); they were painted on flat ground. Mech and kaiju stand on
  the bed and wade more slowly the deeper it is, and rubble lies down there.
  Frozen lakes stay flat: their ice carries.
- Legs push the water along and throw up spray; a foot that comes down into
  it, a falling block, an explosion and a jump each splash in their size
  (`BiomeWorld.splash`), with their own recorded sounds. Shots end at the
  surface in a jet of water. What would raise dust raises water there
  (`EffectLibrary.WET`), and nothing burns on it.
- The water is murky: from about a metre down the bed is gone, and the
  caustics show near the shore, on what stands in the water and faintly on
  the murk.
- A splash is built of the blood sets' real splatter sprites, stretched along
  their way and coloured as water, with filmed vapour over them: no free
  footage of a splash was found under a licence the project may use.
- Found on the way: rubble hung in the air for good when what it lay on
  belonged to the neighbouring 32 m cell and fell. A cell that loses its
  support wakes the cells it reaches into now.

### User requests: the kaiju's name plate, and what filming the fight showed

- "Make the name appear not on the kaiju's crotch": the frame of a whole kaiju
  or enemy mech is as big as its body now, and its name, size, threat and
  distance stand on one plate over its head (`HudCanvas.plate_at`): never below
  its waist, nor on the compass or the reticle; close up it moves to the top of
  the window and steps aside for warnings. The part aimed at wears only its
  name, beside its frame; a part behind the kaiju's own body or behind the
  compass wears no mark (the tail's stood between the legs). While the kaiju
  winds up, the pattern readout of the best sensors stands on the plate.
- The tail hung dead straight behind the hips and showed between the legs from
  the front. It lies in a curl to one side at rest and now and then swings over
  (`MotionProfile.tail_curl`).
- The ring of a stomp, a roar and the shock aura was a flat, half transparent
  torus. It is a front of the street's dust now that runs at the ring's speed
  (`shock_ring`, `EffectLibrary.RING_SPEED`), inside the pressure wave the
  explosions have.
- The kaiju looked like a pale toy by day: its hides are darker, their scales
  also lie over it ten times as large (the size of cars), raw meat is darker,
  and wet skin is never smoother than 0.2 (its round growths were chrome balls).
- A torn-off limb left a flat painted disc. Ripped muscle, a snapped bone and
  rags of hide (`tools/kaiju/stump.sculta`) stand out of both cut faces now
  (`MonsterBody._tear`; none with gore Off). A dead kaiju's heart stops and its
  lights go out (`MonsterBody.life`), a torn-off piece's at once.
- A kaiju that roars throws its head back: close up, only its chin showed. In
  the finisher the mech's fist sinks between the ribs just before the blow.
- The glare of the eyes and the heart lay on the skin round them as rows of
  dots, the steps of the engine's scattering blur: what glows does not scatter.
- Dirt on the glass is grit; it was a brown film.
- After a panic the streets stayed half empty: half the places tried for a car
  to come back at lay in plain view. They are picked out of sight now
  (`AmbientSim._unseen`).
- The rim light is a thin edge: as wide as it was, it made jelly of a body by
  day and a hologram by night. The day's is weaker still, and torn flesh has
  none: all edges, it turned to white foil. At night the lamplit street
  throws its light up at what stands in it instead (`street_glow` in
  `rim_light.gdshaderinc`).
- The window's own veil is 1.2 % instead of 4 %, and the day has a little more
  exposure and contrast: the view was milky.
- The sky flashed white for one frame whenever the performance governor
  changed the volumetric fog's grid, and on most screens also when it changed
  the render scale: Godot then starts the fog anew. The grid is no knob of the
  governor any more (spec v2.3 2.4 lists it; at 50 cells a side it saved next to
  nothing), and its size is one that no step of the render scale changes on
  common screens (`test_perf_governor`). A window of an odd size may still
  show it.
- "Make all blood dark like the single splats on the glass and make it all drawn
  in the same artstyle": all blood takes its one dark maroon from
  `FluidProfile` (and, since v2.9, its shapes from `blood_shapes.gdshaderinc`). The photographed spatter and the bright
  red of fresh sprays, sunlit wounds, meat and street blood are gone.
- "The kaiju actively bursts out blood and that's what lands on the mech": the
  splats on the glass used to appear at random spots, some of them without any
  blood in the air. Now a wound throws gouts (`BloodGouts`: strands flown on the
  CPU in one draw call), a share of them at a mech within 110 m, and each lands
  on the very spot of the pane, plate, wall or street it meets, in the direction
  it came from (`GlassFilm.land`). A kaiju's part tears open at each third of
  the health it loses (`Monster._erupt`: a fan, chunks and a pumping jet), and
  the finisher's thrust empties the core over the mech.
- Splats on the glass are as large as they are on the pane in metres, run down
  it from their lowest edge, dry, and the wiper takes away what its blade has
  passed; what lands behind the blade stays. The glass's own scratches and
  reflections no longer shine through them.
- Raw meat was smooth and pink: opened hide, cut faces and wounds show the
  fibres of a muscle, soaked and dark, and skin scatters light by metres
  (`subsurface_scattering_depth_scale` 1: a body 60 m tall shone like wax).
- The biped's core was a brown disc with a saw-toothed rim. Its chest is a raw
  cavity now: the skin sinks into it with torn, swollen lips, a heart whose
  cracks glow hangs at the bottom on its vessels, and two rows of ribs close
  over it, breathe and swing open with the core. Its lips tore into strands
  when it roared, for the edge of the upper one was bound to the lower jaw, and
  it had no teeth. The mouth is cut back to the cheeks and holds four rows of
  fangs, a tongue and strings of spit that an opening jaw draws out.
- "Use this for modelling from now on (it's called Forma)": the tool is called
  Sculta now (npm `sculta-3d`, pinned to 0.5.1 in `tools/derive_kaiju.py`).
  Ribs, heart, fangs, gums, tongue and the cut of the mouth are its first
  models (`tools/kaiju/*.sculta`). This overrules v2.4's "no generated models"
  by the user's word: the parts are set into a sourced sculpt or stand in the
  manifest as "modelled", and wear sourced materials. The tool's own licence
  (GPL-3.0) does not reach what it makes.
- Torn flesh flew as round sprites cut from a leather photograph and bone as
  flat splats. They are Sculta's models now: frayed bundles of muscle, a rag of
  hide, meat round a snapped bone, splinters, tumbling, each particle one of
  the shapes in a single mesh (`tools/derive_gibs.py`, `gib.gdshader`).
- Bullets into a weak point threw a spray each (30 a second from a minigun):
  now 100 damage add up to one (`Monster._bled`), and the bloodier the window
  is, the less more of it is thrown there.
- The finisher ended inside the falling kaiju: its thrust now throws the mech
  about 30 m back (`MechStats.finisher_push`), which also keeps the death in
  view.
- A collapse left black, glossy blobs: rubble is broken concrete now, with the
  building's own colour on it (`DebrisPool.CHUNK_ALBEDO`).
- Godot had unpacked 114 textures of the models without compression, about
  730 MB of video memory. `tools/compress_textures.py` packs them after an
  import, and `check_assets.sh` fails if one is left.
- The glass said "SYNC DESYNC"; it says "SYNC LOW".
- The energy shield was a faint grid on a sphere that flashed as a whole. It is
  1,280 triangular plates now (`tools/mech/shield.sculta`, a middle point and a
  number baked into each by `tools/derive_shield.py`), to go with the
  triangles on the glass: they fly in one after the other when it is raised,
  and a blow makes the ones it met flare and recoil while its wave runs over
  the rest (`Mech._hit_shield`, `shield.gdshader`).
- An acid pool was a flat glowing disc. It is one of the drawn pools of the
  blood set in the acid's colour (`VfxManager.puddle`): it runs out from where
  the spit landed, boils up in bubbles (`tools/kaiju/acid_bubble.sculta`),
  spits, fumes, lights what is round it and dries to its burn. All acid is as
  dark as it already was on the glass, not the colour of highlighter pens.
- A mission's site was marked by a pole with a ball on top and a glowing ring.
  It is a lattice mast on three legs with a triangular lamp, and triangular
  markers that point at it from the edge of the site
  (`tools/city/beacon.sculta`), all lamps in the mission's colour.
- A shock wave's windows burst without a trace: each of its steps restarted the
  ten glass effects of the step before, and the panes stayed whole. One emitter
  throws every pane's splinters now (a spec's `shared`, `VfxManager._throw`),
  modelled as glass (`tools/city/glass.sculta`, `shard.gdshader`), and a broken
  window stays broken (`Building._shatter`), also over a chunk's reload.
- The first hit on a building made Godot fetch its cells back from the graphics
  card and wait for it; they are kept on the CPU from the start.

### User requests: the list of 2026-12-27

- "Guns should recoil backwards not upwards": a shot threw the arm, the gun and
  the pilot's view up. The gun runs straight back along its own barrel now and
  the arm gives with it (`MechBody.GUN_SLIDE`, `ARM_GIVE`), and the head is
  shoved back, not up (`CameraRig.shove_back`).
- "Rockets should make an explosion with smoke wherever they land": a rocket's
  burst was some 8 m wide beside a kaiju of 70 m. It is about three times as
  large, with a skirt of dust, dark smoke that stays for seconds, and burning
  pieces that drag smoke after them (a layer's `drip` and `drips`).
- "Remove the semi spherical shockwave around the explosion": no effect has the
  bent-light sphere any more (`shockwave.gdshader` is gone). A stomp and a roar
  keep their front of dust.
- "Remove the white effect on the screen when dashing": the speed lines of the
  windshield are gone.
- "When the right gun shoots a second time the fire and smoke don't appear": a
  hot mech's windshield drew its shimmer over a copy of the picture the engine
  takes before anything transparent is in it, so from 75 % heat on no fire,
  smoke or flying blood was to be seen outside. The shimmer bends the finished
  picture now (`post_fx.gdshader`), inside the panes only.
- "Whenever the right gun shoots there's no sound": eleven guns had no sound of
  their own. All have one now; the flamers and the acid sprayer, which pour,
  have loops (`MechAudio.JETS`).
- "The roar is not hearable", "the stomp sound is weird", "rocket explosions
  should make sound": there were four reasons. Breaking glass and rubble took
  every voice, and what had started first was cut off, mostly the roar
  (`SoundEvent.filler`: such sounds go first and never cut anything else off).
  Recordings reached their full force up to half a second late
  (`tools/derive_audio.py` cuts those in `HITS` just before their hardest
  moment). They were deep bass only, which small speakers do not play. And the
  world outside was heard through a 1200 Hz filter; it is 4000 Hz now, and music
  and the cabin give way when something loud happens outside.
- "Instead of the first three, all triangles consecutively turn black": the
  later ones' clock was below zero, where `fmod` never comes round. All of them
  go black one after the other and back.
- "Make the stunned // controls locked thing appear in a little amber triangle",
  "smaller, text in it bigger, in the corner where it doesn't cover anything":
  a solid triangle on its point (`HudCanvas.stun`), 170 px wide, in the upper
  corner of the window where the compass is not. Names, marks and warnings keep
  off it; the repair menu, which cannot be used then, makes way for it.
- "The dangling thing is misplaced or can clip through the windshield": the gas
  mask and the canister hung 10 cm from the glass from nothing at all. They
  hang on cords from the ceiling (in the dome from its frame), and swing back
  off the pane when they reach it (`Cockpit.HANGERS`).
- "Two cars are seen clipping into each other, they should collide", "I think
  a lot of crashes is okay", "add 1.5 times more cars and civilians": drivers
  steered round each other, but nothing ever checked whether two bodies
  touched (40 to 53 pairs of cars inside each other at any moment of a panic).
  Every leg is now checked over its whole length against the real outlines of
  the cars and wrecks on it. They hit, dent (`ambient_car.gdshader`), spin and
  stay as wrecks, with glass, steam and a crash as loud as it was hard. 1,500
  cars and 5,100 people.
- An orange haze stood over the houses near a burning block: the lights of six
  fires shone through the walls and added up in the fog. Only the fire with
  the smoke column lights the air now (`Fire`).
- "Remove the two cockpits where the center is blocked": the split dual-pane
  and the quad pane are gone (v2.1.2).

## Spec v2.9: physical blood (B0-B4)

What the audit (B0) found, and what became of it:

- Blood was 90 drawn sprites: decals on the ground and walls, quads in the air,
  splats at chosen spots of the glass, distance-field splats on the armour, a
  sheet of street marks. None of it knew how much blood there was, and each
  surface had its own look. All of that art is deleted. `test_blood` fails when a
  shader samples a blood picture again.
- **A kaiju's blood is endless** (`BloodModel`), by the user's word against the
  spec's finite supply ("Make blood infinite then, don't reserve it"): in bot
  fights a 71 m body was empty after 20 s. Wounds still pulse and clot.
- **Crowds bleed too**, by the user's word against the spec ("No I want crowds
  with the new physical system"), with 0.09 m3 a person: with a real 5 litres
  nothing would be seen from a cockpit 26 m up. Far from the eye
  (`StreetRemains.FLIES`) it lies there at once instead of flying. Still no
  count of the dead anywhere on the HUD.
- **One field for all surfaces instead of tiers A to C.** Ground, facades and
  everything else share `BloodField`'s 8 m bricks with five painted faces each,
  laid over the finished depth buffer. One surface per texel and face: of two
  floors less than a brick apart the marks land on the nearer one, and the
  undersides of things stay clean. Mirrors (wet streets) do not show it.
- **What moves gets marks of its own** (tier D): the mech's plates and the
  kaiju's body keep `DamageMarks` in their own space, cars and people a share of
  spatter, all in the same drop shapes.
- **Glass:** the spec names the washer of v2.5, which never reached us. The
  wiper key does both: once is a dry stroke, again during the sweep turns the
  washer on and sweeps once more. Drops that land while 65 % of a pane is
  covered shrink and run off (`GlassFilm.MOST`). Mud and acid go through the same
  film. Rain does not dilute it. The film lies only where the world is seen
  through the pane, never on the window's frame.
- **Rain** thins and streaks the blood on streets and walls as it is drawn
  (`blood_overlay`); no mark is changed or lost, so it is back when the rain ends.
- **Known limits:** blood in the air flies through the kaiju, parked cars and
  loose rubble (the ray mask leaves them out).
- A mark's time of birth is a half float: after hours of play its age is off by
  seconds. It only ages the colour.
- **One closed mesh instead of three shells** (6.1): the kaiju's own mesh carries
  the cells, and the skin shader sinks the ones that are gone. The floor of a
  pit is the same surface, so it can never open, and nothing is drawn twice.
- **Small bloody shreds instead of pieces of 1 to 6 cells** (6.3), by the user's
  word ("make them much smaller too, I doubt they'd fall off like this irl from a
  rocket explosion"): what a blast tears off flies as up to 160 shreds of 0.2 to
  1.2 m, soaked on every side. They fly in light arcs without rigid bodies and
  then lie as debris records for good.
- **No Seraph and no biomechanical monster** exists in this game, so chapter 6's
  rules for them have nothing to act on; enemy mechs keep losing plates.
- **Blood on the window is heard** by the user's word: gouts slap, spray patters,
  runs drip off the edge, dirt rattles, shreds of flesh slap on. Everything is a
  recording; how loud comes from the drops that really landed.
- Specs v2.5, v2.6 and v2.7, which v2.8 and v2.9 refer to, were never handed
  over; what they are said to rule is taken from the two that were.

### Left out of the destruction spec (user, 2026-12-28)

"Don't add that, skip" (D3): no bullet holes, crack textures or stains that
stay in the walls, no cover that wears through and lets shots pass. Bullets
raise dust, bigger hits break pieces out, walls stop every shot until then.

"In the destruction spec ignore D7, D8, D9": no toppling buildings as weapons
with warnings and a prediction overlay, no ruin profiles, no policy and perf
scenes of their own for huge collapses. What stands of them stands because
something else needed it: towers fall over their cut side and break what they
hit, and nothing that fell is ever deleted.

"Actually interiors aren't too important, skip them for now" (same day), then
"After this do the interiors": D6 is built, see "Rooms and people" at the end.

### Falling on each other, and to scale (user requests, 2026-12-28)

- "If a building falls onto another one it deals damage to it too": a falling
  part looks for other buildings in its way (`FallingPart._runs_into`); what
  meets one goes to bits there and spends its energy in it, room by room
  (`Building.rammed`: 1/2 m v2 over `MaterialDef.energy_per_hp`). The weight of
  up to six rooms pushes behind each that strikes (`DEPTH`), the body slows by
  what it spent. What is hit falls in its turn by its own load paths.
- A tall building whose foot is gone on one side goes over that side
  (`Building._cut_side`); before, it dropped straight down once nothing held.
- "A small chunk would barely do anything while a whole section should deal a
  lot": the same energy rule for a loose lump (`DebrisPool._hit_building`) and
  for a section, so the damage goes with the weight and with the speed squared.
- "Chunks should be of varied sizes": the saw's points claim room of their own
  (a power diagram, `BIG` in `tools/fracture_bake.py`): one way of breaking
  leaves a slab with most of the wall in it, the next two or three big pieces,
  then a mix, then crumbs. Two thirds of what a falling part sheds comes off in
  stretches of up to 2 x 2 rooms of wall or floor that fall as one
  (`FallingPart._shatter`, `Wreckage.burst`'s `off`), up to 12 m wide. The spec's
  limits (5 m, slabs 8 m) give way to the user's word. Loose lumps are 0.4 to
  4 m. Dust lies thick on some pieces and thin on most.
- Ceilings: a stretch lies down whole and does not break on landing; it never
  lies across a floor that still stands; corners and columns only fall in bits.

### Walking into things (user request, 2026-12-28)

"Stuff should break if the kaiju or the mech walks into them and it shouldn't go
through at any point for any time."

- Before, the kaiju smashed three spheres ahead of its chest and only while it
  walked, so strong cells stood inside it and its arms, head and tail went
  through walls; the mech waded through low buildings the same way, and its arms
  and guns through everything. Now every limb breaks what it is about to touch
  (`Contact`), whether it walks, turns, swings, falls or lies there.
- The mech now also walks through tall buildings (spec v2 13.4 let them block
  it): the wall holds it up until it has given way, and it goes on slower
  (`low_building_move_mult`). A dash still plows as before (`PlowRule`).
- What it stands on does not count as in its way: a mech on a roof keeps the roof.
- The mech's walking damage to cells (`building_bump_cell_damage`) and the
  kaiju's (`walk_crush_damage`, `charge_crush_damage`, `crush_heights`) are gone:
  what is touched is gone whatever its strength.
- Known limits: shreds and splinters in the air are drawn by the GPU and may cross
  a limb; mountains, rock slabs and the ground stop a body, they never break.

### Low buildings and tanks fail in their own ways (v2.8 5.1)

- **Low** is up to four floors, no rebar, more than two cells across
  (`Building._gives_way`): once a third (frames) or half (masonry) of its cells
  are gone it comes down whole, towards the side that was hit last.
- **Frames** (`MaterialDef.racks`: timber houses, sheet-metal halls and
  warehouses) shear over with their feet in place and their floors level
  (`FallingPart._rack`), shed boards and sheets on the way and let go at .75 rad.
  The roof of a timber house folds in, the sheets of a hall sail off.
- **Masonry** (the brick house, `cottage`) loses the wall that was hit: it tips
  outwards about its foot, the rest drops .6 s later, and stubs of the other
  walls stay, corners more often than the middle (`Building.stubs`).
- The village's one house is two now: timber and plaster (`house`), and brick
  and stone with wooden floors (`cottage`).
- **Storage tanks** (`tank`, industry): a breach sets off what is inside half a
  second later; the shell tears into sheets and the next tank catches it.
- Not made: gantry and pipe-rack folding, cranes and silos (no such building in
  the game), hinged guardrails and cable whiplash (no cable-stayed bridge).
- **What flies off is dirty** (user request, same day): `dirt.gdshaderinc` lays
  real caked mud, soot and a film of dust on every fragment, loose lump and the
  rim round a wound, from the moment it comes off.
- **Each material falls with its own sound** (v2.8 5.1): timber, brick and sheet
  steel have recordings of their own for cracking, coming down and landing
  (`MaterialDef.break_sound`, `fall_sound`, `land_sound`); before, every
  building came down as concrete.
- **After the second critique**: every fragment knows what it hangs on, so none
  floats; a tower with a floor more than a third gone tips over whole; rubble
  heaps up along the street it fell into; dust rolls out when it lands, not
  before; a burst tank's sheets are burnt black; crater rings have gaps.
- **Left out of v2.8** at the user's word: bullet holes, wall cracks and cover
  that wears through (D3), and D7, D8 and D9.

## Graphics picks (user approval, 2026-12-28)

- **Sun in the cabin**: `Cockpit.sun_beam` is a shaded spot light through the
  window, as bright as what one random ray a frame finds open towards the sun:
  towers and the kaiju darken it. Muzzle flashes and blasts throw shadows inside.
- **Craters** (`CraterField`): blasts of 140 damage and more, stomps and air slams
  leave holes for good. Only the picture is deep (the shader follows the view into
  the bowl); feet and rubble stay on the flat ground. Slabs of road stand round it.
- **Plasma jets** (`plasma_jet.gdshader` on `tools/mech/jet.sculta`): on rockets
  only. The mech's own thrusters have no flames: the pilot never sees them.
- **Greebles** (`tools/mech/greebles.sculta`, `tools/greebles.py`): on the guns and
  the window frames, which is what the pilot sees; not on hull, back or legs.

## The four-legged kaiju's mouth (2026-12-28)

- Cut into the sculpt back to its cheeks like the biped's (`mouth` in
  `tools/kaiju/tortoise.json`): the gape and tongue are modelled in Sculta, the
  fangs, gums and spit are the biped's, 3.3 times as large (`unit`). `box` says
  where the inside is; `solver: EXACT` cuts the skin over the opening away too.

## Open chests on every kaiju, and two old faults (2026-12-28)

- Only the biped had its raw chest; the others wore the core as a flat red disc.
  All four now have the cavity, ribs and beating heart (`maw` in their recipe),
  with hinges of their own, so the ribs swing open in the last phase.
- The tumours of `MasterOrganic` swell the hide by up to two metres, but not what
  is set into it: gaps opened at eyes, mouths and wounds. The skin now holds
  still there (CUSTOM0.w, written by `derive_kaiju.py`).
- Some facades glowed white-hot with a red halo, by day too. A wall and its
  windows are two surfaces of one instance; Godot numbers instance uniforms per
  shader, so the time a wall came loose (1e9: never) was read as the share of
  lit windows. Each value in the building shaders now has its own
  `instance_index`; a unit test keeps it so.
- Dawn and dusk had so much sunlit haze that the kaiju faded into it; the air is
  a quarter as thick and glows closer round the sun.

## The reel's ten tools (user request, 2026-12-28)

Looked at each for what it would add to the picture from the cockpit:

- **Jolt Physics**: in use (`physics/3d/physics_engine`), it is part of Godot.
- **Recast Navigation**: part of Godot too, not needed: kaiju and mechs walk
  through what stands in their way, traffic has its own road graph.
- **Voxel Tools** (ground that can be dug up): its one visible gain here, holes in
  the road, is `CraterField`'s, at a fraction of the cost and without an add-on.
- **Terrain3D**: hand-sculpted landscapes; the maps here are generated, their
  mountains are the horizon's.
- **Effekseer**: a second effects system beside the game's own real fire and smoke
  footage; it draws outside the engine's light, fog and motion blur.
- Textures, character animation, faster models, procedural terrain, custom engine:
  topics without a tool.

## Rooms and people (v2.8 chapter 6 and a user request, 2026-12-28)

"After this do the interiors", and "put people in buildings [...] make windows
transparent and openable for these NPCs and make the insides of rooms visible
from them".

- **Behind every window is a room**: nine kinds (office, meeting room, living
  room, bedroom, kitchen, shop, workshop, plant room, stairs), four ways of
  furnishing each in two sets of colours, 72 in all, modelled in Sculta
  (`tools/city/furniture.sculta`) and set out by the table in `tools/furnish.py`.
  A closed window shows it by two pictures with depth, from the front and from
  above, and one of the empty room (`room.gdshaderinc`), for no geometry at all: what
  is behind the one and below the other is solid, so a desk has a top and one looks
  past a chair. A breach puts the same room there for real (`Building._furnish`),
  with the same lamp lit or dark, and its furniture falls out, lies in the rubble and stays.
- **Not in the spec's way**: at most 72 rooms a building stand open rather than six
  floors; no bathrooms and no parking levels; no lift shafts that draw like
  chimneys; the fires, sparks and jets of a torn room are a picture that hurts nobody.
- **People** are at home behind three windows in five: they sit, stand and walk
  about, come to the window and wave when something hits the building or a monster
  comes near. All leave by the doors within 80 s; only where part of the building
  is gone or burns do they push the sash up (offices and towers: break the pane), climb
  on the sill and jump, the sooner the worse the building stands. A fall hurts by the speed it ends with: from a storey they limp, from
  three most are maimed, from 12 m they die where they land. Who is in a room a
  blast destroys is thrown out of it dead; who is in a falling building leaps or is
  buried. Who falls screams (`scream`, six real recordings). Nobody counts them (no casualty display or mention).
- **Pictures behind the glass, bodies outside**: a person at the window is drawn
  flat, 5 m away at most from the pane; on the sill they become one of the crowd's
  figures, in the same clothes.
- **Limbs** ("People should also get limbs torn off if they die in an explosion and
  bleed"): a blast tears heads, arms and legs off whom it kills, the nearer the more
  (`StreetRemains.torn`), so do long falls. A limb is the figure itself with all the
  rest folded away, so it costs one more instance; it flies, bleeds on its way,
  lands and stays, and the stump pumps blood for four heartbeats. Three in ten of
  those at a blast's edge live on without an arm or a leg, drag themselves on and
  bleed to death. Gore Off shows everybody whole.

## The glass, v2.5 (spec received 2026-12-29)

`docs/MECH_KAIJU_SPEC_V2_5_GLASS_VISUALS.md`. Its sections 2 (what lies on the
glass, and its care) and 2.5, 2.6 (the glass's optics) are built. The user then
stopped it ("skip and don't do the 2.5 spec. Don't delete the glass stuff
you've done but remove all the holograms/UI changes"): no holograms and no
layers of them (3), no night or thermal vision (5), no marks for crowds or
traffic (6), no palette that shifts with the situation (8). Where a later spec
names any of these, it is left out there too.

Kept from earlier requests: no casualties shown; the blood on the glass stays
the simulated film of v2.9.

How the state is kept (instead of 2.4's textures per region): each coat is
three numbers, for the glass no blade reaches, ahead of the blades and behind
them; the shader works out from the arms' geometry (`shaders/wiper.gdshaderinc`,
mirrored in `GlassFilm.Pane.round_at`) which one holds where, and the patterns
come from maps made of photographs. Exact at the blade's edge, no memory, and
`GlassState.amount` is the same sum on the CPU. Only fluids that splash
(blood, acid, mud, oil) have a simulated map.

Optics (2.5, 2.6) sit in two places. What a drop or a splinter bends is drawn
in the glass shader, which only sees solid things; what must also bend and light
up fire and smoke (heat shimmer, shock rings, tremble, fringes along the frame,
streaks, the sun's and the blasts' glare, lit grime, the console mirrored in the
glass) works on the finished picture in `post_fx.gdshader`. The glass governor
(9.2) is not a second one: `PerfGovernor` got its knobs and an order in
`data/perf/governor.tres`, so there is one hysteresis. White-outs: three a
second at most.

## Comms, desk and tally, v2.6 (spec received 2026-12-29)

`docs/MECH_KAIJU_SPEC_V2_6_COMMS_DESK_TALLY.md`, before the last speed pass, at
the user's word. The adaptive HUD (4) works on the glass HUD as it is: the
holographic layers D1 to D3 of v2.5 that it names do not exist.

- **2 (SAM):** the synthesizer is written from scratch after the published
  method, no SAM code was read or ported (`docs/LICENSE_EXCEPTIONS.md`).
- **2.4, 2.5 (joined segments, disk cache):** a sentence with a number or a name
  in it is not glued together from recorded pieces: its *sounds* are joined and
  the whole is spoken in one breath, which takes a worker 2 to 5 ms a second of
  speech. So there is nothing worth keeping on disk either; spoken lines stay in
  a memory cache. Rendered beforehand are the lines that may not come late
  (tier warning and critical, nothing to fill in).
- **3.1 (bus):** the radio's filter is a bus of its own ("Radio", into "Voice");
  the music ducks under "Voice" by a sidechain.
- **4.4 (H):** the peek key is J, because H has been the field repair since v2.1;
  on the pad, holding the panel mode shows everything (there is no radial menu).
- **4.3 (dwell):** the 2 s hold for a band before *more* is shown; less is shown at
  once, or a blow in the first moment of a band would leave the glass full.
- **4.2 (extra modes):** no night or thermal vision to take into account (v2.5
  ended with the glass).
- **4.1 (fade_group):** left out; the three layers, by each widget's
  `min_density`, are the groups that fade together.
