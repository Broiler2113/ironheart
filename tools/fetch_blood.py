#!/usr/bin/env python3
"""Spec v2.2 Q3 (gore v2) under v2.4: real blood textures only.

Downloads the sourced sets into assets/_source/<id>/ (skipped when already
there) and derives assets/textures/blood/ from them:
  splats                         all blood is drawn in one hand, PWL's: its
                                 splats, 4x4, as a distance field (0.5 is the
                                 edge) for blood.gdshaderinc, flying up
  splat_NN, streak_NN, run_NN, pool_NN   decals of the same drawings: grey
                                 shade the BloodProfile colour multiplies,
                                 coverage alpha, and a GL normal map (_n) of
                                 the liquid's meniscus; a streak flew and a run
                                 runs along +x
  p_strands, p_fine (4x4), p_star (2x2)   the same in the air, lit (+ _n)
  p_burst, p_drops (4x4), p_mist (4x4), p_splash (3x2 flipbook)   water, oil, acid
  glass_run, glass_smear         runs and the wiper's smear on the windshield
  street                         what people killed on the streets leave, a
                                 texture array in the order of
                                 StreetRemains.LAYERS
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
MAT = os.path.join(ROOT, "assets", "textures", "materials")
MANIFEST = os.path.join(ROOT, "assets", "ASSET_MANIFEST.json")
SLOTS = os.path.join(ROOT, "data", "content_slots.json")
OGA = "https://opengameart.org/sites/default/files/"
N = 512
BLOOD_EFFECTS = ["blood_puff", "blood_spray", "blood_mist", "wound_ooze",
    "blood_fountain", "oil_spray"]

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
    ("ac_leaking001", "Leaking 001 (decal)", "https://ambientcg.com/view?id=Leaking001", "Lennart Demes (ambientCG)",
        "CC0-1.0", {"https://ambientcg.com/get?file=Leaking001_1K-JPG.zip": "Leaking001_1K-JPG_Opacity.jpg"}),
    ("ac_tiretracks001", "Tire Tracks 001 (decal)", "https://ambientcg.com/view?id=TireTracks001", "Lennart Demes (ambientCG)",
        "CC0-1.0", {"https://ambientcg.com/get?file=TireTracks001_1K-JPG.zip": "TireTracks001_1K-JPG_Displacement.jpg"}),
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


def vignette(shape: tuple, inner: float, outer: float) -> np.ndarray:
    h, w = shape
    y, x = np.mgrid[0:h, 0:w].astype(np.float32)
    r = np.sqrt(((x - w / 2) / (w / 2)) ** 2 + ((y - h / 2) / (h / 2)) ** 2)
    return 1.0 - smooth(inner, outer, r)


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


def field(m: np.ndarray, reach: float) -> np.ndarray:
    """How far (px) inside a mask each pixel lies, -reach..reach to 0..1 (jump flooding)."""
    H, W = m.shape
    yy, xx = np.mgrid[0:H, 0:W].astype(np.float32)
    dist = []
    for side in (m >= 0.5, m < 0.5):  # how far to the nearest pixel of it
        sy, sx = np.where(side, yy, 1e6), np.where(side, xx, 1e6)
        step = max(H, W) // 2
        while step:
            for oy in (-step, 0, step):
                for ox in (-step, 0, step):
                    ty, tx = np.roll(sy, (oy, ox), (0, 1)), np.roll(sx, (oy, ox), (0, 1))
                    near = (ty - yy) ** 2 + (tx - xx) ** 2 < (sy - yy) ** 2 + (sx - xx) ** 2
                    sy, sx = np.where(near, ty, sy), np.where(near, tx, sx)
            step //= 2
        dist.append(np.sqrt((sy - yy) ** 2 + (sx - xx) ** 2))
    return np.clip(0.5 + (dist[1] - dist[0]) / (2.0 * reach), 0.0, 1.0)


# Every blood splat of the game, as parts for Sheets.ink: four that hit straight
# on, four at a slant, four long ones (also the gouts in the air, whose heavy
# end is at the bottom). The atlas adds four of single drops.
SPLATS = [
    [(4, 0, 1.0, 0, 0, False)],
    [(6, 0, 1.0, 0, 0, False)],
    [(6, 20, 0.72, 0, 0, False), (4, 100, 1.0, 0.02, 0, True)],
    [(3, 0, 0.85, 0.02, 0.1, False), (3, 200, 0.62, -0.04, -0.13, True), (6, 40, 0.5, 0, 0, False)],
    [(3, 0, 1.0, 0, 0.02, False)],
    [(3, 6, 0.9, 0, -0.02, True), (5, -8, 0.62, 0.04, 0.16, False)],
    [(5, 0, 1.0, 0, 0, False)],
    [(3, 0, 0.7, 0, -0.14, False), (1, 0, 0.95, 0.02, 0.04, False)],
    [(1, 0, 1.0, 0.0, 0.02, False), (6, 0, 0.36, 0, -0.27, False)],
    [(2, 0, 1.0, 0.0, 0.02, True), (3, 0, 0.5, 0, -0.24, False)],
    [(5, 4, 0.95, 0, -0.02, True), (1, -4, 0.9, 0, 0.05, False)],
    [(1, 5, 0.95, -0.02, 0.03, True), (2, -9, 0.95, 0.04, 0.02, False), (4, 0, 0.42, 0, -0.27, False)],
]


def splats(sh: Sheets) -> list:
    rng = np.random.default_rng(5)
    cells = [sh.ink(p) for p in SPLATS] + [sh.ink(sh.spots(rng, 12, 0.17, 0.05, 0.2)) for _ in range(4)]
    cells = [resize(field(np.pad(c[10:-10, 10:-10], 10), 32.0), (256, 256))[..., None] for c in cells]
    Image.fromarray((atlas(cells, (4, 4), (256, 256))[..., 0] * 255 + 0.5).astype(np.uint8), "L").save(os.path.join(OUT, "splats.png"), optimize=True)
    return ["splats.png"]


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
    # Streaks: a splat that slid on along the ground, its long strands ahead.
    for k in range(7):
        a = strewn(sh, rng, scaled(SPLATS[4 + k], 0.95, -0.35) + scaled(SPLATS[8 + k % 4], 0.8, 0.25), 2, 12, 2.0)
        files += lay("streak_%02d" % k, np.rot90(a, -1))
    # Runs down a wall: PWL's dripping splat, its drips drawn out, under a splat.
    for k in range(4):
        a = sh.ink([(7, 0, 0.9, 0, 0, k % 2 == 1)] + scaled(SPLATS[k], 0.55, 0.12))
        y = np.arange(2 * N, dtype=np.float32) / (2 * N)  # its upper half as it is, the drips over the rest
        y = np.where(y < 0.3, y * 2.0, 0.6 + (y - 0.3) * 0.4 / 0.7)
        files += lay("run_%02d" % k, np.rot90(sample(a, *np.broadcast_arrays(np.arange(N, dtype=np.float32)[None, :], y[:, None] * N)), 1))
    # Pools: PWL's round splat, and its other splats fattened (blurred, cut).
    pools = [sh.shape(6, N)] + [smooth(0.42, 0.5, blur(sh.shape(i, N), N * 0.03)) for i in (3, 4, 7)]
    for k, a in enumerate(pools):
        files += lay("pool_%02d" % k, a, 0.012, 90.0)
    return files


def particles(sh: Sheets) -> list:
    files = []
    # In the air: strands drawn out along the way they fly (their quads are three
    # times as high as wide), thrown splats and a spray of fine drops.
    rng = np.random.default_rng(3)
    long = [SPLATS[k] for k in (6, 7, 8, 9, 10, 11)]
    long += [[(i, turn, k, x, y, not m) for i, turn, k, x, y, m in p] for p in long[1:]]
    cells = [sh.ink(p, 384) for p in long]
    for _ in range(5):  # a strand that has broken into drops
        y = np.linspace(-0.4, 0.4, 5) + rng.uniform(-0.05, 0.05, 5)
        cells.append(sh.ink([(-int(rng.integers(1, len(sh.drop) + 1)), 0.0, float(rng.uniform(0.05, 0.2)), float(rng.normal(0, 0.12)), float(v), False) for v in y], 384))
    cells = [resize(c if k % 2 else c[::-1], (128, 384))[..., None] for k, c in enumerate(cells)]  # every other one heavy end first
    at = atlas(cells, (4, 4), (128, 384))[..., 0]
    files += save("p_strands", at, 0.86 + 0.14 * (1.0 - meniscus(at, 2.0)), meniscus(at, 2.0), 30.0)
    at = atlas([sh.ink(scaled(SPLATS[k], 0.95), 256)[..., None] for k in range(4)], (2, 2), (256, 256))[..., 0]
    files += save("p_star", at, 0.86 + 0.14 * (1.0 - meniscus(at, 3.0)), meniscus(at, 3.0), 30.0)
    at = atlas([sh.ink(sh.spots(rng, 70, 0.17, 0.012, 0.06), 256)[..., None] for _ in range(16)], (4, 4), (256, 256))[..., 0]
    files += save("p_fine", at, np.ones_like(at), meniscus(at, 1.0), 20.0)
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


def strokes() -> np.ndarray:
    """Leaking 001's streaks drawn out along their length and cut clean, like the strokes of a brush."""
    a = np.asarray(Image.open(os.path.join(SRC, "ac_leaking001", "Leaking001_1K-JPG_Opacity.jpg")).convert("L")).astype(np.float32) / 255
    a = np.pad(a, ((48, 48), (0, 0)), "edge").cumsum(0)
    a = blur((a[96:] - a[:-96]) / 96.0, 1.2)
    return smooth(0.02, 0.05, a - 0.75 * blur(a, 14.0) - 0.05)


