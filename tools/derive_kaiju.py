"""Derive a rigged kaiju GLB from a sourced creature sculpt (spec v2.4: derived
processing of a real asset, no new geometry from nothing).

    blender -b --python tools/derive_kaiju.py -- tools/kaiju/<id>.json

The spec names the source .blend (under assets/_source/), the objects to keep,
the joints (in the source's own coordinates) and a few regions. Steps: join the
sculpt's pieces, voxel-remesh them into one closed skin and decimate it, scale
it so its standing height is `height` m and turn it to face Godot's -Z, build an
armature whose bones carry MonsterBody's pivot names, weight the skin to it by
bone heat (the jaw by a cut below the mouth line), split off what MonsterBody
needs to hide or detach on its own (each arm and the tail end, cut on a plane
with a cap; back plates, eyes and the core as copies of the skin's own faces,
thickened; with a `maw` the skin sinks into a raw cavity where the core's heart
hangs behind two rows of ribs; with a `mouth` the lips are cut open back to the
cheeks and set with fangs; both from parts modelled in Sculta,
tools/kaiju/*.sculta), and export the GLB. Each vertex carries its bind
position (UV, UV2.x), its part (UV2.y) and its bind normal (CUSTOM0.xyz, from
TEXCOORD_2/3), so MasterOrganic textures, wounds and marks stay on the skin as
it bends. Writes data/monster/models/<id>.tres (KaijuModel: hitbox radii, bone
tips, sockets).
"""
import bpy, bmesh, sys, json, math, os, random, shutil, tempfile
import numpy as np
from mathutils import Vector, Matrix, Quaternion, Euler, noise
from mathutils.bvhtree import BVHTree
from mathutils.kdtree import KDTree

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import sculta

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SPEC = json.load(open(sys.argv[sys.argv.index("--") + 1]))
ID = SPEC["id"]

# Part ids (MonsterBody.PARTS order) for the wound shader's part_damage[].
PARTS = ["core", "head", "jaw", "left_arm", "right_arm", "tail", "plate_1", "plate_2", "plate_3", "plate_4",
         "left_leg", "right_leg"]
BONE_PART = {"Pelvis": "core", "Torso": "core", "Neck": "head", "Head": "head", "Jaw": "jaw",
             "Shoulder0": "left_arm", "Elbow0": "left_arm", "Hand0": "left_arm",
             "Shoulder1": "right_arm", "Elbow1": "right_arm", "Hand1": "right_arm",
             "Hip0": "left_leg", "Knee0": "left_leg", "Ankle0": "left_leg",
             "Hip1": "right_leg", "Knee1": "right_leg", "Ankle1": "right_leg",
             "RibL": "core", "RibR": "core", "Wing0": "left_arm", "Wing1": "right_arm"}
for i in range(12):
    BONE_PART["Tail%d" % i] = "tail"


def parent_of(b):
    """MonsterBody's pivot hierarchy (`parents` overrides: a serpent's body chains
    its coils and tail one after another)."""
    if b in SPEC.get("parents", {}):
        return SPEC["parents"][b]
    if b == "Pelvis":
        return None
    if b in ("Torso", "Hip0", "Hip1", "Tail0"):
        return "Pelvis"
    if b in ("Neck", "Shoulder0", "Shoulder1", "RibL", "RibR", "Wing0", "Wing1"):
        return "Torso"
    chain = {"Head": "Neck", "Jaw": "Head", "Elbow0": "Shoulder0", "Hand0": "Elbow0", "Elbow1": "Shoulder1",
             "Hand1": "Elbow1", "Knee0": "Hip0", "Ankle0": "Knee0", "Knee1": "Hip1", "Ankle1": "Knee1"}
    if b in chain:
        return chain[b]
    if b.startswith("Tail"):
        return "Tail%d" % (int(b[4:]) - 1)
    raise KeyError(b)


def child_of(b, bones):
    """The joint a bone points at, else its tip."""
    if b in SPEC.get("next", {}):
        return SPEC["next"][b]
    nxt = {"Pelvis": "Torso", "Torso": "Neck", "Neck": "Head", "Shoulder0": "Elbow0", "Elbow0": "Hand0",
           "Shoulder1": "Elbow1", "Elbow1": "Hand1", "Hip0": "Knee0", "Knee0": "Ankle0", "Hip1": "Knee1",
           "Knee1": "Ankle1"}
    if b.startswith("Tail") and ("Tail%d" % (int(b[4:]) + 1)) in bones:
        return "Tail%d" % (int(b[4:]) + 1)
    return nxt.get(b)


# --- load and merge -----------------------------------------------------------

bpy.ops.wm.open_mainfile(filepath=os.path.join(ROOT, SPEC["src"]))


def loose_parts(bm):
    seen, parts = set(), []
    for f0 in bm.faces:
        if f0.index in seen:
            continue
        stack, part = [f0], []
        seen.add(f0.index)
        while stack:
            f = stack.pop()
            part.append(f)
            for e in f.edges:
                for g in e.link_faces:
                    if g.index not in seen:
                        seen.add(g.index)
                        stack.append(g)
        parts.append(part)
    return parts


def load_objects(rel, names):
    """Objects `names` of the blend at `rel` (from a copy when it is the open one:
    Blender cannot load the open file as a library)."""
    path = os.path.join(ROOT, rel)
    tmp = None
    if os.path.abspath(path) == os.path.abspath(bpy.data.filepath):
        path = tmp = shutil.copy(path, os.path.join(tempfile.gettempdir(), "lib_" + os.path.basename(path)))
    with bpy.data.libraries.load(path) as (src, dst):
        dst.objects = [n for n in src.objects if n in names]
    if tmp:
        os.remove(tmp)
    return dst.objects


def cap_holes(bm):
    """Close bm's open ends: fill each hole, and fan the ones holes_fill skips
    (loops that touch themselves at a vertex) from their centre."""
    deform = bm.verts.layers.deform.active
    edges = [e for e in bm.edges if e.is_boundary]
    if edges:
        bmesh.ops.triangulate(bm, faces=bmesh.ops.holes_fill(bm, edges=edges, sides=0)["faces"])
    left = {e for e in bm.edges if e.is_boundary}
    while left:
        loop, stack = set(), [left.pop()]
        while stack:
            e = stack.pop()
            loop.add(e)
            for v in e.verts:
                for e2 in v.link_edges:
                    if e2 in left:
                        left.discard(e2)
                        stack.append(e2)
        c = bm.verts.new(sum((v.co for e in loop for v in e.verts), Vector()) / (2 * len(loop)))
        if deform is not None:  # the centre follows the rim's bones
            rim = {v for e in loop for v in e.verts}
            for v in rim:
                for k, w in v[deform].items():
                    c[deform][k] = c[deform].get(k, 0.0) + w / len(rim)
        for e in loop:
            lp = next(lp for lp in e.link_loops)
            bm.faces.new((lp.link_loop_next.vert, lp.vert, c))


def polyline(P):
    P = np.array(P, dtype=float)
    seg = P[1:] - P[:-1]
    ln = np.linalg.norm(seg, axis=1)
    t = seg / ln[:, None]
    T = np.vstack([t[:1], t[:-1] + t[1:], t[-1:]])
    return P, seg, ln, np.concatenate([[0.0], np.cumsum(ln)]), T / np.linalg.norm(T, axis=1)[:, None]


