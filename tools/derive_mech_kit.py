"""Spec v2.4 R5/R6: derives the mech's weapon and module kit by kitbashing real
models: UNIT 666's rotary gun and cannon (left out of the chassis by
tools/derive_mech.py; their texture sets are the chassis's, put on by
MechBody) and Poly Haven machinery (tools/fetch_mech_kit.py).
    blender -b --factory-startup --python tools/derive_mech_kit.py
Writes assets/models/mech/mech_kit.glb: one root node per weapon (weapon_<model>)
and module (mod_<model>), the names the slots bind (ContentRegistry.slot_node).
A root's children are named <root>__<role> (MechBody drops the prefix):
Visual (the static parts), Barrels (spinning, origin on the spin axis),
Spike (the stake, origin at its centre), HeatGlow (what glows with the heat), and the
empties Socket_Mount, MuzzlePoint and EffectPoints. Coordinates in comments
and arguments are Godot's (x right, y up, -z forward); a weapon runs from its
root along -Z, a module is centred on its root.
"""
import bpy, bmesh, os, sys, math, zipfile, tempfile
from mathutils import Vector, Matrix

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, "assets", "_source")
OUT = os.path.join(ROOT, "assets", "models", "mech", "mech_kit.glb")
TRIS = 36000  # per weapon or module (test_assets)



def B(x, y, z):
    """Godot coordinates to Blender's (glTF export turns them back)."""
    return Vector((x, -z, y))


def bake(o, m=Matrix.Identity(4)):
    o.data = o.data.copy()
    o.data.transform(m @ o.matrix_world)
    o.parent = None
    o.matrix_world = Matrix.Identity(4)


bpy.ops.wm.read_factory_settings(use_empty=True)
import greebles  # noqa: E402  its models go into the emptied file
S = {}  # source key -> mesh object (hidden; never exported)


def load_ph(pid):
    folder = os.path.join(SRC, "ph_" + pid)
    gltf = next(f for f in os.listdir(folder) if f.endswith(".gltf"))
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=os.path.join(folder, gltf))
    new = [o for o in bpy.data.objects if o not in before]
    for o in new:
        if o.type == "MESH":
            bake(o)
            S["%s/%s" % (pid, o.name)] = o
    for o in new:
        if o.type != "MESH":
            bpy.data.objects.remove(o)


for pid in ("old_military_compressor", "portable_generator", "power_box_01", "ammo_box", "security_camera_01",
            "portable_searchlight", "overhead_crane", "propane_torch_02", "modular_airduct_circular_01",
            "modular_industrial_pipes_01", "exterior_aircon_unit", "small_lpg_tank", "utility_box_01"):
    load_ph(pid)

TMP = tempfile.mkdtemp()
zipfile.ZipFile(os.path.join(SRC, "oga_unit666", "unit666_low.zip")).extractall(TMP)
before = set(bpy.data.objects)
bpy.ops.import_scene.fbx(filepath=os.path.join(TMP, "UNIT_666", "Mech_low.fbx"))
X = Matrix.Scale(3.0, 4) @ Matrix.Rotation(math.pi, 4, "Z")  # as tools/derive_mech.py: facing Godot -Z
for o in [o for o in bpy.data.objects if o not in before]:
    if o.type == "MESH":
        bake(o, X)
        S["u666/" + o.name.replace("_low", "")] = o
for o in [o for o in bpy.data.objects if o not in before and o.type != "MESH"]:
    bpy.data.objects.remove(o)
for m in list(bpy.data.materials):  # UNIT 666's two texture sets, by the chassis's names
    if m.name.startswith("Mech_"):
        m.name = "unit_attach" if "Attach" in m.name else "unit_body"
        m.use_nodes = False
for o in S.values():
    o.hide_render = True
    o.hide_set(True)

PAINT = {n: bpy.data.materials.new(n) for n in ("hull", "dark", "accent", "pipe")}  # MechBody's paints and steel (names only)
DUCT = "modular_airduct_circular_01/modular_airduct_circular_"
PIPE = "modular_industrial_pipes_01/modular_industrial_pipes_01_"
U_ROTARY = ["Parts_002", "Parts_003", "Parts_004"]
U_SPIN = ["Parts_005", "Parts_005.001", "Parts_005.002", "Parts_006", "Parts_007"]
U_TIPS = ["Parts_008", "Parts_008.001", "Parts_008.002"]


