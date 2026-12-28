"""Cuts each kaiju's surface into the cells that blasts strip off it (spec v2.9, chapter 6).

    blender -b --factory-startup --python tools/shell_cells.py [-- lizard naga ...]

Every vertex of the hide, the horns and the wings joins the cell whose seed it
reaches first over the mesh, on edges of random length: connected, jagged pieces.
The cell's number and how far the surface may sink there (its "room", from the
body's own thickness) go into the GLB as TEXCOORD_4, which Godot reads as
CUSTOM1; the rest of the file is left as it is, byte for byte. What the game needs
to know of the cells goes to data/monster/shells/<id>.tres (SurfaceShell).

Run it again after tools/derive_kaiju.py. tools/validate_shell.py checks the result.
"""
import heapq
import json
import os
import struct
import sys

import numpy as np

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
IDS = ("lizard", "naga", "tortoise", "fly")
SKIN, HORN, WING = 0, 1, 2
KIND = {"skin": SKIN, "plate": HORN, "membrane": WING}
CELLS = 3600  # about how many a kaiju gets, each two layers deep: hide, flesh
SMALL, BIG = 0.42, 2.4  # m across, the spec's 0.4 to 2.5
ROOM = 1.7  # m the surface sinks at most
TYPES = {5121: "u1", 5123: "u2", 5125: "u4", 5126: "f4"}
WIDTH = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}


class Glb:
    def __init__(self, path):
        self.path = path
        with open(path, "rb") as f:
            b = f.read()
        n = struct.unpack("<I", b[12:16])[0]
        self.doc = json.loads(b[20:20 + n])
        self.bin = bytearray(b[28 + n:])

    def read(self, i):
        a = self.doc["accessors"][i]
        v = self.doc["bufferViews"][a["bufferView"]]
        c, t = WIDTH[a["type"]], np.dtype(TYPES[a["componentType"]])
        assert v.get("byteStride", c * t.itemsize) == c * t.itemsize
        at = v.get("byteOffset", 0) + a.get("byteOffset", 0)
        return np.frombuffer(bytes(self.bin[at:at + a["count"] * c * t.itemsize]), t).reshape(-1, c)

    def put(self, prim, name, data):
        """Writes an attribute, over the old one if a former run left it there."""
        data = data.astype("<f4")
        old = prim["attributes"].get(name)
        if old is not None:
            v = self.doc["bufferViews"][self.doc["accessors"][old]["bufferView"]]
            assert v["byteLength"] == data.nbytes
            self.bin[v["byteOffset"]:v["byteOffset"] + data.nbytes] = data.tobytes()
            return
        self.bin += b"\0" * (-len(self.bin) % 4)
        self.doc["bufferViews"].append({"buffer": 0, "byteOffset": len(self.bin), "byteLength": data.nbytes, "target": 34962})
        self.bin += data.tobytes()
        self.doc["accessors"].append({"bufferView": len(self.doc["bufferViews"]) - 1, "componentType": 5126,
                                      "count": len(data), "type": "VEC%d" % data.shape[1]})
        prim["attributes"][name] = len(self.doc["accessors"]) - 1

    def save(self):
        self.doc["buffers"][0]["byteLength"] = len(self.bin)
        j = json.dumps(self.doc, separators=(",", ":")).encode()
        j += b" " * (-len(j) % 4)
        b = bytes(self.bin) + b"\0" * (-len(self.bin) % 4)
        with open(self.path + ".new", "wb") as f:
            f.write(struct.pack("<4sII", b"glTF", 2, 28 + len(j) + len(b)))
            f.write(struct.pack("<II", len(j), 0x4E4F534A) + j + struct.pack("<II", len(b), 0x004E4942) + b)
        os.replace(self.path + ".new", self.path)


def slots(kaiju):
    """Mesh name -> material slot, from the model's .tres."""
    out = {}
    with open(os.path.join(ROOT, "data/monster/models/%s.tres" % kaiju)) as f:
        for line in f.read().split("materials = {", 1)[1].split("}", 1)[0].splitlines():
            if ":" in line:
                k, v = line.strip().rstrip(",").split(": ")
                out[k.strip('&"')] = v.strip('&"')
    return out


