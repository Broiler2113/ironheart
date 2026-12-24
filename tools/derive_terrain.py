"""Derives the terrain's shapes (spec v2.4 6.7: shape is layout, its surface
real materials).

    blender -b --factory-startup --python tools/derive_terrain.py -- [area | kit]...

The mountains round the maps (tools/fetch_world.py fetched the elevation;
far_terrain.gdshader draws them): for each area a line along the foot of the
range (`foot`, pixels of its sheet) is wrapped around a map of
1.5 km half size (HorizonWorld scales it for larger ones), the range rising
behind it. Writes assets/models/nature/horizon_<area>.glb (eight sectors) and
horizon_<area>_relief.png (across: the angle, up: outward; rg the normal in
that frame, b the height over `TOP`).

`kit`: assets/models/nature/terrain_kit.glb, what BiomeWorld stands on the map:
`crag` (a peak in the unit box, its foot at y 0) and `vent` (a 10 m cone with
lava in its crater) and `heap` (a collapsed building's rubble, in the unit
box: Building._rebuild_rubble), walls displaced by the relief of a real cliff scan
(Poly Haven "mountainside", tools/fetch_nature.py) and mapped with its
colours and finer relief (crag_albedo / crag_normal.jpg, mirrored tiles:
crag.gdshader); `pool` and `lake`, flat sheets of radius 1 with a natural
outline, UV.x the way from the middle to the shore.
"""
import bpy, math, os, sys
import numpy as np
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, "assets", "_source", "usgs_terrain")
OUT = os.path.join(ROOT, "assets", "models", "nature")
HALF = 1500.0  # m: the map the ring is made for
DEPTH = 2800.0  # m outward from the map's edge
ACROSS, OUTWARD, SECTORS = 1024, 56, 8  # mesh cells
TEX = (4096, 256)
TOP = 1000.0  # m: the relief map's full height
SEAM = 0.08  # share of the ring blended into its other end

# foot: the line the map's edge lies on; left: the range is on its left hand
# side walking along it; deep: px outward; tall: metres per real metre;
# flat: share of the depth that stays valley floor.
AREAS = {
    "alps": dict(foot=[(880, 40), (850, 300), (800, 560), (770, 800), (720, 1000), (590, 1260), (560, 1420), (480, 1640), (380, 1860)],
                 left=False, deep=270, tall=0.42, flat=0.1),
    "hills": dict(foot=[(240, 1220), (480, 1080), (700, 1010), (960, 1030), (1180, 1000), (1400, 850), (1620, 700), (1900, 560)],
                  left=False, deep=330, tall=0.26, flat=0.16),
    "mesa": dict(foot=[(180, 420), (640, 330), (1050, 560), (1480, 860), (1720, 500), (2080, 380), (2240, 900), (2300, 1250), (2650, 1500)],
                 left=False, deep=560, tall=0.75, flat=0.12),
    "volcano": dict(foot=[(760, 60), (720, 330), (800, 640), (840, 920), (900, 1160), (1060, 1330), (1080, 1620), (1010, 1900)],
                    left=False, deep=400, tall=0.52, flat=0.1),
}


def heights(area):
    im = bpy.data.images.load(os.path.join(SRC, area + ".png"))
    im.colorspace_settings.name = "Non-Color"
    w, h = im.size
    a = np.empty(w * h * 4, np.float32)
    im.pixels.foreach_get(a)
    a = np.round(a.reshape(h, w, 4)[::-1, :, :3] * 255.0)
    return a[..., 0] * 256 + a[..., 1] + a[..., 2] / 256 - 32768


