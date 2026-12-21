#!/usr/bin/env python3
"""Spec v2.2 Q2: fetches the real CC0 organic PBR sets MasterOrganic uses.

Downloads each set into assets/_source/<id>/ (skipped when already there),
writes assets/textures/materials/<slug>_{albedo,normal,orm,height}.jpg
(ORM = AO, roughness, metal 0) and upserts the ASSET_MANIFEST.json entries.
Run from the repo root, then tools/gen_credits.py.
"""
import datetime
import hashlib
import io
import json
import os
import urllib.request
import zipfile

from PIL import Image

ROOT = os.getcwd()
SRC = os.path.join(ROOT, "assets", "_source")
OUT = os.path.join(ROOT, "assets", "textures", "materials")
MANIFEST = os.path.join(ROOT, "assets", "ASSET_MANIFEST.json")
PH = "https://dl.polyhaven.org/file/ph-assets/Textures/jpg"

# id, slug, source, name, author, maps or ambientCG asset, slots
SETS = [
    ("ac_leather008", "croc_scales", "ambientcg", "Leather 008 (crocodile skin)", "Leather008",
        ["material.master.organic", "monster.part.head", "monster.part.torso"]),
    ("ac_leather026", "chitin_smooth", "ambientcg", "Leather 026 (smooth black)", "Leather026",
        ["monster.part.plate"]),
    ("ac_travertine009", "bone_travertine", "ambientcg", "Travertine 009", "Travertine009",
        ["monster.part.plate", "monster.part.jaw"]),
    ("ac_ivory001a", "ivory_enamel", "ambientcg", "Ivory 001 A", "Ivory001A",
        ["monster.part.jaw", "monster.part.left_arm", "monster.part.right_arm"]),
    ("ph_leather_red_02", "flesh_hide", "polyhaven", "Leather Red 02", "leather_red_02",
        ["material.master.organic", "monster.part.core"]),
]
# Height maps for sets that are already in the game (same 1K size as theirs).
HEIGHTS = [("ph_brown_leather", "brown_leather"), ("ph_rock_face_03", "rock_face_03"),
    ("ph_volcanic_rock_tiles", "volcanic_rock_tiles")]


def get(url: str) -> bytes:
    with urllib.request.urlopen(url) as r:
        return r.read()


def fetch_ambientcg(asset: str, folder: str) -> dict:
    maps = {"albedo": "Color", "normal": "NormalGL", "rough": "Roughness", "ao": "AmbientOcclusion", "height": "Displacement"}
    path = lambda m: os.path.join(folder, "%s_2K-JPG_%s.jpg" % (asset, m))
    if not os.path.exists(path("Color")):
        z = zipfile.ZipFile(io.BytesIO(get("https://ambientcg.com/get?file=%s_2K-JPG.zip" % asset)))
        for n in z.namelist():  # keep only the maps, not the .blend/.usdc copies
            if any(n.endswith("_%s.jpg" % m) for m in maps.values()):
                open(os.path.join(folder, os.path.basename(n)), "wb").write(z.read(n))
    out = {k: Image.open(path(m)) if os.path.exists(path(m)) else None for k, m in maps.items()}
    out["files"] = [path(m) for m in maps.values() if os.path.exists(path(m))]
    return out


def fetch_polyhaven(asset: str, folder: str, res: str = "2k") -> dict:
    names = {"albedo": "coll1", "normal": "nor_gl", "arm": "arm", "height": "disp"}
    out = {"files": []}
    for key, m in names.items():
        path = os.path.join(folder, "%s_%s_%s.jpg" % (asset, m, res))
        if not os.path.exists(path):
            open(path, "wb").write(get("%s/%s/%s/%s_%s_%s.jpg" % (PH, res, asset, asset, m, res)))
        out[key] = Image.open(path)
        out["files"].append(path)
    arm = out.pop("arm").convert("RGB").split()
    out["ao"], out["rough"] = arm[0], arm[1]
    return out


def sha(paths: list) -> str:
    h = hashlib.sha256()
    for p in sorted(paths):
        h.update(open(p, "rb").read())
    return h.hexdigest()


def main() -> None:
    manifest = json.load(open(MANIFEST, encoding="utf-8"))
    entries = {e["id"]: e for e in manifest["entries"]}
    today = datetime.date.today().isoformat()
    for mid, slug, source, name, asset, slots in SETS:
        folder = os.path.join(SRC, mid)
        os.makedirs(folder, exist_ok=True)
        m = fetch_ambientcg(asset, folder) if source == "ambientcg" else fetch_polyhaven(asset, folder)
        size = m["albedo"].size
        m["albedo"].convert("RGB").save(os.path.join(OUT, slug + "_albedo.jpg"), quality=92)
        m["normal"].convert("RGB").save(os.path.join(OUT, slug + "_normal.jpg"), quality=95)
        ao = m["ao"].convert("L") if m["ao"] else Image.new("L", size, 255)
        orm = Image.merge("RGB", (ao.resize(size), m["rough"].convert("L").resize(size), Image.new("L", size, 0)))
        orm.save(os.path.join(OUT, slug + "_orm.jpg"), quality=92)
        m["height"].convert("L").save(os.path.join(OUT, slug + "_height.jpg"), quality=92)
        ac = source == "ambientcg"
        entries[mid] = {
            "id": mid, "name": name, "type": "texture",
            "source_name": "ambientCG" if ac else "Poly Haven",
            "source_url": "https://ambientcg.com/view?id=%s" % asset if ac else "https://polyhaven.com/a/%s" % asset,
            "author": "Lennart Demes (ambientCG)" if ac else "Rob Tuytel",
            "license": "CC0-1.0",
            "license_url": "https://docs.ambientcg.com/license/" if ac else "https://polyhaven.com/license",
            "date_downloaded": entries.get(mid, {}).get("date_downloaded", today),
            "sha256": sha(m["files"]),
            "local_paths": ["assets/textures/materials/%s_%s.jpg" % (slug, k) for k in ("albedo", "normal", "orm", "height")],
            "modifications": "2K %s maps renamed to _albedo/_normal(GL)/_height; ORM packed from %s." % (
                "Color/NormalGL/Displacement" if ac else "coll1/nor_gl/disp", "AmbientOcclusion and Roughness" if ac else "the ARM map's AO and roughness"),
            "used_in_slots": slots, "approval": "approved", "provenance": "sourced", "derived_from": [],
        }
    for mid, slug in HEIGHTS:
        path = os.path.join(SRC, mid, "%s_disp_1k.jpg" % slug)
        if not os.path.exists(path):
            open(path, "wb").write(get("%s/1k/%s/%s_disp_1k.jpg" % (PH, slug, slug)))
        Image.open(path).convert("L").save(os.path.join(OUT, slug + "_height.jpg"), quality=92)
        e = entries[mid]
        hp = "assets/textures/materials/%s_height.jpg" % slug
        if hp not in e["local_paths"]:
            e["local_paths"].append(hp)
            e["modifications"] += " 1K disp map added as _height (Q2 parallax)."
        e["sha256"] = sha([os.path.join(SRC, mid, f) for f in os.listdir(os.path.join(SRC, mid))])
    manifest["entries"] = list(entries.values())
    json.dump(manifest, open(MANIFEST, "w", encoding="utf-8"), indent=2)
    open(MANIFEST, "a").write("\n")


if __name__ == "__main__":
    main()