def path_at(P, f):
    P, seg, ln, arc, _ = polyline(P)
    s = f * arc[-1]
    k = min(max(int(np.searchsorted(arc, s, side="right")) - 1, 0), len(ln) - 1)
    return P[k] + seg[k] * min(1.0, (s - arc[k]) / ln[k])


def bend_points(V, b):
    """Lay a tube along `path`: each point keeps its arc length along `spine`
    (stretched to the path's length) and its offset across it (times `width`, or
    the `width` list's value at the spine point, interpolated along it),
    with the spine's frame (tangent, `side`, tangent x side) turned onto the
    path's (tangent, up x tangent, up). Returns the new points and which to drop
    (past the spine's start, or farther than `radius` from it)."""
    S, sseg, sln, sarc, sT = polyline(b["spine"])
    Q, qseg, qln, qarc, qT = polyline(b["path"])
    i = np.arange(len(V))
    t = np.clip(((V[:, None, :] - S[None, :-1]) * sseg[None]).sum(2) / (sln ** 2)[None], 0.0, 1.0)
    foot = S[None, :-1] + t[..., None] * sseg[None]
    dist = np.linalg.norm(V[:, None] - foot, axis=2)
    j = dist.argmin(1)
    tj, dj, p = t[i, j], dist[i, j], foot[i, j]
    drop = (dj > b["radius"]) | ((j == 0) & (tj <= 0.0))
    nrm = lambda X: X / np.maximum(np.linalg.norm(X, axis=1), 1e-9)[:, None]
    T = nrm(sT[j] * (1.0 - tj)[:, None] + sT[j + 1] * tj[:, None])
    side = np.array(b.get("side", [1.0, 0.0, 0.0]))
    B = nrm(side - T * (T @ side)[:, None])
    U = np.cross(T, B)
    off = V - p
    a, c = (off * B).sum(1), (off * U).sum(1)
    sq = (sarc[j] + tj * sln[j]) * (qarc[-1] / sarc[-1])
    k = np.clip(np.searchsorted(qarc, sq, side="right") - 1, 0, len(qln) - 1)
    u = np.clip((sq - qarc[k]) / qln[k], 0.0, 1.0)
    T2 = nrm(qT[k] * (1.0 - u)[:, None] + qT[k + 1] * u[:, None])
    B2 = nrm(np.cross(np.array([0.0, 0.0, 1.0]), T2))
    U2 = np.cross(T2, B2)
    w = np.interp(sarc[j] + tj * sln[j], sarc, np.broadcast_to(np.array(b["width"], dtype=float), sarc.shape))
    return Q[k] + u[:, None] * qseg[k] + (a[:, None] * B2 + c[:, None] * U2) * w[:, None], drop


# Joints along a kit piece's path (`chain`: [name, fraction of its length]).
for name, f in SPEC.get("chain", []):
    SPEC["joints"][name] = [float(x) for x in path_at(SPEC["kit"][0]["bend"]["path"], f)]


# `rigid` pieces stay out of the remesh (thin wings, extra legs): their faces
# (only the loose parts wholly on `side` of x = 0, when given) become a
# decimated piece bound whole to `bone`, and leave their source object.
rigid_src = []
for r in SPEC.get("rigid", []):
    src = bpy.data.objects[r["object"]]
    bm = bmesh.new()
    bm.from_mesh(src.data)
    bm.transform(src.matrix_world)
    bm.faces.ensure_lookup_table()
    side = r.get("side", 0)
    take = set()
    for part in loose_parts(bm):
        xs = [v.co.x for f in part for v in f.verts]
        if side == 0 or (side > 0 and min(xs) > 0.0) or (side < 0 and max(xs) < 0.0):
            take.update(f.index for f in part)
    bmesh.ops.delete(bm, geom=[f for f in bm.faces if f.index not in take], context="FACES")
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
    me = bpy.data.meshes.new(r["name"])
    bm.to_mesh(me)
    bm.free()
    o = bpy.data.objects.new(r["name"], me)
    bpy.context.collection.objects.link(o)
    tri = sum(len(p.vertices) - 2 for p in me.polygons)
    m = o.modifiers.new("dec", "DECIMATE")
    m.ratio = min(1.0, r["tris"] / max(1, tri))
    bpy.context.view_layer.objects.active = o
    o.select_set(True)
    bpy.ops.object.modifier_apply(modifier="dec")
    o.select_set(False)
    rigid_src.append((o, r))
    if src.name in SPEC["objects"] and side != 0:
        bm = bmesh.new()
        bm.from_mesh(src.data)
        bm.faces.ensure_lookup_table()
        bmesh.ops.delete(bm, geom=[bm.faces[i] for i in take], context="FACES")
        bm.to_mesh(src.data)
        bm.free()

keep = [o for o in bpy.data.objects if o.name in SPEC["objects"]]
for o in list(bpy.data.objects):
    if o not in keep and o not in [x for x, _ in rigid_src]:
        bpy.data.objects.remove(o, do_unlink=True)
for o in keep:
    bm = bmesh.new()
    bm.from_mesh(o.data)
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
    bm.to_mesh(o.data)
    bm.free()
    o.hide_set(False)
    o.hide_viewport = False
    bpy.context.view_layer.objects.active = o
    o.select_set(True)
    if o.parent:
        mw = o.matrix_world.copy()
        o.parent = None
        o.matrix_world = mw
    for m in list(o.modifiers):
        if m.type in ("MULTIRES", "SUBSURF", "MIRROR", "SOLIDIFY"):
            if m.type == "MULTIRES":
                m.levels = m.total_levels
            bpy.ops.object.modifier_apply(modifier=m.name)
        else:
            o.modifiers.remove(m)
bpy.context.view_layer.objects.active = keep[0]
if len(keep) > 1:
    bpy.ops.object.join()
body = bpy.context.view_layer.objects.active
bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
for vg in list(body.vertex_groups):
    body.vertex_groups.remove(vg)
for attr in list(body.data.uv_layers):
    body.data.uv_layers.remove(attr)
body.data.materials.clear()

# Kitbash: plane cuts on the sculpt's own pieces (`slice`: keep where p . normal >
# offset, capped), then pieces of other real sculpts (`kit`), each maybe laid
# along a path (`bend`), joined in to be fused by the remesh.
for sl in SPEC.get("slice", []):
    bm = bmesh.new()
    bm.from_mesh(body.data)
    n = Vector(sl["normal"]).normalized()
    bmesh.ops.bisect_plane(bm, geom=bm.verts[:] + bm.edges[:] + bm.faces[:], plane_co=n * sl["offset"], plane_no=n,
                           clear_inner=True)
    cap_holes(bm)
    bm.to_mesh(body.data)
    bm.free()
for kt in SPEC.get("kit", []):
    bm = bmesh.new()
    for so in load_objects(kt["src"], kt["objects"]):
        me = so.data.copy()
        me.transform(so.matrix_world)
        bm.from_mesh(me)
        bpy.data.meshes.remove(me)
    if "bend" in kt:
        bm.verts.ensure_lookup_table()
        V = np.array([v.co for v in bm.verts])
        P, drop = bend_points(V, kt["bend"])
        for v, x in zip(bm.verts, P):
            v.co = Vector(x)
        bmesh.ops.delete(bm, geom=[v for v, d in zip(bm.verts, drop) if d], context="VERTS")
        cap_holes(bm)
    bm.from_mesh(body.data)
    bm.to_mesh(body.data)
    bm.free()

