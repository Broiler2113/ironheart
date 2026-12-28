"""Derive the building cell kit and roof dressing (spec v2.4 R7: real
modular building pieces on the cell grid) from the Poly Haven glTFs
tools/fetch_city.py fetched.

    blender -b --factory-startup --python tools/derive_city_kit.py [-- towers | -- house dam]

Each facade kit (apartments: plaster, factory: brick) becomes
assets/models/city/kit_<style>.glb with one object per Building part, cut
for a 5 m x 3 m cell (Building scales it to its grid): `panel` (a window
module between two 1 m strips cut from the plain wall, the cornice on top,
the floor slab), `door` (the same around the kit's door), `wall` (the
panel without a window), `block` (four
plain walls and a slab), `pillar` and `pillar_floor` (four narrow walls),
`plate` (the slab: the plain wall piece laid flat). Walls get their
thickness from Solidify (window reveals included); flat pieces are dissolved
to a few triangles, the others decimated. Glass keeps its material name
(`glass`); the slab's is `slab` (Building gives both their own material).
The facade faces Blender +Y (Godot -Z), the cell centred on the origin.

Roof dressing: roof_ac.glb (the rusted air conditioner), roof_mast.glb (a
utility pole preset), roof_tank.glb (the wooden bucket as a tank on four
poles), origin at the centre of the base.

Street props (Prop, data/city/props/), origin at the centre of the base,
front +Y (Godot -Z), sized to their PropStats: prop_car.glb (objects car_0
to car_8: the PSX cars 4.6 m long on their wheels, the UAZ van),
prop_lamp.glb (the street lamp, its pole stretched to 10 m; glass and bulb
keep their names), prop_pump.glb (utility box 01), prop_transformer.glb
(two utility box 02s back to back under a pole transformer and
insulators), prop_fuel_tank.glb (the explosive barrel as a 3.6 m tank), prop_canopy.glb (a 20 x
12 m plaster slab on poles: origin at its underside, the poles below),
prop_shop.glb (12 x 6 m of apartment kit walls round a door).

Each kit's opaque texture sets are slices of three texture arrays
(kit_<kit>_albedo / _normal / _orm.jpg, UV2.x the slice): one opaque
material per piece.

The biome kits (BIOMES, spec v2.4 R8): `house`, the villages' (sash windows
and doors of the apartments kit in walls of boards, plaster or stone; `eave`,
`slope` and `ridge` are its tiled roof, a storey higher per row of cells, and
`chimney` is brick), and `dam` (concrete, the factory's steel shutters as the
sluice gates of its `door`). They wear texture sets of their own (WEAR): some of
their slices stand side by side for a building or a cell to pick from, told by
UV2.y (the KIND of a face).

The towers' kits (TOWERS: glass, stone, fins; all that `-- towers` makes
anew) wear a sheet of window bays (kit_<style>_albedo / _normal / _orm / _glow.jpg,
tools/fetch_city.py): `panel`, `door` and `block` are cut in relief after its
depth map, UV one cell of it (tower_facade.gdshader picks which); the rest
comes from the apartments kit.

HLOD (far buildings, WorldGen): hlod_facades.png, a 5 x 3 m cell side by side
per kit in BuildingArchetype.KIT_ALBEDO's order (HLOD): the panel piece
rendered head-on, for a tower its sheet's mean cell; then a cell of each roof a
house can have. Alpha is 0 on the glass, where the far windows light up.

Rubble (DebrisPool): rubble.glb, `chunk` (Poly Haven rock 07, decimated and
cut flat on four sides: poured concrete there, broken concrete elsewhere) and
`rebar` (a threaded bolt of the utility pole set), each fitted to the unit
cube about the origin (the pool scales them to a piece's box).
"""
import bpy, bmesh, math, os, sys
import numpy as np
from mathutils import Matrix, Vector

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import sculta  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, "assets", "_source")
OUT = os.path.join(ROOT, "assets", "models", "city")
W, H = 5.0, 3.0  # the cell the kit is cut for
WALL_T = 0.3  # wall thickness (Solidify)
SLAB_T = 0.6

KITS = {
    "apartments": dict(src="modular_urban_apartments_facade",
        window=("wall_window_centered_large_01", "window_centered_large_01"),
        door=("wall_door_centered_large_01", "door_centered_large_01"),
        wall="wall_standard_standard_01", cornice="cornice_standard_standard_01"),
    "factory": dict(src="modular_factory_facade",
        window=("wall_window_tall_large_01", "window_tall_large_01"),
        door=("wall_door_recessed_large_01", "door_recessed_large_01"),
        wall="wall_standard_standard_01", cornice="cornice02_standard_standard_01"),
}


# A tower's facade: the sheet's window bays (across, floors), how many a cell
# shows, and its relief: the piers' half width in bays, `bands` of (from, to
# as shares of a floor, m behind the piers' face) and how far back the glass is.
TOWERS = {
    "glass": dict(sheet=(16, 8), bays=2, pier=0.04, bands=((0.0, 0.047, 0.0), (0.95, 1.0, 0.1)), glass=0.18),
    "stone": dict(sheet=(12, 12), bays=1, pier=0.11, bands=((0.0, 0.125, 0.4), (0.125, 0.17, 0.2), (0.828, 1.0, 0.4)), glass=0.6),
    "fins": dict(sheet=(16, 12), bays=2, pier=0.195, bands=((0.0, 0.015, 0.5), (0.015, 0.07, 0.35), (0.93, 1.0, 0.5)), glass=0.65),
}


APARTMENTS, FACTORY = KITS["apartments"]["src"], KITS["factory"]["src"]
# What a face of a biome kit is to kit_facade.gdshader (UV2.y's whole part): painted with
# the building's colour, or left as it is, or one of a WEAR's slices: a painted wall
# and a roof (the building's pick), cast concrete (the cell's).
PAINTED, OWN, WALL, ROOF, CAST = range(5)
# Material -> its kind and slices: a texture set (its files' path up to the map's name),
# how often it repeats across a slice (3 m) and, of leaking001, how much has run down it.
WEAR = {
    "house_wall": (WALL, [("ph_weathered_plank_siding/weathered_plank_siding", 2, 0.0),
        ("ph_%s/textures/%s_plaster" % (APARTMENTS, APARTMENTS), 1, 0.0), ("ph_distressed_painted_planks/distressed_painted_planks", 2, 0.0)]),
    "cottage_wall": (WALL, [("ph_red_brick_03/red_brick_03", 3, 0.0), ("ph_mixed_brick_wall/mixed_brick_wall", 2, 0.0), ("ph_old_stone_wall/old_stone_wall", 2, 0.0)]),
    "house_roof": (ROOF, [("ph_clay_roof_tiles_03/clay_roof_tiles_03", 1, 0.0), ("ph_grey_roof_tiles/grey_roof_tiles", 1, 0.0),
        ("ph_roof_tiles_14/roof_tiles_14", 2, 0.0)]),
    "house_board": (OWN, [("ph_weathered_plank_siding/weathered_plank_siding", 2, 0.0)]),
    "highway_cast": (PAINTED, [("ph_concrete_layers_02/concrete_layers_02", 1, 0.45)]),
    "highway_road": (OWN, [("ph_worn_asphalt/worn_asphalt", 1, 0.0)]),
    "highway_mark": (OWN, [("ph_%s/textures/%s_plaster" % (APARTMENTS, APARTMENTS), 1, 0.0)]),
    "highway_rail": (OWN, [("ph_metal_plate_02/metal_plate_02", 1, 0.0)]),
    "shed_sheet": (PAINTED, [("ph_metal_plate_02/metal_plate_02", 1, 0.6)]),
    "shed_shutter": (OWN, [("ph_green_metal_rust/green_metal_rust", 1, 0.0)]),
    "shed_frame": (OWN, [("ph_metal_plate_02/metal_plate_02", 1, 0.8)]),
    "shed_deck": (OWN, [("ph_metal_plate_02/metal_plate_02", 2, 0.45)]),
    "stack_brick": (PAINTED, [("ph_factory_brick/factory_brick", 1, 0.6)]),
    "stack_hoop": (OWN, [("ph_rust_coarse_01/rust_coarse_01", 1, 0.0)]),
    "stack_rim": (OWN, [("ph_concrete_layers_02/concrete_layers_02", 1, 0.8)]),
    "tank_shell": (PAINTED, [("ph_blue_metal_plate/blue_metal_plate", 1, 0.55)]),
    "tank_steel": (OWN, [("ph_metal_plate_02/metal_plate_02", 1, 0.8)]),
    "dam_wall": (CAST, [("ph_concrete_layers_02/concrete_layers_02", 1, leak) for leak in (0.0, 0.45, 0.8)]),
}
WALL_TONE = 0.17  # the mean brightness (linear) of a house's walls, which its paints multiply
TONE = {"tank_shell": 0.3}  # and of other painted things whose texture is too dark for theirs
# Joinery and trim of the apartments kit as a house wears them: painted white, grey stone.
REPAINT = {APARTMENTS + "_objects": (0.62, 0.6, 0.54), APARTMENTS + "_trim_01": (0.36, 0.34, 0.31), FACTORY + "_garage": (0.11, 0.1, 0.085)}
# hlod_facades.png's cells: BuildingArchetype.KIT_ALBEDO's kits, then a house's roofs.
HLOD = ["apartments", "factory", "glass", "stone", "fins", "house", "dam", "highway", "shed", "stack", "tank", "cottage", "roof0", "roof1", "roof2"]


