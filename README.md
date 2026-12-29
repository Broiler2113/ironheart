# IRONHEART

A roguelike run of fights: you pilot a 30 m mech, seen entirely from inside its
cockpit, against kaiju of 30 to 90 m and other mechs, in cities and wilds that
the fight tears apart.

Built with **Godot 4.8** (`godot --version` → `4.8.stable.official.6b1d9928d`),
GDScript only, no external runtime dependencies. Version 0.11.0. All 566
content slots hold real assets (scans, sculpts, photographs, film footage and
recordings under CC0, CC-BY and OFL, or cut from those, and a few models of our
own made in Sculta), listed in
`assets/ASSET_MANIFEST.json` and `CREDITS.md`. `CLAUDE.md` tracks the specs'
progress, `docs/DEVIATIONS.md` says where and why the game departs from them.

![The landscapes from the pilot's seat: the city at dusk and in a night storm, forest, mountains in snow, dam, desert, swamp, tundra, volcano](docs/pictures/biomes.jpg)

## Run

```bash
godot --path .                   # play
godot --path . -e                # open in the editor
godot --path . -- --start        # skip the main menu, straight into the fight
godot --path . -- --quality=low  # this run on another quality tier (low/medium/high/ultra; not saved)
```

The same `-- --start` and `-- --quality=` arguments work on an exported build.

## Controls (defaults, all remappable in Settings)

| Action | Keyboard + Mouse | Gamepad |
|---|---|---|
| Walk forward/back, walk left/right (where the cockpit faces) | W/S, A/D | Left stick |
| Sprint (hold, forward) | Shift | Hold left stick click |
| Turn the cockpit and aim (all the way round; the legs follow) | Mouse | Right stick |
| Free-look head (hold) | Alt + mouse | Hold right stick click |
| Left arm weapon (default: plasma bunker, hold to charge) | LMB | LT |
| Left arm alt-fire (plasma bunker: pile bunker, finisher) | Mouse 4 | Tap LB |
| Right arm weapon (default: rotary cannon) | RMB | RT |
| Right arm alt-fire (rotary: focus burst) | Mouse 5 | Tap RB |
| Shoulder missiles (lock on by themselves; fire) | E | Tap Y |
| Overdrive | V | D-pad up |
| Punch (left-right-left combo), grapple | F | X |
| Boost dash (tap; 3 charges) / jump jets (hold) | Space | A |
| Slide; in the air, air slam | C | B |
| Shield (hold) | Q | LB + RB |
| Vent coolant (hold) | R | Hold Y |
| Power preset Weapons / Shield / Mobility / Balanced | 1 / 2 / 3 / 4 | LB + D-pad up / right / down / left |
| Fine power adjustment | Ctrl + 1/2/3 | n/a |
| Cycle target part | Tab, mouse wheel | Tap right stick click |
| Repair (press to open diegetic selector; `1`–`7`, Tab/wheel, Up/Down, or click a part on S1 SCHEMATIC in panel mode to choose; press again/Enter to confirm, Esc to cancel) | H | n/a yet |
| Windshield wipers: dial Off / Intermittent / Normal / Fast; one sweep; washer spray; glass heating | N; Shift + N; B; M | n/a |
| Show everything on the glass while held (the glass otherwise shows less when the fight gets hectic) | J | Hold Back |
| Panel mode: hand cursor on the console's buttons, switches and vent lever (each also has its hotkey above; Settings has "Hotkeys only") | Hold Ctrl, click LMB | Hold Back, A |
| Skip intro | Enter | A |
| Pause | Esc | Start |
| Debug overlay | F3 | n/a |
| Debug: next weapon on the left / right arm | F1 / F2 | n/a |
| Debug: teleport to the crosshair, heal, kill targeted part, next phase, debris storm, god mode, pause, step one frame | F4, F5, F6, F7, F8, F9, F10, F11 | n/a |

Support calls are on Z, X, G and T (D-pad left, right, down).

Arm weapons each have a primary and an alt-fire: rotary cannon (spins up;
alt: a tight focus burst), plasma bunker (charge and release; alt: the pile
bunker), burst rifle (three-round bursts; hold alt to zoom), marksman rifle
(one heavy round; hold alt to zoom), autocannon (explosive shells; alt: an
airburst shell that bursts short of the crosshair) and double-barrel shotgun
(two blasts, then a reload; alt: a slug). What you carry sets the weight
class: Light mechs accelerate and turn faster and get an extra dash charge
but stagger more, Heavy ones the reverse; past the chassis capacity top
speed drops too. Modules that draw more power than the reactor gives scale
every system down. Overdrive (V) gives 8 s of extra speed, fire rate and
cooling, then a meltdown dumps heat; it recharges in 45 s.

The mech is fast (spec v2): it cruises at 28 m/s (about 100 km/h on the speed
readout under the compass) and sprints at 45; a dash bursts at 100 m/s and
spends one of three charges, each back in 4 s. Holding Space fires the jump
jets up to 40 m (the tank refills on the ground). A slide keeps your speed
and drops the cockpit; pressed in the air it dives into an air slam whose
landing shockwave hits everything around it. Settings has the field of view
(horizontal, 100 by default).

## The fight

Start from the main menu. During the intro the mech boots up, Control
briefs you over the radio and the monster walks in up the avenue (Enter
skips it). Quick fight is against KORVAN, the hand-made monster, through
four phases as its overall health falls (the boss bar); a run's missions
are against generated monsters with three phases (see Monsters below).

- Break it down part by part: head, jaw, arms and tail (these two sever),
  legs (a leg at 0 drops the monster for a few seconds; legs regrow if left
  alone) and the four back plates over the core. With all plates on the
  core takes a fifth of the damage, more with each plate gone; in the last phase
  the chest splits open.
- The plates face away from you. Hit them from the flank while the
  monster is down or mid-attack, or pick one with Tab and lock missiles
  onto it: locked missiles climb over the body and dive on it.
- Grapple: when the monster is staggered or down, target an arm, the tail,
  the jaw or a leg within about 18 m and press F at the prompt, then
  alternate F and Mouse 4 to tear it off before your grip slips (6 s).
- Finisher: in the last phase, take the core down to its last hit point and the
  monster collapses. Close in and press Mouse 4 at the FINISHER prompt to
  drive the pile bunker into the core.
- You lose when the reactor, the cockpit or the mech's total structure is
  destroyed.

### Runs, the hangar and the shop

New run starts a roguelike run with 500 credits and the starter mech;
Continue picks up the saved run (it saves after every mission, node and
hangar change). The run crosses a map of three regions (Outer districts,
Industrial belt, Old city), each four or five rows of branching nodes,
to the Apex Hunt at the top. Each mission won pays about 800 to 1,200
credits (more the deeper you are, more for Elite, Contract and Apex
missions, plus a bonus objective) and returns you to the hangar with the
mech's damage intact; losing the mech, or a contract, ends the run.
Killing the apex monster completes it. Quick fight is a single fight
outside any run.

New run first asks for the chassis (IRONHEART; KESTREL, light and fast;
BASTION, heavy and slow), up to two pilot perks (more credits, cheaper
rerolls, scrap pay, patching after missions, an extra field repair, luck,
armor, prices), the Heat level and the paint. Every run, won or lost (or
retired from the hangar: press Retire twice), pays pilot XP for nodes
cleared, monsters killed, regions entered and a win, more at higher Heat.
Pilot levels unlock the chassis, perks, paints and eight modules that then
appear in shops. Winning at Heat N opens Heat N+1 (up to 8); each level
stacks one more penalty (tougher, faster, harder-hitting monsters that
adapt faster, rarer stock, dearer repairs, less money). The main menu's
Pilot screen shows the level, the record and every unlock.

The hangar has six tabs. Map: the run map, lit where you can go next.
Pick a node to preview it (region, biome, objective, forecast, the monster's size
class with partial intel, the bonus objective and the payout) and Travel
there. The nodes:

- Hunt: kill the monster. Elite Hunt: a bigger, tougher one, better paid,
  with a chance of a relic. Apex Hunt: the last, toughest monster.
- Contract: Defend Site (the monster heads for a plant behind you and
  wears it down while it stands there; lose the plant, lose the mission),
  Evacuation (convoys leave while the monster is kept away from them; if
  it stalls them too long the evacuation fails), Intercept (stop it before
  it reaches the landmark) and Survive (hold out until extraction against
  a monster that attacks more often). In a contract the monster goes for
  the objective whenever you are not close, so stay on it. The HUD shows
  the objective and the bonus at the top left.
- Repair Depot: free repairs to every part. Black Market: a shop with a
  sixth, cursed slot at a discount. Event: a short story with a choice,
  some risky (credits, repairs or a relic, or damage).

Bonus objectives pay extra: sever two parts, kill it fast, use no field
repairs, or keep a defended site untouched.

Loadout shows the mech's nine slots (head,
torso, both arms, both shoulders, back, legs, utility). Pick a slot, then
install a module that fits it from the inventory; what comes out goes back.
Modules come in five rarities (Common to Legendary: better weapon damage
and up to three affixes such as Incendiary, Armor-Piercing or Lightweight),
some belong to a set (Pyro, Siege, Stormcaller, Vanguard, Bulwark: bonuses at 2, 3 and 4
pieces), and each costs weight, power and sometimes heat. The stats panel
shows weight against capacity (Light, Medium or Heavy handling; past the
capacity the mech loses speed) and power draw against the reactor (over it,
every system runs slower). Pick the ammo (standard, armor-piercing,
high-explosive, incendiary) for bullet and shell weapons, then Launch.
Sell spare modules for half their price.

