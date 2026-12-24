"""Derive the game's trees (spec v2.4 R8: derived processing of real models)
from the Poly Haven trees tools/fetch_nature.py fetched.

    blender -b --factory-startup --python tools/derive_nature.py -- <name>...

A film-quality tree has millions of triangles, so each becomes what games
draw: its own trunk, decimated, and its crown as cards. The crown's twigs and
leaves are grouped into clusters where they grow, each cluster is laid flat
and rendered from its two broadest sides, and two cards wearing those pictures
stand where it stood. `LOD_Cards` (two crossed pictures of the whole tree)
replaces it far away. Everything wears one atlas: `<name>_albedo.png` (alpha:
the cut-out) and `<name>_normal.png`. Vertex colour: rgb how much sky reaches
that spot through the crown, a: 1 on leaves (season tint, wind).
"""
import bpy, os, sys, math, tempfile
import numpy as np

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, "assets", "_source")
OUT = os.path.join(ROOT, "assets", "models", "nature")
SIZE = 2048  # atlas px
SHELF = 512  # px: the first shelf holds the trunk's texture and the whole-tree pictures
PAD = 4  # px around a picture
RNG = np.random.default_rng(7)

# src: Poly Haven id; keep: object name prefix; trunk: the material whose mesh
# stays geometry (triangle budget); drop: materials left out; clusters: crown
# cards are 2 per cluster; reach: how far a cluster stretches along (radial,
# around, up) the trunk; height (m); paint: multiplies the pictures' colour.
TREES = {
    "tree_fir": dict(src="fir_tree_01", keep="fir_tree_01_a", trunk="fir_tree_01_trunk_a", budget=300, clusters=190,
                     reach=(2.2, 0.9, 0.55), height=19.0),
    "tree_burnt": dict(src="fir_tree_01", keep="fir_tree_01_a", trunk="fir_tree_01_trunk_a", budget=300, clusters=70,
                       reach=(2.2, 0.9, 0.55), height=17.0, drop=["fir_tree_01_twig"], paint=(0.2, 0.18, 0.17)),
    "tree_broadleaf": dict(src="tree_small_02", keep="", trunk="tree_small_02_trunk", budget=750, clusters=170,
                           reach=(1.0, 1.0, 1.0), height=12.0),
    "tree_swamp": dict(src="island_tree_02", keep="", trunk="island_tree_02", budget=700, clusters=170,
                       reach=(1.0, 1.0, 1.0), height=13.0),
    "tree_quiver": dict(src="quiver_tree_01", keep="", trunk="quiver_tree_01_trunk", budget=500, clusters=26,
                        reach=(1.0, 1.0, 1.0), height=8.0),
}


def read(pid, keep):
    """Every triangle of the source: corners (n,3,3), uvs (n,3,2), material
    index (n), the materials' images by name."""
    folder = os.path.join(SRC, "ph_" + pid)
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=os.path.join(folder, pid + "_1k.gltf"))
    p, u, mats, mi = [], [], [], []
    for o in [o for o in bpy.context.scene.objects if o.type == "MESH" and o.name.startswith(keep)]:
        m = o.data
        co = np.empty(len(m.vertices) * 3, np.float32)
        m.vertices.foreach_get("co", co)
        co = np.c_[co.reshape(-1, 3), np.ones(len(m.vertices), np.float32)] @ np.array(o.matrix_world, np.float32).T
        li = np.empty(len(m.loops), np.int32)
        m.loops.foreach_get("vertex_index", li)
        uv = np.empty(len(m.loops) * 2, np.float32)
        m.uv_layers[0].data.foreach_get("uv", uv)
        k = np.empty(len(m.polygons), np.int32)
        m.polygons.foreach_get("material_index", k)
        p.append(co[li.reshape(-1, 3), :3])
        u.append(uv.reshape(-1, 3, 2))
        mi.append(k + len(mats))
        mats += [s.name.split(".")[0] for s in m.materials]
    images = {}
    for m in bpy.data.materials:
        if m.node_tree:
            for n in m.node_tree.nodes:
                if n.type == "TEX_IMAGE":
                    kind = "normal" if "_nor" in n.image.name else ("rough" if "_rough" in n.image.name or "_arm" in n.image.name else "albedo")
                    images[(m.name.split(".")[0], kind)] = n.image
                    cut = os.path.join(folder, "textures", os.path.basename(n.image.filepath).replace("_diff_1k.jpg", "_alpha_1k.png"))
                    if kind == "albedo" and cut.endswith(".png") and os.path.exists(cut):
                        images[(m.name.split(".")[0], "cut")] = bpy.data.images.load(cut)
    return np.concatenate(p), np.concatenate(u), np.concatenate(mi), mats, images