def tris(o):
    return sum(len(p.vertices) - 2 for p in o.data.polygons)


def load(pid):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    return imp(pid)


def imp(pid):
    """Imports a glTF into the open scene: its mesh objects by name."""
    before = set(bpy.context.scene.objects)
    bpy.ops.import_scene.gltf(filepath=os.path.join(SRC, "ph_" + pid, pid + "_1k.gltf"))
    return {o.name: o for o in bpy.context.scene.objects if o.type == "MESH" and o not in before}


def copy(o, name):
    mw = o.matrix_world.copy()
    c = o.copy()
    c.data = o.data.copy()
    c.name = name
    c.parent = None
    bpy.context.scene.collection.objects.link(c)
    c.data.transform(mw)  # bake the kit layout's placement
    c.matrix_world = Matrix.Identity(4)
    return c


def bounds(o):
    vs = [v.co for v in o.data.vertices]
    return [min(v[i] for v in vs) for i in range(3)], [max(v[i] for v in vs) for i in range(3)]


def frame(objs, ref):
    """Moves the pieces so `ref` (a 3 m wall module) spans x -1.5..1.5 and
    z 0..3, then turns them to face +Y."""
    lo, hi = bounds(ref)
    m = Matrix.Rotation(math.pi, 4, "Z") @ Matrix.Translation((-(lo[0] + hi[0]) / 2, 0.0, -lo[2]))
    for o in objs:
        o.data.transform(m)


def dissolve(o):
    """Flat pieces (the walls are finely cut planes): merge to a few
    triangles, each lit flat (a rounded edge would shade the whole wall)."""
    bm = bmesh.new()
    bm.from_mesh(o.data)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=0.0005)
    bmesh.ops.dissolve_limit(bm, angle_limit=math.radians(1.0), verts=bm.verts, edges=bm.edges)
    bmesh.ops.triangulate(bm, faces=bm.faces)
    for f in bm.faces:
        f.smooth = False
    bm.to_mesh(o.data)
    bm.free()


def decimate(o, budget):
    bm = bmesh.new()
    bm.from_mesh(o.data)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=0.0005)
    bm.to_mesh(o.data)
    bm.free()
    for _pass in range(4):
        if tris(o) <= budget * 1.2:
            break
        mod = o.modifiers.new("decimate", "DECIMATE")
        mod.ratio = budget / tris(o)
        mod.use_collapse_triangulate = True
        apply(o, mod)


def apply(o, mod):
    bpy.context.view_layer.objects.active = o
    bpy.ops.object.modifier_apply(modifier=mod.name)


def solidify(o, t):
    mod = o.modifiers.new("solidify", "SOLIDIFY")
    mod.thickness = t
    mod.offset = -1.0  # behind the face: the facade stays on the cell's skin (no even offset: it throws spikes at the folds round an opening)
    apply(o, mod)


def crop(o, x0, x1):
    """Keeps the piece between x0 and x1 (a real cut of the wall module)."""
    bm = bmesh.new()
    bm.from_mesh(o.data)
    geom = bm.verts[:] + bm.edges[:] + bm.faces[:]
    r = bmesh.ops.bisect_plane(bm, geom=geom, plane_co=(x0, 0, 0), plane_no=(1, 0, 0), clear_inner=True)
    geom = bm.verts[:] + bm.edges[:] + bm.faces[:]
    bmesh.ops.bisect_plane(bm, geom=geom, plane_co=(x1, 0, 0), plane_no=(1, 0, 0), clear_outer=True)
    bm.to_mesh(o.data)
    bm.free()


def join(objs, name):
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    if len(objs) > 1:
        bpy.ops.object.join()
    o = bpy.context.view_layer.objects.active
    o.name = name
    o.data.name = name
    return o


def wall_face(wall, cornice, width, name, mid=True):
    """A plain wall `width` wide (the 3 m module with strips cut from it
    either side when wider; only the strips when not `mid`), facing +Y on
    the plane y = 0, z 0..3, cornice on top."""
    parts = []
    if width > 3.0:
        side = (width - 3.0) / 2
        for sgn in (-1, 1):
            s = copy(wall, name + "_strip")
            crop(s, 1.5 - side if sgn > 0 else -1.5, 1.5 if sgn > 0 else -1.5 + side)
            s.data.transform(Matrix.Translation((sgn * side, 0, 0)))
            parts.append(s)
        if mid:
            parts.append(copy(wall, name + "_mid"))
    else:
        s = copy(wall, name + "_mid")
        crop(s, -width / 2, width / 2)
        parts.append(s)
    for p in parts:
        dissolve(p)
        solidify(p, WALL_T)
    if cornice is not None:
        c = copy(cornice, name + "_cornice")
        lo, hi = bounds(c)
        c.data.transform(Matrix.Translation((0, 0, H - hi[2])) @ Matrix.Diagonal((width / 3.0, 1, 1, 1)))
        parts.append(c)
    return join(parts, name)


def slab(wall, size, name):
    s = copy(wall, name)
    dissolve(s)
    lo, hi = bounds(s)
    # Laid flat (face up), scaled to size x size, its top at z = 0.
    s.data.transform(Matrix.Diagonal((size / 3.0, size / 3.0, 1, 1)) @ Matrix.Rotation(math.pi / 2, 4, "X")
        @ Matrix.Translation((0, 0, -(lo[2] + hi[2]) / 2)))
    solidify(s, SLAB_T)  # below the face (it points up): the top stays at z = 0
    mat = bpy.data.materials.get("slab")
    if mat is None:
        mat = s.data.materials[0].copy()
        mat.name = "slab"
    s.data.materials.clear()
    s.data.materials.append(mat)
    return s


def place(o, m):
    o.data.transform(m)
    return o


def ring(face_fn, dist, name):
    """Four faces around the cell centre at `dist`, facing out."""
    faces = []
    for k in range(4):
        f = face_fn("%s_%d" % (name, k))
        f.data.transform(Matrix.Rotation(k * math.pi / 2, 4, "Z") @ Matrix.Translation((0, dist, -H / 2)))
        faces.append(f)
    return faces


def export(objs, path):
    bpy.ops.object.select_all(action="DESELECT")
    alpha = False
    for o in objs:
        o.select_set(True)
        alpha |= any(m is not None and m.blend_method != "OPAQUE" for m in o.data.materials)
    # JPEG unless a material needs its alpha: a fifth of the size in the repository.
    bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", use_selection=True,
        export_image_format="AUTO" if alpha else "JPEG", export_jpeg_quality=90, export_apply=True)


def pick(src, names):
    """Copies of the named modules, alone in the scene; those of a pair (wall, frame) framed together."""
    pieces = {n: copy(src[n], n) for pair in names for n in pair}
    for o in list(bpy.context.scene.objects):
        if o not in pieces.values():
            bpy.data.objects.remove(o, do_unlink=True)
    for pair in names:
        frame([pieces[n] for n in pair], pieces[pair[0]])
    return pieces


