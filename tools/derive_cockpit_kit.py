"""Spec v2.4 R5: derives the cockpits and the shared cockpit parts by
kitbashing real models: Quaternius's Modular SciFi MegaKit (walls, floor,
columns, the floor window, props) and Poly Haven instruments and props
(tools/fetch_cockpit.py).
    blender -b --factory-startup --python tools/derive_cockpit_kit.py
Writes assets/models/cockpit/cockpit_kit.glb. Each cockpit of
data/mech/cockpit_bank.tres is a root cockpit_<id> (its panes, struts,
screens and console read from the bank): the room's walls, ceiling and floor
cut away wherever the eye looks out through a pane, a frame round each pane,
the struts, the console and the dressing, and the empties the asset spec asks
for (Camera_Eye, GlassRegion_*, Strut_*, Screen_S1..S7, Panel_*,
Light_Interior, Light_ImpactFlash). The shared parts Cockpit and
PanelControl place are roots too: bezel (a screen frame for 0.54 x 0.34 m),
lamp (lens material M_Light), hanger_mask, hanger_cable (origin at the hook),
control_base (indicator material MI_Decal_Red, origin at its foot), button,
switch, guard, dial, dialplate (origin at the foot), lever and wiper (origin
on its axle, 1 m along +X, its rubber's edge at z 0). Children
are named <root>__<name> (ContentRegistry.instantiate_piece drops the
prefix). Coordinates in comments and arguments are Godot's.
"""
import bpy, bmesh, os, re, sys, math, zipfile, tempfile, shutil
import numpy as np
from mathutils import Vector, Matrix, Euler
from mathutils.bvhtree import BVHTree

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, "assets", "_source")
OUT = os.path.join(ROOT, "assets", "models", "cockpit", "cockpit_kit.glb")
BANK = os.path.join(ROOT, "data", "mech", "cockpit_bank.tres")
FLOOR, CEIL, SIDE, REAR, FRONT = -1.55, 1.85, 2.7, 2.2, -2.25  # the room
TRIS = 60000  # per cockpit (the shared dressing apart)


def B(x, y, z):
    """Godot coordinates to Blender's (glTF export turns them back)."""
    return Vector((x, -z, y))


def gbasis(rot_deg):
    """A Godot rotation (degrees, YXZ) as a Blender matrix."""
    rx, ry, rz = (math.radians(a) for a in rot_deg)
    return (Matrix.Rotation(ry, 4, "Z") @ Matrix.Rotation(rx, 4, "X") @ Matrix.Rotation(-rz, 4, "Y"))


# --- the bank ---------------------------------------------------------------------------------------
def vec(s):
    return tuple(float(x) for x in s.split(","))


COCKPITS = {}
for block in open(BANK).read().split("[sub_resource")[1:]:
    cid = re.search(r'\nid = &"(\w+)"', block).group(1)
    panes = [dict(id=m.group(2), c=vec(m.group(1)), rot=vec(m.group(3)), size=vec(m.group(4))) for m in re.finditer(
        r'"center": Vector3\(([^)]*)\),\n"hp"[^\n]*\n"id": &"(\w+)",\n(?:"(?:more_glass|opening)"[^\n]*\n)*"rot_deg": Vector3\(([^)]*)\),\n"seed"[^\n]*\n'
        r'"size": Vector2\(([^)]*)\)', block)]
    st = block[block.index("struts"):block.index("screen_layout")]
    struts = [dict(c=vec(m.group(1)), rot=vec(m.group(2)), size=vec(m.group(3))) for m in re.finditer(
        r'"center": Vector3\(([^)]*)\),\n"rot_deg": Vector3\(([^)]*)\),\n"size": Vector3\(([^)]*)\)', st)]
    screens = {m.group(1): dict(pos=vec(m.group(2)), size=vec(m.group(3))) for m in re.finditer(
        r'&"(S\d)": \{\n"look_at_eye": \w+,\n"pos": Vector3\(([^)]*)\),\n"rot_deg"[^\n]*\n"size": Vector2\(([^)]*)\)',
        block)}
    COCKPITS[cid] = dict(
        eye=vec(re.search(r"eye_position = Vector3\(([^)]*)\)", block).group(1)), panes=panes, struts=struts,
        screens=screens, panel=vec(re.search(r"panel_origin = Vector3\(([^)]*)\)", block).group(1)),
        panel_rot=vec(re.search(r"panel_rot_deg = Vector3\(([^)]*)\)", block).group(1)),
        lights=[vec(x) for x in re.findall(r"Vector3\(([^)]*)\)", re.search(r"light_positions = (.*)", block).group(1))],
        style=re.search(r'cosmetic_style = &"(\w+)"', block).group(1))