def glass(sh: Sheets) -> list:
    # Runs: the loose drips under PWL's dripping splat, each alone with its
    # round end down, and the wiper's strokes, both as distance fields.
    drips = sorted((q for q in islands(sh.pwl[7] > 0.1) if np.ptp(q[:, 0]) > 8 and len(q) < 400), key=lambda q: -np.ptp(q[:, 0]))[:4]
    cells = []
    for q in drips:
        lo, hi = q.min(0).astype(int) - 1, q.max(0).astype(int) + 2
        d = blur(resize(sh.pwl[7][lo[0]:hi[0], lo[1]:hi[1]], (72, 224)), 6.0)
        cells.append(field(np.pad(smooth(0.4, 0.6, d / d.max()), ((16, 16), (28, 28))), 20.0))
    wipe = strokes()
    wipe = np.maximum(wipe, np.roll(wipe[::-1], 400, 1))  # over the whole of its way
    for name, a in [("glass_run", np.concatenate(cells, 1)), ("glass_smear", field(wipe, 8.0))]:
        Image.fromarray((a * 255 + 0.5).astype(np.uint8), "L").save(os.path.join(OUT, name + ".png"), optimize=True)
    return ["glass_run.png", "glass_smear.png"]


def street(sh: Sheets) -> list:
    """Pools, splats, dragged smears, tyre tracks and remains, 512 px each:
    grey shade and alpha like the decals; only flesh has its own colour."""
    def read(name: str) -> np.ndarray:
        return rgba(Image.open(os.path.join(OUT, name + ".png")))

    def grey(alpha: np.ndarray, shade: float = 0.85) -> np.ndarray:
        return np.concatenate([np.full(alpha.shape + (3,), shade, np.float32), np.clip(alpha, 0, 1)[..., None]], -1)

    layers = [read("pool_%02d" % i) for i in range(4)] + [read("splat_%02d" % i) for i in (0, 5, 7, 2)]
    # A smear runs down the sheet: strokes round the band the body itself
    # drew, PWL's long splats one after the other.
    streaks = strokes()
    for k, x in enumerate((0, 330, 640)):
        parts = [(int(i), float(t), 0.62, float(sx), float(sy), bool(k % 2)) for i, t, sx, sy in
            [(3, 180, 0.0, 0.3), (5, 180, 0.03, 0.12), (1, 180, -0.05, 0.0), (5, 180, 0.02, -0.12), (2, 180, -0.02, -0.26)]]
        a = np.maximum(sh.ink(parts, N), resize(streaks[:, x:x + 384], (N, N)) * (1.0 - smooth(0.5, 0.75, np.abs(np.linspace(-1, 1, N, dtype=np.float32)))))
        layers.append(grey(a, 0.85))
    # Two tyres 1.5 m apart on 2 m of road (it repeats): what the tread's
    # lugs pressed down, low in Tire Tracks 001's height map.
    tread = np.asarray(Image.open(os.path.join(SRC, "ac_tiretracks001", "TireTracks001_1K-JPG_Displacement.jpg")).convert("L")).astype(np.float32) / 255
    one = resize(1.0 - smooth(0.3, 0.55, np.rot90(tread)), (68, N // 2))
    one = np.concatenate([one, one]) * (1.0 - smooth(0.7, 1.0, np.abs(np.linspace(-1, 1, 68, dtype=np.float32))))
    a = np.zeros((N, N), np.float32)
    for x in (N // 8, N * 7 // 8):
        a[:, x - 34:x + 34] = one
    layers.append(grey(a, 0.8))
    # Shreds of flesh in spatter: the flesh set cut by PWL's splat masks.
    rng = np.random.default_rng(7)
    alb = rgba(Image.open(os.path.join(MAT, "flesh_hide_albedo.jpg")))[..., :3]
    cells = []
    for k in range(16):
        m = np.rot90(sh.shape((3, 4, 6, 7)[k % 4], 128), k // 4)
        y, x = rng.integers(0, alb.shape[0] - 128), rng.integers(0, alb.shape[1] - 128)
        cells.append(np.concatenate([alb[y:y + 128, x:x + 128], smooth(0.5, 0.65, blur(m, 2.0))[..., None]], -1))
    for i in (2, 6):
        base = Image.fromarray((read("splat_%02d" % i) * 255).astype(np.uint8), "RGBA")
        for _ in range(16):
            c = Image.fromarray((cells[rng.integers(16)] * 255).astype(np.uint8), "RGBA")
            size = int(rng.uniform(34, 84))
            c = c.resize((size, int(size * rng.uniform(0.55, 1.0))), Image.LANCZOS).rotate(rng.uniform(0, 360), Image.BICUBIC, expand=True)
            r, t = 170 * rng.uniform(0, 1) ** 0.7, rng.uniform(0, 2 * np.pi)
            base.alpha_composite(c, (int(256 + r * np.cos(t) - c.size[0] / 2), int(256 + r * np.sin(t) - c.size[1] / 2)))
        layers.append(np.asarray(base).astype(np.float32) / 255)
    sheet = (np.clip(np.concatenate(layers), 0, 1) * 255 + 0.5).astype(np.uint8)
    path = os.path.join(OUT, "street.png")
    Image.fromarray(sheet, "RGBA").save(path, optimize=True)
    if not os.path.exists(path + ".import"):
        open(path + ".import", "w").write('[remap]\n\nimporter="2d_array_texture"\ntype="CompressedTexture2DArray"\n\n[params]\n\n'
            "compress/mode=2\ncompress/high_quality=false\nmipmaps/generate=true\nslices/horizontal=1\nslices/vertical=%d\n" % len(layers))
    return ["street.png"]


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
            "used_in_slots": ["vfx." + e for e in BLOOD_EFFECTS], "approval": "approved",
            "provenance": "sourced", "derived_from": [],
        }
    sh = Sheets()
    files = splats(sh) + decals(sh) + particles(sh) + glass(sh) + street(sh)
    paths = [os.path.join(OUT, f) for f in files]
    entries["blood_set"] = {
        "id": "blood_set", "name": "Blood decals, particle sprites and windshield blood", "type": "texture",
        "source_name": "OpenGameArt.org", "source_url": "https://opengameart.org/content/blood-splatter",
        "author": "ExileGL, PWL, TobiasM, overcrafted, Kenney (OpenGameArt.org); Lennart Demes (ambientCG); Rob Tuytel (Poly Haven)",
        "license": "CC-BY-3.0", "license_url": LICENSE_URL["CC-BY-3.0"],
        "date_downloaded": entries.get("blood_set", {}).get("date_downloaded", today),
        "sha256": sha(paths), "local_paths": [os.path.relpath(p, ROOT) for p in sorted(paths)],
        "modifications": "tools/fetch_blood.py: all blood is PWL's splats, upscaled with clean edges, turned to the way "
            "they fly, laid over one another and strewn with their own single drops: a distance field atlas (splats, 4x4), decals "
            "(splats, streaks, runs down walls, pools fattened) and sprites for the air (strands, stars, fine drops), as a grey "
            "shade with alpha (the BloodProfile colour tints them) and a normal map of the liquid's edge. Water, oil and acid: "
            "TobiasM's splat (burst), single drops cut from ExileGL's sheet (4x4, long axis along the velocity), Kenney's white "
            "puffs without their rims (mist, 4x4), overcrafted's splash frames (3x2 flipbook). Windshield: PWL's loose drips (runs) and Leaking 001's streaks cut clean "
            "(the wiper's smear), distance fields too. Streets: the pools and splats again, smears of PWL's long splats and Leaking "
            "001's streaks, tyre tracks from Tire Tracks 001's height map, shreds of Leather Red 02 on splats.",
        "used_in_slots": ["vfx." + e for e in BLOOD_EFFECTS], "approval": "approved", "provenance": "derived",
        "derived_from": [s[0] for s in SOURCES] + ["ph_leather_red_02"],
    }
    manifest["entries"] = list(entries.values())
    json.dump(manifest, open(MANIFEST, "w", encoding="utf-8"), indent=2)
    open(MANIFEST, "a").write("\n")
    slots = json.load(open(SLOTS, encoding="utf-8"))
    for s in slots["slots"]:
        if s["slot_id"] in ["vfx." + e for e in BLOOD_EFFECTS]:
            s["status"] = "real"
            s["path"] = "res://assets/textures/blood/p_%s.png" % ("drops" if s["slot_id"] == "vfx.oil_spray" else "strands")
            s["manifest_ids"] = ["blood_set"]
    json.dump(slots, open(SLOTS, "w", encoding="utf-8"), indent=2)
    open(SLOTS, "a").write("\n")


if __name__ == "__main__":
    main()