def opening(pieces, names, wall, cornice, name):
    """A cell's wall W wide round a window or door module (which may be wider), facing +Y on the plane y = 0."""
    m = module(pieces, names, name)
    lo, hi = bounds(m)
    return m if hi[0] - lo[0] > W - 0.1 else join([m, wall_face(wall, cornice, W, name + "_sides", mid=False)], name)


def cell(face, wall, name):
    """A cell's piece: the face on its skin, the floor slab."""
    face.data.transform(Matrix.Translation((0, W / 2, -H / 2)))
    return join([face, place(slab(wall, W - WALL_T, name + "_slab"), Matrix.Translation((0, 0, -H / 2 + SLAB_T)))], name)


def plain(wall, cornice, but=()):
    """The parts without an opening: `wall`, `block`, `pillar`, `pillar_floor`, `plate`, less `but`."""
    out = [cell(wall_face(wall, cornice, W, "wall"), wall, "wall")]
    block = ring(lambda n: wall_face(wall, cornice, W, n), W / 2, "block")
    block.append(place(slab(wall, W - WALL_T, "block_slab"), Matrix.Translation((0, 0, -H / 2 + SLAB_T))))
    out.append(join(block, "block"))
    out.append(join(ring(lambda n: wall_face(wall, None, W * 0.5, n), W * 0.25, "pillar"), "pillar"))
    pf = ring(lambda n: wall_face(wall, None, W * 0.3, n), W * 0.15, "pillar_floor")
    pf.append(place(slab(wall, W - WALL_T, "pf_slab"), Matrix.Translation((0, 0, -H / 2 + SLAB_T))))
    out.append(join(pf, "pillar_floor"))
    out.append(place(slab(wall, W - WALL_T, "plate"), Matrix.Translation((0, 0, -H / 2 + SLAB_T))))
    for o in [o for o in out if o.name in but]:
        out.remove(o)
        bpy.data.objects.remove(o, do_unlink=True)
    return out


def finish(out, style, front="panel"):
    """Renders `front` for the far buildings and writes the kit."""
    for o in list(bpy.context.scene.objects):
        if o not in out:
            bpy.data.objects.remove(o, do_unlink=True)
    for o in out:
        print("%-12s %-13s %6d tris" % (style, o.name, tris(o)))
    facade(next(o for o in out if o.name == front), style)
    layers(out, style)
    export(out, os.path.join(OUT, "kit_%s.glb" % style))


def kit(style, k):
    pieces = pick(load(k["src"]), [k["window"], k["door"], (k["wall"], k["cornice"])])
    wall, cornice = pieces[k["wall"]], pieces[k["cornice"]]
    out = [cell(opening(pieces, k[n], wall, cornice, part), wall, part) for part, n in (("panel", "window"), ("door", "door"))]
    out += plain(wall, cornice)
    if style == "apartments":
        shop(pieces, k, wall, cornice)
    finish(out, style)


LAYER = 1024  # a material's slice in the kit's texture arrays
CONCRETE = os.path.join(ROOT, "assets", "textures", "materials", "hangar_concrete_floor_%s.jpg")


def layers(out, style):
    """One opaque material per kit instead of one per texture set (a draw
    call each per building part): its sets become slices of three texture
    arrays (kit_<style>_albedo / _normal / _orm.jpg, vertical strips) and
    UV2.x is a face's slice (kit_facade.gdshader). The slab wears the
    hangar concrete set; glass stays its own material."""
    mats = []
    for o in out:
        for m in o.data.materials:
            if m is not None and "glass" not in m.name and m not in mats:
                mats.append(m)
    maps = {"albedo": [], "normal": [], "orm": []}
    own, first = [], []  # a material's kind and its (first) slice
    for m in mats:
        first.append(len(maps["albedo"]))
        own.append(WEAR[m.name][0] if m.name in WEAR else OWN if style in BIOMES else PAINTED)
        if m.name in WEAR:
            for s in WEAR[m.name][1]:
                for k in maps:
                    maps[k].append(worn(s, k, WALL_TONE if own[-1] == WALL else TONE.get(m.name)))
                if own[-1] == PAINTED:
                    maps["orm"][-1][..., 2] = 0.0  # paint is no metal
            print("%-12s layer %d %-45s %d of its own" % (style, first[-1], m.name, len(maps["albedo"]) - first[-1]))
            continue
        found = {}
        if m.name == "slab":
            found = {"albedo": CONCRETE % "albedo", "normal": CONCRETE % "normal", "orm": CONCRETE % "orm"}
        else:
            for n in m.node_tree.nodes:
                if n.type == "TEX_IMAGE" and n.image is not None:
                    key = (n.image.filepath or n.image.name).lower()
                    found["albedo" if "diff" in key else "normal" if "nor" in key else "orm" if "arm" in key else "?"] = n.image
        print("%-12s layer %d %-45s %s" % (style, len(maps["albedo"]), m.name, sorted(found)))
        for k, default in (("albedo", (0.5, 0.5, 0.5, 1)), ("normal", (0.5, 0.5, 1, 1)), ("orm", (1, 0.8, 0, 1))):
            maps[k].append(pixels(found.get(k), default))
    for k, strip in maps.items():
        img = bpy.data.images.new("kit_%s_%s" % (style, k), LAYER, LAYER * len(strip), alpha=False)
        # Godot's slice 0 is the top of the strip; Blender's rows start at the bottom.
        img.pixels.foreach_set(np.concatenate(list(reversed(strip))).ravel())
        img.filepath_raw = os.path.join(OUT, "kit_%s_%s.jpg" % (style, k))
        img.file_format = "JPEG"
        bpy.context.scene.render.image_settings.quality = 90
        img.save()
        array_import(img.filepath_raw, len(strip))
    one = bpy.data.materials.new("kit_" + style)
    glass = bpy.data.materials.get("glass") or bpy.data.materials.new("glass")  # Building's glass shader: no textures
    for o in out:
        uv2 = o.data.uv_layers.new(name="layer")
        idx = [mats.index(m) if m in mats else -1 for m in o.data.materials]
        for poly in o.data.polygons:
            k = max(idx[poly.material_index], 0)
            for li in poly.loop_indices:
                uv2.data[li].uv = (first[k] + 0.5, own[k] + 0.5)
        for i, m in enumerate(o.data.materials):
            if m in mats:
                o.data.materials[i] = one
            elif m is not None and "glass" in m.name:
                o.data.materials[i] = glass
        # One slot per material (the glTF export writes a primitive per slot).
        slots = list(o.data.materials)
        uniq = [m for i, m in enumerate(slots) if m not in slots[:i]]
        mi = [0] * len(o.data.polygons)
        o.data.polygons.foreach_get("material_index", mi)
        o.data.materials.clear()
        for m in uniq:
            o.data.materials.append(m)
        o.data.polygons.foreach_set("material_index", [uniq.index(slots[i]) for i in mi])


def pixels(src, default=None, n=LAYER):
    """A texture's pixels at n x n (rows from the bottom), as stored."""
    if src is None:
        return np.tile(np.array(default, np.float32), (n, n, 1))
    img = bpy.data.images.load(src) if isinstance(src, str) else src
    if tuple(img.size) != (n, n):
        img = img.copy()
        img.scale(n, n)
    a = np.empty(n * n * 4, np.float32)
    img.pixels.foreach_get(a)
    a = a.reshape(n, n, 4)
    a[..., 3] = 1.0
    return a


def linear(a):
    return np.where(a <= 0.04045, a / 12.92, ((a + 0.055) / 1.055) ** 2.4)


def stored(a):
    a = np.clip(a, 0.0, 1.0)
    return np.where(a <= 0.0031308, a * 12.92, 1.055 * a ** (1 / 2.4) - 0.055)


LUMA = np.array((0.2126, 0.7152, 0.0722))