body.data.remesh_voxel_size = max(body.dimensions) * SPEC.get("voxel", 0.004)
body.data.use_remesh_fix_poles = True
bpy.ops.object.voxel_remesh()
MOUTH = {}
if "mouth" in SPEC:  # fangs, gum and spit are the lizard's everywhere
    for name in dict.fromkeys(("lizard_mouth", SPEC["mouth"]["model"])):
        MOUTH.update(sculta.parts(os.path.join(ROOT, "tools", "kaiju", name + ".sculta")))
UNIT = SPEC.get("mouth", {}).get("unit", 1.0)  # how many times as big as the lizard's this sculpt's head is
bpy.context.view_layer.objects.active = body
body.select_set(True)
if MOUTH:
    gape = bpy.data.objects.new("gape", MOUTH["gape"])
    bpy.context.collection.objects.link(gape)
    cut = body.modifiers.new("cut", "BOOLEAN")
    cut_clean = SPEC["mouth"].get("solver") == "EXACT"
    cut.operation, cut.solver, cut.object = "DIFFERENCE", SPEC["mouth"].get("solver", "FAST"), gape
    bpy.ops.object.modifier_apply(modifier="cut")
    bpy.data.objects.remove(gape, do_unlink=True)
    if cut_clean:  # slivers along the cut: bone heat finds no weights with them
        bm = bmesh.new()
        bm.from_mesh(body.data)
        bmesh.ops.dissolve_degenerate(bm, edges=bm.edges[:], dist=body.data.remesh_voxel_size * 0.12)
        bmesh.ops.triangulate(bm, faces=[f for f in bm.faces if len(f.verts) > 4])
        bm.to_mesh(body.data)
        bm.free()
dec = body.modifiers.new("dec", "DECIMATE")
dec.ratio = min(1.0, SPEC["tris"] / max(1, sum(len(p.vertices) - 2 for p in body.data.polygons)))
bpy.ops.object.modifier_apply(modifier="dec")
jr = SPEC["regions"]["jaw"]


def slit(y):
    return float(np.interp(y, [p[0] for p in jr["slit"]], [p[1] for p in jr["slit"]]))


if MOUTH:  # finer lips
    bm = bmesh.new()
    bm.from_mesh(body.data)
    near = lambda c: abs(c.x) < jr["half"] * 1.1 and jr["slit"][0][0] + 0.1 * UNIT < c.y < jr["throat"][0] and abs(c.z - slit(c.y)) < 0.045 * UNIT
    bmesh.ops.subdivide_edges(bm, edges=[e for e in bm.edges if all(near(v.co) for v in e.verts)], cuts=1, smooth=0.3,
                              use_grid_fill=True)
    bmesh.ops.triangulate(bm, faces=[f for f in bm.faces if len(f.verts) > 3])
    bm.to_mesh(body.data)
    bm.free()

# --- normalise: ground at z 0, centred on the pelvis, `height` tall, facing +Y
# (glTF then faces Godot's -Z) ------------------------------------------------

J = {k: Vector(v) for k, v in SPEC["joints"].items()}
zs = [v.co.z for v in body.data.vertices]
lo, hi = min(zs), max(zs)
s = SPEC["height"] / (hi - lo)
turn = Matrix.Rotation(math.radians(SPEC.get("turn_deg", 180.0)), 4, "Z")
N = turn @ Matrix.Scale(s, 4) @ Matrix.Translation(Vector((-J["Pelvis"].x, -J["Pelvis"].y, -lo)))
body.data.transform(N)
for o, _ in rigid_src:
    o.data.transform(N)
J = {k: N @ v for k, v in J.items()}
R3 = turn.to_3x3()


def nd(v):
    return (R3 @ Vector(v)).normalized()


bones = [b for b in J if b[0].isupper()]
tips = {b: J[t] for b, t in SPEC["tips"].items()}

# --- armature -------------------------------------------------------------------

arm_data = bpy.data.armatures.new("Rig")
rig = bpy.data.objects.new("Rig", arm_data)
bpy.context.collection.objects.link(rig)
bpy.context.view_layer.objects.active = rig
bpy.ops.object.mode_set(mode="EDIT")
eb = {}
for b in bones:
    e = arm_data.edit_bones.new(b)
    e.head = J[b]
    c = child_of(b, bones)
    tail = J[c] if c else tips.get(b)
    if b in ("RibL", "RibR") and b not in tips:  # they swing open round it
        tail = J[b] + Vector((0, 0, 0.1 * s))
    if tail is None or (tail - J[b]).length < 1e-3:
        tail = J[b] + Vector((0, 0, 0.05 * SPEC["height"]))
    e.tail = tail
    eb[b] = e
for b in bones:
    p = parent_of(b)
    if p:
        eb[b].parent = eb[p]
bpy.ops.object.mode_set(mode="OBJECT")

# --- weights --------------------------------------------------------------------

for b in ("RibL", "RibR", "Jaw", "Wing0", "Wing1"):
    if b in arm_data.bones:
        arm_data.bones[b].use_deform = False
for o in bpy.context.view_layer.objects:
    o.select_set(False)
body.select_set(True)
rig.select_set(True)
bpy.context.view_layer.objects.active = rig
bpy.ops.object.parent_set(type="ARMATURE_AUTO")
for b in arm_data.bones:
    b.use_deform = True
for b in bones:
    if b not in body.vertex_groups:
        body.vertex_groups.new(name=b)

vg_of = {g.index: g.name for g in body.vertex_groups}


def weights(v):
    return {vg_of[g.group]: g.weight for g in v.groups if g.weight > 0.0}


def dominant(v):
    w = weights(v)
    return max(w, key=w.get) if w else "Pelvis"


# Jaw: below a line from the hinge to the mouth's front gap, ahead of the hinge;
# or (`centre`, `radius`) a ball, for mouthparts that hang below the head; or
# what lies below the `slit` ([y, z] from the front to the corner of the mouth,
# in the sculpt's coordinates), narrower than `half`, fading into the throat
# between `throat`'s two y.
hinge = J["Jaw"]
jaw_g = body.vertex_groups["Jaw"]


def ramp(a, b, x):
    t = max(0.0, min(1.0, (x - a) / (b - a)))
    return t * t * (3.0 - 2.0 * t)


if "slit" in jr:
    back = N.inverted()
    for v in body.data.vertices:
        p = back @ v.co
        if abs(p.x) > jr["half"] * 1.25 or p.y > jr["throat"][1]:
            continue
        band = 0.006 * UNIT + max(0.0, p.y - jr["slit"][-1][0]) * 0.7  # the cheek stretches behind the corner
        w = (ramp(slit(p.y) + band, slit(p.y) - band, p.z) * ramp(jr["throat"][1], jr["throat"][0], p.y)
             * ramp(jr["half"] * 1.25, jr["half"], abs(p.x)))
        if w > 0.0:
            for g in v.groups:
                g.weight *= (1.0 - w)
            jaw_g.add([v.index], w, "ADD")
elif "centre" in jr:
    jc, jrad = N @ Vector(jr["centre"]), jr["radius"] * s
    for v in body.data.vertices:
        d = (v.co - jc).length
        if d < jrad:
            w = min(1.0, (jrad - d) / (0.3 * jrad))
            for g in v.groups:
                g.weight *= (1.0 - w)
            jaw_g.add([v.index], w, "ADD")
