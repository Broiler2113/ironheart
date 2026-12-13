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
