#!/usr/bin/env python3
"""Spec v2.4 R8: fetches the real skies, terrain materials and mountains.

- SKIES: sky-only panoramas (Poly Haven "*_puresky", 2K HDR) into
  assets/textures/skies/, one per GradingPreset key (slots sky.hdri.<key>).
- SETS: PBR sets (Poly Haven, ambientCG; 1K) into
  assets/textures/materials/<slug>_{albedo,normal,orm[,emission]}.jpg.
- GROUND: what the maps stand on, a slice each of ground_albedo.jpg (with
  its occlusion in it) and ground_normal.jpg (its roughness in the blue one;
  `Ground.Layer` in the same order); MARKS: worn road paint
  (ambientCG) laid out as the lanes and crossings of street_marks.jpg.
- WATER, LIGHTNING: water, foam and slime pictures and lightning strikes from
  OpenGameArt.org.
- AREAS: elevation of four mountain ranges (public-domain USGS 3DEP data as
  served by the Terrain Tiles open data set; terrarium encoding: metres =
  R * 256 + G + B / 256 - 32768) stitched into assets/_source/usgs_terrain/,
  for tools/derive_terrain.py.

Run from the repo with PYTHONPATH=tools. Then derive_terrain.py (Blender),
the Godot import, `fetch_world.py --derived` (lists the derived files) and
tools/gen_credits.py.
"""
import datetime
import hashlib
import io
import json
import math
import os
import re
import sys
import zipfile

import numpy as np
from PIL import Image, ImageEnhance

from fetch_scatter import API, MANIFEST, ROOT, get

SRC = os.path.join("assets", "_source")
SKY = os.path.join("assets", "textures", "skies")
OUT = os.path.join("assets", "textures", "materials")
NATURE = os.path.join("assets", "models", "nature")
SLOTS = os.path.join(ROOT, "data", "content_slots.json")

SKIES = {
    "dawn": "kloppenheim_06_puresky", "day": "kloofendal_48d_partly_cloudy_puresky", "dusk": "belfast_sunset_puresky",
    "night": "kloppenheim_07_puresky", "overcast": "mud_road_puresky", "storm": "overcast_soil_puresky",
}
# asset (Poly Haven id, or "ac:" and the ambientCG one) -> (slug, the slots it serves)
SETS = {
    "rocky_terrain_02": ("far_grass", ["world.horizon"]),
    "aerial_rocks_02": ("far_rocks", ["world.horizon"]),
    "aerial_rocks_04": ("far_moor", ["world.horizon"]),
    "marble_cliff_05": ("far_cliff", ["world.horizon"]),
    "aerial_sand": ("far_sand", ["world.horizon"]),
    "cliff_side": ("far_mesa", ["world.horizon", "biome.desert.kit"]),
    "burned_ground_01": ("burnt_ground", ["world.horizon", "biome.volcanic.kit"]),
    "ac:Rock035": ("basalt", ["world.horizon", "biome.volcanic.kit"]),
    "ac:Lava004": ("lava_flow", ["biome.volcanic.kit"]),
    "ac:Lava001": ("lava_crust", ["biome.volcanic.kit"]),
    "ac:Ice003": ("lake_ice", ["biome.tundra.kit"]),
    "rubble": ("rubble", ["city.fracture.patterns"]),
}
# The ground's layers (Ground.Layer): a Poly Haven id, "ac:" and an ambientCG one or
# "=" and a set already in assets/textures/materials; saturation, brightness (of red, green and blue).
GROUND = [
    ("aerial_asphalt_01", 0.7, 0.78), ("ac:PavingStones128", 0.3, 0.6), ("aerial_grass_rock", 0.5, (0.62, 0.74, 0.74)),
    ("aerial_wood_snips", 0.75, 0.62), ("dirt_aerial_02", 0.8, 0.8), ("aerial_ground_rock", 0.5, (0.76, 0.78, 0.7)),
    ("=far_sand", 1.0, (0.92, 0.82, 0.66)), ("=brown_mud_02", 0.9, 0.75), ("aerial_mud_1", 0.9, 1.0),
    ("dirt_aerial_03", 0.12, 0.42), ("=snow_02", 1.0, 0.98), ("snow_field_aerial", 0.7, 1.0), ("=basalt", 0.15, 1.6),
    ("aerial_ground_rock", 0.0, 1.0),  # its patches make the slow light and dark of all of them (ground.gdshaderinc `slow`)
]
OCCLUDED = 0.7  # how much of a set's occlusion its colours take
UNEVEN = (1, 13)  # slices that keep their own large light and dark: the paving's stones, the patches
MARKS = {"RoadLines010": "four lanes", "RoadLines004": "a worn bar"}
OGA = "https://opengameart.org/sites/default/files/"
WATER = {"Lake_N.jpg": "water_normal", "Foam_S.jpg": "water_foam", "SlimyWater_S.jpg": "slime_albedo", "SlimyWater_N.jpg": "slime_normal"}
STRIKES = (0, 3, 5, 7)  # frames of the lightning animation, side by side in lightning_strikes.png
TILE = "https://elevation-tiles-prod.s3.amazonaws.com/terrarium/%d/%d/%d.png"
# area -> (zoom, south, north, west, east, what it is)
AREAS = {
    "alps": (12, 43.50, 43.95, -110.98, -110.62, "Teton Range, Wyoming"),
    "hills": (12, 35.48, 35.82, -84.02, -83.40, "Great Smoky Mountains, Tennessee"),
    "mesa": (13, 36.86, 37.10, -110.40, -109.95, "Monument Valley, Utah and Arizona"),
    "volcano": (12, 43.90, 44.36, -121.98, -121.55, "Three Sisters volcanoes, Oregon"),
}
TODAY = datetime.date.today().isoformat()