else:
    front = N @ Vector(jr["gap"])
    fwd = (front - hinge).normalized()
    up = Vector((0, 0, 1))
    side = fwd.cross(up).normalized()
    mouth_up = side.cross(fwd).normalized()
    blend = jr["blend"] * s
    reach = (front - hinge).length * 1.35
    for v in body.data.vertices:
        rel = v.co - hinge
        ahead = rel.dot(fwd)
        below = -rel.dot(mouth_up)
        if ahead < -blend or rel.length > reach or below > jr["depth"] * s:
            continue
        w = max(0.0, min(1.0, (ahead + blend) / (2 * blend))) * max(0.0, min(1.0, (below + 0.15 * blend) / (0.3 * blend)))
        if w <= 0.0:
            continue
        for g in v.groups:
            g.weight *= (1.0 - w)
        jaw_g.add([v.index], w, "ADD")

bpy.context.view_layer.objects.active = body
body.select_set(True)
bpy.ops.object.vertex_group_limit_total(group_select_mode="ALL", limit=4)
bpy.ops.object.vertex_group_normalize_all(group_select_mode="ALL", lock_active=False)

# --- pose: a sculpt standing the wrong way for its plan (`pose`: [bone, [x, y, z]
# degrees about the world axes at its joint, optional scale], in order) is bent into the stance,
# baked into the mesh and made the rest pose, then scaled back to `height`. Rays
# that name a bone follow it (PM: rest -> posed, per bone). --------------------------

PM = {}
N2 = Matrix.Identity(4)
if SPEC.get("pose"):
    bpy.context.view_layer.objects.active = rig
    bpy.ops.object.mode_set(mode="POSE")
    for b, e, *sc in SPEC["pose"]:
        pb = rig.pose.bones[b]
        h = pb.head.copy()
        R = (turn @ Euler([math.radians(a) for a in e], "XYZ").to_matrix().to_4x4()
             @ Matrix.Scale(sc[0] if sc else 1.0, 4) @ turn.inverted())
        pb.matrix = Matrix.Translation(h) @ R @ Matrix.Translation(-h) @ pb.matrix
        bpy.context.view_layer.update()
    PM = {b: rig.pose.bones[b].matrix @ rig.data.bones[b].matrix_local.inverted() for b in bones}
    bpy.ops.object.mode_set(mode="OBJECT")
    for o in bpy.context.view_layer.objects:
        o.select_set(False)
    bpy.context.view_layer.objects.active = body
    body.select_set(True)
    bpy.ops.object.modifier_apply(modifier=[m for m in body.modifiers if m.type == "ARMATURE"][0].name)
    body.select_set(False)
    bpy.context.view_layer.objects.active = rig
    bpy.ops.object.mode_set(mode="POSE")
    bpy.ops.pose.armature_apply(selected=False)
    bpy.ops.object.mode_set(mode="OBJECT")
    zs = [v.co.z for v in body.data.vertices]
    k = SPEC["height"] / (max(zs) - min(zs))
    N2 = Matrix.Scale(k, 4) @ Matrix.Translation(Vector((0, 0, -min(zs))))
    body.data.transform(N2)
    rig.data.transform(N2)
    PM = {b: N2 @ m for b, m in PM.items()}
    for o, r in rigid_src:
        o.data.transform(PM[r["bone"]])
    J.update({b: PM[b] @ J[b] for b in bones})
    tips = {b: PM[b] @ t for b, t in tips.items()}
    s *= k

# --- sockets by ray against the skin ------------------------------------------------

bvh = BVHTree.FromObject(body, bpy.context.evaluated_depsgraph_get())


def ray(origin, direction, bone=None):
    o = N @ Vector(origin)
    d = nd(direction)
    M = PM.get(bone, N2)
    o, d = M @ o, (M.to_3x3() @ d).normalized()
    hit = bvh.ray_cast(o - d * SPEC["height"], d)
    if hit[0] is None:
        raise RuntimeError("ray missed %s" % (origin,))
    return hit[0], hit[1]


sockets = {}
for k, r in SPEC["rays"].items():
    sockets[k] = ray(*r)

# --- pieces -------------------------------------------------------------------------


def faces_where(obj, pred):
    me = obj.data
    return [p.index for p in me.polygons if pred(me, p)]


def copy_faces(obj, idx, name):
    """A new object from copies of `idx` faces (keeps vertex groups)."""
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    keep_set = set(idx)
    bmesh.ops.delete(bm, geom=[f for f in bm.faces if f.index not in keep_set], context="FACES")
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    o = bpy.data.objects.new(name, me)
    bpy.context.collection.objects.link(o)
    for g in obj.vertex_groups:
        o.vertex_groups.new(name=g.name)
    return o


def lift_faces(idx, name):
    """copy_faces() off the body, which loses them but for a rim under the copy."""
    o = copy_faces(body, idx, name)
    bm = bmesh.new()
    bm.from_mesh(body.data)
    bm.faces.ensure_lookup_table()
    gone = {bm.faces[i] for i in idx}
    for _ in range(2):
        gone = {f for f in gone if all(g in gone for v in f.verts for g in v.link_faces)}
    bmesh.ops.delete(bm, geom=list(gone), context="FACES")
    bm.to_mesh(body.data)
    bm.free()
    return o


def rigid(o, bone):
    for g in list(o.vertex_groups):
        o.vertex_groups.remove(g)
    g = o.vertex_groups.new(name=bone)
    g.add([v.index for v in o.data.vertices], 1.0, "REPLACE")


def thicken(o, offset, thickness):
    bm = bmesh.new()
    bm.from_mesh(o.data)
    bm.normal_update()
    for v in bm.verts:
        v.co += v.normal * offset
    bm.to_mesh(o.data)
    bm.free()
    if thickness > 0.0:
        m = o.modifiers.new("solid", "SOLIDIFY")
        m.thickness = thickness
        m.offset = 1.0
        m.use_rim = True
        bpy.context.view_layer.objects.active = o
        bpy.ops.object.modifier_apply(modifier="solid")


pieces = {}  # object name -> (object, material slot name)
reg = SPEC["regions"]
H = SPEC["height"]

def put(me, frame, bone):
    """A Sculta part placed on the body, bound to `bone`."""
    me = me.copy()
    me.transform(frame)
    o = bpy.data.objects.new("part", me)
    bpy.context.collection.objects.link(o)
    rigid(o, bone)
    return o


def join(parts, name):
    bpy.ops.object.select_all(action="DESELECT")
    for o in parts:
        o.select_set(True)
    bpy.context.view_layer.objects.active = parts[0]
    if len(parts) > 1:
        bpy.ops.object.join()
    o = bpy.context.view_layer.objects.active
    o.name = o.data.name = name
    return o


for k in ("eye_l", "eye_r"):
    c, en = sockets[k]
    c = c - en * reg.get("eye_in", 0.0) * H  # a big eye's region is centred inside it
    o = copy_faces(body, faces_where(body, lambda me, p: (p.center - c).length < reg["eye_r"] * H), "Eye_" + k[-1].upper())
    thicken(o, 0.004 * H, 0.0)
    rigid(o, "Head")
    pieces[o.name] = (o, "eye")

# Small ones between them, swelling out of the hide (`eyelets`: [near, radius]).
if reg.get("eyelets"):
    kit = sculta.parts(os.path.join(ROOT, "tools", "kaiju", "eyelet.sculta"))
    balls, lids = [], []
    for k, (at, r) in enumerate(reg["eyelets"]):
        at, up = bvh.find_nearest(N @ Vector(at))[:2]
        on = Matrix.Translation(at) @ up.to_track_quat("Z", "Y").to_matrix().to_4x4() @ Matrix.Rotation(k * 2.1, 4, "Z") @ Matrix.Scale(r * H * 2.0, 4)
        balls.append(put(kit["ball"], on, "Head"))
        lids.append(put(kit["lid"], on, "Head"))
    pieces["Eyelets"] = (join(balls, "Eyelets"), "eye")
    pieces["Lids"] = (join(lids, "Lids"), "wound")