Shop: five items (modules, relics, supports, consumables for the next mission) with
prices and what each would change against what you have installed. The
stock stays until it is refreshed: a paid reroll (each one dearer until the
next region), or entering a new region on the map. Lock the
shop to keep it as it is: no refresh of either kind while locked. Rarer
items appear deeper into the run, and a Rare or better module is certain
after a few shops without one.

Repair Bay: pay per HP to repair each component and the structure (a
repaired component gets its armor plate back), or repair everything at a
discount. Prices rise with depth.

Supports: the support calls you own. The first three are your deck
(four with the Extra Support Slot relic); Move to deck swaps one in.

Briefing: the mission you travelled to and what is known about its
monster: its name, size class, an element hint and one trait. Buy Scout
Intel to see the rest: body plan, abilities, traits, part types, weak
points and behaviour. Launch starts the mission.

### Monsters

Each mission of a run fields a monster generated from the run's seed:
a size class (Standard 30-45 m, as tall as your mech or taller: quick and
agile; Large 50-90 m: slow, tough, long reach; bigger ones come deeper
into the run), a body plan (biped, quadruped, serpent, flyer), a type
for each part (some weak to one damage type), one to three abilities (acid
spit, fire breath, electric aura, EMP screech, rampage charge, plasma core
beam; each phase unlocks one), one or two traits (charger, regenerator,
spitter, armored, frenzied, ambusher, thick hide) and a temperament. The
node sets the size class: rolled by region, an Elite one class up, the
apex the large class. Every
attack it gets is checked for fairness (telegraph, recovery, a dodge that
works) before the fight.

