"""Spec v2.4 R5/R6: derives the mech's weapon and module kit by kitbashing real
models: UNIT 666's rotary gun and cannon (left out of the chassis by
tools/derive_mech.py; their texture sets are the chassis's, put on by
MechBody) and Poly Haven machinery (tools/fetch_mech_kit.py).
    blender -b --factory-startup --python tools/derive_mech_kit.py
Writes assets/models/mech/mech_kit.glb: one root node per weapon (weapon_<model>)
and module (mod_<model>), the names the slots bind (ContentRegistry.slot_node).
A root's children are named <root>__<role> (MechBody drops the prefix):
Visual (the static parts), Barrels (spinning, origin on the spin axis),
Spike (the stake, origin at its centre), HeatGlow (material "glow"), and the
empties Socket_Mount, MuzzlePoint and EffectPoints. Coordinates in comments
and arguments are Godot's (x right, y up, -z forward); a weapon runs from its
root along -Z, a module is centred on its root.
"""
import bpy, os, math, zipfile, tempfile
from mathutils import Vector, Matrix

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, "assets", "_source")
OUT = os.path.join(ROOT, "assets", "models", "mech", "mech_kit.glb")
TRIS = 15000  # per weapon or module (test_assets)



def B(x, y, z):
    """Godot coordinates to Blender's (glTF export turns them back)."""
    return Vector((x, -z, y))


def bake(o, m=Matrix.Identity(4)):
    o.data = o.data.copy()
    o.data.transform(m @ o.matrix_world)
    o.parent = None
    o.matrix_world = Matrix.Identity(4)


bpy.ops.wm.read_factory_settings(use_empty=True)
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

GLOW = bpy.data.materials.new("glow")
GLOW.diffuse_color = (1.0, 0.55, 0.15, 1.0)
PAINT = {n: bpy.data.materials.new(n) for n in ("hull", "dark", "accent")}  # MechBody's paints (names only)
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
    paints: hull, dark, accent; None keeps UNIT 666's sets). -> {role: object}"""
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


def sleeve(o, back=0.5, grow=1.3, depth=0.7, kind="single"):
    """A duct ring round o's front end, `back` metres behind it (the heat glow)."""
    lo, hi = gbox(o)
    w, h = (hi.x - lo.x) * grow, (hi.y - lo.y) * grow
    return bash({"glow": [DUCT + kind]}, at=((lo.x + hi.x) / 2, (lo.y + hi.y) / 2, lo.z + back), size=(w, h, depth),
                stretch=True, budget=600, mat=None)["glow"]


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
        glow.data.materials.clear()
        glow.data.materials.append(GLOW)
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
item("weapon_rotary", [g["body"]], barrels=g["spin"], glow=g["glow"])


def cannon(length, at_z):
    g = bash({"body": ["Parts_022"], "barrel": ["Parts_021"]}, at=(0, 0, at_z), size=(None, None, length), mat=U)
    return g["body"], g["barrel"]


body, barrel = cannon(15.5, -7.6)
lo, hi = gbox(body)
scope = bash({"s": ["portable_searchlight/portable_searchlight"]}, fwd=(0, -1, 0), at=(0, hi.y + 0.7, -4.0), size=(None, None, 2.4), mat="dark")["s"]
item("weapon_marksman", [body, barrel, scope], glow=sleeve(barrel, back=1.2), muzzle=front(barrel))

body, barrel = cannon(12.5, -6.4)
lo, hi = gbox(body)
mag = bash({"m": ["ammo_box/ammo_box", "ammo_box/ammo_box_latch"]}, at=(0, lo.y - 0.9, -3.6), size=(None, 2.2, None), mat="accent")["m"]
rail = bash({"r": [PIPE + "pipe02"]}, fwd=(0, 0, 1), up=(0, 1, 0), at=(0, hi.y + 0.3, -5.0), size=(0.5, 0.5, 6.0), stretch=True, mat="dark")["r"]
item("weapon_burst_rifle", [body, barrel, mag, rail], glow=sleeve(barrel, back=0.9), muzzle=front(barrel))


