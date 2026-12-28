"""What is torn out of a kaiju: tools/kaiju/gibs.sculta packed into two meshes,
Flesh and Bone, that hold all their shapes at once (gib.gdshader shows each
particle one of them). A corner's U is its shape's number plus what it is made
of (.1 flesh, .5 hide, .9 bone). And what is left where a limb came off:
tools/kaiju/stump.sculta, a mesh per matter (Flesh, Bone, Hide). And the
shreds a blast tears off (torn.glb), a mesh a shape, coarser. And the
splinters a window breaks into: tools/city/glass.sculta, flat faces in one
mesh like the gibs (shard.gdshader).

  blender -b --factory-startup --python tools/derive_gibs.py
"""
import math
import os
import re
import sys

import bpy

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "tools"))
import sculta

OUT = os.path.join(ROOT, "assets", "models", "monsters", "gibs.glb")
MATTER = {"flesh": 0.1, "hide": 0.5, "bone": 0.9}
FACES = {"flesh": 260, "bone": 60}  # a shape's
SHREDS = {"flesh_0": 130, "flesh_1": 130, "flesh_2": 150, "flesh_4": 80, "bone_0": 40, "bone_3": 40}  # those a blast tears off a kaiju (ShredFlight), and their faces
STUMP_FACES = {"flesh": 5500, "hide": 2600, "bone": 700}

bpy.ops.wm.read_factory_settings(use_empty=True)
kinds = {"flesh": [], "bone": []}
shreds = {}  # shape -> its parts
for name, me in sorted(sculta.parts(os.path.join(ROOT, "tools", "kaiju", "gibs.sculta")).items()):
    kind, shape = re.match(r"(flesh|bone)_(\d)", name).groups()
    ob = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(ob)
    bpy.context.view_layer.objects.active = ob
    ob.modifiers.new("tri", "TRIANGULATE")
    m = ob.modifiers.new("less", "DECIMATE")
    m.ratio = min(1.0, FACES[kind] / sum(len(p.vertices) - 2 for p in me.polygons))
    ob.select_set(True)
    bpy.ops.object.convert(target="MESH")
    me = ob.data
    uv = me.uv_layers.new(name="UVMap")
    for c in uv.data:
        c.uv = (int(shape) + MATTER[name.split("_")[-1] if name[-1].isalpha() else kind], 0.0)
    for p in me.polygons:
        p.use_smooth = True
    me.use_auto_smooth = True
    me.auto_smooth_angle = math.radians(50)
    if name[:7] in SHREDS and not name.endswith("_bone"):
        shreds.setdefault(name[:7], []).append(ob.copy())
        shreds[name[:7]][-1].data = me.copy()
    kinds[kind].append(ob)
    ob.select_set(False)
for kind, obs in kinds.items():
    for ob in obs:
        ob.select_set(True)
    bpy.context.view_layer.objects.active = obs[0]
    bpy.ops.object.join()
    obs[0].name = obs[0].data.name = kind.capitalize()
    print("GIBS", kind, len(obs[0].data.polygons), "triangles")
    obs[0].select_set(False)
bpy.ops.export_scene.gltf(filepath=OUT, export_format="GLB", export_materials="NONE", export_animations=False)

for name, obs in shreds.items():
    for ob in obs:
        bpy.context.scene.collection.objects.link(ob)
        ob.select_set(True)
    bpy.context.view_layer.objects.active = obs[0]
    bpy.ops.object.join()
    ob = obs[0]
    ob.name = ob.data.name = name
    ob.modifiers.new("less", "DECIMATE").ratio = min(1.0, SHREDS[name] / len(ob.data.polygons))
    bpy.ops.object.convert(target="MESH")
    print("SHRED", name, len(ob.data.polygons), "triangles")
    ob.select_set(False)
for name in shreds:
    bpy.data.objects[name].select_set(True)
bpy.ops.export_scene.gltf(filepath=OUT.replace("gibs", "torn"), export_format="GLB", export_materials="NONE", export_animations=False, use_selection=True)

bpy.ops.wm.read_factory_settings(use_empty=True)
for name, me in sculta.parts(os.path.join(ROOT, "tools", "kaiju", "stump.sculta")).items():
    ob = bpy.data.objects.new(name.capitalize(), me)
    bpy.context.scene.collection.objects.link(ob)
    bpy.context.view_layer.objects.active = ob
    ob.select_set(True)
    ob.modifiers.new("tri", "TRIANGULATE")
    ob.modifiers.new("less", "DECIMATE").ratio = STUMP_FACES[name] / sum(len(p.vertices) - 2 for p in me.polygons)
    bpy.ops.object.convert(target="MESH")
    for p in ob.data.polygons:
        p.use_smooth = True
    ob.data.use_auto_smooth = name == "bone"
    ob.data.auto_smooth_angle = math.radians(50)
    print("STUMP", ob.name, len(ob.data.polygons), "triangles")
bpy.ops.export_scene.gltf(filepath=OUT.replace("gibs", "stump"), export_format="GLB", export_materials="NONE", export_animations=False)

bpy.ops.wm.read_factory_settings(use_empty=True)
verts, faces, shapes = [], [], []
for shape, (_name, me) in enumerate(sorted(sculta.parts(os.path.join(ROOT, "tools", "city", "glass.sculta")).items())):
    for p in me.polygons:
        if p.normal.z > 0.5:  # a splinter is thin: one face, seen from both sides
            faces.append(range(len(verts), len(verts) + len(p.vertices)))
            verts += [me.vertices[v].co.copy() for v in p.vertices]
            shapes += [shape + 0.5] * len(p.vertices)
me = bpy.data.meshes.new("Glass")
me.from_pydata(verts, [], faces)
for uv, shape in zip(me.uv_layers.new(name="UVMap").data, shapes):
    uv.uv = (shape, 0.0)
bpy.context.scene.collection.objects.link(bpy.data.objects.new("Glass", me))
print("GLASS", len(me.polygons), "faces")
bpy.ops.export_scene.gltf(filepath=os.path.join(ROOT, "assets", "models", "city", "glass_shards.glb"), export_format="GLB", export_materials="NONE", export_animations=False)
