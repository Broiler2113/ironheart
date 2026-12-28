#!/usr/bin/env python3
"""Spec v2.2 Q3 (gore v2) under v2.4: real blood textures only.

Downloads the sourced sets into assets/_source/<id>/ (skipped when already
there) and derives assets/textures/blood/ from them:
  splat_NN, pool_NN              the marks oil and acid leave (PWL's drawings):
                                 grey shade the FluidProfile colour multiplies,
                                 coverage alpha, and a GL normal map (_n) of
                                 the liquid's meniscus
  p_burst, p_drops (4x4), p_mist (4x4), p_splash (3x2 flipbook)   water, oil, acid
Blood itself has no drawn art any more (spec v2.9): blood_shapes.gdshaderinc.
Then upserts the manifest entries and binds the blood effects' content
slots. Run from the repo root, then tools/gen_credits.py.
"""
import datetime
import hashlib
import io
import json
import os
import urllib.request
import zipfile

import numpy as np
from PIL import Image

ROOT = os.getcwd()
SRC = os.path.join(ROOT, "assets", "_source")
OUT = os.path.join(ROOT, "assets", "textures", "blood")
MANIFEST = os.path.join(ROOT, "assets", "ASSET_MANIFEST.json")
SLOTS = os.path.join(ROOT, "data", "content_slots.json")
OGA = "https://opengameart.org/sites/default/files/"
N = 512
EFFECTS = ["oil_spray"]

# id, name, page, author, license, files (url -> local name)
SOURCES = [
    ("oga_blood_exilegl", "Blood Splatter", "https://opengameart.org/content/blood-splatter", "ExileGL", "CC0-1.0",
        {OGA + "blood_0.png": "blood_0.png"}),
    ("oga_blood_pwl", "Blood splats", "https://opengameart.org/content/blood-splats", "PWL", "CC-BY-3.0",
        {OGA + "bloodsplats_%04d.png" % i: "bloodsplats_%04d.png" % i for i in range(1, 8)}),
    ("oga_blood_tobiasm", "Blood splat", "https://opengameart.org/content/blood-splat", "TobiasM", "CC0-1.0",
        {OGA + "blood_splat.png": "blood_splat.png"}),
    ("oga_blood_overcrafted", "Bloodsplatter and Bloodsplash Animation",
        "https://opengameart.org/content/bloodsplatter-and-bloodsplash-animation", "overcrafted", "CC0-1.0",
        {OGA + "bloodsplat.zip": "bloodsplat.zip"}),
    ("ac_leaking001", "Leaking 001 (decal)", "https://ambientcg.com/view?id=Leaking001", "Lennart Demes (ambientCG)",  # for derive_city_kit.py
        "CC0-1.0", {"https://ambientcg.com/get?file=Leaking001_1K-JPG.zip": "Leaking001_1K-JPG_Opacity.jpg"}),
    ("oga_smoke_kenney", "Smoke particle assets", "https://opengameart.org/content/smoke-particle-assets", "Kenney",
        "CC0-1.0", {OGA + "smokeParticleAssets.zip#%s" % n: n for n in ["license.txt"] + ["whitePuff%02d.png" % i for i in range(16)]}),
]
LICENSE_URL = {"CC0-1.0": "https://creativecommons.org/publicdomain/zero/1.0/",
    "CC-BY-3.0": "https://creativecommons.org/licenses/by/3.0/"}


def get(url: str) -> bytes:
    # The ambientCG download host refuses urllib's default agent.
    with urllib.request.urlopen(urllib.request.Request(url, headers={"User-Agent": "Mozilla/5.0 (asset fetch)"})) as r:
        return r.read()


