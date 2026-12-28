#!/usr/bin/env python3
"""Spec v2.4 R7 and R8: fetches the real CC0 models the city kit is made of
(the two modular facade kits, roof dressing, street props, cars) and the
texture sets of the villages' houses and the dam into assets/_source/<id>/
with their manifest entries, and the towers' facades (ambientCG) as
assets/models/city/kit_<style>_<map>.jpg. Then run
tools/derive_city_kit.py (Blender), the Godot import,
`fetch_city.py --derived` (the derived entry and the slots),
tools/gen_credits.py and tools/asset_policy.py --write.
"""
import datetime
import io
import json
import os
import sys
import zipfile

from PIL import Image

from fetch_blood import LICENSE_URL, MANIFEST, OGA, ROOT, SLOTS, fetch as fetch_files, get, sha
from fetch_scatter import API, fetch
from fetch_world import SRC, entry, import_as, keep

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
# Kit -> the sheet of window bays it wears, with lit rooms behind the glass
# (tools/derive_city_kit.py TOWERS).
TOWERS = {"glass": "Facade023B", "stone": "Facade025B", "fins": "Facade021B"}
# Poly Haven texture set -> the kit whose walls or roofs it is (tools/derive_city_kit.py WEAR).
SETS = {"weathered_plank_siding": "house", "old_stone_wall": "cottage", "red_brick_03": "cottage",
    "mixed_brick_wall": "cottage", "distressed_painted_planks": "house", "clay_roof_tiles_03": "house", "grey_roof_tiles": "house",
    "roof_tiles_14": "house", "concrete_layers_02": "dam", "rust_coarse_01": "wreck", "blue_metal_plate": "tank"}
# The surfaces of rooms and furniture (tools/furnish.py), in its slices' order.
ROOMS = ["plastered_wall", "oak_veneer_01", "laminate_floor_02", "poly_wool_herringbone", "rough_linen", "long_white_tiles", "floor_tiles_06",
    "corrugated_iron", "concrete_floor_worn_001"]
SOURCES = (["ph_" + p for p in MODELS] + [m[0] for m in OGA_MODELS] + ["ac_" + a.lower() for a in TOWERS.values()]
    + ["ph_" + p for p in [*SETS, *ROOMS]] + ["ph_Barrel_01", "ac_leaking001", "ph_rock_07", "ph_rubble", "ph_factory_brick", "ph_worn_asphalt", "ph_metal_plate_02", "ph_green_metal_rust"])
OUT = os.path.join("assets", "models", "city")
# Slot -> the derived file it binds (all of them city_kit).
BIND = {
    "city.building.%s" % a: "kit_%s.glb" % k for a, k in (("residential", "apartments"), ("house", "house"), ("cottage", "cottage"),
        ("landmark", "glass"), ("office", "factory"), ("warehouse", "factory"), ("dam", "dam"),
        ("highway", "highway"), ("shed", "shed"), ("stack", "stack"), ("tank", "tank"), ("tower_glass", "glass"), ("tower_stone", "stone"), ("tower_fins", "fins"))
} | {"city.prop.car": "prop_car.glb", "city.prop.lamp_post": "prop_lamp.glb", "city.prop.fuel_tank": "prop_fuel_tank.glb",
    "city.prop.fuel_pump": "prop_pump.glb", "city.prop.canopy": "prop_canopy.glb",
    "city.prop.transformer": "prop_transformer.glb", "city.prop.shop": "prop_shop.glb",
    "city.fracture.patterns": "rubble.glb", "city.interior.rooms": "broken_rooms.glb"}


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
    for style, asset in TOWERS.items():
        files = facade(style, asset)
        eid = "ac_" + asset.lower()
        entries[eid] = {
            "id": eid, "name": asset, "type": "texture", "source_name": "ambientCG", "source_url": "https://ambientcg.com/view?id=" + asset,
            "author": "Lennart Demes (ambientCG)", "license": "CC0-1.0", "license_url": "https://docs.ambientcg.com/license/",
            "date_downloaded": entries.get(eid, {}).get("date_downloaded", today), "sha256": sha([os.path.join(ROOT, f) for f in files]),
            "local_paths": files, "modifications": "2K Color/NormalGL/Emission maps renamed; ORM packed at 1K from AmbientOcclusion, "
                "Roughness and Metalness.",
            "used_in_slots": ["city.building.tower_" + style], "approval": "approved", "provenance": "sourced", "derived_from": [],
        }
    for pid, style in {**SETS, **dict.fromkeys(ROOMS, "rooms")}.items():
        files = json.loads(get("%s/files/%s" % (API, pid)))
        urls = [files[m]["1k"]["jpg"]["url"] for m in ("Diffuse", "nor_gl", "arm")]
        paths = [keep(u, os.path.join(SRC, "ph_" + pid, os.path.basename(u))) for u in urls]
        entries["ph_" + pid] = entry("ph_" + pid, pid, "texture", paths, paths, "1K diffuse, nor_gl and arm maps, unmodified; slices of "
            "kit_%s_*.jpg by tools/derive_city_kit.py." % style if style != "rooms" else "1K diffuse, nor_gl and arm maps, unmodified; slices of rooms_*.jpg by tools/fetch_city.py.",
            {"wreck": ["city.fracture.patterns"], "rooms": ["city.interior.rooms"]}.get(style, ["city.building." + style]))
        print("set", pid)
    wreck()
    manifest["entries"] = list(entries.values())
    json.dump(manifest, open(MANIFEST, "w", encoding="utf-8"), indent=2)
    open(MANIFEST, "a").write("\n")