def new_mesh(name, tris, uvs, slots, materials, attrs={}):
    """An object of loose triangles; attrs: name -> per corner floats."""
    me = bpy.data.meshes.new(name)
    n = len(tris)
    me.vertices.add(n * 3)
    me.vertices.foreach_set("co", tris.reshape(-1).astype(np.float32))
    me.loops.add(n * 3)
    me.loops.foreach_set("vertex_index", np.arange(n * 3, dtype=np.int32))
    me.polygons.add(n)
    me.polygons.foreach_set("loop_start", np.arange(0, n * 3, 3, dtype=np.int32))
    me.uv_layers.new(name="UVMap").data.foreach_set("uv", uvs.reshape(-1).astype(np.float32))
    for m in materials:
        me.materials.append(m)
    me.polygons.foreach_set("material_index", slots.astype(np.int32))
    for a, v in attrs.items():
        me.attributes.new(a, "FLOAT", "POINT").data.foreach_set("value", v.reshape(-1).astype(np.float32))
    me.update()
    o = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(o)
    return o


def cluster(c, n, reach):
    """k-means of the crown's triangle centres in stretched trunk coordinates:
    conifer boughs run long outward, narrow around and flat."""
    if reach[0] == reach[1]:
        f = c.copy()
    else:
        ang, r = np.arctan2(c[:, 1], c[:, 0]), np.hypot(c[:, 0], c[:, 1])
        around = np.median(r) / reach[1]
        f = np.c_[np.cos(ang) * around, np.sin(ang) * around, r / reach[0], c[:, 2] / reach[2]]
    pick = f[RNG.choice(len(f), min(40000, len(f)), replace=False)]
    k = [pick[0]]
    d = ((pick - k[0]) ** 2).sum(1)
    for _ in range(n - 1):  # k-means++ start
        k.append(pick[RNG.choice(len(pick), p=d / d.sum())])
        d = np.minimum(d, ((pick - k[-1]) ** 2).sum(1))
    k = np.array(k)

    def nearest(x):
        out = np.empty(len(x), np.int32)
        for s in range(0, len(x), 100000):
            q = x[s:s + 100000]
            out[s:s + 100000] = ((q ** 2).sum(1)[:, None] - 2 * q @ k.T + (k ** 2).sum(1)).argmin(1)
        return out
    for _ in range(12):
        near = nearest(pick)
        for j in range(n):
            if (near == j).any():
                k[j] = pick[near == j].mean(0)
    return nearest(f)


def pack(sizes, w, h):
    """Shelf-packs (w, h) metre rects into w x h px at the largest scale that
    fits: (px per metre, [(x, y)])."""
    order = np.argsort(-sizes[:, 1])
    lo, hi, best = 1.0, 4000.0, None
    for _ in range(40):
        s = (lo + hi) / 2
        px = np.ceil(sizes * s) + PAD * 2
        at, x, y, row, ok = np.zeros((len(sizes), 2)), 0, 0, 0, True
        for i in order:
            if x + px[i, 0] > w:
                x, y, row = 0, y + row, 0
            if px[i, 0] > w or y + px[i, 1] > h:
                ok = False
                break
            at[i] = (x + PAD, y + PAD)
            x += px[i, 0]
            row = max(row, px[i, 1])
        lo, hi, best = (s, hi, (s, at)) if ok else (lo, s, best)
    return best


