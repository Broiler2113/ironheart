#!/usr/bin/env python3
"""Spec v2.2 Q3 (gore v2) under v2.4: real blood textures only.

Downloads the sourced sets into assets/_source/<id>/ (skipped when already
there) and derives assets/textures/blood/ from them:
  splat_NN, streak_NN, pool_NN   decals: grey shade the BloodProfile colour
                                 multiplies, coverage alpha, and a GL normal
                                 map (_n) of the liquid's meniscus
  p_burst, p_drops (4x4), p_mist (4x4), p_splash (3x2 flipbook),
  p_chunks (4x4), p_shards (4x4) lit particle sprites (+ _n)
  glass_splats (4x4), glass_run, glass_smear   windshield blood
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
BLOOD_EFFECTS = ["blood_puff", "blood_spray", "blood_mist", "gore_chunks", "bone_shards", "wound_ooze",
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
    ("ac_leaking006", "Leaking 006 (decal)", "https://ambientcg.com/view?id=Leaking006", "Lennart Demes (ambientCG)",
        "CC0-1.0", {"https://ambientcg.com/get?file=Leaking006_1K-JPG.zip": "Leaking006_1K-JPG_Opacity.jpg"}),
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

class Sheets:
    def __init__(self) -> None:
        ex = rgba(Image.open(os.path.join(SRC, "oga_blood_exilegl", "blood_0.png")))
        ex[..., 0] /= max(float(ex[..., 0].max()), 1e-3)  # its red is the brush's density
        self.exile = ex
        self.pwl = {i: rgba(Image.open(os.path.join(SRC, "oga_blood_pwl", "bloodsplats_%04d.png" % i)))[..., 3]
            for i in range(1, 8)}

    def clusters(self, count: int, cw: int, ch: int, sigma: float) -> list:
        """ExileGL crops centred on its densest clusters (greedy, spaced)."""
        a = self.exile[..., 3]
        d = blur(a, sigma)
        H, W = a.shape
        out = []
        for _ in range(count * 8):
            if len(out) >= count:
                break
            cy, cx = divmod(int(np.argmax(d)), W)
            d[max(cy - ch // 2, 0):cy + ch // 2, max(cx - cw // 2, 0):cx + cw // 2] = 0.0
            y0 = int(np.clip(cy - ch // 2, 0, H - ch))
            x0 = int(np.clip(cx - cw // 2, 0, W - cw))
            out.append(self.exile[y0:y0 + ch, x0:x0 + cw])
        return out

    def drops(self, count: int, size: int) -> list:
        """Single drops of the ExileGL sheet: its most ellipse-like blobs,
        biggest first, each alone in a cell with its long axis vertical and
        its tail down (the sprite's +Y follows the velocity)."""
        a = self.exile[..., 3]
        m = a > 0.5
        H, W = m.shape
        seen = np.zeros_like(m)
        blobs = []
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
            if 150 <= len(px) <= 4000:
                q = np.array(px, np.float32)
                lam = np.linalg.eigvalsh(np.cov(q.T))
                if len(px) / (4.0 * np.pi * np.sqrt(max(lam[0] * lam[1], 1e-6))) > 0.88:
                    blobs.append((len(px), q, 2.0 * np.sqrt(lam[1])))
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


def decals(sh: Sheets) -> list:
    files = []
    splats = []
    for c in sh.clusters(10, 430, 430, 40.0):
        a = resize(c[..., 3], (N, N)) * vignette((N, N), 0.55, 0.98)
        splats.append((a, 0.78 + 0.22 * resize(c[..., 0], (N, N))))
    for i in (3, 4, 6, 7):
        splats.append((sh.shape(i, N), None))
    thick = blur(sh.exile[..., 3], 30.0)[:N, :N]  # thickness variation for flat shapes
    thick = thick / max(float(thick.max()), 1e-3)
    for k, (a, shade) in enumerate(splats):
        h = meniscus(a, N * 0.006)
        if shade is None:
            shade = 0.8 + 0.12 * (1.0 - h) + 0.08 * (1.0 - thick)
        files += save("splat_%02d" % k, a, shade, h)
    streaks = [(sh.shape(i, N), None) for i in (1, 2, 5)]
    for c in sh.clusters(4, 1000, 330, 60.0):
        a = resize(c[..., 3], (1024, 338)) * vignette((338, 1024), 0.6, 0.99)
        streaks.append((a, 0.78 + 0.22 * resize(c[..., 0], (1024, 338))))
    for k, (a, shade) in enumerate(streaks):
        h = meniscus(a, a.shape[1] * 0.006)
        if shade is None:
            shade = 0.8 + 0.12 * (1.0 - h) + 0.08 * (1.0 - thick)
        files += save("streak_%02d" % k, a, shade, h)
    # Pools: PWL's round splat, and its other splats fattened (blurred, cut).
    pools = [sh.shape(6, N)] + [smooth(0.42, 0.5, blur(sh.shape(i, N), N * 0.03)) for i in (3, 4, 7)]
    for k, a in enumerate(pools):
        h = smooth(0.0, 0.5, blur(a, N * 0.012))
        files += save("pool_%02d" % k, a, 0.78 + 0.14 * (1.0 - h) + 0.08 * (1.0 - thick), h, 90.0)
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
    # Gibs: the flesh and ivory sets cut into ragged chunks and slivers by
    # PWL's splat masks (fattened for chunks, thin spray strands for slivers).
    rng = np.random.default_rng(7)
    for name, mat, masks, fat in (("p_chunks", "flesh_hide", (3, 4, 6, 7), True), ("p_shards", "ivory_enamel", (1, 2, 5, 4), False)):
        alb = rgba(Image.open(os.path.join(MAT, mat + "_albedo.jpg")))[..., :3]
        hgt = rgba(Image.open(os.path.join(MAT, mat + "_height.jpg")))[..., 0]
        cells_c, cells_h = [], []
        for k in range(16):
            m = sh.shape(masks[k % 4], 128)
            m = np.rot90(m, k // 4)
            m = smooth(0.4, 0.5, blur(m, 6.0)) if fat else smooth(0.55, 0.7, blur(m, 1.0))
            y, x = rng.integers(0, alb.shape[0] - 128), rng.integers(0, alb.shape[1] - 128)
            cells_c.append(np.concatenate([alb[y:y + 128, x:x + 128], m[..., None]], -1))
            cells_h.append(meniscus(m, 2.0) * (0.8 + 0.2 * hgt[y:y + 128, x:x + 128]))
        at = atlas(cells_c, (4, 4), (128, 128))
        files += save(name, at[..., 3], None, atlas([h[..., None] for h in cells_h], (4, 4), (128, 128))[..., 0], 40.0, rgb=at[..., :3])
    return files


def glass(sh: Sheets) -> list:
    cells = []
    for c in sh.clusters(10, 430, 430, 40.0):
        cells.append(resize(c[..., 3], (256, 256)) * vignette((256, 256), 0.55, 0.98))
    for i in (3, 4, 5, 6, 7, 1):
        cells.append(sh.shape(i, 256))
    at = atlas([c[..., None] for c in cells], (4, 4), (256, 256))[..., 0]
    g = (np.clip(at, 0, 1) * 255 + 0.5).astype(np.uint8)
    Image.fromarray(g, "L").save(os.path.join(OUT, "glass_splats.png"), optimize=True)
    Image.open(os.path.join(SRC, "ac_leaking006", "Leaking006_1K-JPG_Opacity.jpg")).convert("L").save(
        os.path.join(OUT, "glass_run.png"), optimize=True)
    Image.open(os.path.join(SRC, "ac_leaking001", "Leaking001_1K-JPG_Opacity.jpg")).convert("L").save(
        os.path.join(OUT, "glass_smear.png"), optimize=True)
    return ["glass_splats.png", "glass_run.png", "glass_smear.png"]


def street(sh: Sheets) -> list:
    """Pools, splats, dragged smears, tyre tracks and remains, 512 px each:
    grey shade and alpha like the decals; only flesh has its own colour."""
    def read(name: str) -> np.ndarray:
        return rgba(Image.open(os.path.join(OUT, name + ".png")))

    def grey(alpha: np.ndarray, shade: float = 0.85) -> np.ndarray:
        return np.concatenate([np.full(alpha.shape + (3,), shade, np.float32), np.clip(alpha, 0, 1)[..., None]], -1)

    layers = [read("pool_%02d" % i) for i in range(4)] + [read("splat_%02d" % i) for i in (10, 11, 12, 4)]
    # A smear runs down the sheet: Leaking 001's streaks, thick where they
    # begin, round the band of Leaking 006 the body itself drew.
    streaks = np.asarray(Image.open(os.path.join(SRC, "ac_leaking001", "Leaking001_1K-JPG_Opacity.jpg")).convert("L")).astype(np.float32) / 255
    band = np.asarray(Image.open(os.path.join(SRC, "ac_leaking006", "Leaking006_1K-JPG_Opacity.jpg")).convert("L")).astype(np.float32) / 255
    side = 1.0 - smooth(0.55, 1.0, np.abs(np.linspace(-1, 1, N, dtype=np.float32)))
    ends = np.interp(np.linspace(0, 1, N), [0, 0.05, 0.8, 1], [0, 1, 0.8, 0]).astype(np.float32)[:, None]
    for x in (0, 330, 640):
        a = resize(streaks[:, x:x + 384], (N, N)) * side * 1.5
        a = np.maximum(a, resize(band, (N, N)) * smooth(0.25, 0.8, a + 0.35))
        layers.append(grey(a * ends, 0.8))
    # Two tyres 1.5 m apart on 2 m of road (it repeats): what the tread's
    # lugs pressed down, low in Tire Tracks 001's height map.
    tread = np.asarray(Image.open(os.path.join(SRC, "ac_tiretracks001", "TireTracks001_1K-JPG_Displacement.jpg")).convert("L")).astype(np.float32) / 255
    one = resize(1.0 - smooth(0.3, 0.55, np.rot90(tread)), (68, N // 2))
    one = np.concatenate([one, one]) * (1.0 - smooth(0.7, 1.0, np.abs(np.linspace(-1, 1, 68, dtype=np.float32))))
    a = np.zeros((N, N), np.float32)
    for x in (N // 8, N * 7 // 8):
        a[:, x - 34:x + 34] = one
    layers.append(grey(a, 0.8))
    # Pieces of flesh (the gibs' cells) in spatter.
    cells = np.stack([c for r in np.split(read("p_chunks"), 4, 0) for c in np.split(r, 4, 1)])
    rng = np.random.default_rng(7)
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
    files = decals(sh) + particles(sh) + glass(sh) + street(sh)
    paths = [os.path.join(OUT, f) for f in files]
    entries["blood_set"] = {
        "id": "blood_set", "name": "Blood decals, particle sprites and windshield blood", "type": "texture",
        "source_name": "OpenGameArt.org", "source_url": "https://opengameart.org/content/blood-splatter",
        "author": "ExileGL, PWL, TobiasM, overcrafted, Kenney (OpenGameArt.org); Lennart Demes (ambientCG); Rob Tuytel (Poly Haven)",
        "license": "CC-BY-3.0", "license_url": LICENSE_URL["CC-BY-3.0"],
        "date_downloaded": entries.get("blood_set", {}).get("date_downloaded", today),
        "sha256": sha(paths), "local_paths": [os.path.relpath(p, ROOT) for p in sorted(paths)],
        "modifications": "tools/fetch_blood.py: splats cut around the densest clusters of ExileGL's spatter sheet "
            "and PWL's splats upscaled with clean edges; streaks from PWL's sprays and long bands of the sheet; pools "
            "from PWL's splats fattened; all as a grey shade with alpha (the BloodProfile colour tints them) and a "
            "normal map of the liquid's edge. Sprites: TobiasM's splat (burst), single drops cut from the sheet (4x4, "
            "long axis along the velocity), Kenney's white puffs without their rims (mist, 4x4), "
            "overcrafted's splash frames (3x2 flipbook), flesh (Leather Red 02) and ivory (Ivory 001 A) sets cut by "
            "PWL's masks (gibs). Windshield: sheet and PWL splats (4x4), ambientCG Leaking 006 (runs) and 001 (wiper smear) opacity maps. "
            "Streets: the pools and splats again, smears from Leaking 001 and 006, tyre tracks from Tire Tracks 001's height map, the gibs' flesh on spatter.",
        "used_in_slots": ["vfx." + e for e in BLOOD_EFFECTS], "approval": "approved", "provenance": "derived",
        "derived_from": [s[0] for s in SOURCES] + ["ph_leather_red_02", "ac_ivory001a"],
    }
    manifest["entries"] = list(entries.values())
    json.dump(manifest, open(MANIFEST, "w", encoding="utf-8"), indent=2)
    open(MANIFEST, "a").write("\n")
    slots = json.load(open(SLOTS, encoding="utf-8"))
    for s in slots["slots"]:
        if s["slot_id"] in ["vfx." + e for e in BLOOD_EFFECTS]:
            s["status"] = "real"
            s["path"] = "res://assets/textures/blood/p_drops.png"
            s["manifest_ids"] = ["blood_set"]
    json.dump(slots, open(SLOTS, "w", encoding="utf-8"), indent=2)
    open(SLOTS, "a").write("\n")


if __name__ == "__main__":
    main()