def line(points, n):
    """n points evenly along a smooth curve through `points`, and its headings."""
    p = np.array(points, float)
    q = np.r_[[2 * p[0] - p[1]], p, [2 * p[-1] - p[-2]]]
    t = np.linspace(0, 1, 200, endpoint=False)[:, None]
    curve = np.concatenate([0.5 * (2 * q[i] + (q[i + 1] - q[i - 1]) * t + (2 * q[i - 1] - 5 * q[i] + 4 * q[i + 1] - q[i + 2]) * t ** 2
        + (3 * q[i] - q[i - 1] - 3 * q[i + 1] + q[i + 2]) * t ** 3) for i in range(1, len(q) - 2)] + [p[-1:]])
    s = np.r_[0, np.cumsum(np.hypot(*np.diff(curve, axis=0).T))]
    at = np.linspace(0, s[-1], n)
    c = np.c_[np.interp(at, s, curve[:, 0]), np.interp(at, s, curve[:, 1])]
    d = np.gradient(c, axis=0)
    k = n // 24  # smooth headings: the rows fan out instead of crossing
    d = np.stack([np.convolve(np.pad(d[:, i], k, mode="edge"), np.ones(2 * k + 1) / (2 * k + 1), "valid") for i in (0, 1)], 1)
    return c, d / np.hypot(*d.T)[:, None]


def sample(h, x, y):
    x, y = np.clip(x, 0, h.shape[1] - 1.001), np.clip(y, 0, h.shape[0] - 1.001)
    i, j = x.astype(int), y.astype(int)
    fx, fy = x - i, y - j
    return (h[j, i] * (1 - fx) + h[j, i + 1] * fx) * (1 - fy) + (h[j + 1, i] * (1 - fx) + h[j + 1, i + 1] * fx) * fy


def ring(area, across, outward):
    """Heights (m) over (angle, outward), closed: row k's last column meets its first."""
    a = AREAS[area]
    h = heights(area)
    n = across + int(across * SEAM)
    c, d = line(a["foot"], n)
    side = np.c_[d[:, 1], -d[:, 0]] if a["left"] else np.c_[-d[:, 1], d[:, 0]]
    t = np.linspace(0, 1, outward)
    z = sample(h, c[:, 0] + side[:, 0] * t[:, None] * a["deep"], c[:, 1] + side[:, 1] * t[:, None] * a["deep"])
    floor = np.percentile(z[: max(int(outward * 0.15), 2)], 30, axis=0)
    k = n // 16
    z = z - np.convolve(np.pad(floor, k, mode="edge"), np.ones(2 * k + 1) / (2 * k + 1), "valid")
    f = n - across  # the first f columns are blended under the last ones
    w = np.linspace(0, 1, f)
    w = w * w * (3 - 2 * w)
    z[:, -f:] = z[:, -f:] * (1 - w) + z[:, :f] * w
    z = z[:, f:] * a["tall"]
    rise = np.clip((t - a["flat"] * 0.4) / a["flat"], 0, 1)
    rise = (rise * rise * (3 - 2 * rise))[:, None]
    return np.maximum(z, 0) * rise + 45.0 * t[:, None] ** 2 * rise + 0.4  # over the ground's plane


def place(across, outward, closed):
    ang = np.arange(across + closed) / across * math.tau
    r0 = HALF / np.maximum(np.abs(np.cos(ang)), np.abs(np.sin(ang)))  # the map is square
    r = r0 + np.linspace(0, 1, outward)[:, None] * DEPTH
    return ang, r * np.cos(ang), r * np.sin(ang)