core_c, core_n = sockets["core"]


def maw(mw):
    """The skin sinks into a raw slot (`half`: across and along, `depth`; in
    heights) with the heart at its bottom, `ribs` a side closing over it (`bow`:
    how far they stand out, less over a flat belly)."""
    a, b, depth = mw["half"][0] * H, mw["half"][1] * H, mw["depth"] * H
    out = Vector((0.0, core_n.y, core_n.z)).normalized()
    across = Vector((1.0, 0.0, 0.0))
    along = out.cross(across)
    across = along.cross(out)

    def off(p):  # 1 on the slot's rim
        d = p - core_c
        if not -0.12 * H < d.dot(out) < 0.06 * H:  # the back, the chin
            return 9.0
        return (abs(d.dot(across) / a) ** 2.6 + abs(d.dot(along) / b) ** 2.6) ** (1.0 / 2.6)

    tree = BVHTree.FromObject(body, bpy.context.evaluated_depsgraph_get())

    def skin(x, z):
        return tree.ray_cast(core_c + across * x + along * z + out * 0.3 * H, -out)[0]

    kit = sculta.parts(os.path.join(ROOT, "tools", "kaiju", "maw.sculta"))
    rng = random.Random(mw.get("seed", 1))

    # Finer skin there, with a ragged rim that swells into lips.
    bm = bmesh.new()
    bm.from_mesh(body.data)
    bmesh.ops.subdivide_edges(bm, edges=[e for e in bm.edges if all(off(v.co) < 1.45 for v in e.verts)], cuts=1,
                              smooth=0.3, use_grid_fill=True)
    bmesh.ops.triangulate(bm, faces=[f for f in bm.faces if len(f.verts) > 3])
    bm.to_mesh(body.data)
    bm.free()
    torn = lambda p: noise.noise(p * (24.0 / H)) * 0.16 + noise.noise(p * (90.0 / H)) * 0.07
    n = mw["ribs"]
    for rib, sgn in (("RibL", -1.0), ("RibR", 1.0)):
        parts = []
        for k in range(n):
            z = b * (0.88 - 1.76 * (k + (0.0 if sgn < 0.0 else 0.5)) / (n - 0.5))
            x = sgn * a * 1.12 * (1.0 - min(abs(z / b), 0.93) ** 2.6) ** (1.0 / 2.6)
            root = skin(x, z)
            tip = skin(-sgn * a * rng.uniform(0.0, 0.35), z - b * rng.uniform(0.02, 0.09)) - out * depth * 0.1
            to = tip - root
            X = to.normalized()
            Y = out.cross(X).normalized()
            Z = X.cross(Y)
            turned = Matrix((X, Y, Z)).transposed() @ Matrix.Rotation(rng.uniform(-0.2, 0.2), 3, "X")
            kind = "rib_3" if (rib, k) in [("RibR", 1), ("RibL", n - 2)] else "rib_%d" % rng.randrange(3)
            parts.append(put(kit[kind], Matrix.Translation(root) @ turned.to_4x4() @ Matrix.Scale(to.length, 4)
                             @ Matrix.Diagonal((1.0, mw["thick"] * rng.uniform(0.85, 1.15), mw["thick"] * 0.9 * mw.get("bow", 1.0), 1.0)), rib))
        pieces[rib] = (join(parts, rib), "bone")
    for v in body.data.vertices:
        q = off(v.co) + torn(v.co) * 0.6
        t = max(0.0, min(1.0, (1.0 - q) / 0.55))
        v.co += out * (0.011 * H * math.exp(-((q - 1.1) / 0.13) ** 2) - depth * t * t * (3.0 - 2.0 * t))
    body.data.update()
    raw = lift_faces(faces_where(body, lambda me, p: off(p.center) + torn(p.center) < 1.2), "Maw")
    thicken(raw, 0.0015 * H, 0.0)
    pieces["Maw"] = (raw, "wound")
    at = Matrix.Translation(core_c - out * depth * 0.72) @ Matrix((across, along, out)).transposed().to_4x4()
    size = mw["heart"] * H
    pieces["Core"] = (join([put(kit["heart"], at @ Matrix.Scale(size, 4), "Torso")], "Core"), "core")
    pieces["Vessels"] = (join([put(kit["veins"], at @ Matrix.Scale(size, 4), "Torso")], "Vessels"), "wound")


