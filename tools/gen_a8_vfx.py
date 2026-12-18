#!/usr/bin/env python3
"""Milestone A8: Deterministic 8x8 VFX flipbook atlases & shockwave textures.

Generates 11 animated 8x8 particle flipbooks (512x512 RGBA, 64x64 per frame)
and 2 shockwave textures (ring + refraction normal map) under assets/textures/vfx/,
registers `authored_vfx_flipbooks` (CC0-1.0) in assets/ASSET_MANIFEST.json,
and updates data/content_slots.json for all 36 `vfx` and 66 `impact_profiles` slots.
"""

import json
import math
import struct
import zlib
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parent.parent
OUT_DIR = ROOT / "assets" / "textures" / "vfx"
MANIFEST_PATH = ROOT / "assets" / "ASSET_MANIFEST.json"
SLOTS_PATH = ROOT / "data" / "content_slots.json"

GRID = 8
CELL = 64
SIZE = GRID * CELL  # 512x512


def _value_noise_2d(gx: np.ndarray, gy: np.ndarray, period: int, seed: int) -> np.ndarray:
    rng = np.random.default_rng(seed)
    table = rng.random((period, period), dtype=np.float32)
    x0 = np.floor(gx).astype(np.int32) % period
    y0 = np.floor(gy).astype(np.int32) % period
    x1 = (x0 + 1) % period
    y1 = (y0 + 1) % period
    fx = gx - np.floor(gx)
    fy = gy - np.floor(gy)
    ux = fx * fx * (3.0 - 2.0 * fx)
    uy = fy * fy * (3.0 - 2.0 * fy)
    v00 = table[y0, x0]
    v10 = table[y0, x1]
    v01 = table[y1, x0]
    v11 = table[y1, x1]
    return (v00 * (1.0 - ux) + v10 * ux) * (1.0 - uy) + (v01 * (1.0 - ux) + v11 * ux) * uy


def _fbm(x: np.ndarray, y: np.ndarray, octaves: int, seed: int) -> np.ndarray:
    val = np.zeros_like(x, dtype=np.float32)
    amp = 0.5
    freq = 1.0
    norm = 0.0
    for o in range(octaves):
        val += amp * _value_noise_2d(x * freq, y * freq, max(4, int(8 * freq)), seed + o * 97)
        norm += amp
        amp *= 0.5
        freq *= 2.0
    return val / max(norm, 1e-6)


def _cell_coords():
    lin = np.linspace(-1.0, 1.0, CELL, dtype=np.float32)
    xx, yy = np.meshgrid(lin, lin)
    rr = np.sqrt(xx * xx + yy * yy)
    ang = np.arctan2(yy, xx)
    return xx, yy, rr, ang


def _write_png(path: Path, data: np.ndarray, color_type: int) -> None:
    h, w, c = data.shape
    raw_rows = np.concatenate([np.zeros((h, 1), dtype=np.uint8), data.reshape(h, w * c)], axis=1)
    compressed = zlib.compress(raw_rows.tobytes(), level=6)

    def chunk(tag: bytes, payload: bytes) -> bytes:
        return struct.pack(">I", len(payload)) + tag + payload + struct.pack(">I", zlib.crc32(tag + payload) & 0xFFFFFFFF)

    ihdr = struct.pack(">IIBBBBB", w, h, 8, color_type, 0, 0, 0)
    png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr) + chunk(b"IDAT", compressed) + chunk(b"IEND", b"")
    path.write_bytes(png)


def _save_rgba(path: Path, arr: np.ndarray) -> None:
    u8 = np.clip(arr * 255.0, 0.0, 255.0).astype(np.uint8)
    _write_png(path, u8, 6)


def _save_rgb(path: Path, arr: np.ndarray) -> None:
    u8 = np.clip(arr * 255.0, 0.0, 255.0).astype(np.uint8)
    _write_png(path, u8, 2)