def copies(keys):
    out = []
    for k in keys:
        s = S[k if "/" in k else "u666/" + k]
        o = s.copy()
        o.data = s.data.copy()
        o.hide_render = False
        bpy.context.scene.collection.objects.link(o)
        o.hide_set(False)
        out.append(o)
    return out


def join(objs, name):
    if len(objs) > 1:
        with bpy.context.temp_override(active_object=objs[0], selected_editable_objects=objs):
            bpy.ops.object.join()
    objs[0].name = objs[0].data.name = name
    return objs[0]


def bounds(objs):
    lo = Vector((1e9,) * 3)
    hi = Vector((-1e9,) * 3)
    for o in objs:
        for v in o.data.vertices:
            lo = Vector(map(min, lo, v.co))
            hi = Vector(map(max, hi, v.co))
    return lo, hi


def tris(o):
    return sum(len(p.vertices) - 2 for p in o.data.polygons)


def decimate(o, budget):
    n = tris(o)
    if n > budget:
        mod = o.modifiers.new("dec", "DECIMATE")
        mod.ratio = budget / n
        with bpy.context.temp_override(object=o, active_object=o):
            bpy.ops.object.modifier_apply(modifier=mod.name)


def bash(roles, fwd=(0, 1, 0), up=(0, 0, 1), at=(0, 0, 0), size=(None, None, None), stretch=False, roll=0.0,
         mirror=False, budget=4000, mat="hull"):
    """Copies of each role's source parts turned so `fwd` (a source axis)
    points along Godot -Z and `up` along +Y, rolled about the forward axis,
    scaled together so their bounds fit `size` (Godot; None leaves an axis
    free; `stretch` fits each given axis), mirrored in x, centred on `at`,
    decimated to `budget` triangles each and wearing `mat` (one of the mech's
    paints: hull, dark, accent; pipe: the pipes' own steel; None keeps
    UNIT 666's sets). -> {role: object}"""
    f = Vector(fwd).normalized()
    u = Vector(up).normalized()
    r = f.cross(u)
    turn = Matrix.Rotation(math.radians(roll), 4, "Y") @ Matrix((r, f, u)).to_4x4()
    objs = {role: join(copies(keys), "tmp") for role, keys in roles.items()}
    for o in objs.values():
        o.data.transform(turn)
    lo, hi = bounds(objs.values())
    ext = hi - lo
    want = Vector((size[0] or 0, size[2] or 0, size[1] or 0))  # Godot (x, y, z) -> Blender (x, z, y)
    ratios = [want[i] / ext[i] for i in range(3) if want[i] > 0 and ext[i] > 1e-6]
    k = min(ratios) if ratios else 1.0
    sc = Vector([want[i] / ext[i] if stretch and want[i] > 0 and ext[i] > 1e-6 else k for i in range(3)])
    if mirror:
        sc.x = -sc.x
    m = Matrix.Translation(B(*at)) @ Matrix.Diagonal(sc.to_4d()) @ Matrix.Translation(-(lo + hi) / 2)
    for o in objs.values():
        o.data.transform(m)
        if mirror:
            o.data.flip_normals()
        o.data.update()
        decimate(o, budget)
        if mat:
            o.data.materials.clear()
            o.data.materials.append(PAINT[mat])
    return objs


def gbox(o):
    """o's bounds in Godot coordinates: (lo, hi)."""
    lo, hi = bounds([o])
    return Vector((lo.x, lo.z, -hi.y)), Vector((hi.x, hi.z, -lo.y))


def heated(o, how):
    """Writes how hot each corner of o gets, how(position) from 0 to 1 as hot
    as the gun, into its second UV set (armor_plate.gdshader's heat)."""
    layer = o.data.uv_layers.new(name="heat")
    for loop in o.data.loops:
        layer.data[loop.index].uv = (how(o.data.vertices[loop.vertex_index].co), 0.0)


