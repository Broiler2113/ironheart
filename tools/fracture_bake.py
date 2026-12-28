"""Spec v2.8 D2: cuts the city kit's own pieces into irregular fragments.

    blender -b --factory-startup --python tools/fracture_bake.py -- <kit>[:<piece>,…] …

Every piece of `assets/models/city/kit_<kit>.glb` comes out in VARIANTS ways as
`broken_<kit>.glb` (nodes `<piece>_<variant>`): Voronoi cells, small where the
blow fell and large away from it. A piece is two things to the saw: its
surface as drawn (facade, frames, slab), cut along lines that wander within the
surface, its texture with them; and a solid body behind it, which gives the
broken faces (surface `core`) and the reinforcement that sticks out of them.
Neighbours are cut along the same line. Each vertex carries its fragment:
TEXCOORD_2.x its number, .y, TEXCOORD_3 its middle (Godot: CUSTOM0).
`broken_<kit>.json` lists the fragments for the CPU: middle, size, volume,
hull, how much of its box it fills. tools/validate_fracture.py checks them.
`<piece>_<variant>_far` is the same without frayed edges, bars and small detail.
`-- rubble`: broken_rubble.glb, the loose lumps (DebrisPool): LUMPS in one mesh,
fitted to the unit cube; TEXCOORD_0 the lump's number and whether a face is
broken, TEXCOORD_1.x what it is made of (CORE). shaders/chunk.gdshader draws one.
TEXCOORD_4 and _5 (CUSTOM1) say how it comes to rest: its thinnest way (Godot's
x, y; z, which is >= 0), and half its thickness.
"""
import json
import math
import os
import random
import sys

import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Vector, geometry, noise

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import sculta  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "assets", "models", "city")
VARIANTS = 4
MOST = 46  # fragments a piece may have: they are bits of two floats (Wreckage)
SEED = 28
W, H, SLAB, WALL = 5.0, 3.0, 0.6, 0.3  # as in derive_city_kit.py
BIG = [(0.62,), (0.44, 0.34), (0.32, 0.24, 0.18, 0.18), ()]  # per variant, what stays in one piece: radii as shares of the piece's short side
STEP = 0.5  # m between the corners of a broken edge
# Kits whose skin is a curtain wall: thin, and nothing but metal and glass at its broken edge.
CURTAIN = {"glass": 0.12}
# What a kit's walls and slabs are made of: how far a broken edge wanders (m), over what lengths (m).
RAGGED = {"concrete": (0.13, 1.1, 0.4), "brick": (0.16, 0.9, 0.3), "wood": (0.07, 0.5, 0.2), "metal": (0.05, 0.6, 0.15)}
STUFF = {"apartments": ("brick", "concrete"), "factory": ("brick", "concrete"), "glass": ("concrete", "concrete"), "stone": ("concrete", "concrete"),
    "fins": ("concrete", "concrete"), "house": ("wood", "wood"), "cottage": ("brick", "wood"), "dam": ("concrete", "concrete"),
    "highway": ("concrete", "concrete"), "shed": ("metal", "metal"), "stack": ("brick", "concrete"), "tank": ("metal", "metal")}  # walls, slabs
# The loose lumps: what of a building each was, as boxes (m): a corner of wall and slab, two slabs
# with the wall between them, a column with its slab, a lump of footing.
LUMPS = [[((-1.2, -1.2, -1.2), (1.2, 1.2, -0.6)), ((-1.2, 0.5, -0.7), (1.2, 1.2, 1.2))],
    [((-1.2, -1.2, -1.2), (1.2, 1.2, -0.7)), ((-1.2, -0.3, -0.8), (1.2, 0.3, 0.8)), ((-1.2, -1.2, 0.7), (1.2, 0.8, 1.2))],
    [((-0.55, -0.55, -1.2), (0.55, 0.55, 1.2)), ((-1.2, -1.2, -0.1), (1.2, 1.2, 0.5))],
    [((-1.2, -1.2, -1.2), (1.2, 1.2, 1.2))]]
# A modelled kit's solid parts, by piece.
THIN = ("shed", "tank")  # nothing but sheet metal
SOLID = {"highway": {"block": "cast", "pillar": "cast"}, "stack": {"block": "brick", "plate": "rim"}}
CORE = {"concrete": 0.0, "brick": 1.0, "wood": 2.0, "metal": 3.0, "timber": 2.0, "plaster": 0.0}  # UV2.x of `core`
FRAME = ("timber", "plaster")  # what one can look into: all of it is seen, not its broken faces only