assert len(COCKPITS) == 4 and all(len(c["screens"]) == 7 and c["panes"] for c in COCKPITS.values()), COCKPITS.keys()


# --- sources ----------------------------------------------------------------------------------------
def bake(o, m=Matrix.Identity(4)):
    o.data = o.data.copy()
    o.data.transform(m @ o.matrix_world)
    o.parent = None
    o.matrix_world = Matrix.Identity(4)


bpy.ops.wm.read_factory_settings(use_empty=True)
import greebles  # noqa: E402  its models go into the emptied file

FITTING = {n: bpy.data.materials.new("fitting_" + n) for n in ("dark", "hull", "pipe", "mark")}  # painted further down
S = {}  # source key -> mesh object (hidden; never exported)


def load_gltf(path, prefix):
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=path)
    new = [o for o in bpy.data.objects if o not in before]
    for o in new:
        if o.type == "MESH":
            bake(o)
            S[prefix + o.name] = o
    for o in new:
        if o.type != "MESH":
            bpy.data.objects.remove(o)


for pid in ("vintage_spacecraft_instrument", "vintage_radio_transceiver", "retro_multimeter", "drill_press_01",
            "mounted_fluorescent_lights", "old_gas_mask", "BarberShopChair_01", "circuit_board",
            "modular_electric_cables", "power_box_01"):
    folder = os.path.join(SRC, "ph_" + pid)
    load_gltf(os.path.join(folder, next(f for f in os.listdir(folder) if f.endswith(".gltf"))), pid + "/")

TMP = tempfile.mkdtemp()
with zipfile.ZipFile(os.path.join(SRC, "oga_scifi_megakit", "scifi_megakit.zip")) as z:
    for info in z.infolist():
        if not info.is_dir():  # flattened: the glTFs name their textures without a folder
            with z.open(info) as fin, open(os.path.join(TMP, os.path.basename(info.filename)), "wb") as fout:
                shutil.copyfileobj(fin, fout)
for f in sorted(os.listdir(TMP)):
    if f.endswith(".gltf"):
        load_gltf(os.path.join(TMP, f), "mk/")
for o in S.values():
    o.hide_render = True
    o.hide_set(True)


def copy(key):
    s = S[key if "/" in key else "mk/" + key]
    o = s.copy()
    o.data = s.data.copy()
    o.hide_render = False
    bpy.context.scene.collection.objects.link(o)
    o.hide_set(False)
    return o


def join(objs, name):
    objs = [o for o in objs if o is not None and len(o.data.polygons)]
    if len(objs) > 1:
        with bpy.context.temp_override(active_object=objs[0], selected_editable_objects=objs):
            bpy.ops.object.join()
    objs[0].name = objs[0].data.name = name
    return objs[0]


def bounds(o):
    vs = [v.co for v in o.data.vertices]
    return Vector([min(v[i] for v in vs) for i in range(3)]), Vector([max(v[i] for v in vs) for i in range(3)])


def tris(o):
    return sum(len(p.vertices) - 2 for p in o.data.polygons)


def decimate(o, budget):
    n = tris(o)
    if n > budget:
        mod = o.modifiers.new("dec", "DECIMATE")
        mod.ratio = budget / n
        with bpy.context.temp_override(object=o, active_object=o):
            bpy.ops.object.modifier_apply(modifier=mod.name)
    return o


def drop_mats(o, names):
    """Deletes the faces wearing any of `names`."""
    idx = {i for i, m in enumerate(o.data.materials) if m and m.name in names}
    bm = bmesh.new()
    bm.from_mesh(o.data)
    bmesh.ops.delete(bm, geom=[f for f in bm.faces if f.material_index in idx], context="FACES")
    bm.to_mesh(o.data)
    bm.free()
    return o


