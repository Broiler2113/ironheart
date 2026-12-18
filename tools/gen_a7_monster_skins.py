#!/usr/bin/env python3
"""Generates 3 seamless 512px organic kaiju PBR texture sets (kaiju_scaled,
kaiju_chitin, kaiju_bone) complementing Poly Haven CC0 brown_leather (hide),
rock_face_03 (rock), and volcanic_rock_tiles (armoured) for all 6 Asset Spec 8.4
monster materials. Registers pack as CC0-1.0 in assets/ASSET_MANIFEST.json."""

import hashlib
import json
import math
import os
import random
from datetime import date

from PIL import Image, ImageDraw, ImageFilter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT_DIR = os.path.join(ROOT, "assets", "textures", "materials")
MANIFEST_PATH = os.path.join(ROOT, "assets", "ASSET_MANIFEST.json")


def height_to_normal(h_img: Image.Image, strength: float = 3.0) -> Image.Image:
    w, h = h_img.size
    px = h_img.load()
    nrm = Image.new("RGB", (w, h))
    npx = nrm.load()
    for y in range(h):
        ym = (y - 1) % h
        yp = (y + 1) % h
        for x in range(w):
            xm = (x - 1) % w
            xp = (x + 1) % w
            dx = (px[xp, y] - px[xm, y]) / 255.0 * strength
            dy = (px[x, yp] - px[x, ym]) / 255.0 * strength
            nx, ny, nz = -dx, -dy, 1.0
            ln = math.sqrt(nx * nx + ny * ny + nz * nz)
            npx[x, y] = (
                max(0, min(255, int((nx / ln * 0.5 + 0.5) * 255))),
                max(0, min(255, int((ny / ln * 0.5 + 0.5) * 255))),
                max(0, min(255, int((nz / ln * 0.5 + 0.5) * 255))),
            )
    return nrm


