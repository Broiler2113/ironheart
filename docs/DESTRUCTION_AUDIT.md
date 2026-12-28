# Destruction audit (spec v2.8, milestone D0)

Causes 1 to 5 below are gone since D2, D4 and D5; 6 and 7 stay as they are by the user's word (`DEVIATIONS.md`).

What the building destruction was before v2.8, measured in the destruction lab, and why it looks the way the
owner says it does: "buildings break into huge cubic chunks and everything breaks the same way".

Lab: `scenes/dev/destruction_lab.tscn` (`scripts/dev/destruction_lab.gd`). One building of any archetype on a
flat field, hit with the four damage tiers; it films what happens and reports pieces, sizes and stage times.

    godot --headless --path . res://scenes/dev/destruction_lab.tscn -- kind=tower_glass do=0.2:t1,1.6:t3

Args: `kind` (residential, tower_glass, tower_stone, tower_fins, house, cottage, office, warehouse,
shed, tank, stack, highway, landmark),
`do=<s>:<what>,…` (`t0`–`t3`, `hit:<damage>:<radius>:<across -1..1>:<height 0..1>`, `base:<share>`), `film=<from>:<step>:<to>`,
`cam`, `seed`, `floors`, `cells`, `time`.

## Measured

| Building | Blow | Time until it lies | Pieces | Median size | Longest | Stages: crack / groan / shed / fall / dust |
|---|---|---|---|---|---|---|
| Residential, 32 m | T3 | 7.8 s | 1,991 | 0.98 m | 5.0 m | 0.58 / 0.78 / 1.12 / 1.35 / 2.05 s |
| Glass tower, 148 m | T3 | still falling after 24.5 s | 1,999 | 0.98 m | 5.0 m (98 of them over 4.8 m) | the same |
| House | T2 (one siege shell) | 0.8 s, nothing left standing | 97 | 1.21 m | 4.0 m | – |

Spec: 2–14 s by height (`1.5 + 0.12 × height`), so 5.3 s for the residential block and 14 s for the tower.

## Root causes

1. **The grid cell is the visual unit** (the spec's own suspicion, confirmed). `Building` draws one kit piece per
   5–7 m cell; a killed cell's piece vanishes whole in one frame (`Building._hide_cell`). Holes are therefore
   cell-shaped, edges are straight, and a half-destroyed tower is a hollow lattice of whole panels.
2. **Every flying piece is a box.** `FracturePatterns` splits a box into Voronoi regions and then keeps only their
   axis-aligned bounding boxes; `DebrisPool` stretches one rubble mesh over each and gives it a `BoxShape3D`.
3. **One look for all debris.** One mesh and one material (broken concrete) for concrete, brick, glass, steel and
   wood alike; the building's own facade never shows up in its rubble.
4. **One collapse for all archetypes.** `Building.collapse` runs the same stage times and the same falling
   three-floor sections for a brick house and a steel tower; the time does not follow the height.
5. **Sections vanish when they land.** `Building._land` frees the whole section and puts at most six boxes
   (1.5–5 m) and a smooth heap in its place: most of the mass disappears behind the dust.
6. **Nothing inside.** Interior cells are bare floor plates and pillars; no rooms, furniture, pipes, cables or
   rebar mats come to light. (Done 2026-12-28: `tools/furnish.py`, `Building._furnish`.)
7. **Damage below "cell dead" is only a tint** (`Building._show_stages`): no cracks along stress lines, chips,
   bullet holes or thinning walls. Cover is whole or gone.

## What is good and stays

- `StressGraph`: loads per cell, columns that buckle, progressive failure over time slices, toppling about a hinge.
  It decides *what* fails; v2.8 changes what that looks like.
- `DebrisPool`/`DebrisRegistry`: nothing is ever deleted, pieces settle into 32 m cells, stream out and in.
- Fire weakening, gas lines, glass cascades, rebar hinges, shockwaves, the Voronoi cutter of `VoronoiShatter`.
- The time-sliced queues of `WorkScheduler`.

## What replaces it

The grid stays as an invisible lattice for loads and hits. Everything seen is made of *shards*: each kit piece is cut
in Blender (`tools/fracture_bake.py`) into irregular pieces of its material, with jagged faces, real inner textures and
rebar, in four variants. A damaged cell is drawn from those shards; hits take shards off by their place, so holes have
the shape of the blow, and what comes off is the wall that was there. See `docs/MECH_KAIJU_SPEC_V2_8_REALISTIC_DESTRUCTION.md`
for the milestones D1–D10.

## Cost now

`ShockwaveManager` takes 1–1.9 ms of a physics frame in a long fight (props in the ring, windows by building, debris):
left as it is (the user took D9 off the list). Debris bodies: 60/100/150/220 by quality tier.
