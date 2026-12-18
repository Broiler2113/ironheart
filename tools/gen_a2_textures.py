#!/usr/bin/env python3
"""Generates deterministic CC0 A2 authored textures (Asset Spec Sections 5.3, 6, 8.5, 13 A2):
- Industrial trim sheet (albedo, normal, ORM) with rivets, hazard stripes, vents, conduits
- Micro detail normal layers (concrete & metal) for dual-frequency triplanar detail
- Armoured glass normal & ORM maps
- 10 decal textures (scorch, crater, crack, bullet_hole, hazard_stripe, stencil_01,
  rust_patch, blood_splat, acid_burn, road_markings)
- 5 windshield textures (glass_crack_mask, glass_splatter_mask, glass_rain_normal,
  glass_frost_mask, glass_scratches)
Records every file with SHA-256 in assets/ASSET_MANIFEST.json."""

import datetime
import hashlib
import json
import math
import os
import random
from PIL import Image, ImageDraw, ImageFilter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TODAY = datetime.date.today().isoformat()


def sha256_file(path: str) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def height_to_normal(height_img: Image.Image, strength: float = 3.0) -> Image.Image:
    g = height_img.convert("L")
    w, h = g.size
    px = g.load()
    out = Image.new("RGB", (w, h))
    opx = out.load()
    for y in range(h):
        ym = (y - 1) % h
        yp = (y + 1) % h
        for x in range(w):
            xm = (x - 1) % w
            xp = (x + 1) % w
            dx = (px[xp, y] - px[xm, y]) / 255.0 * strength
            dy = (px[x, yp] - px[x, ym]) / 255.0 * strength
            nx, ny, nz = -dx, -dy, 1.0
            inv = 1.0 / math.sqrt(nx * nx + ny * ny + nz * nz)
            opx[x, y] = (
                max(0, min(255, int((nx * inv * 0.5 + 0.5) * 255))),
                max(0, min(255, int((ny * inv * 0.5 + 0.5) * 255))),
                max(0, min(255, int((nz * inv * 0.5 + 0.5) * 255))),
            )
    return out


def gen_trim_sheet(out_dir: str) -> list[str]:
    sz = 1024
    alb = Image.new("RGB", (sz, sz), (74, 78, 72))
    hgt = Image.new("L", (sz, sz), 128)
    orm = Image.new("RGB", (sz, sz), (235, 145, 180))  # R=AO, G=Rough, B=Metal
    da, dh, do = ImageDraw.Draw(alb), ImageDraw.Draw(hgt), ImageDraw.Draw(orm)

    # Band 0 (0..180): Riveted olive-drab armor band
    da.rectangle([0, 0, sz, 180], fill=(76, 86, 64))
    dh.rectangle([0, 4, sz, 176], fill=150)
    dh.line([0, 179, sz, 179], fill=60, width=6)
    for x in range(24, sz, 48):
        for y in (22, 158):
            da.ellipse([x - 7, y - 7, x + 7, y + 7], fill=(96, 102, 86))
            dh.ellipse([x - 7, y - 7, x + 7, y + 7], fill=225)
            do.ellipse([x - 7, y - 7, x + 7, y + 7], fill=(180, 95, 220))

    # Band 1 (180..320): Industrial hazard caution stripes (dull yellow & stencil dark)
    da.rectangle([0, 180, sz, 320], fill=(176, 142, 46))
    do.rectangle([0, 180, sz, 320], fill=(225, 160, 45))
    for i in range(-sz, sz * 2, 72):
        poly = [(i, 180), (i + 36, 180), (i - 104, 320), (i - 140, 320)]
        da.polygon(poly, fill=(24, 24, 26))
    dh.rectangle([0, 180, sz, 186], fill=70)
    dh.rectangle([0, 314, sz, 320], fill=70)

    # Band 2 (320..560): Louvered radiator / heat vent slats
    da.rectangle([0, 320, sz, 560], fill=(42, 44, 48))
    do.rectangle([0, 320, sz, 560], fill=(120, 120, 210))
    for y in range(336, 548, 22):
        da.rectangle([16, y, sz - 16, y + 12], fill=(92, 96, 102))
        dh.rectangle([16, y, sz - 16, y + 12], fill=205)
        dh.rectangle([16, y + 12, sz - 16, y + 19], fill=40)
        do.rectangle([16, y + 12, sz - 16, y + 19], fill=(70, 210, 120))

    # Band 3 (560..760): Steel inspection panels & hydraulic seams
    da.rectangle([0, 560, sz, 760], fill=(112, 114, 118))
    do.rectangle([0, 560, sz, 760], fill=(230, 110, 235))
    for x in range(0, sz, 256):
        da.rectangle([x + 6, 568, x + 250, 752], outline=(38, 40, 42), width=5)
        dh.rectangle([x + 6, 568, x + 250, 752], outline=55, width=6)
        da.rectangle([x + 28, 592, x + 110, 616], fill=(158, 72, 34))

    # Band 4 (760..1024): Corrugated ribbed pipe/conduit & cable bundle strip
    da.rectangle([0, 760, sz, 1024], fill=(48, 50, 54))
    do.rectangle([0, 760, sz, 1024], fill=(200, 175, 160))
    for y in range(780, 1012, 36):
        da.rectangle([0, y, sz, y + 22], fill=(66, 68, 72))
        dh.rectangle([0, y, sz, y + 22], fill=190)
        for x in range(0, sz, 24):
            dh.line([x, y, x, y + 22], fill=95, width=3)

    # Subtle grime grain across trim sheet
    rng = random.Random(2026)
    pxa = alb.load()
    for _ in range(28000):
        x, y = rng.randrange(sz), rng.randrange(sz)
        r, g, b = pxa[x, y]
        d = rng.randint(-14, 10)
        pxa[x, y] = (max(0, min(255, r + d)), max(0, min(255, g + d)), max(0, min(255, b + d)))

    nrm = height_to_normal(hgt.filter(ImageFilter.GaussianBlur(0.8)), 3.2)
    paths = [
        os.path.join(out_dir, "trim_industrial_albedo.png"),
        os.path.join(out_dir, "trim_industrial_normal.png"),
        os.path.join(out_dir, "trim_industrial_orm.png"),
    ]
    alb.save(paths[0])
    nrm.save(paths[1])
    orm.save(paths[2])
    return paths