def box(lo, hi):
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0, matrix=Matrix.Translation((Vector(lo) + Vector(hi)) / 2) @ Matrix.Diagonal([*(Vector(hi) - Vector(lo)), 1.0]))
    return bm


def merged(parts):
    out = bmesh.new()
    for p in parts:
        me = bpy.data.meshes.new("p")
        p.to_mesh(me)
        out.from_mesh(me)
        bpy.data.meshes.remove(me)
        p.free()
    return out


def windows(o):
    """The openings of a facade: x and z ranges of its glass, joined where they touch."""
    out = []
    for p in o.data.polygons:
        m = o.data.materials[p.material_index]
        if m and m.name.startswith("glass"):
            c = [o.data.vertices[i].co for i in p.vertices]
            out.append([min(v.x for v in c), max(v.x for v in c), min(v.z for v in c), max(v.z for v in c)])
    grown = True
    while grown:
        grown = False
        for i in range(len(out)):
            for j in range(i + 1, len(out)):
                a, b = out[i], out[j]
                if a[0] < b[1] + 0.25 and b[0] < a[1] + 0.25 and a[2] < b[3] + 0.25 and b[2] < a[3] + 0.25:
                    out[i] = [min(a[0], b[0]), max(a[1], b[1]), min(a[2], b[2]), max(a[3], b[3])]
                    del out[j]
                    grown = True
                    break
            if grown:
                break
    return [w for w in out if w[1] - w[0] > 0.3 and w[3] - w[2] > 0.3]


def wall_runs(holes):
    """A wall 5 x 3 m as rectangles round its openings: x and z ranges."""
    xs = sorted({-W / 2, W / 2, *(max(-W / 2, min(W / 2, v)) for h in holes for v in h[:2])})
    zs = sorted({-H / 2, H / 2, *(max(-H / 2, min(H / 2, v)) for h in holes for v in h[2:])})
    out = []
    for z0, z1 in zip(zs, zs[1:]):
        run = None
        for x0, x1 in zip(xs, xs[1:]):
            x, z = (x0 + x1) / 2, (z0 + z1) / 2
            if any(h[0] < x < h[1] and h[2] < z < h[3] for h in holes):
                run = None
            elif run:
                run[1] = x1
            else:
                run = [x0, x1, z0, z1]
                out.append(run)
    return out


def wall_boxes(holes, thick):
    """It facing +Y, its outside at W / 2."""
    return [box((r[0], W / 2 - thick, r[2]), (r[1], W / 2, r[3])) for r in wall_runs(holes)]


def along(a, b, gap, wide):
    """Where the studs or joists between a and b stand: their near sides."""
    n = max(1, round((b - a - wide) / gap))
    return [a + (b - a - wide) * i / n for i in range(n + 1)]


def framed_wall(holes):
    """The same wall of a wooden house: boards outside, studs, plasterboard inside."""
    y0, y1 = W / 2 - WALL, W / 2
    out = []
    for x0, x1, z0, z1 in wall_runs(holes):
        x0, x1, z0, z1 = x0 + 0.01, x1 - 0.01, z0 + 0.01, z1 - 0.01  # inside the skin's own faces
        out += [("timber", box((x0, y1 - 0.05, z0), (x1, y1 - 0.01, z1))), ("plaster", box((x0, y0 + 0.01, z0), (x1, y0 + 0.035, z1)))]
        out += [("timber", box((x, y0 + 0.035, z0), (x + 0.09, y1 - 0.05, z1))) for x in along(x0, x1, 0.6, 0.09)]
    return out


def framed_floor(lo, hi):
    """Boards on joists, a ceiling under them."""
    lo, hi = (lo[0] + 0.01, lo[1] + 0.01, lo[2]), (hi[0] - 0.01, hi[1] - 0.01, hi[2])
    return ([("timber", box((lo[0], lo[1], hi[2] - 0.07), (hi[0], hi[1], hi[2] - 0.01))), ("plaster", box((lo[0], lo[1], lo[2] + 0.01), (hi[0], hi[1], lo[2] + 0.04)))]
        + [("timber", box((x, lo[1], lo[2] + 0.16), (x + 0.12, hi[1], hi[2] - 0.07))) for x in along(lo[0], hi[0], 0.75, 0.12)])


def turned(bm, k):
    bmesh.ops.transform(bm, matrix=Matrix.Rotation(k * math.pi / 2, 4, "Z"), verts=bm.verts)
    return bm


