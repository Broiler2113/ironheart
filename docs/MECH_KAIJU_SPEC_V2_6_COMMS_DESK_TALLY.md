# SPEC v2.6 ADDENDUM: Adaptive HUD, Reactive SAM Comms, Kill Tally Stencils, Desk Terminal UI

Working title: **IRONHEART**.
Audience: **Claude Code**, working in the existing project.

This addendum extends `MECH_KAIJU_SPEC_V2.md` (v2), the asset spec, and addenda v2.1 to v2.5. **Where it conflicts with them, this document wins.** All earlier exclusions remain: no slow motion or hit-stop, no collateral damage penalty, no coastal maps, no monster-part items or drops, **no enemy health displayed or spoken anywhere**, **no casualty display or mention anywhere**, no flat overlay HUD during missions, no damage numbers, removed weapons stay removed, no small enemies, free CC0/CC-BY assets only, and **no procedural art or audio, with one explicit exception: SAM speech (section 2)**.

---

## 0. Decisions, Assumptions, and Scope

**Decisions from the project owner:**
1. Add **adaptive HUD density**, **reactive comms**, and **kill tally stencils**.
2. **Do not change the in-mission UI style** (the v2.1/v2.5 holographic, layered, Evangelion-inspired glass HUD and its situation palette stay exactly as specified). Only the new density logic is added.
3. **All voice-related content is made with SAM** (Software Automatic Mouth), with **different SAM settings depending on the type of reaction**.
4. **All outside-of-gameplay UI** (menus and similar) is remade as **sitting at a desk with a computer running a Norton Commander-style terminal UI**, with small cool details and a **free-look option like in the cockpit**.

**Confirmed answers** (the owner answered the three open questions):
- **SAM generation: hybrid.** Common lines and building blocks (numbers, units, names) are pre-rendered offline; only truly dynamic text is synthesised at runtime and cached.
- **Desk scene: a military command post** (section 6.7).
- **In-mission pause menu: a terminal-style (Commander-style) dialog box over the paused game** (an ordinary menu, allowed by v2.1). Everything else outside gameplay lives in the desk scene.

**Scope notes:**
- "Voice" means **speech** (comms, system announcements, rival taunts, optional terminal speech). Monster roars and effect sounds remain real sampled audio (v2.4).
- Names: do **not** use the "Norton Commander" or "Symantec" names, logos, or exact trade dress. The terminal is a **style homage** with its own name (`TERMINAL_NAME`, default "MECHCOM Commander").

---

## 1. Overrides and Interactions

| Earlier spec | Change |
|---|---|
| v2.1 1.9 (density modes Minimal/Standard/Full) | Adds **Adaptive** as the default mode; the three fixed modes remain selectable. |
| v2.1 1.2 S5 Comms, asset spec 9.5, v2.4 6.5 (radio blips, "no voice") | Comms are **spoken by SAM voices** plus real radio static; subtitles remain. v2.4's "no generated audio" rule has an **explicit exception for SAM speech only**. |
| v2.1 / asset spec UI screens (section 17) | All non-mission screens move to the **desk terminal** (section 6). Fonts: bitmap/pixel fonts with box-drawing glyphs replace the HUD display fonts for menus. |
| v2.5 situation palette | Applies to the **in-mission HUD only**. The terminal has its own fixed Commander-style palette (section 6.3). |
| v2.1 3.7 / results screen | Results and salvage selection are shown in the terminal. |
| v2.5 section 6.3 (no casualties) | Applies to comms text, voice, tally, and terminal screens as well. |

---

## 2. SAM Voice System

### 2.1 Licensing and exception
SAM is a 1982 speech synthesizer. Its original code is commercial abandonware and reverse-engineered ports have unclear or unstated licenses. Since this is a **personal project** and SAM is **mandated by the owner**:
- Treat SAM as a **documented exception**: `docs/LICENSE_EXCEPTIONS.md` records what code or port is used, its source and notice text, and the risk; the project must be **re-evaluated before any public or commercial release**.
- Claude Code reads the license/notice of any port it uses (do not blindly copy unlicensed code; implementing the documented algorithm from scratch is acceptable). Third-party code is not fetched or added without review.
- Voice assets in the manifest carry `provenance: generated`, `exception: user-mandated SAM`, the synth version, text/phonetics, and parameters. The v2.4 generated-asset caps **do not count** SAM voice lines.