def derive(area):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    # The relief map, from the data at the texture's own resolution.
    w, o = TEX
    z = ring(area, w, o)
    _ang, x, y = place(w, o, 0)
    step = lambda v, ax: np.roll(v, -1, ax) - np.roll(v, 1, ax) if ax else np.gradient(v, axis=0) * 2
    along = np.hypot(step(x, 1), step(y, 1))
    out = np.hypot(step(x, 0), step(y, 0))
    n = np.dstack([-step(z, 1) / along, -step(z, 0) / out, np.ones_like(z)])
    n /= np.linalg.norm(n, axis=-1, keepdims=True)
    px = np.dstack([n[..., 0] * 0.5 + 0.5, n[..., 1] * 0.5 + 0.5, np.clip(z / TOP, 0, 1), np.ones_like(z)])
    im = bpy.data.images.new("relief", w, o, alpha=False)
    im.colorspace_settings.name = "Non-Color"
    im.pixels.foreach_set(px.astype(np.float32).reshape(-1))
    im.filepath_raw = os.path.join(OUT, "horizon_%s_relief.png" % area)
    im.file_format = "PNG"
    im.save()
    # The mesh, in sectors so the view culls most of it.
    z = ring(area, ACROSS, OUTWARD + 1)
    z = np.c_[z, z[:, 0]]
    ang, x, y = place(ACROSS, OUTWARD + 1, 1)
    per = ACROSS // SECTORS
    objs = []
    for s in range(SECTORS):
        cols = slice(s * per, (s + 1) * per + 1)
        co = np.dstack([x[:, cols], y[:, cols], z[:, cols]])
        rows, c = co.shape[:2]
        i = np.arange(rows * c).reshape(rows, c)
        quads = np.stack([i[:-1, :-1], i[1:, :-1], i[1:, 1:], i[:-1, 1:]], -1).reshape(-1, 4)
        me = bpy.data.meshes.new("sector_%d" % s)
        me.from_pydata(co.reshape(-1, 3).tolist(), [], quads.tolist())
        u, v = np.meshgrid(np.arange(cols.start, cols.stop) / ACROSS, np.linspace(0, 1, rows))
        li = np.empty(len(me.loops), np.int32)
        me.loops.foreach_get("vertex_index", li)
        me.uv_layers.new(name="UVMap").data.foreach_set("uv", np.c_[u.reshape(-1), v.reshape(-1)][li].astype(np.float32).reshape(-1))
        me.polygons.foreach_set("use_smooth", np.ones(len(me.polygons), bool))
        ob = bpy.data.objects.new(me.name, me)
        bpy.context.scene.collection.objects.link(ob)
        ob.select_set(True)
        objs.append(ob)
    up = np.array([p.normal.z for p in objs[0].data.polygons])
    assert up.mean() > 0, "the ring faces up"
    path = os.path.join(OUT, "horizon_%s.glb" % area)
    bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", use_selection=True, export_materials="NONE")
    for p, importer, kind, params in ((path, "scene", "PackedScene", "meshes/generate_lods=false"),
            (path[:-4] + "_relief.png", "texture", "CompressedTexture2D", "compress/mode=2\ncompress/high_quality=true\nmipmaps/generate=true")):
        imported(p, importer, kind, params)
    print("DERIVED horizon_%s: %d triangles, up to %.0f m, half of the ring over %.0f m" % (area, ACROSS * OUTWARD * 2, z.max(),
        np.median(z.max(0))))


SCAN = 1024  # px across the cliff scan
DIP = math.radians(-43)  # its layers run down to the right by this: laid level here