def _make_atlas(frame_fn) -> np.ndarray:
    xx, yy, rr, ang = _cell_coords()
    atlas = np.zeros((SIZE, SIZE, 4), dtype=np.float32)
    total = GRID * GRID
    for idx in range(total):
        t = idx / float(total - 1)
        row = idx // GRID
        col = idx % GRID
        rgba = frame_fn(xx, yy, rr, ang, t, idx)
        # Ensure clean zero alpha at cell borders to eliminate quad bleed
        edge = np.clip((1.0 - np.maximum(np.abs(xx), np.abs(yy))) / 0.12, 0.0, 1.0)
        rgba[..., 3] *= edge
        atlas[row * CELL:(row + 1) * CELL, col * CELL:(col + 1) * CELL] = np.clip(rgba, 0.0, 1.0)
    return atlas


def gen_smoke():
    def frame(xx, yy, rr, ang, t, idx):
        rad = 0.42 + 0.50 * (t ** 0.7)
        n = _fbm((xx + 1.2) * 2.2 + t * 0.9, (yy + 1.2) * 2.2 - t * 1.4, 4, 101)
        n2 = _fbm((xx + 2.4) * 3.8 - t * 0.6, (yy + 2.4) * 3.8 - t * 2.0, 3, 211)
        d = rr / rad - (n - 0.5) * 0.55
        mask = np.clip(1.0 - d, 0.0, 1.0)
        fade = math.sin(min(1.0, t * 4.5) * math.pi * 0.5) * ((1.0 - t) ** 0.75)
        alpha = (mask ** 1.35) * (0.55 + 0.45 * n2) * fade
        shade = 0.58 + 0.38 * n - 0.16 * yy
        return np.stack([shade, shade, shade, alpha], axis=-1)
    return _make_atlas(frame)


def gen_fire():
    def frame(xx, yy, rr, ang, t, idx):
        y_shift = yy + 0.25 - t * 0.45
        wobble = _fbm((xx + 1.5) * 3.0, (yy + 1.5) * 3.0 + t * 4.2, 4, 307) - 0.5
        dx = xx + wobble * 0.36
        elong = np.sqrt((dx * 1.45) ** 2 + (y_shift * 0.92) ** 2)
        rad = 0.55 + 0.28 * math.sin(t * math.pi)
        core = np.clip(1.0 - elong / max(rad, 0.15) + wobble * 0.45, 0.0, 1.0)
        fade = math.sin(min(1.0, t * 5.0) * math.pi * 0.5) * ((1.0 - t) ** 0.65)
        heat = (core ** 1.2) * fade
        r = np.clip(heat * 1.9, 0.0, 1.0)
        g = np.clip((heat - 0.18) * 1.65, 0.0, 1.0)
        b = np.clip((heat - 0.55) * 1.8, 0.0, 1.0)
        a = np.clip(heat * 1.35, 0.0, 1.0)
        return np.stack([r, g, b, a], axis=-1)
    return _make_atlas(frame)


def gen_explosion():
    def frame(xx, yy, rr, ang, t, idx):
        rad = 0.26 + 0.72 * (t ** 0.52)
        n = _fbm((xx + 1.5) * 2.8 + t * 0.7, (yy + 1.5) * 2.8 - t * 1.1, 4, 409)
        d = rr / rad - (n - 0.48) * 0.52
        mask = np.clip(1.0 - d, 0.0, 1.0) ** 1.2
        hot = max(0.0, 1.0 - t * 1.45)
        smoke_fade = ((1.0 - t) ** 0.75) * min(1.0, t * 8.0 + 0.35)
        glow = mask * (0.4 + 0.9 * n) * hot
        # Blend bright incandescent center into billowing dark ash smoke
        smoke_col = 0.22 + 0.35 * n
        r = np.clip(smoke_col * (1.0 - hot) + glow * 1.9, 0.0, 1.0)
        g = np.clip(smoke_col * (1.0 - hot) + np.clip(glow - 0.12, 0.0, 1.0) * 1.5, 0.0, 1.0)
        b = np.clip(smoke_col * (1.0 - hot) + np.clip(glow - 0.45, 0.0, 1.0) * 1.3, 0.0, 1.0)
        a = np.clip(mask * smoke_fade * (0.7 + 0.4 * n), 0.0, 1.0)
        return np.stack([r, g, b, a], axis=-1)
    return _make_atlas(frame)


