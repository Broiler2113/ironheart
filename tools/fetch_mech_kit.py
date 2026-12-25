#!/usr/bin/env python3
"""Spec v2.4 R5/R6: fetches the real CC0 Poly Haven models the mech's weapon
and module kit is kitbashed from (with UNIT 666's two arm guns, already in
assets/_source/oga_unit666/) into assets/_source/ph_<id>/ with their manifest
entries. Then run tools/derive_mech_kit.py (Blender), the Godot import,
`fetch_mech_kit.py --derived` (the derived entry and the slots),
tools/gen_credits.py and tools/asset_policy.py --write.
"""
import datetime
import json
import os
import sys

from fetch_blood import MANIFEST, ROOT, SLOTS, sha
from fetch_scatter import API, fetch, get

# Poly Haven id -> what it becomes (tools/derive_mech_kit.py)
MODELS = {
    "old_military_compressor": "receivers, the heavy tread", "portable_generator": "plasma and reactor housings",
    "power_box_01": "capacitor banks", "ammo_box": "magazines", "security_camera_01": "the radar head",
    "portable_searchlight": "scopes and the visor", "overhead_crane": "gauss rails",
    "propane_torch_02": "the pilot light", "modular_airduct_circular_01": "missile tubes and fans",
    "modular_industrial_pipes_01": "barrels, muzzle rings and hoses",
}
# Already fetched for the city and the scatter; the kit uses them too.
SHARED = ["ph_exterior_aircon_unit", "ph_small_lpg_tank", "ph_utility_box_01"]
# The pipes' own steel at 2K: MechBody's "pipe" set, on every barrel and muzzle ring.
PIPES = "modular_industrial_pipes_01"
PIPE_MAPS = {"group01_diff": "albedo", "group01_nor_gl": "normal", "group01_arm": "orm"}
KIT = "assets/models/mech/mech_kit.glb"
CHASSIS = "assets/models/mech/chassis.glb"


def main() -> None:
    fetch(MODELS, "Kitbashed into the mech kit (assets/models/mech/mech_kit.glb: %s) by tools/derive_mech_kit.py.",
        "mech.kit.%s")
    pipe_set()


def pipe_set() -> None:
    files = json.loads(get("%s/files/%s" % (API, PIPES)))
    manifest = json.load(open(MANIFEST, encoding="utf-8"))
    entry = next(e for e in manifest["entries"] if e["id"] == "ph_" + PIPES)
    for src, name in PIPE_MAPS.items():
        path = "assets/textures/mech/pipe_%s.jpg" % name
        with open(os.path.join(ROOT, path), "wb") as f:
            f.write(get(files[src]["2k"]["jpg"]["url"]))
        if path not in entry["local_paths"]:
            entry["local_paths"].append(path)
    entry["sha256"] = sha([os.path.join(ROOT, p) for p in entry["local_paths"]])
    note = " Its first texture group at 2K is the steel of the mech's gun barrels."
    entry["modifications"] = entry["modifications"].replace(note, "") + note
    json.dump(manifest, open(MANIFEST, "w", encoding="utf-8"), indent=2)
    open(MANIFEST, "a").write("\n")


def derived() -> None:
    """The mech_kit entry (the GLB and the textures Godot's import pulled out
    of it) and the slots: each weapon and module slot binds its kit node (the
    old per-file name), each enemy chassis slot the player's real chassis.
    Run after the import."""
    manifest = json.load(open(MANIFEST, encoding="utf-8"))
    entries = {e["id"]: e for e in manifest["entries"]}
    folder = os.path.dirname(KIT)
    files = [KIT] + sorted(os.path.join(folder, f) for f in os.listdir(os.path.join(ROOT, folder))
        if f.startswith("mech_kit_") and not f.endswith(".import"))
    sources = ["ph_" + p for p in MODELS] + SHARED + ["oga_unit666"]
    for pid in MODELS:
        entries["ph_" + pid]["used_in_slots"] = []
    slots = json.load(open(SLOTS, encoding="utf-8"))
    bound = []
    for s in slots["slots"]:
        p = s.get("path", "")
        if "/models/weapons/" in p or "/models/mech/modules/" in p:
            s["node"] = os.path.splitext(os.path.basename(p))[0]
            s["path"] = "res://" + KIT
            s["manifest_ids"] = ["mech_kit"]
            s["status"] = "real"
            bound.append(s["slot_id"])
        elif "/models/mech/enemy/" in p:
            s["path"] = "res://" + CHASSIS
            s["manifest_ids"] = ["mech_chassis"]
            s["status"] = "real"
            entries["mech_chassis"].setdefault("used_in_slots", [])
            if s["slot_id"] not in entries["mech_chassis"]["used_in_slots"]:
                entries["mech_chassis"]["used_in_slots"].append(s["slot_id"])
    entries["mech_kit"] = {
        "id": "mech_kit", "name": "Mech weapon and module kit", "type": "model", "source_name": "Poly Haven",
        "source_url": "https://polyhaven.com/a/old_military_compressor",
        "author": "Poly Haven artists (see the sources); Esteban Lopez (UNIT 666, OpenGameArt.org)",
        "license": "CC-BY-4.0", "license_url": "https://creativecommons.org/licenses/by/4.0/",
        "date_downloaded": entries.get("mech_kit", {}).get("date_downloaded", datetime.date.today().isoformat()),
        "sha256": sha([os.path.join(ROOT, f) for f in files]), "local_paths": files,
        "modifications": "tools/derive_mech_kit.py: UNIT 666's rotary gun, cannon, shoulder pad and back dome (its "
            "texture sets, put on by MechBody) and Poly Haven machinery (repainted with the mech's paints) kitbashed "
            "into 13 forearm weapons (UNIT 666 receivers with pipe barrels, muzzle rings of the pipes' bolted flanges, "
            "ammo box magazines, a searchlight scope, gauss rails from the crane's rails, gas tanks) and 12 modules (heat sinks from "
            "the air conditioner, jump pack tanks over duct fans, a shield dome with duct rings, missile tubes in the "
            "utility cabinet, the camera as radar, the searchlight as visor, the compressor as tread, the generator "
            "as reactor, a power box tesla coil, the ammo box pod); scaled to the 30 m mech, decimated to budgets, "
            "with the muzzle, barrel spin, stake and heat-glow nodes.",
        "used_in_slots": sorted(bound), "approval": "approved", "provenance": "derived", "derived_from": sources,
    }
    manifest["entries"] = list(entries.values())
    json.dump(manifest, open(MANIFEST, "w", encoding="utf-8"), indent=2)
    open(MANIFEST, "a").write("\n")
    json.dump(slots, open(SLOTS, "w", encoding="utf-8"), indent=2)
    open(SLOTS, "a").write("\n")


if __name__ == "__main__":
    if "--derived" not in sys.argv:
        main()
    else:
        derived()