def sha(paths: list) -> str:
    h = hashlib.sha256()
    for p in paths:
        h.update(open(os.path.join(ROOT, p), "rb").read())
    return h.hexdigest()


def keep(url: str, path: str) -> str:
    """Downloads to the repo path unless it is there."""
    full = os.path.join(ROOT, path)
    if not os.path.exists(full):
        os.makedirs(os.path.dirname(full), exist_ok=True)
        open(full, "wb").write(get(url))
    return path


def import_as(path: str, **params) -> None:
    """Godot import options for a new picture: VRAM-compressed, unless it has some already."""
    path = os.path.join(ROOT, path + ".import")
    if not os.path.exists(path):
        options = {"compress/mode": 2, "detect_3d/compress_to": 0, **params}
        open(path, "w").write('[remap]\n\nimporter="texture"\ntype="CompressedTexture2D"\n\n[params]\n\n'
            + "".join("%s=%s\n" % (k.replace("__", "/"), str(v).lower()) for k, v in options.items()))


def entry(eid: str, asset: str, kind: str, digest_of: list, files: list, note: str, slots: list) -> dict:
    ac = eid.startswith("ac_")
    info = {"name": asset, "authors": ["Lennart Demes (ambientCG)"]} if ac else json.loads(get("%s/info/%s" % (API, asset)))
    return {
        "id": eid, "name": info["name"], "type": kind, "source_name": "ambientCG" if ac else "Poly Haven",
        "source_url": "https://ambientcg.com/view?id=%s" % asset if ac else "https://polyhaven.com/a/%s" % asset,
        "author": ", ".join(info["authors"]), "license": "CC0-1.0",
        "license_url": "https://docs.ambientcg.com/license/" if ac else "https://polyhaven.com/license",
        "date_downloaded": TODAY, "sha256": sha(digest_of), "local_paths": files, "modifications": note,
        "used_in_slots": slots, "approval": "approved", "provenance": "sourced", "derived_from": [],
    }