def mouth(mt):
    """Rows of fangs along the cut lips (`rows`: jaw or upper, how many, how far
    inside the lip, their length, how far they lean out; lengths in the sculpt's
    units), raw flesh inside, a tongue, strings of spit from lip to lip."""
    M = PM["Head"] @ N if PM else N  # the sculpt's head, wherever its pose has put it
    turned = M.to_3x3()
    s = (turned @ Vector((1.0, 0.0, 0.0))).length
    back = M.inverted()
    tree = BVHTree.FromObject(body, bpy.context.evaluated_depsgraph_get())
    rng = random.Random(mt.get("seed", 1))
    up = (turned @ Vector((0.0, 0.0, 1.0))).normalized()
    centre = Vector((0.0, mt["centre"], 0.0))

    def gum(d, r, way, far=0.2 * UNIT):  # the flesh over (way 1) or under the slit there
        q = centre + d * r
        q.z = slit(q.y)
        hit, n, _, _ = tree.ray_cast(M @ q, up * way, far * s)
        return hit if hit is not None and n.dot(up) * way < 0.0 else None

    def lip(phi, way):  # how far out the lip's edge stands in the direction phi (0 = ahead)
        d = Vector((math.sin(phi), -math.cos(phi), 0.0))
        r = 0.45 * UNIT
        while r > 0.05 * UNIT and gum(d, r, way, 0.075 * UNIT) is None:
            r -= 0.003 * UNIT
        return d, r

    teeth, flesh = [], []
    for row in mt["rows"]:
        way = -1.0 if row["jaw"] else 1.0
        bone = "Jaw" if row["jaw"] else "Head"
        for k in range(row["n"]):
            f = (k + rng.uniform(-0.22, 0.22)) / (row["n"] - 1) * 2.0 - 1.0
            phi = f * math.radians(mt["span"])
            d, r = lip(phi, way)
            root = gum(d, r - row["in"], way)
            if root is None or abs((back @ root).z - slit((back @ root).y)) > mt.get("deep", 1.0) * UNIT:  # not one that hit the cheek above
                continue
            out = (turned @ d).normalized()
            Z = (-up * way + out * (row["lean"] + rng.uniform(-0.12, 0.12)) + up.cross(out) * rng.uniform(-0.16, 0.16)).normalized()
            Y = (-out - Z * (-out).dot(Z)).normalized()
            L = row["len"][0] + (row["len"][1] - row["len"][0]) * (0.5 + 0.5 * math.cos(phi * 1.3))
            L *= rng.uniform(0.5, 1.25) * s
            frame = (Matrix.Translation(root) @ Matrix((Y.cross(Z), Y, Z)).transposed().to_4x4() @ Matrix.Scale(L, 4)
                     @ Matrix.Diagonal((row.get("fat", 1.0), row.get("fat", 1.0), 1.0, 1.0)))
            kind = 3 if rng.random() < 0.09 and abs(phi) > mt.get("whole", 0.0) else rng.randrange(3)
            teeth.append(put(MOUTH["fang_%d" % kind], frame, bone))
            flesh.append(put(MOUTH["gum"], frame @ Matrix.Scale(row.get("gum", 1.0), 4), bone))
    pieces["Teeth"] = (join(teeth, "Teeth"), "tooth")

    # The flesh inside: faces that look across the slit at others.
    turn_back = back.to_3x3()
    wide, front, rear, low, high = mt["box"]

    def inner(me, f):
        p = back @ f.center
        if not (abs(p.x) < wide and front < p.y < rear and low < p.z < high):
            return False
        n = (turn_back @ f.normal).normalized()
        dz = p.z - slit(p.y)
        if n.z * dz > 0.002 * UNIT:
            return False
        hit = tree.ray_cast(f.center + f.normal * 0.004 * UNIT * s, f.normal, 0.3 * UNIT * s)[0]
        return hit is not None or (dz > 0.0 and n.z < -0.75)

    raw = lift_faces(faces_where(body, inner), "Mouth")
    thicken(raw, 0.0012 * H, 0.0)
    flesh.append(put(MOUTH["tongue"], M, "Jaw"))
    pieces["Mouth"] = (join([raw] + flesh, "Mouth"), "wound")

    # Spit: strings hung from both lips, so an opening jaw draws them out.
    strings = []
    for k in range(mt.get("spit", 0)):
        d, r = lip(math.radians(mt["span"]) * rng.uniform(-0.95, 0.95), -1.0)
        r -= rng.uniform(0.01, 0.04) * UNIT
        a, b = gum(d, r, 1.0), gum(d, r, -1.0)
        if a is None or b is None or (a - b).length > 0.25 * UNIT * s:
            continue
        Z = b - a
        thick = rng.uniform(0.35, 0.8) * UNIT * s * 0.3
        frame = (Matrix.Translation(a) @ Z.to_track_quat("Z", "Y").to_matrix().to_4x4()
                 @ Matrix.Diagonal((thick, thick, Z.length, 1.0)))
        o = put(MOUTH["string"], Matrix.Identity(4), "Head")
        low = o.vertex_groups.new(name="Jaw")
        for v in o.data.vertices:
            t = v.co.z
            o.vertex_groups["Head"].add([v.index], 1.0 - t, "REPLACE")
            low.add([v.index], t, "REPLACE")
            v.co = frame @ v.co
        strings.append(o)
    if strings:
        pieces["Spit"] = (join(strings, "Spit"), "spit")
    print("MOUTH", len(teeth), "teeth", len(strings), "strings")


if "mouth" in SPEC:
    mouth(SPEC["mouth"])
if "maw" in SPEC:
    maw(SPEC["maw"])
else:
    o = copy_faces(body, faces_where(body, lambda me, p: (p.center - core_c).length < reg["core_r"] * H), "Core")
    thicken(o, 0.002 * H, 0.0)
    rigid(o, "Torso")
    pieces["Core"] = (o, "core")

plate_size = {}


def spike_sources(g):
    """Kitbash parts: the barbed leg tips of another real sculpt (`growths`), each
    cut a `keep` share of the object's height from its tip, capped, decimated,
    and set with its base at the origin, pointing up +Z, 1 long."""
    out = []
    for so in load_objects(g["src"], g["objects"]):
        me = so.data.copy()
        me.transform(so.matrix_world)
        co = np.zeros(len(me.vertices) * 3, dtype=np.float32)
        me.vertices.foreach_get("co", co)
        co = co.reshape(-1, 3)
        reach = g["keep"] * (co[:, 2].max() - co[:, 2].min())
        tips_found = []
        for _ in range(g.get("per_object", 2)):
            far = np.ones(len(co), dtype=bool)
            for t in tips_found:
                far &= np.linalg.norm(co - t, axis=1) > reach * 2.0
            if not far.any():
                break
            tips_found.append(co[np.where(far)[0][np.argmin(co[far][:, 2])]])
        for t in tips_found:
            near = np.linalg.norm(co - t, axis=1) < reach
            bm = bmesh.new()
            bm.from_mesh(me)
            bm.verts.ensure_lookup_table()
            bmesh.ops.delete(bm, geom=[v for v in bm.verts if not near[v.index]], context="VERTS")
            # Keep the piece the tip is on; cap the cut.
            bm.verts.ensure_lookup_table()
            tv = min(bm.verts, key=lambda v: (v.co - Vector(t)).length)
            seen, stack = {tv}, [tv]
            while stack:
                v = stack.pop()
                for e in v.link_edges:
                    o = e.other_vert(v)
                    if o not in seen:
                        seen.add(o)
                        stack.append(o)
            bmesh.ops.delete(bm, geom=[v for v in bm.verts if v not in seen], context="VERTS")
            edge = [e for e in bm.edges if e.is_boundary]
            base = sum((v.co for e in edge for v in e.verts), Vector()) / max(1, 2 * len(edge))
            bmesh.ops.holes_fill(bm, edges=edge, sides=0)
            bmesh.ops.triangulate(bm, faces=[f for f in bm.faces if len(f.verts) > 4])
            axis = Vector(t) - base
            m = (Matrix.Scale(1.0 / axis.length, 4) @ axis.normalized().to_track_quat("Z", "Y").to_matrix().to_4x4().inverted()
                 @ Matrix.Translation(-base))
            bm.transform(m)
            pme = bpy.data.meshes.new("spike")
            bm.to_mesh(pme)
            bm.free()
            po = bpy.data.objects.new("spike", pme)
            bpy.context.collection.objects.link(po)
            d = po.modifiers.new("dec", "DECIMATE")
            d.ratio = min(1.0, g["tris"] / max(1, len(pme.polygons)))
            bpy.context.view_layer.objects.active = po
            bpy.ops.object.modifier_apply(modifier="dec")
            out.append(po)
        bpy.data.objects.remove(so, do_unlink=True)
    return out


