#!/usr/bin/env python3
"""Spec v2.5 10: the windshield's condition maps, all from photographs
(shaders/cockpit_glass.gdshader reads them). Called by tools/fetch_vfx.py;
run alone it only makes the pictures anew.
  glass_frost.png  2 m of a pane's rim by 1 m inward (it wraps along the rim):
                   red how far the frost must have crept in before it stands
                   there, green its crystals, blue the rime between them.
                   Window frost grows like ferns, so it is Poly Haven's fern:
                   every leaf of a frond a smaller frond, rimed with
                   ambientCG's frozen beads.
  glass_drops.png  1 m, wraps: rain drops (the blood sheets' round drops);
                   red and green their slope, blue when each falls (0..1),
                   alpha how thick they are.
  glass_grime.png  1 m, wraps: red a dusty haze, green thrown specks and
                   streaks, blue what a wiper leaves of it (across: its way),
                   alpha blotches.
  glass_wear.png   1 m, wraps: red stray scratches, green a wiper's
                   scratches (across: its way), blue what acid etched.
"""
import os

import numpy as np
from PIL import Image

from fetch_blood import ROOT, SRC, Sheets, blur, meniscus, resize, rgba, smooth

VFX = os.path.join(ROOT, "assets", "textures", "vfx")
PHOTOS = ["SurfaceImperfections%03d" % i for i in (1, 9, 11, 14, 15, 17, 19)] + ["Scratches%03d" % i for i in (3, 4, 5)] + ["Smear007"]  # ambientCG's


def ac(asset: str, what: str = "Opacity") -> np.ndarray:
    path = os.path.join(SRC, "ac_" + asset.lower(), "%s_1K-JPG_%s.jpg" % (asset, what))
    return rgba(Image.open(path))[..., :3].mean(-1)


def spread(a: np.ndarray, lo: float = 2.0, hi: float = 98.0) -> np.ndarray:
    lo, hi = np.percentile(a, [lo, hi])
    return np.clip((a - lo) / (hi - lo), 0.0, 1.0)


def save(name: str, channels: list) -> str:
    path = os.path.join(VFX, name)
    a = np.clip(np.stack(channels, -1), 0.0, 1.0)
    Image.fromarray((a * 255.0 + 0.5).astype(np.uint8), "RGBA" if len(channels) == 4 else "RGB").save(path, optimize=True)
    return path


def fronds() -> list:
    """The fern's five fronds, each straightened: (length, width) from root to tip."""
    shade = rgba(Image.open(os.path.join(SRC, "ph_fern_02", "textures", "fern_02_arm_1k.jpg")))
    cover = smooth(0.12, 0.3, 1.0 - shade[..., 1])
    cover = np.maximum(cover, smooth(0.05, 0.25, 1.0 - shade[..., 0]))
    out = []
    for x0, x1, y0, y1 in ((80, 245, 105, 975), (320, 465, 15, 785), (520, 690, 18, 512), (515, 660, 515, 992), (725, 850, 105, 920)):
        f = cover[y0:y1, x0:x1]
        xs = np.arange(f.shape[1])
        mid = np.array([(row * xs).sum() / max(row.sum(), 1e-3) if row.sum() > 1.0 else np.nan for row in f])
        good = ~np.isnan(mid)
        ys = np.arange(len(mid))
        line = np.polyval(np.polyfit(ys[good], mid[good], 4), ys)
        half = f.shape[1] // 2
        rows = np.stack([np.interp(np.arange(-half, half) + line[y], xs, f[y], left=0.0, right=0.0) for y in ys])
        out.append(resize(rows[::-1], (64, 512)))  # root first
    return out


def grow(field: np.ndarray, crystal: np.ndarray, frond: np.ndarray, root: tuple, turn: float, long: float, bend: float,
        since: float, slow: float, stem: float) -> None:
    """Lays a frond into the maps: from `root` (px), its stem at `turn` from
    inward, `long` px, bent by `bend` over its length. `since`: how far the
    frost has come when it begins, `slow` how much farther at its tip."""
    H, W = field.shape
    wide = long * (0.17 if long > 250 else 0.13)
    n = int(long + wide) + 2
    y0, x0 = int(root[1]) - n, int(root[0]) - n
    yy, xx = np.mgrid[max(y0, 0):min(int(root[1]) + n, H), x0:int(root[0]) + n]
    if yy.size == 0:
        return
    dx, dy = xx - root[0], yy - root[1]
    c, s = np.cos(turn), np.sin(turn)
    u, v = dy * c + dx * s, dx * c - dy * s  # along the stem, across
    k = bend / long if abs(bend) > 1e-3 else 1e-3 / long
    r = np.hypot(u, 1.0 / k - v)
    along = np.arctan2(u, (1.0 / k - v) * np.sign(k)) / abs(k)
    across = (1.0 / abs(k) - r) * np.sign(k)
    t, w = along / long, across / wide
    inside = (t > 0.0) & (t < 1.0) & (np.abs(w) < 1.0)
    if not inside.any():
        return
    a = frond[np.clip(t * 511, 0, 511).astype(int), np.clip(w * 32 + 32, 0, 63).astype(int)] * inside
    a = np.maximum(a, inside * smooth(stem, 0.0, np.abs(across)) * (1.0 - t))
    at = since + slow * (t + 0.12 * np.abs(w))
    yi, xi = yy, xx % W
    here = a > 0.35
    old = field[yi, xi]
    first = here & (at < old)
    field[yi, xi] = np.where(first, at, old)
    # What stood there first covers what comes later: one sees each frond's own rim and rib.
    lit = smooth(0.35, 0.9, a) * (0.45 + 0.55 * np.clip(1.0 - np.abs(w), 0.0, 1.0) ** 1.5) * (0.75 + 0.25 * smooth(-1.0, 1.0, w))
    crystal[yi, xi] = np.where(first, lit, crystal[yi, xi])


