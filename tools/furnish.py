"""The rooms of the city's buildings (spec v2.8 6): furniture modelled in Sculta
(tools/city/furniture.sculta) set out by the table ROOMS, a cell each.

    blender -b --factory-startup --python-exit-code 1 --python tools/furnish.py -- rooms
    blender -b --factory-startup --python-exit-code 1 --python tools/furnish.py -- pictures [room ...]
    python3 tools/furnish.py palette

rooms: broken_rooms.glb/.json, as tools/fracture_bake.py's: the furniture and
the bits its partitions, ceiling and floor covering break into are a room's
fragments (what a breach shows). pictures: rooms_look.png, every room as seen
through its open side and (alpha) how deep, what shaders/room.gdshaderinc puts
behind the windows. palette: rooms_palette.png, a column per STUFF, a row per
look.

A room is LOOKS looks: its VARIANTS ways of being furnished in two sets of
colours. In metres: x -2.45 to 2.45, the window at y = 2.2, the back wall at
-2.35, the floor at z = 0. Heights are given for the room's own ceiling and
pressed into the kit's cell with it.
"""
import colorsys
import json
import math
import os
import random
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "assets", "models", "city")
VARIANTS, LOOKS = 4, 8
SEED = 6
FRONT, BACK, SIDE = 2.2, -2.35, 2.45
FLOOR, CLEAR = -0.9, 2.4  # of a kit cell: where its floor lies, and from there to the next slab
EYE = 4.6  # m the pictures' camera stands before the window
DEEP = 4.6  # m: alpha 1
PICTURE = (512, 320)
PLAN = (256, 232)  # from above: 5 m wide, as deep to scale
TRAIL = 0.16  # m: thinner things reach so far back in it, for room.gdshaderinc steps no finer

# Slices of rooms_albedo.jpg (tools/fetch_city.py ROOMS): grey, a mean of 0.5.
PLAIN, VENEER, BOARDS, WEAVE, LINEN, WTILES, FTILES, SHEET, CONCRETE = range(9)
SCALE = [2.0, 1.2, 2.0, 0.5, 0.6, 1.2, 2.4, 2.0, 3.0]  # m a slice is wide

# What things are made of: slice, colours (one a look, over and over), and 1 for what glows.
STUFF = {
    "wall": (PLAIN, "d8d2c4 c9d0cc d9c7a8 b9c4cb d6d6d2 c7b6a3 aebba6 cfc2c4"),
    "ceil": (PLAIN, "d6d5cf"),
    "carpet": (WEAVE, "4a5058 5b5148 3d4a55 6a6259 47524a 584a4c 37424d 625b52"),
    "boards": (BOARDS, "9a7550 7a5636 b08d63 5c4230"),
    "ftile": (FTILES, "a9a49a 8f8a83 b5a58c 7e8488"),
    "wtile": (WTILES, "d2d3cf bfcacb d3cbb6 a9bdb5"),
    "concrete": (CONCRETE, "87847d 76746f"),
    "sheet": (SHEET, "8d9598 7c8a86 9a948a 6f7c88"),
    "oak": (VENEER, "9c7146 6a4629 b8936a 3f2c20 c2b8a6 7d5434 8a6a4c 54392a"),
    "veneer": (VENEER, "b39a78 c9c4b8 8d6a48 d0ccc2"),
    "cloth": (WEAVE, "4d5661 7d3f34 6b6b5c 34506a 8a7a66 3c3f45 5d6f55 a06a3c"),
    "drape": (LINEN, "7f8c96 9c5a4a c0ae8c 5c7a72 6a5a7c b8b4a8 3f5670 a8804c"),
    "white": (PLAIN, "d9d9d5 d2d0c8 dcdad2 cfd3d4"),
    "steel": (PLAIN, "8d9296 7b8084 9a9c9c 6e7378"),
    "dark": (PLAIN, "35383b 2b2c2e 403c39 303438"),
    "black": (PLAIN, "17181a"),
    "hue": (PLAIN, "94483c 3d6a80 b8924c 5a7a58 b8b0a0 7d5468 48757c a0673f"),
    "hue2": (PLAIN, "b02418"),
    "drum": (PLAIN, "44607c 4f6d54 9a6c42 3a4c54 7c4038 3f5f80 66747c ac8a48"),
    "machine": (PLAIN, "c08a28 4c6f5c b0502c 5b6f80 c08a28 7a8a50 3f6a86 9a5a30"),
    "card": (PLAIN, "a5825a 97754f b08e66 8d6b48"),
    "green": (LINEN, "4a6b34 3c5c30 5d7a3e 48663a"),
    "pot": (PLAIN, "9a5a3c c8c2b6 4a4c50 7c4630"),
    "screen": (PLAIN, "3a5f80 24303c 4c7c94 1c2228", 0.35),
    "lamp": (PLAIN, "fff0d8 f4f6ff ffe6c0 fff4e6", 1.0),
}
NAMES = list(STUFF)