def pipe_slice(name, near=0.0, far=9.0, how=lambda r, d: 0.0):
    """Adds the source piece pipe/<name>: what lies `near` to `far` metres from
    a pipe's end, its twelve sides made round, heated by how(radius, depth)."""
    o = S[PIPE + "pipe01"].copy()
    o.data = o.data.copy()
    bpy.context.scene.collection.objects.link(o)
    lo, hi = bounds([o])
    o.data.transform(Matrix.Translation((-(lo.x + hi.x) / 2, -(lo.y + hi.y) / 2, -hi.z)))
    bm = bmesh.new()
    bm.from_mesh(o.data)
    for z, way in ((-far, 1), (-near, -1)):
        bmesh.ops.bisect_plane(bm, geom=bm.verts[:] + bm.edges[:] + bm.faces[:], plane_co=(0, 0, z), plane_no=(0, 0, way), clear_inner=True)
    off = lambda v: (math.degrees(math.atan2(v.co.y, v.co.x)) % 30.0) - 15.0  # noqa: E731  from the middle of its side
    corner = lambda v: abs(off(v)) > 14.0 and not 0.07 < v.co.xy.length < 0.095  # noqa: E731  no bolt
    sides = [e for e in bm.edges if all(corner(v) for v in e.verts) and e.verts[0].co.xy.angle(e.verts[1].co.xy) > 0.4]
    new = bmesh.ops.subdivide_edges(bm, edges=sides, cuts=2)
    for v in {g for g in new["geom_inner"] if isinstance(g, bmesh.types.BMVert)}:
        v.co.xy *= math.cos(math.radians(off(v))) / math.cos(math.radians(15.0))
    bm.to_mesh(o.data)
    bm.free()
    if o.data.has_custom_normals:
        with bpy.context.temp_override(object=o, active_object=o, mesh=o.data):
            bpy.ops.mesh.customdata_custom_splitnormals_clear()
    o.data.use_auto_smooth = True
    o.data.auto_smooth_angle = math.radians(35.0)
    for p in o.data.polygons:
        p.use_smooth = True
    heated(o, lambda p: how(p.xy.length, -p.z))
    S["pipe/" + name] = o


def section(o, z):
    """What o is like across at Godot z: (x, y) of its middle, its width."""
    cut = []
    for e in o.data.edges:
        a, b = (o.data.vertices[i].co for i in e.vertices)
        if min(-a.y, -b.y) <= z <= max(-a.y, -b.y) and a.y != b.y:
            cut.append(a.lerp(b, (-z - a.y) / (b.y - a.y)))
    x0, x1 = min(p.x for p in cut), max(p.x for p in cut)
    y0, y1 = min(p.z for p in cut), max(p.z for p in cut)
    return (x0 + x1) / 2, (y0 + y1) / 2, max(x1 - x0, y1 - y0)


def ring(o, back=-0.03, grow=1.75, long=1.5, head=0.6):
    """A heavy muzzle ring round o, `back` metres behind its front, `grow`
    times as wide as o is `head` metres behind it (past 1.78 the flanges' necks
    would no longer sit on the barrel) and `long` times its own radius: two
    flanges bolted together over the barrel's hottest metal, which glows
    between them."""
    z = gbox(o)[0].z + back
    x, y, w = section(o, z + head)
    r = w * grow / 2
    print("RING %.2f m wide on a barrel of %.2f, %.2f long" % (2 * r, w, long * r))
    one, gap = 0.31 * long * r, 0.38 * long * r
    parts = [("flange", way, x, y, at, 2 * r, one) for way, at in ((-1, z + one / 2), (1, z + 1.5 * one + gap))]
    parts.append(("core", 1, x, y, z + one + gap / 2, 1.56 * r, gap * 1.1))
    for i in range(8):
        a = math.radians(45.0 * i)
        parts.append(("stud", 1, x + 0.8 * r * math.cos(a), y + 0.8 * r * math.sin(a), z + one + gap / 2, 0.11 * r, gap * 1.1))
    return join([bash({"p": ["pipe/" + n]}, fwd=(0, 0, way), up=(0, 1, 0), at=(px, py, pz), size=(wide, wide, deep), stretch=True,
                      budget=60 if n == "stud" else 4000, mat="pipe")["p"] for n, way, px, py, pz, wide, deep in parts], "tmp")