def frost() -> str:
    W, H = 2048, 1024  # 2 m by 1 m
    rng = np.random.default_rng(11)
    fern = fronds()
    field = np.full((H, W), 9.0, np.float32)
    crystal = np.zeros((H, W), np.float32)
    for i in range(34):
        long = float(rng.uniform(260, 620) if i % 3 else rng.uniform(620, 900))
        root = (float(rng.uniform(0, W)), float(rng.uniform(-50, 10)))
        turn = float(rng.normal(0.0, 0.5))
        bend = float(rng.uniform(-1.1, 1.1))
        since = float(rng.uniform(0.0, 0.16))
        slow = long / 1000.0 * float(rng.uniform(0.9, 1.15))
        grow(field, crystal, fern[int(rng.integers(5))], root, turn, long, bend, since, slow, 2.2)
        # Its leaves are fronds too.
        leaves = int(long / 34)
        for j in range(3, leaves):
            t = j / leaves
            a = turn + bend * t
            # Along the arc.
            k = bend / long if abs(bend) > 1e-3 else 1e-3 / long
            u, v = np.sin(k * t * long) / k, (1.0 - np.cos(k * t * long)) / k
            at = (root[0] + u * np.sin(turn) + v * np.cos(turn), root[1] + u * np.cos(turn) - v * np.sin(turn))
            for side in (-1, 1):
                size = long * 0.34 * (1.0 - t) ** 0.8 * float(rng.uniform(0.7, 1.1))
                if size > 14.0 and rng.random() < 0.94:
                    grow(field, crystal, fern[int(rng.integers(5))], at, a + side * float(rng.normal(1.0, 0.07)), size,
                        -side * float(rng.uniform(0.2, 0.6)), since + slow * t, slow * size / long * 1.3, 1.1)
    rime = spread(np.tile(ac("SurfaceImperfections019"), (1, 2)))
    ice = spread(np.tile(ac("SurfaceImperfections017"), (1, 2)))
    crystal = np.clip(crystal * (0.7 + 0.5 * rime), 0.0, 1.0)
    return save("glass_frost.png", [np.clip(field, 0.0, 1.0), crystal, 0.5 * rime + 0.5 * ice])


def drops(sh: Sheets) -> str:
    n = 1024
    rng = np.random.default_rng(7)
    shapes = [d[..., 1] for d in sh.drops(24, 64)]
    high = np.zeros((n, n), np.float32)
    phase = np.zeros((n, n), np.float32)
    taken = np.zeros((n, n), np.float32)
    placed = 0
    for many, lo, hi in ((90, 26, 54), (420, 13, 26), (2600, 6, 13)):
        for _ in range(many * 4):
            s = int(rng.integers(lo, hi))
            y, x = int(rng.integers(n)), int(rng.integers(n))
            box = np.ix_((np.arange(s + 4) + y - 2) % n, (np.arange(s + 4) + x - 2) % n)
            if taken[box].max() > 0.0:
                continue
            d = shapes[int(rng.integers(len(shapes)))]
            if rng.random() < 0.5:
                d = d[:, ::-1]
            if s > 18 and rng.random() < 0.6:  # two that have run together
                o = shapes[int(rng.integers(len(shapes)))]
                k = int(rng.integers(14, 30))
                d = np.pad(d, ((0, k), (0, k // 2)))
                d[-o.shape[0]:, -o.shape[1]:] = np.maximum(d[-o.shape[0]:, -o.shape[1]:], o)
                d = smooth(0.25, 0.6, blur(d, 3.0))
            # Upright drops, a little squat, as they sit on a pane.
            d = resize(np.pad(d, 6), (s, s))
            d = smooth(0.25, 0.75, d)
            dome = meniscus(d, max(s * 0.13, 0.8)) * s / 46.0
            box = np.ix_((np.arange(s) + y) % n, (np.arange(s) + x) % n)
            high[box] = np.maximum(high[box], dome)
            phase[box] = np.where(d > 0.02, rng.random(), phase[box])
            taken[box] = np.maximum(taken[box], d > 0.02)
            many -= 1
            placed += 1
            if many == 0:
                break
    # The slope of each: steep at its rim, flat on top, whatever its size.
    wrap = np.pad(high, 2, mode="wrap")
    gy, gx = np.gradient(wrap)
    gx, gy = gx[2:-2, 2:-2] * 7.0, gy[2:-2, 2:-2] * 7.0
    l = np.maximum(np.hypot(gx, gy), 1.0)
    return save("glass_drops.png", [0.5 - 0.5 * gx / l, 0.5 - 0.5 * gy / l, phase, smooth(0.0, 0.35, high)])


def grime() -> str:
    haze = spread(0.6 * spread(ac("SurfaceImperfections014")) + 0.4 * spread(ac("SurfaceImperfections015")))
    specks = spread(ac("SurfaceImperfections009"), 40.0, 99.5)
    strokes = spread(ac("Smear007"), 3.0, 99.0)
    blots = spread(ac("SurfaceImperfections001"), 5.0, 99.5)
    return save("glass_grime.png", [haze, specks, strokes, blots])


def wear() -> str:
    stray = spread(ac("Scratches003"), 50.0, 99.8)
    ways = spread(np.maximum(ac("Scratches004"), ac("Scratches005")), 50.0, 99.8)
    etched = spread(ac("SurfaceImperfections011"), 20.0, 99.5)
    return save("glass_wear.png", [stray, ways, etched])


def maps(sh: Sheets) -> list:
    return [frost(), drops(sh), grime(), wear()]


if __name__ == "__main__":
    print(maps(Sheets()))
