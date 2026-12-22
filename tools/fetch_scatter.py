#!/usr/bin/env python3
"""Spec v2.3 S6: fetches the real CC0 Poly Haven models the dense scatter
(street dressing, yard and industrial clutter, rocks, undergrowth) is made of.

Each model's 1K glTF (the mesh buffer and the diffuse, normal and ARM maps)
goes to assets/_source/ph_<id>/ (skipped when already there) and gets an
ASSET_MANIFEST.json entry. Then run tools/derive_scatter.py (Blender:
decimated game meshes), the Godot import, `fetch_scatter.py --derived` (lists
the derived files in the entries) and tools/gen_credits.py.
"""
import datetime
import hashlib
import json
import os
import urllib.request

ROOT = os.getcwd()
SRC = os.path.join(ROOT, "assets", "_source")
MANIFEST = os.path.join(ROOT, "assets", "ASSET_MANIFEST.json")
API = "https://api.polyhaven.com"
UA = {"User-Agent": "Mozilla/5.0 (asset fetch)"}

# Poly Haven id -> scatter slug (see tools/derive_scatter.py for its triangle budget).
MODELS = {
    "fire_hydrant": "hydrant", "concrete_road_barrier_02": "barrier", "metal_trash_can": "trash_can",
    "painted_wooden_bench": "bench", "trashbag": "trash_bag", "cardboard_box_01": "box",
    "wooden_crate_02": "crate", "Barrel_01": "barrel", "plastic_crate_03": "plastic_crate",
    "propane_tank": "propane_tank", "small_lpg_tank": "lpg_tank", "rusted_wheel_rim_01": "wheel_rim",
    "planter_box_01": "planter", "modular_chainlink_fence": "fence",
    "rock_moss_set_01": "rock_moss", "rock_07": "rock", "rock_09": "rock_flat", "boulder_01": "boulder",
    "shrub_02": "shrub", "shrub_04": "shrub_tall", "fern_02": "fern", "tree_stump_01": "stump",
    "dead_tree_trunk": "log",
}


def get(url: str) -> bytes:
    with urllib.request.urlopen(urllib.request.Request(url, headers=UA), timeout=300) as r:
        return r.read()


def main() -> None:
    fetch(MODELS, "Decimated into assets/models/scatter/%s.glb by tools/derive_scatter.py.", "world.scatter.%s")


def fetch(models: dict, note: str, slot: str) -> None:
    """Fetches each Poly Haven id's 1K glTF and writes its manifest entry
    (`note` and `slot` take the slug)."""
    manifest = json.load(open(MANIFEST, encoding="utf-8"))
    entries = {e["id"]: e for e in manifest["entries"]}
    today = datetime.date.today().isoformat()
    for pid, slug in models.items():
        folder = os.path.join(SRC, "ph_" + pid)
        os.makedirs(folder, exist_ok=True)
        gltf = json.loads(get("%s/files/%s" % (API, pid)))["gltf"]["1k"]["gltf"]
        paths = [os.path.join(folder, os.path.basename(gltf["url"]))]
        if not os.path.exists(paths[0]):
            open(paths[0], "wb").write(get(gltf["url"]))
        for rel, inc in gltf["include"].items():
            if rel.endswith(".bin") or (rel.endswith("_1k.jpg") and "aged" not in rel and "disp" not in rel):
                path = os.path.join(folder, rel)
                os.makedirs(os.path.dirname(path), exist_ok=True)
                if not os.path.exists(path):
                    open(path, "wb").write(get(inc["url"]))
                paths.append(path)
        info = json.loads(get("%s/info/%s" % (API, pid)))
        digest = hashlib.sha256()
        for p in paths:
            digest.update(open(p, "rb").read())
        entries["ph_" + pid] = {
            "id": "ph_" + pid, "name": info["name"], "type": "model", "source_name": "Poly Haven",
            "source_url": "https://polyhaven.com/a/" + pid, "author": ", ".join(info["authors"]),
            "license": "CC0-1.0", "license_url": "https://polyhaven.com/license",
            "date_downloaded": entries.get("ph_" + pid, {}).get("date_downloaded", today),
            "sha256": digest.hexdigest(), "local_paths": [os.path.relpath(p, ROOT) for p in paths],
            "modifications": "1K glTF; no aged or displacement maps. " + note % slug,
            "used_in_slots": [slot % slug], "approval": "approved", "provenance": "sourced",
            "derived_from": [],
        }
        print(pid, "->", slug, sum(os.path.getsize(p) for p in paths) // 1024, "KB")
    manifest["entries"] = list(entries.values())
    json.dump(manifest, open(MANIFEST, "w", encoding="utf-8"), indent=2)


def add_derived() -> None:
    """Lists each model's derived GLB and the textures Godot's import pulled
    out of it (<slug>_<image>) in its manifest entry. Run after the import."""
    manifest = json.load(open(MANIFEST, encoding="utf-8"))
    entries = {e["id"]: e for e in manifest["entries"]}
    slug_of = {slug: "ph_" + pid for pid, slug in MODELS.items()}
    out = os.path.join("assets", "models", "scatter")
    owned = {}
    for f in sorted(os.listdir(os.path.join(ROOT, out))):
        if f.endswith(".import"):
            continue
        owner = max((s for s in slug_of if f == s + ".glb" or f.startswith(s + "_")), key=len)
        owned.setdefault(slug_of[owner], []).append(os.path.join(out, f))
    for eid, files in owned.items():
        e = entries[eid]
        e["local_paths"] = [p for p in e["local_paths"] if not p.startswith(out)] + files
    json.dump(manifest, open(MANIFEST, "w", encoding="utf-8"), indent=2)


if __name__ == "__main__":
    import sys
    if "--derived" not in sys.argv:
        main()
    add_derived()