### 2.2 Architecture
- `SamSynth` (GDScript, thread-safe): text or phoneme string + parameters -> `AudioStreamWAV` (mono, 22,050 Hz, 16-bit). Runs on `WorkerThreadPool`.
- `VoiceBank`: offline-rendered line library under `assets/audio/voice/` produced by `tools/sam_render.gd` (headless batch renderer with a manifest report).
- `VoiceService`: resolves a line to audio: (1) pre-rendered file; (2) **segment concatenation** from pre-rendered building blocks (numbers, units, distances, weather names, support names, callsigns, biome names) with short crossfades; (3) **runtime synthesis** for text that is genuinely dynamic, cached (LRU 64 MB in memory, plus `user://sam_cache`).
- **Latency rule:** any line that is not pre-rendered must synthesise in under **150 ms on a worker thread** on the reference CPU; otherwise it must be pre-rendered or split into pre-rendered segments. A line is never allowed to delay gameplay; if the audio is not ready, the subtitle appears and the voice is skipped for that line.
- **Phonetic overrides:** SAM's text-to-speech guesses pronunciation poorly. Each line may carry a `phonetic` field (SAM phoneme string with stress digits) for names, numbers, and jargon. `tools/sam_render.gd` can preview lines and flag unintelligible ones for human tuning.