def pieces(g, kaiju):
    """The meshes that wear a shell: dicts of arrays."""
    slot = slots(kaiju)
    joints = [g.doc["nodes"][j]["name"] for j in g.doc["skins"][0]["joints"]]
    out, rest = [], []
    for nd in g.doc["nodes"]:
        if "mesh" not in nd:
            continue
        prim = g.doc["meshes"][nd["mesh"]]["primitives"][0]
        a = prim["attributes"]
        p = g.read(a["POSITION"]).astype(float)
        kind = KIND.get(slot.get(nd["name"], "skin"), None)
        if kind is None:
            if not nd["name"].startswith(("Cap_", "Stump_", "Core", "Spit", "Vessels")):
                rest.append(p)
            continue
        if kind == HORN:
            rest.append(p)
        w = g.read(a["WEIGHTS_0"])
        w = w / (255.0 if w.dtype == np.uint8 else 1.0)
        lead = g.read(a["JOINTS_0"])[np.arange(len(p)), w.argmax(1)]
        out.append({"name": nd["name"], "prim": prim, "kind": kind, "p": p, "n": g.read(a["NORMAL"]).astype(float),
                    "f": g.read(prim["indices"]).reshape(-1, 3).astype(int), "joint": lead.astype(int),
                    "part": (g.read(a["TEXCOORD_1"])[:, 1] + 0.5).astype(int)})
    return out, joints, np.concatenate(rest) if rest else np.zeros((0, 3))


def spread(p, f):
    """Each vertex's share of the surface, m2."""
    third = np.linalg.norm(np.cross(p[f[:, 1]] - p[f[:, 0]], p[f[:, 2]] - p[f[:, 0]]), axis=1) / 6
    return sum(np.bincount(f[:, c], third, len(p)) for c in range(3))


def edges_of(f):
    e = np.sort(np.concatenate([f[:, [0, 1]], f[:, [1, 2]], f[:, [2, 0]]]), 1)
    return np.unique(e, axis=0, return_counts=True)


def reach(start, near, cost, limit=np.inf, speed=None):
    """How far each vertex is from the nearest of `start` over the mesh, and whose
    it is; at a `speed` of its own for each start."""
    far = np.full(len(near), np.inf)
    whose = np.full(len(near), -1)
    heap = [(0.0, int(v), i) for i, v in enumerate(start)]
    heapq.heapify(heap)
    while heap:
        d, v, i = heapq.heappop(heap)
        if whose[v] >= 0 or d > limit:
            continue
        far[v], whose[v] = d, i
        for u, e in near[v]:
            if whose[u] < 0:
                heapq.heappush(heap, (d + cost[e] / (speed[i] if speed is not None else 1.0), u, i))
    return far, whose


def cut(m, r, rng):
    """Cells of one mesh: whose each vertex is. `r`: m between seeds, about."""
    p, f = m["p"], m["f"]
    e, uses = edges_of(f)
    long = np.linalg.norm(p[e[:, 0]] - p[e[:, 1]], axis=1)
    near = [[] for _ in p]
    for i, (a, b) in enumerate(e.tolist()):
        near[a].append((b, i))
        near[b].append((a, i))
    m["near"], m["open"] = near, np.unique(e[uses == 1])
    # Seeds: darts no closer than a distance that differs from dart to dart.
    gap = np.clip(r * np.exp(rng.normal(-0.05, 0.5, len(p))), SMALL * 0.95, BIG * 0.62)
    seeds = np.zeros((0, 3))
    own = np.zeros(0)
    pick = []
    for v in rng.permutation(len(p)):
        d = np.linalg.norm(seeds - p[v], axis=1) if len(pick) else np.zeros(0)
        if len(pick) == 0 or (d > (own + gap[v]) * 0.46).all():
            pick.append(v)
            seeds = np.vstack([seeds, p[v]])
            own = np.append(own, gap[v])
    _, whose = reach(pick, near, long * rng.uniform(0.45, 1.6, len(e)), speed=own)
    lost = whose < 0  # a loose scrap no dart hit: cells of their own
    while lost.any():
        far, more = reach([int(np.argmax(lost))], near, long)
        whose[more >= 0] = whose.max() + 1
        lost = whose < 0
    # Scraps join the smallest neighbour, unless they are a loose part of the mesh.
    area = np.bincount(whose, spread(p, f), whose.max() + 1)
    pair = np.unique(np.sort(whose[e], 1), axis=0)
    for c in np.argsort(area):
        if area[c] > np.pi / 4 * SMALL ** 2:
            break
        beside = np.setdiff1d(pair[(pair == c).any(1)], [c])
        if len(beside):
            to = beside[np.argmin(area[beside])]
            whose[whose == c] = to
            pair[pair == c] = to
            area[to] += area[c]
            area[c] = np.inf
    _, whose = np.unique(whose, return_inverse=True)
    m["long"], m["whose"] = long, whose


