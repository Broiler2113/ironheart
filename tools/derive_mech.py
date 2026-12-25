"""Derive the player's mech chassis (spec v2.4: derived processing of real
models, kitbashed) from UNIT 666 (hull, pelvis, legs, shoulder pads), the
Mech Character model (forearms, punch rods, thigh struts) and our own iron
fists (tools/mech/fist.sculta).

    blender -b --factory-startup --python tools/derive_mech.py

Run tools/fetch_mech.py first. UNIT 666 is turned to face Godot's -Z and scaled
x3; its hull is cut at the waist into the turning hull and the pelvis; its guns
are left out. The Mech Character's arm and thigh pieces are cut out by their
bones, turned and scaled onto the joints.
Every piece is one node whose origin is the MechBody pivot it rides on.

Writes assets/models/mech/chassis.glb, assets/textures/mech/<set>_<map>.png
(sets unit_body, unit_attach, mech_char; maps albedo, normal, orm, emission)
and the mech_chassis entry of assets/ASSET_MANIFEST.json.
"""
import bpy, bmesh, os, sys, math, json, zipfile, tempfile, hashlib, datetime
import numpy as np
from mathutils import Vector, Matrix

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "tools"))
import sculta

TMP = tempfile.mkdtemp()
for rel in ("assets/_source/oga_unit666/unit666_low.zip", "assets/_source/oga_mech_character/mech_character.zip"):
    zipfile.ZipFile(os.path.join(ROOT, rel)).extractall(TMP)

S = 3.0             # UNIT 666 scale: hull top 26.6 m
WAIST = 15.0        # hull / pelvis cut (m): the hull's narrowest height
TORSO_Y = 15.5      # MechBody.TORSO_Y
ELBOW = (0.0, -2.6, -1.8)  # MechBody.ELBOW (Godot), from the shoulder
FOREARM = 9.2       # elbow to wrist (m)
PIPE_SPAN = 4.0     # m of a fist's steel one pipe texture covers
FLIP_UNIT_G = True  # UNIT 666's normal maps are DirectX (green down)


def B(x, y, z):
    """Godot coordinates to Blender's (glTF export turns them back)."""
    return Vector((x, -z, y))


def bbox(o):
    vs = [v.co for v in o.data.vertices]
    lo = Vector((min(v.x for v in vs), min(v.y for v in vs), min(v.z for v in vs)))
    hi = Vector((max(v.x for v in vs), max(v.y for v in vs), max(v.z for v in vs)))
    return lo, hi


def centre(o):
    lo, hi = bbox(o)
    return (lo + hi) / 2


def bake(o, m=Matrix.Identity(4)):
    """Moves o's world transform (then m) into its mesh: object at the origin."""
    o.data.transform(m @ o.matrix_world)
    o.parent = None
    o.matrix_world = Matrix.Identity(4)


def join(objs, name):
    objs = [o for o in objs if o is not None]
    if len(objs) > 1:
        with bpy.context.temp_override(active_object=objs[0], selected_editable_objects=objs):
            bpy.ops.object.join()
    objs[0].name = objs[0].data.name = name
    return objs[0]


def set_origin(o, p):
    o.data.transform(Matrix.Translation(-p))
    o.location = p


def cut(o, z, keep_above):
    """Cuts o on the plane at height z, keeps one side and caps the cut."""
    bm = bmesh.new()
    bm.from_mesh(o.data)
    r = bmesh.ops.bisect_plane(bm, geom=bm.verts[:] + bm.edges[:] + bm.faces[:], dist=1e-5,
                               plane_co=(0, 0, z), plane_no=(0, 0, 1), clear_inner=keep_above, clear_outer=not keep_above)
    rim = [e for e in r["geom_cut"] if isinstance(e, bmesh.types.BMEdge) and e.is_valid and e.is_boundary]
    uv = bm.loops.layers.uv.active
    caps = bmesh.ops.triangle_fill(bm, use_beauty=True, use_dissolve=False, edges=rim,
                                   normal=(0, 0, -1 if keep_above else 1))["geom"]
    caps = [f for f in caps if isinstance(f, bmesh.types.BMFace)]
    for f in caps:  # the cap borrows the rim's texels
        for lp in f.loops:
            other = next((l for l in lp.vert.link_loops if l.face not in caps), None)
            if other is not None:
                lp[uv].uv = other[uv].uv
    bm.to_mesh(o.data)
    bm.free()


# --- UNIT 666 --------------------------------------------------------------------

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.fbx(filepath=os.path.join(TMP, "UNIT_666", "Mech_low.fbx"))
X = Matrix.Scale(S, 4) @ Matrix.Rotation(math.pi, 4, "Z")  # face +Y (Godot -Z), metres
U = {}
for o in list(bpy.data.objects):
    if o.type == "MESH":
        bake(o, X)
        U[o.name.replace("_low", "")] = o