A fourth body plan: the flyer hovers on its wings between attacks and
while it spits or breathes (it passes over buildings up there), and lands
to fight up close. Every monster stands at least as tall as the mech:
Standard 30-45 m, Large 50-90 m. The Apex Hunt fields one
of three hand-made apex monsters (Vorgath, the Last Tyrant; Skarn, the
Coiled Storm; Gravemaw, the Hollow Mother): four phases, and at each phase
change a set piece: a quake that drops nearby buildings, a ring of fire
around you, a rock barrage marked by smoke, or an EMP.

### Support calls

In a fight, Z, X, G (and T for a fourth slot) call your deck's supports;
the bottom of the HUD shows each one's key, name and cooldown. In panel
mode the guarded SUP switches on the console do the same, and a click on
the TACTICAL screen marks a point on the map for the supports that use
one (artillery, smoke and flares; without a mark they land at the
reticle). Bombers and napalm runs fly over the reticle along your line of
sight, shells fall on it, drones fly out from your mech. The monster can
spit aircraft and drones out of the sky; shells always arrive. Severing a
part, staggering the monster and perfect blocks cut every cooldown.
Danger Close and the Hail Mary hurt you too if you stand in the blast, and
the Hail Mary works once per run and spends your whole deck for that
mission. A new run starts with Artillery Barrage and Repair Drone; the
other ten are bought in the shop.