def skies() -> list:
    made = []
    for key, pid in SKIES.items():
        path = keep("https://dl.polyhaven.org/file/ph-assets/HDRIs/hdr/2k/%s_2k.hdr" % pid, os.path.join(SKY, pid + "_2k.hdr"))
        import_as(path, compress__high_quality=True)
        made.append(entry("ph_" + pid, pid, "hdri", [path], [path], "2K equirectangular HDR, unmodified.", ["sky.hdri." + key]))
        print("sky", key, pid)
    return made


def pbr(asset: str, wanted: tuple = ("albedo", "normal", "rough", "ao", "emission")) -> tuple:
    """A set's 1K maps, downloaded: (manifest id, asset, {map: path}, what was done to them)."""
    if asset.startswith("ac:"):
        asset = asset[3:]
        eid = "ac_" + asset.lower()
        folder = os.path.join(SRC, eid)
        names = {"albedo": "Color", "normal": "NormalGL", "rough": "Roughness", "ao": "AmbientOcclusion", "emission": "Emission",
            "opacity": "Opacity"}
        names = {k: names[k] for k in wanted}
        have = lambda m: os.path.join(folder, "%s_1K-JPG_%s.jpg" % (asset, m))
        if any(not os.path.exists(os.path.join(ROOT, have(names[k]))) for k in wanted if k not in ("ao", "emission")):  # not every set has those
            os.makedirs(os.path.join(ROOT, folder), exist_ok=True)
            z = zipfile.ZipFile(io.BytesIO(get("https://ambientcg.com/get?file=%s_1K-JPG.zip" % asset)))
            for n in z.namelist():  # keep only the maps, not the .blend/.usdc copies
                if any(n.endswith("_%s.jpg" % m) for m in names.values()):
                    open(os.path.join(ROOT, folder, os.path.basename(n)), "wb").write(z.read(n))
        maps = {k: have(m) for k, m in names.items() if os.path.exists(os.path.join(ROOT, have(m)))}
        return eid, asset, maps, "1K Color/NormalGL%s maps renamed; ORM packed from AmbientOcclusion and Roughness." % ("/Emission" if "emission" in maps else "")
    # Older sets have no combined "arm" map; the API lists what there is.
    maps = {}
    files = json.loads(get("%s/files/%s" % (API, asset)))
    for k, name in {"albedo": "Diffuse", "normal": "nor_gl", "rough": "Rough", "ao": "AO"}.items():
        if name in files and k in wanted:
            url = files[name]["1k"]["jpg"]["url"]
            maps[k] = keep(url, os.path.join(SRC, "ph_" + asset, os.path.basename(url)))
    return "ph_" + asset, asset, maps, "1K diffuse/nor_gl maps renamed; ORM packed from the AO and roughness maps."


def sets() -> list:
    made = []
    for asset, (slug, slots) in SETS.items():
        eid, asset, maps, note = pbr(asset)
        im = {k: Image.open(os.path.join(ROOT, p)) for k, p in maps.items()}
        size = im["albedo"].size
        blank = Image.new("L", size, 255)
        im["orm"] = Image.merge("RGB", (im.pop("ao").convert("L").resize(size) if "ao" in im else blank,
            im.pop("rough").convert("L").resize(size), Image.new("L", size, 0)))
        files = []
        for k, picture in im.items():
            files.append(os.path.join(OUT, "%s_%s.jpg" % (slug, k)))
            picture.convert("RGB").save(os.path.join(ROOT, files[-1]), quality=95 if k == "normal" else 92)
            import_as(files[-1], mipmaps__generate=True, compress__normal_map=int(k == "normal"))
        made.append(entry(eid, asset, "texture", list(maps.values()), files, note, slots))
        print("set", slug, eid)
    return made