pipe_slice("jacket")
# A barrel is hot towards its muzzle, a flange at the inner edge of its face.
pipe_slice("barrel", how=lambda r, d: 0.25 * max(1.0 - d / 0.45, 0.0))
pipe_slice("flange", 0.0, 0.042, lambda r, d: (0.52 - 0.42 * min(max(r - 0.06, 0.0) / 0.04, 1.0)) * (1.0 - 0.6 * d / 0.042))
pipe_slice("core", 0.3, 0.4, lambda r, d: 1.0)
pipe_slice("stud", 0.3, 0.4, lambda r, d: 0.3)


def front(o):
    lo, hi = gbox(o)
    return ((lo.x + hi.x) / 2, (lo.y + hi.y) / 2, lo.z)


ITEMS = {}


def item(name, visual, barrels=None, glow=None, spike=None, muzzle=None, effects=None):  # noqa: C901
    """One kit root: the joined static parts, the optional spinner, stake and
    glow, and the empties. `muzzle` defaults to the front of the parts."""
    root = bpy.data.objects.new(name, None)
    bpy.context.scene.collection.objects.link(root)
    parts = [o for o in visual if o is not None]
    vis = join(parts, name + "__Visual")
    if name.startswith("weapon_"):  # what the pilot sees of it: its sides and its top, short of the muzzle ring
        vis = join([vis] + greebles.along(vis, muzzle[2] + 2.3 if muzzle else None, PAINT), name + "__Visual")
    vis.parent = root
    lo, hi = bounds([vis] + [o for o in ([barrels, spike] if barrels or spike else []) if o])
    spinner = None
    if barrels is not None:
        blo, bhi = bounds([barrels])
        axis = Vector(((blo.x + bhi.x) / 2, 0.0, (blo.z + bhi.z) / 2))
        barrels.name = barrels.data.name = name + "__Barrels"
        barrels.data.transform(Matrix.Translation(-axis))
        barrels.location = axis
        barrels.parent = root
        spinner = barrels
    if glow is not None:
        glow.name = glow.data.name = name + "__HeatGlow"
        if spinner is not None:
            glow.data.transform(Matrix.Translation(-spinner.location))
            glow.parent = spinner
        else:
            glow.parent = root
    if spike is not None:
        slo, shi = bounds([spike])
        c = (slo + shi) / 2
        spike.name = spike.data.name = name + "__Spike"
        spike.data.transform(Matrix.Translation(-c))
        spike.location = c
        spike.parent = root
    front = Vector(((lo.x + hi.x) / 2, hi.y, (lo.z + hi.z) / 2))
    for role, at in (("Socket_Mount", Vector()), ("MuzzlePoint", B(*muzzle) if muzzle else front),
                     ("EffectPoints", B(*effects) if effects else (lo + hi) / 2)):
        e = bpy.data.objects.new(name + "__" + role, None)
        bpy.context.scene.collection.objects.link(e)
        e.location = at
        e.parent = root
    ITEMS[name] = root
    n = sum(tris(o) for o in root.children_recursive if o.type == "MESH")
    print("ITEM", name, n, "tris")
    assert n <= TRIS, name


# --- weapons (forearm, along -Z from the elbow mount) ------------------------------------------------
# UNIT 666's guns keep their texture sets (mat=None); the Poly Haven machinery
# wears the mech's paints.
U = None

g = bash({"body": U_ROTARY, "spin": U_SPIN + U_TIPS, "glow": U_TIPS}, at=(0, 0, -5.0), size=(None, None, 11.0), budget=6000, mat=U)
tip, end = gbox(g["glow"])
heated(g["glow"], lambda p: 1.0 - 0.8 * (-p.y - tip.z) / (end.z - tip.z))
item("weapon_rotary", [g["body"]], barrels=g["spin"], glow=g["glow"])