def gen_detail_normals(out_dir: str) -> list[str]:
    paths = []
    for name, seed, blur, strength in [
        ("detail_concrete_normal.png", 101, 1.0, 2.4),
        ("detail_metal_normal.png", 202, 0.7, 1.8),
        ("glass_grime_normal.png", 303, 2.2, 1.1),
    ]:
        sz = 512
        rng = random.Random(seed)
        hgt = Image.new("L", (sz, sz), 128)
        px = hgt.load()
        for y in range(sz):
            for x in range(sz):
                v = 128 + rng.randint(-46, 46)
                if name.startswith("detail_metal") and (y % 64 < 2):
                    v -= 28
                px[x, y] = max(0, min(255, v))
        nrm = height_to_normal(hgt.filter(ImageFilter.GaussianBlur(blur)), strength)
        p = os.path.join(out_dir, name)
        nrm.save(p)
        paths.append(p)
    # Also save glass ORM (low roughness, subtle grime variation)
    sz = 512
    rng = random.Random(304)
    gorm = Image.new("RGB", (sz, sz), (240, 32, 40))
    px = gorm.load()
    for y in range(sz):
        for x in range(sz):
            g = 28 + int(22 * (0.5 + 0.5 * math.sin(x * 0.05) * math.cos(y * 0.04))) + rng.randint(0, 12)
            px[x, y] = (238, min(255, g), 36)
    gp = os.path.join(out_dir, "glass_grime_orm.png")
    gorm.save(gp)
    paths.append(gp)
    return paths


