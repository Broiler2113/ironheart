#!/usr/bin/env python3
"""Spec v2.4 R3: real VFX sprites, windshield maps, decals and detail maps.

Downloads the sourced sets into assets/_source/<id>/ (skipped when already
there) and derives from them:
  assets/textures/vfx/fb_*.png        particle flipbooks and atlases, fb_soft (the soft dot)
                                      (EffectLibrary.FLIPBOOKS has their grids)
  shockwave_ring, shockwave_distort_normal
  glass_cracks (2x1 atlas), glass_scratches, glass_frost_mask, glass_rain_normal
  assets/textures/decals/decal_{scorch,bullet_hole,acid_burn,crater,crack}.png
  assets/textures/materials/detail_{concrete,metal}_normal, glass_grime_{normal,orm}
Then swaps the generated manifest entries for the sources and the derived
`vfx_texture_set`, and rebinds their slots. Run from the repo root, then
tools/gen_credits.py and tools/asset_policy.py --write.
"""
import datetime
import json
import os

import numpy as np
from PIL import Image

from fetch_blood import (LICENSE_URL, MANIFEST, OGA, ROOT, SLOTS, SRC, Sheets, atlas, blur, fetch, meniscus,
    normal_map, resize, rgba, sha, smooth, vignette)

VFX = os.path.join(ROOT, "assets", "textures", "vfx")
DEC = os.path.join(ROOT, "assets", "textures", "decals")
MAT = os.path.join(ROOT, "assets", "textures", "materials")
KP = OGA + "kenney_particlePack.zip#"


def ac(asset: str, maps: list) -> dict:
    return {"https://ambientcg.com/get?file=%s_1K-JPG.zip#%s" % (asset, m): "%s_1K-JPG_%s.jpg" % (asset, m) for m in maps}


SOURCES = [
    ("oga_kenney_particle_pack", "Particle Pack", "https://opengameart.org/content/particle-pack-80-sprites", "Kenney",
        "CC0-1.0", {KP + n: n for n in ["License.txt", "circle_03.png", "circle_05.png"] + ["%s_%02d.png" % (k, i) for k, n in
            (("smoke", 10), ("trace", 7), ("spark", 7), ("star", 4), ("dirt", 3), ("scorch", 3), ("muzzle", 5))
            for i in range(1, n + 1)]}),
    ("oga_more_explosions", "More explosions", "https://opengameart.org/content/more-explosions", "StumpyStrust",
        "CC0-1.0", {OGA + "exports_0.zip#test4.png": "test4.png"}),
    ("oga_smoke_sheet", "Smoke sprite sheet", "https://opengameart.org/content/smoke-sprite-sheet", "ohyhei",
        "CC0-1.0", {OGA + "smoke_sheet.png": "smoke_sheet.png"}),
    ("oga_fire_sheet", "Animated flame fire sprite sheet", "https://opengameart.org/content/animated-flame-fire-sprite-sheet",
        "highwizard", "CC0-1.0", {OGA + "firesheet5x5.png": "firesheet5x5.png"}),
    ("oga_broken_glass", "Broken glass: batch of 7 seamless textures with normal maps",
        "https://opengameart.org/content/broken-glass-batch-of-7-seamless-textures-with-normalmaps", "Keith333",
        "CC-BY-3.0", {OGA + n: n for n in ("RadialCracks_S.jpg", "RadialCracksB_S.jpg")}),
    ("ac_surfaceimperfections013", "Surface Imperfections 013", "https://ambientcg.com/view?id=SurfaceImperfections013",
        "Lennart Demes (ambientCG)", "CC0-1.0", ac("SurfaceImperfections013", ["Opacity"])),
    ("ac_surfaceimperfections003", "Surface Imperfections 003", "https://ambientcg.com/view?id=SurfaceImperfections003",
        "Lennart Demes (ambientCG)", "CC0-1.0", ac("SurfaceImperfections003", ["Opacity", "NormalGL"])),
    ("ac_ice002", "Ice 002", "https://ambientcg.com/view?id=Ice002", "Lennart Demes (ambientCG)", "CC0-1.0",
        ac("Ice002", ["Color", "NormalGL"])),
    ("ac_asphaltdamageset002", "Asphalt Damage Set 002", "https://ambientcg.com/view?id=AsphaltDamageSet002",
        "Lennart Demes (ambientCG)", "CC0-1.0", ac("AsphaltDamageSet002", ["Color", "Opacity"])),
    ("ph_burned_ground_01", "Burned Ground 01", "https://polyhaven.com/a/burned_ground_01", "Rob Tuytel (Poly Haven)",
        "CC0-1.0", {"https://dl.polyhaven.org/file/ph-assets/Textures/jpg/1k/burned_ground_01/burned_ground_01_diff_1k.jpg":
            "burned_ground_01_diff_1k.jpg"}),
]
# Generated entries this replaces, and what their slots name instead.
REPLACES = {"authored_vfx_flipbooks": "vfx_texture_set", "authored_decal_library": "vfx_texture_set",
    "authored_windshield_maps": "vfx_texture_set", "authored_detail_and_glass": "vfx_texture_set",
    "authored_trim_industrial": "ph_metal_plate_02"}