# Floor, walls, ceiling, m from floor to ceiling, whether a door leads out at the back.
SHELL = {
    "office": ("carpet", "wall", "ceil", 3.2, True), "meeting": ("carpet", "wall", "ceil", 3.2, True),
    "living": ("boards", "wall", "ceil", 2.7, True), "bedroom": ("carpet", "wall", "ceil", 2.7, True),
    "kitchen": ("ftile", "wall", "ceil", 2.7, True), "shop": ("ftile", "wall", "ceil", 3.0, True),
    "works": ("concrete", "sheet", "concrete", 4.0, False), "plant": ("concrete", "concrete", "concrete", 3.2, True),
    "stairs": ("concrete", "wall", "ceil", 3.2, False),
}
BY = {"back": 0, "left": -90, "right": 90, "front": 180}


def on(wall, item, s, z=0.0):
    """Something with its back to a wall, s m along it (x, or y at the sides)."""
    x, y = {"back": (s, BACK + 0.05), "left": (-SIDE + 0.06, s), "right": (SIDE - 0.06, s), "front": (s, FRONT - 0.08)}[wall]
    return (item, x, y, BY[wall], z, False)


def at(item, x, y, turn=0.0, z=0.0):
    return (item, x, y, turn, z, True)


def lamps(item, *places):
    return [(item, x, y, r, None, False) for x, y, r in places]


def seat(x, y, turn):
    """A desk whose user sits at (x, y) and looks where turn says, and the chair."""
    a = math.radians(turn)
    return [at("desk", x - math.sin(a) * 0.75, y + math.cos(a) * 0.75, turn), at("officechair", x, y, turn + 12)]