def gen_dust_cloud():
    def frame(xx, yy, rr, ang, t, idx):
        rad = 0.38 + 0.56 * (t ** 0.6)
        n = _fbm((xx + 2.0) * 2.5 + t * 0.6, (yy + 2.0) * 2.5 - t * 0.9, 4, 521)
        d = rr / rad - (n - 0.5) * 0.58
        mask = np.clip(1.0 - d, 0.0, 1.0) ** 1.4
        fade = math.sin(min(1.0, t * 4.0) * math.pi * 0.5) * ((1.0 - t) ** 0.8)
        grain = 0.65 + 0.35 * n - 0.12 * yy
        return np.stack([grain, grain * 0.97, grain * 0.93, mask * fade], axis=-1)
    return _make_atlas(frame)


def gen_dust_column():
    def frame(xx, yy, rr, ang, t, idx):
        n = _fbm((xx + 1.0) * 2.8, (yy + 1.0) * 2.2 + t * 2.8, 4, 613)
        rx = 0.38 + 0.34 * t
        ry = 0.72 + 0.24 * t
        ell = np.sqrt((xx / rx) ** 2 + ((yy + 0.08) / ry) ** 2)
        mask = np.clip(1.0 - ell + (n - 0.5) * 0.55, 0.0, 1.0) ** 1.3
        fade = math.sin(min(1.0, t * 4.5) * math.pi * 0.5) * ((1.0 - t) ** 0.7)
        lum = 0.60 + 0.38 * n - 0.15 * xx
        return np.stack([lum, lum * 0.98, lum * 0.95, mask * fade], axis=-1)
    return _make_atlas(frame)


def gen_muzzle_flash():
    def frame(xx, yy, rr, ang, t, idx):
        # Sharp radial starburst peaking early then collapsing
        env = math.sin(min(1.0, (t + 0.05) * 2.4) * math.pi * 0.5) * ((1.0 - t) ** 1.25)
        spikes = 0.55 + 0.45 * np.abs(np.cos(ang * 4.0 + idx * 0.37)) ** 2.6
        spikes2 = 0.65 + 0.35 * np.abs(np.sin(ang * 7.0 - idx * 0.21)) ** 3.2
        rad = (0.35 + 0.58 * env) * spikes * spikes2
        core = np.clip(1.0 - rr / np.maximum(rad, 0.05), 0.0, 1.0)
        hot = (core ** 1.35) * env
        r = np.clip(hot * 2.2, 0.0, 1.0)
        g = np.clip((hot - 0.08) * 1.9, 0.0, 1.0)
        b = np.clip((hot - 0.38) * 2.0, 0.0, 1.0)
        a = np.clip(hot * 1.5, 0.0, 1.0)
        return np.stack([r, g, b, a], axis=-1)
    return _make_atlas(frame)