def worn(source, k, tone=None):
    """Map k of one of a WEAR's slices: its set repeated, brought to a mean `tone`, streaked where it leaked."""
    stem, n, leak = source
    name = os.path.join(SRC, stem + "_%s_1k.jpg" % {"albedo": "diff", "normal": "nor_gl", "orm": "arm"}[k])
    a = np.tile(pixels(name, n=LAYER // n), (n, n, 1))
    a = np.pad(a, ((0, LAYER - a.shape[0]), (0, LAYER - a.shape[1]), (0, 0)), "wrap")
    if k == "albedo" and tone is not None:
        c = linear(a[..., :3])
        a[..., :3] = stored(c * tone / (c @ LUMA).mean())
    if k == "albedo" and leak > 0.0:
        run = pixels(os.path.join(SRC, "ac_leaking001", "Leaking001_1K-JPG_Opacity.jpg"))[..., :1]
        a[..., :3] *= 1.0 - leak * run
    return a


def image(name, a, data=False):
    img = bpy.data.images.new(name, a.shape[1], a.shape[0], is_data=data)
    img.pixels.foreach_set(a.astype(np.float32).ravel())
    return img


def dress(out, swap):
    """Gives the pieces' materials the WEAR of a biome kit (material -> WEAR) and repaints the REPAINT ones."""
    for name, wear in swap.items():
        m = bpy.data.materials.get(wear) or tex_mat(wear, None)
        kind, slices = WEAR[wear]
        m.node_tree.nodes["Image Texture"].image = image(wear, worn(slices[len(slices) // 2], "albedo", WALL_TONE if kind == WALL else None))
        for o in out:
            for i, was in enumerate(o.data.materials):
                if was.name == name:
                    o.data.materials[i] = m
    for name, colour in REPAINT.items():
        if name not in bpy.data.materials:
            continue
        node = next(n for n in bpy.data.materials[name].node_tree.nodes if n.type == "TEX_IMAGE" and "diff" in n.image.name.lower())
        a = pixels(node.image)
        c = linear(a[..., :3]) @ LUMA  # an atlas in another colour: its own light and dark stay
        a[..., :3] = stored(np.clip(0.55 + 0.45 * c / c.mean(), 0.0, 1.3)[..., None] * np.array(colour))
        node.image = image(name + "_diff", a)


def array_import(png, n):
    """Godot imports the strip as a Texture2DArray of n slices."""
    path = png + ".import"
    if os.path.exists(path):
        with open(path) as f:
            text = f.read()
        lines = [("slices/vertical=%d" % n) if ln.startswith("slices/vertical=") else ln for ln in text.splitlines()]
        with open(path, "w") as f:
            f.write("\n".join(lines) + "\n")
        return
    with open(path, "w") as f:
        f.write("[remap]\n\nimporter=\"2d_array_texture\"\ntype=\"CompressedTexture2DArray\"\n\n[params]\n\n"
            "compress/mode=2\ncompress/high_quality=false\ncompress/lossy_quality=0.7\ncompress/hdr_compression=1\n"
            "compress/channel_pack=0\nmipmaps/generate=true\nmipmaps/limit=-1\nslices/horizontal=1\nslices/vertical=%d\n" % n)


HLOD_W, HLOD_H = 320, 192  # a kit's cell in hlod_facades.png (5:3)


def facade(panel, style):
    """Renders the panel's front (its 5 x 3 m cell) for the far buildings:
    Cycles under a uniform white sky (a lit wall shows its albedo), the
    glass as dark glass seen from afar."""
    sc = bpy.context.scene
    for o in sc.objects:
        o.hide_render = o is not panel
    dark = bpy.data.materials.new("hlod_glass")
    dark.use_nodes = True
    shine = dark.node_tree.nodes["Principled BSDF"].inputs
    shine["Base Color"].default_value = (0.05, 0.06, 0.07, 1)
    keep = list(panel.data.materials)
    for i, m in enumerate(panel.data.materials):
        if m is not None and "glass" in m.name:
            panel.data.materials[i] = dark
    cam = bpy.data.objects.new("hlod_cam", bpy.data.cameras.new("hlod_cam"))
    sc.collection.objects.link(cam)
    cam.data.type = "ORTHO"
    cam.data.ortho_scale = W
    cam.location = (0, W / 2 + 10, 0)
    cam.rotation_euler = (math.pi / 2, 0, math.pi)  # looking down -Y at the facade
    sc.camera = cam
    w = bpy.data.worlds.new("hlod_sky")
    w.use_nodes = True
    w.node_tree.nodes["Background"].inputs[0].default_value = (1, 1, 1, 1)
    w.node_tree.nodes["Background"].inputs[1].default_value = 1.0
    sc.world = w
    sc.render.engine = "CYCLES"
    sc.cycles.samples = 32
    sc.cycles.use_denoising = False
    sc.view_settings.view_transform = "Standard"
    sc.render.resolution_x, sc.render.resolution_y = HLOD_W, HLOD_H
    for k, glow in (("", 0.0), ("_lit", 9.0)):  # a second time with glowing glass: where they differ is a window
        shine["Emission Color"].default_value = (1, 1, 1, 1)
        shine["Emission Strength"].default_value = glow
        sc.render.filepath = os.path.join(OUT, "_hlod_%s%s.png" % (style, k))
        bpy.ops.render.render(write_still=True)
    bpy.data.objects.remove(cam, do_unlink=True)
    for i, m in enumerate(keep):
        panel.data.materials[i] = m


def rendered(style):
    """facade()'s two renders as a cell of the atlas."""
    files = [os.path.join(OUT, "_hlod_%s%s.png" % (style, lit)) for lit in ("", "_lit")]
    wall, lit = [np.array(bpy.data.images.load(f).pixels, np.float32).reshape(HLOD_H, HLOD_W, 4) for f in files]
    wall[..., 3] = lit[..., :3].mean(2) - wall[..., :3].mean(2) < 0.35
    for f in files:
        os.remove(f)
    return wall


def hlod(cells):
    """Puts cells (name -> pixels) into hlod_facades.png; the others stay."""
    path = os.path.join(OUT, "hlod_facades.png")
    atlas = np.zeros((HLOD_H, HLOD_W * len(HLOD), 4), np.float32)
    if os.path.exists(path):
        old = bpy.data.images.load(path)
        old.alpha_mode = "CHANNEL_PACKED"
        old = np.array(old.pixels, np.float32).reshape(HLOD_H, -1, 4)[:, :atlas.shape[1]]
        atlas[:, :old.shape[1]] = old
    for name, c in cells.items():
        x = HLOD.index(name) * HLOD_W
        atlas[:, x:x + HLOD_W] = c
    img = bpy.data.images.new("hlod_all", atlas.shape[1], HLOD_H, alpha=True)
    img.alpha_mode = "CHANNEL_PACKED"
    img.pixels = atlas.ravel()
    img.filepath_raw = path
    img.file_format = "PNG"
    img.save()


def shell(name, polys):
    """A mesh of flat faces, each: its corners in order round it, what maps a
    corner to its UV, its material, which way it faces."""
    me = bpy.data.meshes.new(name)
    verts, faces, uvs, slots, mats = [], [], [], [], []
    for points, uv, mat, out in polys:
        points = [Vector(p) for p in points]
        if (points[1] - points[0]).cross(points[2] - points[0]).dot(Vector(out)) < 0.0:
            points.reverse()
        faces.append(range(len(verts), len(verts) + len(points)))
        verts += points
        uvs += [uv(p) for p in points]
        if mat not in mats:
            mats.append(mat)
        slots.append(mats.index(mat))
    me.from_pydata(verts, [], faces)
    layer = me.uv_layers.new(name="UVMap")
    for loop, uv in zip(layer.data, uvs):
        loop.uv = uv
    for m in mats:
        me.materials.append(m)
    me.polygons.foreach_set("material_index", slots)
    o = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(o)
    return o


PITCH = H / W  # a roof climbs a storey per cell
EAVE, TILES, CAP = 0.7, 0.28, 0.35  # m it reaches out past the wall, its thickness, half its ridge's
# The gable stands this far from a cell's middle: Building stretches the end cells
# by VERGE along the ridge, which puts it on the wall and the roof's edge past it.
VERGE = 1.1
GABLE = W / VERGE - W / 2


def roofing(name, wall, tiles, board):
    """A cell of a pitched roof, low end to +Y, tiled in the sourced sets and
    closed by gables: `eave` over the walls (its low end the cell's bottom),
    `slope` a row further up to the ridge, `ridge` the middle row of three."""
    polys = []
    x, z = W / 2, lambda y: -y * PITCH
    low, high = x + EAVE if name == "eave" else x, 0.0 if name == "ridge" else -x
    for s in (1, -1) if name == "ridge" else (1,):
        at = lambda px, y, up: (px, s * y, z(y) + up)
        along = lambda p: (p.x * 2 / W, (x - s * p.y) * 2 / W)  # two repeats a cell: seamless
        planks = lambda p: (p.x / 3, (p.z + p.y) / 3)
        polys.append(([at(-x, low, 0), at(x, low, 0), at(x, high, 0), at(-x, high, 0)], along, tiles, (0, 0, 1)))
        polys.append(([at(-x, low, -TILES), at(x, low, -TILES), at(x, high, -TILES), at(-x, high, -TILES)], planks, board, (0, 0, -1)))
        polys.append(([at(-x, low, 0), at(x, low, 0), at(x, low, -TILES), at(-x, low, -TILES)], planks, board, (0, s, 0)))
        for side in (-1, 1):
            polys.append(([at(side * x, low, 0), at(side * x, high, 0), at(side * x, high, -TILES), at(side * x, low, -TILES)],
                lambda p: (p.y / 3, p.z / 3), board, (side, 0, 0)))
        if name != "eave":  # its half of the ridge's cap
            up, rows = 0.07, lambda p: (s * p.y * 2 / W, p.x * 2 / W)
            polys.append(([at(-x, high + CAP, up), at(x, high + CAP, up), at(x, high, up), at(-x, high, up)], rows, tiles, (0, 0, 1)))
            polys.append(([at(-x, high + CAP, up), at(x, high + CAP, up), at(x, high + CAP, 0), at(-x, high + CAP, 0)], rows, tiles, (0, s, 0)))
    foot = -H / 2 - (0.0 if name == "eave" else H)  # a row up, the wall under it is a storey higher
    edge = [(-x, foot), (-x, z(-x) - TILES), (min(x, (H / 2 - TILES) / PITCH), foot)] if name == "eave" else (
        [(-x, foot), (-x, z(x) - TILES), (0, -TILES), (x, z(x) - TILES), (x, foot)] if name == "ridge" else
        [(-x, foot), (-x, z(-x) - TILES), (x, z(x) - TILES), (x, foot)])
    for side in (-1, 1):
        polys.append(([(side * GABLE, y, h) for y, h in edge], lambda p: (p.y / 3, (p.z + H / 2) / 3), wall, (side, 0, 0)))
    return shell(name, polys)


def house(style="house"):
    """A village house: "house" of timber, "cottage" of brick or stone."""
    window, door = ("wall_window_centered_double_03", "window_centered_double_03"), ("wall_door_window_small_09", "door_window_small_09")
    pieces = pick(load(APARTMENTS), [window, door, ("wall_standard_standard_01",)])
    wall = pieces["wall_standard_standard_01"]
    out = [cell(opening(pieces, n, wall, None, part), wall, part) for part, n in (("panel", window), ("door", door))]
    out += plain(wall, None, but="block")
    # A corner has windows in both its outer walls: +Y and +X (Building turns it).
    face = lambda n: opening(pieces, window, wall, None, n) if n[-1] in "03" else wall_face(wall, None, W, n)
    floor = place(slab(wall, W - WALL_T, "corner_slab"), Matrix.Translation((0, 0, -H / 2 + SLAB_T)))
    out.append(join(ring(face, W / 2, "block") + [floor], "block"))
    tiles, board = tex_mat("tiles", None), tex_mat("board", None)
    out += [roofing(n, wall.data.materials[0], tiles, board) for n in ("eave", "slope", "ridge")]
    brick = copy(next(o for n, o in imp(FACTORY).items() if n.startswith("wall_standard_standard_01")), "brick")
    frame([brick], brick)
    cap = place(slab(brick, 1.35, "cap"), Matrix.Translation((0, 0, H / 2 + 0.2)) @ Matrix.Diagonal((1, 1, 0.33, 1)))
    out.append(join(ring(lambda n: wall_face(brick, None, 1.0, n), 0.5, "chimney") + [cap], "chimney"))
    dress(out, {APARTMENTS + "_plaster": style + "_wall", "tiles": "house_roof", "board": "house_board"})
    finish(out, style)


def dam():
    gate = ("wall_door_garage_centered_01", "door_garage_centered_01")
    pieces = pick(load(FACTORY), [gate, ("wall_standard_standard_01",)])
    wall = pieces["wall_standard_standard_01"]

    def face(wide, tall, name):
        """A flat wall on y = 0, its foot's middle at the origin."""
        f = copy(wall, name)
        dissolve(f)
        f.data.transform(Matrix.Diagonal((wide / 3, 1, tall / H, 1)))
        for loop in f.data.uv_layers[0].data:
            loop.uv = (loop.uv[0] * wide / 3, loop.uv[1] * tall / H)
        return f

    def beam(size, at, name):
        """A box of the wall, front at y = 0, middle and foot at `at`."""
        b = face(size[0], size[2], name)
        solidify(b, size[1])
        return place(b, Matrix.Translation(at))

    def solid(name):
        """A cell of a dam is concrete right through."""
        lids = [place(face(W, W, name), Matrix.Rotation(s * math.pi / 2, 4, "X") @ Matrix.Translation((0, H / 2, -W / 2))) for s in (1, -1)]
        return join(ring(lambda n: face(W, H, n), W / 2, name) + lids, name)

    # The crest: a sluice gate between two piers, a parapet over it.
    crest = [opening(pieces, gate, wall, None, "gate"), beam((W, 0.35, 0.6), (0, 0, H), "parapet")]
    crest += [beam((0.7, 0.8, H + 0.6), (side * (W / 2 - 0.35), 0.8, 0), "pier") for side in (-1, 1)]
    out = [cell(join(crest, "door"), wall, "door")] + plain(wall, None, but=("wall", "block", "pillar_floor", "plate"))
    out += [solid(n) for n in ("panel", "wall", "block", "pillar_floor")]
    out.append(place(slab(wall, W, "plate"), Matrix.Translation((0, 0, -H / 2 + SLAB_T))))
    dress(out, {FACTORY + "_brick": "dam_wall", "slab": "dam_wall"})
    for o in out:  # its storeys are 5 m, not 3: the concrete's own proportions
        for p in o.data.polygons:
            if o.data.materials[p.material_index].name == "dam_wall" and abs(p.normal.z) < 0.5:
                for li in p.loop_indices:
                    o.data.uv_layers[0].data[li].uv.y *= 5.0 / H
    finish(out, "dam")


def modelled(style, front, round=None):
    """A kit whose cells are modelled (tools/city/kits.sculta); its textures lie on from the sides, 3 m a
    slice, or go round it (`round`: the axis' x and y, and how many metres of texture)."""
    bpy.ops.wm.read_factory_settings(use_empty=True)
    pieces = {}
    for name, me in sculta.parts(os.path.join(ROOT, "tools", "city", "kits.sculta")).items():
        of, piece, stuff = name.split(".")[0].split("__")
        if of != style:
            continue
        o = bpy.data.objects.new(piece, me)
        bpy.context.scene.collection.objects.link(o)
        wear = style + "_" + stuff
        me.materials.append(bpy.data.materials.get(wear) or (tex_mat(wear, None) if stuff != "glass" else bpy.data.materials.get("glass") or bpy.data.materials.new("glass")))
        if stuff != "glass" and wear in WEAR:
            node = me.materials[0].node_tree.nodes["Image Texture"]
            node.image = node.image or image(wear, worn(WEAR[wear][1][0], "albedo", TONE.get(wear)))
        for layer in list(me.uv_layers):
            me.uv_layers.remove(layer)
        uv = me.uv_layers.new(name="UVMap").data
        for p in me.polygons:
            n = p.normal
            cx, cy, once = round or (0.0, 0.0, 0.0)
            a = math.atan2(p.center.y - cy, p.center.x - cx)
            for li, vi in zip(p.loop_indices, p.vertices):
                c = me.vertices[vi].co
                if round and abs(n.z) < 0.5:
                    b = math.atan2(c.y - cy, c.x - cx)
                    uv[li].uv = ((b + 2 * math.pi * float(np.round((a - b) / (2 * math.pi)))) * once / (2 * math.pi) / H, c.z / H)
                elif abs(n.z) > max(abs(n.x), abs(n.y)):
                    uv[li].uv = (c.x / H, c.y / H)
                else:
                    uv[li].uv = ((c.x if abs(n.y) > abs(n.x) else c.y) / H, c.z / H)
        me.use_auto_smooth = True
        me.auto_smooth_angle = math.radians(35)
        pieces.setdefault(piece, []).append(o)
    finish([join(objs, piece) if len(objs) > 1 else objs[0] for piece, objs in sorted(pieces.items())], style, front)


def roof_cell(source):
    """A roof's cell for the far houses: its tiles as roofing() lays them."""
    img = image("roof_cell", worn((source[0], source[1] * 2, 0.0), "albedo"))
    img.scale(HLOD_W, HLOD_H)
    c = np.array(img.pixels, np.float32).reshape(HLOD_H, HLOD_W, 4)
    c[..., 3] = 1.0
    return c


def tower(style, t):
    """A tower's kit: see the top. A face is laid out as seen from outside:
    s m from its left edge, h m up, d m in from the cell's skin."""
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=os.path.join(OUT, "kit_apartments.glb"))
    keep = {n: bpy.data.objects[n] for n in ("wall", "pillar", "pillar_floor", "plate")}
    for o in list(bpy.context.scene.objects):
        if o not in keep.values():
            bpy.data.objects.remove(o, do_unlink=True)
    plate = keep["plate"]
    skin = bpy.data.materials.new("kit_" + style)
    slice_uv = plate.data.uv_layers[1].data[0].uv.copy()  # the slab's slice of the apartments' arrays
    across, floors = t["bays"] / W / t["sheet"][0], 1.0 / H / t["sheet"][1]
    pitch = W / t["bays"]

    def face(name, kind):
        quads = []  # four corners (s, h, d), their (s, h) on the sheet, material

        def quad(points, uvs=None, mat=0):
            quads.append((points, uvs or [(s, h) for s, h, _d in points], mat))

        def bar(s0, s1, h0, h1, d, back, mat=0):
            """A box standing out from `back` to `d`; its sides show more of its own face."""
            k = min(back - d, (s1 - s0) / 2, 1.0)
            quad([(s0, h0, d), (s1, h0, d), (s1, h1, d), (s0, h1, d)], None, mat)
            quad([(s0, h0, back), (s0, h0, d), (s0, h1, d), (s0, h1, back)], [(s0 + k, h0), (s0, h0), (s0, h1), (s0 + k, h1)], mat)
            quad([(s1, h0, d), (s1, h0, back), (s1, h1, back), (s1, h1, d)], [(s1, h0), (s1 - k, h0), (s1 - k, h1), (s1, h1)], mat)
            k = min(back - d, h1 - h0)
            quad([(s0, h1, d), (s1, h1, d), (s1, h1, back), (s0, h1, back)], [(s0, h1), (s1, h1), (s1, h1 - k), (s0, h1 - k)], mat)
            if h0 > 0.0:
                quad([(s0, h0, back), (s1, h0, back), (s1, h0, d), (s0, h0, d)], [(s0, h0 + k), (s1, h0 + k), (s1, h0), (s0, h0)], mat)

        glass = t["glass"]
        lap = 0.012  # over the next cells' edges, or light shows through between them
        quad([(-lap, -lap, glass), (W + lap, -lap, glass), (W + lap, H + lap, glass), (-lap, H + lap, glass)])
        for k in range(t["bays"] + 1):
            bar(max((k - t["pier"]) * pitch, -lap), min((k + t["pier"]) * pitch, W + lap), -lap, H + lap, 0.0, glass)
        for lo, hi, d in t["bands"]:
            bar(-lap, W + lap, lo * H - lap * (lo == 0.0), hi * H + lap * (hi == 1.0), d, glass)
        if kind != "block":
            quad([(W, 0, glass + 0.1), (0, 0, glass + 0.1), (0, H, glass + 0.1), (W, H, glass + 0.1)])  # its inside
        if kind == "door":  # a porch of concrete round the lobby
            for s0, s1, h0 in ((0.0, 0.45, 0.0), (W - 0.45, W, 0.0), (0.45, W - 0.45, H - 0.5)):
                bar(s0, s1, h0, H, -0.35, 0.1, 1)
        me = bpy.data.meshes.new(name)
        me.from_pydata([(W / 2 - s, W / 2 - d, h - H / 2) for q in quads for s, h, d in q[0]], [],
            [tuple(range(i * 4, i * 4 + 4)) for i in range(len(quads))])
        uv = [me.uv_layers.new(name=layer.name) for layer in plate.data.uv_layers]
        for i, (_p, uvs, mat) in enumerate(quads):
            me.polygons[i].material_index = mat
            for li, (s, h) in zip(me.polygons[i].loop_indices, uvs):
                uv[0].data[li].uv = (s * across, h * floors) if mat == 0 else (s / 3.0, h / 3.0)
                uv[1].data[li].uv = slice_uv
        me.materials.append(skin)
        me.materials.append(plate.data.materials[0])
        o = bpy.data.objects.new(name, me)
        bpy.context.scene.collection.objects.link(o)
        return o

    out = list(keep.values())
    for part in ("panel", "door", "block"):
        sides = [face("%s_%d" % (part, k), part) for k in range(4 if part == "block" else 1)]
        for k, f in enumerate(sides):
            f.data.transform(Matrix.Rotation(k * math.pi / 2, 4, "Z"))
        floor = copy(plate, part + "_slab")  # its edge behind the glass
        half = bounds(plate)[1][0]
        edge = W / 2 - t["glass"] - 0.12
        for v in floor.data.vertices:
            if part == "block":
                v.co.x *= edge / half
            if part == "block" or v.co.y > 0.0:
                v.co.y *= edge / half
        out.append(join(sides + [floor], part))
    for o in out:
        print("%-12s %-13s %6d tris" % (style, o.name, tris(o)))
    export(out, os.path.join(OUT, "kit_%s.glb" % style))


def tower_cells():
    """The mean cell of each tower's sheet."""
    cells = {}
    for style, t in TOWERS.items():
        mean = {}
        for k in ("albedo", "glow"):
            img = bpy.data.images.load(os.path.join(OUT, "kit_%s_%s.jpg" % (style, k)))
            across, floors = t["sheet"][0] // t["bays"], t["sheet"][1]
            img.scale(HLOD_W * across, HLOD_H * floors)
            mean[k] = np.array(img.pixels, np.float32).reshape(floors, HLOD_H, across, HLOD_W, 4).mean((0, 2))
        cells[style] = mean["albedo"]
        cells[style][..., 3] = mean["glow"][..., :3].mean(2) < 0.08
    return cells


def base_origin(o):
    lo, hi = bounds(o)
    o.data.transform(Matrix.Translation((-(lo[0] + hi[0]) / 2, -(lo[1] + hi[1]) / 2, -lo[2])))


def roof(slug, pid, keep, budget):
    src = load(pid)
    objs = [copy(src[n], n) for n in src if any(n == k or n.startswith(k) for k in keep)]
    for o in list(bpy.context.scene.objects):
        if o not in objs:
            bpy.data.objects.remove(o, do_unlink=True)
    o = join(objs, slug)
    decimate(o, budget)
    base_origin(o)
    lo, hi = bounds(o)
    print("%-12s %6d tris  %.2f x %.2f x %.2f m" % (slug, tris(o), hi[0] - lo[0], hi[1] - lo[1], hi[2] - lo[2]))
    export([o], os.path.join(OUT, slug + ".glb"))


def tank():
    """The wooden bucket as a 5 m tank 4.5 m tall on four utility poles."""
    poles = load("modular_electricity_poles")
    parts = []
    for k in range(4):
        p = copy(poles["pole"], "leg%d" % k)
        base_origin(p)
        a = k * math.pi / 2 + math.pi / 4
        p.data.transform(Matrix.Translation((math.cos(a) * 1.9, math.sin(a) * 1.9, 0)) @ Matrix.Diagonal((1.6, 1.6, 4.4 / 6.0, 1)))
        parts.append(p)
    b = copy(imp("wooden_bucket_02")["wooden_bucket_02"], "tank")
    base_origin(b)
    b.data.transform(Matrix.Translation((0, 0, 4.0)) @ Matrix.Diagonal((8.4, 8.4, 13.0, 1)))
    parts.append(b)
    for o in list(bpy.context.scene.objects):
        if o not in parts:
            bpy.data.objects.remove(o, do_unlink=True)
    o = join(parts, "roof_tank")
    decimate(o, 700)
    base_origin(o)
    print("%-12s %6d tris" % ("roof_tank", tris(o)))
    export([o], os.path.join(OUT, "roof_tank.glb"))


def module(pieces, names, name):
    """A window or door module (wall and frame) at y = 0, x -1.5..1.5 (a garage door's: a whole cell wide)."""
    w = copy(pieces[names[0]], name + "_wall")
    crop(w, -W / 2, W / 2)
    dissolve(w)
    decimate(w, 140)  # the roundings of its openings
    lo, hi = bounds(w)
    solidify(w, WALL_T)
    for v in w.data.vertices:  # a fold it left over turns inside the wall, not out of it
        v.co.y = min(max(v.co.y, lo[1] - WALL_T), hi[1])
    f = copy(pieces[names[1]], name + "_frame")
    decimate(f, 260)
    return join([w, f], name)


def shop(pieces, k, wall, cornice):
    """A 12 x 6 m one-storey shop: window, door, two windows in front,
    plain walls round the other sides, a slab roof."""
    faces = []
    for i, kind in enumerate(("window", "door", "window", "window")):
        m = module(pieces, k[kind], "shop_front%d" % i)
        m.data.transform(Matrix.Translation((-4.5 + 3.0 * i, 3.0, 0)))
        faces.append(m)
    for name, n, rot, dist in (("shop_back", 4, math.pi, 3.0), ("shop_left", 2, math.pi / 2, 6.0),
            ("shop_right", 2, -math.pi / 2, 6.0)):
        row = []
        for i in range(n):
            f = wall_face(wall, cornice, 3.0, "%s%d" % (name, i))
            f.data.transform(Matrix.Rotation(rot, 4, "Z") @ Matrix.Translation((-1.5 * (n - 1) + 3.0 * i, dist, 0)))
            row.append(f)
        faces += row
    c = copy(cornice, "shop_cornice")
    lo, hi = bounds(c)
    c.data.transform(Matrix.Translation((0, 3.0, H - hi[2])) @ Matrix.Diagonal((4.0, 1, 1, 1)))
    faces.append(c)
    roof = slab(wall, 1.0, "shop_roof")
    roof.data.transform(Matrix.Translation((0, 0, H)) @ Matrix.Diagonal((12.0 - WALL_T, 6.0 - WALL_T, 1, 1)))
    faces.append(roof)
    o = join(faces, "prop_shop")
    print("%-16s %6d tris" % ("prop_shop", tris(o)))
    export([o], os.path.join(OUT, "prop_shop.glb"))
    bpy.data.objects.remove(o, do_unlink=True)


# --- street props --------------------------------------------------------------------

PSX = os.path.join(SRC, "oga_psx_cars")
UAZ = os.path.join(SRC, "oga_uaz_452")
CARS = [("Car.obj", "car_blue.png"), ("Car2.obj", "car2_red.png"), ("Car3.obj", "car3_yellow.png"),
    ("Car4.obj", "car4_grey.png"), ("Car5_Taxi.obj", "car5_taxi.png"), ("Car7.obj", "car7_green.png"),
    ("Car8.obj", "Car8_grey.png"), ("Car.obj", "car_gray.png")]  # the last: the ambient traffic's, painted
CAR_LEN = 4.6
AXLE = 0.62
LAMP_POLE = (0.6, 3.0)  # the street lamp's plain pole (m), stretched  # axle distance from the middle, share of the half length


def tex_mat(name, path):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    bsdf = m.node_tree.nodes["Principled BSDF"]
    t = m.node_tree.nodes.new("ShaderNodeTexImage")
    t.image = bpy.data.images.load(path) if path else None
    m.node_tree.links.new(t.outputs["Color"], bsdf.inputs["Base Color"])
    bsdf.inputs["Roughness"].default_value = 0.5
    return m


def new_objects(op, **kw):
    before = set(bpy.context.scene.objects)
    op(**kw)
    objs = [o for o in bpy.context.scene.objects if o not in before and o.type == "MESH"]
    mws = [o.matrix_world.copy() for o in objs]  # before any parent moves
    for o, mw in zip(objs, mws):
        o.data.transform(mw)
    for o in objs:
        o.parent = None
        o.matrix_world = Matrix.Identity(4)
    return objs


def retex(o, m):
    o.data.materials.clear()
    o.data.materials.append(m)


def fit_car(o, i):
    """Scales the car to CAR_LEN long (along y), centred, wheels on z = 0."""
    lo, hi = bounds(o)
    s = CAR_LEN / (hi[1] - lo[1])
    o.data.transform(Matrix.Diagonal((s, s, s, 1)) @ Matrix.Translation((-(lo[0] + hi[0]) / 2, -(lo[1] + hi[1]) / 2, -lo[2])))
    o.name = o.data.name = "car_%d" % i
    lo, hi = bounds(o)
    print("%-12s %6d tris  %.2f x %.2f x %.2f m" % (o.name, tris(o), hi[0] - lo[0], hi[1] - lo[1], hi[2] - lo[2]))
    return o


def cars():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    wheel = tex_mat("car_wheel", os.path.join(PSX, "wheel.png"))
    out = []
    for i, (model, tex) in enumerate(CARS):
        body = new_objects(bpy.ops.wm.obj_import, filepath=os.path.join(PSX, model))[0]
        retex(body, tex_mat("car_%d" % i, os.path.join(PSX, tex)))
        lo, hi = bounds(body)
        r = 0.46  # the wheel's radius (pack units)
        parts = [body]
        for sx in (-1, 1):
            for sy in (-1, 1):
                w = new_objects(bpy.ops.wm.obj_import, filepath=os.path.join(PSX, "Wheel.obj"))[0]
                retex(w, wheel)
                w.data.transform(Matrix.Translation((sx * ((hi[0] - lo[0]) / 2 - 0.16) + (lo[0] + hi[0]) / 2,
                    sy * AXLE * (hi[1] - lo[1]) / 2 + (lo[1] + hi[1]) / 2, lo[2] + r)))
                parts.append(w)
        car = join(parts, "car_%d" % i)
        car.data.transform(Matrix.Rotation(math.pi, 4, "Z"))  # the pack's cars face -Y
        out.append(fit_car(car, i))
    objs = new_objects(bpy.ops.import_scene.fbx, filepath=os.path.join(UAZ, "uaz_452.fbx"))
    body = tex_mat("car_%d" % len(CARS), os.path.join(UAZ, "UazTex.png"))
    wheel = tex_mat("uaz_wheel", os.path.join(UAZ, "Wheel.png"))
    keep = []
    for o in objs:
        if o.name.startswith("LicensePlate"):
            bpy.data.objects.remove(o, do_unlink=True)
            continue
        retex(o, wheel if o.name.startswith("Wheel") else body)
        keep.append(o)
    out.append(fit_car(join(keep, "car"), len(CARS)))
    export(out, os.path.join(OUT, "prop_car.glb"))


def prop(slug, parts, budget, ground=True):
    for o in list(bpy.context.scene.objects):
        if o not in parts:
            bpy.data.objects.remove(o, do_unlink=True)
    o = join(parts, slug)
    decimate(o, budget)
    if ground:
        base_origin(o)
    lo, hi = bounds(o)
    print("%-16s %6d tris  %.2f x %.2f x %.2f m" % (slug, tris(o), hi[0] - lo[0], hi[1] - lo[1], hi[2] - lo[2]))
    export([o], os.path.join(OUT, slug + ".glb"))
    return o


def stretch_z(o, z0, z1, top):
    """Stretches the part between z0 and z1 so z1 lands at `top` (the rest
    keeps its shape)."""
    for v in o.data.vertices:
        z = v.co.z
        if z >= z1:
            v.co.z = z + top - z1
        elif z > z0:
            v.co.z = z0 + (z - z0) * (top - z0) / (z1 - z0)


def scaled(o, s, at=(0, 0, 0)):
    base_origin(o)
    o.data.transform(Matrix.Translation(at) @ Matrix.Diagonal((s, s, s, 1)))
    return o


def piece(pid, name):
    """One object of a Poly Haven model, its placement baked, in an empty scene."""
    return copy(load(pid)[name], name)


def street_props():
    lamp = piece("street_lamp_01", "street_lamp_01")
    stretch_z(lamp, LAMP_POLE[0], LAMP_POLE[1], LAMP_POLE[1] + 10.0 - 3.87)
    prop("prop_lamp", [lamp], 1600)
    prop("prop_pump", [scaled(piece("utility_box_01", "utility_box_01_box"), 2.0)], 1200)
    a = scaled(piece("utility_box_02", "utility_box_02"), 3.6, (0, -0.8, 0))
    b = scaled(copy(a, "box_b"), 3.6 / 3.6)
    b.data.transform(Matrix.Translation((0, 0.8, 0)) @ Matrix.Rotation(math.pi, 4, "Z"))
    poles = imp("modular_electricity_poles")
    t = scaled(copy(poles["transformer_01"], "transformer"), 3.0, (0, 0, 4.0))
    ins = [scaled(copy(poles["insulators_large"], "ins%d" % k), 2.0, (0, sy * 1.0, 4.0)) for k, sy in enumerate((-1, 1))]
    prop("prop_transformer", [a, b, t] + ins, 2400)
    tank = piece("Barrel_01", "Barrel_01")
    lo, hi = bounds(tank)
    prop("prop_fuel_tank", [scaled(tank, 3.6 / (hi[0] - lo[0]))], 1600)
    roof = slab(piece("modular_urban_apartments_facade", "wall_standard_standard_01"), 1.0, "canopy_roof")
    roof.data.transform(Matrix.Diagonal((20.0, 12.0, 1, 1)))
    lo, hi = bounds(roof)
    roof.data.transform(Matrix.Translation((-(lo[0] + hi[0]) / 2, -(lo[1] + hi[1]) / 2, -lo[2])))  # underside at the origin
    poles = imp("modular_electricity_poles")
    legs = []
    for x, y in ((-8, -4.5), (8, -4.5), (-8, 4.5), (8, 4.5)):
        p = copy(poles["pole_large"], "leg")
        base_origin(p)
        p.data.transform(Matrix.Translation((x, y, -6.5)) @ Matrix.Diagonal((3.0, 3.0, 6.5 / 7.0, 1)))
        legs.append(p)
    prop("prop_canopy", [roof] + legs, 1200, ground=False)


def unit(o, name):
    lo, hi = bounds(o)
    o.data.transform(Matrix.Diagonal((1 / (hi[0] - lo[0]), 1 / (hi[1] - lo[1]), 1 / (hi[2] - lo[2]), 1))
        @ Matrix.Translation((-(lo[0] + hi[0]) / 2, -(lo[1] + hi[1]) / 2, -(lo[2] + hi[2]) / 2)))
    o.name = o.data.name = name
    print("%-16s %6d tris" % (name, tris(o)))
    return o


CHUNK_TONE = 0.3  # the mean brightness (linear) of broken concrete (DebrisPool.CHUNK_ALBEDO)


def concrete(k):
    """Map k of the chunk's sheet: poured concrete above, broken concrete below."""
    poured = worn(("ph_concrete_layers_02/concrete_layers_02", 1, 0.0), k, CHUNK_TONE)
    src = os.path.join(SRC, "ph_rubble", "rubble_%s_1k.jpg")
    broken = pixels(src % {"albedo": "diff", "normal": "nor_gl", "orm": "ao"}[k])
    if k == "albedo":
        c = linear(broken[..., :3])
        broken[..., :3] = stored(c * CHUNK_TONE / (c @ LUMA).mean())
    elif k == "orm":
        broken[..., 1] = pixels(src % "rough")[..., 1]
        broken[..., 2] = 0.0
    a = np.concatenate([broken, poured])  # rows from the bottom
    a = image("concrete_" + k, a.reshape(LAYER, 2, LAYER // 2, 2, 4).mean((1, 3)), k != "albedo")
    a.pack()
    return a


def concrete_mat():
    m = tex_mat("broken_concrete", None)
    nodes, links = m.node_tree.nodes, m.node_tree.links
    bsdf = nodes["Principled BSDF"]
    nodes["Image Texture"].image = concrete("albedo")
    bump, orm = nodes.new("ShaderNodeTexImage"), nodes.new("ShaderNodeTexImage")
    bump.image, orm.image = concrete("normal"), concrete("orm")
    turn, split = nodes.new("ShaderNodeNormalMap"), nodes.new("ShaderNodeSeparateColor")
    links.new(bump.outputs["Color"], turn.inputs["Color"])
    links.new(turn.outputs["Normal"], bsdf.inputs["Normal"])
    links.new(orm.outputs["Color"], split.inputs["Color"])
    links.new(split.outputs["Green"], bsdf.inputs["Roughness"])
    links.new(split.outputs["Blue"], bsdf.inputs["Metallic"])
    return m


def rubble():
    chunk = piece("rock_07", "rock_07")
    decimate(chunk, 90)
    me = unit(chunk, "chunk").data
    while me.color_attributes:  # the scan's own colours would darken every piece
        me.color_attributes.remove(me.color_attributes[0])
    bm = bmesh.new()
    bm.from_mesh(me)
    flat = bm.faces.layers.int.new("flat")
    for at, out in (((0, 0, 0.26), (0.05, 0, 1)), ((0, 0, -0.24), (0, 0.07, -1)), ((0.3, 0, 0), (1, 0.2, 0.1)), ((0, -0.33, 0), (-0.25, -1, 0.1))):
        cut = bmesh.ops.bisect_plane(bm, geom=bm.verts[:] + bm.edges[:] + bm.faces[:], plane_co=at, plane_no=out, clear_outer=True)
        for f in bmesh.ops.holes_fill(bm, edges=[e for e in cut["geom_cut"] if isinstance(e, bmesh.types.BMEdge)])["faces"]:
            f[flat] = 1
    bmesh.ops.triangulate(bm, faces=bm.faces)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    lo = Vector([min(v.co[a] for v in bm.verts) for a in range(3)])
    size = Vector([max(v.co[a] for v in bm.verts) for a in range(3)]) - lo
    uv = bm.loops.layers.uv.active
    for f in bm.faces:  # laid on from the side it faces most
        f.smooth = True
        a = max(range(3), key=lambda i: abs(f.normal[i]))
        for loop in f.loops:
            p = [(loop.vert.co[i] - lo[i]) / size[i] for i in range(3) if i != a]
            loop[uv].uv = (0.02 + 0.96 * p[0], (0.51 if f[flat] else 0.01) + 0.48 * p[1])
    bm.faces.layers.int.remove(flat)
    bm.to_mesh(me)
    bm.free()
    me.use_auto_smooth = True
    me.auto_smooth_angle = math.radians(32.0)
    me.materials.clear()
    me.materials.append(concrete_mat())
    bar = copy(imp("modular_electricity_poles")["bolt_large"], "bar")
    bar.data.transform(Matrix.Rotation(math.pi / 2, 4, "X"))  # along z (Godot y: the bar's axis)
    decimate(bar, 60)
    export([unit(chunk, "chunk"), unit(bar, "rebar")], os.path.join(OUT, "rubble.glb"))


BIOMES = {"house": house, "cottage": lambda: house("cottage"), "dam": dam, "highway": lambda: modelled("highway", "block"),
    "shed": lambda: modelled("shed", "wall"), "stack": lambda: modelled("stack", "block", (0.0, 0.0, 9)),
    "tank": lambda: modelled("tank", "block", (-W / 2, -W / 2, 36))}
os.makedirs(OUT, exist_ok=True)
only = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
cells = {}
if not only:
    for style, k in KITS.items():
        kit(style, k)
        cells[style] = rendered(style)
    cars()
    street_props()
    roof("roof_ac", "exterior_aircon_unit", ["exterior_aircon_unit_rusted"], 600)
    roof("roof_mast", "modular_electricity_poles", ["preset_02_"], 900)
    tank()
if not only or "rubble" in only:
    rubble()
for style, make in BIOMES.items():
    if not only or style in only:
        make()
        cells[style] = rendered(style)
if not only or "house" in only:
    cells.update(("roof%d" % i, roof_cell(s)) for i, s in enumerate(WEAR["house_roof"][1]))
if not only or "towers" in only:
    for style, t in TOWERS.items():
        tower(style, t)
    bpy.ops.wm.read_factory_settings(use_empty=True)
    cells.update(tower_cells())
if cells:
    hlod(cells)