CURTAINS = [on("front", "curtain", -1.75), on("front", "curtain", 1.75)]
CLOSED = [on("front", "curtain", -1.35), on("front", "curtain", -0.45), on("front", "curtain", 1.6)]
PANELS = lamps("panellamp", (-1.1, 0.7, 90), (1.1, 0.7, 90), (-1.1, -1.2, 90), (1.1, -1.2, 90))
ROOMS = {  # four ways each; the door's x at the back first
    "office": [
        (0.0, seat(-1.15, 1.0, 90) + seat(1.15, 1.0, -90) + seat(-1.15, -1.0, 90) + [on("back", "cabinet", 1.5), on("right", "whiteboard", -0.9), at("plant", 2.05, -1.95)]),
        (1.6, seat(-1.15, 0.5, 90) + seat(1.15, 0.5, -90) + [on("back", "bookshelf", -1.6), on("back", "bookshelf", -0.65), on("left", "hangings", 0.5), at("copier", 2.0, -1.0, 90), on("front", "blind", -1.1), on("front", "blind", 1.1)]),
        (-1.5, seat(-1.15, 1.2, 90) + seat(1.15, 1.2, -90) + seat(1.15, -0.9, -90) + [on("left", "cabinet", -1.0), on("left", "cabinet", -0.1), on("back", "whiteboard", 0.6), at("divider", 1.9, 0.2), at("plant", -2.0, 2.0)]),
        (0.4, seat(1.15, 1.1, -90) + seat(1.15, -0.8, -90) + [on("back", "cabinet", -1.1), on("back", "cabinet", -1.95), on("left", "bookshelf", 0.6), at("copier", -1.95, -0.6, -90), on("right", "hangings", -0.8), on("front", "blind", 1.1), at("plant", -2.0, 1.9)]),
    ],
    "meeting": [
        (1.7, [at("table", 0.0, 0.2)] + [at("officechair", x, y, r) for x, y, r in ((-0.7, 1.15, 180), (0.1, 1.15, 180), (0.8, -0.75, 0), (-0.1, -0.75, 0), (-0.8, -0.75, 0), (1.65, 0.2, 90))] + [on("back", "whiteboard", -0.6), at("plant", -2.0, 1.9)]),
        (-1.7, [at("table", 0.0, 0.0, 90)] + [at("officechair", x, y, r) for x, y, r in ((-0.95, 0.6, -90), (-0.95, -0.3, -90), (0.95, 0.7, 90), (0.95, -0.2, 90), (0.95, -0.9, 90))] + [on("back", "tv", 0.6), on("right", "cabinet", -1.5), on("front", "blind", -1.1), on("front", "blind", 1.1)]),
        (0.0, [at("sofa", -1.75, 0.2, -90), at("armchair", 0.3, 1.3, 160), at("coffeetable", -0.5, 0.2, 90), on("right", "bookshelf", 0.3), on("back", "picture", -1.3), at("plant", 2.0, 1.9), on("back", "cabinet", 1.6)]),
        (1.5, seat(0.0, -0.4, 0) + [at("officechair", -0.5, 1.4, 170), at("officechair", 0.5, 1.4, 190), on("back", "bookshelf", -0.5), on("back", "bookshelf", -1.45), on("left", "picture", 0.4), at("plant", 2.0, -1.0), at("sofa", 1.85, 0.6, 90)]),
    ],
    "living": [
        (-0.6, [at("sofa", -1.9, 0.2, -90), at("coffeetable", -0.8, 0.2, 90), on("right", "tv", 0.2), at("rug", -0.6, 0.2, 90), on("back", "bookshelf", 1.4), at("floorlamp", -2.0, -1.4), on("left", "picture", 0.2), at("plant", 2.0, 1.75)] + CURTAINS),
        (1.7, [at("sofa", -0.6, -1.75), at("coffeetable", -0.6, -0.65), at("rug", -0.6, -0.6), at("armchair", -1.8, 0.6, -70), on("back", "picture", -0.6, 0.1), on("right", "bookshelf", 0.1), at("floorlamp", 0.7, -1.9), on("right", "picture", 1.2)] + CLOSED),
        (0.2, [at("sofa", 1.9, -0.3, 90), on("left", "tv", -0.3), at("coffeetable", 0.8, -0.3, 90), at("rug", 0.5, -0.3, 90), on("back", "bookshelf", -1.7), on("back", "bookshelf", 1.6), at("armchair", 0.9, 1.35, 150), at("plant", -2.0, 1.7)] + CURTAINS),
        (-1.7, [at("diningtable", -0.9, 0.6), at("chair", -1.3, -0.1), at("chair", -0.5, -0.1), at("chair", -0.9, 1.35, 180), at("sofa", 1.9, 0.0, 90), on("back", "tv", 0.6), at("floorlamp", 1.9, -1.5), on("left", "picture", 0.6), on("right", "picture", 0.0, 0.15), at("plant", -2.1, -1.0)] + CURTAINS),
    ],
    "bedroom": [
        (1.6, [at("bed", -1.35, 0.1, -90), at("nightstand", -2.15, 1.25, -90), at("nightstand", -2.15, -1.05, -90), on("back", "wardrobe", -0.2), at("rug", 0.4, 0.2, 90), on("left", "picture", 0.1), on("right", "bookshelf", 0.9), at("chair", 1.9, -0.6, 100)] + CURTAINS),
        (-1.6, [at("bed", 0.6, -1.25), at("nightstand", -0.5, -2.0), at("nightstand", 1.7, -2.0), on("right", "wardrobe", 0.7), at("rug", 0.4, 0.5), on("back", "picture", 0.6, 0.1), on("left", "tv", 0.3)] + CLOSED),
        (-0.2, [at("bed", 1.35, 0.3, 90), at("nightstand", 2.15, -0.9, 90), on("left", "wardrobe", -0.6), on("right", "hangings", 0.3), at("chair", -1.6, 1.2, 200), at("desk", -1.9, 1.2, 90), on("back", "bookshelf", 1.7), at("rug", -0.4, 0.0, 90)] + CURTAINS),
        (0.9, [at("bed", -1.2, -1.25), at("nightstand", -0.1, -2.0), on("right", "bookshelf", -0.8), on("right", "wardrobe", 0.6), at("rug", 0.0, 0.6), at("armchair", -1.8, 1.2, -120), at("floorlamp", -2.1, 0.4)] + CLOSED),
    ],
    "kitchen": [
        (1.8, [on("back", "counter", -1.3), on("back", "upper", -1.3), on("back", "stove", 0.15), on("back", "fridge", 0.85), at("diningtable", 0.2, 0.7), at("chair", -0.3, 0.0), at("chair", 0.6, 0.0), at("chair", 0.2, 1.4, 180), on("right", "picture", 0.6)] + CURTAINS),
        (-1.8, [on("right", "counter", 0.1), on("right", "upper", 0.1), on("right", "stove", 1.55), on("back", "fridge", 1.9), on("back", "bookshelf", 0.2), at("diningtable", -1.1, 0.6, 90), at("chair", -1.1, -0.35), at("chair", -0.35, 0.8, 90), on("left", "hangings", 0.6), on("front", "blind", 0.0)]),
        (0.4, [on("left", "counter", -0.3), on("left", "upper", -0.3), on("left", "stove", 1.15), on("back", "fridge", -1.5), at("diningtable", 1.2, 0.3, 90), at("chair", 0.45, 0.5, -90), at("chair", 1.95, 0.1, 90), at("chair", 1.2, 1.3, 170), on("back", "picture", 1.6)] + CURTAINS),
        (1.7, [on("back", "counter", -1.0), on("back", "upper", -1.0), on("back", "fridge", 0.5), on("left", "stove", -1.4), at("coffeetable", 0.4, 0.8), at("sofa", 1.9, 0.6, 90), at("plant", -2.0, 1.7), on("left", "picture", 0.3), on("front", "blind", -1.1), on("front", "blind", 1.1)]),
    ],
    "shop": [
        (1.9, [at("gondola", -1.2, 0.1, 90), at("gondola", 1.1, -0.5, 90), on("back", "cooler", -1.4), on("back", "cooler", 0.0), at("till", 1.4, 1.5, 10), on("back", "exitsign", 1.9), on("left", "hangings", 1.2)]),
        (-1.9, [at("gondola", 0.0, -0.9), at("gondola", 0.0, 0.6), on("back", "cooler", 1.5), on("back", "cooler", 0.1), at("till", -1.6, 1.4, -80), on("right", "bookshelf", 0.9), on("back", "exitsign", -1.9)]),
        (0.0, [at("sofa", -1.9, 0.6, -90), at("coffeetable", -0.9, 0.6, 90), at("till", 1.2, -0.6, 180), at("plant", 2.0, 1.8), at("plant", -2.0, -1.9), at("armchair", -0.9, 1.75, 180), on("back", "picture", -1.4), on("back", "hangings", 1.5), on("back", "exitsign", 0.0)]),
        (1.4, [at("diningtable", -1.4, 0.9), at("chair", -1.4, 0.2), at("chair", -1.4, 1.6, 180), at("diningtable", 1.2, 1.0, 90), at("chair", 0.5, 1.0, -90), at("chair", 1.9, 1.0, 90), at("till", -0.6, -1.2, 180), on("back", "bookshelf", -1.3), on("back", "cooler", 0.1), on("right", "hangings", 0.9)]),
    ],
    "works": [
        (0.0, [on("left", "rack", 0.6), on("back", "rack", 0.9), at("crate", 1.4, 1.1, 8), at("drums", -1.7, -1.6, 20), at("crate", 1.5, 0.0, -14)]),
        (0.0, [at("lathe", -1.3, 0.8, 90), on("right", "bench", 0.4), on("back", "rack", -0.9), at("drums", 1.4, -1.5), at("crate", 0.9, 1.6, 30)]),
        (0.0, [on("back", "rack", -1.0), on("right", "rack", -0.7), at("crate", -1.5, 1.2), at("crate", -1.5, 0.1, 12), at("lathe", 1.3, 1.5, 175)]),
        (0.0, [on("left", "bench", 0.7), on("back", "bench", 0.9), at("lathe", 1.6, 0.5, -90), at("drums", -1.7, -1.5, 60), at("drums", 1.8, 1.8), at("crate", 0.2, 1.5, -8)]),
    ],
    "plant": [
        (1.8, [at("boiler", -1.5, -1.2), at("boiler", -0.2, -1.3), on("back", "pipes", 0.0), on("right", "switchgear", 0.4), (("duct", 0.0, 0.7, 0.0, None, False))]),
        (-1.8, [at("fan", 1.3, -0.9, 0), at("fan", -1.2, 0.4, 90), ("duct", 1.3, 0.0, 90, None, False), on("left", "switchgear", 1.3), on("back", "pipes", 0.0)]),
        (0.0, [on("back", "switchgear", -1.6), on("right", "switchgear", -0.8), on("right", "switchgear", 0.8), at("boiler", -1.5, 0.6), ("duct", -1.2, 0.0, 90, None, False), at("drums", 1.6, 1.9, 40)]),
        (1.7, [at("fan", -1.3, -0.7, 0), at("boiler", 1.4, 0.2), on("left", "pipes", 0.0), ("duct", 0.0, -1.3, 0, None, False), at("crate", 0.3, 1.4, 20)]),
    ],
    "stairs": [
        (0.0, [at("stairs", -1.0, 0.0), on("back", "liftdoor", 1.3), on("back", "exitsign", 0.4), on("right", "extinguisher", -0.9), at("plant", 2.0, 1.7)]),
        (0.0, [at("stairs", 1.0, 0.0), on("back", "liftdoor", -1.4), on("left", "liftdoor", -0.2), on("left", "extinguisher", 1.0), on("back", "exitsign", -0.4)]),
        (0.0, [at("stairs", -0.9, -0.2), on("back", "door", 1.5), on("right", "liftdoor", 0.6), on("back", "exitsign", 1.5, 0.05), on("right", "picture", -0.8)]),
        (0.0, [at("stairs", 0.9, -0.2), on("back", "door", -1.5), on("left", "liftdoor", 0.5), on("back", "exitsign", -1.5, 0.05), at("plant", -2.0, 1.8)]),
    ],
}
LAMPS = {"office": PANELS, "meeting": PANELS, "shop": PANELS, "living": lamps("ceilinglamp", (0.0, 0.0, 0)), "bedroom": lamps("ceilinglamp", (0.0, 0.0, 0)),
    "kitchen": lamps("ceilinglamp", (0.2, 0.6, 0)), "works": lamps("strip", (-1.2, 0.3, 0), (1.2, 0.3, 0)), "plant": lamps("strip", (0.0, 1.2, 0), (0.0, -0.4, 0)),
    "stairs": lamps("panellamp", (0.0, 1.5, 0), (0.0, -1.0, 0))}


