#!/usr/bin/env python3
"""Spec v2.4 R5: fetches the real models the cockpits are kitbashed from.

    python3 tools/fetch_cockpit.py [modular_scifi_megakitstandard.zip]   # a local copy skips the download
    PYTHONPATH=tools python3 tools/fetch_cockpit.py --derived              # after derive_cockpit_kit.py and the import

Quaternius's Modular SciFi MegaKit (CC0; only the glTF pieces the kit uses and
the textures they reference are kept) and Poly Haven instruments and props
(CC0) go into assets/_source/ with their manifest entries; --derived writes
the cockpit_kit entry and binds the cockpit slots. Then run
tools/gen_credits.py and tools/asset_policy.py --write.
"""
import datetime
import io
import json
import os
import sys
import urllib.request
import zipfile

from fetch_blood import MANIFEST, ROOT, SLOTS, sha
from fetch_mech import OGA, fetch_packs
from fetch_scatter import fetch

MEGA = "Modular SciFi MegaKit[Standard]/"
# megakit glTF pieces (tools/derive_cockpit_kit.py)
PIECES = ["Walls/WallBand_Straight", "Walls/WallAstra_Straight_Flat", "Walls/TopCables_Straight",
    "Walls/ShortWall_AccentStrip_Straight", "Platforms/Platform_3Plates", "Platforms/Platform_Squares",
    "Platforms/Platform_CenterPlate", "Platforms/Platform_Window_Wide", "Columns/Column_Simple", "Columns/Column_Hollow",
    "Props/Prop_PipeHolder", "Props/Prop_Light_Small", "Props/Prop_ItemHolder", "Props/Prop_Vent_Small",
    "Props/Prop_Computer"]
# Poly Haven id -> what it becomes
MODELS = {
    "vintage_spacecraft_instrument": "the left side console", "vintage_radio_transceiver": "the radio and the switches",
    "retro_multimeter": "a gauge and the push buttons", "drill_press_01": "the levers",
    "mounted_fluorescent_lights": "the ceiling lights", "old_gas_mask": "the hanging gas mask",
    "BarberShopChair_01": "the pilot's seat", "circuit_board": "exposed electronics",
    "modular_electric_cables": "the hanging cable",
}
SHARED = ["ph_power_box_01", "ph_metal_plate_02"]
KIT = "assets/models/cockpit/cockpit_kit.glb"
IDS = ["panoramic_canopy", "wide_visor", "dome", "narrow_slit"]
# shared part slots -> kit node (Cockpit, PanelControl)
PARTS = {"cockpit.part.dressing": "cockpit_dressing", "cockpit.part.bezel": "bezel", "cockpit.part.lamp": "lamp",
    "cockpit.part.hanger_mask": "hanger_mask",
    "cockpit.part.hanger_cable": "hanger_cable", "cockpit.part.control_base": "control_base",
    "cockpit.part.button": "button", "cockpit.part.switch": "switch", "cockpit.part.guard": "guard",
    "cockpit.part.lever": "lever", "cockpit.part.dial": "dial", "cockpit.part.dial_plate": "dialplate",
    "cockpit.part.wiper": "wiper"}


def megakit(local: str) -> None:
    """Keeps PIECES and the textures their glTFs reference."""
    data = open(local, "rb").read() if local else urllib.request.urlopen(urllib.request.Request(
        OGA + "modular_scifi_megakitstandard.zip", headers={"User-Agent": "Mozilla/5.0 (asset fetch)"}),
        timeout=900).read()
    z = zipfile.ZipFile(io.BytesIO(data))
    keep = [MEGA + "License_Standard.txt"]
    for p in PIECES:
        keep += [MEGA + "glTF/%s.gltf" % p, MEGA + "glTF/%s.bin" % p]
        for img in json.loads(z.read(MEGA + "glTF/%s.gltf" % p)).get("images", []):
            keep.append(MEGA + "Textures/" + img["uri"])
    tmp = os.path.join(ROOT, "assets", "_source", "oga_scifi_megakit_full.zip")
    open(tmp, "wb").write(data)
    pack = ("oga_scifi_megakit", "scifi_megakit.zip", "", sorted(set(keep)), "Modular SciFi MegaKit [Standard]",
        "https://opengameart.org/content/modular-sci-fi-megakit", "Quaternius", "CC0-1.0",
        "https://creativecommons.org/publicdomain/zero/1.0/")
    fetch_packs([pack], [tmp], [], "cockpit kit")
    os.remove(tmp)


def derived() -> None:
    manifest = json.load(open(MANIFEST, encoding="utf-8"))
    entries = {e["id"]: e for e in manifest["entries"]}
    slots = json.load(open(SLOTS, encoding="utf-8"))
    have = {s["slot_id"]: s for s in slots["slots"]}
    bind = {"cockpit.%s.interior" % c: "cockpit_" + c for c in IDS}
    bind.update(PARTS)
    for sid, node in bind.items():
        s = have.get(sid)
        if s is None:
            s = {"slot_id": sid, "category": "cockpits", "priority": 1}
            slots["slots"].append(s)
        s.update({"path": "res://" + KIT, "node": node, "fallback_path": "res://" + KIT, "manifest_ids": ["cockpit_kit"],
            "status": "real"})
    for pid in MODELS:
        entries["ph_" + pid]["used_in_slots"] = []
    entries.pop("authored_cockpit_kits", None)
    folder = os.path.dirname(KIT)
    files = [KIT] + sorted(os.path.join(folder, f) for f in os.listdir(os.path.join(ROOT, folder))
        if f.startswith("cockpit_kit_") and not f.endswith(".import"))  # textures the import pulled out
    entries["cockpit_kit"] = {
        "id": "cockpit_kit", "name": "Cockpit interiors and controls", "type": "model",
        "source_name": "OpenGameArt.org", "source_url": "https://opengameart.org/content/modular-sci-fi-megakit",
        "author": "Quaternius (Modular SciFi MegaKit); Poly Haven artists (see the sources)", "license": "CC0-1.0",
        "license_url": "https://creativecommons.org/publicdomain/zero/1.0/",
        "date_downloaded": entries.get("cockpit_kit", {}).get("date_downloaded", datetime.date.today().isoformat()),
        "sha256": sha([os.path.join(ROOT, f) for f in files]), "local_paths": files,
        "modifications": "tools/derive_cockpit_kit.py: the cockpits of data/mech/cockpit_bank.tres kitbashed "
            "from the MegaKit's wall, floor, column, window and prop pieces (walls, ceiling and floor cut away where "
            "the pilot looks out through a pane, window frames trimmed from the floor window, struts from the "
            "column) and Poly Haven instruments (the spacecraft instrument, the radio, the multimeter, the breaker "
            "box, a circuit board, ceiling tubes, the seat); the shared parts the game places (screen bezels from "
            "the floor window, warning lamps, the hanging gas mask and cable, and the panel controls: the item "
            "holder's base, the multimeter's dial as the button, the radio's morse key as the switch under the "
            "multimeter's handle as its guard, the drill press's feed handle as the lever), scaled and decimated; "
            "the textures repainted near black, dulled and worn with the metal plate's rust.",
        "used_in_slots": sorted(bind), "approval": "approved", "provenance": "derived",
        "derived_from": ["oga_scifi_megakit"] + ["ph_" + p for p in MODELS] + SHARED,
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
        fetch(MODELS, "Kitbashed into the cockpits (assets/models/cockpit/cockpit_kit.glb: %s) by "
            "tools/derive_cockpit_kit.py.", "cockpit.kit.%s")
        megakit(sys.argv[1] if len(sys.argv) > 1 else "")