def fetch(mid: str, files: dict) -> list:
    """Downloads `files` into assets/_source/<mid>/; a url ending .zip or
    .zip#<member> keeps only that member of the archive."""
    folder = os.path.join(SRC, mid)
    os.makedirs(folder, exist_ok=True)
    paths = []
    zips = {}
    for url, name in files.items():
        path = os.path.join(folder, name)
        if not os.path.exists(path):
            url = url.split("#")[0]
            data = zips[url] = zips.get(url) or get(url)
            if url.endswith(".zip") and not name.endswith(".zip"):
                z = zipfile.ZipFile(io.BytesIO(data))
                data = z.read(next(n for n in z.namelist() if n.endswith(name)))
            open(path, "wb").write(data)
        paths.append(path)
    return paths


def sha(paths: list) -> str:
    h = hashlib.sha256()
    for p in sorted(paths):
        h.update(open(p, "rb").read())
    return h.hexdigest()


# --- image helpers ------------------------------------------------------------------

def rgba(img) -> np.ndarray:
    return np.asarray(img.convert("RGBA")).astype(np.float32) / 255.0


def blur(a: np.ndarray, sigma: float) -> np.ndarray:
    """Gaussian blur (FFT, zero padded)."""
    if sigma <= 0.0:
        return a
    pad = int(3 * sigma) + 1
    b = np.pad(a, pad)
    fy = np.fft.fftfreq(b.shape[0])[:, None]
    fx = np.fft.fftfreq(b.shape[1])[None, :]
    g = np.exp(-2.0 * (np.pi * sigma) ** 2 * (fx ** 2 + fy ** 2))
    return np.real(np.fft.ifft2(np.fft.fft2(b) * g))[pad:-pad, pad:-pad]