Esc pauses (Resume, Settings, Restart, Quit to menu). The end screen shows
the fight time, damage taken, buildings destroyed, parts severed and
accuracy, with Fight again / Retry and Quit to menu.

## Cockpit

You fight from inside the cockpit. The console screens show pictures more
than text: the mech with every damaged part in its colour, a map with
buildings, hazards and the kaiju drawn from above, the kaiju's body with its
severed and attacking parts, the weapons you carry with dials for heat,
shield, jets and overdrive, and the pilot's heartbeat. The HUD on the glass
adds a compass with the monster's bearing, arrows for incoming
attacks, the objective and comms subtitles. The windshield cracks where
hits land and collects blood, acid, dirt and dust; the wipers (B) smear
them away and leave streaks, a second press during the sweep turns on the washer,
which takes even dried blood. The interior lights turn amber on a
warning, flash red when the mech is in danger and flicker with a reactor
leak. Damaged sensors make the HUD glitch and the radar noisy; destroyed
ones blank the radar. An EMP drops the screens to static.

## Gore and effects

Blasts tear a kaiju's hide and flesh off bit by bit, in small bloody shreds
that fly and stay where they fall. Its blood is simulated: wounds pump it out
with the heart, it lands where it really comes down, runs down walls and hide,
pools, dries and is never deleted, and what bursts out close by lands on the
window, where the wiper smears it. Severed limbs bleed from both ends. When the
monster dies its wounds burst and the body topples onto the buildings beside
it, crushing them. People bleed by the same rules, and a blast tears arms, legs
and heads off those it kills; some at its edge live on, maimed, and bleed to
death. Explosions throw a fireball, smoke, sparks and burning pieces that drag
smoke after them, and leave craters. The mech vents coolant while venting or
overheated, heavy hits make the view split into colours, and a red
vignette closes in as structure drops below half. Gore can be set to Off
(sparks instead of blood, no wounds or blood on the glass, nobody torn apart),
Reduced (thinner sprays, no blood decals) or Full. Quality tiers set the
lighting features, shadows, particle counts and the debris and decal caps
(table in `docs/TUNING.md`). The weather setting adds falling ash.

## Graphics

All of this runs on the default tier, Medium: real scanned surfaces with
normal, roughness and occlusion maps under a layer of wear, sun shadows and
ambient occlusion, light that scatters through skin, a rim of light on what
stands against the sky, filmed fire and smoke that a moving body parts,
volumetric fog with shafts of light, planar reflections on water, ice and wet
streets, ripples round whatever wades, caustics in the shallows, bloom on
whatever burns and ACES tone mapping. A performance governor (Settings) lowers
the render scale, the particles, the shadows' reach and the mirror when a frame
takes too long, and raises them again.

## Audio

Every sound is a real recording: 193 from Freesound and seven pieces by Kevin
MacLeod (credits in `CREDITS.md`), cut, layered and mastered into 425 files by
`tools/derive_audio.py`; frequent sounds have up to six takes. Inside the cockpit
you hear the mech:
footfalls with a sub-bass thump, servos that whine with speed and turning, a
reactor hum that rises with heat, the rotary's spin-up and fire, the plasma
charge whine, vents, and alarms for heat, critical damage, lost components,
lock-on and a monster attack starting close by. Hits sound different on armor,
flesh and weak points. The outside world (the monster, buildings, explosions,
debris, sirens, wind) is muffled by the cockpit and comes through clearer as
the windshield cracks or the cockpit takes damage. Rain drums on the hull and
thunder rolls in storms. A dark drone plays before the fight, drums join it as
the monster wakes and a driving piece takes over for the last phases, with
stingers for the start, each phase change, the win and the loss.

