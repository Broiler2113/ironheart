"""Derive the civilian crowd poses (spec v2.3 4.4 ambient life; v2.4 derived
processing of a real model) from Quaternius' CC0 Animated Human
(assets/_source/oga_animated_human/).

    blender -b --factory-startup --python tools/derive_civilian.py

The body is decimated to a crowd budget (and again, further, for those far
off: the same nodes named far_*), then posed (POSES: the source's animations,
and three set by hand from its Idle), each a node of
assets/models/ambient/civilian.glb with the same vertices in the same order, 1.75 m tall, origin between the feet, facing +Z
in Godot. UV2.x holds each vertex's index (+ 0.5), so
AmbientLife bakes the poses into a texture the crowd shader animates from;
UV2.y which PART of the body it is (+ 0.5), so a blast can tear that off.
people_look.png beside it: the same people as flat pictures, one above the
other (LOOK), for the rooms behind the windows (shaders/room.gdshaderinc):
red how light the skin is, green the top, blue the trousers.
UV.y says which part of a person a vertex is (the source's palette: skin,
shoes, hair, top, trousers from the top down), which that shader colours.
"""
import bpy, math, os
from mathutils import Matrix, Vector

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, "assets", "_source", "oga_animated_human")
OUT = os.path.join(ROOT, "assets", "models", "ambient")
HEIGHT = 1.75
BUDGETS = {"": 500, "far_": 120}  # triangles
POSES = [("walk_%d" % i, "Walk", 1 + i * 6) for i in range(4)] + \
	[("run_%d" % i, "Run", 1 + i * 4) for i in range(4)] + [("down", "Death", 85)] + \
	[("fall_%d" % i, "Jump", f) for i, f in enumerate((6, 14, 10, 18))] + [("crouch", "Working", 40), ("stand", "Idle", 1),
	("wave_0", "Idle", 60), ("wave_1", "Idle", 120), ("kneel", "Death", 40), ("sit", "Idle", 30)]
# By hand, over the animation: bone, about which axis (x: the shoulders' line, y: the way they look), degrees.
BENT = {"wave_0": [("LeftArm", "Y", -150), ("RightArm", "Y", 140), ("LeftForeArm", "Y", -25)], "wave_1": [("LeftArm", "Y", -125), ("RightArm", "Y", 165), ("RightForeArm", "Y", 30)],
	"sit": [("LeftUpLeg", "X", -80), ("RightUpLeg", "X", -84), ("LeftLeg", "X", 82), ("RightLeg", "X", 85), ("LeftForeArm", "X", -55), ("RightForeArm", "X", -50)]}
# 0 the trunk; the same numbers as StreetRemains.torn.
PARTS = [("Neck", 1), ("Head", 1)] + [(side + bone, k + n) for n, side in ((0, "Left"), (2, "Right"))
	for bone, k in (("Arm", 2), ("ForeArm", 3), ("Hand", 3), ("UpLeg", 6), ("Leg", 7), ("Foot", 7), ("ToeBase", 7))]
LOOK = [("stand", 0), ("sit", 90), ("wave_0", 0), ("wave_1", 0)] + [("walk_%d" % i, 90) for i in range(4)] + [("run_%d" % i, 90) for i in range(4)]
TALL, WIDE, PIXELS = 2.4, 1.8, (96, 128)  # m and size of such a picture


def part_of(bone):
	return next((k for name, k in PARTS if bone.startswith(name)), 0)


def tris(me):
	return sum(len(p.vertices) - 2 for p in me.polygons)


bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.fbx(filepath=os.path.join(SRC, "animated_human.fbx"))
arm = next(o for o in bpy.data.objects if o.type == "ARMATURE")
body = next(o for o in bpy.data.objects if o.type == "MESH")
actions = {a.name.split("|")[-1]: a for a in bpy.data.actions}
dec = body.modifiers.new("dec", "DECIMATE")
bpy.context.view_layer.objects.active = body
while body.modifiers[0].name != "dec":
	bpy.ops.object.modifier_move_up(modifier="dec")