# Back plates are bone growths tearing out of the back: kitbashed spikes
# (`growths`) set on the plate sockets, splayed and uneven, with the skin
# around each base copied as a raw gash that stays when the plate breaks off.
g = SPEC["growths"]
spikes = spike_sources(g)
rng = __import__("random").Random(g.get("seed", 1))
# The axis the plates line up along (z up a biped's back, y along a flyer's).
lay = sockets["plate_4"][0] - sockets["plate_1"][0]
ax = max(range(3), key=lambda a: abs(lay[a]))
ray_z = [sockets["plate_%d" % (i + 1)][0][ax] for i in range(4)]
for i in range(4):
    c, n = sockets["plate_%d" % (i + 1)]
    side = Vector((1.0, 0.0, 0.0))
    up = n.cross(side).normalized()
    parts = []
    for k in range(g["per_plate"][i]):
        L = H * g["length"] * (1.0 - 0.15 * i) * rng.uniform(0.6, 1.25)
        off = side * rng.uniform(-1.0, 1.0) * g["spread"] * H + up * rng.uniform(-0.4, 0.4) * g["spread"] * H
        hit = bvh.find_nearest(c + off)
        at, nn = (hit[0], hit[1]) if hit[0] is not None else (c, n)
        d = (nn + up * g["rake"] + side * rng.uniform(-0.35, 0.35)).normalized()
        src = spikes[rng.randrange(len(spikes))]
        o = bpy.data.objects.new("spike", src.data.copy())
        bpy.context.collection.objects.link(o)
        q = d.to_track_quat("Z", "Y") @ Quaternion((0.0, 0.0, 1.0), rng.uniform(0.0, 6.283))
        o.data.transform(Matrix.Translation(at - d * L * g["sink"]) @ q.to_matrix().to_4x4() @ Matrix.Scale(L, 4))
        parts.append(o)
        gash = copy_faces(body, faces_where(body, lambda me, p: (p.center - at).length < L * g["gash"]), "Gash%d_%d" % (i + 1, k))
        thicken(gash, 0.0015 * H, 0.0)
        rigid(gash, "Torso")
        pieces[gash.name] = (gash, "wound")
    bpy.ops.object.select_all(action="DESELECT")
    for o in parts:
        o.select_set(True)
    bpy.context.view_layer.objects.active = parts[0]
    bpy.ops.object.join()
    o = bpy.context.view_layer.objects.active
    o.name = "Plate%d" % (i + 1)
    o.data.name = o.name
    rigid(o, "Torso")
    pieces[o.name] = (o, "plate")
    xs = [v.co for v in o.data.vertices]
    mn = Vector((min(x.x for x in xs), min(x.y for x in xs), min(x.z for x in xs)))
    mx = Vector((max(x.x for x in xs), max(x.y for x in xs), max(x.z for x in xs)))
    # The hitbox keeps to the plate's own band of the back (with MonsterBody's
    # 0.4 m padding) so neighbours never overlap: shots there hit the roots.
    h = min(abs(ray_z[i] - ray_z[j]) for j in (i - 1, i + 1) if 0 <= j < 4) / 2.0 - 0.5
    mn[ax], mx[ax] = max(mn[ax], ray_z[i] - h), min(mx[ax], ray_z[i] + h)
    sockets["plate_%d" % (i + 1)] = ((mn + mx) / 2, n)
    plate_size["plate_%d" % (i + 1)] = mx - mn
# Barbs: more of the kitbashed spikes where a ray hits the skin (tusks, horns),
# or on the skin nearest a point (`near`: [point, bone]), aimed between its
# normal and `aim` (the ray's frame), joined per bone.
barbs = {}
for k, b in enumerate(SPEC.get("barbs", [])):
    if "near" in b:
        M = PM.get(b["near"][1], N2)
        at, nn = bvh.find_nearest(M @ (N @ Vector(b["near"][0])))[:2]
    else:
        at, nn = ray(*b["ray"])
        M = PM.get(b["ray"][2] if len(b["ray"]) > 2 else None, N2)
    d = (nn * b.get("normal", 0.3) + (M.to_3x3() @ nd(b["aim"])).normalized()).normalized()
    L = H * b["length"]
    src = spikes[b.get("spike", k) % len(spikes)]
    o = bpy.data.objects.new("barb", src.data.copy())
    bpy.context.collection.objects.link(o)
    q = d.to_track_quat("Z", "Y")
    if "hook" in b:
        # Roll it so its tip curls toward `hook` (its middle bows away from it).
        mid = [v.co for v in src.data.vertices if 0.35 < v.co.z < 0.75]
        c = sum(mid, Vector()) / len(mid)
        w = q @ Vector((c.x, c.y, 0.0)).normalized()
        want = -(M.to_3x3() @ nd(b["hook"]))
        want = (want - d * want.dot(d)).normalized()
        q = Quaternion(d, math.atan2(d.dot(w.cross(want)), w.dot(want))) @ q
    o.data.transform(Matrix.Translation(at - d * L * b.get("sink", g["sink"])) @ q.to_matrix().to_4x4() @ Matrix.Scale(L, 4))
    if b.get("gash"):  # it tore its way out
        gash = copy_faces(body, faces_where(body, lambda me, p: (p.center - at).length < L * b["gash"] * (1.0 + 0.5 * noise.noise(p.center * (30.0 / H)))), "GashB%d" % k)
        thicken(gash, 0.0015 * H, 0.0)
        rigid(gash, b["bone"])
        pieces[gash.name] = (gash, "wound")
    barbs.setdefault(b["bone"], []).append(o)
for bone, parts in barbs.items():
    bpy.ops.object.select_all(action="DESELECT")
    for o in parts:
        o.select_set(True)
    bpy.context.view_layer.objects.active = parts[0]
    bpy.ops.object.join()
    o = bpy.context.view_layer.objects.active
    o.name = o.data.name = "Barbs_" + bone
    rigid(o, bone)
    pieces[o.name] = (o, "plate")
for o in spikes:
    bpy.data.objects.remove(o, do_unlink=True)


def sever(name, joint, toward, along, radius):
    """Cut `body` on the plane through joint + along*(toward - joint), keep the far
    side (dominant bones in `limb`) as `name`, its cut end as Cap_<name>, and
    the body's cap as Stump_<name> (both hidden until the part is severed)."""
    a, b = J[joint], J[toward]
    n = (b - a).normalized()
    p0 = a + (b - a) * along
    limb = set()
    for x in bones:
        q = x
        while q and q != joint:
            q = parent_of(q)
        if q:
            limb.add(x)
    bm = bmesh.new()
    bm.from_mesh(body.data)
    deform = bm.verts.layers.deform.active
    names = {g.index: g.name for g in body.vertex_groups}

    def limbish(v):
        w = {names[k]: x for k, x in v[deform].items()}
        return sum(x for k2, x in w.items() if k2 in limb) > 0.5

    rad = radius * s
    # The far side: faces past the plane that mostly follow the limb's bones,
    # connected to the ones nearest the plane (the cut follows face edges).
    seed = [f for f in bm.faces if 0.0 < (f.calc_center_median() - p0).dot(n) < 0.05 * H
            and (f.calc_center_median() - p0).length < rad and limbish(f.verts[0])]
    far = set(seed)
    stack = list(seed)
    while stack:
        f = stack.pop()
        for e in f.edges:
            for g in e.link_faces:
                if g not in far and (g.calc_center_median() - p0).dot(n) > 0.0 and all(limbish(v) for v in g.verts):
                    far.add(g)
                    stack.append(g)
    if not seed or len(far) > 0.4 * len(bm.faces):
        raise RuntimeError("sever %s: no clean cut (%d of %d faces)" % (name, len(far), len(bm.faces)))
    bm.faces.index_update()
    far_idx = [f.index for f in far]
    bm.to_mesh(body.data)
    bm.free()
    piece = copy_faces(body, far_idx, name)
    stump_src = copy_faces(body, far_idx, "tmp")
    end_src = copy_faces(body, far_idx, "tmp2")
    bm = bmesh.new()
    bm.from_mesh(body.data)
    bm.faces.ensure_lookup_table()
    bmesh.ops.delete(bm, geom=[bm.faces[i] for i in far_idx], context="FACES")
    bm.to_mesh(body.data)
    bm.free()
    # Caps: the hole filled on copies of the part whose original faces then go:
    # the part's own cut end (Cap_<name>) and, facing the other way, the stump
    # the body shows once the part is off. Both wear the wound material.
    for o, nm, flip in ((end_src, "Cap_" + name, False), (stump_src, "Stump_" + name, True)):
        bm = bmesh.new()
        bm.from_mesh(o.data)
        old = list(bm.faces)
        cap_holes(bm)
        bmesh.ops.delete(bm, geom=old, context="FACES")
        if flip:
            bmesh.ops.reverse_faces(bm, faces=list(bm.faces))
        bm.to_mesh(o.data)
        bm.free()
        o.name = nm
        o.data.name = nm
        pieces[nm] = (o, "wound")
    pieces[name] = (piece, "skin")