def cannon(length, at_z):
    g = bash({"body": ["Parts_022"], "barrel": ["Parts_021"]}, at=(0, 0, at_z), size=(None, None, length), mat=U)
    return g["body"], g["barrel"]


body, barrel = cannon(15.5, -7.6)
lo, hi = gbox(body)
scope = bash({"s": ["portable_searchlight/portable_searchlight"]}, fwd=(0, -1, 0), at=(0, hi.y + 0.7, -4.0), size=(None, None, 2.4), mat="dark")["s"]
item("weapon_marksman", [body, barrel, scope], glow=ring(barrel), muzzle=front(barrel))

body, barrel = cannon(12.5, -6.4)
lo, hi = gbox(body)
mag = bash({"m": ["ammo_box/ammo_box", "ammo_box/ammo_box_latch"]}, at=(0, lo.y - 0.9, -3.6), size=(None, 2.2, None), mat="accent")["m"]
rail = bash({"r": [PIPE + "pipe02"]}, fwd=(0, 0, 1), up=(0, 1, 0), at=(0, hi.y + 0.3, -5.0), size=(0.5, 0.5, 6.0), stretch=True, mat="pipe")["r"]
item("weapon_burst_rifle", [body, barrel, mag, rail], glow=ring(barrel), muzzle=front(barrel))


def receiver(length, at_z):
    return bash({"body": ["Parts_022"]}, at=(0, 0, at_z), size=(None, None, length), mat=U)["body"]


body = receiver(6.0, -2.6)
lo, hi = gbox(body)
by = (lo.y + hi.y) / 2
barrel = bash({"b": ["pipe/barrel"]}, fwd=(0, 0, 1), up=(0, 1, 0), at=(0, by, -9.0), size=(1.2, 1.2, 7.4), stretch=True, mat="pipe")["b"]
jacket = bash({"j": ["pipe/jacket"]}, fwd=(0, 0, 1), up=(0, 1, 0), at=(0, by, -7.2), size=(2.5, 2.5, 3.4), stretch=True, mat="pipe")["j"]
ammo = bash({"a": ["ammo_box/ammo_box"]}, at=(hi.x + 0.6, by - 0.6, -2.4), size=(None, 2.6, None), mat="accent")["a"]
item("weapon_autocannon", [body, barrel, jacket, ammo], glow=ring(barrel), muzzle=front(barrel))

body = receiver(7.0, -3.0)
lo, hi = gbox(body)
by = (lo.y + hi.y) / 2
b1 = bash({"b": ["pipe/barrel"]}, fwd=(0, 0, 1), up=(0, 1, 0), at=(-0.6, by, -10.2), size=(1.1, 1.1, 8.4), stretch=True, mat="pipe")["b"]
b2 = bash({"b": ["pipe/barrel"]}, fwd=(0, 0, 1), up=(0, 1, 0), at=(0.6, by, -10.2), size=(1.1, 1.1, 8.4), stretch=True, mat="pipe")["b"]
jacket = bash({"j": ["pipe/jacket"]}, fwd=(0, 0, 1), up=(0, 1, 0), at=(0, by, -8.0), size=(3.6, 2.5, 3.2), stretch=True, mat="pipe")["j"]
ammo = bash({"a": ["ammo_box/ammo_box"]}, at=(hi.x + 0.7, by - 0.6, -2.6), size=(None, 3.0, None), mat="accent")["a"]
rings = [ring(b1), ring(b2)]
both = join([b1, b2], "tmp")
item("weapon_heavy_autocannon", [body, both, jacket, ammo], glow=join(rings, "tmp"), muzzle=front(both))

body = receiver(5.6, -2.4)
lo, hi = gbox(body)
by = (lo.y + hi.y) / 2
b1 = bash({"b": ["pipe/barrel"]}, fwd=(0, 0, 1), up=(0, 1, 0), at=(-0.7, by, -7.8), size=(1.3, 1.3, 6.2), stretch=True, mat="pipe")["b"]
b2 = bash({"b": ["pipe/barrel"]}, fwd=(0, 0, 1), up=(0, 1, 0), at=(0.7, by, -7.8), size=(1.3, 1.3, 6.2), stretch=True, mat="pipe")["b"]
guard = bash({"g": ["power_box_01/power_box_01_box"]}, fwd=(0, 0, 1), up=(0, -1, 0), at=(0, by + 1.1, -7.4), size=(3.0, 0.5, 4.4), stretch=True, mat="hull")["g"]
rings = [ring(b1), ring(b2)]
both = join([b1, b2], "tmp")
item("weapon_shotgun", [body, both, guard], glow=join(rings, "tmp"), muzzle=front(both))