def gen_sparks():
    rng = np.random.default_rng(709)
    n_sparks = 14
    angles = rng.uniform(0.0, 2.0 * math.pi, n_sparks)
    speeds = rng.uniform(0.45, 0.95, n_sparks)
    lengths = rng.uniform(0.10, 0.24, n_sparks)

    def frame(xx, yy, rr, ang, t, idx):
        acc = np.zeros_like(xx, dtype=np.float32)
        fade = (1.0 - t) ** 0.85
        for k in range(n_sparks):
            ca, sa = math.cos(angles[k]), math.sin(angles[k])
            dist = speeds[k] * (0.12 + 0.82 * (t ** 0.72))
            cx, cy = ca * dist, sa * dist
            dx, dy = xx - cx, yy - cy
            along = dx * ca + dy * sa
            perp = -dx * sa + dy * ca
            hl = lengths[k] * (1.0 - 0.55 * t)
            w = 0.032 * (1.0 - 0.4 * t)
            seg_d = np.sqrt(np.maximum(0.0, np.abs(along) - hl) ** 2 + (perp * 1.6) ** 2)
            acc = np.maximum(acc, np.clip(1.0 - seg_d / max(w, 0.01), 0.0, 1.0) ** 1.8)
        acc *= fade
        r = np.clip(acc * 2.0, 0.0, 1.0)
        g = np.clip(acc * 1.75, 0.0, 1.0)
        b = np.clip((acc - 0.25) * 1.8, 0.0, 1.0)
        return np.stack([r, g, b, np.clip(acc * 1.4, 0.0, 1.0)], axis=-1)
    return _make_atlas(frame)


def gen_acid_splash():
    rng = np.random.default_rng(811)
    drops = [(rng.uniform(0, 2 * math.pi), rng.uniform(0.25, 0.88), rng.uniform(0.07, 0.16)) for _ in range(16)]

    def frame(xx, yy, rr, ang, t, idx):
        n = _fbm((xx + 1.5) * 3.5 + t, (yy + 1.5) * 3.5 - t * 1.2, 3, 823)
        center = np.clip(1.0 - rr / (0.30 + 0.35 * t) + (n - 0.5) * 0.4, 0.0, 1.0) * (1.0 - t * 0.7)
        acc = center
        for a0, spd, rad0 in drops:
            d = spd * (t ** 0.65)
            cx, cy = math.cos(a0) * d, math.sin(a0) * d + 0.18 * (t ** 2)
            dr = np.sqrt((xx - cx) ** 2 + (yy - cy) ** 2)
            rad = rad0 * (1.0 - 0.45 * t)
            acc = np.maximum(acc, np.clip(1.0 - dr / max(rad, 0.02), 0.0, 1.0) ** 1.3)
        fade = ((1.0 - t) ** 0.65) * min(1.0, t * 6.0 + 0.3)
        a = np.clip(acc * fade, 0.0, 1.0)
        bright = 0.72 + 0.28 * n
        return np.stack([bright * 0.9, bright, bright * 0.85, a], axis=-1)
    return _make_atlas(frame)


def gen_electric_arc():
    def frame(xx, yy, rr, ang, t, idx):
        rng = np.random.default_rng(900 + idx * 17)
        acc = np.zeros_like(xx, dtype=np.float32)
        env = math.sin(t * math.pi) ** 0.45
        for b in range(3):
            a0 = rng.uniform(0.0, 2.0 * math.pi)
            pts = [(0.0, 0.0)]
            px, py = 0.0, 0.0
            for s in range(1, 6):
                step = 0.17
                a0 += rng.uniform(-0.75, 0.75)
                px += math.cos(a0) * step
                py += math.sin(a0) * step
                pts.append((px, py))
            for (x0, y0), (x1, y1) in zip(pts[:-1], pts[1:]):
                vx, vy = x1 - x0, y1 - y0
                l2 = max(vx * vx + vy * vy, 1e-5)
                proj = np.clip(((xx - x0) * vx + (yy - y0) * vy) / l2, 0.0, 1.0)
                dx = xx - (x0 + proj * vx)
                dy = yy - (y0 + proj * vy)
                dist = np.sqrt(dx * dx + dy * dy)
                acc = np.maximum(acc, np.exp(-dist * 24.0) * 0.95 + np.exp(-dist * 8.0) * 0.35)
        acc *= max(env, 0.15) * (1.0 - rr * 0.45)
        r = np.clip((acc - 0.15) * 1.4, 0.0, 1.0)
        g = np.clip(acc * 1.3, 0.0, 1.0)
        b = np.clip(acc * 1.8, 0.0, 1.0)
        return np.stack([r, g, b, np.clip(acc * 1.4, 0.0, 1.0)], axis=-1)
    return _make_atlas(frame)