mat = bpy.data.materials.new("civilian")
frame_of = None
made = []
for name, act, frame in [(far + n, a, f) for far in BUDGETS for n, a, f in POSES]:
	dec.ratio = BUDGETS["far_" if name.startswith("far_") else ""] / tris(body.data)
	arm.animation_data.action = actions[act]
	bpy.context.scene.frame_set(frame)
	pose = name.removeprefix("far_")
	for bone, axis, deg in BENT.get(pose, []):
		pb = arm.pose.bones[bone]
		bpy.context.view_layer.update()
		turn = arm.matrix_world.inverted().to_3x3() @ Matrix.Rotation(math.radians(deg), 3, axis) @ arm.matrix_world.to_3x3()
		turn = turn.to_4x4()
		pb.matrix = Matrix.Translation(pb.head) @ turn @ Matrix.Translation(-pb.head) @ pb.matrix
	bpy.context.view_layer.update()
	dg = bpy.context.evaluated_depsgraph_get()
	me = bpy.data.meshes.new_from_object(body.evaluated_get(dg), preserve_all_data_layers=True, depsgraph=dg)
	me.transform(body.matrix_world)
	if frame_of is None:  # the first pose sets the scale and origin for all
		xs, ys, zs = ([v.co[k] for v in me.vertices] for k in range(3))
		frame_of = ((min(xs) + max(xs)) / 2, (min(ys) + max(ys)) / 2, min(zs), HEIGHT / (max(zs) - min(zs)))
	cx, cy, base, scale = frame_of
	if name.endswith(POSES[0][0]):
		count = len(me.vertices)
	assert len(me.vertices) == count, "poses share the decimated vertices"
	for v in me.vertices:
		v.co.x = (v.co.x - cx) * scale
		v.co.y = (v.co.y - cy) * scale
		v.co.z = (v.co.z - base) * scale
	if pose.startswith("fall") or pose == "sit":  # as high as standing: no floor under them
		lift = (0.95 if pose.startswith("fall") else 0.92) - sum(v.co.z for v in me.vertices) / len(me.vertices)
		for v in me.vertices:
			v.co.z += lift if pose != "sit" else -min(w.co.z for w in me.vertices)
	index = me.uv_layers.new(name="index")
	part = [part_of(body.vertex_groups[max(v.groups, key=lambda g: g.weight).group].name) for v in me.vertices]
	for loop in me.loops:
		index.data[loop.index].uv = (loop.vertex_index + 0.5, part[loop.vertex_index] + 0.5)
	me.materials.clear()
	me.materials.append(mat)
	o = bpy.data.objects.new(name, me)
	bpy.context.collection.objects.link(o)
	made.append(o)
	zs = [v.co.z for v in me.vertices]
	print("%-7s %4d tris, %d vertices, %.2f m tall, parts %s" % (name, tris(me), count, max(zs) - min(zs), [part.count(k) for k in range(10)]))
for o in list(bpy.data.objects):
	o.select_set(o in made)
	if o not in made:
		bpy.data.objects.remove(o)
os.makedirs(OUT, exist_ok=True)
bpy.ops.export_scene.gltf(filepath=os.path.join(OUT, "civilian.glb"), export_format="GLB",
	use_selection=True, export_image_format="AUTO", export_apply=True, export_animations=False)


# --- people_look.png ------------------------------------------------------------------
import numpy as np
scene = bpy.context.scene
scene.render.engine = "CYCLES"
scene.cycles.use_denoising = False
scene.cycles.samples = 64
scene.render.film_transparent = True
scene.view_settings.view_transform = "Raw"
scene.world = bpy.data.worlds.new("w")
scene.world.use_nodes = True
scene.world.node_tree.nodes["Background"].inputs[1].default_value = 0.55
sun = bpy.data.objects.new("sun", bpy.data.lights.new("sun", "SUN"))
sun.data.energy = 1.4
sun.rotation_euler = (0.7, 0.35, 0)
cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
cam.data.type = "ORTHO"
cam.data.sensor_fit = "VERTICAL"
cam.data.ortho_scale = TALL
cam.location = (0, -8, TALL / 2 - 0.05)
cam.rotation_euler = (math.radians(90), 0, 0)
for o in (sun, cam):
	bpy.context.collection.objects.link(o)
scene.camera = cam
scene.render.resolution_x, scene.render.resolution_y = PIXELS
scene.render.image_settings.file_format = "PNG"
scene.render.image_settings.color_mode = "RGBA"
parts = []
for name, c in (("skin", (1, 0, 0)), ("shoes", (0.03, 0.03, 0.03)), ("hair", (0.04, 0.03, 0.03)), ("top", (0, 1, 0)), ("trousers", (0, 0, 1))):
	m = bpy.data.materials.new(name)
	m.use_nodes = True
	m.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (*c, 1.0)
	m.node_tree.nodes["Principled BSDF"].inputs["Specular IOR Level"].default_value = 0.0
	m.node_tree.nodes["Principled BSDF"].inputs["Roughness"].default_value = 1.0
	parts.append(m)
strip = []
for o in made:
	o.hide_render = True
for name, turn in LOOK:
	o = bpy.data.objects[name]
	o.hide_render = False
	o.rotation_euler = (0, 0, math.radians(turn))
	o.data.materials.clear()
	for m in parts:
		o.data.materials.append(m)
	for p in o.data.polygons:
		v = 1.0 - o.data.uv_layers[0].data[p.loop_start].uv.y  # glTF turns it over
		p.material_index = sum(v > e for e in (0.1875, 0.344, 0.531, 0.719))
	path = os.path.join(bpy.app.tempdir, name + ".png")
	scene.render.filepath = path
	bpy.ops.render.render(write_still=True)
	img = bpy.data.images.load(path)
	img.colorspace_settings.name = "Non-Color"
	strip.append(np.array(img.pixels, np.float32).reshape(PIXELS[1], PIXELS[0], 4))
	o.hide_render = True
	o.rotation_euler = (0, 0, 0)
sheet = np.concatenate(strip[::-1])  # Blender's rows go up
out = bpy.data.images.new("people_look", PIXELS[0], PIXELS[1] * len(LOOK), alpha=True)
out.colorspace_settings.name = "Non-Color"
out.pixels.foreach_set(sheet.ravel())
out.filepath_raw = os.path.join(OUT, "people_look.png")
out.file_format = "PNG"
out.save()