for o in list(bpy.data.objects):
    if o.type != "MESH":
        bpy.data.objects.remove(o)
for m in list(bpy.data.materials):  # one material per texture set
    name = "unit_attach" if "Attach" in m.name else "unit_body"
    keep = bpy.data.materials.get(name) or m
    keep.name = name
    for o in U.values():
        for slot in o.material_slots:
            if slot.material == m:
                slot.material = keep


def side_of(o):
    return "R" if centre(o).x > 0 else "L"


SIDE = {n: side_of(o) for n, o in U.items()}


def pick(names):
    return [U[n] for n in names if n in U]


hull = U["Body_001"]
pelvis = hull.copy()
pelvis.data = hull.data.copy()
bpy.context.scene.collection.objects.link(pelvis)
cut(hull, WAIST, True)
cut(pelvis, WAIST, False)

# Joints, from the pieces that hold them.
hip, knee, shoulder = {}, {}, {}
for s in "LR":
    conn = next(U[n] for n in ("Body_015", "Body_016") if side_of(U[n]) == s)
    lo, hi = bbox(conn)
    c = (lo + hi) / 2
    hip[s] = Vector((hi.x if s == "R" else lo.x, c.y, c.z))
    discs = [U[n] for n in ("Parts_011", "Parts_012", "Parts_018", "Parts_019") if side_of(U[n]) == s]
    knee[s] = (centre(discs[0]) + centre(discs[1])) / 2
    pad = next(U[n] for n in ("Parts_001", "Parts_023") if side_of(U[n]) == s)
    sock = next(U[n] for n in ("Body_004", "Body_017") if side_of(U[n]) == s)
    shoulder[s] = Vector((centre(pad).x, centre(sock).y, centre(sock).z))

pieces = {}
pieces["Hull"] = join([hull] + pick(["Body_004", "Body_017", "Body_009", "Body_014"]), "Hull")
pieces["TorsoArmor"] = join(pick(["Body_%03d" % i for i in (5, 6, 7, 8, 10, 11, 12, 13)]), "TorsoArmor")
pieces["Sensors"] = join(pick(["Body_002", "Body_003"]), "Sensors")
pieces["Pelvis"] = join([pelvis] + pick(["Body_015", "Body_016"]), "Pelvis")
for o in (pieces["Hull"], pieces["TorsoArmor"], pieces["Sensors"]):
    set_origin(o, B(0, TORSO_Y, 0))
set_origin(pieces["Pelvis"], Vector())
shin_parts = ["Parts_010", "Parts_017", "Parts_011", "Parts_012", "Parts_018", "Parts_019",
              "Parts_013", "Parts_014", "Parts_015", "Parts_016"] + [n for n in U if n.startswith("Parts.")]
for s in "LR":
    shell = next(U[n] for n in ("Parts_009", "Parts_020") if SIDE[n] == s)
    pieces["Shell_" + s] = join([shell], "Shell_" + s)
    set_origin(shell, hip[s])
    shin = join([U[n] for n in shin_parts if n in U and SIDE[n] == s], "Shin_" + s)
    set_origin(shin, knee[s])
    pieces["Shin_" + s] = shin
    pad = next(U[n] for n in ("Parts_001", "Parts_023") if SIDE[n] == s)
    pieces["Pad_" + s] = join([pad], "Pad_" + s)
    set_origin(pad, shoulder[s])
used = {o.name for o in pieces.values()}
for o in list(bpy.data.objects):  # the guns
    if o.name not in used:
        bpy.data.objects.remove(o)

# --- Mech Character -----------------------------------------------------------------

bpy.ops.import_scene.fbx(filepath=os.path.join(TMP, "Mech", "Mech.FBX"))
rig = next(o for o in bpy.data.objects if o.type == "ARMATURE")
body = next(o for o in bpy.data.objects if o.type == "MESH" and o.parent == rig)
body.data.materials[0].name = "mech_char"
J = {b.name: rig.matrix_world @ b.head_local for b in rig.data.bones}
dg = bpy.context.evaluated_depsgraph_get()
posed = bpy.data.meshes.new_from_object(body.evaluated_get(dg), preserve_all_data_layers=True, depsgraph=dg)
posed.transform(body.matrix_world)
groups = [g.name for g in body.vertex_groups]


def bone_faces(mesh, want):
    """Faces most of whose vertices are weighted most to a bone named in `want`."""
    bm = bmesh.new()
    bm.from_mesh(mesh)
    dl = bm.verts.layers.deform.active
    top = {}
    for v in bm.verts:
        w = v[dl]
        top[v.index] = groups[max(w.keys(), key=lambda k: w[k])] if len(w) else ""
    keep = [f.index for f in bm.faces if sum(any(n in top[v.index] for n in want) for v in f.verts) * 2 > len(f.verts)]
    bm.free()
    return keep