GONE = ["vfx/fb_acid_splash.png", "vfx/fb_dust_cloud.png", "vfx/glass_crack_mask.png", "vfx/glass_splatter_mask.png",
    "decals/decal_hazard_stripe.png", "decals/decal_stencil_01.png", "decals/decal_rust_patch.png",
    "decals/decal_road_markings.png", "materials/trim_industrial_albedo.png", "materials/trim_industrial_normal.png",
    "materials/trim_industrial_orm.png"]
CELL = 128


def src(mid: str, name: str) -> str:
    return os.path.join(SRC, mid, name)


def save(path: str, a: np.ndarray, mode: str = "RGBA") -> str:
    a = np.clip(a, 0.0, 1.0)
    if mode == "L" and a.ndim == 3:
        a = a[..., 0]
    Image.fromarray((a * 255.0 + 0.5).astype(np.uint8), mode).save(path, optimize=True)
    return path


def square(a: np.ndarray) -> np.ndarray:
    """An (h, w, c) sprite centred in a transparent square."""
    h, w = a.shape[:2]
    side = max(h, w)
    sq = np.zeros((side, side) + a.shape[2:], np.float32)
    sq[(side - h) // 2:(side - h) // 2 + h, (side - w) // 2:(side - w) // 2 + w] = a
    return sq


def cell(a: np.ndarray, size: int = CELL) -> np.ndarray:
    return np.stack([resize(a[..., k], (size, size)) for k in range(a.shape[2])], -1)


def glow(path: str) -> np.ndarray:
    """A white-on-black sprite (Kenney's particle pack): white, its brightness
    (normalised) as coverage."""
    lum = rgba(Image.open(path))[..., :3].max(-1)
    lum /= max(float(lum.max()), 1e-3)
    return np.stack([np.ones_like(lum)] * 3 + [lum], -1)


def grid(path: str, cols: int, rows: int, cw: int, ch: int) -> list:
    a = rgba(Image.open(path))
    return [a[r * ch:(r + 1) * ch, c * cw:(c + 1) * cw] for r in range(rows) for c in range(cols)]


def flipbooks() -> list:
    out = []
    # Explosion: StumpyStrust's rendered fireball turning to smoke, 100 px
    # cells, the empty ones dropped, stretched over an 8x8 book.
    fr = [f for f in grid(src("oga_more_explosions", "test4.png"), 10, 10, 100, 100) if f.shape[:2] == (100, 100)
        and f[..., 3].max() > 0.08]
    fr = [fr[min(len(fr) - 1, i * len(fr) // 64)] for i in range(64)]
    out.append(save(os.path.join(VFX, "fb_explosion.png"), atlas([cell(f) for f in fr], (8, 8), (CELL, CELL))))
    # Fire: highwizard's flames on black; coverage from brightness.
    fr = []
    for f in grid(src("oga_fire_sheet", "firesheet5x5.png"), 5, 5, 128, 128):
        al = f[..., :3].max(-1)
        rgb = f[..., :3] / np.maximum(al, 1e-3)[..., None]
        fr.append(np.concatenate([rgb, smooth(0.02, 0.6, al)[..., None]], -1))
    out.append(save(os.path.join(VFX, "fb_fire.png"), atlas(fr, (5, 5), (128, 128))))
    # Column: ohyhei's puff swelling and thinning, 5x5.
    fr = [cell(f, 160) for f in grid(src("oga_smoke_sheet", "smoke_sheet.png"), 5, 5, 256, 256)]
    out.append(save(os.path.join(VFX, "fb_dust_column.png"), atlas(fr, (5, 5), (160, 160))))
    # One frame per particle from the particle pack.
    pack = src("oga_kenney_particle_pack", "%s_%02d.png")
    # (smoke 09 and 10 are rings: left out.)
    for name, kind, n, cols in (("fb_smoke.png", "smoke", 8, 4), ("fb_muzzle_flash.png", "muzzle", 5, 5),
            ("fb_sparks.png", "trace", 7, 7), ("fb_electric_arc.png", "spark", 7, 7),
            ("fb_glass_shards.png", "star", 4, 4), ("fb_chips.png", "dirt", 3, 3)):
        fr = [cell(glow(pack % (kind, i))) for i in range(1, n + 1)]
        out.append(save(os.path.join(VFX, name), atlas(fr, (cols, n // cols), (CELL, CELL))))
    out.append(save(os.path.join(VFX, "fb_soft.png"), cell(glow(src("oga_kenney_particle_pack", "circle_05.png")))))
    ring = glow(src("oga_kenney_particle_pack", "circle_03.png"))
    out.append(save(os.path.join(VFX, "shockwave_ring.png"), cell(ring, 512)))
    nrm = rgba(Image.open(src("ac_ice002", "Ice002_1K-JPG_NormalGL.jpg")))[..., :3]
    out.append(save(os.path.join(VFX, "shockwave_distort_normal.png"), cell(nrm, 512), "RGB"))
    return out


def crack_cell(path: str, size: int) -> np.ndarray:
    """A photo of cracked glass: its crack lines (high-pass of brightness)
    centred on the impact, fading out at the rim."""
    lum = rgba(Image.open(path))[..., :3].mean(-1)
    lines = np.abs(lum - blur(lum, 6.0))
    lines = smooth(0.02, 0.22, lines)
    h, w = lines.shape
    d = blur(lines, min(h, w) * 0.06)
    cy, cx = divmod(int(np.argmax(d)), w)
    half = min(cy, cx, h - cy, w - cx, min(h, w) // 2)
    crop = lines[cy - half:cy + half, cx - half:cx + half]
    return resize(crop, (size, size)) * vignette((size, size), 0.7, 1.0)


def glass(sh: Sheets) -> list:
    out = []
    cells = [crack_cell(src("oga_broken_glass", n), 1024)[..., None] for n in ("RadialCracksB_S.jpg", "RadialCracks_S.jpg")]
    out.append(save(os.path.join(VFX, "glass_cracks.png"), atlas(cells, (2, 1), (1024, 1024)), "L"))
    sc = rgba(Image.open(src("ac_surfaceimperfections013", "SurfaceImperfections013_1K-JPG_Opacity.jpg")))[..., 0]
    out.append(save(os.path.join(VFX, "glass_scratches.png"), resize(sc, (512, 512)), "L"))
    # Frost: the crystal edges of ambientCG's ice (seamless), feathered.
    ice = rgba(Image.open(src("ac_ice002", "Ice002_1K-JPG_Color.jpg")))[..., :3].mean(-1)
    edges = smooth(0.0, 0.12, np.abs(ice - blur(ice, 4.0)))
    out.append(save(os.path.join(VFX, "glass_frost_mask.png"), resize(np.maximum(edges, ice * 0.35), (512, 512)), "L"))
    # Rain: the blood sheet's single drops (sourced shapes) laid on a 512
    # tile that wraps, as a meniscus height map.
    drops = sh.drops(24, 40)
    rng = np.random.default_rng(7)
    h = np.zeros((512, 512), np.float32)
    for _ in range(140):
        d = drops[int(rng.integers(len(drops)))][..., 1]
        s = int(rng.integers(10, 40))
        d = resize(d, (s, s))
        y, x = int(rng.integers(512)), int(rng.integers(512))
        ys, xs = (np.arange(s) + y) % 512, (np.arange(s) + x) % 512
        h[np.ix_(ys, xs)] = np.maximum(h[np.ix_(ys, xs)], d)
    out.append(save(os.path.join(VFX, "glass_rain_normal.png"), np.asarray(normal_map(meniscus(h, 1.5), 40.0)) / 255.0, "RGB"))
    # Grime on glass: ambientCG smudges (roughness) and their normal.
    sm = rgba(Image.open(src("ac_surfaceimperfections003", "SurfaceImperfections003_1K-JPG_Opacity.jpg")))[..., 0]
    sm = resize(sm, (512, 512))
    out.append(save(os.path.join(MAT, "glass_grime_orm.png"), np.stack([np.ones_like(sm), 0.05 + 0.6 * sm, np.zeros_like(sm)], -1), "RGB"))
    n = rgba(Image.open(src("ac_surfaceimperfections003", "SurfaceImperfections003_1K-JPG_NormalGL.jpg")))[..., :3]
    out.append(save(os.path.join(MAT, "glass_grime_normal.png"), cell(n, 512), "RGB"))
    return out


def decals(sh: Sheets) -> list:
    out = []
    burned = rgba(Image.open(src("ph_burned_ground_01", "burned_ground_01_diff_1k.jpg")))[..., :3]
    soot = resize(burned.mean(-1), (512, 512))[..., None] * np.ones(3)
    pack = src("oga_kenney_particle_pack", "scorch_%02d.png")
    for name, i, shade in (("decal_scorch.png", 1, 0.55), ("decal_bullet_hole.png", 3, 0.25)):
        al = cell(glow(pack % i), 512)[..., 3]
        out.append(save(os.path.join(DEC, name), np.concatenate([soot * shade, smooth(0.05, 0.7, al)[..., None]], -1)))
    # Acid: a PWL splat's shape over Poly Haven's corroded metal, recoloured sickly.
    al = sh.shape(3, 512)
    rust = resize(rgba(Image.open(os.path.join(MAT, "green_metal_rust_albedo.jpg")))[..., :3].mean(-1), (512, 512))
    rgb = rust[..., None] * np.array([0.5, 0.55, 0.16]) + np.array([0.06, 0.08, 0.0])
    out.append(save(os.path.join(DEC, "decal_acid_burn.png"), np.concatenate([rgb, al[..., None]], -1)))
    # Crater: the biggest pothole of ambientCG's set.
    col = rgba(Image.open(src("ac_asphaltdamageset002", "AsphaltDamageSet002_1K-JPG_Color.jpg")))[..., :3]
    op = rgba(Image.open(src("ac_asphaltdamageset002", "AsphaltDamageSet002_1K-JPG_Opacity.jpg")))[..., 0]
    s = op.shape[0] // 2
    y, x = divmod(int(np.argmax([op[y:y + s, x:x + s].sum() for y in (0, s) for x in (0, s)])), 2)
    crop = np.concatenate([col[y * s:(y + 1) * s, x * s:(x + 1) * s], op[y * s:(y + 1) * s, x * s:(x + 1) * s, None]], -1)
    out.append(save(os.path.join(DEC, "decal_crater.png"), cell(crop, 512)))
    # Ground crack: the radial cracks of Keith333's glass, dark.
    al = crack_cell(src("oga_broken_glass", "RadialCracksB_S.jpg"), 512)
    out.append(save(os.path.join(DEC, "decal_crack.png"), np.concatenate([soot * 0.3, al[..., None]], -1)))
    return out


def details() -> list:
    out = []
    for name, srcname in (("detail_concrete_normal.png", "hangar_concrete_floor_normal.jpg"),
            ("detail_metal_normal.png", "green_metal_rust_normal.jpg")):
        n = rgba(Image.open(os.path.join(MAT, srcname)))[..., :3]
        out.append(save(os.path.join(MAT, name), cell(n, 512), "RGB"))
    return out


def main() -> None:
    manifest = json.load(open(MANIFEST, encoding="utf-8"))
    entries = {e["id"]: e for e in manifest["entries"]}
    today = datetime.date.today().isoformat()
    for mid, name, page, author, lic, files in SOURCES:
        paths = fetch(mid, files)
        entries[mid] = {
            "id": mid, "name": name, "type": "texture",
            "source_name": {"ac": "ambientCG", "ph": "Poly Haven"}.get(mid[:2], "OpenGameArt.org"),
            "source_url": page, "author": author, "license": lic, "license_url": LICENSE_URL[lic],
            "date_downloaded": entries.get(mid, {}).get("date_downloaded", today),
            "sha256": sha(paths), "local_paths": [os.path.relpath(p, ROOT) for p in paths],
            "modifications": "None (raw source files).", "used_in_slots": [], "approval": "approved",
            "provenance": "sourced", "derived_from": [],
        }
    sh = Sheets()
    paths = flipbooks() + glass(sh) + decals(sh) + details()
    for g in GONE:
        p = os.path.join(ROOT, "assets", "textures", g)
        for f in (p, p + ".import"):
            if os.path.exists(f):
                os.remove(f)
    slots = json.load(open(SLOTS, encoding="utf-8"))
    used = []
    for s in slots["slots"]:
        ids = s["manifest_ids"]
        if any(i in REPLACES for i in ids):
            s["manifest_ids"] = list(dict.fromkeys(REPLACES.get(i, i) for i in ids))
            if "vfx_texture_set" in s["manifest_ids"]:
                used.append(s["slot_id"])
            if s["path"].endswith("fb_acid_splash.png"):
                s["path"] = "res://assets/textures/blood/p_splash.png"
        s["path"] = s["path"].replace("fb_dust_cloud.png", "fb_smoke.png")
    entries["vfx_texture_set"] = {
        "id": "vfx_texture_set", "name": "Particle flipbooks, windshield maps, decals and detail maps", "type": "vfx",
        "source_name": "OpenGameArt.org", "source_url": "https://opengameart.org/content/particle-pack-80-sprites",
        "author": "Kenney, StumpyStrust, ohyhei, highwizard, Keith333, PWL, ExileGL (OpenGameArt.org); "
            "Lennart Demes (ambientCG); Rob Tuytel (Poly Haven)",
        "license": "CC-BY-3.0", "license_url": LICENSE_URL["CC-BY-3.0"],
        "date_downloaded": entries.get("vfx_texture_set", {}).get("date_downloaded", today),
        "sha256": sha(paths), "local_paths": sorted(os.path.relpath(p, ROOT) for p in paths),
        "modifications": "tools/fetch_vfx.py: flipbooks re-packed from StumpyStrust's explosion (8x8), highwizard's "
            "fire (coverage from brightness), ohyhei's smoke puff (column), "
            "Kenney particle pack smoke 01-08 (smoke and dust), muzzle, trace (sparks), spark (arcs), star (glass glints) and dirt (chips) "
            "sprites one per particle, its circle 05 the soft dot; shockwave ring from Kenney circle 03, its distortion from ambientCG Ice 002's "
            "normal; glass cracks as the high-passed crack lines of Keith333's photos, scratches and smudges from "
            "ambientCG Surface Imperfections 013 / 003, frost from Ice 002's crystal edges, rain from the blood "
            "sheet's drops laid on a wrapping tile; decals from Kenney's scorches over Poly Haven Burned Ground 01, "
            "a PWL splat over Green Metal Rust recoloured (acid), an ambientCG Asphalt Damage Set 002 pothole (crater) and Keith333's radial "
            "cracks (ground crack); detail normals from "
            "Poly Haven Hangar Concrete Floor and Green Metal Rust.",
        "used_in_slots": used, "approval": "approved", "provenance": "derived",
        "derived_from": [s[0] for s in SOURCES] + ["oga_blood_pwl", "oga_blood_exilegl", "ph_hangar_concrete_floor",
            "ph_green_metal_rust"],
    }
    for old in REPLACES:
        entries.pop(old, None)
    for s in slots["slots"]:
        ok = all(entries.get(i, {}).get("provenance") in ("sourced", "derived") for i in s["manifest_ids"])
        if ok and s["status"] == "generated":
            s["status"] = "real"
    manifest["entries"] = list(entries.values())
    json.dump(manifest, open(MANIFEST, "w", encoding="utf-8"), indent=2)
    open(MANIFEST, "a").write("\n")
    json.dump(slots, open(SLOTS, "w", encoding="utf-8"), indent=2)
    open(SLOTS, "a").write("\n")


if __name__ == "__main__":
    main()