The radio speaks: a small synthesizer in the manner of the 1982 home computer
voices says every line, each character with its own settings and every mood with
its own bend (`docs/COMMS_STYLE.md`, `docs/LICENSE_EXCEPTIONS.md`). Who may
speak when is decided by how much it matters; subtitles always show, voices and
the amount of chatter are settings.

Every sound is a named event in `data/audio/sound_bank.tres` with its `stream`
or `variants`.

## Mech damage

The mech has seven components: cockpit, sensors, torso, reactor, both arms and
legs. Each takes the hits that land on it. Below half health a component
degrades something: weapon spread, speed, lock-on time, power or the HUD. A
destroyed component fails outright. The fight is lost when the reactor, the
cockpit or the total structure reaches zero. Repair charges (3 on Normal)
each restore 35% of a chosen part over 4 s with the weapons offline. A repair
never takes a part past 85%. Numbers are in `docs/TUNING.md`.

Hits dent, crack, scorch or chip the armor plate of the part they land on.
A plate flies off when its part is destroyed or acid eats its armor away.
Marks and missing plates carry over to the next mission; a repair bolts the
plate back on and clears marks in proportion to the damage it fixes.

## City

The fight stands in a city 3 to 8 km across: uneven blocks between streets
that meet at odd angles, a centre of 24 to 57 floor towers, quarters that get
lower towards the edge, parks, an elevated highway, a gas station and a power
substation. Cars keep to their lanes and people to the pavements until the
kaiju comes close. Then drivers run the lights, take the wrong side and the
kerb, crash or leave the car and run, and some drive straight through the
crowd. The dead, their blood, the wrecks and the tyre marks stay. At night the
street lamps light the streets until their post falls or their district loses
power. No two fights share a city: every quick fight and every mission of a run
builds its own.

Buildings are columns, walls and floors that carry each other. Shots and blows
break jagged pieces out of them, with bare brick, bent steel or rebar at the
edges; what loses its support falls as one body, onto the next house if that is
in the way, and the rubble stays (the mech can climb it, slowly). A concrete
block pancakes, a steel tower tips over, a timber house shears sideways, a tank
bursts. Whatever a kaiju or a mech walks into breaks.

Every window has a furnished room behind it, lit at night, with people who sit,
stand and walk about in it; a torn wall lays the very same room open, and its
furniture falls out. A building that is hit empties through its doors. Once parts
of it are gone or burn, people climb out of the windows and jump: a storey
hurts, a few maim, more kill, and who can still walk runs on with the crowd. Falling sections and big fast debris hurt the mech and the
monster. The city is a weapon: drop a building on the monster to stagger it,
or shoot a fuel tank or transformer near it. Gas stations blow up in a chain
and leave fires; a blown substation blacks out the lights around it. Cars
flatten under foot and sometimes explode, the monster ploughs through low
buildings and gets stunned charging into tall ones, and acid pools melt
what they touch.

### Free roam

"Free roam" in the main menu drops the mech into a 5 x 5 km streamed city:
towers in the middle, suburbs to the west, industry to the east, two open
avenues crossing at the centre. Chunks load around the mech on
worker threads as it moves (real, destructible buildings close by, merged
stand-ins in the distance), and damage stays when you come back. There is
no monster there yet. Esc returns to the menu.

### Weather

Each fight rolls a season (spring, summer, autumn, winter), a time of day
(dawn, day, dusk, night) and a weather: clear, overcast, rain, storm, fog,
snow, blizzard, heat wave, and in the desert and volcanic biomes
sandstorm and ash fall. Control reads the forecast during the intro, and about a third of
fights change weather part-way, with a warning 30 s ahead. Weather is
gameplay: rain makes shock hits 30% stronger and fire weaker (for the
monster too) and slows fires; storms add lightning on the tallest building
near you or on you, and wind that pushes shots; fog and blizzards cut the
lock range to a few hundred metres; cold helps cooling, heat waves and ash
hurt it; snow slows light mechs. Rain and frost settle on the windshield
(the wiper clears water, not ice), and the city's lit windows go dark as the
fight drags on. "Ash and weather" in Settings turns the particles off.