def cliff():
    """The cliff scan seen from the front: relief (m, outward, without its
    lean) and colour, bottom row first."""
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=os.path.join(ROOT, "assets", "_source", "ph_mountainside", "mountainside.gltf"))
    ob = next(o for o in bpy.data.objects if o.type == "MESH")
    me = ob.data
    me.transform(ob.matrix_world)
    me.calc_loop_triangles()
    co = np.empty(len(me.vertices) * 3, np.float32)
    me.vertices.foreach_get("co", co)
    co = co.reshape(-1, 3)
    vi = np.empty(len(me.loop_triangles) * 3, np.int32)
    me.loop_triangles.foreach_get("vertices", vi)
    li = np.empty(len(me.loop_triangles) * 3, np.int32)
    me.loop_triangles.foreach_get("loops", li)
    uv = np.empty(len(me.loops) * 2, np.float32)
    me.uv_layers.active.data.foreach_get("uv", uv)
    tri, tuv = co[vi].reshape(-1, 3, 3), uv.reshape(-1, 2)[li].reshape(-1, 3, 2)
    tree = BVHTree.FromPolygons(co.tolist(), vi.reshape(-1, 3).tolist(), all_triangles=True)
    lo, hi = np.percentile(co, 12, 0), np.percentile(co, (98, 98, 86), 0).diagonal()  # inside its torn rim
    n = SCAN
    mid, half = (lo + hi) / 2, min(hi[0] - lo[0], hi[2] - lo[2]) / 2 * 0.8
    steps = np.linspace(-half, half, n)
    hit, at = np.full((n, n), -1), np.zeros((n, n, 3))
    for j, b in enumerate(steps):
        for i, a in enumerate(steps):
            x, z = mid[0] + a * math.cos(DIP) - b * math.sin(DIP), mid[2] + a * math.sin(DIP) + b * math.cos(DIP)
            p, _n, k, _d = tree.ray_cast((x, -20, z), (0, 1, 0))
            if p is not None:
                hit[j, i], at[j, i] = k, p
    miss = hit < 0
    while miss.any():  # the scan's torn rim: the nearest hit
        for ax in (0, 1):
            for by in (1, -1):
                take = miss & ~np.roll(miss, by, ax)
                hit[take], at[take] = np.roll(hit, by, ax)[take], np.roll(at, by, ax)[take]
                miss = hit < 0
    a, b, c = (tri[hit.ravel()][:, k] for k in range(3))
    p = at.reshape(-1, 3)
    v0, v1, v2 = b - a, c - a, p - a
    d00, d01, d11, d20, d21 = ((u * w).sum(1) for u, w in ((v0, v0), (v0, v1), (v1, v1), (v2, v0), (v2, v1)))
    den = np.maximum(d00 * d11 - d01 * d01, 1e-12)
    v, w = np.clip((d11 * d20 - d01 * d21) / den, 0, 1), np.clip((d00 * d21 - d01 * d20) / den, 0, 1)
    t = tuv[hit.ravel()]
    q = t[:, 0] * (1 - v - w)[:, None] + t[:, 1] * v[:, None] + t[:, 2] * w[:, None]
    im = bpy.data.images.load(os.path.join(ROOT, "assets", "_source", "ph_mountainside", "textures", "mountainside_diff_1k.jpg"))
    px = np.empty(im.size[0] * im.size[1] * 4, np.float32)
    im.pixels.foreach_get(px)
    px = px.reshape(im.size[1], im.size[0], 4)
    col = px[(q[:, 1] % 1 * im.size[1]).astype(int) % im.size[1], (q[:, 0] % 1 * im.size[0]).astype(int) % im.size[0], :3].reshape(n, n, 3)
    g = np.linspace(-1, 1, n)
    base = np.c_[np.repeat(g, n), np.tile(g, n), np.ones(n * n)]
    out = -at[..., 1].ravel()
    out -= base @ np.linalg.lstsq(base, out, rcond=None)[0]
    return out.reshape(n, n), col


def blur(h, r):
    for ax in (0, 1):
        for _ in range(3):
            pad = np.pad(h, [(r, r) if k == ax else (0, 0) for k in (0, 1)], mode="reflect")
            s = np.cumsum(np.insert(pad, 0, 0, ax), ax)
            h = (np.take(s, range(2 * r + 1, s.shape[ax]), ax) - np.take(s, range(0, s.shape[ax] - 2 * r - 1), ax)) / (2 * r + 1)
    return h


def fold(v):
    return np.abs(np.mod(v, 2.0) - 1.0)  # mirrored tiles, as crag.gdshader does