for name, (joint, toward, along, radius) in SPEC["sever"].items():
    sever(name, joint, toward, along, radius)
for o, r in rigid_src:
    rigid(o, r["bone"])
    pieces[o.name] = (o, r["material"])
pieces["Body"] = (body, "skin")
body.name = "Body"
print("STEP pieces", list(pieces), flush=True)

# --- bind attributes, parts ----------------------------------------------------------


def to_godot(v):
    return Vector((v.x, v.z, -v.y))


# What is set into the skin (eyes, wounds, the mouth) does not swell with its
# tumours: the skin holds still at its edge (CUSTOM0.w 0) and is free (1) from
# 5 % of the height on.
still = [v.co for n, (o, mat) in pieces.items() if mat in ("wound", "eye") or n == "Mouth" for v in o.data.vertices]
held = KDTree(len(still))
for i, c in enumerate(still):
    held.insert(c, i)
held.balance()

for name, (o, mat) in pieces.items():
    print("STEP bind", name, flush=True)
    me = o.data
    me.uv_layers.clear() if hasattr(me.uv_layers, "clear") else None
    while me.uv_layers:
        me.uv_layers.remove(me.uv_layers[0])
    for n in ("bind_xy", "bind_z_part", "nrm_xy", "nrm_z"):
        me.uv_layers.new(name=n)
    names = {g.index: g.name for g in o.vertex_groups}
    vpart = []
    for v in me.vertices:
        w = {names[g.group]: g.weight for g in v.groups if g.weight > 0}
        b = max(w, key=w.get) if w else "Torso"
        part = BONE_PART.get(b, "core")
        if name.startswith("Plate"):
            part = "plate_" + name[-1]
        vpart.append(PARTS.index(part))
    nl = len(me.loops)
    vi = np.zeros(nl, dtype=np.int32)
    me.loops.foreach_get("vertex_index", vi)
    co = np.zeros(len(me.vertices) * 3, dtype=np.float32)
    me.vertices.foreach_get("co", co)
    co = co.reshape(-1, 3)[vi]
    nr = np.zeros(len(me.vertices) * 3, dtype=np.float32)
    me.vertices.foreach_get("normal", nr)
    nr = nr.reshape(-1, 3)[vi]
    pt = np.array(vpart, dtype=np.float32)[vi]
    free = np.ones(len(me.vertices), dtype=np.float32)
    if mat in ("skin", "membrane"):
        free = np.clip(np.array([held.find(v.co)[2] for v in me.vertices], dtype=np.float32) / (0.04 * H) - 0.25, 0.0, 1.0)
        free = free * free * (3.0 - 2.0 * free)
    # Godot coords (x, z, -y); glTF export flips V, so store 1 - v.
    cols = {"bind_xy": (co[:, 0], 1.0 - co[:, 2]), "bind_z_part": (-co[:, 1], 1.0 - pt),
            "nrm_xy": (nr[:, 0], 1.0 - nr[:, 2]), "nrm_z": (-nr[:, 1], 1.0 - free[vi])}
    for n, (u, v) in cols.items():
        me.uv_layers[n].data.foreach_set("uv", np.stack([u, v], 1).ravel().astype(np.float32))
    if o.parent != rig:
        o.parent = rig
        o.matrix_parent_inverse = rig.matrix_world.inverted()
    if not any(m.type == "ARMATURE" for m in o.modifiers):
        m = o.modifiers.new("Armature", "ARMATURE")
        m.object = rig
    for poly in me.polygons:
        poly.use_smooth = True

print("STEP radii", flush=True)
# --- hitbox radii: how far the skin sits from each bone ------------------------------

radii = {}
me = body.data
names = {g.index: g.name for g in body.vertex_groups}
by_bone = {}
for v in me.vertices:
    w = {names[g.group]: g.weight for g in v.groups if g.weight > 0}
    if w:
        by_bone.setdefault(max(w, key=w.get), []).append(v.co.copy())
for name in ("Body",) + tuple(n for n in pieces if n in SPEC["sever"]):
    o = pieces[name][0]
    nm = {g.index: g.name for g in o.vertex_groups}
    if o is body:
        continue
    for v in o.data.vertices:
        w = {nm[g.group]: g.weight for g in v.groups if g.weight > 0}
        if w:
            by_bone.setdefault(max(w, key=w.get), []).append(v.co.copy())
for b in bones:
    pts = by_bone.get(b, [])
    a = J[b]
    c = child_of(b, bones)
    e = J[c] if c else tips.get(b, a)
    ds = []
    for p in pts:
        ab = e - a
        t = 0.0 if ab.length < 1e-6 else max(0.0, min(1.0, (p - a).dot(ab) / ab.length_squared))
        ds.append((p - (a + ab * t)).length)
    ds.sort()
    radii[b] = ds[int(len(ds) * 0.6)] if ds else 0.04 * H

print("STEP export", flush=True)
# --- export ----------------------------------------------------------------------------

for o in bpy.context.view_layer.objects:
    o.select_set(False)
rig.select_set(True)
for name, (o, mat) in pieces.items():
    o.select_set(True)
glb = os.path.join(ROOT, "assets/models/monsters/kaiju_%s.glb" % ID)
bpy.ops.export_scene.gltf(filepath=glb, export_format="GLB", use_selection=True, export_skins=True,
                          export_animations=False, export_materials="NONE", export_texcoords=True,
                          export_normals=True, export_tangents=False, export_colors=False,
                          export_all_influences=False, export_yup=True)


def g3(v):
    v = to_godot(v)
    return "Vector3(%.4f, %.4f, %.4f)" % (v.x, v.y, v.z)


def gdict(d):
    return "{\n" + ",\n".join('&"%s": %s' % (k, v) for k, v in d.items()) + "\n}"


tip_out = {b: g3(t) for b, t in tips.items()}
sock_out = {k: g3(v[0]) for k, v in sockets.items()}
sock_out.update({k + "_size": g3(Vector((abs(v.x), abs(v.y), abs(v.z)))) for k, v in plate_size.items()})
mats = {n: '&"%s"' % m for n, (o, m) in pieces.items()}
tres = """[gd_resource type="Resource" script_class="KaijuModel" load_steps=3 format=3]

[ext_resource type="Script" path="res://scripts/monster/kaiju_model.gd" id="1_script"]
[ext_resource type="PackedScene" path="res://assets/models/monsters/kaiju_%s.glb" id="2_scene"]

[resource]
script = ExtResource("1_script")
id = &"%s"
scene = ExtResource("2_scene")
plan = %d
height = %.3f
radii = %s
tips = %s
sockets = %s
materials = %s
gape = %.2f
""" % (ID, ID, SPEC["plan"], H, gdict({b: "%.4f" % r for b, r in radii.items()}), gdict(tip_out), gdict(sock_out),
       gdict(mats), SPEC.get("gape", 1.0))
open(os.path.join(ROOT, "data/monster/models/%s.tres" % ID), "w").write(tres)
print("DERIVED", ID, "tris", sum(len(o.data.polygons) for o, _ in pieces.values()), "pieces",
      {n: len(o.data.polygons) for n, (o, _) in pieces.items()})