def receiver(length, at_z):
    return bash({"body": ["Parts_022"]}, at=(0, 0, at_z), size=(None, None, length), mat=U)["body"]


body = receiver(6.0, -2.6)
lo, hi = gbox(body)
by = (lo.y + hi.y) / 2
barrel = bash({"b": [PIPE + "pipe02"]}, fwd=(0, 0, 1), up=(0, 1, 0), at=(0, by, -9.0), size=(1.2, 1.2, 7.4), stretch=True, mat="dark")["b"]
jacket = bash({"j": [DUCT + "double"]}, at=(0, by, -7.2), size=(2.0, 2.0, 3.2), stretch=True, mat="hull")["j"]
ammo = bash({"a": ["ammo_box/ammo_box"]}, at=(hi.x + 0.6, by - 0.6, -2.4), size=(None, 2.6, None), mat="accent")["a"]
item("weapon_autocannon", [body, barrel, jacket, ammo], glow=sleeve(barrel, back=0.6), muzzle=front(barrel))

body = receiver(7.0, -3.0)
lo, hi = gbox(body)
by = (lo.y + hi.y) / 2
b1 = bash({"b": [PIPE + "pipe02"]}, fwd=(0, 0, 1), up=(0, 1, 0), at=(-0.6, by, -10.2), size=(1.1, 1.1, 8.4), stretch=True, mat="dark")["b"]
b2 = bash({"b": [PIPE + "pipe02"]}, fwd=(0, 0, 1), up=(0, 1, 0), at=(0.6, by, -10.2), size=(1.1, 1.1, 8.4), stretch=True, mat="dark")["b"]
jacket = bash({"j": [DUCT + "double"]}, at=(0, by, -8.0), size=(3.0, 2.0, 3.0), stretch=True, mat="hull")["j"]
ammo = bash({"a": ["ammo_box/ammo_box"]}, at=(hi.x + 0.7, by - 0.6, -2.6), size=(None, 3.0, None), mat="accent")["a"]
both = join([b1, b2], "tmp")
item("weapon_heavy_autocannon", [body, both, jacket, ammo], glow=sleeve(both, back=0.6, grow=1.15), muzzle=front(both))

body = receiver(5.6, -2.4)
lo, hi = gbox(body)
by = (lo.y + hi.y) / 2
b1 = bash({"b": [PIPE + "pipe02"]}, fwd=(0, 0, 1), up=(0, 1, 0), at=(-0.7, by, -7.8), size=(1.3, 1.3, 6.2), stretch=True, mat="dark")["b"]
b2 = bash({"b": [PIPE + "pipe02"]}, fwd=(0, 0, 1), up=(0, 1, 0), at=(0.7, by, -7.8), size=(1.3, 1.3, 6.2), stretch=True, mat="dark")["b"]
guard = bash({"g": ["power_box_01/power_box_01_box"]}, fwd=(0, 0, 1), up=(0, -1, 0), at=(0, by + 1.1, -7.4), size=(3.0, 0.5, 4.4), stretch=True, mat="hull")["g"]
both = join([b1, b2], "tmp")
item("weapon_shotgun", [body, both, guard], glow=sleeve(both, back=0.5, grow=1.15), muzzle=front(both))

core = bash({"c": ["Parts_021"]}, at=(0, 0, -9.0), size=(None, None, 14.0), mat=U)["c"]
lo, hi = gbox(core)
cy = (lo.y + hi.y) / 2
rails = bash({"r": ["overhead_crane/overhead_crane_rails"]}, fwd=(1, 0, 0), at=(0, cy, -8.4), size=(2.4, 0.8, 15.2), stretch=True, mat="dark")["r"]
cap = bash({"c": ["power_box_01/power_box_01_box"]}, fwd=(0, 0, 1), up=(0, -1, 0), at=(0, hi.y + 0.5, -2.6), size=(2.6, 1.0, 4.4), stretch=True, mat="hull")["c"]
rings = [bash({"g": [DUCT + "single"]}, at=(0, cy, z), size=(1.9, 1.9, 0.6), stretch=True, budget=600, mat=None)["g"] for z in (-6.0, -10.0, -14.0)]
item("weapon_gauss", [core, rails, cap], glow=join(rings, "tmp"), muzzle=front(core))