def body(kit, piece, o):
    """The solid parts behind a piece: [(what of, watertight bmesh)], and where the saw's points go: [(low, high, how many)]."""
    wall, floor = STUFF[kit]
    t = CURTAIN.get(kit, WALL)
    r = W / 2 - WALL / 2
    slab = ((-r, -r, -H / 2), (r, W / 2 - t, -H / 2 + SLAB))
    lo = [min(v.co[i] for v in o.data.vertices) for i in range(3)]
    hi = [max(v.co[i] for v in o.data.vertices) for i in range(3)]
    if kit == "dam" and piece in ("panel", "block", "wall", "pillar_floor"):
        return [(wall, box(lo, hi))], [(lo, hi, 24)]
    if kit in SOLID:  # what tools/city/kits.sculta made is watertight as it is
        name = "%s__%s__%s" % (kit, piece, SOLID[kit][piece])
        bm = bmesh.new()
        bm.from_mesh(sculta.parts(os.path.join(ROOT, "tools", "city", "kits.sculta"))[name])
        bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-4)  # glTF splits what has a hard edge
        return [("brick" if kit == "stack" and piece == "block" else "concrete", bm)], [(lo, hi, 26 if piece == "block" else 14)]
    if kit == "tank":  # a quarter of a round shell, of its roof
        if piece == "plate":
            return [], [((-2.5, -2.5, -1.47), (1.6, 1.6, -1.41), 14)]
        return [], [((0.9, -2.5, -H / 2), (2.4, 0.9, H / 2), 10), ((-2.5, 0.9, -H / 2), (0.9, 2.4, H / 2), 10)]
    if kit == "shed":  # thin all through
        if piece in ("plate", "pillar"):
            return [], [(lo, hi, 14 if piece == "plate" else 5)]
        deck = ((-2.35, -2.35, -1.45), (2.35, 2.35, -0.9), 9)
        if piece == "pillar_floor":
            return [], [deck, ((-0.3, -0.3, -0.9), (0.3, 0.3, 1.5), 3)]
        around = [((-W / 2, 2.2, -H / 2), (W / 2, W / 2, H / 2)), ((2.2, -W / 2, -H / 2), (W / 2, W / 2, H / 2)),
            ((-W / 2, -W / 2, -H / 2), (W / 2, -2.2, H / 2)), ((-W / 2, -W / 2, -H / 2), (-2.2, W / 2, H / 2))]
        return [], [deck] + [(*a, 8 if piece == "block" else 14) for a in (around if piece == "block" else around[:1])]
    skin = "metal" if kit in CURTAIN else wall
    walls = lambda holes: framed_wall(holes) if wall == "wood" else [(skin, b) for b in wall_boxes(holes, t)]  # noqa: E731
    deck = lambda a, b: framed_floor(a, b) if floor == "wood" else [(floor, box(a, b))]  # noqa: E731
    if piece in ("panel", "door", "wall"):
        holes = windows(o)
        return (walls(holes) + deck(*slab),
            [((-W / 2, W / 2 - t, -H / 2 + 0.3), (W / 2, W / 2, H / 2), 22), (slab[0], slab[1], 16)])
    if piece == "block":
        parts, at = [], []
        for k in range(4):
            parts += [(what, turned(b, k)) for what, b in walls([])]
            m = Matrix.Rotation(k * math.pi / 2, 3, "Z")
            a, b = m @ Vector((-W / 2, W / 2 - t, -H / 2 + 0.3)), m @ Vector((W / 2, W / 2, H / 2))
            at.append(([min(a[i], b[i]) for i in range(3)], [max(a[i], b[i]) for i in range(3)], 8))
        return parts + deck(*slab), at + [(slab[0], slab[1], 8)]
    if piece == "plate":
        return deck(lo, hi), [(lo, hi, 18)]
    if piece in ("pillar", "chimney"):
        return [("concrete" if piece == "pillar" and floor != "wood" else "brick", box(lo, hi))], [(lo, hi, 14)]
    if piece == "pillar_floor":
        w = 0.75
        return ([("brick" if floor == "wood" else "concrete", box((-w, -w, -H / 2 + SLAB), (w, w, H / 2))), *deck((-r, -r, -H / 2), (r, r, -H / 2 + SLAB))],
            [((-w, -w, -H / 2 + 0.4), (w, w, H / 2), 10), ((-r, -r, -H / 2), (r, r, -H / 2 + SLAB), 16)])
    return [], [(lo, hi, 20)]  # a roof: tiles and boards, nothing behind