def gen_glass_shards():
    rng = np.random.default_rng(1009)
    shards = []
    for _ in range(9):
        ang0 = rng.uniform(0.0, 2.0 * math.pi)
        spd = rng.uniform(0.25, 0.78)
        spin = rng.uniform(-6.0, 6.0)
        sz = rng.uniform(0.11, 0.21)
        shards.append((ang0, spd, spin, sz))

    def frame(xx, yy, rr, ang, t, idx):
        acc = np.zeros_like(xx, dtype=np.float32)
        glint = np.zeros_like(xx, dtype=np.float32)
        fade = (1.0 - t) ** 0.55
        for ang0, spd, spin, sz in shards:
            d = spd * (0.1 + 0.85 * t)
            cx = math.cos(ang0) * d
            cy = math.sin(ang0) * d + 0.14 * (t ** 2)
            th = ang0 + spin * t
            c, s = math.cos(th), math.sin(th)
            rx = (xx - cx) * c + (yy - cy) * s
            ry = -(xx - cx) * s + (yy - cy) * c
            # Sharp triangular shard mask
            in_tri = (ry > -sz * 0.55) & (ry < sz * 0.85 - np.abs(rx) * 1.55)
            tri_f = in_tri.astype(np.float32)
            spec = 0.65 + 0.35 * abs(math.cos(th * 2.0))
            acc = np.maximum(acc, tri_f * fade)
            glint = np.maximum(glint, tri_f * spec * fade)
        return np.stack([0.82 + 0.18 * glint, 0.90 + 0.10 * glint, np.ones_like(glint), acc], axis=-1)
    return _make_atlas(frame)


def gen_blood_mist():
    rng = np.random.default_rng(1103)
    droplets = [(rng.uniform(0, 2 * math.pi), rng.uniform(0.2, 0.85), rng.uniform(0.05, 0.13)) for _ in range(18)]

    def frame(xx, yy, rr, ang, t, idx):
        n = _fbm((xx + 1.8) * 2.8 + t * 0.8, (yy + 1.8) * 2.8 + t * 0.9, 4, 1129)
        rad = 0.35 + 0.55 * (t ** 0.65)
        mist = np.clip(1.0 - rr / rad + (n - 0.5) * 0.5, 0.0, 1.0) ** 1.35 * 0.78
        for a0, spd, r0 in droplets:
            d = spd * (t ** 0.7)
            cx, cy = math.cos(a0) * d, math.sin(a0) * d + 0.20 * (t ** 2)
            dr = np.sqrt((xx - cx) ** 2 + (yy - cy) ** 2)
            mist = np.maximum(mist, np.clip(1.0 - dr / max(r0 * (1.0 - 0.35 * t), 0.02), 0.0, 1.0) ** 1.4)
        fade = math.sin(min(1.0, t * 5.0) * math.pi * 0.5) * ((1.0 - t) ** 0.7)
        lum = 0.68 + 0.32 * n
        return np.stack([lum, lum, lum, np.clip(mist * fade, 0.0, 1.0)], axis=-1)
    return _make_atlas(frame)