def smooth(e0: float, e1: float, x: np.ndarray) -> np.ndarray:
    t = np.clip((x - e0) / (e1 - e0), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def resize(a: np.ndarray, size: tuple) -> np.ndarray:
    """A float map (h, w) resized to size (w, h), bicubic at 16 bits."""
    im = Image.fromarray(np.clip(a * 65535.0, 0, 65535).astype(np.uint16))
    return np.asarray(im.resize(size, Image.BICUBIC)).astype(np.float32) / 65535.0


def normal_map(h: np.ndarray, strength: float) -> Image.Image:
    gy, gx = np.gradient(h)
    n = np.stack([-gx * strength, gy * strength, np.ones_like(h)], -1)
    n /= np.linalg.norm(n, axis=-1, keepdims=True)
    return Image.fromarray(((n * 0.5 + 0.5) * 255.0 + 0.5).astype(np.uint8), "RGB")


def meniscus(alpha: np.ndarray, width: float) -> np.ndarray:
    """A liquid's height from its coverage: flat on top, rounded edges."""
    return smooth(0.0, 0.65, blur(alpha, width))


def save(name: str, alpha: np.ndarray, shade: np.ndarray, height: np.ndarray, strength: float = 60.0,
        rgb: np.ndarray = None) -> list:
    """`name`.png (grey shade or real colour, coverage alpha) and `name`_n.png."""
    col = rgb if rgb is not None else np.repeat(shade[..., None], 3, -1)
    img = np.concatenate([col, alpha[..., None]], -1)
    Image.fromarray((np.clip(img, 0, 1) * 255 + 0.5).astype(np.uint8), "RGBA").save(os.path.join(OUT, name + ".png"), optimize=True)
    normal_map(height, strength).save(os.path.join(OUT, name + "_n.png"), optimize=True)
    return [name + ".png", name + "_n.png"]


def atlas(cells: list, grid: tuple, cell: tuple) -> np.ndarray:
    """cells: arrays (h, w, c) of size `cell` (w, h) -> one (rows*h, cols*w, c)."""
    cols, rows = grid
    out = np.zeros((rows * cell[1], cols * cell[0]) + cells[0].shape[2:], np.float32)
    for i, c in enumerate(cells):
        y, x = divmod(i, cols)
        out[y * cell[1]:(y + 1) * cell[1], x * cell[0]:(x + 1) * cell[0]] = c
    return out


# --- shapes -------------------------------------------------------------------------

# Which way each of PWL's drawings flew (degrees from +x, counter-clockwise).
PWL_WAY = {1: 32, 2: 30, 3: 35, 4: 56, 5: 42, 6: 90, 7: 90}


class Sheets:
    def __init__(self) -> None:
        ex = rgba(Image.open(os.path.join(SRC, "oga_blood_exilegl", "blood_0.png")))
        ex[..., 0] /= max(float(ex[..., 0].max()), 1e-3)  # its red is the brush's density
        self.exile = ex
        self.pwl = {i: rgba(Image.open(os.path.join(SRC, "oga_blood_pwl", "bloodsplats_%04d.png" % i)))[..., 3]
            for i in range(1, 8)}
        self.drop = []  # the single drops round PWL's splats, each alone and upright in a square
        for i in (3, 4, 6, 7):
            for q in islands(self.pwl[i] > 0.4):
                if 12 <= len(q) <= 400:
                    lo, hi = q.min(0).astype(int) - 2, q.max(0).astype(int) + 3
                    side = int((hi - lo).max())
                    d = np.zeros((side, side), np.float32)
                    y, x = (q[:, 0] - lo[0] + (side - hi[0] + lo[0]) // 2).astype(int), (q[:, 1] - lo[1] + (side - hi[1] + lo[1]) // 2).astype(int)
                    d[y, x] = self.pwl[i][q[:, 0].astype(int), q[:, 1].astype(int)]
                    self.drop.append(blur(resize(d, (48, 48)), 1.4))

    def drops(self, count: int, size: int) -> list:
        """Single drops of the ExileGL sheet: its most ellipse-like blobs,
        biggest first, each alone in a cell with its long axis vertical and
        its tail down (the sprite's +Y follows the velocity)."""
        H, W = self.exile.shape[:2]
        blobs = []
        for q in islands(self.exile[..., 3] > 0.5):
            if 150 <= len(q) <= 4000:
                lam = np.linalg.eigvalsh(np.cov(q.T))
                if len(q) / (4.0 * np.pi * np.sqrt(max(lam[0] * lam[1], 1e-6))) > 0.88:
                    blobs.append((len(q), q, 2.0 * np.sqrt(lam[1])))
        blobs.sort(key=lambda b: -b[0])
        out = []
        for _, q, semi in blobs[:count]:
            cy, cx = q.mean(0)
            r = int(semi * 1.4) + 4
            own = np.zeros((2 * r, 2 * r), np.float32)
            iy, ix = (q[:, 0] - cy + r).astype(int), (q[:, 1] - cx + r).astype(int)
            ok = (iy >= 0) & (iy < 2 * r) & (ix >= 0) & (ix < 2 * r)
            own[iy[ok], ix[ok]] = 1.0
            y0, x0 = int(cy) - r, int(cx) - r
            crop = np.zeros((2 * r, 2 * r, 4), np.float32)
            sy, sx = max(y0, 0), max(x0, 0)
            ey, ex = min(y0 + 2 * r, H), min(x0 + 2 * r, W)
            crop[sy - y0:ey - y0, sx - x0:ex - x0] = self.exile[sy:ey, sx:ex]
            crop[..., 3] *= smooth(0.02, 0.2, blur(own, 1.5))
            cell = []
            for ch in (crop[..., 0], crop[..., 3]):
                cell.append(resize(ch, (size, size)))
            cell = np.stack(cell, -1)
            # Long axis vertical, then tail (the thin, far side) down.
            al = cell[..., 1]
            yy, xx = np.mgrid[0:size, 0:size].astype(np.float32)
            w = al / max(float(al.sum()), 1e-6)
            my, mx = (w * yy).sum(), (w * xx).sum()
            cyy, cxx, cxy = (w * (yy - my) ** 2).sum(), (w * (xx - mx) ** 2).sum(), (w * (yy - my) * (xx - mx)).sum()
            ang = 0.5 * np.degrees(np.arctan2(2.0 * cxy, cyy - cxx))
            cell = np.stack([np.asarray(Image.fromarray(cell[..., k]).rotate(-ang, Image.BICUBIC)) for k in range(2)], -1)
            al = cell[..., 1]
            w = al / max(float(al.sum()), 1e-6)
            my = (w * yy).sum()
            if (w * (yy - my) ** 3).sum() < 0.0:
                cell = cell[::-1]
            out.append(np.clip(cell, 0.0, 1.0))
        return out

    def puffs(self, count: int, size: int) -> list:
        """Kenney's white puffs: soft coverage without their dark rims."""
        out = []
        for i in range(count):
            im = rgba(Image.open(os.path.join(SRC, "oga_smoke_kenney", "whitePuff%02d.png" % i)))
            side = max(im.shape[:2])
            sq = np.zeros((side, side, 4), np.float32)
            oy, ox = (side - im.shape[0]) // 2, (side - im.shape[1]) // 2
            sq[oy:oy + im.shape[0], ox:ox + im.shape[1]] = im
            lum = sq[..., :3].max(-1)
            al = blur(sq[..., 3] * smooth(0.35, 0.95, lum), side * 0.012)
            out.append(np.stack([resize(0.8 + 0.2 * lum, (size, size)), resize(al, (size, size))], -1))
        return out

    def shape(self, i: int, size: int) -> np.ndarray:
        """A PWL shape at `size`: its 128 px mask upscaled with clean edges."""
        return smooth(0.35, 0.65, resize(self.pwl[i], (size, size)))

    def ink(self, parts: list, size: int = N, long: float = 1.0) -> np.ndarray:
        """Drawings laid over one another, `size` px wide and `long` times as
        high. A part is (drawing, turn, scale, x, y, mirrored): turned to fly
        up, then by `turn` degrees counter-clockwise; x (right) and y (up) are
        how far from the middle, in widths."""
        h = int(size * long)
        out = np.zeros((h, size), np.float32)
        yy, xx = np.mgrid[0:h, 0:size].astype(np.float32)
        for i, turn, k, x, y, mirrored in parts:
            src = self.drop[-i - 1] if i < 0 else blur(self.pwl[i], 0.7)
            px = src.shape[0] / (size * k)
            dx, dy = (xx - size * (0.5 + x)) * px, (h * 0.5 - size * y - yy) * px
            a, b = np.radians(turn), np.radians(PWL_WAY.get(i, 90.0) - 90.0)
            p, q = (np.cos(a) * dx + np.sin(a) * dy) * (-1.0 if mirrored else 1.0), np.cos(a) * dy - np.sin(a) * dx
            mid = src.shape[0] * 0.5 - 0.5
            out = np.maximum(out, smooth(0.4, 0.6, sample(src, mid + np.cos(b) * p - np.sin(b) * q, mid - np.sin(b) * p - np.cos(b) * q)))
        return out

    def spots(self, rng, count: int, wide: float, small: float, big: float, long: float = 1.0) -> list:
        """`count` of its single drops strewn round the middle, as parts for `ink`."""
        out = []
        for _ in range(count):
            x, y = rng.normal(0.0, wide, 2)
            out.append((-int(rng.integers(1, len(self.drop) + 1)), float(rng.uniform(0, 360)), float(rng.uniform(small, big)),
                float(np.clip(x, -0.42, 0.42)), float(np.clip(y * long, -0.42 * long, 0.42 * long)), False))
        return out


def islands(m: np.ndarray) -> list:
    """The connected pixels of a mask: an array of (y, x) for each piece."""
    H, W = m.shape
    seen = np.zeros_like(m)
    out = []
    for y0, x0 in zip(*np.nonzero(m)):
        if seen[y0, x0]:
            continue
        seen[y0, x0] = True
        stack, px = [(y0, x0)], []
        while stack:
            y, x = stack.pop()
            px.append((y, x))
            for yy, xx in ((y + 1, x), (y - 1, x), (y, x + 1), (y, x - 1)):
                if 0 <= yy < H and 0 <= xx < W and m[yy, xx] and not seen[yy, xx]:
                    seen[yy, xx] = True
                    stack.append((yy, xx))
        out.append(np.array(px, np.float32))
    return out


def sample(a: np.ndarray, x: np.ndarray, y: np.ndarray) -> np.ndarray:
    """`a` at pixel positions (x, y), linear in between, nothing outside."""
    b = np.pad(a, 1)
    x, y = np.clip(x + 1.0, 0.0, b.shape[1] - 1.001), np.clip(y + 1.0, 0.0, b.shape[0] - 1.001)
    i, j = x.astype(int), y.astype(int)
    fx, fy = x - i, y - j
    return (b[j, i] * (1 - fx) + b[j, i + 1] * fx) * (1 - fy) + (b[j + 1, i] * (1 - fx) + b[j + 1, i + 1] * fx) * fy


# The splats as parts for Sheets.ink: four that hit straight on, four at a slant.
SPLATS = [
    [(4, 0, 1.0, 0, 0, False)],
    [(6, 0, 1.0, 0, 0, False)],
    [(6, 20, 0.72, 0, 0, False), (4, 100, 1.0, 0.02, 0, True)],
    [(3, 0, 0.85, 0.02, 0.1, False), (3, 200, 0.62, -0.04, -0.13, True), (6, 40, 0.5, 0, 0, False)],
    [(3, 0, 1.0, 0, 0.02, False)],
    [(3, 6, 0.9, 0, -0.02, True), (5, -8, 0.62, 0.04, 0.16, False)],
    [(5, 0, 1.0, 0, 0, False)],
    [(3, 0, 0.7, 0, -0.14, False), (1, 0, 0.95, 0.02, 0.04, False)],
]


def strewn(sh: Sheets, rng, main: list, small: int, drops: int, long: float = 1.0) -> np.ndarray:
    """A splat with `small` lesser ones and `drops` single drops thrown round it."""
    parts = list(main)
    for _ in range(small):
        r, t = rng.uniform(0.24, 0.36), rng.uniform(0, 2 * np.pi)
        parts.append((int(rng.choice([3, 4, 6, 1, 2])), float(rng.uniform(0, 360)), float(rng.uniform(0.14, 0.3)),
            r * float(np.cos(t)), r * float(np.sin(t)) * long, bool(rng.integers(2))))
    return sh.ink(parts + sh.spots(rng, drops, 0.24, 0.02, 0.08, long), N, long)


def scaled(parts: list, k: float, y: float = 0.0) -> list:
    return [(i, turn, s * k, x * k, h * k + y, m) for i, turn, s, x, h, m in parts]


def decals(sh: Sheets) -> list:
    files = []
    rng = np.random.default_rng(11)

    def lay(name: str, a: np.ndarray, soft: float = 0.006, strength: float = 60.0) -> list:
        h = meniscus(a, a.shape[0] * soft)
        return save(name, a, 0.84 + 0.16 * (1.0 - h), h, strength)

    for k in range(14):
        files += lay("splat_%02d" % k, strewn(sh, rng, scaled(SPLATS[k % 8], 0.62), 3 + k % 4, 14))
    # Pools: PWL's round splat, and its other splats fattened (blurred, cut).
    pools = [sh.shape(6, N)] + [smooth(0.42, 0.5, blur(sh.shape(i, N), N * 0.03)) for i in (3, 4, 7)]
    for k, a in enumerate(pools):
        files += lay("pool_%02d" % k, a, 0.012, 90.0)
    return files


def particles(sh: Sheets) -> list:
    files = []
    burst = rgba(Image.open(os.path.join(SRC, "oga_blood_tobiasm", "blood_splat.png")))
    lum = burst[..., :3].max(-1)
    files += save("p_burst", burst[..., 3], 0.75 + 0.25 * lum / max(float(lum.max()), 1e-3),
        meniscus(burst[..., 3], 3.0), 25.0)
    cells = [np.stack([0.78 + 0.22 * c[..., 0], c[..., 1]], -1) for c in sh.drops(16, 128)]
    at = atlas(cells, (4, 4), (128, 128))
    files += save("p_drops", at[..., 1], at[..., 0], meniscus(at[..., 1], 1.5), 30.0)
    at = atlas(sh.puffs(16, 128), (4, 4), (128, 128))
    files += save("p_mist", at[..., 1], at[..., 0], meniscus(at[..., 1], 4.0), 8.0)
    z = zipfile.ZipFile(os.path.join(SRC, "oga_blood_overcrafted", "bloodsplat.zip"))
    frames = []
    for i in range(6):
        name = next(n for n in z.namelist() if n.endswith("splattersplash_%d.png" % i))
        f = rgba(Image.open(io.BytesIO(z.read(name))).resize((320, 400), Image.LANCZOS))
        frames.append(np.stack([0.75 + 0.25 * f[..., :3].max(-1), f[..., 3]], -1))
    at = atlas(frames, (3, 2), (320, 400))
    files += save("p_splash", at[..., 1], at[..., 0], meniscus(at[..., 1], 2.0), 30.0)
    return files


def main() -> None:
    os.makedirs(OUT, exist_ok=True)
    manifest = json.load(open(MANIFEST, encoding="utf-8"))
    entries = {e["id"]: e for e in manifest["entries"]}
    today = datetime.date.today().isoformat()
    for mid, name, page, author, lic, files in SOURCES:
        paths = fetch(mid, files)
        entries[mid] = {
            "id": mid, "name": name, "type": "texture",
            "source_name": "ambientCG" if mid.startswith("ac_") else "OpenGameArt.org",
            "source_url": page, "author": author, "license": lic, "license_url": LICENSE_URL[lic],
            "date_downloaded": entries.get(mid, {}).get("date_downloaded", today),
            "sha256": sha(paths),
            "local_paths": [os.path.relpath(p, ROOT) for p in paths],
            "modifications": "None (raw source files).",
            "used_in_slots": ["vfx." + e for e in EFFECTS], "approval": "approved",
            "provenance": "sourced", "derived_from": [],
        }
    sh = Sheets()
    files = decals(sh) + particles(sh)
    paths = [os.path.join(OUT, f) for f in files]
    entries["blood_set"] = {
        "id": "blood_set", "name": "Oil and acid marks, fluid sprites", "type": "texture",
        "source_name": "OpenGameArt.org", "source_url": "https://opengameart.org/content/blood-splatter",
        "author": "ExileGL, PWL, TobiasM, overcrafted, Kenney (OpenGameArt.org)",
        "license": "CC-BY-3.0", "license_url": LICENSE_URL["CC-BY-3.0"],
        "date_downloaded": entries.get("blood_set", {}).get("date_downloaded", today),
        "sha256": sha(paths), "local_paths": [os.path.relpath(p, ROOT) for p in sorted(paths)],
        "modifications": "tools/fetch_blood.py: the marks of oil and acid are PWL's splats, upscaled with clean edges, laid "
            "over one another and strewn with their own single drops, pools fattened, as a grey shade with alpha (the FluidProfile "
            "colour tints them) and a normal map of the liquid's edge. Sprites: TobiasM's splat (burst), single drops cut from "
            "ExileGL's sheet (4x4, long axis along the velocity), Kenney's white puffs without their rims (mist, 4x4), "
            "overcrafted's splash frames (3x2 flipbook).",
        "used_in_slots": ["vfx." + e for e in EFFECTS], "approval": "approved", "provenance": "derived",
        "derived_from": [s[0] for s in SOURCES if s[0].startswith("oga_")],
    }
    manifest["entries"] = list(entries.values())
    json.dump(manifest, open(MANIFEST, "w", encoding="utf-8"), indent=2)
    open(MANIFEST, "a").write("\n")
    slots = json.load(open(SLOTS, encoding="utf-8"))
    for s in slots["slots"]:
        if s["slot_id"] in ["vfx." + e for e in EFFECTS]:
            s["status"] = "real"
            s["path"] = "res://assets/textures/blood/p_drops.png"
            s["manifest_ids"] = ["blood_set"]
    json.dump(slots, open(SLOTS, "w", encoding="utf-8"), indent=2)
    open(SLOTS, "a").write("\n")


if __name__ == "__main__":
    main()