def thickness(m, bvh, others):
    """How far each vertex may sink: a share of the body under it, less at the
    mesh's open edges and where teeth, eyes and horns are set into it."""
    from mathutils import Vector
    p, n = m["p"], m["n"]
    room = np.zeros(len(p))
    for i in range(len(p)):
        inward = Vector(-n[i])
        hit = bvh.ray_cast(Vector(p[i]) + inward * 0.05, inward, 12.0)
        room[i] = 0.3 * (hit[3] if hit[0] is not None else 12.0)
    hold = [m["open"]]
    if others is not None and m["kind"] == SKIN:
        hold.append(np.array([i for i in range(len(p)) if others.find(Vector(p[i]))[2] < 0.6], dtype=int))
    hold = np.unique(np.concatenate(hold)).astype(int)
    if len(hold):
        far, _ = reach(hold, m["near"], m["long"], ROOM * 2.0)
        room = np.minimum(room, far * 0.6)
    for _ in range(3):  # an even floor, never deeper than allowed
        mean = np.array([np.mean([room[u] for u, _ in m["near"][v]] or [0.0]) for v in range(len(p))])
        room = np.minimum(room, (room + mean) * 0.5)
    return np.clip(room, 0.0, ROOM)


def packed(kind, values):
    return "%s(%s)" % (kind, ", ".join(("%.3f" % v).rstrip("0").rstrip(".") if isinstance(v, float) else str(v) for v in values))


def shell(kaiju):
    from mathutils.bvhtree import BVHTree
    from mathutils.kdtree import KDTree
    rng = np.random.default_rng(29 + IDS.index(kaiju))
    g = Glb(os.path.join(ROOT, "assets/models/monsters/kaiju_%s.glb" % kaiju))
    meshes, joints, rest = pieces(g, kaiju)
    r = np.sqrt(sum(spread(m["p"], m["f"]).sum() for m in meshes) / CELLS) * 0.93
    others = None
    if len(rest):
        others = KDTree(len(rest))
        for i, q in enumerate(rest):
            others.insert(q, i)
        others.balance()
    base = 0
    cells = {k: [] for k in ("at", "out", "area", "room", "joint", "part", "kind", "first", "near")}
    for m in meshes:
        cut(m, r, rng)
        whose = m["whose"]
        bvh = BVHTree.FromPolygons(m["p"].tolist(), m["f"].tolist())
        m["room"] = -np.ones(len(whose)) if m["kind"] == WING else thickness(m, bvh, others)
        g.put(m["prim"], "TEXCOORD_4", np.stack([whose + base, m["room"]], 1))
        count = int(whose.max()) + 1
        p, f = m["p"], m["f"]
        weight = spread(p, f)
        total = np.bincount(whose, weight, count)
        at = np.stack([np.bincount(whose, weight * p[:, c], count) for c in range(3)], 1) / total[:, None]
        out = np.stack([np.bincount(whose, weight * m["n"][:, c], count) for c in range(3)], 1)
        out /= np.maximum(np.linalg.norm(out, axis=1, keepdims=True), 1e-9)
        pair = np.unique(np.sort(np.concatenate([whose[f[:, [0, 1]]], whose[f[:, [1, 2]]], whose[f[:, [2, 0]]]]), 1), axis=0)
        beside = [[] for _ in range(count)]
        for a, b in pair.tolist():
            if a != b:
                beside[a].append(b + base)
                beside[b].append(a + base)
        for c in range(count):
            mine = whose == c
            cells["at"].extend(at[c].tolist())
            cells["out"].extend(out[c].tolist())
            cells["area"].append(float(total[c]))
            cells["room"].append(float(m["room"][mine].max()))
            cells["joint"].append(int(np.bincount(m["joint"][mine]).argmax()))
            cells["part"].append(int(np.bincount(m["part"][mine]).argmax()))
            cells["kind"].append(m["kind"])
            cells["first"].append(len(cells["near"]))
            cells["near"].extend(beside[c])
        base += count
        m["base"] = base
    cells["first"].append(len(cells["near"]))
    g.save()
    os.makedirs(os.path.join(ROOT, "data/monster/shells"), exist_ok=True)
    types = {"at": "PackedVector3Array", "out": "PackedVector3Array", "area": "PackedFloat32Array", "room": "PackedFloat32Array",
             "joint": "PackedByteArray", "part": "PackedByteArray", "kind": "PackedByteArray", "first": "PackedInt32Array", "near": "PackedInt32Array"}
    with open(os.path.join(ROOT, "data/monster/shells/%s.tres" % kaiju), "w") as o:
        o.write('[gd_resource type="Resource" script_class="SurfaceShell" load_steps=2 format=3]\n\n'
                '[ext_resource type="Script" path="res://scripts/monster/surface_shell.gd" id="1"]\n\n[resource]\nscript = ExtResource("1")\n')
        o.write("joints = Array[StringName]([%s])\n" % ", ".join('&"%s"' % j for j in joints))
        for k, t in types.items():
            o.write("%s = %s\n" % (k, packed(t, cells[k])))
    across = np.sqrt(np.array(cells["area"]) * 4 / np.pi)
    print("%s: %d cells, %.2f to %.2f m across (median %.2f), room median %.2f" % (kaiju, base, across.min(), across.max(), np.median(across), np.median(cells["room"])))


if __name__ == "__main__":
    want = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    for k in want or IDS:
        shell(k)
