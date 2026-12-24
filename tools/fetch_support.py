#!/usr/bin/env python3
"""Spec v2.4 R6: fetches the real models the support carriers are made from.

    python3 tools/fetch_support.py [attackchopper.zip BiCopter.zip]   # local copies skip the download
    PYTHONPATH=tools python3 tools/fetch_support.py --derived          # after derive_support.py and the import

Keeps the attack helicopter's FBX with one of its textures and the bicopter's
FBX in assets/_source/oga_*/ with their manifest entries; --derived writes the
support_kit entry and binds the support slots. Then run tools/gen_credits.py.
"""
import datetime
import json
import os
import sys

from fetch_blood import MANIFEST, ROOT, SLOTS, sha
from fetch_mech import fetch_packs

PACKS = [
    ("oga_attack_chopper", "attack_chopper.zip", "attackchopper.zip",
        ["FBX/Attack_Helicopter.fbx", "Textures/Apache_Texture_Camo_Green.png", "Readme.txt"], "Attack Chopper",
        "https://opengameart.org/content/attack-chopper", "Geibu3D (Cheese Animal Productions)", "CC-BY-4.0",
        "https://creativecommons.org/licenses/by/4.0/"),
    ("oga_bicopter", "bicopter.zip", "BiCopter.zip", ["BiCopter.fbx"], "RC bicopter drone",
        "https://opengameart.org/content/rc-bicopter-drone", "SunixDev", "CC-BY-4.0",
        "https://creativecommons.org/licenses/by/4.0/"),
]
KIT = "assets/models/support/support_kit.glb"
# slot -> kit node (SupportUnit reads them by carrier)
NODES = {"support.carrier.aircraft.mesh": "aircraft", "support.carrier.drone.mesh": "drone",
    "support.carrier.shell.mesh": "shell"}


def derived() -> None:
    manifest = json.load(open(MANIFEST, encoding="utf-8"))
    entries = {e["id"]: e for e in manifest["entries"]}
    slots = json.load(open(SLOTS, encoding="utf-8"))
    have = {s["slot_id"]: s for s in slots["slots"]}
    for sid, node in NODES.items():
        s = have.get(sid)
        if s is None:
            s = {"slot_id": sid}
            slots["slots"].append(s)
        s.update({"category": "supports", "priority": 2, "path": "res://" + KIT, "node": node,
            "fallback_path": "res://" + KIT, "manifest_ids": ["support_kit"], "status": "real"})
    for mid, *_ in PACKS:
        entries[mid]["used_in_slots"] = []
    folder = os.path.dirname(KIT)
    files = [KIT] + sorted(os.path.join(folder, f) for f in os.listdir(os.path.join(ROOT, folder))
        if f.startswith("support_kit_") and not f.endswith(".import"))  # textures the import pulled out
    entries["support_kit"] = {
        "id": "support_kit", "name": "Support carriers", "type": "model", "source_name": "OpenGameArt.org",
        "source_url": "https://opengameart.org/content/attack-chopper",
        "author": "Geibu3D (attack helicopter), SunixDev (bicopter drone)", "license": "CC-BY-4.0",
        "license_url": "https://creativecommons.org/licenses/by/4.0/",
        "date_downloaded": entries.get("support_kit", {}).get("date_downloaded", datetime.date.today().isoformat()),
        "sha256": sha([os.path.join(ROOT, f) for f in files]), "local_paths": files,
        "modifications": "tools/derive_support.py: the attack helicopter as the air strike carrier (scaled to 16 m, "
            "turned to fly along -Z, its rotors as spinning nodes), one of its missiles as the artillery round "
            "(5 m, nose down) and the bicopter as the drone (3 m, decimated, its rotors as spinning nodes).",
        "used_in_slots": sorted(NODES), "approval": "approved", "provenance": "derived",
        "derived_from": [p[0] for p in PACKS],
    }
    manifest["entries"] = list(entries.values())
    json.dump(manifest, open(MANIFEST, "w", encoding="utf-8"), indent=2)
    open(MANIFEST, "a").write("\n")
    json.dump(slots, open(SLOTS, "w", encoding="utf-8"), indent=2)
    open(SLOTS, "a").write("\n")


if __name__ == "__main__":
    if "--derived" in sys.argv:
        derived()
    else:
        fetch_packs(PACKS, sys.argv[1:], [], "support carriers")