def put(key, size, at, turn=Matrix.Identity(4), stretch=True, rot=(0, 0, 0), budget=6000, base=False):
    """A copy of `key` (a key or a list joined) turned by `turn` (Blender, about
    its centre), scaled into `size` (Godot; None leaves an axis free; without
    `stretch` uniformly), rotated by `rot` (Godot degrees) and centred on `at`
    (or with its foot on it when `base`)."""
    keys = key if isinstance(key, list) else [key]
    o = join([copy(k) for k in keys], "tmp")
    o.data.transform(turn)
    lo, hi = bounds(o)
    ext = hi - lo
    want = Vector((size[0] or 0, size[2] or 0, size[1] or 0))
    ratios = [want[i] / ext[i] for i in range(3) if want[i] > 0 and ext[i] > 1e-6]
    k = min(ratios) if ratios else 1.0
    sc = Vector([want[i] / ext[i] if stretch and want[i] > 0 and ext[i] > 1e-6 else k for i in range(3)])
    pivot = (lo + hi) / 2
    if base:
        pivot.z = lo.z
    o.data.transform(Matrix.Translation(B(*at)) @ gbasis(rot) @ Matrix.Diagonal(sc.to_4d()) @ Matrix.Translation(-pivot))
    o.data.update()
    return decimate(o, budget)


def keep_box(o, lo, hi):
    """Cuts o (Blender coordinates) at the box's finite faces and drops what lies outside."""
    bm = bmesh.new()
    bm.from_mesh(o.data)
    for axis in range(3):
        for bound, sign in ((lo[axis], -1), (hi[axis], 1)):
            if bound is None:
                continue
            no = Vector((0, 0, 0))
            no[axis] = 1
            co = Vector((0, 0, 0))
            co[axis] = bound
            bmesh.ops.bisect_plane(bm, geom=bm.verts[:] + bm.edges[:] + bm.faces[:], plane_co=co, plane_no=no)
            bmesh.ops.delete(bm, geom=[f for f in bm.faces if sign * (f.calc_center_median()[axis] - bound) > 1e-4],
                             context="FACES")
    bm.to_mesh(o.data)
    bm.free()
    return o


TURN_X = {a: Matrix.Rotation(math.radians(a), 4, "X") for a in (-90, 90, 180)}
TURN_Z = {a: Matrix.Rotation(math.radians(a), 4, "Z") for a in (-90, 90, 180)}


def pane_corners(p):
    c = B(*p["c"])
    m = gbasis(p["rot"]).to_3x3()
    w, h = p["size"][0] / 2, p["size"][1] / 2
    return c, m @ Vector((0, -1, 0)), [c + m @ B(x, y, 0) for x, y in ((-w, -h), (w, -h), (w, h), (-w, h))]


def cut_views(o, cfg):
    """Cuts away o's faces the eye sees through a pane (the frustum behind it)."""
    eye = B(*cfg["eye"])
    bm = bmesh.new()
    bm.from_mesh(o.data)
    for p in cfg["panes"]:
        c, n, cs = pane_corners(p)
        if n.dot(c - eye) < 0:
            n = -n  # away from the eye
        planes = []
        for a, b in zip(cs, cs[1:] + cs[:1]):
            no = (a - eye).cross(b - eye).normalized()
            if no.dot(c - eye) < 0:
                no = -no
            planes.append(no)
        for no in planes:
            bmesh.ops.bisect_plane(bm, geom=bm.verts[:] + bm.edges[:] + bm.faces[:], plane_co=eye, plane_no=no)
        bmesh.ops.bisect_plane(bm, geom=bm.verts[:] + bm.edges[:] + bm.faces[:], plane_co=c, plane_no=n)
        gone = []
        for f in bm.faces:
            q = f.calc_center_median()
            if n.dot(q - c) > 0.004 and all(no.dot(q - eye) > 1e-4 for no in planes):
                gone.append(f)
        bmesh.ops.delete(bm, geom=gone, context="FACES")
    bm.to_mesh(o.data)
    bm.free()
    o.data.update()
    return o


# the floor window without its glass and cables, its top facing +Y (Blender: the opening is 3.21 x 2.49)
WINDOW = "Platform_Window_Wide"