def strip(name: str, slices: list, exact: bool = False) -> str:
    """Square pictures one under the other: a Texture2DArray to Godot."""
    n = slices[0].size[0]
    sheet = Image.new(slices[0].mode, (n, n * len(slices)))
    for i, im in enumerate(slices):
        sheet.paste(im, (0, n * i))
    path = os.path.join(OUT, name)
    sheet.save(os.path.join(ROOT, path), quality=93, **({"subsampling": 0} if exact else {}))
    options = os.path.join(ROOT, path + ".import")
    text = open(options).read() if os.path.exists(options) else (
        '[remap]\n\nimporter="2d_array_texture"\ntype="CompressedTexture2DArray"\n\n[params]\n\ncompress/mode=2\n'
        "compress/high_quality=false\nmipmaps/generate=true\nslices/horizontal=1\nslices/vertical=0\n")
    text = re.sub(r"compress/high_quality=\w+", "compress/high_quality=%s" % str(exact).lower(), text)
    open(options, "w").write(re.sub(r"slices/vertical=\d+", "slices/vertical=%d" % len(slices), text))
    return path


def marks(lines: Image.Image, bar: Image.Image) -> list:
    """Where paint lies (white), 1024 px squares: a street 22 m wide and 30 m
    long, and the 34 m square round a crossing with its zebras and stop lines."""
    n = 1024
    street = Image.new("L", (n, n))
    street.paste(lines.resize((round(18 / 22 * n), n), Image.LANCZOS), (round(2 / 22 * n), 0))
    px = lambda m: round((m + 17.0) / 34.0 * n)
    square = Image.new("L", (n, n))
    bar = bar.crop(bar.point(lambda v: 255 * (v > 128)).getbbox())
    h = bar.size[1]
    for turn in range(4):
        side = Image.new("L", (n, n))
        for k in range(19):  # bars 0.5 m wide, 3 m long, a metre apart
            cut = (k * 37 + turn * 11) % 60 / 100.0
            piece = bar.crop((0, int(cut * h), bar.size[0], int((cut + 0.4) * h)))
            side.paste(piece.resize((px(0.5) - px(0), px(3) - px(0)), Image.LANCZOS), (px(k - 9.25), px(-14.9)))
        line = bar.rotate(90, expand=True).resize((px(8.6) - px(0), px(0.4) - px(0)), Image.LANCZOS)
        side.paste(line, (px(-8.9), px(-16.3)))  # before the lanes that come in
        turned = side.rotate(90 * turn)
        square.paste(turned, (0, 0), turned)
    return [street, square]