# What shows where a piece broke (tools/fracture_bake.py CORE): the set's files up to the map's name, its mean brightness (linear).
INSIDE = [("ph_rubble/rubble", 0.3), ("ph_factory_brick/factory_brick", 0.16), ("ph_weathered_plank_siding/weathered_plank_siding", 0.17),
    ("ph_rust_coarse_01/rust_coarse_01", 0.05)]


def wreck() -> None:
    """wreck_<map>.jpg: concrete, brick, wood and steel as they are inside; rooms_<map>.jpg: what rooms and
    their furniture are made of, grey, to be painted (tools/furnish.py STUFF)."""
    strips("wreck", INSIDE, False)
    strips("rooms", [("ph_%s/%s" % (p, p), 0.5) for p in ROOMS], True)


def strips(name: str, slices: list, grey: bool) -> None:
    n = 512
    for k in ("albedo", "normal", "orm"):
        strip = Image.new("RGB", (n, n * len(slices)))
        for i, (stem, tone) in enumerate(slices):
            read = lambda m: Image.open(os.path.join(SRC, stem + "_%s_1k.jpg" % m)).convert("RGB").resize((n, n), Image.BOX)
            if k == "orm" and not os.path.exists(os.path.join(SRC, stem + "_arm_1k.jpg")):
                a = Image.merge("RGB", (read("ao").getchannel(0), read("rough").getchannel(0), Image.new("L", (n, n))))
            else:
                a = read({"albedo": "diff", "normal": "nor_gl", "orm": "arm"}[k])
            if k == "albedo":  # to its tone (gamma 2.2 is close enough for a mean)
                a = a.convert("L").convert("RGB") if grey else a
                mean = sum(((v / 255.0) ** 2.2) * w for v, w in zip(a.resize((1, 1), Image.BOX).getpixel((0, 0)), (0.2126, 0.7152, 0.0722)))
                a = a.point(lambda v, g=(tone / mean) ** (1 / 2.2): min(255, round(v * g)))
            strip.paste(a, (0, n * i))
        path = os.path.join(ROOT, OUT, "%s_%s.jpg" % (name, k))
        strip.save(path, quality=90)
        array_import(path, len(slices))


def array_import(path: str, slices: int) -> None:
    """A strip is a texture array to Godot."""
    if not os.path.exists(path + ".import"):
        open(path + ".import", "w").write("[remap]\n\nimporter=\"2d_array_texture\"\ntype=\"CompressedTexture2DArray\"\n\n[params]\n\n"
            "compress/mode=2\nmipmaps/generate=true\nmipmaps/limit=-1\nslices/horizontal=1\nslices/vertical=%d\n" % slices)


def facade(style: str, asset: str) -> list:
    """A tower's facade maps, unless they are there."""
    files = {k: os.path.join(OUT, "kit_%s_%s.jpg" % (style, k)) for k in ("albedo", "normal", "orm", "glow")}
    if not all(os.path.exists(os.path.join(ROOT, f)) for f in files.values()):
        z = zipfile.ZipFile(io.BytesIO(get("https://ambientcg.com/get?file=%s_2K-JPG.zip" % asset)))
        read = lambda m: z.read("%s_2K-JPG_%s.jpg" % (asset, m))
        for k, m in {"albedo": "Color", "normal": "NormalGL", "glow": "Emission"}.items():
            open(os.path.join(ROOT, files[k]), "wb").write(read(m))
        orm = [Image.open(io.BytesIO(read(m))).convert("L").resize((1024, 1024), Image.BOX) for m in ("AmbientOcclusion", "Roughness", "Metalness")]
        Image.merge("RGB", orm).save(os.path.join(ROOT, files["orm"]), quality=92)
    for k, f in files.items():
        import_as(f, mipmaps__generate=True, compress__normal_map=int(k == "normal"))
    print("facade", style, asset)
    return list(files.values())


def derived() -> None:
    """The derived entry (every file of assets/models/city/ the derive and the
    Godot import made) and the slots it binds. Run after the import."""
    manifest = json.load(open(MANIFEST, encoding="utf-8"))
    entries = {e["id"]: e for e in manifest["entries"]}
    fetched = [f for a in TOWERS.values() for f in entries["ac_" + a.lower()]["local_paths"]]
    files = sorted(os.path.join(OUT, f) for f in os.listdir(os.path.join(ROOT, OUT)) if not f.endswith(".import"))
    files = [f for f in files if f not in fetched]
    paths = [os.path.join(ROOT, f) for f in files]
    for mid in ["ph_" + p for p in MODELS] + [m[0] for m in OGA_MODELS]:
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
            "placed; the rubble chunk is a scanned rock cut flat and dressed in poured and broken concrete. Decimated to budgets. Towers: cell pieces cut in relief after the "
            "facade sheets' depth maps, backed with the kit's walls. tools/fracture_bake.py: broken_<kit>, every piece in "
            "four ways of breaking (seed 28; rebar in the concrete), wreck_* its insides. tools/furnish.py: broken_rooms and the pictures rooms_look, rooms_bare and rooms_plan, "
            "rooms and furniture modelled in Sculta (tools/city/furniture.sculta) wearing rooms_*, set out by a table. The elevated highway, the sheet "
            "metal hall, the smokestack, the storage tank and the loose timbers and girders are modelled for the game in Sculta "
            "(tools/city/kits.sculta, wreck.sculta) and wear the listed texture sets.",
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
