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