def flat_material(image, cut, paint):
    """The source texture as plain light, times each corner's `shade`, cut out
    by the leaf's alpha map."""
    m = bpy.data.materials.new("flat")
    m.use_nodes = True
    t = m.node_tree
    t.nodes.clear()
    tex, shade, mul, tint, emi, out = [t.nodes.new(x) for x in ("ShaderNodeTexImage", "ShaderNodeAttribute", "ShaderNodeVectorMath",
        "ShaderNodeVectorMath", "ShaderNodeEmission", "ShaderNodeOutputMaterial")]
    tex.image = image
    shade.attribute_name = "shade"
    mul.operation = tint.operation = "MULTIPLY"
    tint.inputs[1].default_value = paint
    t.links.new(tex.outputs["Color"], mul.inputs[0])
    t.links.new(shade.outputs["Fac"], mul.inputs[1])
    t.links.new(mul.outputs[0], tint.inputs[0])
    t.links.new(tint.outputs[0], emi.inputs["Color"])
    if cut:
        clear, mix, gt, hole = [t.nodes.new(x) for x in ("ShaderNodeBsdfTransparent", "ShaderNodeMixShader", "ShaderNodeMath", "ShaderNodeTexImage")]
        cut.colorspace_settings.name = "Non-Color"
        hole.image = cut
        gt.operation = "GREATER_THAN"
        gt.inputs[1].default_value = 0.4
        t.links.new(hole.outputs["Color"], gt.inputs[0])
        t.links.new(gt.outputs[0], mix.inputs[0])
        t.links.new(clear.outputs[0], mix.inputs[1])
        t.links.new(emi.outputs[0], mix.inputs[2])
        t.links.new(mix.outputs[0], out.inputs["Surface"])
    else:
        t.links.new(emi.outputs[0], out.inputs["Surface"])
    return m


def picture(objs, tmp):
    """Renders the flat layout (1 unit = 1 px, seen from above): colour with
    alpha and the normals, both SIZE x SIZE, row 0 at the bottom."""
    s = bpy.context.scene
    for o in s.collection.objects:
        o.hide_render = o not in objs
    s.render.engine = "CYCLES"
    s.cycles.samples = 24
    s.cycles.use_denoising = False
    s.cycles.use_adaptive_sampling = False
    s.cycles.max_bounces = 0
    s.cycles.transparent_max_bounces = 48
    s.cycles.pixel_filter_type = "BOX"
    s.render.film_transparent = True
    s.render.resolution_x = s.render.resolution_y = SIZE
    s.render.resolution_percentage = 100
    s.view_settings.view_transform = "Raw"
    vl = s.view_layers[0]
    vl.use_pass_normal = True
    cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
    s.collection.objects.link(cam)
    s.camera = cam
    cam.data.type = "ORTHO"
    cam.data.ortho_scale = SIZE
    cam.data.clip_end = 100000
    cam.location = (SIZE / 2, SIZE / 2, 50000)
    s.use_nodes = True
    s.node_tree.nodes.clear()
    rl = s.node_tree.nodes.new("CompositorNodeRLayers")
    fo = s.node_tree.nodes.new("CompositorNodeOutputFile")
    fo.base_path = tmp
    fo.format.file_format = "OPEN_EXR"
    fo.format.color_depth = "32"
    fo.format.color_mode = "RGBA"
    fo.file_slots.clear()
    for slot, sock in (("rgba", "Image"), ("nrm", "Normal")):
        fo.file_slots.new(slot)
        s.node_tree.links.new(rl.outputs[sock], fo.inputs[slot])
    bpy.ops.render.render()
    out = []
    for slot in ("rgba", "nrm"):
        im = bpy.data.images.load(os.path.join(tmp, slot + "%04d.exr" % s.frame_current), check_existing=False)
        im.colorspace_settings.name = "Non-Color"
        a = np.empty(SIZE * SIZE * 4, np.float32)
        im.pixels.foreach_get(a)
        out.append(a.reshape(SIZE, SIZE, 4))
        bpy.data.images.remove(im)
    return out


def image_pixels(im, w, h):
    """An image's pixels resized to w x h (area average), as stored."""
    im = im.copy()
    im.scale(w, h)
    a = np.empty(w * h * 4, np.float32)
    im.pixels.foreach_get(a)
    return a.reshape(h, w, 4)


def save_png(a, path, alpha):
    im = bpy.data.images.new("out", SIZE, SIZE, alpha=alpha)
    im.colorspace_settings.name = "Non-Color"
    im.pixels.foreach_set(np.clip(a, 0, 1).astype(np.float32).reshape(-1))
    im.filepath_raw = path
    im.file_format = "PNG"
    im.save()