def colour(name, look):
    c = STUFF[name][1].split()
    h = c[look % len(c)]
    return tuple(int(h[k:k + 2], 16) for k in (0, 2, 4))


def palette():
    """rooms_palette.png: what is made of NAMES[x] in look y; alpha 0 for what glows."""
    from PIL import Image
    img = Image.new("RGBA", (32, LOOKS))
    for y in range(LOOKS):
        for x, n in enumerate(NAMES):
            img.putpixel((x, y), colour(n, y) + (255 - round(255 * (STUFF[n][2] if len(STUFF[n]) > 2 else 0.0)),))
    img.save(os.path.join(OUT, "rooms_palette.png"))


# --- in Blender ------------------------------------------------------------------------

def catalogue():
    """item -> its parts [(stuff, mesh)] in metres."""
    import sculta
    out = {}
    for name, me in sorted(sculta.parts(os.path.join(ROOT, "tools", "city", "furniture.sculta")).items()):
        item, stuff = name.split(".")[0].split("__")
        out.setdefault(item, []).append((stuff, me))
    return out


def layout(room, variant):
    """What stands in a room: (item, x, y, turn, z, whether it hangs)."""
    rng = random.Random("%d %s %d" % (SEED, room, variant))
    tall = SHELL[room][3]
    door, things = ROOMS[room][variant]
    if SHELL[room][4]:
        things = things + [on("back", "door", door)]
    out = []
    for item, x, y, turn, z, free in things + LAMPS[room]:
        if free:
            x, y, turn = x + rng.uniform(-0.05, 0.05), y + rng.uniform(-0.05, 0.05), turn + rng.uniform(-5.0, 5.0)
        out.append((item, x, y, turn, tall if z is None else z, z is None))
    return out