core = bash({"c": ["Parts_021"]}, at=(0, 0, -9.0), size=(None, None, 14.0), mat=U)["c"]
lo, hi = gbox(core)
cy = (lo.y + hi.y) / 2
rails = bash({"r": ["overhead_crane/overhead_crane_rails"]}, fwd=(1, 0, 0), at=(0, cy, -8.4), size=(2.4, 0.8, 15.2), stretch=True, mat="dark")["r"]
cap = bash({"c": ["power_box_01/power_box_01_box"]}, fwd=(0, 0, 1), up=(0, -1, 0), at=(0, hi.y + 0.5, -2.6), size=(2.6, 1.0, 4.4), stretch=True, mat="hull")["c"]
coils = [ring(core, back=b, grow=1.5, long=1.1) for b in (0.8, 4.8, 8.8)]
item("weapon_gauss", [core, rails, cap], glow=join(coils, "tmp"), muzzle=front(core))

body = receiver(5.2, -2.2)
lo, hi = gbox(body)
by = (lo.y + hi.y) / 2
barrel = bash({"b": ["pipe/barrel"]}, fwd=(0, 0, 1), up=(0, 1, 0), at=(0, by, -7.0), size=(2.8, 2.8, 4.6), stretch=True, mat="pipe")["b"]
coils = [ring(barrel, back=b, grow=g, long=1.1) for b, g in ((-0.03, 1.68), (1.9, 1.5))]
spike = bash({"s": ["Parts_021"]}, at=(0, -1.9, -6.0), size=(None, None, 5.0), mat=U)["s"]
item("weapon_plasma", [body, barrel], glow=join(coils, "tmp"), spike=spike, muzzle=front(barrel))

body = receiver(6.0, -2.6)
lo, hi = gbox(body)
by = (lo.y + hi.y) / 2
barrel = bash({"b": ["pipe/barrel"]}, fwd=(0, 0, 1), up=(0, 1, 0), at=(0, by + 0.5, -8.8), size=(2.8, 2.8, 6.2), stretch=True, mat="pipe")["b"]
item("weapon_hand_cannon", [body, barrel], glow=ring(barrel, grow=1.68, long=1.1), muzzle=front(barrel))

body = receiver(5.6, -2.4)
lo, hi = gbox(body)
by = (lo.y + hi.y) / 2
drum = bash({"d": ["small_lpg_tank/small_lpg_tank"]}, fwd=(1, 0, 0), at=(0, lo.y - 1.0, -5.0), size=(2.6, 2.4, None), mat="accent")["d"]
barrel = bash({"b": ["pipe/barrel"]}, fwd=(0, 0, 1), up=(0, 1, 0), at=(0, by + 0.5, -8.75), size=(2.5, 2.5, 5.9), stretch=True, mat="pipe")["b"]
item("weapon_grenade_launcher", [body, drum, barrel], glow=ring(barrel, grow=1.68, long=1.1), muzzle=front(barrel))

t1 = bash({"t": ["small_lpg_tank/small_lpg_tank"]}, fwd=(0, 0, 1), up=(0, -1, 0), at=(-1.0, 0, -3.0), size=(None, None, 5.2), mat="accent")["t"]
t2 = bash({"t": ["small_lpg_tank/small_lpg_tank"]}, fwd=(0, 0, 1), up=(0, -1, 0), at=(1.0, 0, -3.0), size=(None, None, 5.2), mat="accent")["t"]
hose = bash({"h": ["pipe/barrel"]}, fwd=(0, 0, 1), up=(0, 1, 0), at=(0, 1.1, -7.9), size=(1.4, 1.4, 7.4), stretch=True, mat="pipe")["h"]
pilot = bash({"n": ["propane_torch_02/propane_torch_02"]}, fwd=(0, 0, 1), up=(0, -1, 0), at=(0, 2.2, -10.0), size=(None, None, 3.4), mat="dark")["n"]
item("weapon_flamethrower", [t1, t2, hose, pilot], glow=ring(hose), muzzle=front(hose))