body = receiver(5.2, -2.2)
lo, hi = gbox(body)
by = (lo.y + hi.y) / 2
barrel = bash({"b": [DUCT + "triple"]}, at=(0, by, -7.0), size=(2.0, 2.0, 4.6), stretch=True, mat="dark")["b"]
rings = [sleeve(barrel, back=b, grow=1.2, depth=0.6) for b in (0.6, 2.2)]
spike = bash({"s": ["Parts_021"]}, at=(0, -1.9, -6.0), size=(None, None, 5.0), mat=U)["s"]
item("weapon_plasma", [body, barrel], glow=join(rings, "tmp"), spike=spike, muzzle=front(barrel))

body = receiver(6.0, -2.6)
lo, hi = gbox(body)
by = (lo.y + hi.y) / 2
barrel = bash({"b": [DUCT + "double"]}, at=(0, by, -7.9), size=(2.4, 2.4, 4.4), stretch=True, mat="dark")["b"]
item("weapon_hand_cannon", [body, barrel], glow=sleeve(barrel, back=0.5, grow=1.15), muzzle=front(barrel))

body = receiver(5.6, -2.4)
lo, hi = gbox(body)
by = (lo.y + hi.y) / 2
drum = bash({"d": ["small_lpg_tank/small_lpg_tank"]}, fwd=(1, 0, 0), at=(0, lo.y - 1.0, -5.0), size=(2.6, 2.4, None), mat="accent")["d"]
barrel = bash({"b": [DUCT + "double"]}, at=(0, by, -8.4), size=(1.9, 1.9, 5.2), stretch=True, mat="dark")["b"]
item("weapon_grenade_launcher", [body, drum, barrel], glow=sleeve(barrel, back=0.5, grow=1.15), muzzle=front(barrel))

t1 = bash({"t": ["small_lpg_tank/small_lpg_tank"]}, fwd=(0, 0, 1), up=(0, -1, 0), at=(-1.0, 0, -3.0), size=(None, None, 5.2), mat="accent")["t"]
t2 = bash({"t": ["small_lpg_tank/small_lpg_tank"]}, fwd=(0, 0, 1), up=(0, -1, 0), at=(1.0, 0, -3.0), size=(None, None, 5.2), mat="accent")["t"]
hose = bash({"h": [PIPE + "pipe02"]}, fwd=(0, 0, 1), up=(0, 1, 0), at=(0, 1.1, -6.8), size=(0.9, 0.9, 5.0), stretch=True, mat="dark")["h"]
nozzle = bash({"n": ["propane_torch_02/propane_torch_02"]}, fwd=(0, 0, 1), up=(0, -1, 0), at=(0, 1.1, -10.2), size=(None, None, 2.8), mat="dark")["n"]
item("weapon_flamethrower", [t1, t2, hose, nozzle], glow=sleeve(nozzle, back=0.4, grow=1.6, depth=0.5), muzzle=front(nozzle))

tank = bash({"t": ["small_lpg_tank/small_lpg_tank"]}, fwd=(0, 0, 1), up=(0, -1, 0), at=(0, -0.6, -2.8), size=(None, None, 5.0), mat="accent")["t"]
valve = bash({"v": [PIPE + "pipe08"]}, at=(0, 1.4, -4.4), size=(None, 1.8, None), mat="dark")["v"]
hose = bash({"h": [PIPE + "pipe02"]}, fwd=(0, 0, 1), up=(0, 1, 0), at=(0, 1.0, -7.0), size=(0.8, 0.8, 4.6), stretch=True, mat="dark")["h"]
nozzle = bash({"n": ["propane_torch_02/propane_torch_02"]}, fwd=(0, 0, 1), up=(0, -1, 0), at=(0, 1.0, -10.2), size=(None, None, 2.4), mat="dark")["n"]
item("weapon_acid_sprayer", [tank, valve, hose, nozzle], glow=sleeve(nozzle, back=0.4, grow=1.6, depth=0.5), muzzle=front(nozzle))