def window_frame(w, h, margin, depth, at, rot, toward=0.012):
    """A frame round a w x h opening, `margin` wide, `depth` deep, facing the
    pane's +Z (toward the eye), its face `toward` in front of the pane."""
    o = drop_mats(copy("mk/" + WINDOW), {"M_Glass", "MI_Trim_03_Cables"})
    # plate top (+Z) -> Godot +Z (Blender -Y), long side (Y) -> x, short side (X) -> y
    o.data.transform(Matrix(((0, -1, 0, 0), (0, 0, -1, 0), (1, 0, 0, 0), (0, 0, 0, 1))))
    o.data.transform(Matrix.Diagonal(Vector((w / 3.21, depth / 0.413, h / 2.49, 1))))
    keep_box(o, (-w / 2 - margin, None, -h / 2 - margin), (w / 2 + margin, None, h / 2 + margin))
    o.data.transform(Matrix.Translation(B(*at)) @ gbasis(rot) @ Matrix.Translation(B(0, 0, toward)))
    o.data.update()
    return o


def fittings(shell, cfg):
    """Cables, hoses, bolts, vents and boxes on the frames round the panes
    (tools/greebles.py), standing on whatever of `shell` faces the eye there."""
    bm = bmesh.new()
    bm.from_mesh(shell.data)
    tree = BVHTree.FromBMesh(bm)
    bm.free()
    made = []
    for n, p in enumerate(cfg["panes"]):
        m = gbasis(p["rot"]).to_3x3()
        w, h = p["size"][0] / 2 + 0.085, p["size"][1] / 2 + 0.085  # the middle of its frame
        up, right = (0, 1), (1, 0)
        spots = []  # piece, across, up, which way it runs, how much of its size
        for side in (-1, 1):
            spots += [("conduit", side * w, 0.55 * h, up, 0.12), ("junction", side * w, 0.05 * h, up, 0.12),
                      ("conduit", side * w, -0.45 * h, up, 0.12), ("bolts", side * w, -0.95 * h, up, 0.09)]
            spots += [("hose", side * 0.72 * w, h, right, 0.13), ("bolts", side * 0.28 * w, h, right, 0.09)]
        spots += [("vent", 0.0, h, right, 0.1), ("pipes", -0.5 * w, h, right, 0.09), ("junction", 0.5 * w, h, right, 0.11)]
        for k, (piece, x, y, way, scale) in enumerate(spots):
            if (n + k) % 5 == 4:
                continue  # not the same on every frame
            from_eye = m @ B(0, 0, -1)
            at = B(*p["c"]) + m @ B(x, y, 0.35)
            got = tree.ray_cast(at, from_eye, 0.5)
            if got[0] is not None and got[1].dot(from_eye) < -0.7:
                made.append(greebles.stick(piece, got[0], got[1], m @ B(way[0], way[1], 0), scale, FITTING, 0.6))
    print("FITTINGS", shell.name, len(made))
    return made


def empty(name, at, parent):
    e = bpy.data.objects.new(name, None)
    bpy.context.scene.collection.objects.link(e)
    e.location = B(*at)
    e.parent = parent
    return e


def root(name):
    r = bpy.data.objects.new(name, None)
    bpy.context.scene.collection.objects.link(r)
    return r


def attach(o, name, parent, origin=None):
    """Names o, moves its origin to `origin` (Blender) and parents it."""
    o.name = o.data.name = name
    if origin is not None:
        o.data.transform(Matrix.Translation(-origin))
        o.location = origin
    o.parent = parent
    return o


# --- the cockpits -----------------------------------------------------------------------------------
WALL = {"industrial_standard": "WallBand_Straight", "industrial_heavy": "WallBand_Straight",
        "bunker_armor": "WallBand_Straight", "canopy_aero": "WallAstra_Straight_Flat",
        "visor_tac": "WallAstra_Straight_Flat", "dome_recon": "WallAstra_Straight_Flat"}
W, D, H = SIDE * 2, REAR - FRONT, CEIL - FLOOR


def wall(piece, length, at, face):
    """A wall piece (its face +X in the source) `length` long and the room's
    height, centred on `at`, its face turned toward `face` (Godot: +x, -x, +z, -z)."""
    turn = {"+x": Matrix.Identity(4), "-x": TURN_Z[180], "-z": TURN_Z[90], "+z": TURN_Z[-90]}[face]
    o = copy("mk/" + piece)
    o.data.transform(turn)
    lo, hi = bounds(o)
    along = 1 if face in ("+x", "-x") else 0  # Blender axis the wall runs along
    sc = Vector((1, 1, H / (hi.z - lo.z)))
    sc[along] = length / (hi[along] - lo[along])
    o.data.transform(Matrix.Translation(B(*at)) @ Matrix.Diagonal(sc.to_4d()) @ Matrix.Translation(-(lo + hi) / 2))
    o.data.update()
    return o