### Biomes

Each mission node rolls a biome from its region's pool, shown in the
preview. The district is rebuilt to suit it, and each has a mechanic:

- City: the district above (every region).
- Forest: houses among dense trees, a little haze, dry ground that burns.
- Mountains: rock peaks around a mining town. Snow slabs on their slopes
  slide down as debris when a blast or a heavy step shakes them.
- Tundra: always winter. Frozen lakes crack and break under impacts, and
  the icy water slows whatever wades in.
- Volcanic: vents erupt every minute or so (Control warns a few seconds
  ahead), throwing rocks and fire; their lava pools burn and grow. Ash fall.
- Desert oil fields: lines of fuel tanks along the streets blow in a
  chain. Sandstorms and heat waves.
- Swamp: mud patches slow both of you, haze and wet ground, and more
  ambush monsters.
- Dam and canyon: canyon walls and a dam at the north end. Shoot enough of
  it away and the valley floods: the rising water batters and slows both
  of you and puts the fires out.

## Settings

Quality tier (Low/Medium/High/Ultra; Medium by default), resolution, fullscreen, mouse and stick
sensitivity, invert Y, FOV, head-bob and camera-shake intensity, weather
effects, gore (Off/Reduced/Full), difficulty, master/music/SFX/voice volume
and key remapping (click a binding, then press the new key, mouse button or
pad button; Reset controls restores the defaults). Saved to
`user://settings.cfg`. The same settings open from the pause menu.

## Export

`export_presets.cfg` has Linux, Windows and macOS presets that embed the game
data in the binary and leave out tests, tools, GUT and docs. Install the
Godot 4.8 export templates first (editor: Editor > Manage Export Templates),
then:

```bash
godot --headless --path . --export-release "Linux" build/linux/ironheart.x86_64
```

```bash
godot --headless --path . --export-release "Windows Desktop" build/windows/ironheart.exe
```

```bash
godot --headless --path . --export-release "macOS" build/macos/ironheart.zip
```

The Windows exe keeps Godot's icon and version info (`modify_resources` is
off: it needs rcedit). The macOS app is signed ad hoc and not notarized, so
Gatekeeper asks the player to allow it (right-click > Open the first time).

## Performance

Budgets from the spec, and what was measured on this project's build machine,
which has no GPU (see `docs/DEVIATIONS.md` 47):

| Budget | Measured |
|---|---|
| Fewer than about 1500 draw calls in the main view on High | 1030 at the start of the fight (main pass plus shadow cascades, real renderer); 706 on Medium; 1205 for a Large flyer fight in 1.0 (main view 322, shadows 575, the rest the cockpit screens). A heavy battle measured 1388 before mesh batching |
| At most 150 awake rigid bodies on High, 60 on Low | Capped by the tier's `debris_cap`; the stress test peaks at the cap |
| At most 20k GPU particles on High | 2472 at the stress test's peak |
| Structural passes and collider rebuilds under 2 ms a frame | 1.25 ms and 0.36 ms at peak |
| 60 FPS at 1080p Medium and 1440p High | GPU frame time not measured; the CPU side of a frame takes 2.45 ms on average (p99 4.84 ms, worst 12.9 ms) on High |
| No script errors or warnings in a 30-minute soak | The `soak` scenario (in `check.sh`, 15 minutes) ran 30 minutes for 1.0 (`-- --soak=1800`): the bot in god mode against a monster with twelve times the HP, no error or warning, 275 attacks, the node count steady (2826 then 2768); the exported Linux build also ran 30 minutes clean |

On the build machine's software renderer (lavapipe, 960x540) the performance
pass took a steady frame from 463 ms to 174 ms on the default tier (High
then, Medium now) and to 318 ms on High, and the first arena frame from
10.5 s to about 3.7 s on Medium; a GPU is far faster, but the ratios hold.

Every biome stays within the same CPU budget with its mechanic going (an
eruption, the flood, an avalanche, breaking ice): 2.2 to 2.5 ms a frame on
average, worst frame 9.4 ms (`biome_perf`).