def sites(places, rng, variant):
    """Points in the boxes, each with the room it claims (m): what is big stays whole, crumbs fill the rest,
    closer together where the blow fell. One variant leaves one great slab, the last one crumbs only."""
    out = []
    for lo, hi, n in places:
        lo, hi = Vector(lo), Vector(hi)
        mid = Vector(rng.uniform(lo[i], hi[i]) for i in range(3))
        far = max((hi - lo).length * 0.5, 0.1)
        short = sorted(hi - lo)[1]
        mine = []

        def put(r, near_blow):
            for tries in range(300):
                p = Vector(rng.uniform(lo[i], hi[i]) for i in range(3))
                if near_blow and rng.random() < 0.7 * min((p - mid).length / far, 1.0):
                    continue
                if not near_blow and (p - (lo + hi) / 2).length < 0.45 * far:
                    continue  # a great one in the middle leaves no room for the rest
                if all((p - q).length > max(r, o) * 1.04 + min(r, o) * (0.7 - tries / 600) for q, o in mine):
                    mine.append((p, r))
                    return
        for share in BIG[variant]:
            put(short * share * rng.uniform(0.85, 1.15), False)
        for _ in range(n - len(mine)):
            put(min(0.14 * math.exp(rng.gauss(0.0, 0.7)), 0.6) * min(short / 3.0, 1.0), True)
        out += mine
    return out


def wander(p, how):
    amp, long, short = how
    q = Vector(p)
    return amp * (noise.noise(q / long + Vector((7.3, 1.1, 4.7))) * 1.5 + 0.6 * noise.noise(q / short + Vector((2.9, 8.3, 0.7))))


def cut(bm, planes, closed):
    """Keeps what is inside every plane [(n, co, sign, how)]; closes the cuts of a solid. True if anything is left."""
    cap = bm.faces.layers.int.get("cap") or bm.faces.layers.int.new("cap")
    for k, (n, co, _s, _h) in enumerate(planes):
        g = bmesh.ops.bisect_plane(bm, geom=[*bm.verts, *bm.edges, *bm.faces], dist=1e-5, plane_co=co, plane_no=n, clear_outer=True)
        if not bm.faces:
            return False
        if closed:
            edges = [e for e in g["geom_cut"] if isinstance(e, bmesh.types.BMEdge) and e.is_valid and len(e.link_faces) == 1]
            if edges:
                for f in bmesh.ops.triangle_fill(bm, use_beauty=True, use_dissolve=True, edges=edges, normal=n)["geom"]:
                    if isinstance(f, bmesh.types.BMFace):
                        f[cap] = k + 1
    return True


def fray(bm, planes, uvs):
    """The straight cuts begin to wander: every corner on one moves within the surface it lies in, its texture with it."""
    cap = bm.faces.layers.int["cap"]
    on = {}
    for v in bm.verts:
        on[v] = [k for k, (n, co, _s, _h) in enumerate(planes) if abs((v.co - co).dot(n)) < 2e-4]
    runs = {}
    for e in bm.edges:
        if set(on[e.verts[0]]) & set(on[e.verts[1]]):
            c = math.ceil(e.calc_length() / STEP) - 1
            if c > 0:
                runs.setdefault(min(c, 14), []).append(e)
    for c, edges in runs.items():
        bmesh.ops.subdivide_edges(bm, edges=edges, cuts=c)
    corners = []
    for v in bm.verts:
        on[v] = [k for k, (n, co, _s, _h) in enumerate(planes) if abs((v.co - co).dot(n)) < 2e-4]
        if len(on[v]) > 1:
            corners.append(v.co.copy())
    bm.normal_update()
    moves = []
    for v in bm.verts:
        if len(on[v]) != 1:
            continue
        n, co, sign, how = planes[on[v][0]]
        d = wander(v.co, how) * sign * min(1.0, min(((v.co - c).length for c in corners), default=9.0) / 0.3)
        flats = []
        for f in v.link_faces:
            if f[cap] or f.calc_area() < 1e-7:
                continue
            if all(abs(f.normal.dot(q)) < 0.995 for q in flats):
                flats.append(f.normal.copy())
        if len(flats) == 0:
            move = n * d
        elif len(flats) == 1:
            t = n - flats[0] * n.dot(flats[0])
            if t.length < 0.3:
                continue
            move = t.normalized() * d
        elif len(flats) == 2:
            t = flats[0].cross(flats[1])
            if t.length < 0.05 or abs(t.normalized().dot(n)) < 0.35:
                continue
            t.normalize()
            move = t * (d / t.dot(n))
        else:
            continue
        moves.append((v, move))
    slide = []
    for v, move in moves:
        for lp in v.link_loops:
            f = lp.face
            if f[cap]:
                continue
            j = gradient(f, uvs)
            if j is not None:
                slide.append((lp, [Vector((g[0].dot(move), g[1].dot(move))) for g in j]))
    for lp, by in slide:
        lp[uvs[0]].uv += by[0]
    for v, move in moves:
        v.co += move