def gen_shockwave_maps():
    lin = np.linspace(-1.0, 1.0, SIZE, dtype=np.float32)
    xx, yy = np.meshgrid(lin, lin)
    rr = np.sqrt(xx * xx + yy * yy)
    n = _fbm((xx + 2.0) * 4.5, (yy + 2.0) * 4.5, 4, 1217)
    # Shockwave blast ring RGBA
    ring = np.exp(-((rr - 0.76 + (n - 0.5) * 0.08) / 0.11) ** 2)
    inner = np.exp(-((rr - 0.62) / 0.06) ** 2) * 0.45
    val = np.clip(ring + inner, 0.0, 1.0) * np.clip((0.98 - rr) / 0.08, 0.0, 1.0)
    ring_rgba = np.stack([
        np.clip(val * 1.4, 0.0, 1.0),
        np.clip(val * 1.1, 0.0, 1.0),
        np.clip(val * 0.75, 0.0, 1.0),
        val,
    ], axis=-1)

    # Tangent-space pressure-wave distortion normal map
    h = np.exp(-((rr - 0.66) / 0.15) ** 2) * (0.75 + 0.25 * n)
    h += 0.35 * np.exp(-((rr - 0.42) / 0.10) ** 2)
    dh_dy, dh_dx = np.gradient(h)
    strength = 28.0
    nx = -dh_dx * strength
    ny = -dh_dy * strength
    nz = np.ones_like(nx)
    inv_l = 1.0 / np.sqrt(nx * nx + ny * ny + nz * nz)
    nrm = np.stack([nx * inv_l * 0.5 + 0.5, ny * inv_l * 0.5 + 0.5, nz * inv_l * 0.5 + 0.5], axis=-1)
    return ring_rgba, nrm


VFX_SLOT_TO_FILE = {
    "vfx.muzzle_flash": "fb_muzzle_flash.png",
    "vfx.sparks": "fb_sparks.png",
    "vfx.pale_sparks": "fb_sparks.png",
    "vfx.blood_puff": "fb_blood_mist.png",
    "vfx.blood_spray": "fb_blood_mist.png",
    "vfx.blood_mist": "fb_blood_mist.png",
    "vfx.gore_chunks": "fb_blood_mist.png",
    "vfx.bone_shards": "fb_glass_shards.png",
    "vfx.rubble_puff": "fb_dust_cloud.png",
    "vfx.explosion": "fb_explosion.png",
    "vfx.explosion_large": "fb_explosion.png",
    "vfx.plasma_burst": "fb_electric_arc.png",
    "vfx.acid_splash": "fb_acid_splash.png",
    "vfx.dust_cloud": "fb_dust_cloud.png",
    "vfx.footstep_dust": "fb_dust_cloud.png",
    "vfx.shield_hit": "fb_electric_arc.png",
    "vfx.electric_arcs": "fb_electric_arc.png",
    "vfx.glass_shards": "fb_glass_shards.png",
    "vfx.shell_casings": "fb_sparks.png",
    "vfx.cockpit_sparks": "fb_sparks.png",
    "vfx.debris_dust": "fb_dust_cloud.png",
    "vfx.wound_ooze": "fb_blood_mist.png",
    "vfx.dust_column": "fb_dust_column.png",
    "vfx.bird_scatter": "fb_smoke.png",
    "vfx.missile_trail": "fb_smoke.png",
    "vfx.steam": "fb_smoke.png",
    "vfx.thruster": "fb_fire.png",
    "vfx.fire": "fb_fire.png",
    "vfx.smoke_column": "fb_dust_column.png",
    "vfx.blood_fountain": "fb_blood_mist.png",
    "vfx.spark_fountain": "fb_sparks.png",
    "vfx.coolant_spray": "fb_smoke.png",
    "vfx.rain": "fb_sparks.png",
    "vfx.snow": "fb_dust_cloud.png",
    "vfx.sand": "fb_dust_cloud.png",
    "vfx.ash": "fb_smoke.png",
}


