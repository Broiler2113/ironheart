#!/usr/bin/env python3
"""Spec v2.4 R8: fetches the real trees and rock scans (Poly Haven, CC0) the
nature kit is derived from, with the leaves' cut-out maps.

Sources go to assets/_source/ph_<id>/ (skipped when already there). The ones
in HEAVY are git-ignored: the manifest keeps their checksum and this script
downloads them again. Then run tools/derive_nature.py and derive_terrain.py (Blender), the Godot
import, `fetch_nature.py --derived` (lists the derived files in the entries
and binds the biome slots; after fetch_world.py, whose sets are in the kits)
and tools/gen_credits.py.
"""
import json
import os
import sys

from fetch_scatter import API, MANIFEST, ROOT, SRC, fetch, get

OUT = os.path.join("assets", "models", "nature")
# Poly Haven id -> (derived models, what they are used for).
MODELS = {
    "fir_tree_01": (["tree_fir", "tree_burnt"], ["biome.forest.kit", "biome.tundra.kit"]),
    "tree_small_02": (["tree_broadleaf"], ["city.prop.tree", "biome.city.kit"]),
    "island_tree_02": (["tree_swamp"], ["biome.swamp.kit"]),
    "quiver_tree_01": (["tree_quiver"], ["biome.desert.kit"]),
    "mountainside": (["terrain_kit", "crag"], ["biome.mountains.kit", "biome.dam.kit", "biome.tundra.kit", "biome.volcanic.kit"]),  # tools/derive_terrain.py
}
HEAVY = ["fir_tree_01", "tree_small_02"]
# Slot -> its kit's main model; the entries that name the slot are its sources.
KITS = {
    "city.prop.tree": "tree_broadleaf", "biome.city.kit": "tree_broadleaf", "biome.forest.kit": "tree_fir",
    "biome.swamp.kit": "tree_swamp", "biome.desert.kit": "tree_quiver", "biome.mountains.kit": "terrain_kit",
    "biome.dam.kit": "terrain_kit", "biome.tundra.kit": "terrain_kit", "biome.volcanic.kit": "terrain_kit",
}
SLOTS = os.path.join("data", "content_slots.json")
HEAVY_NOTE = " The raw source is too large for the repository: tools/fetch_nature.py downloads it."


def cutouts(pid: str) -> None:
    """The 1K alpha maps: glTF downloads leave them out."""
    for key, res in json.loads(get("%s/files/%s" % (API, pid))).items():
        if key.endswith("alpha"):
            url = res["1k"]["png"]["url"]
            path = os.path.join(SRC, "ph_" + pid, "textures", os.path.basename(url))
            if not os.path.exists(path):
                open(path, "wb").write(get(url))


def add_derived() -> None:
    manifest = json.load(open(MANIFEST, encoding="utf-8"))
    entries = {e["id"]: e for e in manifest["entries"]}
    here = sorted(f for f in os.listdir(os.path.join(ROOT, OUT)) if not f.endswith(".import") and f != ".gitkeep")
    for pid, (names, slots) in MODELS.items():
        e = entries["ph_" + pid]
        e["used_in_slots"] = slots
        if pid in HEAVY and HEAVY_NOTE not in e["modifications"]:
            e["modifications"] += HEAVY_NOTE
        e["local_paths"] = [p for p in e["local_paths"] if not p.startswith(OUT) and pid not in HEAVY] \
            + [os.path.join(OUT, f) for f in here if any(f.startswith((n + ".", n + "_")) for n in names)]
    json.dump(manifest, open(MANIFEST, "w", encoding="utf-8"), indent=2)
    doc = json.load(open(SLOTS, encoding="utf-8"))
    for s in doc["slots"]:
        if s["slot_id"] in KITS:
            s.update({"path": "res://%s/%s.glb" % (OUT, KITS[s["slot_id"]]), "status": "real",
                "manifest_ids": [i for i, e in entries.items() if s["slot_id"] in e["used_in_slots"]]})
    with open(SLOTS, "w", encoding="utf-8") as out:
        json.dump(doc, out, indent=2)
        out.write("\n")


if __name__ == "__main__":
    if "--derived" not in sys.argv:
        fetch({pid: ", ".join(names) for pid, (names, _slots) in MODELS.items()},
            "Turned into assets/models/nature/ (%s) by tools/derive_nature.py or derive_terrain.py.", "%s")
        for model in MODELS:
            cutouts(model)
    add_derived()