def shell(room, variant):
    """The partitions, the ceiling and the floor's covering, each in bits: (stuff, bmesh)."""
    from mathutils import Vector
    from fracture_bake import box, cut
    floor, wall, ceil, tall, _ = SHELL[room]
    rng = random.Random("%d %s %d shell" % (SEED, room, variant))
    out = []
    for stuff, lo, hi, n in ((wall, (-SIDE, BACK - 0.05, 0.0), (SIDE, BACK, tall), 7), (wall, (-SIDE - 0.04, BACK, 0.0), (-SIDE, FRONT, tall), 5),
            (wall, (SIDE, BACK, 0.0), (SIDE + 0.04, FRONT, tall), 5), (ceil, (-SIDE, BACK, tall - 0.03), (SIDE, FRONT, tall), 5),
            (floor, (-SIDE, BACK, -0.01), (SIDE, FRONT, 0.004), 4)):
        pts = [Vector([rng.uniform(lo[k], hi[k]) for k in range(3)]) for _ in range(n)]
        for _ in range(3):  # spread out
            for i, p in enumerate(pts):
                best = max((Vector([rng.uniform(lo[k], hi[k]) for k in range(3)]) for _ in range(12)), key=lambda q: min([(q - o).length for j, o in enumerate(pts) if j != i]))
                if min((best - o).length for j, o in enumerate(pts) if j != i) > min((p - o).length for j, o in enumerate(pts) if j != i):
                    pts[i] = best
        for i, p in enumerate(pts):
            b = box(lo, hi)
            if cut(b, [((q - p).normalized(), (p + q) / 2, 1.0, (0.0, 1.0, 0.0)) for j, q in enumerate(pts) if j != i], True):
                out.append((stuff, b))
            else:
                b.free()
    return out


def bits(room, variant, items, far=False):
    """A room's fragments: [[(stuff, bmesh in metres), ...], ...], the shell's first."""
    import bmesh
    from mathutils import Matrix
    from fracture_bake import box
    out = [[s] for s in shell(room, variant)]
    for item, x, y, turn, z, _ in layout(room, variant):
        put = Matrix.Translation((x, y, z)) @ Matrix.Rotation(math.radians(turn), 4, "Z")
        parts = []
        for stuff, me in items[item]:
            bm = bmesh.new()
            bm.from_mesh(me)
            if far:  # the box round it
                lo = [min(v.co[k] for v in bm.verts) for k in range(3)]
                hi = [max(v.co[k] for v in bm.verts) for k in range(3)]
                bm.free()
                bm = box(lo, [max(h, l + 0.01) for l, h in zip(lo, hi)])
            bm.transform(put)
            parts.append((stuff, bm))
        out.append(parts)
    return out


