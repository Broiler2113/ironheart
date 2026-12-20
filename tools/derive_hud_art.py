#!/usr/bin/env python3
"""Derives the glass HUD and console screen art (v2.4 6.6, R4) from the Kenney
CC0 packs in assets/_source/ into assets/ui/hud/. Derivation only: format
conversion, crop to content, luminance to alpha. Re-run after changing PICKS.

  python3 -I tools/derive_hud_art.py
"""

import os
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, "assets", "_source")
OUT = os.path.join(ROOT, "assets", "ui", "hud")

XH = "kenney_crosshair_pack"
SF = "kenney_ui_pack_sci_fi"
PT = "kenney_pattern_pack"

# out name: (pack, file, op). ops: copy (to RGBA), crop (to alpha bbox), left (the left
# half's piece, cropped), alpha (luminance -> alpha, white ink)
PICKS = {
    "reticle": (XH, "crosshair-006.png", "copy"),
    "hit": (XH, "crosshair-037.png", "copy"),
    "frame": (XH, "crosshair-080.png", "copy"),
    "frame_part": (XH, "crosshair-127.png", "copy"),
    "frame_lock": (XH, "crosshair-125.png", "copy"),
    "frame_dashed": (XH, "crosshair-122.png", "copy"),
    "lead": (XH, "crosshair-140.png", "copy"),
    "arrow": (XH, "crosshair-191.png", "left"),
    "chevron": (XH, "crosshair-064.png", "crop"),
    "caret": (XH, "crosshair-063.png", "crop"),
    "line": (XH, "crosshair-193.png", "left"),
    "objective": (XH, "crosshair-104.png", "copy"),
    "box": (XH, "crosshair-085.png", "copy"),
    "ring": (XH, "crosshair-092.png", "copy"),
    "blip": (XH, "crosshair-173.png", "copy"),
    "blip_big": (XH, "crosshair-174.png", "copy"),
    "cross": (XH, "crosshair-162.png", "copy"),
    "bar_fill": (SF, "bar_square_small.png", "copy"),
    "panel": (SF, "panel_glass.png", "copy"),
    "panel_notch": (SF, "panel_glass_notch_tl.png", "copy"),
    "panel_notches": (SF, "panel_glass_notches.png", "copy"),
    "panel_tab": (SF, "panel_glass_tab.png", "copy"),
    "hex": (PT, "pattern_72.png", "alpha"),
    "hatch": (PT, "pattern_02.png", "alpha"),
    "static": (PT, "pattern_56.png", "alpha"),
}


def main() -> None:
    os.makedirs(OUT, exist_ok=True)
    outputs = []
    for name, (pack, fname, op) in PICKS.items():
        im = Image.open(os.path.join(SRC, pack, fname)).convert("RGBA")
        if op == "left":
            im = im.crop((0, 0, im.width // 2, im.height))
        if op in ("crop", "left"):
            im = im.crop(im.getchannel("A").getbbox())
        elif op == "alpha":
            lum = im.convert("L")
            im = Image.new("RGBA", im.size, (255, 255, 255, 0))
            im.putalpha(lum)
        im.save(os.path.join(OUT, name + ".png"))
        outputs.append(f"assets/ui/hud/{name}.png")
        print(f"{name}.png <- {pack}/{fname} ({op}) {im.size}")
    register(outputs)


def sha256_files(paths: list[str]) -> str:
    import hashlib
    h = hashlib.sha256()
    for p in sorted(paths):
        h.update(open(os.path.join(ROOT, p), "rb").read())
    return h.hexdigest()


def register(outputs: list[str]) -> None:
    """Manifest: the three source packs (sourced) and the derived HUD set;
    content slots: every HUD widget and condition banner draws from it."""
    import json
    mpath = os.path.join(ROOT, "assets", "ASSET_MANIFEST.json")
    manifest = json.load(open(mpath, encoding="utf-8"))
    entries = [e for e in manifest["entries"] if e["id"] != "authored_hud_overlays"]
    names = {XH: "Crosshair Pack", SF: "UI Pack: Sci-fi", PT: "Pattern Pack"}
    for e in entries:
        if e["id"] in names:
            e.update(name=f"Kenney {names[e['id']]} (used files)", provenance="sourced", derived_from=[],
                     approval="approved", used_in_slots=["hud.widget.*", "hud.condition.*"],
                     modifications="None; the files the HUD uses, copied unmodified with the pack's License.txt.")
    hud = {
        "id": "kenney_hud_art", "name": "Glass HUD and console screen art (from Kenney CC0 packs)", "type": "ui",
        "source_name": "kenney.nl", "source_url": "https://kenney.nl/assets/crosshair-pack",
        "author": "Kenney (www.kenney.nl)", "license": "CC0-1.0",
        "license_url": "https://creativecommons.org/publicdomain/zero/1.0/",
        "date_downloaded": next(e["date_downloaded"] for e in entries if e["id"] == XH),
        "sha256": sha256_files(outputs), "local_paths": outputs,
        "modifications": "tools/derive_hud_art.py: RGBA conversion, crop to one glyph, pattern luminance to alpha.",
        "used_in_slots": ["hud.widget.*", "hud.condition.*"], "approval": "approved",
        "provenance": "derived", "derived_from": [XH, SF, PT],
    }
    entries = [e for e in entries if e["id"] != hud["id"]] + [hud]
    manifest["entries"] = sorted(entries, key=lambda e: e["id"])
    with open(mpath, "w", encoding="utf-8") as f:
        json.dump(manifest, f, indent=2)
        f.write("\n")
    spath = os.path.join(ROOT, "data", "content_slots.json")
    doc = json.load(open(spath, encoding="utf-8"))
    for s in doc["slots"]:
        if s["category"] == "hud_widgets":
            banner = s["slot_id"].startswith("hud.condition.")
            s["status"] = "real"
            s["path"] = "res://assets/ui/hud/%s.png" % ("hatch" if banner else "frame")
            s["manifest_ids"] = ["kenney_hud_art", "font_barlow_condensed" if banner else "font_share_tech_mono"]
    with open(spath, "w", encoding="utf-8") as f:
        json.dump(doc, f, indent=2)
        f.write("\n")


if __name__ == "__main__":
    main()