def console_frame(cfg):
    """Godot -> Blender matrix of the console top (Cockpit's ConsoleTop pivot)."""
    return Matrix.Translation(B(*cfg["panel"])) @ gbasis(cfg["panel_rot"])


def cockpit(cid, cfg):
    r = root("cockpit_" + cid)
    piece = WALL[cfg["style"]]
    shell = [
        put("Platform_3Plates", (W, None, D), (0, FLOOR, (REAR + FRONT) / 2)),
        put("Platform_Squares", (W, None, D), (0, CEIL, (REAR + FRONT) / 2), turn=TURN_X[180]),
        wall(piece, D, (-SIDE, 0.15, (REAR + FRONT) / 2), "+x"),
        wall(piece, D, (SIDE, 0.15, (REAR + FRONT) / 2), "-x"),
        wall("WallBand_Straight", W, (0, 0.15, REAR), "-z"),
        wall(piece, W, (0, 0.15, FRONT), "+z"),
    ]
    for p in cfg["panes"]:
        shell.append(window_frame(p["size"][0], p["size"][1], 0.16, 0.12, p["c"], p["rot"]))
    shell = join(shell, "cockpit_%s__Shell" % cid)
    cut_views(shell, cfg)
    shell.parent = r

    dress = []
    for i, s in enumerate(cfg["struts"]):  # the bank's struts, from the column
        sx, sy, sz = s["size"]
        turn = Matrix.Rotation(math.pi / 2, 4, "Y") if sx > sy else Matrix.Identity(4)  # long axis along x
        dress.append(put("Column_Simple", (sx, sy, sz), s["c"], turn=turn, rot=s["rot"]))
        empty("cockpit_%s__Strut_%d" % (cid, i), s["c"], r)

    # console: a top under the panel controls, the apron below it, the dash under the screens
    cf = console_frame(cfg)
    top = put("Platform_CenterPlate", (4.6, None, 0.5), (0, 0, 0))
    top.data.transform(cf @ Matrix.Translation(B(0, -0.012, 0.2)))
    near = cf @ B(0, 0, 0.45)
    far = cf @ B(0, 0, -0.05)
    gy = lambda v: v.z  # Blender z is Godot y
    gz = lambda v: -v.y
    dress.append(top)
    dress.append(wall("WallBand_Straight", 4.6, (0, 0, gz(near)), "+z"))
    apron = dress[-1]
    lo, hi = bounds(apron)
    apron.data.transform(Matrix.Translation(Vector((0, 0, FLOOR))) @ Matrix.Diagonal(
        Vector((1, 1, (gy(near) - FLOOR) / (hi.z - lo.z), 1))) @ Matrix.Translation(Vector((0, 0, -lo.z))))
    shots = [cfg["screens"]["S%d" % i] for i in (1, 2, 3, 4)]
    dash_y = min(s["pos"][1] - s["size"][1] / 2 for s in shots) - 0.03
    dash_z0 = min(gz(far), max(s["pos"][2] for s in shots) + 0.05)
    dress.append(put("Platform_3Plates", (4.6, None, dash_z0 - FRONT), (0, dash_y, (dash_z0 + FRONT) / 2)))
    riser = wall("ShortWall_AccentStrip_Straight", 4.6, (0, 0, dash_z0), "+z")
    lo, hi = bounds(riser)
    riser.data.transform(Matrix.Translation(Vector((0, 0, FLOOR))) @ Matrix.Diagonal(
        Vector((1, 1, (dash_y - FLOOR) / (hi.z - lo.z), 1))) @ Matrix.Translation(Vector((0, 0, -lo.z))))
    dress.append(riser)

    # S5 and S6 stand on terminal pedestals and S7 hangs from a post; a screen over
    # the dash (the slit's) sits on an arm from the front wall instead, or its stand
    # would cross the window and the screens below it
    for sid in ("S5", "S6", "S7"):
        s = cfg["screens"][sid]
        x, y, z = s["pos"]
        if z - FRONT < 0.6:
            reach = z - 0.05 - FRONT
            dress.append(put("Column_Simple", (0.14, 0.14, reach), (x, y - 0.04, FRONT + reach / 2),
                             turn=Matrix.Rotation(math.pi / 2, 4, "X")))
        elif sid == "S7":
            top_y = y + s["size"][1] / 2
            dress.append(put("Column_Simple", (0.07, CEIL - top_y, 0.12), (x, (CEIL + top_y) / 2, z - 0.06)))
        else:
            foot = y - s["size"][1] / 2 - 0.02
            ped = drop_mats(copy("mk/Prop_Computer"), {"M_Decal_Screen"})
            keep_box(ped, (None, None, None), (None, None, 1.0))
            lo, hi = bounds(ped)
            k = (foot - FLOOR) / (hi.z - lo.z)
            ped.data.transform(Matrix.Translation(B(x, FLOOR, z)) @ Matrix.Diagonal(
                Vector((0.8, 0.8, k, 1))) @ Matrix.Translation(Vector((-(lo.x + hi.x) / 2, -(lo.y + hi.y) / 2, -lo.z))))
            dress.append(ped)

    dress = join(dress + fittings(shell, cfg), "cockpit_%s__Dressing" % cid)
    dress.parent = r

    for name, at in (("Camera_Eye", cfg["eye"]), ("Light_Interior", cfg["lights"][0]),
                     ("Light_ImpactFlash", cfg["lights"][1])):
        empty("cockpit_%s__%s" % (cid, name), at, r)
    for p in cfg["panes"]:
        e = empty("cockpit_%s__GlassRegion_%s" % (cid, p["id"]), p["c"], r)
        e.rotation_euler = gbasis(p["rot"]).to_euler()
    for sid, s in cfg["screens"].items():
        empty("cockpit_%s__Screen_%s" % (cid, sid), s["pos"], r)
    for i in range(12):
        e = empty("cockpit_%s__Panel_%d" % (cid, i), (0, 0, 0), r)
        e.location = cf @ B((i - 5.5) * 0.2, 0.06, 0.18)
    n = tris(shell) + tris(dress)
    print("COCKPIT", cid, n, "tris")
    assert n <= TRIS, cid