def gradient(f, uvs):
    """How a face's texture runs over it: per layer the two 3D gradients of u and v."""
    ls = list(f.loops)
    best, area = None, 1e-7
    for i in range(1, len(ls) - 1):
        a = (ls[i].vert.co - ls[0].vert.co).cross(ls[i + 1].vert.co - ls[0].vert.co).length
        if a > area:
            best, area = i, a
    if best is None:
        return None
    p0, p1, p2 = ls[0], ls[best], ls[best + 1]
    e1, e2 = p1.vert.co - p0.vert.co, p2.vert.co - p0.vert.co
    a, b, c = e1.dot(e1), e1.dot(e2), e2.dot(e2)
    det = a * c - b * b
    if abs(det) < 1e-12:
        return None
    out = []
    for lay in uvs[:1]:
        d1, d2 = p1[lay].uv - p0[lay].uv, p2[lay].uv - p0[lay].uv
        out.append([(e1 * ((c * d1[k] - b * d2[k]) / det) + e2 * ((a * d2[k] - b * d1[k]) / det)) for k in range(2)])
    return out


def rebar(bm, faces, rng, uv, uv2, along):
    """Bars that stick out of a broken concrete face, bent by what tore it."""
    n = 0
    for f in faces:
        if f.calc_area() < 0.06:
            continue
        for _ in range(1 + int(f.calc_area() > 0.7)):
            ls = [v.co.copy() for v in f.verts]
            a, b = rng.random(), rng.random()
            if a + b > 1:
                a, b = 1 - a, 1 - b
            p = ls[0] + (ls[1] - ls[0]) * a + (ls[2] - ls[0]) * b
            way = f.normal * 1.0 + Vector(rng.uniform(-0.25, 0.25) for _ in range(3))
            way = (way - along * way.dot(along) * 0.8).normalized()
            side = way.orthogonal().normalized()
            bend = Vector(rng.uniform(-1, 1) for _ in range(3)) * rng.uniform(0.05, 0.4) + Vector((0, 0, -0.25))
            long, r = rng.uniform(0.3, 1.1), 0.028
            ring0 = None
            for k in range(3):
                t = k / 2.0
                c = p + way * (long * t - 0.05) + bend * (long * t * t)
                if k == 2:
                    r *= 0.7
                ring = [bm.verts.new(c + (Matrix.Rotation(q * 2.0944, 3, way) @ side) * r) for q in range(3)]
                if ring0:
                    for q in range(3):
                        g = bm.faces.new((ring0[q], ring0[(q + 1) % 3], ring[(q + 1) % 3], ring[q]))
                        g.smooth = True
                        for lp in g.loops:
                            lp[uv].uv = (q * 0.3, t)
                            lp[uv2].uv = (CORE["metal"], 1.0)
                ring0 = ring
            n += 1
    return n


def hull(points, most=32):
    """The corners of a convex hull of at most `most` points."""
    bm = bmesh.new()
    for p in points:
        bm.verts.new(p)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=0.02)
    g = bmesh.ops.convex_hull(bm, input=bm.verts)
    bmesh.ops.delete(bm, geom=[v for v in g["geom_interior"] if isinstance(v, bmesh.types.BMVert)], context="VERTS")
    vol = abs(bm.calc_volume()) if bm.faces else 0.0
    ps = [v.co.copy() for v in bm.verts]
    bm.free()
    while len(ps) > most:  # the corner closest to another goes
        i = min(range(len(ps)), key=lambda a: min((ps[a] - ps[b]).length_squared for b in range(len(ps)) if b != a))
        del ps[i]
    return ps, vol


def snug(points):
    """The smallest box round points: its axes, half sizes and middle."""
    a = np.array([tuple(p) for p in points])
    c = a.mean(0)
    _w, v = np.linalg.eigh(np.cov((a - c).T) + np.eye(3) * 1e-9)
    best = None
    for base in (v, np.eye(3)):
        for ax in range(3):
            u, s, t = base[:, ax], base[:, (ax + 1) % 3], base[:, (ax + 2) % 3]
            for deg in range(0, 90, 5):
                x = s * math.cos(math.radians(deg)) + t * math.sin(math.radians(deg))
                m = np.stack([u, x, np.cross(u, x)])
                q = a @ m.T
                lo, hi = q.min(0), q.max(0)
                vol = float(np.prod(np.maximum(hi - lo, 1e-3)))
                if best is None or vol < best[0]:
                    best = (vol, m, (hi - lo) / 2)
    return best


