#!/usr/bin/env python3
"""Spec v2.4 R7: fetches the real CC0 models the city kit is made of (the two
modular facade kits, roof dressing, street props, cars) into
assets/_source/<id>/ with their manifest entries. Then run
tools/derive_city_kit.py (Blender), the Godot import,
`fetch_city.py --derived` (the derived entry and the slots),
tools/gen_credits.py and tools/asset_policy.py --write.
"""
import datetime
import json
import os
import sys

from fetch_blood import LICENSE_URL, MANIFEST, OGA, ROOT, SLOTS, fetch as fetch_files, sha
from fetch_scatter import fetch

# Poly Haven id -> piece (tools/derive_city_kit.py)
MODELS = {
    "modular_urban_apartments_facade": "apartments", "modular_factory_facade": "factory",
    "exterior_aircon_unit": "roof_ac", "modular_electricity_poles": "roof_mast", "wooden_bucket_02": "roof_tank",
    "street_lamp_01": "prop_lamp", "utility_box_01": "prop_pump", "utility_box_02": "prop_transformer",
}
PSX = OGA + "psx_style_cars_by_ggbot_august2023.zip#"
# The car variants: model, texture (tools/derive_city_kit.py CARS).
CARS = [("Car.obj", "car_blue.png"), ("Car2.obj", "car2_red.png"), ("Car3.obj", "car3_yellow.png"),
    ("Car4.obj", "car4_grey.png"), ("Car5_Taxi.obj", "car5_taxi.png"), ("Car7.obj", "car7_green.png"),
    ("Car8.obj", "Car8_grey.png"), ("Car.obj", "car_gray.png"), ("Wheel.obj", "wheel.png")]
OGA_MODELS = [
    ("oga_psx_cars", "PSX Style Cars", "https://opengameart.org/content/psx-style-cars", "GGBotNet",
        {PSX + n: n for pair in CARS for n in pair}),
    ("oga_uaz_452", "UAZ-452 utility van (lowpoly)", "https://opengameart.org/content/uaz-452-utility-van-lowpoly",
        "Mehozavr", {OGA + "uaz-452_onlymodelandtex.zip#" + n: n for n in ("uaz_452.fbx", "UazTex.png", "Wheel.png")}),
]
SOURCES = ["ph_" + p for p in MODELS] + [m[0] for m in OGA_MODELS] + ["ph_Barrel_01"]
OUT = os.path.join("assets", "models", "city")
# Slot -> the derived file it binds (all of them city_kit).
BIND = {
    "city.building.%s" % a: "kit_%s.glb" % k for a, k in (("residential", "apartments"), ("house", "apartments"),
        ("landmark", "apartments"), ("office", "factory"), ("warehouse", "factory"), ("dam", "factory"),
        ("highway", "factory"))
} | {"city.prop.car": "prop_car.glb", "city.prop.lamp_post": "prop_lamp.glb", "city.prop.fuel_tank": "prop_fuel_tank.glb",
    "city.prop.fuel_pump": "prop_pump.glb", "city.prop.canopy": "prop_canopy.glb",
    "city.prop.transformer": "prop_transformer.glb", "city.prop.shop": "prop_shop.glb",
    "city.fracture.patterns": "rubble.glb"}


def main() -> None:
    fetch(MODELS, "Cut into the city kit (assets/models/city/, piece %s) by tools/derive_city_kit.py.", "city.kit.%s")
    manifest = json.load(open(MANIFEST, encoding="utf-8"))
    entries = {e["id"]: e for e in manifest["entries"]}
    today = datetime.date.today().isoformat()
    for mid, name, page, author, files in OGA_MODELS:
        paths = fetch_files(mid, files)
        entries[mid] = {
            "id": mid, "name": name, "type": "model", "source_name": "OpenGameArt.org", "source_url": page,
            "author": author, "license": "CC0-1.0", "license_url": LICENSE_URL["CC0-1.0"],
            "date_downloaded": entries.get(mid, {}).get("date_downloaded", today),
            "sha256": sha(paths), "local_paths": [os.path.relpath(p, ROOT) for p in paths],
            "modifications": "None (the files used, out of the archive).", "used_in_slots": [],
            "approval": "approved", "provenance": "sourced", "derived_from": [],
        }
    manifest["entries"] = list(entries.values())
    json.dump(manifest, open(MANIFEST, "w", encoding="utf-8"), indent=2)
    open(MANIFEST, "a").write("\n")


def derived() -> None:
    """The derived entry (every file of assets/models/city/ the derive and the
    Godot import made) and the slots it binds. Run after the import."""
    manifest = json.load(open(MANIFEST, encoding="utf-8"))
    entries = {e["id"]: e for e in manifest["entries"]}
    files = sorted(os.path.join(OUT, f) for f in os.listdir(os.path.join(ROOT, OUT)) if not f.endswith(".import"))
    paths = [os.path.join(ROOT, f) for f in files]
    for mid in SOURCES[:-1]:  # the barrel is the scatter's too
        entries[mid]["used_in_slots"] = []
    entries["city_kit"] = {
        "id": "city_kit", "name": "City kit: building cells, roof dressing, street props, cars, rubble", "type": "model",
        "source_name": "Poly Haven", "source_url": "https://polyhaven.com/a/modular_urban_apartments_facade",
        "author": "Poly Haven artists (see the sources); GGBotNet, Mehozavr (OpenGameArt.org)",
        "license": "CC0-1.0", "license_url": LICENSE_URL["CC0-1.0"],
        "date_downloaded": entries.get("city_kit", {}).get("date_downloaded", datetime.date.today().isoformat()),
        "sha256": sha(paths), "local_paths": files,
        "modifications": "tools/derive_city_kit.py: the facade kits' window, door and plain wall modules cut into "
            "5 x 3 m cell pieces (side strips cut from the wall, Solidify thickness, the wall laid flat as the slab); "
            "roof dressing from the air conditioner, a utility pole preset and the wooden bucket on four poles; street "
            "props sized to their PropStats (the lamp, the utility boxes as pump and transformer, the explosive barrel as the fuel tank, a "
            "canopy of a slab on poles, a shop of kit walls round a roller shutter); car variants with their wheels "
            "placed; rubble chunks cut from the kit walls. Decimated to budgets.",
        "used_in_slots": sorted(BIND), "approval": "approved", "provenance": "derived", "derived_from": SOURCES,
    }
    slots = json.load(open(SLOTS, encoding="utf-8"))
    for s in slots["slots"]:
        if s["slot_id"] in BIND:
            s["path"] = "res://%s/%s" % (OUT, BIND[s["slot_id"]])
            s["manifest_ids"] = ["city_kit"]
            s["status"] = "real"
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