def dressing():
    """What every cockpit has in the same place (Cockpit mounts it with the
    interior): pipe racks with instruments on them, the breaker box, ceiling
    tubes and the seat."""
    r = root("cockpit_dressing")
    ex, ey, ez = next(iter(COCKPITS.values()))["eye"]
    assert all(c["eye"] == (ex, ey, ez) for c in COCKPITS.values())
    dress = []
    for side in (-1, 1):  # pipe racks low along the side walls
        dress.append(put("Prop_PipeHolder", (0.7, 0.75, D - 0.4), (side * (SIDE - 0.4), FLOOR + 0.375, 0.2),
                         turn=TURN_Z[90]))
    # dressing on the walls and ceiling
    rack = FLOOR + 0.75  # the pipe racks' top
    dress += [
        put("vintage_spacecraft_instrument/vintage_spacecraft_instrument", (None, None, 0.8), (-SIDE + 0.4, rack, -0.45),
            turn=TURN_Z[90], stretch=False, budget=5000, base=True),
        put("retro_multimeter/retro_multimeter_LOD0", (None, 0.45, None), (-SIDE + 0.4, rack, 0.3), turn=TURN_Z[90],
            stretch=False, budget=1500, base=True),
        put(["vintage_radio_transceiver/vintage_radio_transceiver", "vintage_radio_transceiver/vintage_radio_transceiver_dial"],
            (None, None, 0.75), (SIDE - 0.4, rack, -0.35), turn=TURN_Z[-90], stretch=False, budget=5000, base=True),
        put(["power_box_01/power_box_01_box", "power_box_01/power_box_01_door"], (None, 1.0, None),
            (-SIDE + 0.15, 0.3, 0.95), turn=TURN_Z[90], stretch=False, budget=5000),
        put("circuit_board/circuit_board", (None, 0.7, 0.7), (SIDE - 0.1, 0.45, 0.9),
            turn=Matrix.Rotation(-math.pi / 2, 4, "Y"), stretch=False, budget=3000),
    ]
    for x in (-0.9, 0.9):
        dress.append(put("mounted_fluorescent_lights/mounted_fluorescent_lights_d", (None, None, 1.4),
                         (x, CEIL - 0.04, 0.3), turn=TURN_Z[90], stretch=False, budget=2000))
    # the seat on its pedestal, behind and below the eye
    dress.append(put("Column_Hollow", (0.9, 0.55, 0.9), (0, FLOOR + 0.275, ez + 0.55)))
    dress.append(put("BarberShopChair_01/BarberShopChair_01", (None, 1.5, None), (0, FLOOR + 0.55, ez + 0.55),
                     turn=TURN_Z[180], stretch=False, budget=4000, base=True))
    dress = join(dress, "cockpit_dressing__Visual")
    dress.parent = r
    print("DRESSING", tris(dress), "tris")