def gen_decals(out_dir: str) -> list[str]:
    os.makedirs(out_dir, exist_ok=True)
    sz = 512
    cx = cy = sz // 2
    paths = []

    def save(im: Image.Image, fn: str) -> None:
        p = os.path.join(out_dir, fn)
        im.save(p)
        paths.append(p)

    # 1. Scorch
    rng = random.Random(11)
    im = Image.new("RGBA", (sz, sz), (0, 0, 0, 0))
    dr = ImageDraw.Draw(im)
    for r in range(220, 10, -8):
        a = int(215 * (1.0 - r / 225.0) ** 1.6)
        dr.ellipse([cx - r, cy - r, cx + r, cy + r], fill=(18, 16, 15, a))
    for _ in range(180):
        ang = rng.random() * math.tau
        rad = rng.uniform(50, 230)
        x, y = cx + math.cos(ang) * rad, cy + math.sin(ang) * rad
        s = rng.uniform(4, 18)
        dr.ellipse([x - s, y - s, x + s, y + s], fill=(24, 20, 18, rng.randint(40, 140)))
    save(im.filter(ImageFilter.GaussianBlur(4.0)), "decal_scorch.png")

    # 2. Crater
    im = Image.new("RGBA", (sz, sz), (0, 0, 0, 0))
    dr = ImageDraw.Draw(im)
    dr.ellipse([48, 48, sz - 48, sz - 48], fill=(42, 40, 38, 225))
    dr.ellipse([76, 76, sz - 76, sz - 76], fill=(16, 15, 14, 245))
    for i in range(18):
        ang = i * math.tau / 18.0 + rng.uniform(-0.1, 0.1)
        dr.line([cx, cy, cx + math.cos(ang) * 235, cy + math.sin(ang) * 235], fill=(28, 26, 24, 190), width=4)
    save(im.filter(ImageFilter.GaussianBlur(1.5)), "decal_crater.png")

    # 3. Crack
    im = Image.new("RGBA", (sz, sz), (0, 0, 0, 0))
    dr = ImageDraw.Draw(im)
    for i in range(12):
        ang = i * math.tau / 12.0 + rng.uniform(-0.18, 0.18)
        px0, py0 = float(cx), float(cy)
        for step in range(8):
            ang += rng.uniform(-0.28, 0.28)
            px1 = px0 + math.cos(ang) * rng.uniform(18, 34)
            py1 = py0 + math.sin(ang) * rng.uniform(18, 34)
            dr.line([px0, py0, px1, py1], fill=(18, 17, 16, max(40, 235 - step * 24)), width=max(1, 5 - step // 2))
            px0, py0 = px1, py1
    save(im, "decal_crack.png")

    # 4. Bullet hole
    im = Image.new("RGBA", (sz, sz), (0, 0, 0, 0))
    dr = ImageDraw.Draw(im)
    dr.ellipse([156, 156, 356, 356], fill=(140, 142, 148, 190))
    dr.ellipse([186, 186, 326, 326], fill=(24, 22, 22, 240))
    dr.ellipse([212, 212, 300, 300], fill=(8, 8, 9, 255))
    save(im.filter(ImageFilter.GaussianBlur(1.2)), "decal_bullet_hole.png")

    # 5. Hazard stripe
    im = Image.new("RGBA", (sz, sz), (0, 0, 0, 0))
    dr = ImageDraw.Draw(im)
    dr.rectangle([16, 160, sz - 16, 352], fill=(186, 146, 36, 230))
    for i in range(-sz, sz * 2, 64):
        dr.polygon([(i, 160), (i + 32, 160), (i - 120, 352), (i - 152, 352)], fill=(22, 22, 24, 235))
    save(im, "decal_hazard_stripe.png")

    # 6. Stencil 01
    im = Image.new("RGBA", (sz, sz), (0, 0, 0, 0))
    dr = ImageDraw.Draw(im)
    dr.rectangle([28, 96, sz - 28, sz - 96], outline=(218, 214, 198, 215), width=12)
    dr.rectangle([64, 150, 192, 362], outline=(218, 214, 198, 220), width=28)
    dr.rectangle([280, 150, 332, 362], fill=(218, 214, 198, 220))
    dr.rectangle([244, 150, 332, 194], fill=(218, 214, 198, 220))
    dr.rectangle([244, 326, 372, 362], fill=(218, 214, 198, 220))
    save(im, "decal_stencil_01.png")

    # 7. Rust patch
    im = Image.new("RGBA", (sz, sz), (0, 0, 0, 0))
    dr = ImageDraw.Draw(im)
    for _ in range(140):
        x, y = rng.gauss(cx, 85), rng.gauss(cy, 85)
        s = rng.uniform(10, 42)
        dr.ellipse([x - s, y - s, x + s, y + s], fill=(104, 44, 18, rng.randint(40, 150)))
    save(im.filter(ImageFilter.GaussianBlur(5.0)), "decal_rust_patch.png")

    # 8. Blood splat (organic gore — suppressed when Gore Off)
    im = Image.new("RGBA", (sz, sz), (0, 0, 0, 0))
    dr = ImageDraw.Draw(im)
    for _ in range(90):
        ang = rng.random() * math.tau
        rad = abs(rng.gauss(0, 95))
        x, y = cx + math.cos(ang) * rad, cy + math.sin(ang) * rad
        s = max(4.0, 44.0 - rad * 0.18 + rng.uniform(-6, 12))
        dr.ellipse([x - s, y - s, x + s, y + s], fill=(112, 12, 10, rng.randint(150, 235)))
    save(im.filter(ImageFilter.GaussianBlur(1.5)), "decal_blood_splat.png")

    # 9. Acid burn
    im = Image.new("RGBA", (sz, sz), (0, 0, 0, 0))
    dr = ImageDraw.Draw(im)
    for _ in range(85):
        ang = rng.random() * math.tau
        rad = abs(rng.gauss(0, 90))
        x, y = cx + math.cos(ang) * rad, cy + math.sin(ang) * rad
        s = max(5.0, 40.0 - rad * 0.16 + rng.uniform(-5, 10))
        dr.ellipse([x - s, y - s, x + s, y + s], fill=(86, 168, 32, rng.randint(110, 215)))
    save(im.filter(ImageFilter.GaussianBlur(2.5)), "decal_acid_burn.png")

    # 10. Road markings (dashed industrial lane line + crosswalk)
    im = Image.new("RGBA", (sz, sz), (0, 0, 0, 0))
    dr = ImageDraw.Draw(im)
    for y in range(24, sz, 96):
        dr.rectangle([cx - 14, y, cx + 14, min(sz, y + 56)], fill=(198, 174, 92, 195))
    dr.rectangle([36, 0, 52, sz], fill=(210, 206, 196, 150))
    dr.rectangle([sz - 52, 0, sz - 36, sz], fill=(210, 206, 196, 150))
    save(im, "decal_road_markings.png")

    return paths


def gen_windshield_textures(out_dir: str) -> list[str]:
    os.makedirs(out_dir, exist_ok=True)
    sz = 512
    cx = cy = sz // 2
    rng = random.Random(77)
    paths = []

    def save(im: Image.Image, fn: str) -> None:
        p = os.path.join(out_dir, fn)
        im.save(p)
        paths.append(p)

    # 1. Glass crack mask
    im = Image.new("L", (sz, sz), 0)
    dr = ImageDraw.Draw(im)
    for i in range(16):
        ang = i * math.tau / 16.0 + rng.uniform(-0.12, 0.12)
        px0, py0 = float(cx), float(cy)
        for st in range(10):
            ang += rng.uniform(-0.22, 0.22)
            px1 = px0 + math.cos(ang) * rng.uniform(16, 28)
            py1 = py0 + math.sin(ang) * rng.uniform(16, 28)
            dr.line([px0, py0, px1, py1], fill=max(50, 255 - st * 18), width=max(1, 3 - st // 4))
            px0, py0 = px1, py1
    for r in (42, 92, 156):
        dr.ellipse([cx - r, cy - r, cx + r, cy + r], outline=170, width=2)
    save(im, "glass_crack_mask.png")

    # 2. Glass splatter mask
    im = Image.new("L", (sz, sz), 0)
    dr = ImageDraw.Draw(im)
    for _ in range(70):
        x, y = rng.uniform(40, sz - 40), rng.uniform(40, sz - 40)
        rx = rng.uniform(8, 30)
        ry = rx * rng.uniform(1.0, 2.2)
        dr.ellipse([x - rx, y - ry, x + rx, y + ry], fill=rng.randint(120, 255))
    save(im.filter(ImageFilter.GaussianBlur(2.0)), "glass_splatter_mask.png")

    # 3. Rain drop normal map
    hgt = Image.new("L", (sz, sz), 128)
    dr = ImageDraw.Draw(hgt)
    for _ in range(220):
        x, y = rng.uniform(8, sz - 8), rng.uniform(8, sz - 8)
        r = rng.uniform(3, 11)
        dr.ellipse([x - r, y - r * 1.4, x + r, y + r * 1.4], fill=230)
    save(height_to_normal(hgt.filter(ImageFilter.GaussianBlur(1.5)), 2.6), "glass_rain_normal.png")

    # 4. Frost mask (heavier at window edges)
    im = Image.new("L", (sz, sz), 0)
    px = im.load()
    for y in range(sz):
        for x in range(sz):
            dx = (x - cx) / float(cx)
            dy = (y - cy) / float(cy)
            edge = max(0.0, math.hypot(dx, dy) - 0.35) / 0.85
            val = int(max(0.0, min(1.0, edge + rng.uniform(-0.18, 0.18))) * 255)
            px[x, y] = val
    save(im.filter(ImageFilter.GaussianBlur(3.0)), "glass_frost_mask.png")

    # 5. Scratches mask
    im = Image.new("L", (sz, sz), 0)
    dr = ImageDraw.Draw(im)
    for _ in range(95):
        x0, y0 = rng.uniform(0, sz), rng.uniform(0, sz)
        ang = rng.uniform(0, math.tau)
        ln = rng.uniform(18, 95)
        dr.line([x0, y0, x0 + math.cos(ang) * ln, y0 + math.sin(ang) * ln], fill=rng.randint(80, 210), width=1)
    save(im, "glass_scratches.png")

    return paths


def main() -> None:
    mat_dir = os.path.join(ROOT, "assets", "textures", "materials")
    dec_dir = os.path.join(ROOT, "assets", "textures", "decals")
    vfx_dir = os.path.join(ROOT, "assets", "textures", "vfx")
    os.makedirs(mat_dir, exist_ok=True)

    trim_paths = gen_trim_sheet(mat_dir)
    detail_paths = gen_detail_normals(mat_dir)
    decal_paths = gen_decals(dec_dir)
    windshield_paths = gen_windshield_textures(vfx_dir)

    manifest_path = os.path.join(ROOT, "assets", "ASSET_MANIFEST.json")
    manifest = json.load(open(manifest_path, "r", encoding="utf-8"))
    by_id = {e["id"]: e for e in manifest.get("entries", [])}

    def reg(eid: str, name: str, paths: list[str], slots: list[str], note: str) -> None:
        rels = [os.path.relpath(p, ROOT).replace("\\", "/") for p in paths]
        by_id[eid] = {
            "id": eid,
            "name": name,
            "type": "texture",
            "source_name": "IRONHEART Project (Procedural PIL Authoring)",
            "source_url": "https://github.com/Broiler2113/ironheart/blob/v2.1-and-assets/tools/gen_a2_textures.py",
            "author": "IRONHEART Project",
            "license": "CC0-1.0",
            "license_url": "https://creativecommons.org/publicdomain/zero/1.0/",
            "date_downloaded": TODAY,
            "sha256": sha256_file(paths[0]),
            "local_paths": rels,
            "modifications": note,
            "used_in_slots": slots,
            "approval": "approved",
        }

    reg("authored_trim_industrial", "Industrial Hull Trim Sheet", trim_paths,
        ["material.master.metal_painted", "material.master.metal_bare"],
        "1024px procedural trim sheet (rivets, hazard stripes, vents, steel panels, conduits).")
    reg("authored_detail_and_glass", "Micro Detail Normals & Armoured Glass Maps", detail_paths,
        ["material.master.glass", "material.master.concrete", "material.master.metal_bare"],
        "512px micro detail normal layers + glass grime normal/ORM.")
    reg("authored_decal_library", "Battlefield & Industrial Decal Library (10 decals)", decal_paths,
        ["vfx.explosion", "vfx.blood_spray", "vfx.acid_splash"],
        "10x 512px RGBA decals: scorch, crater, crack, bullet hole, hazard stripe, stencil, rust, blood, acid, road markings.")
    reg("authored_windshield_maps", "Cockpit Windshield Overlay Texture Set", windshield_paths,
        ["vfx.glass_shards", "vfx.rain"],
        "5x 512px cockpit glass masks/normals: crack, splatter, rain drops, frost, scratches.")

    manifest["entries"] = [by_id[k] for k in sorted(by_id.keys())]
    with open(manifest_path, "w", encoding="utf-8") as f:
        json.dump(manifest, f, indent=2)
        f.write("\n")
    print(f"gen_a2_textures: generated {len(trim_paths)+len(detail_paths)+len(decal_paths)+len(windshield_paths)} textures")


if __name__ == "__main__":
    main()