tank = bash({"t": ["small_lpg_tank/small_lpg_tank"]}, fwd=(0, 0, 1), up=(0, -1, 0), at=(0, -0.6, -2.8), size=(None, None, 5.0), mat="accent")["t"]
valve = bash({"v": [PIPE + "pipe08"]}, at=(0, 1.4, -4.4), size=(None, 1.8, None), mat="dark")["v"]
hose = bash({"h": ["pipe/barrel"]}, fwd=(0, 0, 1), up=(0, 1, 0), at=(0, 1.0, -8.0), size=(1.2, 1.2, 6.8), stretch=True, mat="pipe")["h"]
item("weapon_acid_sprayer", [tank, valve, hose], glow=ring(hose), muzzle=front(hose))

body = receiver(7.4, -3.2)
lo, hi = gbox(body)
by = (lo.y + hi.y) / 2
barrel = bash({"b": ["pipe/barrel"]}, fwd=(0, 0, 1), up=(0, 1, 0), at=(0, by, -11.0), size=(3.5, 3.5, 8.6), stretch=True, mat="pipe")["b"]
inner = bash({"i": ["Parts_021"]}, at=(0, by, -11.0), size=(None, None, 8.0), mat=U)["i"]
item("weapon_siege_cannon", [body, barrel, inner], glow=ring(barrel, grow=1.68, long=1.35), muzzle=front(barrel))

# --- modules (centred on their MechBody spot) -----------------------------------------------------------

a1 = bash({"a": ["exterior_aircon_unit/exterior_aircon_unit_rusted"]}, at=(-1.25, 0.3, 0), size=(2.4, 4.4, None), budget=4500, mat="dark")["a"]
a2 = bash({"a": ["exterior_aircon_unit/exterior_aircon_unit_rusted"]}, at=(1.25, 0.3, 0), size=(2.4, 4.4, None), budget=4500, mat="dark")["a"]
item("mod_back_heat_sinks", [a1, a2])

parts, glows = [], []
for x in (-1.5, 1.5):
    parts.append(bash({"t": ["small_lpg_tank/small_lpg_tank"]}, at=(x, 0.6, 0), size=(None, 3.6, None), budget=3500, mat="hull")["t"])
    fan = bash({"f": [DUCT + "fan"]}, fwd=(0, 0, 1), up=(0, 1, 0), at=(x, -1.9, 0), size=(2.2, None, 2.2), budget=2000, mat="dark")["f"]
    parts.append(fan)
    glows.append(bash({"g": ["pipe/flange"]}, at=(x, -2.5, 0), size=(1.8, 0.5, 1.8), stretch=True, budget=600, mat="pipe")["g"])
item("mod_back_jump_pack", parts, glow=join(glows, "tmp"))

dome = bash({"d": ["Body_003"]}, at=(0, -0.4, 0), size=(3.8, None, None), mat=U)["d"]
lo, hi = gbox(dome)
rings = [bash({"g": ["pipe/flange"]}, at=(0, hi.y + 0.3 + 0.5 * i, 0), size=(2.8 - 0.7 * i, 0.4, 2.8 - 0.7 * i), stretch=True, budget=600, mat="pipe")["g"] for i in range(3)]
item("mod_back_shield_gen", [dome], glow=join(rings, "tmp"))

cam = bash({"c": ["security_camera_01/security_camera_01"]}, fwd=(0, -1, 0), at=(0, 1.0, 0), size=(None, None, 3.4), budget=6000, mat="hull")["c"]
item("mod_head_radar", [cam])

light = bash({"l": ["portable_searchlight/portable_searchlight"]}, fwd=(0, -1, 0), at=(0, 1.3, 0), size=(None, 2.7, None), budget=6000, mat="dark")["l"]
item("mod_head_visor", [light])