for cid, cfg in COCKPITS.items():
    cockpit(cid, cfg)
dressing()

SMALL = ("mounted_fluorescent_lights", "BarberShopChair_01", "old_gas_mask", "modular_electric_cables", "drill_press_01",
         "retro_multimeter", "vintage_radio_transceiver_accessories")
for img in bpy.data.images:  # small props at 512; no alpha (opaque JPEGs)
    if img.name.startswith(SMALL) and img.size[0] > 512:
        img.scale(512, 512)

# The megakit is a clean white ship; this is a grimy old war machine (user
# request: a dark, gloomy cabin). Its paint goes down to near-black steel, dirt
# gathers in its recesses, and a real worn plate's rust and scuffs go over it.
GRIME = os.path.join(ROOT, "assets", "textures", "materials", "metal_plate_02_albedo.jpg")
# texture: the brightness its middle tone gets (linear), how much colour it keeps, its ORM
PAINT = {"T_Trim_01_BaseColor": (0.045, 0.8, "T_Trim_01_ORM"), "T_Trim_02_BaseColor": (0.05, 0.8, "T_Trim_02_ORM"),
         "T_Trim_03_BaseColor": (0.035, 1.0, "T_Trim_03_ORM"), "T_PaddedWall_BaseColor": (0.03, 0.45, "T_PaddedWall_ORM")}
PROP_PAINT = 0.45, 0.7  # the props' colour maps: brightness kept, colour kept


def pixels(img):
    a = np.empty(img.size[0] * img.size[1] * 4, np.float32)
    img.pixels.foreach_get(a)
    return a.reshape(img.size[1], img.size[0], 4)


def store(img, a):
    img.pixels.foreach_set(np.clip(a, 0, 1).astype(np.float32).ravel())
    img.update()


def luma(rgb):
    return rgb @ np.array([0.2126, 0.7152, 0.0722], np.float32)


def mute(rgb, keep):
    return luma(rgb)[..., None] * (1 - keep) + rgb * keep