def even(im: Image.Image) -> Image.Image:
    """Without most of its large light and dark, which shows the tiling from afar."""
    n, k = im.size[0], 12
    a = np.asarray(im, float)
    wide = Image.new("RGB", (k * 3, k * 3))
    few = im.resize((k, k), Image.BOX)
    for i in range(9):
        wide.paste(few, (k * (i % 3), k * (i // 3)))
    low = np.asarray(wide.resize((n * 3, n * 3), Image.BICUBIC).crop((n, n, n * 2, n * 2)), float)
    return Image.fromarray(np.clip(a * (a.mean((0, 1)) / np.maximum(low, 1.0)) ** 0.85, 0, 255).astype(np.uint8))


def ground(entries: dict) -> list:
    """The ground's texture arrays from its layers."""
    made, albedo, normal, ids = [], [], [], []
    for asset, colour, light in GROUND:
        if asset.startswith("="):
            path = os.path.join(OUT, asset[1:] + "_%s.jpg")
            maps = {k: path % k for k in ("albedo", "normal", "orm")}
            ids.append(next(e["id"] for e in entries.values() if maps["albedo"] in e["local_paths"]))
        else:
            eid, name, maps, _note = pbr(asset, ("albedo", "normal", "rough", "ao"))
            made.append(entry(eid, name, "texture", list(maps.values()), list(maps.values()), "1K diffuse, normal, roughness and AO maps, unmodified.", ["world.ground"]))
            ids.append(eid)
        im = Image.open(os.path.join(ROOT, maps["albedo"])).convert("RGB")
        if im.size[0] != im.size[1]:
            im = im.crop((0, 0, min(im.size), min(im.size)))
        gain = light if isinstance(light, tuple) else (light, light, light)
        im = Image.merge("RGB", [b.point(lambda v, g=g: min(int(v * g), 255)) for b, g in zip(ImageEnhance.Color(im).enhance(colour).split(), gain)])
        im = im.resize((1024, 1024), Image.LANCZOS)
        grey = lambda k: Image.open(os.path.join(ROOT, maps[k])).convert("L").resize((1024, 1024), Image.LANCZOS)
        if "orm" in maps:
            ao, rough, _none = Image.open(os.path.join(ROOT, maps["orm"])).convert("RGB").resize((1024, 1024), Image.LANCZOS).split()
        else:
            ao, rough = grey("ao") if "ao" in maps else Image.new("L", (1024, 1024), 255), grey("rough")
        im = im if len(albedo) in UNEVEN else even(im)
        shade = np.asarray(ao, float)[..., None]
        albedo.append(Image.fromarray(np.clip(np.asarray(im, float) * (1.0 - OCCLUDED + OCCLUDED * shade / shade.mean()), 0, 255).astype(np.uint8)))
        nx, ny, _z = Image.open(os.path.join(ROOT, maps["normal"])).convert("RGB").resize((1024, 1024), Image.LANCZOS).split()
        normal.append(Image.merge("RGB", (nx, ny, rough)))
        print("rough %.2f" % (np.asarray(rough, float).mean() / 255), "ao %.2f" % (shade.mean() / 255), end=" ")
        print("ground", len(ids) - 1, asset)
    paint = {}
    for asset in MARKS:
        eid, name, maps, _note = pbr("ac:" + asset, ("opacity",))
        made.append(entry(eid, name, "texture", list(maps.values()), list(maps.values()), "1K opacity map, unmodified.", ["world.ground"]))
        ids.append(eid)
        paint[asset] = Image.open(os.path.join(ROOT, maps["opacity"])).convert("L")
    files = [strip("ground_albedo.jpg", albedo), strip("ground_normal.jpg", normal, True), strip("street_marks.jpg", marks(*paint.values()))]
    made.append({
        "id": "ground_layers", "name": "Ground layers and street paint", "type": "texture", "source_name": "Poly Haven, ambientCG",
        "source_url": "https://polyhaven.com/a/aerial_asphalt_01", "author": "Poly Haven artists, Lennart Demes (see the sources)",
        "license": "CC0-1.0", "license_url": "https://creativecommons.org/publicdomain/zero/1.0/", "date_downloaded": TODAY, "sha256": sha(files),
        "local_paths": files, "modifications": "tools/fetch_world.py: the sets toned to one another and stacked as the slices of texture arrays, "
            "the occlusion multiplied into the colours, the roughness in the normal maps' blue channel; "
            "the road decals laid out as four lanes, zebra crossings and stop lines.",
        "used_in_slots": ["world.ground"], "approval": "approved", "provenance": "derived", "derived_from": ids,
    })
    return made


def oga(eid: str, name: str, page: str, author: str, licence: tuple, digest_of: list, files: list, note: str, slots: list) -> dict:
    return {"id": eid, "name": name, "type": "texture", "source_name": "OpenGameArt.org", "source_url": "https://opengameart.org/content/" + page,
        "author": author, "license": licence[0], "license_url": licence[1], "date_downloaded": TODAY, "sha256": sha(digest_of),
        "local_paths": digest_of + files, "modifications": note, "used_in_slots": slots, "approval": "approved", "provenance": "sourced", "derived_from": []}


def water() -> list:
    raw, files = [], []
    for name, slug in WATER.items():
        raw.append(keep(OGA + name, os.path.join(SRC, "oga_water_batch", name)))
        im = Image.open(os.path.join(ROOT, raw[-1])).convert("RGB").resize((1024, 1024), Image.LANCZOS)
        if slug == "water_foam":
            im = im.convert("L")
        files.append(os.path.join(OUT, slug + ".jpg"))
        im.save(os.path.join(ROOT, files[-1]), quality=93)
        import_as(files[-1], mipmaps__generate=True, compress__normal_map=int(slug.endswith("normal")))
    caustics()
    files.append(os.path.join(OUT, "water_caustics.jpg"))
    print("water", list(WATER.values()))
    return [oga("oga_water_batch", "Water - Batch of 15 Seamless Textures with normalmaps", "water-batch-of-15-seamless-textures-with-normalmaps",
        "Keith333", ("CC-BY-3.0", "https://creativecommons.org/licenses/by/3.0/"), raw, files,
        "Four of the pictures scaled to 1024 px squares and renamed; the foam in grey; the light nets (water_caustics.jpg) computed from the lake's normal map.", ["biome.dam.kit", "biome.tundra.kit", "biome.swamp.kit"])]


def caustics() -> None:
    """The nets of light the sun makes under water_normal.jpg: rays through
    its slopes land on the bed and are counted (water_caustics.jpg, square
    root, 1.0 is nine times the even light)."""
    n = 1024
    slope = np.asarray(Image.open(os.path.join(ROOT, OUT, "water_normal.jpg")).convert("RGB").resize((n, n), Image.LANCZOS), float)[..., :2] / 127.5 - 1.0
    slope -= slope.mean((0, 1))
    low = np.fft.fft2(slope, axes=(0, 1))  # the long ripples focus; the finest only blur it
    f = np.hypot(np.fft.fftfreq(n)[:, None], np.fft.fftfreq(n)[None]) * n
    slope = np.fft.ifft2(low * np.exp(-(f / 22.0) ** 2)[..., None], axes=(0, 1)).real
    slope /= np.sqrt((slope ** 2).sum(-1).mean())
    y, x = np.mgrid[0:n, 0:n].astype(float)
    light = np.zeros(n * n)
    for depth in (10.0, 13.0):  # texels a mean slope throws a ray
        for sub in range(16):
            dx, dy = (sub % 4) / 4.0, (sub // 4) / 4.0
            to = lambda a, d: np.floor(a + d).astype(int) % n
            light += np.bincount((to(y, dy - depth * slope[..., 1]) * n + to(x, dx + depth * slope[..., 0])).ravel(), minlength=n * n)
    light = light.reshape(n, n) / light.mean()
    light = np.fft.ifft2(np.fft.fft2(light) * np.exp(-(f / 260.0) ** 2)).real  # the sun is no point
    net = Image.fromarray((np.sqrt(np.clip(light / 9.0, 0.0, 1.0)) * 255).astype(np.uint8)).resize((512, 512), Image.LANCZOS)
    path = os.path.join(OUT, "water_caustics.jpg")
    net.save(os.path.join(ROOT, path), quality=93)
    import_as(path, mipmaps__generate=True)
    print("caustics: mean %.2f, brightest %.1f" % (light.mean(), light.max()))


def lightning() -> list:
    """Four strikes upright, side by side, as alpha."""
    raw = keep(OGA + "lightning_1.zip", os.path.join(SRC, "oga_lightning", "lightning_1.zip"))
    z = zipfile.ZipFile(os.path.join(ROOT, raw))
    names = sorted(n for n in z.namelist() if n.endswith(".png"))
    sheet = Image.new("L", (1024, 1024))
    for i, k in enumerate(STRIKES):
        im = Image.open(io.BytesIO(z.read(names[k]))).convert("RGBA")
        lit = Image.composite(im.convert("L"), Image.new("L", im.size), im.getchannel("A"))
        lit = lit.rotate(-90, expand=True)
        box = lit.point(lambda v: 255 * (v > 24)).getbbox()  # the strike fills its height
        sheet.paste(lit.crop((0, box[1], lit.size[0], box[3])).resize((256, 1024), Image.LANCZOS), (i * 256, 0))
    path = os.path.join("assets", "textures", "vfx", "lightning_strikes.png")
    Image.merge("LA", (Image.new("L", sheet.size, 255), sheet)).save(os.path.join(ROOT, path), optimize=True)
    import_as(path, mipmaps__generate=True)
    print("lightning", [names[k] for k in STRIKES])
    return [oga("oga_lightning", "Lightning animation", "lightning-animation", "Calinou",
        ("CC0-1.0", "https://creativecommons.org/publicdomain/zero/1.0/"), [raw], [path],
        "Four frames turned upright side by side, their brightness as alpha.", ["weather.lightning"])]


def tile_of(lat: float, lon: float, z: int) -> tuple:
    n = 2 ** z
    r = math.radians(lat)
    return (lon + 180.0) / 360.0 * n, (1.0 - math.asinh(math.tan(r)) / math.pi) / 2.0 * n


def terrain() -> list:
    paths = [os.path.join(SRC, "usgs_terrain", a + ".png") for a in AREAS]
    for (z, south, north, west, east, what), path in zip(AREAS.values(), paths):
        if os.path.exists(os.path.join(ROOT, path)):
            continue
        x0, y0 = (int(v) for v in tile_of(north, west, z))
        x1, y1 = (int(v) for v in tile_of(south, east, z))
        sheet = Image.new("RGB", ((x1 - x0 + 1) * 256, (y1 - y0 + 1) * 256))
        for x in range(x0, x1 + 1):
            for y in range(y0, y1 + 1):
                sheet.paste(Image.open(io.BytesIO(get(TILE % (z, x, y)))).convert("RGB"), ((x - x0) * 256, (y - y0) * 256))
        os.makedirs(os.path.join(ROOT, os.path.dirname(path)), exist_ok=True)
        sheet.save(os.path.join(ROOT, path), optimize=True)
        print("terrain", what, sheet.size)
    return [{
        "id": "usgs_terrain", "name": "3DEP elevation: " + "; ".join(v[5] for v in AREAS.values()), "type": "model",
        "source_name": "USGS 3D Elevation Program (Terrain Tiles on AWS Open Data)", "source_url": "https://registry.opendata.aws/terrain-tiles/",
        "author": "U.S. Geological Survey", "license": "Public Domain (U.S. Government work)",
        "license_url": "https://www.usgs.gov/information-policies-and-instructions/copyrights-and-credits",
        "date_downloaded": TODAY, "sha256": sha(paths), "local_paths": paths,
        "modifications": "Tiles stitched; each strip of mountains bent into a ring around the maps by tools/derive_terrain.py (horizon_<area>).",
        "used_in_slots": ["world.horizon"], "approval": "approved", "provenance": "sourced", "derived_from": [],
    }]


def add_derived(entries: dict) -> None:
    e = entries["usgs_terrain"]
    e["local_paths"] = [p for p in e["local_paths"] if not p.startswith(NATURE)] + sorted(os.path.join(NATURE, f)
        for f in os.listdir(os.path.join(ROOT, NATURE)) if f.startswith("horizon_") and not f.endswith(".import"))


def bind(entries: dict) -> None:
    """Points the sky slots at their panoramas."""
    doc = json.load(open(SLOTS, encoding="utf-8"))
    for s in doc["slots"]:
        if s["slot_id"].startswith("sky.hdri."):
            eid = "ph_" + SKIES[s["slot_id"][9:]]
            s.update({"path": "res://" + entries[eid]["local_paths"][0], "manifest_ids": [eid], "status": "real"})
    json.dump(doc, open(SLOTS, "w", encoding="utf-8"), indent=2)
    open(SLOTS, "a").write("\n")


if __name__ == "__main__":
    manifest = json.load(open(MANIFEST, encoding="utf-8"))
    entries = {e["id"]: e for e in manifest["entries"]}
    if "--derived" not in sys.argv:
        for made in skies() + sets() + terrain() + water() + lightning() + ground(entries):
            made["date_downloaded"] = entries.get(made["id"], made)["date_downloaded"]
            entries[made["id"]] = made
        bind(entries)
    add_derived(entries)
    manifest["entries"] = list(entries.values())
    json.dump(manifest, open(MANIFEST, "w", encoding="utf-8"), indent=2)