def plainer(o):
    """A copy of a piece whose relief is gone: what far fragments are cut from."""
    me = o.data.copy()
    bm = bmesh.new()
    bm.from_mesh(me)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=0.002)
    bmesh.ops.delete(bm, geom=[f for f in bm.faces if f.calc_area() < 0.05], context="FACES")
    bm.to_mesh(me)
    bm.free()
    out = bpy.data.objects.new(o.name + "_plain", me)
    return out


def shatter(kit, o, piece, variant, near=None):
    """One way a piece breaks: the object, its fragments' data and, by site, where each lies: what the plain version for far away (`near`) is cut to."""
    far = near is not None
    rng = random.Random("%d %s %s %d" % (SEED, kit, piece, variant))
    noise.seed_set(SEED + variant)
    solids, places = body(kit, piece, o)
    skin = plainer(o) if far else o
    pts = sites(places, rng, variant)
    src = bmesh.new()
    src.from_mesh(skin.data)
    glass = [i for i, m in enumerate(o.data.materials) if m and m.name.startswith("glass")]
    bmesh.ops.delete(src, geom=[f for f in src.faces if f.material_index in glass], context="FACES")
    uvn = [l.name for l in o.data.uv_layers]
    skin_of = STUFF[kit][0]
    mats = list(o.data.materials) + [bpy.data.materials.get("core") or bpy.data.materials.new("core")]
    whole = bmesh.new()
    lay = [whole.loops.layers.uv.new(n) for n in (uvn[0], uvn[1] if len(uvn) > 1 else "UV2", "shard", "place", "rest", "thick")]
    listed, lies = [], {}
    for i, (p, r) in enumerate(pts):
        if far and i not in near:
            continue
        planes = []
        for j, (q, claim) in enumerate(pts):
            if i != j:  # a power diagram: the border keeps off the one that claims more
                d = (q - p).length
                n = (q - p) / d
                planes.append((n, p + n * ((d * d + r * r - claim * claim) / (2.0 * d)), 1.0 if i < j else -1.0, RAGGED[skin_of]))
        parts = []
        a = src.copy()
        if cut(a, planes, False):
            if not far:
                fray(a, planes, [a.loops.layers.uv[uvn[0]]])
            parts.append((a, None))
        solid, broken, bars, corners = 0.0, 0.0, 0, []
        for what, s in solids:
            b = s.copy()
            if not cut(b, planes, True):
                b.free()
                continue
            solid += abs(b.calc_volume())
            b.loops.layers.uv.new(uvn[0])
            if not far:
                fray(b, planes, [b.loops.layers.uv[uvn[0]]])
            corners += [v.co.copy() for v in b.verts]
            parts.append((b, what))
        if not far and solid < 0.012 and not (solids == [] and parts):
            for b, _ in parts:
                b.free()
            continue
        if far:
            k, mid, thin, half = near[i]
        else:
            if not corners:
                corners = [v.co.copy() for v in parts[0][0].verts]
            ps, hv = hull(corners)
            if len(ps) < 4:
                continue
            mid = sum(ps, Vector()) / len(ps)
            k = len(listed)
            vol, axes, half = snug(ps)
            thin = Vector(axes[int(np.argmin(half))]).normalized()
            if thin.y > 0:  # Godot's z is -y
                thin = -thin
            lies[i] = (k, mid, thin, half)
        for b, what in parts:
            u0 = b.loops.layers.uv[uvn[0]]
            u1 = b.loops.layers.uv.get(uvn[1]) if len(uvn) > 1 else None
            cap = b.faces.layers.int["cap"]
            if what:  # of a solid only the broken faces are seen: the rest is the piece's own surface
                if far or what not in FRAME:
                    bmesh.ops.delete(b, geom=[f for f in b.faces if not f[cap]], context="FACES")
                broken += sum(f.calc_area() for f in b.faces)
                if what == "concrete" and not far:
                    along = Vector((0, 0, 1)) if "plate" in piece or "floor" in piece else Vector((0, 1, 0))
                    u2 = b.loops.layers.uv.get("tmp") or b.loops.layers.uv.new("tmp")
                    u0 = b.loops.layers.uv[uvn[0]]
                    before = set(b.faces)
                    b.normal_update()
                    bars += rebar(b, rng.sample(sorted(before, key=lambda f: -f.calc_area())[:4], min(2, len(before))), rng, u0, u2, along)
            bmesh.ops.triangulate(b, faces=b.faces)
            vs = {v: whole.verts.new(v.co) for v in b.verts if v.link_faces}
            tmp = b.loops.layers.uv.get("tmp")
            for f in b.faces:
                if f.calc_area() < 1e-6:
                    continue
                try:
                    g = whole.faces.new([vs[v] for v in f.verts])
                except ValueError:
                    continue
                g.smooth = f.smooth
                g.material_index = len(mats) - 1 if what else f.material_index
                for l, m in zip(f.loops, g.loops):
                    m[lay[0]].uv = l[b.loops.layers.uv[uvn[0]]].uv
                    if what:
                        bar = tmp is not None and l[tmp].uv.y > 0.5
                        m[lay[1]].uv = (CORE["metal"] if bar else CORE[what], 1.0)
                    elif u1 is not None:
                        m[lay[1]].uv = l[u1].uv
                    m[lay[2]].uv = (k, 1.0 - mid.x)
                    m[lay[3]].uv = (mid.z, 1.0 + mid.y)  # Godot's axes: x, z, -y
                    m[lay[4]].uv = (thin.x, 1.0 - thin.z)
                    m[lay[5]].uv = (-thin.y, 1.0 - float(min(half)))
            b.free()
        if far:
            continue
        off = max(math.degrees(math.acos(min(1.0, max(abs(float(x)) for x in row)))) for row in axes)
        listed.append({"at": [round(v, 3) for v in (mid.x, mid.z, -mid.y)], "half": sorted((round(float(v), 3) for v in half), reverse=True), "volume": round(solid, 4),
            "fill": round(solid / vol if vol > 0 else 0.0, 3), "tilt": round(off, 1), "bars": bars, "of": solids[0][0] .replace("timber", "wood") if solids else "metal" if kit in THIN else "wood",
            "hull": [[round(v, 3) for v in (q.x - mid.x, q.z - mid.z, mid.y - q.y)] for q in ps]})
    for _, s in solids:
        s.free()
    src.free()
    bmesh.ops.remove_doubles(whole, verts=[], dist=0.0)
    me = bpy.data.meshes.new("%s_%d%s" % (piece, variant, "_far" if far else ""))
    whole.to_mesh(me)
    whole.free()
    for m in mats:
        me.materials.append(m)
    me.use_auto_smooth = True
    me.auto_smooth_angle = math.radians(35)
    out = bpy.data.objects.new(me.name, me)
    bpy.context.collection.objects.link(out)
    print("BAKED %s %s: %d fragments of %d, %d triangles, %.1f m3" % (kit, me.name, len(near or listed), len(pts), len(me.polygons),
        sum(s["volume"] for s in listed)))
    return out, listed, lies