def tower(name, h, power, columns, tiles, profile, amount):
    """A closed wall round a rounded square: `profile` lists (half size, height,
    tiles up) from the foot; `h` pushes it out by `amount`. Half way up, the
    rows follow the rock's layers."""
    n = h.shape[0]
    ang = np.arange(columns + 1) / columns * math.tau
    sq = (np.abs(np.cos(ang)) ** power + np.abs(np.sin(ang)) ** power) ** (-1.0 / power)
    u = ang / math.tau * tiles + 0.22 * np.sin(3 * ang)
    bend = 0.13 * np.sin(ang + 1.0) + 0.07 * np.sin(2 * ang)  # so the mirrored tiles do not show
    top = max(z for _half, z, _up in profile)
    per = next(up / z for _half, z, up in profile if z > 0)  # tiles a unit of height
    co, uvs = [], []
    for half, z, up in profile:
        sway = 4 * z / top * (1 - z / top)
        z = np.full_like(ang, z) - bend / per * sway
        v = up + bend * (1 - sway)
        near = sample(h, fold(u) * (n - 1), fold(v) * (n - 1))
        far = sample(h, fold(u / 3) * (n - 1), fold(v / 3) * (n - 1))
        push = np.clip((near + 1.6 * far) * amount, -0.9 * abs(amount), 1.4 * abs(amount)) * min(half * 4, 1.0)
        r = half * sq + push
        co.append(np.c_[r * np.cos(ang), r * np.sin(ang), z + push * np.where(z > 0, 0.6, 0.0)])
        uvs.append(np.c_[u, v])
    rows, c = len(profile), columns + 1
    i = np.arange(rows * c).reshape(rows, c)
    quads = np.stack([i[:-1, :-1], i[:-1, 1:], i[1:, 1:], i[1:, :-1]], -1).reshape(-1, 4)
    return add(name, np.concatenate(co), quads, np.concatenate(uvs))


def add(name, co, quads, uv):
    me = bpy.data.meshes.new(name)
    me.from_pydata(co.tolist(), [], quads.tolist())
    li = np.empty(len(me.loops), np.int32)
    me.loops.foreach_get("vertex_index", li)
    me.uv_layers.new(name="UVMap").data.foreach_set("uv", uv[li].astype(np.float32).ravel())
    me.polygons.foreach_set("use_smooth", np.ones(len(me.polygons), bool))
    ob = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(ob)
    return ob


def sheet(name, power, wobble, seed):
    rnd = np.random.default_rng(seed)
    ang = np.arange(72) / 72 * math.tau
    r = (np.abs(np.cos(ang)) ** power + np.abs(np.sin(ang)) ** power) ** (-1.0 / power)
    r = r * (1 + wobble * sum(rnd.normal() / k ** 0.8 * np.sin(k * ang + rnd.uniform(0, math.tau)) for k in range(2, 9)))
    r = r / np.abs(np.r_[r * np.cos(ang), r * np.sin(ang)]).max()  # inside the unit square
    shares = (0.0, 0.45, 0.75, 0.9, 1.0)
    co = np.concatenate([np.c_[r * s * np.cos(ang), r * s * np.sin(ang), np.zeros_like(ang)] for s in shares])
    i = np.arange(len(co)).reshape(len(shares), -1)
    j = np.roll(i, -1, 1)
    quads = np.stack([i[:-1], i[1:], j[1:], j[:-1]], -1).reshape(-1, 4)
    return add(name, co, quads, np.c_[np.repeat(shares, len(ang)), np.zeros(len(co))])


def picture(name, px):
    n = px.shape[0]
    im = bpy.data.images.new(name, n, n, alpha=False)
    im.colorspace_settings.name = "Non-Color"  # written as they are
    im.pixels.foreach_set(np.dstack([px, np.ones((n, n))]).astype(np.float32).ravel())
    im.filepath_raw = os.path.join(OUT, name + ".jpg")
    im.file_format = "JPEG"
    im.save(quality=94)
    imported(im.filepath_raw, "texture", "CompressedTexture2D", "compress/mode=2\ncompress/normal_map=%d\nmipmaps/generate=true" % name.endswith("normal"))