def spread(rgb, a):
    """Pushes the colours of covered pixels out into the empty ones, so the
    smaller mipmaps do not pull in black at the edges."""
    w = (a > 0.02).astype(np.float32)
    c = rgb * w[..., None]
    levels = []
    while c.shape[0] > 1:
        levels.append((c, w))
        c = c.reshape(c.shape[0] // 2, 2, c.shape[1] // 2, 2, 3).sum((1, 3))
        w = w.reshape(w.shape[0] // 2, 2, w.shape[1] // 2, 2).sum((1, 3))
        c, w = c / np.maximum(w, 1)[..., None], np.minimum(w, 1)
        c = c * w[..., None]
    fill = c
    for c, w in reversed(levels):
        fill = fill.repeat(2, 0).repeat(2, 1)
        fill = np.where(w[..., None] > 0, c / np.maximum(w, 1e-6)[..., None], fill)
    return fill


def openness(at, c, area, lo, hi):
    """The share of the sky each point sees through the crown (leaf area in a
    voxel grid, marched along directions of the upper half and the sides)."""
    n = 24
    cell = (hi - lo).max() / n
    g = np.zeros((n + 1,) * 3, np.float32)
    i = np.clip(((c - lo) / cell).astype(int), 0, n)
    np.add.at(g, (i[:, 0], i[:, 1], i[:, 2]), area / cell ** 2)
    dirs = []
    for e in (0.0, 0.5, 1.0, 1.4):
        for k in range(8):
            dirs.append((math.cos(e) * math.cos(k * math.tau / 8 + e), math.cos(e) * math.sin(k * math.tau / 8 + e), math.sin(e)))
    see = np.zeros(len(at))
    for d in np.array(dirs):
        depth = np.zeros(len(at))
        for step in range(1, n):
            q = ((at + d * cell * step - lo) / cell).astype(int)
            ok = ((q >= 0) & (q <= n)).all(1)
            depth[ok] += g[q[ok, 0], q[ok, 1], q[ok, 2]]
        see += np.exp(-0.22 * depth)
    return see / len(dirs)


def shaded(at, c, area, lo, hi):
    """`openness` for millions of points: read off a grid, each point from a
    random one of the grid points around it (blends them like a dither)."""
    n = 28
    cell = (hi - lo).max() / (n - 1)
    ax = np.arange(n) * cell
    grid = openness(np.stack(np.meshgrid(ax, ax, ax, indexing="ij"), -1).reshape(-1, 3) + lo, c, area, lo, hi).reshape(n, n, n)
    i = np.clip(((at - lo) / cell + RNG.random(at.shape)).astype(int), 0, n - 1)
    return grid[i[:, 0], i[:, 1], i[:, 2]]


def import_as(path, importer, kind, params):
    """Godot's import settings for a new file (it fills in the rest)."""
    if not os.path.exists(path + ".import"):
        with open(path + ".import", "w") as f:
            f.write('[remap]\n\nimporter="%s"\ntype="%s"\n\n[params]\n\n%s\n' % (importer, kind, params))


def trunk_mesh(tris, uvs, budget, box):
    """The trunk decimated to `budget`, its uvs moved into the atlas `box`."""
    o = new_mesh("trunk", tris, uvs, np.zeros(len(tris)), [])
    bpy.context.view_layer.objects.active = o
    o.select_set(True)
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.mesh.remove_doubles(threshold=0.0001)
    bpy.ops.object.mode_set(mode="OBJECT")
    for _ in range(5):
        n = sum(len(p.vertices) - 2 for p in o.data.polygons)
        if n <= budget * 1.15:
            break
        mod = o.modifiers.new("decimate", "DECIMATE")
        mod.ratio = budget / n
        mod.use_collapse_triangulate = True
        bpy.ops.object.modifier_apply(modifier=mod.name)
    uv = np.empty(len(o.data.loops) * 2, np.float32)
    o.data.uv_layers[0].data.foreach_get("uv", uv)
    uv = np.clip(uv.reshape(-1, 2), 0, 1) * (box[2] - 2) + (box[0] + 1, box[1] + 1)
    o.data.uv_layers[0].data.foreach_set("uv", (uv / SIZE).astype(np.float32).reshape(-1))
    return o


def finish(o, colors):
    """Vertex colours (per loop), one material name, smooth shading."""
    at = o.data.color_attributes.new("Color", "FLOAT_COLOR", "CORNER")
    at.data.foreach_set("color", colors.astype(np.float32).reshape(-1))
    o.data.color_attributes.active_color = at
    o.data.materials.clear()
    o.data.materials.append(bpy.data.materials.get("tree") or bpy.data.materials.new("tree"))
    o.data.polygons.foreach_set("material_index", np.zeros(len(o.data.polygons), np.int32))
    o.data.polygons.foreach_set("use_smooth", np.ones(len(o.data.polygons), bool))


def cards(name, rects, boxes, normals):
    """Quads: rects (n,4,3) corners, boxes (n,4) px (x, y, w, h) in the atlas."""
    n = len(rects)
    me = bpy.data.meshes.new(name)
    me.vertices.add(n * 4)
    me.vertices.foreach_set("co", rects.astype(np.float32).reshape(-1))
    me.loops.add(n * 4)
    me.loops.foreach_set("vertex_index", np.arange(n * 4, dtype=np.int32))
    me.polygons.add(n)
    me.polygons.foreach_set("loop_start", np.arange(0, n * 4, 4, dtype=np.int32))
    corner = np.array([(0, 0), (1, 0), (1, 1), (0, 1)])
    uv = (boxes[:, None, :2] + corner[None] * boxes[:, None, 2:]) / SIZE
    me.uv_layers.new(name="UVMap").data.foreach_set("uv", uv.astype(np.float32).reshape(-1))
    me.update()
    o = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(o)
    me.polygons.foreach_set("use_smooth", np.ones(n, bool))
    me.use_auto_smooth = True
    me.normals_split_custom_set(normals.reshape(-1, 3).tolist())
    return o


def derive(name, t):
    tris, uvs, mi, mats, images = read(t["src"], t["keep"])
    scale = t["height"] / np.ptp(tris[:, :, 2])
    base = tris[np.isin(mi, [i for i, m in enumerate(mats) if m == t["trunk"]])].reshape(-1, 3)
    low = base[base[:, 2] < base[:, 2].min() + 0.1 * np.ptp(base[:, 2])]
    tris = (tris - np.array([low[:, 0].mean(), low[:, 1].mean(), base[:, 2].min()], np.float32)) * scale  # the trunk's foot at the origin
    for o in list(bpy.data.objects):
        bpy.data.objects.remove(o)
    names = np.array(mats)[mi]
    is_trunk = names == t["trunk"]
    keep = ~is_trunk & ~np.isin(names, t.get("drop", []))
    ct, cu, cn = tris[keep], uvs[keep], names[keep]
    c = ct.mean(1)
    lab = cluster(c, t["clusters"], t["reach"])
    paint = t.get("paint", (1.0, 1.0, 1.0))
    kinds = sorted(set(cn)) + [t["trunk"]]
    flat = [flat_material(images[(k, "albedo")], images.get((k, "cut")), paint) for k in kinds]
    slot = np.searchsorted(kinds[:-1], cn)
    # Each cluster's two broadest faces: axes u (longest), v and the way it looks n.
    faces = []
    for j in range(t["clusters"]):
        ids = np.nonzero(lab == j)[0]
        if len(ids) < 8:
            continue
        q = c[ids]
        mid = q.mean(0)
        _w, ax = np.linalg.eigh(np.cov((q - mid).T))  # columns, thinnest first
        for u, v in ((ax[:, 2], ax[:, 1]), (ax[:, 2], ax[:, 0])):
            n = np.cross(u, v)
            if n[2] < 0:
                v, n = -v, -n
            a, b = (q - mid) @ u, (q - mid) @ v
            la, ha = np.percentile(a, (1, 99))
            lb, hb = np.percentile(b, (1, 99))
            faces.append((ids, mid + u * (la + ha) / 2 + v * (lb + hb) / 2, u, v, n, max(ha - la, 0.1) * 1.06, max(hb - lb, 0.1) * 1.06))
    ppm, spots = pack(np.array([(f[5], f[6]) for f in faces]), SIZE, SIZE - SHELF)
    # The flat layout: every cluster lying in its spot, two rounds so a
    # cluster's two pictures never share a render; the whole tree a third.
    rounds = [[], []]
    boxes = np.zeros((len(faces), 4))
    for i, (ids, o, u, v, n, w, h) in enumerate(faces):
        x, y = spots[i] + (0, SHELF)
        boxes[i] = (x, y, w * ppm, h * ppm)
        q = ct[ids] - o
        a, b, z = q @ u, q @ v, q @ n
        fits = (np.abs(a).max(1) < w / 2) & (np.abs(b).max(1) < h / 2)
        lo, hi = np.percentile(z, (2, 98))
        shade = np.clip((z - lo) / max(hi - lo, 1e-4), 0, 1) * 0.45 + 0.55  # deeper leaves are darker
        flat_tris = np.stack([(a + w / 2) * ppm + x, (b + h / 2) * ppm + y, z * ppm], -1)
        rounds[i % 2].append((flat_tris[fits], cu[ids][fits], slot[ids][fits], shade[fits]))
    lo3, hi3 = tris.reshape(-1, 3).min(0), tris.reshape(-1, 3).max(0)
    area = np.linalg.norm(np.cross(ct[:, 1] - ct[:, 0], ct[:, 2] - ct[:, 0]), axis=1) / 2
    whole, whole_boxes, x = [], [], SHELF  # the trunk's texture is the first box
    thin = RNG.random(len(ct)) < min(1.0, 1500000 / len(ct))  # at this size every third twig is plenty
    span = max(-lo3[0], hi3[0], -lo3[1], hi3[1]) * 2 * 1.02
    k = (SHELF - PAD * 2) / (hi3[2] * 1.01)
    k = min(k, (SIZE - SHELF - PAD * 4) / 2 / span)
    for ang in (0.0, math.pi / 2):
        u, n = np.array([math.cos(ang), math.sin(ang), 0]), np.array([math.sin(ang), -math.cos(ang), 0])
        for group, g_uv, g_slot in ((ct[thin], cu[thin], slot[thin]), (tris[is_trunk], uvs[is_trunk], np.full(is_trunk.sum(), len(kinds) - 1))):
            a, z = group @ u, group @ n
            whole.append((np.stack([(a + span / 2) * k + x + PAD, group[:, :, 2] * k + PAD, z * k], -1), g_uv, g_slot,
                (np.clip(z / span + 0.5, 0, 1) * 0.3 + 0.7) * shaded(group.reshape(-1, 3), c, area, lo3, hi3).reshape(-1, 3)))
        whole_boxes.append((x + PAD, PAD, span * k, hi3[2] * 1.01 * k))
        x += span * k + PAD * 2
    rgba, nrm = np.zeros((SIZE, SIZE, 4), np.float32), np.zeros((SIZE, SIZE, 4), np.float32)
    nrm[..., 2] = 1
    with tempfile.TemporaryDirectory() as tmp:
        for r in rounds + [whole]:
            o = new_mesh("flat", *[np.concatenate([p[k] for p in r]) for k in range(3)], flat, {"shade": np.concatenate([p[3] for p in r])})
            col, nor = picture([o], tmp)
            here = col[..., 3] > 0
            rgba[here], nrm[here] = col[here], nor[here]
            bpy.data.objects.remove(o)
    a = rgba[..., 3].copy()
    rgb = np.where(a[..., None] > 0, rgba[..., :3] / np.maximum(a, 1e-4)[..., None], 0)
    a = np.minimum(a * 1.7, 1)  # twigs thinner than a pixel stay in the cut-out
    n3 = nrm[..., :3] / np.maximum(np.linalg.norm(nrm[..., :3], axis=-1), 1e-6)[..., None]
    # The trunk keeps its own texture, in the first box.
    s = SHELF
    rgb = spread(rgb, a)
    rgb = np.where(rgb <= 0.0031308, rgb * 12.92, 1.055 * np.maximum(rgb, 1e-6) ** (1 / 2.4) - 0.055)  # to sRGB
    bark = image_pixels(images[(t["trunk"], "albedo")], s, s)[..., :3]
    rgb[:s, :s] = np.where(True, bark, 0) * (np.array(paint) ** (1 / 2.2))
    a[:s, :s] = 1
    enc = n3 * 0.5 + 0.5
    enc[a <= 0.02] = (0.5, 0.5, 1.0)
    enc[:s, :s] = image_pixels(images[(t["trunk"], "normal")], s, s)[..., :3]
    save_png(np.dstack([rgb, a]), os.path.join(OUT, name + "_albedo.png"), True)
    save_png(np.dstack([enc, np.ones_like(a)]), os.path.join(OUT, name + "_normal.png"), False)
    import_as(os.path.join(OUT, name + "_albedo.png"), "texture", "CompressedTexture2D",
        "compress/mode=2\nmipmaps/generate=true\nmipmaps/preserve_alpha_test_coverage=true\nmipmaps/alpha_test_threshold=0.5")
    import_as(os.path.join(OUT, name + "_normal.png"), "texture", "CompressedTexture2D", "compress/mode=2\nmipmaps/generate=true")
    # The game mesh: the trunk, the crown's cards, the far stand-in.
    crown = c.mean(0)
    half = np.percentile(np.abs(c - crown), 95, axis=0)

    def outward(p):
        d = (p - crown) / half
        d[..., 2] += 0.35  # crowns catch the light on top
        return d / np.maximum(np.linalg.norm(d, axis=-1, keepdims=True), 1e-6)

    trunk = trunk_mesh(tris[is_trunk], uvs[is_trunk], t["budget"], (0, 0, s))
    li = np.empty(len(trunk.data.loops), np.int32)
    trunk.data.loops.foreach_get("vertex_index", li)
    co = np.empty(len(trunk.data.vertices) * 3, np.float32)
    trunk.data.vertices.foreach_get("co", co)
    see = openness(co.reshape(-1, 3), c, area, lo3, hi3)[li]
    finish(trunk, np.c_[see, see, see, np.zeros(len(li))])
    corner = np.array([(-0.5, -0.5), (0.5, -0.5), (0.5, 0.5), (-0.5, 0.5)])
    quads = np.array([[o + u * w * cx + v * h * cy for cx, cy in corner] for _ids, o, u, v, _n, w, h in faces])
    crowns = cards("crown", quads, boxes, outward(quads.copy()))
    see = openness(quads.reshape(-1, 3), c, area, lo3, hi3)
    finish(crowns, np.c_[see, see, see, np.full(len(see), 0.0 if t.get("drop") else 1.0)])
    bpy.ops.object.select_all(action="DESELECT")
    trunk.select_set(True)
    crowns.select_set(True)
    bpy.context.view_layer.objects.active = trunk
    trunk.data.use_auto_smooth = True
    bpy.ops.object.join()
    trunk.name = trunk.data.name = name
    top = hi3[2] * 1.01
    far = []
    for ang in (0.0, math.pi / 2):
        u = np.array([math.cos(ang), math.sin(ang), 0]) * span / 2
        far.append([-u, u, u + (0, 0, top), -u + (0, 0, top)])
    far = np.array(far)
    lit = outward(far.copy()) * (0.5, 0.5, 0) + (0, 0, 0.8)  # the trunk between the corners: lit from above
    stand = cards("LOD_Cards", far, np.array(whole_boxes), lit / np.linalg.norm(lit, axis=-1, keepdims=True))
    finish(stand, np.tile((1.0, 1.0, 1.0, 0.0 if t.get("drop") else 1.0), (8, 1)))
    stand.name = stand.data.name = "LOD_Cards"
    for o in (trunk, stand):
        o.select_set(True)
    bpy.ops.export_scene.gltf(filepath=os.path.join(OUT, name + ".glb"), export_format="GLB", use_selection=True,
        export_materials="PLACEHOLDER", export_colors=True)
    import_as(os.path.join(OUT, name + ".glb"), "scene", "PackedScene", "meshes/generate_lods=false")  # LODs would eat the cards
    print("DERIVED %-15s %8d -> %4d tris, %d cards, %.0f px/m, %.1f x %.1f x %.1f m" % (name, len(tris),
        sum(len(p.vertices) - 2 for p in trunk.data.polygons), len(faces), ppm, *(hi3 - lo3)))


os.makedirs(OUT, exist_ok=True)
for name in sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else TREES:
    derive(name, TREES[name])
