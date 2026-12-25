"""The energy shield's plates: tools/mech/shield.sculta with a middle point in
each triangle. A corner's U is 0 on a plate's edge and 1 in its middle, V the
plate's own number between 0 and 1, its normal the plate's (shield.gdshader).

  blender -b --factory-startup --python tools/derive_shield.py
"""
import os
import random
import sys

import bmesh
import bpy

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "tools"))
import sculta

OUT = os.path.join(ROOT, "assets", "models", "mech", "shield.glb")

bpy.ops.wm.read_factory_settings(use_empty=True)
me = sculta.parts(os.path.join(ROOT, "tools", "mech", "shield.sculta"))["Shield"]
bm = bmesh.new()
bm.from_mesh(me)
uv = bm.loops.layers.uv.verify()
rng = random.Random(1)
for plate in list(bm.faces):
    own = rng.random()
    new = bmesh.ops.poke(bm, faces=[plate])
    for face in new["faces"]:
        face.smooth = False
        for loop in face.loops:
            loop[uv].uv = (1.0 if loop.vert in new["verts"] else 0.0, own)
bm.to_mesh(me)
ob = bpy.data.objects.new("Shield", me)
bpy.context.scene.collection.objects.link(ob)
print("SHIELD", len(me.polygons) // 3, "plates")
bpy.ops.export_scene.gltf(filepath=OUT, export_format="GLB", export_materials="NONE", export_animations=False)