def imported(p, importer, kind, params):
    if not os.path.exists(p + ".import"):
        with open(p + ".import", "w") as f:
            f.write('[remap]\n\nimporter="%s"\ntype="%s"\n\n[params]\n\n%s\n' % (importer, kind, params))


def kit():
    h, col = cliff()
    bpy.ops.wm.read_factory_settings(use_empty=True)
    n = h.shape[0]
    fine = h - blur(h, n // 40)  # the mesh carries the rest
    px = 10.0 / n
    slope = np.dstack([-np.gradient(fine, axis=1) / px, -np.gradient(fine, axis=0) / px, np.ones_like(h)])
    slope /= np.linalg.norm(slope, axis=2, keepdims=True)
    picture("crag_albedo", col)
    picture("crag_normal", slope * 0.5 + 0.5)
    soft = blur(h, n // 64)
    # A block-sized peak: 60 m wide, 50 m tall at 40 m a tile, its top 0.35 of its foot.
    # Its walls stand steeper than that and step back at ledges.
    size, tall, tile, top = 60.0, 50.0, 40.0, 0.35
    foot, x, y = (0.0, 0.14, 0.3, 0.41, 0.6, 0.79, 0.9, 1.0), [], []
    for a, b in zip(foot, foot[1:]):
        x += [a, a + 0.8 * (b - a)]
        y += [a, a + 0.12 * (b - a)]
    x, y = x + [1.0], y + [1.0]
    side = [(0.5 * (1 - (1 - top) * np.interp(t, x, y)), t, t * tall / tile) for t in np.unique(np.r_[x, np.linspace(0, 1, 40)])]
    cap = [(0.5 * top * s, 1.0, tall / tile + 0.5 * top * size * (1 - s) / tile) for s in (0.8, 0.55, 0.3, 0.12, 0.0)]
    crag = tower("crag", soft, 4.0, 128, 6, side + cap, 3.2 / size)
    # The vent: 24 m across, 10 m tall, a crater with lava in it.
    side = [(12.0 * (1 - t) + 4.4 * t, 10.0 * t, t * 1.2) for t in np.linspace(0, 1, 14)]
    side += [(4.0, 10.1, 1.25), (3.4, 9.4, 1.3), (2.9, 8.4, 1.4), (2.6, 7.4, 1.5)]
    vent = tower("vent", soft, 2.6, 64, 4, side, 1.1)
    lava = sheet("vent_lava", 2.0, 0.05, 3)
    lava.data.transform(Matrix.Translation((0, 0, 8.3)) @ Matrix.Diagonal((4.2, 4.2, 1, 1)))
    # A mound over 28 m of footprint, its top 0.38 of its foot.
    side = [(0.5 * (1 - 0.62 * t), t, t * 0.6) for t in np.linspace(0, 1, 9)]
    cap = [(0.19 * s, 1.0, 0.6 + 0.19 * (1 - s)) for s in (0.7, 0.35, 0.0)]
    heap = tower("heap", soft, 5.0, 44, 4, side + cap, 1.6 / 28.0)
    objs = [crag, vent, lava, heap, sheet("pool", 2.0, 0.07, 11), sheet("lake", 5.0, 0.035, 5)]
    assert all(sum(p.normal.z * p.area for p in o.data.polygons) > 0 for o in objs[4:]), "the sheets face up"
    out = sum(p.normal.dot(Vector((p.center.x, p.center.y, 0))) * p.area for p in crag.data.polygons)
    assert out > 0, "the crag faces out"
    path = os.path.join(OUT, "terrain_kit.glb")
    bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", export_materials="NONE")
    imported(path, "scene", "PackedScene", "meshes/generate_lods=true\nmeshes/ensure_tangents=true")
    for o in objs:
        print("DERIVED %-10s %6d triangles  %s" % (o.name, sum(len(p.vertices) - 2 for p in o.data.polygons), tuple(round(v, 2) for v in o.dimensions)))


for area in (sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []) or list(AREAS) + ["kit"]:
    kit() if area == "kit" else derive(area)