grime = pixels(bpy.data.images.load(GRIME))[..., :3] ** 2.2
grime = grime / np.median(grime, (0, 1))  # 1 is clean paint, under it dirt, rust keeps its hue
orms = {img.name.split(".")[0]: img for img in bpy.data.images if "_ORM" in img.name}
orm_px = {k: pixels(img) for k, img in orms.items()}
for img in list(bpy.data.images):
    name = img.name.split(".")[0]
    if "_diff_" in name:
        a = pixels(img)
        a[..., :3] = (mute(a[..., :3] ** 2.2, PROP_PAINT[1]) * PROP_PAINT[0]) ** (1 / 2.2)
        store(img, a)
    for key, (level, keep, orm) in PAINT.items():
        if not name.startswith(key):
            continue
        a = pixels(img)
        rgb = a[..., :3] ** 2.2
        n = -(-img.size[0] // grime.shape[0])
        dirt = np.tile(grime, (n, n, 1))[:img.size[1], :img.size[0]]
        rgb = mute(rgb, keep) * (level / np.median(luma(rgb))) * np.clip(dirt, 0.15, 2.5) ** 0.9
        rgb *= orm_px[orm][..., :1] ** 1.6  # its ambient occlusion
        a[..., :3] = np.clip(rgb, 0, 1) ** (1 / 2.2)
        store(img, a)
for name, img in orms.items():  # paint, not polished metal: rough, rougher still where it rusts, bare metal shows less
    a = orm_px[name]
    n = -(-img.size[0] // grime.shape[0])
    dirt = luma(np.tile(grime, (n, n, 1))[:img.size[1], :img.size[0]])
    a[..., 1] = np.clip(0.4 + 0.6 * a[..., 1] + 0.15 * (1 - dirt), 0.35, 1)
    a[..., 2] *= 0.35
    store(img, a)

for paint, (level, rough) in {"dark": (0.012, 0.75), "hull": (0.05, 0.6), "pipe": (0.03, 0.6), "mark": (0.7, 0.8)}.items():
    m = FITTING[paint]
    m.use_nodes = True
    skin = bpy.data.images.new("fitting_" + paint, grime.shape[1], grime.shape[0])
    a = np.ones(grime.shape[:2] + (4,), np.float32)
    a[..., :3] = np.clip(mute(grime, 0.6) * level, 0, 1) ** (1 / 2.2)
    store(skin, a)
    skin.pack()
    tex = m.node_tree.nodes.new("ShaderNodeTexImage")
    tex.image = skin
    face = m.node_tree.nodes["Principled BSDF"]
    m.node_tree.links.new(tex.outputs["Color"], face.inputs["Base Color"])
    face.inputs["Roughness"].default_value = rough
    face.inputs["Metallic"].default_value = 0.0

for m in bpy.data.materials:
    if m.use_nodes:
        m.blend_method = "OPAQUE"
        for n in m.node_tree.nodes:
            if n.type == "BSDF_PRINCIPLED":
                for link in list(n.inputs["Alpha"].links):
                    m.node_tree.links.remove(link)


# --- shared parts -----------------------------------------------------------------------------------
def part(name, objs, origin=Vector()):
    r = root(name)
    attach(join(objs, name + "__Visual"), name + "__Visual", r)
    for o in r.children:
        o.data.transform(Matrix.Translation(-origin))
    print("PART", name, sum(tris(o) for o in r.children), "tris")
    return r


part("bezel", [window_frame(0.54, 0.34, 0.035, 0.05, (0, 0, 0), (0, 0, 0), toward=0.004)])
part("lamp", [put("Prop_Light_Small", (0.22, None, None), (0, 0, 0), turn=TURN_X[-90], stretch=False)])
mask = put("old_gas_mask/old_gas_mask", (None, 0.5, None), (0, -0.25, 0), stretch=False, budget=3000)
part("hanger_mask", [mask])
part("hanger_cable", [put("modular_electric_cables/cable_straight_long", (None, 0.24, None), (0, -0.12, 0),
                          turn=Matrix.Identity(4), stretch=False),
                      put("modular_electric_cables/cable_end", (None, 0.06, None), (0, -0.27, 0), stretch=False)])
base = drop_mats(copy("mk/Prop_ItemHolder"), {"M_LightFade_Red"})
lo, hi = bounds(base)
base.data.transform(Matrix.Diagonal(Vector((0.18 / (hi.x - lo.x),) * 3 + (1,))) @ Matrix.Translation(
    Vector((-(lo.x + hi.x) / 2, -(lo.y + hi.y) / 2, -lo.z))))
part("control_base", [base])
part("button", [put("retro_multimeter/retro_multimeter_dial_LOD0", (0.1, None, 0.1), (0, 0, 0), turn=TURN_X[-90],
                    stretch=False, base=True)])
part("switch", [put("vintage_radio_transceiver/vintage_radio_transceiver_morse_key_arm", (None, 0.12, None), (0, 0, 0),
                    turn=TURN_X[90], stretch=False, base=True)])
part("guard", [put("retro_multimeter/retro_multimeter_handle_LOD0", (0.16, None, None), (0, 0, 0), stretch=False,
                   base=True)])
lever = put("drill_press_01/drill_press_01_handle", (None, 0.3, 0.3), (0, 0, 0), stretch=False)
hub = sum((v.co for v in lever.data.vertices), Vector()) / len(lever.data.vertices)
part("lever", [lever], origin=hub)
for name in ("dial", "dialplate", "wiper"):  # tools/cockpit/glass_care.sculta: the axes stay
    piece = greebles.stick(name, Vector(), Vector((0, 0, 1)), Vector((0, 1, 0)), 1.0, FITTING, 0.3)
    piece.name = "piece"  # the root takes the name
    part(name, [piece])

for o in list(bpy.data.objects):
    if o.hide_get() or o.hide_render:
        bpy.data.objects.remove(o)
for o in bpy.data.objects:
    o.select_set(True)
os.makedirs(os.path.dirname(OUT), exist_ok=True)
bpy.ops.export_scene.gltf(filepath=OUT, export_format="GLB", use_selection=True, export_materials="EXPORT",
                          export_image_format="JPEG", export_jpeg_quality=88, export_texcoords=True,
                          export_normals=True, export_tangents=False, export_colors=False, export_animations=False,
                          export_yup=True)
shutil.rmtree(TMP)
print("WROTE", OUT, os.path.getsize(OUT) // 1024, "KB")
