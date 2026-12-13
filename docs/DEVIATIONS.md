# Deviations from the spec

Each entry: what the spec asked for, what was built instead, and why.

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
   shakes the camera and (into phase 2) fires the EMP roar. The building
   smash and burning arena (M7), comms (M8) and music escalation (M10) hang
   off `Events.phase_changed` in their milestones.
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
    splits on how long it is held: a tap throws a punch, alternating fists in
    a left-right-left combo whose last punch hits twice as hard; holding it
    for 0.22 s drives the pile bunker, which strikes from the left fist. An
    arm that is punching holds its weapon's fire.