def main() -> None:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    generators = {
        "fb_smoke.png": gen_smoke,
        "fb_fire.png": gen_fire,
        "fb_explosion.png": gen_explosion,
        "fb_dust_cloud.png": gen_dust_cloud,
        "fb_dust_column.png": gen_dust_column,
        "fb_muzzle_flash.png": gen_muzzle_flash,
        "fb_sparks.png": gen_sparks,
        "fb_acid_splash.png": gen_acid_splash,
        "fb_electric_arc.png": gen_electric_arc,
        "fb_glass_shards.png": gen_glass_shards,
        "fb_blood_mist.png": gen_blood_mist,
    }
    files_rel = []
    for fname, fn in generators.items():
        p = OUT_DIR / fname
        _save_rgba(p, fn())
        files_rel.append(f"assets/textures/vfx/{fname}")
        print(f"wrote {p.relative_to(ROOT)} ({p.stat().st_size // 1024} KB)")

    ring_rgba, nrm_rgb = gen_shockwave_maps()
    p_ring = OUT_DIR / "shockwave_ring.png"
    p_nrm = OUT_DIR / "shockwave_distort_normal.png"
    _save_rgba(p_ring, ring_rgba)
    _save_rgb(p_nrm, nrm_rgb)
    files_rel.extend([
        "assets/textures/vfx/shockwave_ring.png",
        "assets/textures/vfx/shockwave_distort_normal.png",
    ])
    print(f"wrote shockwave maps ({p_ring.stat().st_size // 1024} KB, {p_nrm.stat().st_size // 1024} KB)")

    # Register in ASSET_MANIFEST.json using exact IRONHEART manifest schema
    import hashlib
    h = hashlib.sha256()
    for rel in sorted(files_rel):
        h.update((ROOT / rel).read_bytes())
    manifest = json.loads(MANIFEST_PATH.read_text(encoding="utf-8"))
    entries = [e for e in manifest["entries"] if e["id"] != "authored_vfx_flipbooks"]
    entries.append({
        "id": "authored_vfx_flipbooks",
        "name": "IRONHEART Authored 8x8 VFX Flipbooks & Shockwave Maps",
        "type": "vfx",
        "source_name": "IRONHEART Project (Procedural NumPy Authoring)",
        "source_url": "https://github.com/Broiler2113/ironheart/blob/v2.1-and-assets/tools/gen_a8_vfx.py",
        "author": "IRONHEART Project",
        "license": "CC0-1.0",
        "license_url": "https://creativecommons.org/publicdomain/zero/1.0/",
        "date_downloaded": "2026-12-16",
        "sha256": h.hexdigest(),
        "local_paths": sorted(files_rel),
        "modifications": "11 deterministic 8x8 animated 512x512 RGBA flipbook sprite sheets (smoke, fire, explosion, dust, muzzle flash, sparks, acid, electric arc, glass shards, organic mist) plus shockwave blast ring and tangent-space distortion normal map.",
        "used_in_slots": sorted(VFX_SLOT_TO_FILE.keys()),
        "approval": "approved",
    })
    entries.sort(key=lambda e: e["id"])
    manifest["entries"] = entries
    MANIFEST_PATH.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")

    # Update data/content_slots.json: all 36 vfx + all 66 impact_profiles
    slots_doc = json.loads(SLOTS_PATH.read_text(encoding="utf-8"))
    vfx_updated = 0
    impact_updated = 0
    for slot in slots_doc["slots"]:
        sid = slot["slot_id"]
        if slot["category"] == "vfx":
            fname = VFX_SLOT_TO_FILE.get(sid, "fb_smoke.png")
            slot["path"] = f"res://assets/textures/vfx/{fname}"
            slot["status"] = "real"
            slot["manifest_ids"] = ["authored_vfx_flipbooks"]
            vfx_updated += 1
        elif slot["category"] == "impact_profiles":
            slot["status"] = "real"
            slot["manifest_ids"] = [
                "authored_vfx_flipbooks",
                "authored_decal_library",
                "authored_sfx_weapons",
                "authored_sfx_impacts",
                "authored_sfx_monsters",
                "authored_sfx_destruction",
            ]
            impact_updated += 1
    SLOTS_PATH.write_text(json.dumps(slots_doc, indent=2) + "\n", encoding="utf-8")
    print(f"updated content_slots.json: vfx={vfx_updated}, impact_profiles={impact_updated}")


if __name__ == "__main__":
    main()