def piece_from(mesh, want, name, m, origin):
    keep = set(bone_faces(mesh, want))
    bm = bmesh.new()
    bm.from_mesh(mesh)
    bmesh.ops.delete(bm, geom=[f for f in bm.faces if f.index not in keep], context="FACES")
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    me.transform(m)
    me.materials.append(mesh.materials[0])
    o = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(o)
    set_origin(o, origin)
    pieces[name] = o


FIST = sculta.parts(os.path.join(ROOT, "tools", "mech", "fist.sculta"))  # the left one, by paint


def fist(s, wrist):
    """Its parts in one piece, a surface per paint; the right one is its mirror image."""
    bm = bmesh.new()
    me = bpy.data.meshes.new("Fist_" + s)
    for i, (part, mesh) in enumerate(FIST.items()):
        have = len(bm.faces)
        bm.from_mesh(mesh)
        for f in list(bm.faces)[have:]:
            f.material_index = i
        paint = part.split(".")[0].lower()
        me.materials.append(bpy.data.materials.get(paint) or bpy.data.materials.new(paint))
    if s == "R":
        bmesh.ops.scale(bm, vec=(-1, 1, 1), verts=bm.verts)
        bmesh.ops.reverse_faces(bm, faces=bm.faces)
    uv = bm.loops.layers.uv.verify()
    for f in bm.faces:  # the pipe steel is not laid on by shader like the paints
        f.smooth = True
        n = [abs(c) for c in f.normal]
        a, b = [k for k in range(3) if k != n.index(max(n))]
        for lp in f.loops:
            lp[uv].uv = (lp.vert.co[a] / PIPE_SPAN, lp.vert.co[b] / PIPE_SPAN)
    bm.to_mesh(me)
    bm.free()
    me.use_auto_smooth = True
    me.auto_smooth_angle = math.radians(32)
    o = bpy.data.objects.new(me.name, me)
    o.location = wrist
    bpy.context.scene.collection.objects.link(o)
    pieces[me.name] = o


def onto(a, b, to_a, to_b, turn=Matrix.Identity(4)):
    """Turn (about a), scale and move so source points a, b land on to_a, to_b."""
    d = (turn.to_3x3() @ (b - a)).normalized()
    q = d.rotation_difference((to_b - to_a).normalized()).to_matrix().to_4x4()
    k = (to_b - to_a).length / (b - a).length
    return Matrix.Translation(to_a) @ q @ Matrix.Scale(k, 4) @ turn @ Matrix.Translation(-a)


for s in "LR":
    g = 1.0 if s == "R" else -1.0
    sh = shoulder[s]
    gx = sh.x  # Godot x = Blender x
    el = sh + B(*ELBOW)
    wr = el + B(0, 0, -FOREARM)
    b = "Bip001 %s " % s
    arm = onto(J[b + "Forearm"], J[b + "Hand"], el, wr)
    piece_from(posed, [b + "Forearm"], "Forearm_" + s, arm, el)
    fist(s, wr)
    # The upper arm is the punch piston: rear end at the elbow, reaching forward.
    rod_len = (J[b + "Forearm"] - J[b + "UpperArm"]).length * (FOREARM / (J[b + "Hand"] - J[b + "Forearm"]).length)
    piece_from(posed, [b + "UpperArm"], "Rod_" + s, onto(J[b + "UpperArm"], J[b + "Forearm"], el, el + B(0, 0, -rod_len)), el)
    turn = Matrix.Rotation(math.pi, 4, "Z")  # the Mech Character faces -Y
    piece_from(posed, [b + "Thigh"], "Strut_" + s, onto(J[b + "Thigh"], J[b + "Calf"], hip[s], knee[s], turn), hip[s])
bpy.data.objects.remove(body)
bpy.data.objects.remove(rig)

# --- export --------------------------------------------------------------------------

print("MATERIALS", sorted({sl.material.name for o in pieces.values() for sl in o.material_slots}))
for m in bpy.data.materials:  # names only: MechBody puts on the textures
    m.use_nodes = False
for o in bpy.data.objects:
    o.select_set(o.name in pieces)
glb = os.path.join(ROOT, "assets/models/mech/chassis.glb")
os.makedirs(os.path.dirname(glb), exist_ok=True)
bpy.ops.export_scene.gltf(filepath=glb, export_format="GLB", use_selection=True, export_materials="EXPORT",
                          export_texcoords=True, export_normals=True,
                          export_tangents=False, export_colors=False, export_animations=False, export_yup=True)