def links(bits):
    """Per fragment: `near`, which others it touches (as bits), and `sides`, which of the cell's six
    sides it reaches (+x -x +y -y +z -z), both by the boxes round them: what hangs on to what."""
    span = [[(b["at"][k] + min(p[k] for p in b["hull"]), b["at"][k] + max(p[k] for p in b["hull"])) for k in range(3)] for b in bits]
    for i, b in enumerate(bits):
        b["near"] = 0
        b["sides"] = sum(1 << (2 * k + s) for k in range(3) for s in range(2) if (span[i][k][1 - s] if s == 0 else -span[i][k][0]) > (2.5, 1.5, 2.5)[k] - 0.15)
        for j in range(len(bits)):
            over = sorted(min(span[i][k][1], span[j][k][1]) - max(span[i][k][0], span[j][k][0]) for k in range(3))
            if i != j and over[0] > -0.04 and over[1] > 0.12:
                b["near"] |= 1 << j


def bake(kit, only):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=os.path.join(OUT, "kit_%s.glb" % kit))
    src = [o for o in bpy.data.objects if o.type == "MESH"]
    out, table = [], {}
    for o in src:
        piece = o.name.split(".")[0]
        if only and piece not in only or all(m.name != "kit_" + kit for m in o.data.materials):
            continue  # a tower's floors and pillars are the apartments' own
        o.data.transform(o.matrix_world)
        o.matrix_world = Matrix.Identity(4)
        for v in range(VARIANTS):
            b, table["%s_%d" % (piece, v)], lies = shatter(kit, o, piece, v)
            f, _, _ = shatter(kit, o, piece, v, lies)
            out += [b, f]
    bpy.ops.object.select_all(action="DESELECT")
    for o in out:
        o.select_set(True)
    path = os.path.join(OUT, "broken_%s%s" % (kit, "_try" if only else ""))
    bpy.ops.export_scene.gltf(filepath=path + ".new.glb", export_format="GLB", use_selection=True, export_image_format="NONE", export_apply=False)
    os.replace(path + ".new.glb", path + ".glb")
    for bits in table.values():
        links(bits)
    with open(path + ".json", "w", encoding="utf-8") as f:
        json.dump(table, f, separators=(",", ":"))


