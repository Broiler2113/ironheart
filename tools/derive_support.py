"""Spec v2.4 R6: derives the support carriers from real models
(tools/fetch_support.py): the attack helicopter (air strikes), one of its
missiles (the artillery round) and the bicopter (drones).
    blender -b --factory-startup --python tools/derive_support.py
Writes assets/models/support/support_kit.glb: roots aircraft, drone and shell
(the slots' nodes), each with <root>__Visual and spinning <root>__Rotor /
<root>__TailRotor pieces whose origins sit on their axes (SupportUnit drops
the prefix). Each flies along Godot -Z; the shell points down.
"""
import bpy, os, zipfile, tempfile
from mathutils import Vector, Matrix

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, "assets", "_source")
OUT = os.path.join(ROOT, "assets", "models", "support", "support_kit.glb")
TMP = tempfile.mkdtemp()
TURN = Matrix.Rotation(3.14159265, 4, "Z")  # both models fly along Blender -Y: turn them to +Y (Godot -Z)

bpy.ops.wm.read_factory_settings(use_empty=True)


def load(pack, fbx):
    zipfile.ZipFile(os.path.join(SRC, pack)).extractall(TMP)
    before = set(bpy.data.objects)
    bpy.ops.import_scene.fbx(filepath=os.path.join(TMP, fbx))
    out = {}
    for o in [o for o in bpy.data.objects if o not in before]:
        if o.type == "MESH":
            o.data = o.data.copy()
            o.data.transform(TURN @ o.matrix_world)
            o.parent = None
            o.matrix_world = Matrix.Identity(4)
            out[o.name] = o
    for o in [o for o in bpy.data.objects if o not in before and o.type != "MESH"]:
        bpy.data.objects.remove(o)
    return out


def join(objs, name):
    if len(objs) > 1:
        with bpy.context.temp_override(active_object=objs[0], selected_editable_objects=objs):
            bpy.ops.object.join()
    objs[0].name = objs[0].data.name = name
    return objs[0]


def bounds(objs):
    vs = [v.co for o in objs for v in o.data.vertices]
    return Vector([min(v[i] for v in vs) for i in range(3)]), Vector([max(v[i] for v in vs) for i in range(3)])


def item(name, parts, length, axis=1, spinners=()):
    """Scales parts so their extent along Blender `axis` is `length`, centred
    on the root; spinners (role, objects) get their origin on their centre."""
    lo, hi = bounds([o for o in parts] + [o for _, objs in spinners for o in objs])
    m = Matrix.Scale(length / (hi[axis] - lo[axis]), 4) @ Matrix.Translation(-(lo + hi) / 2)
    root = bpy.data.objects.new(name, None)
    bpy.context.scene.collection.objects.link(root)
    for o in parts + [o for _, objs in spinners for o in objs]:
        o.data.transform(m)
    vis = join(parts, name + "__Visual")
    vis.parent = root
    for role, objs in spinners:
        sp = join(objs, name + "__" + role)
        slo, shi = bounds([sp])
        c = (slo + shi) / 2
        sp.data.transform(Matrix.Translation(-c))
        sp.location = c
        sp.parent = root
    n = sum(len(p.vertices) - 2 for o in root.children for p in o.data.polygons)
    print("ITEM", name, n, "tris")


heli = load("oga_attack_chopper/attack_chopper.zip", "FBX/Attack_Helicopter.fbx")
mat = heli["Helicopter_Body"].data.materials[0]
mat.name = "support_heli"
mat.use_nodes = True
tex = mat.node_tree.nodes.new("ShaderNodeTexImage")
tex.image = bpy.data.images.load(os.path.join(TMP, "Textures", "Apache_Texture_Camo_Green.png"))
bsdf = next(n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
mat.node_tree.links.new(tex.outputs[0], bsdf.inputs["Base Color"])
bsdf.inputs["Metallic"].default_value = 0.3
bsdf.inputs["Roughness"].default_value = 0.6

shell = heli.pop("Missiles").copy()
shell.data = shell.data.copy()
bpy.context.scene.collection.objects.link(shell)
shell.data.transform(Matrix.Rotation(-1.5707963, 4, "X"))  # nose (+Y) down (-Z)
item("shell", [shell], 5.0, axis=2)
item("aircraft", [heli["Helicopter_Body"], heli["Missiles.001"], heli["Missiles.002"], heli["Missiles.003"]], 16.0,
     spinners=[("Rotor", [heli["Propellers"]]), ("TailRotor", [heli["Back_Propeller"], heli["Back_Propeller.001"]])])

drone = load("oga_bicopter/bicopter.zip", "BiCopter.fbx")
for o in drone.values():
    o.data.materials.clear()
    o.data.materials.append(bpy.data.materials.get("support_drone") or bpy.data.materials.new("support_drone"))
    n = sum(len(p.vertices) - 2 for p in o.data.polygons)
    if n > 800:
        mod = o.modifiers.new("dec", "DECIMATE")
        mod.ratio = 800 / n
        with bpy.context.temp_override(object=o, active_object=o):
            bpy.ops.object.modifier_apply(modifier=mod.name)
item("drone", [drone[k] for k in ("BiCopter", "Chassis", "Motors", "R_Protect", "L_Protect", "Back")], 3.0, axis=0,
     spinners=[("Rotor", [drone["L_Helli"], drone["R_Helli"]])])

for o in bpy.data.objects:
    o.select_set(True)
os.makedirs(os.path.dirname(OUT), exist_ok=True)
bpy.ops.export_scene.gltf(filepath=OUT, export_format="GLB", use_selection=True, export_image_format="JPEG",
                          export_animations=False, export_yup=True)
print("WROTE", OUT, os.path.getsize(OUT) // 1024, "KB")
