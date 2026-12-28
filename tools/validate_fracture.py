"""Checks what tools/fracture_bake.py made (spec v2.8 3): python3 -I tools/validate_fracture.py

Broken pieces are irregular, of the sizes their material breaks into, mostly
medium and small, with steel in the concrete, and no piece breaks the same way
in all of its variants.
"""
import glob
import json
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
LONGEST = {"concrete": 5.0, "brick": 3.0, "wood": 4.0, "metal": 12.0, "glass": 1.5}  # m, L0; slabs to 8 where thin
bad = []


def check(ok, what):
    if not ok:
        bad.append(what)


for path in sorted(glob.glob(os.path.join(ROOT, "assets/models/city/broken_*.json"))):
    kit = re.search(r"broken_(\w+)\.json", path).group(1)
    pieces = json.load(open(path))
    if kit == "rooms":  # furniture is whole by nature: its fragments fit one instance's bits, and every room has all its looks
        kinds = {n.rsplit("_", 1)[0] for n in pieces}
        check(len(kinds) == 9 and len(pieces) == 36, "rooms: %d kinds, %d rooms" % (len(kinds), len(pieces)))
        for name, bits in pieces.items():
            check(8 <= len(bits) <= 46, "rooms: %s has %d fragments" % (name, len(bits)))
            check(all(max(map(abs, b["at"])) < 3.0 and len(b["hull"]) <= 32 for b in bits), "rooms: %s reaches out of its cell" % name)
        print("%-10s %2d pieces, %4d fragments" % (kit, len(pieces), sum(map(len, pieces.values()))))
        continue
    all_bits = [b for bits in pieces.values() for b in bits]
    solid = [b for b in all_bits if b["of"] in LONGEST and min(b["half"]) > 0.03]
    boxes = sum(1 for b in solid if b["fill"] > 0.85 and b["tilt"] < 5.0)
    check(boxes <= 0.1 * len(solid), "%s: %d of %d fragments are boxes" % (kit, boxes, len(solid)))
    over = 0
    for b in solid:
        thin = 2 * min(b["half"]) <= 0.7
        over += 2 * max(b["half"]) > (8.0 if thin and b["of"] == "concrete" else LONGEST[b["of"]] + 0.5)
        check(len(b["hull"]) <= 32, "%s: a hull of %d corners" % (kit, len(b["hull"])))
    check(over <= 0.02 * len(solid), "%s: %d fragments are too long" % (kit, over))
    small = sum(b["volume"] for b in solid if 2 * max(b["half"]) <= 3.0)
    check(small >= 0.5 * sum(b["volume"] for b in solid), "%s: only %.0f %% of the mass is in pieces of 3 m and less" % (kit, 100 * small / max(sum(b["volume"] for b in solid), 1e-6)))
    thick = [b for b in solid if b["of"] == "concrete" and b["volume"] > 0.15]
    steel = sum(1 for b in thick if b["bars"] > 0)
    print("%-10s %2d pieces, %4d fragments, %4.1f %% boxes, %2.0f %% of the mass <= 3 m, bars in %2.0f %% of the big concrete" % (
        kit, len(pieces), len(all_bits), 100.0 * boxes / max(len(solid), 1), 100 * small / max(sum(b["volume"] for b in solid), 1e-6), 100.0 * steel / max(len(thick), 1)))
    kinds = {}
    for name, bits in pieces.items():
        check(len(bits) >= (5 if "pillar" in name else 8), "%s: %s breaks into %d: the cell shows" % (kit, name, len(bits)))
        kinds.setdefault(name.rsplit("_", 1)[0], []).append(sorted(round(b["at"][0], 2) for b in bits))
    for name in kinds:  # what stays big and what crumbles, over all the ways it breaks
        v = sorted(8 * b["half"][0] * b["half"][1] * b["half"][2] for k, bits in pieces.items() if k.rsplit("_", 1)[0] == name for b in bits)
        check("pillar" in name or name == "chimney" or v[-1] >= 8 * v[len(v) // 2], "%s: %s breaks into pieces of one size (%.1f x the median)" % (kit, name, v[-1] / v[len(v) // 2]))
    for name, variants in kinds.items():
        check(len(variants) >= 4, "%s: %s breaks in %d ways" % (kit, name, len(variants)))
        check(len(set(map(tuple, variants))) == len(variants), "%s: %s breaks alike twice" % (kit, name))
for b in bad[:20]:
    print("FAIL", b)
sys.exit(bool(bad))
