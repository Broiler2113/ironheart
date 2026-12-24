#!/usr/bin/env python3
"""Turns the game's own models into the console screens' drawings: a line and a
fill sprite per body part, so a screen can tint each part by its condition.

tools/render_screen_art.tscn renders the mech, the kaiju plans and the weapons
to part, depth and normal buffers; this traces their outlines and creases, cuts
them by part, packs the pieces into assets/ui/screens/screen_art.png and writes
data/art/screen_art.tres (ScreenArt) and the manifest entry.

    python3 tools/derive_screen_art.py            # renders (xvfb-run) and derives
    python3 tools/derive_screen_art.py --raw=DIR  # derives from kept buffers
"""

import hashlib
import json
import os
import subprocess
import sys
import tempfile
from datetime import date
from multiprocessing import Pool

import numpy as np
from PIL import Image, ImageDraw

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ATLAS = "assets/ui/screens/screen_art.png"
RESOURCE = "data/art/screen_art.tres"
MANIFEST = os.path.join(ROOT, "assets", "ASSET_MANIFEST.json")

MECH = ["torso", "cockpit", "sensors", "reactor", "left_arm", "right_arm", "legs"]
KAIJU = ["core", "head", "jaw", "left_arm", "right_arm", "tail", "plate_1", "plate_2", "plate_3", "plate_4",
         "left_leg", "right_leg", "eyes", "heart"]
# The mech model's hull is one piece: its cockpit is the head section inside
# these panel lines of the front view (of a 1536 px render).
COCKPIT = [(653, 455), (540, 332), (545, 322), (600, 205), (620, 192), (640, 192), (657, 181), (877, 181),
           (896, 192), (915, 192), (935, 205), (996, 332), (883, 455), (880, 492), (822, 503), (815, 530),
           (790, 557), (745, 557), (720, 530), (715, 503), (656, 492)]

# Drawing -> (parts, box it is fitted into in atlas pixels, line width there).
# Drawn at half this size in the screens' layout units (screens render at 2x).
SHOTS = {
    "mech": (MECH, (372, 372), 2.6),
    "mech_top": (["body"], (72, 72), 2.6),
}
for plan in ("biped", "quadruped", "serpentine", "flyer"):
    SHOTS[f"kaiju_{plan}"] = (KAIJU, (400, 290), 2.6)
    SHOTS[f"kaiju_{plan}_top"] = (["body"], (110, 110), 2.8)
KIT_BOX = {"weapon_": (232, 108), "mod_shoulder_": (124, 92)}
MARGIN = 24


def shift(a, dx, dy):
    return np.roll(np.roll(a, dy, 0), dx, 1)