def mesh_of(name, frags, tall, placed=None):
    """One mesh of a room's fragments, pressed into the kit's cell, and their data."""
    import bmesh
    import bpy
    import numpy as np
    from mathutils import Vector
    from fracture_bake import hull, snug
    whole = bmesh.new()
    lay = [whole.loops.layers.uv.new(n) for n in ("UVMap", "UV2", "shard", "place", "rest", "thick")]
    listed = []
    for k, parts in enumerate(frags):
        pts = [v.co.copy() for _, b in parts for v in b.verts]
        if placed is None:
            ps, _vol = hull(pts)
            ps = [Vector((p.x, p.y, FLOOR + p.z * CLEAR / tall)) for p in (ps if len(ps) > 3 else pts)]
            mid = sum(ps, Vector()) / len(ps)
            vol, axes, half = snug(ps)
            thin = Vector(axes[int(np.argmin(half))]).normalized()
            if thin.y > 0:
                thin = -thin
            solid = sum(abs(b.calc_volume()) for _, b in parts)
            off = max(math.degrees(math.acos(min(1.0, max(abs(float(x)) for x in row)))) for row in axes)
            listed.append({"at": [round(v, 3) for v in (mid.x, mid.z, -mid.y)], "half": sorted((round(float(v), 3) for v in half), reverse=True), "volume": round(solid, 4),
                "fill": round(solid / vol if vol > 0 else 0.0, 3), "tilt": round(off, 1), "bars": 0, "of": "room", "stuff": parts[0][0],
                "hull": [[round(v, 3) for v in (q.x - mid.x, q.z - mid.z, mid.y - q.y)] for q in ps]})
            thick = float(min(half))
        else:
            mid, thin, thick = placed[k]
        if placed is None:
            listed[-1]["_"] = (mid, thin, thick)
        for stuff, b in parts:
            slot, col = STUFF[stuff][0], NAMES.index(stuff)
            b.normal_update()
            bmesh.ops.triangulate(b, faces=b.faces)
            vs = {v: whole.verts.new((v.co.x, v.co.y, FLOOR + v.co.z * CLEAR / tall)) for v in b.verts if v.link_faces}
            for f in b.faces:
                if f.calc_area() < 1e-6:
                    continue
                g = whole.faces.new([vs[v] for v in f.verts])
                n = f.normal
                for l, m in zip(f.loops, g.loops):
                    c = l.vert.co
                    a = (c.x, c.y) if abs(n.z) > max(abs(n.x), abs(n.y)) else ((c.x if abs(n.y) > abs(n.x) else c.y), c.z)
                    m[lay[0]].uv = (a[0] / SCALE[slot], a[1] / SCALE[slot])
                    m[lay[1]].uv = (slot, 1.0 - col)  # glTF turns V over
                    m[lay[2]].uv = (k, 1.0 - mid.x)
                    m[lay[3]].uv = (mid.z, 1.0 + mid.y)
                    m[lay[4]].uv = (thin.x, 1.0 - thin.z)
                    m[lay[5]].uv = (-thin.y, 1.0 - thick)
            b.free()
    me = bpy.data.meshes.new(name)
    whole.to_mesh(me)
    whole.free()
    me.materials.append(bpy.data.materials.get("rooms") or bpy.data.materials.new("rooms"))
    me.use_auto_smooth = True
    me.auto_smooth_angle = math.radians(35)
    for p in me.polygons:
        p.use_smooth = True
    o = bpy.data.objects.new(name, me)
    bpy.context.collection.objects.link(o)
    return o, listed


def rooms():
    import bpy
    from fracture_bake import links
    bpy.ops.wm.read_factory_settings(use_empty=True)
    items = catalogue()
    out, table = [], {}
    for room in ROOMS:
        for v in range(VARIANTS):
            name = "%s_%d" % (room, v)
            o, listed = mesh_of(name, bits(room, v, items), SHELL[room][3])
            f, _ = mesh_of(name + "_far", bits(room, v, items, True), SHELL[room][3], [b.pop("_") for b in listed])
            links(listed)
            table[name] = listed
            out += [o, f]
            print("ROOM %s: %d fragments, %d triangles, %d far" % (name, len(listed), len(o.data.polygons), len(f.data.polygons)))
            assert len(listed) <= 46
    bpy.ops.object.select_all(action="DESELECT")
    for o in out:
        o.select_set(True)
    path = os.path.join(OUT, "broken_rooms")
    bpy.ops.export_scene.gltf(filepath=path + ".new.glb", export_format="GLB", use_selection=True, export_image_format="NONE", export_apply=False)
    os.replace(path + ".new.glb", path + ".glb")
    with open(path + ".json", "w", encoding="utf-8") as f:
        json.dump(table, f, separators=(",", ":"))