### 2.3 Parameters and character voices
SAM controls: **speed, pitch, mouth, throat** (and optional sing mode, phoneme input, punctuation prosody). Clamp all to 0 to 255 (speed minimum 1).
Starting character voices (tune by ear; the presets below follow SAM's well-known demo settings, treat them as starting values):
| Character | Role | Base voice (speed/pitch/mouth/throat) |
|---|---|---|
| **Operator** | calm handler, main comms | default (72/64/128/128) |
| **System** | mech computer, warnings | little robot (92/60/190/190) |
| **Mechanic** | maintenance, glass/repair | stuffy (82/72/110/105) |
| **Evac Control** | civil-defence broadcasts | elf (72/64/110/160) |
| **Rival** | taunts, enemy-mech radio | extra-terrestrial (100/64/150/200) |
| **Allied pilots** | support callouts | old-lady variant (82/32/145/145), with per-callsign pitch offsets |
| **Terminal** | desk computer speech | little robot variant |
Each character has `VoiceProfile.tres` and a short personality style guide (section 3.3).

### 2.4 Reaction profiles (settings change with the type of reaction)
`ReactionProfile.tres` stores **deltas applied to the character's base voice** and optional DSP. Every comms line has a `reaction` tag and an `urgency` scalar (0 to 1) that interpolates between CALM and PANIC.
| Reaction | Speed | Pitch | Mouth | Throat | Extra |
|---|---|---|---|---|---|
| CALM (status) | 0 | 0 | 0 | 0 | none |
| INFO (neutral report) | +4 | 0 | 0 | 0 | none |
| ALERT (warning) | +10 | +6 | -5 | 0 | slight radio crackle |
| URGENT (danger) | +18 | +10 | -10 | +10 | crackle, shorter gaps |
| PANIC (imminent) | +28 | +16 | -15 | +15 | crackle, dropouts, clipped endings |
| CRITICAL_FAIL (systems dying) | -8 | -10 | +10 | +25 | static bursts, pitch wobble, truncated |
| RELIEF (all clear) | -6 | +4 | +8 | 0 | clean |
| TRIUMPH (win, big kill) | -4 | +8 | +12 | -5 | clean, slight echo |
| TAUNT (rival) | -4 | -6 | +5 | +15 | stretched vowels, slight distortion |
| COUNTDOWN (timer) | 0 | fixed | 0 | 0 | monotone, regular spacing |
| DEADPAN (system advisory) | -4 | -4 | 0 | -5 | flat |
| STRAIN (low sync/glitchy) | +6 | +4 | -5 | +10 | jitter, dropouts |
Rules: `final = clamp(base + lerp(CALM, reaction, urgency_curve(urgency)))`. A small deterministic jitter (seeded from `fx` RNG) varies repeated lines slightly. All values are data and tunable by ear.

### 2.5 Runtime DSP (processing of the SAM output)
- **Radio filter** (band-pass about 300 to 3,400 Hz), **click-open/close** and **static bed** from real sampled assets, **ducking** of music/ambience while speaking.
- **Degradation by state:** EMP, sensor damage, low power, and glass shatter add dropouts and static; thermal/night modes unaffected.
- Spatialisation: comms are non-positional on the `Voice` bus; the rival can use a "squelch" variant.
- Volume normalisation of rendered lines to a consistent loudness target (about -18 LUFS).

### 2.6 Terminal speech
The desk computer may speak short **system messages** (for example "mission loaded", "run saved", "incoming transmission") in the Terminal voice, and the command post **intercom/PA** may make short announcements (for example "hangar crew, stand clear") in the System voice. A setting **Terminal voice On/Off** (default On).

### 2.7 Tests and tools
- `tools/sam_render.gd` renders all lines; fails on empty/overlong output.
- Unit tests: parameter clamping, reaction delta math and urgency interpolation, deterministic jitter by seed, cache key stability, segment concatenation (numbers and units compose correctly), latency budget (synth under 150 ms for runtime-allowed lines), thread safety, fallback (subtitle without voice) behaviour.
- **Banned-content lint** over all line text and phonetics: no casualty terms, no enemy health terms or percentages-of-health phrases (section 3.6).

---

## 3. Reactive Comms

### 3.1 Characters
Operator, System, Mechanic, Evac Control, Allied pilots, Rival, Terminal (desk only). Each has a style guide in `docs/COMMS_STYLE.md`: terse radio language; Operator calm and dry; System flat and technical; Mechanic gruff and practical; Evac Control procedural; Allies brisk callsign chatter; Rival arrogant and personal. No humour that undermines tension; sparse dry wit allowed.

### 3.2 Event model
`CommsEvent` triggers from the event bus (v2 3) with a default character, reaction, priority, and cooldown group. Categories (not exhaustive):
- **Mission:** start, objective update, evacuation progress milestones (25/50/75/100%), evacuation complete, site under attack, intercept distance warnings, timer warnings.
- **Combat:** part severed, armor breach, plate lost, core exposed, staggered, collapse, phase shift, perfect dodge/block streaks, weak-point streak, near miss, kill, monster adapting (resistance rising).
- **Player state:** overheat, reactor warning, shield broken, weapon disabled, leg disabled, glass cracked, emergency power, systems restored, boost depleted.
- **Environment:** forecast changes, storm/fog/blizzard incoming, fires spreading, building collapse nearby, power outage in a district.
- **Glass:** frost buildup, washer empty, wipers worn (Mechanic).
- **Support:** call acknowledged, inbound, danger-close warning, support shot down, supply drop delivered.
- **Enemy mechs and rival:** lock warning, squad detected, rival appears, taunts, rival retreats, rival defeated.
- **Scan:** scan complete, weakness identified.
- **Run-level:** return from a mission, shop reminders, apex warning (terminal/desk).

### 3.3 Line bank
`CommsLine`: `id`, `event`, `character`, `text`, `phonetic` (optional), `reaction`, `urgency_min/max`, `conditions` (biome, weather, archetype, phase, rival present, run depth, tags), `weight`, `cooldown_group`, `once_per_mission`, `short_variant_id` (shorter form for intense moments).
`CommsTemplate`: lines with tokens such as `{distance_m}`, `{percent_evac}`, `{weather}`, `{support_name}`, `{callsign}`, `{biome}`, mapped to pre-rendered segments or runtime synthesis (2.2).
**Content targets:** vertical slice at least **120 lines**; full game at least **400 lines**, with at least 6 variants for frequent events and 3 for rare ones, plus short variants. Authored in `data/comms/*.tres` following `docs/COMMS_STYLE.md`; the human reviews tone at the review gates.

### 3.4 CommsDirector
- **Priority queue:** Critical > Warning > Tactical > Flavor. One voice at a time; higher priority **interrupts** lower with a radio click; interrupted lines may be dropped or shortened.
- **Chatter control:** minimum gaps (flavor 8 s, tactical 3 s), per-group cooldowns, a **recency memory** (no repeating the same line within 5 minutes), per-mission flavor budget, and suppression of flavor during high intensity (reads the adaptive-HUD intensity score, section 4).
- **Reactivity:** line selection uses live game facts (weather, biome, phase, recent events, rival state, the player's most used damage category for rival taunts, run depth). Optional run-memory callbacks (for example referencing the previous mission) as a stretch goal.
- **Determinism:** random choices use the `fx` RNG stream for reproducibility.
- **Settings:** chatter frequency (Low/Normal/High), voice volume, voice Off (subtitles remain), subtitle size.

### 3.5 Presentation
- Subtitles with speaker tags on **S5** (v2.1 1.2) and the optional glass mirror; **sound-only windows** (v2.1 1.7) show the speaker name and a **waveform driven by the actual SAM audio amplitude**.
- Radio click/static from real samples; glitch and dropout when EMP/sensor damage/low power (2.5).
- No portraits or faces.

### 3.6 Content rules (enforced by lint)
- **Never mention casualties, deaths of civilians, losses, or "killed" counts.** (v2.5 6.3)
- **Never state enemy health** or imply percentages of health. Allowed: observable events ("armor breached", "leg disabled", "core exposed"), phases, distances, weather, evacuation progress, population present.
- No time-scaling references; no references to removed content (small enemies, coastal maps).
- Terminal and rival lines follow the same rules.

### 3.7 Tests
Priority and interruption logic, cooldown/recency/budget enforcement, suppression under high intensity, template token validation, coverage (every `CommsEvent` has the minimum variants and every line renders to audio), banned-content lint, determinism by seed, performance (event handling at most 0.2 ms), subtitle/voice sync (subtitle shown before or at voice start).

---

## 4. Adaptive HUD Density

The in-mission HUD style does **not** change. This adds an automatic controller for **how much** of the existing layered HUD (v2.5 D0 to D3) is shown.

### 4.1 Modes
Setting **HUD density: Adaptive (default) / Minimal / Standard / Full Analysis**. Fixed modes keep their v2.1 meaning and bypass the controller.

### 4.2 Attention manager
`AttentionManager` computes an **intensity score I (0 to 1)** each frame from:
- **Raises I:** recent damage taken (decayed), active attack telegraphs on the player, number and proximity of engaged enemies, enemy-mech locks, player action rate (firing, boosting, fast camera turns), phase transitions, hazard alerts, low sync, emergency power.
- **Lowers I:** time since last damage, no threats in range, slow movement, waiting on an objective, scan idle.
Smoothing: fast attack, slow release (exponential moving averages), with **hysteresis** thresholds. Context nudges: poor visibility or active thermal/night reduces clutter slightly; severe glass obscuration reduces D1 to D3.
It outputs a **density value d (0 to 1)**, `d = 1 - I` shaped by curves.

### 4.3 Mapping to layers
| Density band | Visible |
|---|---|
| **Intense (d below 0.25)** | D0 essentials only: reticle, lead marker, lock warnings, imminent danger zones, banners, edge indicators for threats, locked-part frame; D1 to D3 collapse (D3 first, then D2, then D1); crowd markers reduce to the nearest cluster |
| **Active (0.25 to 0.6)** | full D0; D1 priority panels (threat list, comms window); small target hologram on D2 |
| **Calm (above 0.6)** | everything allowed by the sensor tier: all D1 panels, D2 holograms, D3 maps and density overlays, scan details, full crowd/traffic overlays |
- **Never hidden (critical set):** reticle, lock warnings, imminent-attack danger zones, critical banners (reactor/cockpit), emergency timers, urgent evacuation flags, glass-blinded warnings. Test iterates the whole intensity range to prove it.
- **Transitions:** fade plus slight scale over 0.3 to 0.6 s, staggered by depth (D3 first out, last in), **no flashing**, minimum dwell time of 2.0 s per band, respecting photosensitivity and reduced-motion settings. No time scaling.
- Each `HudWidgetDef` declares `min_density`, `critical: bool`, and `fade_group` so content stays data-driven.

### 4.4 Player control
- **Tactical peek:** hold a key (default `H`; gamepad via the radial menu) to temporarily show full density.
- **Pin:** pin any panel to stay visible regardless of density.
- Setting for adaptation speed (Slow/Normal/Fast).
- Panel mode and the glass-care readouts still appear while the player interacts with them.

### 4.5 Integration
The intensity score is also published as `Events.intensity_changed` for the CommsDirector (3.4) and audio mix (music layering).

### 4.6 Tests
Intensity function (inputs, smoothing, hysteresis), band mapping, critical set never hidden, minimum dwell and no oscillation under noisy input (bounded state changes per minute), transition timing, fixed modes bypass, peek and pin behaviour, performance at most 0.1 ms per frame, scenario test (combat spike collapses layers within 1.5 s, calm restores within 6 s).

---

## 5. Kill Tally Stencils

### 5.1 What it is
**Stencil-painted tally marks** on the mech and in the cockpit that record the pilot's kills during the run. They are **decals only**: no monster parts, no trophies.

### 5.2 What counts
| Kill | Mark |
|---|---|
| Monster, Standard / Large / Colossal | a monster-silhouette stencil, a different silhouette per size class |
| Enemy mech | a mech-silhouette stencil |
| Rival defeated | a distinct emblem stencil |
| Apex monster | a large special stencil |
| Optional: flawless (no repairs used) clear | a small star beside the mark |
**Civilians, traffic, and any casualties are never tracked or tallied** (v2.5 6.3). A test enforces this.

### 5.3 Placement
`TallyZone_*` markers (required nodes, asset spec 7.3 extended) on:
- **Mech exterior:** arm panels and shoulder plates visible in first-person view, torso plates, legs, shown in the hangar preview.
- **Cockpit interior:** above the console, pillar or door frame, overhead panel (each cockpit defines zones).
- **Desk scene:** a wall plaque/board showing the **career tally** (meta).
Each zone defines a grid of slots; marks fill in order. Overflow beyond the zone capacity collapses into a numeral ("x12") rendered with a real stencil font.

### 5.4 Rendering
- Real **stencil textures** (tally marks, silhouettes, emblems) from free libraries and an OFL stencil font for numerals (v2.4: real assets; closest-asset ladder if exact silhouettes are missing).
- Spray-paint look: soft overspray edge, drips (real paint splatter textures), colours by type (white/yellow, orange, red for apex); **paint chips and scratches** where the **damage-mark system** damages the surface (stencil opacity masked by damage marks), plus soot and grime overlays.
- Implementation: a per-zone **tally mask atlas** updated when marks change (one draw per zone), or pooled `Decal` nodes if cheaper; at most 120 marks per zone and 64 decals visible at once.

### 5.5 Painting event
After the results screen (terminal), the new marks are **painted on the mech preview** on the desk's CCTV monitor (a short spray animation with real spray-can sound, skippable, no slow motion). If skipped, marks apply at the next mission start.

### 5.6 Persistence
`RunTally` is stored in run state and resets with a new run; `CareerTally` is stored in meta state and persists. Layout is deterministic from entries. Mech tally marks survive mech repairs (paint is cosmetic) but can be chipped by damage during missions; repairs do not remove them.

### 5.7 Tests
Tally records the correct mark for each kill type, civilians never recorded, round-trip persistence, deterministic layout, overflow numeral behaviour, damage-based chipping, required `TallyZone_*` nodes exist in every cockpit and chassis, run-vs-career separation.

---

## 6. Desk Terminal UI (All Outside-of-Gameplay UI)

### 6.1 Concept
All menus and screens outside missions are experienced **sitting at a desk**, in first person, in front of a **CRT monitor running a text-mode Commander-style terminal**. The player can **free-look** around the room like in the cockpit and interact with small objects.

### 6.2 Screens that move into the terminal
Main menu, new run, node map, briefing, hangar (loadout), shop, repair bay, results (including salvage selection and tally painting), run summary, unlocks/meta, settings, credits, and any dialogs. The **in-mission pause menu** is a Commander-style **dialog box overlay** over the paused game (assumption), using the same terminal widget library.

### 6.3 Terminal visual style (a style homage, no trademarks)
- **Text mode 80x25**, 4:3 CRT. Classic dual-pane look: blue background, cyan and white text, yellow highlights, black-on-cyan selection bar, **double-line box-drawing borders**, a top **menu bar**, a bottom **F-key bar (F1 to F10)** with contextual labels, dropdown menus, dialog boxes with drop shadows, `[x]` checkboxes, `(•)` radio buttons, block-character progress bars and sliders, a status line, and a clock.
- **Palette:** fixed terminal palette (classic blue/cyan/white/yellow/red/green), independent of the in-mission HUD palette. Item rarity uses text colours (grey, green, cyan, magenta, yellow).
- **Fonts:** real bitmap/pixel fonts with full box-drawing coverage under **public-domain or OFL licenses** (candidates to verify at sourcing time: Unscii, Terminus, VT323). Test that all required glyphs exist.
- **Text renderer:** a **cell buffer** (character, foreground, background per cell) uploaded as a texture and drawn by a **single shader** from a real font atlas into a `SubViewport` (about 720x400 internal for 9x16 cells), then shown on the monitor mesh. Layout is code; glyphs are a real font.
- **CRT shader:** curvature, scanlines (real scanline texture), phosphor glow/bloom, slight flicker, shadow mask, convergence offset, vignette. Settings: CRT intensity, curvature, flicker, and **Clean text mode** (no CRT effects) for accessibility.

### 6.4 Terminal framework (`TerminalUI`)
Widgets: `TextGrid`, `Panel`, `ListView`, `Tree`, `Dialog`, `MenuBar`, `FKeyBar`, `CheckBox`, `RadioGroup`, `Slider`, `ProgressBar`, `TextViewer`, `InputField`, `StatusLine`, `Table`. Screens are data-driven (`ScreenDef.tres` + a controller script). Every action is reachable via **F-keys, menu bar, and direct keys**.

### 6.5 Input
- **Keyboard:** arrows, Enter, Tab (switch pane), Space (mark), Esc, F1 to F10, Ctrl+O (toggle panels to show the faux command line).
- **Mouse:** hover cursor block, click items, double-click, click F-key labels and menu bar. The mouse ray hits the monitor mesh and maps to a text cell.
- **Gamepad:** D-pad/stick selects, A = Enter, B = Esc, shoulders switch panes, triggers and a radial menu map to F-keys.
- **Free look:** hold `Alt` (gamepad: right stick click) to look around the room (limits about +/-70 degrees yaw, +/-40 degrees pitch, same system as the cockpit); releasing eases the camera back to the monitor. **Mouse wheel** leans in/out slightly for readability. Option to disable free look. Click objects while free-looking to use them.
- Optional **faux command line** (Ctrl+O): easter-egg commands such as `help`, `dir`, `ver`, `mem`, `cls`, `whoami`, `run`, `stats`.

### 6.6 Screen designs (examples; all follow the left-list / right-detail pattern)
| Screen | Left pane | Right pane | Key F-keys |
|---|---|---|---|
| Main menu | Continue, New Run, Career/Unlocks, Settings, Credits, Quit | last run summary, weather advisory ticker | F5 New Run, F10 Quit |
| New run | chassis list, perks (checkboxes) | chassis stats, Heat levels | F5 Start, F9 Heat |
| **Node map** | text-mode map using box characters, nodes as `[H]` Hunt, `[E]` Elite, `[C]` Contract, `[R]` Repair, `[$]` Market, `[?]` Event, `[A]` Apex | node preview: biome, season, weather forecast, objective, payout, partial intel | F3 Scout Intel, F5 Deploy |
| Briefing | document viewer with the **three-module consensus** shown as three columns with confidence bars; forecast table | loadout summary | F3 View, F5 Hangar, F10 Go |
| **Hangar** | installed modules by slot (tree) | inventory list and stat comparison (weight/power/heat) | F5 Install, F6 Swap, F7 Preset, F8 Sell, F9 Preview |
| **Shop** | 5 stock slots with rarity colours | item details, comparison vs equipped | F2 Reroll (cost), F3 Lock (free toggle), F5 Buy, F8 Sell |
| Repair bay | components with block-bars, glass condition, costs | totals and options | F5 Repair, F6 Repair All |
| **Results** | scrolling report file: payout, bonuses, salvage candidates (choose 1 of up to 3) | new tally marks | F5 Claim, F7 Stencil |
| Run summary, Unlocks | log / file-tree | details | F3 View |
| Settings | tabbed dialog (Video, Audio, Controls, Gameplay, Accessibility) with checkboxes, radios, sliders, key-binding table | help text | F10 Apply |
| Credits | `CREDITS.TXT` viewer (auto-generated from the manifest) | | |
Shop rules from v2 (5 slots, reroll cost, free whole-shop lock, persistence) are unchanged. The monster briefing never shows enemy health.

### 6.7 The desk scene (military command post)
A dim, hardened **command-post workstation** in a concrete bunker ops room: olive-drab and steel surfaces, cable trunking, a flickering overhead fluorescent plus a gooseneck lamp, amber and green indicator glow. The look is late Cold War / 1990s military technology to match the terminal. Built from **real kitbashed assets** (v2.4).
**Required props:** steel desk; **CRT monitor** with the terminal; rugged keyboard and trackball/mouse; gooseneck lamp; a **second "tactical" monitor** (live 3D hangar preview of your mech with tally marks, used for hangar/shop previews and stencil painting); a **blast-shutter observation window** onto the hangar bay (your mech stands on the floor, with cranes and distant welding sparks); a wall **plotting map board** with pins and string; a **status board** (mission codes, readiness lights); field radio with headset; field telephone; teletype/dot-matrix printer; tape/floppy drive; filing cabinets and stacked folders with stamps; rubber stamp and ink pad; wall clocks; intercom speaker; a rotating **beacon light**; a steel mug; personal touches (dog tags hanging from the lamp, a taped-up photo showing only a silhouette).
**Interactive details (click when free-looking):**
- Lamp toggle; **radio dial** (changes menu music and chatter loops, real samples); **field phone** (rings on rival or story events; pick up for a **SAM call**).
- **Rubber stamp:** stamps the mission order APPROVED when you deploy, with a satisfying thunk.
- **Plotting map pins** physically mirror node-map progress; **printer** prints the mission report on a paper strip; **tape/floppy drive** (LED and sounds on save/continue).
- **Intercom:** press for base ambience and SAM PA announcements such as "hangar crew, stand clear"; **beacon and klaxon** when a mission launches; **blast shutter** over the observation window opens and closes.
- Steel mug (sip, steam); **career tally plaque** (a stencilled steel plate); **scale model of your equipped chassis** on a stand.
**Ambient and reactive details:** fluorescent flicker, ventilation and CRT hum, distant hangar clanks, welding sparks and crane movement through the window, muffled PA chimes. The hangar view **shows repair crews and sparks after a damaging mission**; the desk gets **messier as the run progresses**; the status board and beacon shift amber/red when the **apex node** is next; a small wall **weather display** shows the next node's forecast; the mug empties over time.
**Nice to have:** a small mascot kaiju plush on a shelf.

### 6.8 Boot, transitions, audio
- **Boot sequence** at game start: BIOS-style POST text, memory count, beep (real samples), then the terminal; skippable (about 4 s). Shutdown on quit.
- Loading screens are Commander-style **progress dialogs** ("Copying map files..."), then a cut to the cockpit boot-up (v2.5 G3).
- Audio (real samples): key clacks, mouse clicks, CRT hum and flyback whine, ventilation fan, fluorescent hum and flicker buzz, distant hangar clanks, welding and crane sounds, relay clicks, rubber-stamp thunk, teletype/printer, tape/floppy drive, radio static and music, field-phone ring, klaxon and PA chimes, steel mug clink, lamp click, PC-speaker-style beeps, plus **SAM Terminal and PA voice** for system messages and announcements (2.6).

### 6.9 Performance and accessibility
- Desk scene budget at most 1.0 ms GPU at Medium; terminal viewport 720x400; no per-frame allocations; low-cost sparks, dust, and beacon effects.
- **Accessibility:** Clean text mode, high-contrast palette variant, larger text (integer scaling or 40x25 mode), reduced motion (no light flicker, sparks, or rotating beacon), adjustable free-look sensitivity and the option to disable it, full keyboard/gamepad navigation, adjustable voice/terminal sound.

### 6.10 Tests
- Every former menu screen exists as a `ScreenDef`; **no flat menu scenes remain** except the pause dialog (lint).
- Navigation tests (keyboard, simulated mouse, gamepad) reach every action; every action has an F-key or menu bar path.
- **Text-buffer golden tests** for key screens; layout bounds (no overflow past 80x25), string-fit checks for localisation.
- Font glyph coverage and license tests; **branding lint** (no "Norton"/"Symantec" strings or logos).
- Free-look limits, lean limits, detail interactions fire correct events (lamp, radio, phone, rubber stamp, printer, tape/floppy drive, map pins, intercom, blast shutter), scale model matches chassis, weather display matches next node, hangar-window view reflects repair state.
- Shop/reroll/lock/persistence tests continue to pass through the terminal UI.
- Performance scenario `perf_desk_scene`.

---

## 7. Data Model and Asset Additions

**Data:** `VoiceProfile`, `ReactionProfile`, `CommsEvent`, `CommsLine`, `CommsTemplate`, `AttentionConfig`, `DensityBandDef`, `TallyEntry`, `TallyZoneDef`, `TerminalTheme`, `ScreenDef`, `DeskDetailDef`. Run state adds `RunTally`; meta state adds `CareerTally`.
**Assets (all real per v2.4, SAM speech excepted):** CRT monitor, rugged keyboard, trackball/mouse, gooseneck lamp, steel mug, field phone, field radio and headset, tape/floppy drive, teletype/dot-matrix printer, steel desk, filing cabinets, status board, plotting map board, rubber stamp and ink pad, wall clocks, intercom, beacon light, blast-shutter observation window, hangar-bay set dressing (cranes, gantries, workers at a distance) and other command-post props (kitbash); CRT/scanline/phosphor/dust textures; bitmap fonts and an OFL stencil font; tally stencil textures, paint splatter textures; real audio for desk, CRT, printer, drives, hangar ambience, klaxon and PA chimes, radio, spray can, PC-speaker beeps, radio static/clicks; SAM-rendered voice lines.
Follow the v2.4 closest-real-asset ladder and the manifest/credits process.

---

## 8. Milestones and Acceptance Criteria

Prefix **U**. Dependencies: v2.1 X2 (diegetic HUD), v2.5 G3 (holographic stack), v2.4 R0 to R1 (asset policy). Human review gates at U0, U1, U5, U7.

**U0. SAM voice core.** Synth integration, parameters, voice profiles, reaction profiles, DSP, renderer tool, caching, license exception doc. *Accept:* section 2.7 tests pass; sample renders for every character and reaction; **human gate** approves intelligibility and character.

**U1. Comms core.** Event model, line bank format, CommsDirector, voice pipeline (pre-rendered, segments, runtime), S5 and sound-only windows, banned-content lint, vertical-slice line bank (at least 120 lines). *Accept:* section 3.7 tests pass; **human gate** on tone.

**U2. Adaptive HUD density.** Attention manager, mapping, transitions, peek/pin, settings, event publishing. *Accept:* section 4.6 tests pass; scenario test; no flicker; performance.

**U3. Kill tally stencils.** Data, zones in all cockpits and chassis, rendering, painting event hook, persistence. *Accept:* section 5.7 tests pass; visual review captures.

**U4. Terminal framework.** Text-grid renderer, CRT shader, widgets, input (keyboard/mouse/gamepad), `ScreenDef` system, main menu and settings ported. *Accept:* golden text-buffer tests, navigation tests, font/branding lints.

**U5. Desk scene.** 3D desk with kitbashed real assets, free look, lean, CCTV hangar preview, interactive and ambient details, boot/shutdown, desk audio, accessibility modes. *Accept:* detail interaction tests, free-look limits tests, `perf_desk_scene` within budget; **human gate** on look and feel.

**U6. Screen migration.** Node map, briefing, hangar, shop, repair bay, results (salvage selection, printer, tally painting), run summary, unlocks, credits, pause dialog; remove old flat menus. *Accept:* every v2 UI flow works through the terminal; lint finds no old menu scenes; shop/economy tests still pass.

**U7. Comms content and voice tuning.** Expand to at least 400 lines, rival banter, mechanic/evac/allies, terminal speech, phone calls, runtime-synthesis fallback, reaction tuning by ear, reactive callbacks. *Accept:* coverage tests, lint, latency tests; **human gate** on tone and voice.

**U8. Integration, polish, soak.** Performance pass, accessibility pass, 30-minute soak including menu/mission round trips, regression of all earlier tests. *Accept:* budgets met, no errors, all exclusions verified.

---

## 9. Risks

| Risk | Mitigation |
|---|---|
| SAM license unclear | Documented exception, personal-project scope, re-evaluate before release, review of any port's notice |
| SAM speech hard to understand | Phonetic overrides, preview/tuning tool, human gate, subtitles always shown |
| Chatter becomes annoying | Priority/cooldown/budget rules, frequency setting, suppression under intensity |
| Adaptive HUD flickers or hides needed info | Hysteresis, dwell times, never-hidden critical set, peek/pin, tests |
| Text-mode UI is hard to use with a gamepad or at distance | Full gamepad navigation, F-key radial, lean-in, large text mode, clean mode |
| Free assets lack matching desk props | Closest-real-asset ladder, kitbashing, compromise log |
| Scope growth (400 lines, desk details) | Vertical slice first (120 lines, core details), data-driven expansion |

---

## 10. Definition of Done

- Adaptive HUD density is the default, with fixed modes available; the critical set is never hidden; the in-mission UI style is unchanged.
- Comms react to game events with prioritised, non-repetitive SAM-voiced lines whose voice settings change by reaction type; subtitles always shown; no casualty or enemy-health content anywhere.
- Kill tally stencils appear on the mech and in cockpits for monsters, enemy mechs, rivals, and apex kills, persist for the run (career tally on the desk), and never record civilians.
- All outside-of-gameplay UI runs in the desk terminal with free look, interactive and ambient details, full keyboard/mouse/gamepad support, and no remaining flat menus except the pause dialog.
- All assets are real except SAM speech; license exception documented; all earlier exclusions, budgets, and tests pass.