def blur(a, r):
    """Gaussian blur of a 2D or 3D float array, `r` pixels."""
    k = int(3 * r) * 2 + 1
    g = np.exp(-((np.arange(k) - k // 2) ** 2) / (2.0 * r * r))
    g /= g.sum()
    for ax in (0, 1):
        a = sum(w * np.roll(a, i - k // 2, ax) for i, w in enumerate(g))
    return a


def disk(r):
    q = int(np.ceil(r))
    return [(x, y) for x in range(-q, q + 1) for y in range(-q, q + 1) if x * x + y * y <= r * r]


def load(raw, shot):
    with open(os.path.join(raw, shot + ".json")) as f:
        info = json.load(f)
    side = info["side"]
    a, b = (np.fromfile(os.path.join(raw, f"{shot}.{i}.bin"), dtype=np.float32).reshape(side, side, 4) for i in (0, 1))
    mask = a[..., 3] > 0.5
    part = np.where(mask, np.rint(a[..., 0] * 32.0 - 1.0).astype(np.int8), np.int8(-1))
    depth = np.where(mask, a[..., 1], 2.0)
    normal = (b[..., :3] * 2.0 - 1.0) * mask[..., None]
    if shot == "mech":
        im = Image.new("L", (side, side))
        ImageDraw.Draw(im).polygon([(x * side / 1536.0, y * side / 1536.0) for x, y in COCKPIT], fill=1)
        part = np.where((np.asarray(im) > 0) & (part == MECH.index("torso")), MECH.index("cockpit"), part)
    ys, xs = np.where(mask)
    x0, x1, y0, y1 = xs.min(), xs.max() + 1, ys.min(), ys.max() + 1
    m = MARGIN  # an empty border, so shifted copies never wrap onto the drawing
    border = [((m, m), (m, m)), ((m, m), (m, m), (0, 0))]
    mask, part, depth, normal = (np.pad(v[y0:y1, x0:x1], border[v.ndim - 2], constant_values=c)
                                 for v, c in ((mask, False), (part, -1), (depth, 2.0), (normal, 0.0)))
    return info, (x0 - m, y0 - m), mask, part, depth, normal


def trace(shot, raw):
    """The drawing at render size: part per pixel, line and shade coverage."""
    parts, box, width = SHOTS[shot]
    info, origin, mask, part, depth, normal = load(raw, shot)
    organic = shot.startswith("kaiju")
    if len(parts) == 1:
        part = np.where(mask, 0, -1)
    elif organic:  # the skin's part borders follow triangles: smooth them
        ids = [i for i in np.unique(part) if i >= 0]
        soft = np.stack([blur((part == i).astype(np.float32), 5.0) for i in ids])
        part = np.where(mask, np.array(ids)[soft.argmax(0)], -1)
    if organic:
        w = np.maximum(blur(mask.astype(np.float32), 3.0), 1e-3)[..., None]
        normal = blur(normal, 3.0) / w
        normal /= np.maximum(np.linalg.norm(normal, axis=-1, keepdims=True), 1e-3)

    edge = np.zeros(mask.shape, bool)
    crease = np.zeros(mask.shape, np.float32)
    for dx, dy in ((1, 0), (0, 1)):
        edge |= part != shift(part, dx, dy)
        edge |= (np.abs(shift(depth, dx, dy) + shift(depth, -dx, -dy) - 2.0 * depth) > 0.006) & mask
        inside = mask & shift(mask, 2 * dx, 2 * dy) & shift(mask, -2 * dx, -2 * dy)
        bend = 1.0 - (shift(normal, 2 * dx, 2 * dy) * shift(normal, -2 * dx, -2 * dy)).sum(-1)
        crease = np.maximum(crease, np.where(inside, bend, 0.0))
    lo, hi = (0.05, 0.35) if organic else (0.06, 0.5)

    ys, xs = np.where(mask)
    x0, x1, y0, y1 = xs.min(), xs.max() + 1, ys.min(), ys.max() + 1
    scale = max((x1 - x0) / (box[0] - 6), (y1 - y0) / (box[1] - 6))  # render pixels per atlas pixel

    # A line belongs to the nearest surface it touches.
    r = max(width * scale * 0.5, 1.0)
    owner, near, line = part.copy(), np.where(mask, depth, 9.0), np.zeros(mask.shape, np.float32)
    for dx, dy in disk(r):
        e = shift(edge, dx, dy)
        line = np.maximum(line, e)
        d = shift(depth, dx, dy)
        take = (d < near) & (shift(part, dx, dy) >= 0) & ~mask
        owner = np.where(take, shift(part, dx, dy), owner)
        near = np.where(take, d, near)
    for dx, dy in disk(r * 0.45):
        line = np.maximum(line, 0.62 * (shift(crease, dx, dy) > (lo + hi) * 0.5))
    line = np.maximum(line, 0.4 * np.clip((crease - lo * 0.4) / (hi - lo * 0.4), 0.0, 1.0))

    rim = np.clip(1.0 - normal[..., 2], 0.0, 1.0)
    light = np.clip(-0.35 * normal[..., 0] + 0.6 * normal[..., 1] + 0.55 * normal[..., 2], 0.0, 1.0)
    shade = np.where(mask, np.clip(0.25 + 0.55 * light + 0.35 * rim * rim, 0.0, 1.0), 0.0)
    pad = min(int(np.ceil(3 * scale)), MARGIN)
    crop = (x0 - pad, y0 - pad, x1 + pad, y1 + pad)
    return info, origin, parts, owner, line, shade, crop, scale


def sprites(job):
    """[(part, layer, offset, alpha image)] in atlas pixels, the drawing's size and points."""
    shot, raw, spec = job
    SHOTS[shot] = spec
    info, origin, parts, owner, line, shade, crop, scale = trace(shot, raw)
    size = (round((crop[2] - crop[0]) / scale), round((crop[3] - crop[1]) / scale))
    mirror = shot == "mech"  # the pilot's own left on the left
    out = []
    for i, name in enumerate(parts):
        own = owner == i
        if not own.any():
            continue
        for layer, a in (("line", line * own), ("fill", shade * own)):
            im = Image.fromarray((np.clip(a, 0.0, 1.0) * 255.0).astype(np.uint8)).crop(crop).resize(size, Image.BOX)
            if mirror:
                im = im.transpose(Image.FLIP_LEFT_RIGHT)
            bb = im.point(lambda v: 255 if v > 3 else 0).getbbox()
            if bb:
                out.append((name, layer, bb[:2], im.crop(bb)))
    pts = {}
    for k, (x, y) in info["points"].items():
        px = (x - origin[0] - crop[0]) / scale
        pts[k] = (size[0] - px if mirror else px, (y - origin[1] - crop[1]) / scale)
    return out, size, pts, info["metres_per_px"] * scale


def pack(pieces, width):
    """Shelf packing: {key: (x, y)}, height."""
    at, x, y, row = {}, 1, 1, 0
    for key, im in sorted(pieces, key=lambda p: (-p[1].height, p[0])):
        if x + im.width + 1 > width:
            x, y, row = 1, y + row + 2, 0
        at[key] = (x, y)
        x += im.width + 2
        row = max(row, im.height)
    return at, y + row + 1


def main():
    raw = next((a.split("=", 1)[1] for a in sys.argv[1:] if a.startswith("--raw=")), "")
    if not raw:
        raw = tempfile.mkdtemp(prefix="screen_art_")
        subprocess.run(["xvfb-run", "-a", "godot", "--path", ROOT, "--audio-driver", "Dummy", "--resolution", "320x240",
                        "res://tools/render_screen_art.tscn", "--", "--out=" + raw], check=True)
    for f in sorted(os.listdir(raw)):
        for prefix, box in KIT_BOX.items():
            if f.startswith(prefix) and f.endswith(".json"):
                SHOTS[f[:-5]] = (["body"], box, 2.4)

    plots, pieces = {}, []
    shots = sorted(SHOTS)
    with Pool() as pool:
        done = pool.map(sprites, [(shot, raw, SHOTS[shot]) for shot in shots], chunksize=1)
    for shot, (spr, size, pts, metres) in zip(shots, done):
        plots[shot] = {"size": size, "metres": metres, "points": pts, "parts": {}}
        for name, layer, off, im in spr:
            pieces.append(((shot, name, layer), im))
            plots[shot]["parts"].setdefault(name, {})[layer] = off
    at, height = pack(pieces, 1024)
    atlas = Image.new("LA", (1024, (height + 3) // 4 * 4), (255, 0))
    for key, im in pieces:
        atlas.paste(Image.merge("LA", (Image.new("L", im.size, 255), im)), at[key])
    os.makedirs(os.path.join(ROOT, os.path.dirname(ATLAS)), exist_ok=True)
    atlas.save(os.path.join(ROOT, ATLAS), optimize=True)
    dims = dict((k, im.size) for k, im in pieces)

    def rect(shot, name, layer):
        x, y = at[(shot, name, layer)]
        w, h = dims[(shot, name, layer)]
        return f"Rect2({x}, {y}, {w}, {h})"

    out = ['[gd_resource type="Resource" script_class="ScreenArt" load_steps=3 format=3]\n',
           '[ext_resource type="Script" path="res://scripts/ui/screen_art.gd" id="1_script"]',
           f'[ext_resource type="Texture2D" path="res://{ATLAS}" id="2_atlas"]\n',
           "[resource]", 'script = ExtResource("1_script")', 'atlas = ExtResource("2_atlas")', "plots = {"]
    for shot, p in plots.items():
        out.append(f'&"{shot}": {{"size": Vector2({p["size"][0]}, {p["size"][1]}), "metres": {p["metres"]:.5f}, "parts": {{')
        for name, layers in p["parts"].items():
            cells = [f'{rect(shot, name, l)}, Vector2({o[0]}, {o[1]})' if (o := layers.get(l)) else "Rect2(), Vector2()"
                     for l in ("line", "fill")]
            out.append(f'&"{name}": [{", ".join(cells)}],')
        pts = ", ".join(f'&"{k}": Vector2({x:.1f}, {y:.1f})' for k, (x, y) in sorted(p["points"].items()))
        out.append(f'}}, "points": {{{pts}}}}},')
    out.append("}\n")
    with open(os.path.join(ROOT, RESOURCE), "w") as f:
        f.write("\n".join(out))
    print(f"derive_screen_art: {len(plots)} drawings, {len(pieces)} sprites, atlas {atlas.size}")
    register()


def register():
    with open(MANIFEST) as f:
        doc = json.load(f)
    by_id = {e["id"]: e for e in doc["entries"]}
    old = by_id.get("screen_art", {})
    with open(os.path.join(ROOT, ATLAS), "rb") as f:
        sha = hashlib.sha256(f.read()).hexdigest()
    entry = {
        "id": "screen_art",
        "name": "Console screen drawings (traced from the game's mech, kaiju and weapon models)",
        "type": "ui",
        "source_name": "Derived from this game's sourced models",
        "source_url": "https://opengameart.org/content/unit-666-mech",
        "author": "",
        "license": "CC-BY-4.0",
        "license_url": "https://creativecommons.org/licenses/by/4.0/",
        "date_downloaded": old.get("date_downloaded", date.today().isoformat()),
        "local_paths": [ATLAS],
        "modifications": "tools/render_screen_art.tscn and tools/derive_screen_art.py: the models rendered to part, "
                         "depth and normal buffers, their outlines and creases traced and cut into a line and a fill "
                         "sprite per body part.",
        "used_in_slots": ["hud.widget.screen.*"],
        "approval": "approved",
        "provenance": "derived",
        "derived_from": ["mech_chassis", "mech_kit", "kaiju_lizard", "kaiju_tortoise", "kaiju_naga", "kaiju_fly"],
        "sha256": sha,
    }
    authors = []
    for d in entry["derived_from"]:
        for a in by_id[d]["author"].split(";"):
            if a.strip() and a.strip() not in authors:
                authors.append(a.strip())
    entry["author"] = "; ".join(authors)
    if old:
        old.clear()
        old.update(entry)
    else:
        doc["entries"].append(entry)
    with open(MANIFEST, "w") as f:
        json.dump(doc, f, indent=2)
        f.write("\n")


if __name__ == "__main__":
    main()
