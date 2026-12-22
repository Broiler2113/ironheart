"""Derive the civilian crowd poses (spec v2.3 4.4 ambient life; v2.4 derived
processing of a real model) from Quaternius' CC0 Animated Human
(assets/_source/oga_animated_human/).

    blender -b --factory-startup --python tools/derive_civilian.py

The body is decimated once to a crowd budget, then posed: four frames of the
Walk cycle, four of Run and the last of Death (lying), each a node of
assets/models/ambient/civilian.glb (walk_0..3, run_0..3, down) with the same
vertices in the same order, 1.75 m tall, origin between the feet, facing +Z
in Godot. UV2.x holds each vertex's index (+ 0.5), so
AmbientLife bakes the poses into a texture the crowd shader animates from.
The palette textures go beside it, one crowd variant each.
"""
import bpy, os, shutil

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, "assets", "_source", "oga_animated_human")
OUT = os.path.join(ROOT, "assets", "models", "ambient")
HEIGHT = 1.75
BUDGET = 500  # triangles
POSES = [("walk_%d" % i, "Walk", 1 + i * 6) for i in range(4)] + \
	[("run_%d" % i, "Run", 1 + i * 4) for i in range(4)] + [("down", "Death", 85)]
SKINS = ["ClothedLightSkin", "ClothedDarkSkin1", "ClothedLightSkin2"]


def tris(me):
	return sum(len(p.vertices) - 2 for p in me.polygons)


bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.fbx(filepath=os.path.join(SRC, "animated_human.fbx"))
arm = next(o for o in bpy.data.objects if o.type == "ARMATURE")
body = next(o for o in bpy.data.objects if o.type == "MESH")
actions = {a.name.split("|")[-1]: a for a in bpy.data.actions}
dec = body.modifiers.new("dec", "DECIMATE")
dec.ratio = BUDGET / tris(body.data)
bpy.context.view_layer.objects.active = body
while body.modifiers[0].name != "dec":
	bpy.ops.object.modifier_move_up(modifier="dec")
img = bpy.data.images.load(os.path.join(SRC, SKINS[0] + ".png"))
mat = bpy.data.materials.new("civilian")
mat.use_nodes = True
tex = mat.node_tree.nodes.new("ShaderNodeTexImage")
tex.image = img
tex.interpolation = "Closest"
bsdf = mat.node_tree.nodes["Principled BSDF"]
mat.node_tree.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
bsdf.inputs["Roughness"].default_value = 0.9
frame_of = None
made = []
for name, act, frame in POSES:
	arm.animation_data.action = actions[act]
	bpy.context.scene.frame_set(frame)
	dg = bpy.context.evaluated_depsgraph_get()
	me = bpy.data.meshes.new_from_object(body.evaluated_get(dg), depsgraph=dg)
	me.transform(body.matrix_world)
	if frame_of is None:  # the first pose sets the scale and origin for all
		xs, ys, zs = ([v.co[k] for v in me.vertices] for k in range(3))
		frame_of = ((min(xs) + max(xs)) / 2, (min(ys) + max(ys)) / 2, min(zs), HEIGHT / (max(zs) - min(zs)), len(me.vertices))
	cx, cy, base, scale, count = frame_of
	assert len(me.vertices) == count, "poses share the decimated vertices"
	for v in me.vertices:
		v.co.x = (v.co.x - cx) * scale
		v.co.y = (v.co.y - cy) * scale
		v.co.z = (v.co.z - base) * scale
	index = me.uv_layers.new(name="index")
	for loop in me.loops:
		index.data[loop.index].uv = (loop.vertex_index + 0.5, 0.5)
	me.materials.clear()
	me.materials.append(mat)
	o = bpy.data.objects.new(name, me)
	bpy.context.collection.objects.link(o)
	made.append(o)
	zs = [v.co.z for v in me.vertices]
	print("%-7s %4d tris, %d vertices, %.2f m tall" % (name, tris(me), count, max(zs) - min(zs)))
for o in list(bpy.data.objects):
	o.select_set(o in made)
	if o not in made:
		bpy.data.objects.remove(o)
os.makedirs(OUT, exist_ok=True)
bpy.ops.export_scene.gltf(filepath=os.path.join(OUT, "civilian.glb"), export_format="GLB",
	use_selection=True, export_image_format="AUTO", export_apply=True, export_animations=False)
for i, skin in enumerate(SKINS):
	shutil.copy(os.path.join(SRC, skin + ".png"), os.path.join(OUT, "civilian_skin_%d.png" % i))