The stress test is `tests/scenarios/perf_budget.tscn`: a High-tier fight with
the bot pilot, three building collapses and a debris storm. The debug overlay
(F3) shows draw calls, awake bodies and particles live; `tools/capture.sh`
prints the draw calls of a captured frame (`QUALITY=high` picks the tier).

## Development

See `CLAUDE.md` for the folder map, conventions and how to run the checks.
The `playthrough_win` scenario has a bot pilot (`BotPilot`) fight the
whole battle at default tuning and win with the finisher in 5 to 8
minutes of fight time; `playthrough_idle` checks that a mech that does
nothing loses, and `soak` runs the fight for 15 minutes (`-- --soak=1800`
for the release's 30). `stream_traverse` sprints the mech 5 km across the
free-roam city and holds the loading budget.

Balance runs (spec v2 19) are not part of `check.sh` (about 25 minutes):

```bash
godot --headless --path . --fixed-fps 60 res://tests/balance/balance_runs.tscn
```

The bot fights four Hunt monsters per region with the starter build and no
god mode, then prints a table of results, clear times and survival per
region, flagging wins outside 5 to 8 minutes and regions under 50%
survival (also written to `user://balance_report.md`; the last report is in
`docs/BALANCE.md`).

## Spec v2.1 Features

- **Diegetic Glass HUD & Four Cockpits:** All mission telemetry renders onto
  the cockpit window (laid out so that no pillar or crossbar cuts it) and seven
  interior CRT screens (`S1`–`S7`), with crack/EMP/ECM degradation, and
  zero enemy health bars or floating damage numbers. Four purchasable cockpit
  variants trade field of view and HUD glass space against cockpit exposure.
- **Vision Assist & Gameplay Hooks:** Three sensor tiers unlock target/part
  frames, exact attack-shape danger zones, structural integrity overlays, and
  smoke/fog wireframe vision; Sync Ratio, Analysis
  Scan, Attack Pattern Readout, and Briefing Consensus tie cockpit feel into
  combat decisions.
- **Enemy Mechs, Rival & Module Salvage:** Seven hostile archetypes across nine
  chassis silhouettes and five fair pilot tiers (reaction floor >= 0.25 s,
  telegraphed heavy attacks) fight in Duel, Skirmish, Raid Defence, and Ambush
  encounters alongside a persistent adaptive run Rival. Only enemy mechs drop
  rare modules (monsters never drop modules), with a clean-disarm guarantee
  (<= 1.5x overkill) and keep-one post-fight salvage selection.
- **Impact System & Destruction Feel:** `ImpactDirector` drives camera kick,
  cockpit flashes/rattle/sparks, distance-delayed audio, LF rumble, music
  ducking, concussion audio, contrast beats, staged six-phase building
  collapses, and expanding shockwaves (hopping cars, cascading window bursts,
  swaying trees/lamps, scattering birds, dust columns, aftershocks) — with zero
  time scaling or hit-stop, a <= 3 flashes/s photosensitivity cap, and full
  accessibility sliders plus a Reduced Effects preset. Live tuning is available
  in `scenes/dev/impact_lab.tscn`.

## Assets and credits

All files under `assets/` are tracked with **Git LFS** (585 MB in the game,
2 GB of sources in `assets/_source/`, which exports leave out).

- **Manifest:** 341 entries in `assets/ASSET_MANIFEST.json`, each with its
  source, author, licence, checksum and `provenance`: 317 `sourced`, 24
  `derived` (cut, joined or repainted from sourced ones by a script in
  `tools/`). Nothing is AI-generated and nothing is a stand-in.
- **Licences:** CC0-1.0, CC-BY-3.0 and 4.0, OFL-1.1 (the B612 typeface) and one
  public domain work of the U.S. government.
- **Credits:** `tools/gen_credits.py` writes `CREDITS.md` and
  `data/art/credits.json`, which the main menu's credits show.
- **Checks:** `tools/check_assets.sh` checks the manifest, the licences, the
  credits and that every slot is bound; `tests/unit/test_assets.gd` the rest.