body = receiver(7.4, -3.2)
lo, hi = gbox(body)
by = (lo.y + hi.y) / 2
barrel = bash({"b": [DUCT + "triple"]}, at=(0, by, -11.0), size=(2.4, 2.4, 8.6), stretch=True, mat="dark")["b"]
inner = bash({"i": ["Parts_021"]}, at=(0, by, -11.0), size=(None, None, 8.0), mat=U)["i"]
item("weapon_siege_cannon", [body, barrel, inner], glow=sleeve(barrel, back=0.7, grow=1.2), muzzle=front(barrel))

# --- modules (centred on their MechBody spot) -----------------------------------------------------------

a1 = bash({"a": ["exterior_aircon_unit/exterior_aircon_unit_rusted"]}, at=(-1.25, 0.3, 0), size=(2.4, 4.4, None), budget=4500, mat="dark")["a"]
a2 = bash({"a": ["exterior_aircon_unit/exterior_aircon_unit_rusted"]}, at=(1.25, 0.3, 0), size=(2.4, 4.4, None), budget=4500, mat="dark")["a"]
item("mod_back_heat_sinks", [a1, a2])

parts, glows = [], []
for x in (-1.5, 1.5):
    parts.append(bash({"t": ["small_lpg_tank/small_lpg_tank"]}, at=(x, 0.6, 0), size=(None, 3.6, None), budget=3500, mat="hull")["t"])
    fan = bash({"f": [DUCT + "fan"]}, fwd=(0, 0, 1), up=(0, 1, 0), at=(x, -1.9, 0), size=(2.2, None, 2.2), budget=2000, mat="dark")["f"]
    parts.append(fan)
    glows.append(bash({"g": [DUCT + "single"]}, fwd=(0, 0, 1), up=(0, 1, 0), at=(x, -2.5, 0), size=(1.8, 0.5, 1.8), stretch=True, budget=600, mat=None)["g"])
item("mod_back_jump_pack", parts, glow=join(glows, "tmp"))

dome = bash({"d": ["Body_003"]}, at=(0, -0.4, 0), size=(3.8, None, None), mat=U)["d"]
lo, hi = gbox(dome)
rings = [bash({"g": [DUCT + "single"]}, fwd=(0, 0, 1), up=(0, 1, 0), at=(0, hi.y + 0.3 + 0.5 * i, 0), size=(2.8 - 0.7 * i, 0.4, 2.8 - 0.7 * i), stretch=True, budget=600, mat=None)["g"] for i in range(3)]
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
mast = bash({"m": [PIPE + "pipe02"]}, at=(0, 1.2, 0), size=(0.5, 2.6, 0.5), stretch=True, mat="dark")["m"]
coils = [bash({"g": [DUCT + "single"]}, fwd=(0, 0, 1), up=(0, 1, 0), at=(0, 0.6 + 0.65 * i, 0), size=(2.0 - 0.4 * i, 0.35, 2.0 - 0.4 * i), stretch=True, budget=600, mat=None)["g"] for i in range(4)]
item("mod_shoulder_tesla", [pb, mast], glow=join(coils, "tmp"))

p1 = bash({"p": ["Parts_023"]}, fwd=(0, 0, 1), up=(0, -1, 0), at=(-1.6, 0, 0), size=(3.2, 3.6, 1.5), stretch=True, mat=U)["p"]
p2 = bash({"p": ["Parts_023"]}, fwd=(0, 0, 1), up=(0, -1, 0), at=(1.6, 0, 0), size=(3.2, 3.6, 1.5), stretch=True, mirror=True, mat=U)["p"]
item("mod_torso_armor", [p1, p2])

gen = bash({"g": ["portable_generator/portable_generator"]}, fwd=(1, 0, 0), at=(0, 0, 0), size=(4.6, None, None), budget=6000, mat="hull")["g"]
lo, hi = gbox(gen)
core = bash({"c": [DUCT + "single"]}, fwd=(0, 0, 1), up=(0, 1, 0), at=(0, hi.y + 0.2, 0), size=(1.6, 0.5, 1.6), stretch=True, budget=600, mat=None)["c"]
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