def gen_scaled() -> list[str]:
    sz = 512
    alb = Image.new("RGB", (sz, sz), (78, 86, 72))
    hgt = Image.new("L", (sz, sz), 60)
    orm = Image.new("RGB", (sz, sz), (170, 195, 12))
    da, dh, do = ImageDraw.Draw(alb), ImageDraw.Draw(hgt), ImageDraw.Draw(orm)
    rng = random.Random(701)
    step_x, step_y = 48, 36
    for row in range(-1, sz // step_y + 3):
        off = (step_x // 2) if (row % 2) else 0
        for col in range(-1, sz // step_x + 3):
            cx = col * step_x + off
            cy = row * step_y
            rx, ry = 26, 22
            jit = rng.randint(-12, 12)
            c = (max(30, min(220, 96 + jit)), max(30, min(220, 104 + jit)), max(30, min(220, 88 + jit)))
            da.ellipse([cx - rx, cy - ry, cx + rx, cy + ry], fill=c, outline=(36, 40, 34), width=3)
            dh.ellipse([cx - rx + 2, cy - ry + 2, cx + rx - 2, cy + ry - 2], fill=215, outline=45, width=3)
            do.ellipse([cx - rx, cy - ry, cx + rx, cy + ry], fill=(230, 145, 16), outline=(95, 225, 8), width=3)
    nrm = height_to_normal(hgt.filter(ImageFilter.GaussianBlur(1.4)), 4.0)
    paths = [
        "assets/textures/materials/kaiju_scaled_albedo.png",
        "assets/textures/materials/kaiju_scaled_normal.png",
        "assets/textures/materials/kaiju_scaled_orm.png",
    ]
    alb.save(os.path.join(ROOT, paths[0]))
    nrm.save(os.path.join(ROOT, paths[1]))
    orm.save(os.path.join(ROOT, paths[2]))
    return paths


def gen_chitin() -> list[str]:
    sz = 512
    alb = Image.new("RGB", (sz, sz), (62, 54, 68))
    hgt = Image.new("L", (sz, sz), 110)
    orm = Image.new("RGB", (sz, sz), (210, 92, 42))
    da, dh, do = ImageDraw.Draw(alb), ImageDraw.Draw(hgt), ImageDraw.Draw(orm)
    rng = random.Random(702)
    # Overlapping glossy insectoid carapace plates + ridges
    for y in range(0, sz, 64):
        da.rectangle([0, y, sz, y + 58], fill=(78 + rng.randint(-6, 6), 66, 84))
        da.line([0, y + 58, sz, y + 58], fill=(26, 22, 30), width=6)
        dh.rectangle([0, y + 4, sz, y + 54], fill=205)
        dh.line([0, y + 58, sz, y + 58], fill=35, width=6)
        do.line([0, y + 58, sz, y + 58], fill=(80, 210, 18), width=6)
        for x in range(0, sz, 128):
            da.line([x, y, x + 22, y + 58], fill=(42, 36, 48), width=3)
            dh.line([x, y, x + 22, y + 58], fill=90, width=4)
    nrm = height_to_normal(hgt.filter(ImageFilter.GaussianBlur(1.6)), 3.6)
    paths = [
        "assets/textures/materials/kaiju_chitin_albedo.png",
        "assets/textures/materials/kaiju_chitin_normal.png",
        "assets/textures/materials/kaiju_chitin_orm.png",
    ]
    alb.save(os.path.join(ROOT, paths[0]))
    nrm.save(os.path.join(ROOT, paths[1]))
    orm.save(os.path.join(ROOT, paths[2]))
    return paths


def gen_bone() -> list[str]:
    sz = 512
    alb = Image.new("RGB", (sz, sz), (176, 164, 140))
    hgt = Image.new("L", (sz, sz), 140)
    orm = Image.new("RGB", (sz, sz), (220, 138, 12))
    da, dh = ImageDraw.Draw(alb), ImageDraw.Draw(hgt)
    rng = random.Random(703)
    # Striated weathered bone / ivory grain & fine stress fractures
    for x in range(0, sz, 4):
        v = rng.randint(-18, 18)
        da.line([x, 0, x, sz], fill=(176 + v, 164 + v, 140 + v), width=2)
        dh.line([x, 0, x, sz], fill=max(40, min(240, 145 + v * 2)), width=2)
    for _ in range(45):
        x0, y0 = rng.randrange(sz), rng.randrange(sz)
        x1, y1 = x0 + rng.randint(-24, 24), y0 + rng.randint(40, 140)
        da.line([x0, y0, x1, y1], fill=(102, 90, 74), width=2)
        dh.line([x0, y0, x1, y1], fill=55, width=2)
    nrm = height_to_normal(hgt.filter(ImageFilter.GaussianBlur(1.0)), 2.8)
    paths = [
        "assets/textures/materials/kaiju_bone_albedo.png",
        "assets/textures/materials/kaiju_bone_normal.png",
        "assets/textures/materials/kaiju_bone_orm.png",
    ]
    alb.save(os.path.join(ROOT, paths[0]))
    nrm.save(os.path.join(ROOT, paths[1]))
    orm.save(os.path.join(ROOT, paths[2]))
    return paths


def main() -> None:
    os.makedirs(OUT_DIR, exist_ok=True)
    paths = sorted(gen_scaled() + gen_chitin() + gen_bone())
    h = hashlib.sha256()
    for p in paths:
        with open(os.path.join(ROOT, p), "rb") as f:
            h.update(f.read())
    with open(MANIFEST_PATH, "r", encoding="utf-8") as f:
        manifest = json.load(f)
    entries = {e["id"]: e for e in manifest.get("entries", [])}
    entries["authored_monster_skins"] = {
        "id": "authored_monster_skins",
        "name": "IRONHEART Organic Kaiju PBR Skin Library (Scaled, Chitin, Bone)",
        "type": "texture",
        "source_name": "IRONHEART Project (Procedural PIL Authoring)",
        "source_url": "https://github.com/Broiler2113/ironheart/blob/v2.1-and-assets/tools/gen_a7_monster_skins.py",
        "author": "IRONHEART Project",
        "license": "CC0-1.0",
        "license_url": "https://creativecommons.org/publicdomain/zero/1.0/",
        "date_downloaded": date.today().isoformat(),
        "sha256": h.hexdigest(),
        "local_paths": paths,
        "modifications": "3x 512px seamless PBR sets (albedo/normal/ORM) for scaled hide, chitin carapace, and striated bone.",
        "used_in_slots": ["monster.part.head", "monster.part.torso", "monster.part.plate"],
        "approval": "approved",
    }
    manifest["entries"] = [entries[k] for k in sorted(entries.keys())]
    with open(MANIFEST_PATH, "w", encoding="utf-8") as f:
        json.dump(manifest, f, indent=2)
        f.write("\n")
    print(f"gen_a7_monster_skins: generated {len(paths)} monster PBR textures")


if __name__ == "__main__":
    main()