def modelled():
    """The lumps of a wooden house and of a steel frame (tools/city/wreck.sculta), as `rubble` makes
    the concrete ones: UV.x the lump, UV.y what is not painted, UV2.x what it is made of."""
    kinds = {}
    for name, me in sculta.parts(os.path.join(ROOT, "tools", "city", "wreck.sculta")).items():
        kind, k, stuff = name.split(".")[0].split("_")
        kinds.setdefault(kind, {}).setdefault(int(k), []).append((stuff, me))
    for kind, lumps in sorted(kinds.items()):
        out = bmesh.new()
        at, of = out.loops.layers.uv.new("at"), out.loops.layers.uv.new("of")
        for k, parts in sorted(lumps.items()):
            co = [v.co for _, me in parts for v in me.vertices]
            lo, hi = (Vector(f(c[i] for c in co) for i in range(3)) for f in (min, max))
            for stuff, me in parts:
                vs = [out.verts.new(Vector((v.co[i] - lo[i]) / (hi[i] - lo[i]) - 0.5 for i in range(3))) for v in me.vertices]
                for p in me.polygons:
                    g = out.faces.new([vs[i] for i in p.vertices])
                    for m in g.loops:
                        m[at].uv = (k, 1.0 - float(stuff != "paint"))
                        m[of].uv = (CORE.get(stuff, CORE["wood" if kind == "timber" else "metal"]), 1.0)
        bmesh.ops.triangulate(out, faces=out.faces)
        me = bpy.data.meshes.new(kind)
        out.to_mesh(me)
        out.free()
        me.materials.append(bpy.data.materials.new("core"))
        print("BAKED %s: %d triangles for %d lumps" % (kind, len(me.polygons), len(lumps)))
        bpy.context.collection.objects.link(bpy.data.objects.new(kind, me))


def rubble():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    modelled()
    out = bmesh.new()
    at, of = out.loops.layers.uv.new("at"), out.loops.layers.uv.new("of")
    for k, boxes in enumerate(LUMPS):
        rng = random.Random("%d rubble %d" % (SEED, k))
        planes = []
        for i in range(9):  # a rough ball of cuts: the golden spiral, jogged
            z, a = 1 - (2 * i + 1) / 9, i * 2.39996
            n = (Vector((math.cos(a) * math.sqrt(1 - z * z), math.sin(a) * math.sqrt(1 - z * z), z)) + Vector(rng.uniform(-0.3, 0.3) for _ in range(3))).normalized()
            planes.append((n, n * rng.uniform(0.85, 1.25), 1.0, RAGGED["concrete"]))
        parts, corners = [], []
        for lo, hi in boxes:
            b = box(lo, hi)
            if cut(b, planes, True):
                u, u2 = b.loops.layers.uv.new("u"), b.loops.layers.uv.new("tmp")
                fray(b, planes, [u])
                corners += [v.co.copy() for v in b.verts]
                cap = b.faces.layers.int["cap"]
                b.normal_update()
                torn = sorted((f for f in b.faces if f[cap]), key=lambda f: -f.calc_area())
                rebar(b, torn[:1], rng, u, u2, Vector((0, 0, 1)))
                bmesh.ops.triangulate(b, faces=b.faces)
                parts.append((b, cap, u2))
        lo, hi = (Vector(f(c[i] for c in corners) for i in range(3)) for f in (min, max))
        for b, cap, u2 in parts:
            vs = {v: out.verts.new(Vector(((v.co[i] - lo[i]) / (hi[i] - lo[i]) - 0.5) for i in range(3))) for v in b.verts}
            for f in b.faces:
                g = out.faces.new([vs[v] for v in f.verts])
                g.smooth = f.smooth
                for l, m in zip(f.loops, g.loops):
                    m[at].uv = (k, 1.0 - float(f[cap] > 0 or l[u2].uv.x > 0.5))
                    m[of].uv = (l[u2].uv.x, 1.0)
            b.free()
    me = bpy.data.meshes.new("chunk")
    out.to_mesh(me)
    out.free()
    me.materials.append(bpy.data.materials.new("core"))
    print("BAKED rubble: %d triangles for %d lumps" % (len(me.polygons), len(LUMPS)))
    bpy.context.collection.objects.link(bpy.data.objects.new("chunk", me))
    path = os.path.join(OUT, "broken_rubble")
    bpy.ops.export_scene.gltf(filepath=path + ".new.glb", export_format="GLB", export_image_format="NONE")
    os.replace(path + ".new.glb", path + ".glb")


if __name__ == "__main__":
    for a in sys.argv[sys.argv.index("--") + 1:]:
        if a == "rubble":
            rubble()
            continue
        name, _, some = a.partition(":")
        bake(name, set(some.split(",")) if some else None)
