"""Sets the small working parts of tools/mech/greebles.sculta (vents, cables,
hoses, bolts, pipes, junction boxes) and tools/cockpit/glass_care.sculta (wiper,
dial) on models in Blender. Lengths in m."""
import math
import os

import bmesh
import bpy
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

import sculta

SPAN = 4.0  # m one texture covers on them
PIECES = {}  # piece -> {paint: mesh}
for model in (("mech", "greebles.sculta"), ("cockpit", "glass_care.sculta")):
    for part, mesh in sculta.parts(os.path.join(os.path.dirname(os.path.abspath(__file__)), *model)).items():
        piece, paint = part.split(".")[0].split("__")
        PIECES.setdefault(piece, {})[paint] = mesh
SIZE = {k: [max(abs(v.co[i]) for m in p.values() for v in m.vertices) for i in (0, 1)] for k, p in PIECES.items()}


def stick(piece, at, out, way, scale, paints, span=SPAN):
    """`piece` standing on `at` along `out`, its length along `way` (Blender),
    `scale` times its size, in materials `paints`."""
    out = out.normalized()
    way = (way - out * way.dot(out)).normalized()
    m = Matrix((way.cross(out), way, out)).transposed().to_4x4()
    m = Matrix.Translation(at) @ m @ Matrix.Scale(scale, 4)
    bm = bmesh.new()
    me = bpy.data.meshes.new(piece)
    for i, (paint, mesh) in enumerate(PIECES[piece].items()):
        have = len(bm.faces)
        bm.from_mesh(mesh)
        for f in list(bm.faces)[have:]:
            f.material_index = i
        me.materials.append(paints[paint])
    uv = bm.loops.layers.uv.verify()
    for f in bm.faces:
        f.smooth = True
        n = [abs(c) for c in f.normal]
        a, b = [k for k in range(3) if k != n.index(max(n))]
        for lp in f.loops:
            lp[uv].uv = ((lp.vert.co[a] * scale + at.y) / span, (lp.vert.co[b] * scale + at.x) / span)
    bm.to_mesh(me)
    bm.free()
    me.transform(m)
    me.use_auto_smooth = True
    me.auto_smooth_angle = math.radians(35)
    o = bpy.data.objects.new(piece, me)
    bpy.context.scene.collection.objects.link(o)
    return o


def along(o, front, paints, rows=((8.0, ("conduit", "junction", "pipes", "bolts")), (58.0, ("vent", "hose", "conduit", "junction"))), scale=0.62):
    """Pieces down both sides of a gun that points along Blender's +Y, a row at
    each angle (degrees above its middle), from its breech to Godot z `front`:
    wherever its surface is long and even enough for one."""
    bm = bmesh.new()
    bm.from_mesh(o.data)
    tree = BVHTree.FromBMesh(bm)
    bm.free()
    lo, hi = (Vector([f(v.co[i] for v in o.data.vertices) for i in range(3)]) for f in (min, max))
    end = -front if front is not None else hi.y - 1.5
    made = []
    for side in (-1, 1):
        for angle, kinds in rows:
            out = Vector((side * math.cos(math.radians(angle)), 0, math.sin(math.radians(angle))))
            left = Vector((0, 1, 0)).cross(out)

            def hit(y, x=0.0):
                got = tree.ray_cast(Vector(((lo.x + hi.x) / 2, y, (lo.z + hi.z) / 2)) + out * 12 + left * x, -out)
                return got if got[0] is not None else None

            y, turn = max(lo.y, 0.5), 0
            while y < end:
                for k in range(len(kinds)):
                    kind = kinds[(turn + k) % len(kinds)]
                    w, h = (s * scale for s in SIZE[kind])
                    if y + 2 * h > end:
                        continue
                    feel = [hit(y + h * (1 + t), x) for t in (-0.9, -0.45, 0, 0.45, 0.9) for x in (0, -0.7 * w, 0.7 * w)]
                    if None in feel or feel[6][1].dot(out) < 0.75:
                        continue
                    high = [f[0].dot(feel[6][1]) for f in feel]
                    if max(high[0::3]) - min(high[0::3]) > 0.07 or max(high) - min(high) > 0.2:
                        continue
                    made.append(stick(kind, feel[6][0], feel[6][1], Vector((0, 1, 0)), scale, paints))
                    y += 2 * h + 0.15
                    turn += k + 1
                    break
                else:
                    y += 0.25
    print("GREEBLES", o.name, len(made))
    return made