def pictures(only, folder):
    """A room's looks as pictures <room>_<look>.png and <room>_<look>_z.png in
    `folder`; <room>_<look>_bare.png is what the furniture hides: walls, door and lamps;
    _plan.png and _tall.png are colours and heights from above. PARTS (look bare plan): only those."""
    import bpy
    bpy.ops.wm.read_factory_settings(use_empty=True)
    items = catalogue()
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    sc.cycles.use_denoising = False
    sc.cycles.max_bounces = 5
    sc.view_settings.view_transform = "Standard"
    sc.render.image_settings.file_format = "PNG"
    cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
    sc.collection.objects.link(cam)
    sc.camera = cam
    cam.rotation_euler = (math.radians(90), 0, math.radians(180))  # looks along -y
    cam.data.sensor_fit = "HORIZONTAL"
    cam.data.sensor_width = 5.0
    cam.data.lens = EYE
    cam.data.clip_start = EYE - 0.02
    sc.world = bpy.data.worlds.new("w")
    sc.world.use_nodes = True
    sc.world.node_tree.nodes["Background"].inputs[1].default_value = 0.0
    strips = {}
    for k in ("albedo", "normal", "orm"):
        strips[k] = bpy.data.images.load(os.path.join(OUT, "rooms_%s.jpg" % k))
    n = 9
    depth = bpy.data.materials.new("depth")
    depth.use_nodes = True
    t = depth.node_tree
    t.nodes.clear()
    d = t.nodes.new("ShaderNodeCameraData")
    m = t.nodes.new("ShaderNodeMath")
    m.operation = "SUBTRACT"
    m.inputs[1].default_value = EYE
    q = t.nodes.new("ShaderNodeMath")
    q.operation = "DIVIDE"
    q.inputs[1].default_value = DEEP
    e = t.nodes.new("ShaderNodeEmission")
    o = t.nodes.new("ShaderNodeOutputMaterial")
    parts = os.environ.get("PARTS", "look bare plan").split()
    height = bpy.data.materials.new("height")
    height.use_nodes = True
    h = height.node_tree
    h.nodes.clear()
    up = h.nodes.new("ShaderNodeSeparateXYZ")
    storey = h.nodes.new("ShaderNodeMath")
    storey.operation = "DIVIDE"
    h.links.new(h.nodes.new("ShaderNodeNewGeometry").outputs["Position"], up.inputs[0])
    h.links.new(up.outputs[2], storey.inputs[0])
    shine = h.nodes.new("ShaderNodeEmission")
    h.links.new(storey.outputs[0], shine.inputs[0])
    h.links.new(shine.outputs[0], h.nodes.new("ShaderNodeOutputMaterial").inputs[0])
    t.links.new(d.outputs["View Z Depth"], m.inputs[0])
    t.links.new(m.outputs[0], q.inputs[0])
    t.links.new(q.outputs[0], e.inputs[0])
    t.links.new(e.outputs[0], o.inputs[0])

    def dress(stuff, look):
        name = "%s %d" % (stuff, look)
        mat = bpy.data.materials.get(name)
        if mat:
            return mat
        mat = bpy.data.materials.new(name)
        mat.use_nodes = True
        t = mat.node_tree
        b = t.nodes["Principled BSDF"]
        lin = [((c / 255 + 0.055) / 1.055) ** 2.4 for c in colour(stuff, look)]
        glow = STUFF[stuff][2] if len(STUFF[stuff]) > 2 else 0.0
        uv = t.nodes.new("ShaderNodeUVMap")
        uv.uv_map = "UVMap"
        fr = t.nodes.new("ShaderNodeVectorMath")
        fr.operation = "FRACTION"
        sq = t.nodes.new("ShaderNodeVectorMath")
        sq.operation = "MULTIPLY_ADD"
        sq.inputs[1].default_value = (1.0, 0.98 / n, 0.0)
        sq.inputs[2].default_value = (0.0, (n - 1 - STUFF[stuff][0] + 0.01) / n, 0.0)
        img = t.nodes.new("ShaderNodeTexImage")
        img.image = strips["albedo"]
        mul = t.nodes.new("ShaderNodeVectorMath")
        mul.operation = "MULTIPLY"
        mul.inputs[1].default_value = [2.0 * c for c in lin]
        t.links.new(uv.outputs[0], fr.inputs[0])
        t.links.new(fr.outputs[0], sq.inputs[0])
        t.links.new(sq.outputs[0], img.inputs[0])
        t.links.new(img.outputs[0], mul.inputs[0])
        t.links.new(mul.outputs[0], b.inputs["Base Color"])
        b.inputs["Roughness"].default_value = 0.6
        if glow:
            b.inputs["Emission Color"].default_value = (*lin, 1.0)
            b.inputs["Emission Strength"].default_value = 1.6 * glow
        return mat

    for room in ROOMS:
        if only and room not in only:
            continue
        tall = SHELL[room][3]
        for look in range(int(os.environ.get("LOOK", 0)), LOOKS, int(os.environ.get("STEP", 1))):  # several at once
            for o in [o for o in bpy.data.objects if o != cam]:
                bpy.data.objects.remove(o, do_unlink=True)
            hides = []
            high = []  # what hangs from the ceiling
            placed = layout(room, look % VARIANTS)
            frags = bits(room, look % VARIANTS, items)
            for k, frag in enumerate(frags):
                item = k - (len(frags) - len(placed))
                for stuff, bm in frag:
                    me = bpy.data.meshes.new("p")
                    uv = bm.loops.layers.uv.get("UVMap") or bm.loops.layers.uv.new("UVMap")
                    bm.normal_update()
                    s = SCALE[STUFF[stuff][0]]
                    for f in bm.faces:
                        for l in f.loops:
                            c = l.vert.co
                            a = (c.x, c.y) if abs(f.normal.z) > max(abs(f.normal.x), abs(f.normal.y)) else ((c.x if abs(f.normal.y) > abs(f.normal.x) else c.y), c.z)
                            l[uv].uv = (a[0] / s, a[1] / s)
                    bm.to_mesh(me)
                    bm.free()
                    me.materials.append(dress(stuff, look))
                    sc.collection.objects.link(bpy.data.objects.new("p", me))
                    if item >= 0 and placed[item][0] != "door" and not placed[item][5]:
                        hides.append(sc.collection.objects[-1])
                    elif item >= 0 and placed[item][5]:
                        high.append(sc.collection.objects[-1])
            for x, y, z, sx, sy, watts, turn in ((0.0, 0.0, tall - 0.12 if room not in ("works", "plant") else tall - 0.6, 3.0, 3.0, 46.0, 0), (0.0, FRONT + 0.3, tall * 0.62, 4.6, tall * 0.7, 34.0, 1)):
                li = bpy.data.lights.new("l", "AREA")
                li.shape = "RECTANGLE"
                li.size, li.size_y = sx, sy
                li.energy = watts * (tall / 2.7) ** 1.5
                lo = bpy.data.objects.new("l", li)
                lo.location = (x, y, z)
                lo.rotation_euler = (math.radians(-90), 0, 0) if turn else (0, 0, 0)
                lo.visible_camera = False
                sc.collection.objects.link(lo)
            cam.location = (0.0, FRONT + EYE, tall / 2)
            sc.render.resolution_x = PICTURE[0]
            sc.render.resolution_y = round(PICTURE[0] * tall / 5.0)
            path = os.path.join(folder, "%s_%d" % (room, look))

            def shot(suffix, samples, material=None):
                sc.cycles.samples = samples
                sc.view_layers[0].material_override = material
                sc.view_settings.view_transform = "Raw" if material else "Standard"
                sc.render.filepath = path + suffix
                sc.render.image_settings.color_depth = "16" if material else "8"
                bpy.ops.render.render(write_still=True)

            cam.data.type = "PERSP"
            cam.data.clip_start = EYE - 0.02
            cam.rotation_euler = (math.radians(90), 0, math.radians(180))
            if "look" in parts:
                shot(".png", 110)
                shot("_z.png", 1, depth)
            if "bare" in parts:  # their shadows stay
                sc.render.resolution_percentage = 50
                for o in hides:
                    o.visible_camera = False
                shot("_bare.png", 64)
                sc.render.resolution_percentage = 100
                for o in hides:
                    o.visible_camera = True
            if "plan" in parts:
                for o in high:
                    o.visible_camera = False
                cam.data.type = "ORTHO"
                cam.data.ortho_scale = 5.0
                cam.data.clip_start = 0.001
                cam.rotation_euler = (0, 0, 0)
                cam.location = (0.0, FRONT - 2.5 * PLAN[1] / PLAN[0], tall - 0.03)
                sc.render.resolution_x, sc.render.resolution_y = PLAN
                storey.inputs[1].default_value = tall
                shot("_plan.png", 48)
                shot("_tall.png", 1, height)
            print("PICTURE", path, flush=True)


