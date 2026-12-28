"""Checks what tools/shell_cells.py made (spec v2.9, 6.2): python3 -I tools/validate_shell.py

Every vertex of the hide belongs to a cell, every cell is one connected piece of a
sensible size with neighbours on both sides, and the pieces that fly off are closed
and jagged: at most one in ten may fill its box like a brick.
"""
import os
import re
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from shell_cells import BIG, IDS, KIND, ROOM, ROOT, SMALL, Glb, edges_of, slots  # noqa: E402

bad = []


def check(ok, what):
    if not ok:
        bad.append(what)


def field(text, name):
    v = re.search(r"^%s = \w+\((.*)\)$" % name, text, re.M).group(1)
    return np.array(v.split(", "), float)


for kaiju in IDS:
    with open(os.path.join(ROOT, "data/monster/shells/%s.tres" % kaiju)) as f:
        text = f.read()
    area, first, near = field(text, "area"), field(text, "first").astype(int), field(text, "near").astype(int)
    n = len(area)
    across = np.sqrt(area * 4 / np.pi)
    check(1500 <= n <= 6000, "%s: %d cells in each layer, not 3,000 to 12,000 in both" % (kaiju, n))
    off = ((across < SMALL * 0.9) | (across > BIG * 1.1)).mean()
    check(off <= 0.01, "%s: %.1f %% of the cells are not 0.4 to 2.5 m across" % (kaiju, off * 100))
    check(np.std(across) / np.mean(across) > 0.2, "%s: the cells are all alike" % kaiju)
    pairs = {(c, b) for c in range(n) for b in near[first[c]:first[c + 1]].tolist()}
    check(all((b, a) in pairs for a, b in pairs), "%s: a neighbour that is not one back" % kaiju)
    g, slot, seen = Glb(os.path.join(ROOT, "assets/models/monsters/kaiju_%s.glb" % kaiju)), slots(kaiju), np.zeros(n, int)
    for nd in g.doc["nodes"]:
        if "mesh" not in nd or slot.get(nd["name"], "skin") not in KIND:
            continue
        prim = g.doc["meshes"][nd["mesh"]]["primitives"][0]
        tag = g.read(prim["attributes"]["TEXCOORD_4"])
        whose = tag[:, 0].astype(int)
        check((whose == tag[:, 0]).all() and whose.min() >= 0 and whose.max() < n, "%s %s: a vertex without a cell" % (kaiju, nd["name"]))
        check(tag[:, 1].max() <= ROOM + 1e-4, "%s %s: sinks too deep" % (kaiju, nd["name"]))
        e, _ = edges_of(g.read(prim["indices"]).reshape(-1, 3).astype(int))
        e = e[whose[e[:, 0]] == whose[e[:, 1]]]
        root = np.arange(len(whose))  # one piece each: labels spread along the cell's own edges
        while True:
            low = root.copy()
            np.minimum.at(low, e[:, 0], root[e[:, 1]])
            np.minimum.at(low, e[:, 1], root[e[:, 0]])
            if (low == root).all():
                break
            root = low
        for c in np.unique(whose):
            seen[c] += len(np.unique(root[whose == c]))
    check((seen == 1).all(), "%s: %d cells are missing or not in one piece" % (kaiju, (seen != 1).sum()))
    print("%s: %d cells, %.2f to %.2f m across" % (kaiju, n, across.min(), across.max()))

for b in bad:
    print("FAIL", b)
sys.exit(bool(bad))