# --- textures ----------------------------------------------------------------------

TEX = os.path.join(ROOT, "assets/textures/mech")
os.makedirs(TEX, exist_ok=True)


def pixels(path):
    im = bpy.data.images.load(path)
    a = np.empty(im.size[0] * im.size[1] * 4, dtype=np.float32)
    im.pixels.foreach_get(a)
    return im, a.reshape(-1, 4)


def save(im, a, name, linear):
    out = bpy.data.images.new(name, im.size[0], im.size[1], alpha=False, float_buffer=False, is_data=linear)
    if linear:
        out.colorspace_settings.name = "Non-Color"
    out.pixels.foreach_set(np.ascontiguousarray(a, dtype=np.float32).ravel())
    out.filepath_raw = os.path.join(TEX, name + ".png")
    out.file_format = "PNG"
    out.save()
    return "assets/textures/mech/%s.png" % name


written = []
u6 = os.path.join(TMP, "UNIT_666", "Mech_low_Mech_%s_%s.png")
for key, name in (("Body", "unit_body"), ("Attachments", "unit_attach")):
    for src, map_, linear in (("BaseColor", "albedo", False), ("OcclusionRoughnessMetallic", "orm", True),
                              ("Emissive", "emission", False), ("Normal", "normal", True)):
        im, a = pixels(u6 % (key, src))
        if map_ == "normal" and FLIP_UNIT_G:
            a[:, 1] = 1.0 - a[:, 1]
        written.append(save(im, a, "%s_%s" % (name, map_), linear))
mc = os.path.join(TMP, "Mech", "Mech_%s.tga")
im, a = pixels(mc % "D")
lum = a[:, :3] @ np.array([0.299, 0.587, 0.114], dtype=np.float32)
a[:, :3] = a[:, :3] * 0.35 + lum[:, None] * 0.65  # its blue paint toward UNIT 666's greys
written.append(save(im, a, "mech_char_albedo", False))
im, a = pixels(mc % "N")
written.append(save(im, a, "mech_char_normal", True))
im, a = pixels(mc % "S")
spec = a[:, :3].mean(axis=1)
orm = np.ones_like(a)
orm[:, 1] = np.clip(0.9 - 0.7 * spec, 0.15, 0.95)  # glossy where it is specular
orm[:, 2] = np.clip(spec * 1.4, 0.2, 0.9)
written.append(save(im, orm, "mech_char_orm", True))

# --- manifest ------------------------------------------------------------------------

MANIFEST = os.path.join(ROOT, "assets/ASSET_MANIFEST.json")
man = json.load(open(MANIFEST, encoding="utf-8"))
entries = {e["id"]: e for e in man["entries"]}
entries["mech_chassis"] = {
    "id": "mech_chassis", "name": "Player mech chassis (kitbashed from UNIT 666 and the Mech Character model)",
    "type": "model", "source_name": "OpenGameArt.org", "source_url": "https://opengameart.org/content/unit-666-mech",
    "author": "Esteban Lopez (elopez7); Colorado Stark", "license": "CC-BY-4.0",
    "license_url": "https://creativecommons.org/licenses/by/4.0/",
    "date_downloaded": entries.get("mech_chassis", {}).get("date_downloaded", datetime.date.today().isoformat()),
    "local_paths": ["assets/models/mech/chassis.glb"] + written,
    "modifications": "tools/derive_mech.py: UNIT 666 turned, scaled x3, hull cut at the waist and capped, guns left out, "
                     "pieces grouped per joint; the Mech Character's forearms, upper arms and thighs cut out by bone and "
                     "fitted onto the joints; the fists are our own (tools/mech/fist.sculta); normal maps' green flipped to "
                     "OpenGL; the Mech Character's albedo desaturated to 35% and its ORM map derived from its specular map.",
    "used_in_slots": ["mech.player.chassis"], "approval": "approved", "provenance": "derived",
    "derived_from": ["oga_unit666", "oga_mech_character"],
    "sha256": hashlib.sha256(open(glb, "rb").read()).hexdigest(),
}
man["entries"] = list(entries.values())
json.dump(man, open(MANIFEST, "w", encoding="utf-8"), indent=2)
print("DERIVED mech pieces", {n: len(o.data.polygons) for n, o in pieces.items()})
print("JOINTS hip", {s: tuple(round(c, 2) for c in (v.x, v.z, -v.y)) for s, v in hip.items()},
      "knee", {s: tuple(round(c, 2) for c in (v.x, v.z, -v.y)) for s, v in knee.items()},
      "shoulder", {s: tuple(round(c, 2) for c in (v.x, v.z, -v.y)) for s, v in shoulder.items()})