def sheet(folder):
    """rooms_look.png: all pictures, a row of looks for every room, alpha how
    deep; rooms_bare.png: the same without the furniture, half as wide and high;
    rooms_plan.png: from above, the window at the top, alpha how high of the storey."""
    import numpy as np
    from PIL import Image
    out = Image.new("RGBA", (PICTURE[0] * LOOKS, PICTURE[1] * len(ROOMS)))
    small = (PICTURE[0] // 2, PICTURE[1] // 2)
    bare = Image.new("RGB", (small[0] * LOOKS, small[1] * len(ROOMS)))
    plan = Image.new("RGBA", (PLAN[0] * LOOKS, PLAN[1] * len(ROOMS)))

    def raw(path):
        z = np.asarray(Image.open(path)).astype(np.float32)
        z = z[..., 0] if z.ndim == 3 else z
        return np.clip(z / (65535.0 if z.max() > 255 else 255.0), 0, 1)
    for i, room in enumerate(ROOMS):
        for look in range(LOOKS):
            path = os.path.join(folder, "%s_%d" % (room, look))
            c = Image.open(path + ".png").convert("RGB").resize(PICTURE, Image.BOX)
            z = Image.fromarray(raw(path + "_z.png")).resize(PICTURE, Image.NEAREST)
            c.putalpha(Image.fromarray(np.round(np.asarray(z) * 255).astype(np.uint8)))
            out.paste(c, (PICTURE[0] * look, PICTURE[1] * i))
            bare.paste(Image.open(path + "_bare.png").convert("RGB").resize(small, Image.BOX), (small[0] * look, small[1] * i))
            top = np.dstack([np.asarray(Image.open(path + "_plan.png").convert("RGB")).astype(np.float32), raw(path + "_tall.png") * 255.0])[:, ::-1]
            for k in range(round(TRAIL * PLAN[0] / 5.0)):
                top[1:] = np.where(top[:-1, :, 3:] > top[1:, :, 3:] + 8.0, top[:-1], top[1:])
            plan.paste(Image.fromarray(np.round(top).astype(np.uint8)), (PLAN[0] * look, PLAN[1] * i))
    plan.save(os.path.join(OUT, "rooms_plan.png"))
    out.save(os.path.join(OUT, "rooms_look.png"))
    bare.save(os.path.join(OUT, "rooms_bare.png"))


if __name__ == "__main__":
    sys.path.insert(0, os.path.join(ROOT, "tools"))
    args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else sys.argv[1:]
    {"palette": lambda: palette(), "rooms": lambda: rooms(), "pictures": lambda: pictures(args[2:], args[1]), "sheet": lambda: sheet(args[1])}[args[0]]()