comp = bash({"c": ["old_military_compressor/old_military_compressor"]}, fwd=(1, 0, 0), at=(0, 0, 0), size=(5.8, None, None), budget=9000, mat="dark")["c"]
item("mod_legs_heavy_tread", [comp])

parts = []
for x in (-1.3, 1.3):
    parts.append(bash({"f": [DUCT[:-9] + "rectangular_vent_fan"]}, at=(x, 0, 0), size=(1.9, 3.2, None), budget=3000, mat="dark")["f"])
    parts.append(bash({"d": [DUCT[:-9] + "rectangular_converter"]}, at=(x, 0, -0.9), size=(1.9, 3.2, None), mat="hull")["d"])
item("mod_legs_sprinter", parts)

box = bash({"b": ["utility_box_01/utility_box_01_box"]}, fwd=(0, 0, 1), up=(0, -1, 0), at=(0, 0, 0.3), size=(3.0, 2.4, 3.8), stretch=True, mat="hull")["b"]
tubes = [bash({"t": [DUCT + "single"]}, at=(-0.9 + 0.9 * (i % 3), -0.5 + 1.0 * (i // 3), -1.9), size=(0.8, 0.8, 1.0), stretch=True, budget=500, mat="dark")["t"] for i in range(6)]
item("mod_shoulder_missile_pod", [box] + tubes)

pb = bash({"b": ["power_box_01/power_box_01_box"]}, fwd=(0, 0, 1), up=(0, -1, 0), at=(0, -0.6, 0), size=(2.4, 1.6, 2.8), stretch=True, mat="hull")["b"]
mast = bash({"m": [PIPE + "pipe02"]}, at=(0, 1.2, 0), size=(0.5, 2.6, 0.5), stretch=True, mat="pipe")["m"]
coils = [bash({"g": ["pipe/flange"]}, at=(0, 0.6 + 0.65 * i, 0), size=(2.0 - 0.4 * i, 0.35, 2.0 - 0.4 * i), stretch=True, budget=600, mat="pipe")["g"] for i in range(4)]
item("mod_shoulder_tesla", [pb, mast], glow=join(coils, "tmp"))

p1 = bash({"p": ["Parts_023"]}, fwd=(0, 0, 1), up=(0, -1, 0), at=(-1.6, 0, 0), size=(3.2, 3.6, 1.5), stretch=True, mat=U)["p"]
p2 = bash({"p": ["Parts_023"]}, fwd=(0, 0, 1), up=(0, -1, 0), at=(1.6, 0, 0), size=(3.2, 3.6, 1.5), stretch=True, mirror=True, mat=U)["p"]
item("mod_torso_armor", [p1, p2])

gen = bash({"g": ["portable_generator/portable_generator"]}, fwd=(1, 0, 0), at=(0, 0, 0), size=(4.6, None, None), budget=6000, mat="hull")["g"]
lo, hi = gbox(gen)
core = bash({"c": ["pipe/flange"]}, at=(0, hi.y + 0.2, 0), size=(1.6, 0.5, 1.6), stretch=True, budget=600, mat="pipe")["c"]
item("mod_torso_reactor", [gen], glow=core)

box = bash({"b": ["ammo_box/ammo_box", "ammo_box/ammo_box_handle", "ammo_box/ammo_box_latch"]}, fwd=(1, 0, 0), at=(0, 0, 0), size=(None, 2.4, None), budget=4000, mat="accent")["b"]
item("mod_utility_pod", [box])

# --- export ------------------------------------------------------------------------------------------------

for o in S.values():
    bpy.data.objects.remove(o)
for o in bpy.data.objects:
    o.select_set(True)
os.makedirs(os.path.dirname(OUT), exist_ok=True)
bpy.ops.export_scene.gltf(filepath=OUT, export_format="GLB", use_selection=True, export_materials="EXPORT",
                          export_texcoords=True, export_normals=True, export_tangents=False,
                          export_colors=False, export_animations=False, export_yup=True)
print("WROTE", OUT, os.path.getsize(OUT) // 1024, "KB")
