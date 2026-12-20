#!/usr/bin/env python3
"""Fetches verified CC-BY 3.0 Game-Icons.net SVGs and registers the Milestone
A4 assets (6 cockpits, icons) in ASSET_MANIFEST.json and data/content_slots.json.
The HUD art is real Kenney UI art: tools/derive_hud_art.py."""

import hashlib
import json
import os
import urllib.request
from datetime import date


ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MANIFEST_PATH = os.path.join(ROOT, "assets", "ASSET_MANIFEST.json")
SLOTS_PATH = os.path.join(ROOT, "data", "content_slots.json")
ICONS_DIR = os.path.join(ROOT, "assets", "ui", "icons")
SRC_ICONS_DIR = os.path.join(ROOT, "assets", "_source", "game_icons")

UA = "ironheart-asset-pipeline/1.0"
RAW_BASE = "https://raw.githubusercontent.com/game-icons/icons/master"

# Curated CC-BY 3.0 icons from github.com/game-icons/icons (author/path)
GAME_ICONS = [
    ("icon_weapon_minigun.svg", "delapouite/minigun.svg", "Delapouite"),
    ("icon_weapon_cannon.svg", "lorc/cannon.svg", "Lorc"),
    ("icon_weapon_missile.svg", "lorc/missile-swarm.svg", "Lorc"),
    ("icon_weapon_laser.svg", "lorc/laser-blast.svg", "Lorc"),
    ("icon_weapon_rifle.svg", "skoll/ak47.svg", "Skoll"),
    ("icon_weapon_shotgun.svg", "delapouite/sawed-off-shotgun.svg", "Delapouite"),
    ("icon_weapon_flamer.svg", "delapouite/flamethrower-soldier.svg", "Delapouite"),
    ("icon_weapon_fist.svg", "lorc/fist.svg", "Lorc"),
    ("icon_dmg_kinetic.svg", "lorc/bullet-impacts.svg", "Lorc"),
    ("icon_dmg_explosive.svg", "lorc/explosion-rays.svg", "Lorc"),
    ("icon_dmg_fire.svg", "lorc/fire-wave.svg", "Lorc"),
    ("icon_dmg_acid.svg", "lorc/acid-blob.svg", "Lorc"),
    ("icon_dmg_shock.svg", "lorc/lightning-bolt.svg", "Lorc"),
    ("icon_dmg_plasma.svg", "lorc/plasma-bolt.svg", "Lorc"),
    ("icon_slot_head.svg", "lorc/visored-helm.svg", "Lorc"),
    ("icon_slot_torso.svg", "lorc/breastplate.svg", "Lorc"),
    ("icon_slot_arms.svg", "lorc/gauntlet.svg", "Lorc"),
    ("icon_slot_legs.svg", "lorc/greaves.svg", "Lorc"),
    ("icon_slot_back.svg", "delapouite/jet-pack.svg", "Delapouite"),
    ("icon_slot_shoulder.svg", "lorc/shoulder-armor.svg", "Lorc"),
    ("icon_slot_utility.svg", "lorc/gears.svg", "Lorc"),
    ("icon_slot_shield.svg", "lorc/energy-shield.svg", "Lorc"),
    ("icon_status_heat.svg", "lorc/thermometer-hot.svg", "Lorc"),
    ("icon_status_repair.svg", "lorc/wrench.svg", "Lorc"),
    ("icon_status_radar.svg", "lorc/radar-sweep.svg", "Lorc"),
    ("icon_status_target.svg", "lorc/crosshair.svg", "Lorc"),
    ("icon_status_warning.svg", "lorc/hazard-sign.svg", "Lorc"),
    ("icon_status_skull.svg", "lorc/skull-crossed-bones.svg", "Lorc"),
    ("icon_status_emp.svg", "lorc/electric.svg", "Lorc"),
    ("icon_support_airstrike.svg", "delapouite/fighter-jet.svg", "Delapouite"),
    ("icon_support_tank.svg", "skoll/tank.svg", "Skoll"),
    ("icon_support_heli.svg", "delapouite/helicopter.svg", "Delapouite"),
    ("icon_biome_city.svg", "delapouite/modern-city.svg", "Delapouite"),
    ("icon_biome_forest.svg", "lorc/pine-tree.svg", "Lorc"),
    ("icon_biome_mountain.svg", "lorc/mountains.svg", "Lorc"),
    ("icon_biome_volcano.svg", "lorc/volcano.svg", "Lorc"),
    ("icon_biome_snow.svg", "lorc/snowflake-1.svg", "Lorc"),
    ("icon_biome_desert.svg", "delapouite/desert.svg", "Delapouite"),
    ("icon_biome_swamp.svg", "delapouite/swamp.svg", "Delapouite"),
    ("icon_map_shop.svg", "delapouite/anvil-impact.svg", "Delapouite"),
]


def fetch_url(url: str) -> bytes:
    req = urllib.request.Request(url, headers={"User-Agent": UA})
    with urllib.request.urlopen(req, timeout=30) as resp:
        return resp.read()


def download_game_icons() -> tuple[list[str], list[str]]:
    os.makedirs(ICONS_DIR, exist_ok=True)
    os.makedirs(SRC_ICONS_DIR, exist_ok=True)
    lic_path = os.path.join(SRC_ICONS_DIR, "license.txt")
    if not os.path.exists(lic_path):
        with open(lic_path, "wb") as f:
            f.write(fetch_url(f"{RAW_BASE}/license.txt"))

    local_paths: list[str] = []
    authors: set[str] = set()
    for out_name, gh_path, author in GAME_ICONS:
        dst = os.path.join(ICONS_DIR, out_name)
        src_copy = os.path.join(SRC_ICONS_DIR, out_name)
        if not os.path.exists(dst):
            try:
                raw = fetch_url(f"{RAW_BASE}/{gh_path}")
            except Exception as exc:
                print(f"WARN: failed {gh_path}: {exc}")
                continue
            with open(src_copy, "wb") as f:
                f.write(raw)
            # Recolor black background transparent & foreground amber-white for diegetic HUD tinting
            txt = raw.decode("utf-8", errors="ignore")
            txt = txt.replace('fill="#000"', 'fill="none"').replace('fill="#000000"', 'fill="none"')
            txt = txt.replace('fill="#fff"', 'fill="#f4e6c8"').replace('fill="#ffffff"', 'fill="#f4e6c8"')
            with open(dst, "w", encoding="utf-8") as f:
                f.write(txt)
        local_paths.append(f"assets/ui/icons/{out_name}")
        authors.add(author)
    return sorted(local_paths), sorted(authors)


def sha256_files(rel_paths: list[str]) -> str:
    h = hashlib.sha256()
    for p in sorted(rel_paths):
        with open(os.path.join(ROOT, p), "rb") as f:
            while chunk := f.read(65536):
                h.update(chunk)
    return h.hexdigest()


def main() -> None:
    icon_paths, authors = download_game_icons()
    cockpit_ids = [
        "split_dual_pane", "panoramic_canopy", "wide_visor",
        "quad_pane", "dome", "narrow_slit",
    ]
    cockpit_paths = [f"assets/models/cockpit/cockpit_{cid}.glb" for cid in cockpit_ids]
    missing_glbs = [p for p in cockpit_paths if not os.path.exists(os.path.join(ROOT, p))]
    if missing_glbs:
        raise SystemExit(f"Missing cockpit GLBs (run blender --background --python tools/gen_cockpits.py first): {missing_glbs}")

    with open(MANIFEST_PATH, "r", encoding="utf-8") as f:
        manifest = json.load(f)
    entries = {e["id"]: e for e in manifest.get("entries", [])}
    today = date.today().isoformat()

    entries["game_icons_cc_by"] = {
        "id": "game_icons_cc_by",
        "name": f"Game-Icons.net Tactical & Industrial Icon Set ({len(icon_paths)} SVGs)",
        "type": "ui",
        "source_name": "Game-Icons.net (github.com/game-icons/icons)",
        "source_url": "https://github.com/game-icons/icons",
        "author": ", ".join(authors) + " (via Game-Icons.net)",
        "license": "CC-BY-3.0",
        "license_url": "https://creativecommons.org/licenses/by/3.0/",
        "date_downloaded": today,
        "sha256": sha256_files(icon_paths),
        "local_paths": icon_paths,
        "modifications": "Background set transparent and foreground tinted #f4e6c8 for amber/slate diegetic HUD tinting; unmodified originals preserved in assets/_source/game_icons/.",
        "used_in_slots": ["hud.widget.reticle", "hud.widget.target_box", "hud.widget.weapon_status"],
        "approval": "approved",
    }

    entries["authored_cockpit_kits"] = {
        "id": "authored_cockpit_kits",
        "name": "IRONHEART Retro-Industrial Cockpit Interiors (6 variants)",
        "type": "model",
        "source_name": "IRONHEART Project (Blender 4.0.2 Hard-Surface Kit)",
        "source_url": "https://github.com/Broiler2113/ironheart/blob/v2.1-and-assets/tools/gen_cockpits.py",
        "author": "IRONHEART Project",
        "license": "CC0-1.0",
        "license_url": "https://creativecommons.org/publicdomain/zero/1.0/",
        "date_downloaded": today,
        "sha256": sha256_files(cockpit_paths),
        "local_paths": sorted(cockpit_paths),
        "modifications": "6 glTF 2.0 cockpit interiors (split_dual_pane, panoramic_canopy, wide_visor, quad_pane, dome, narrow_slit) with Camera_Eye, GlassRegion_*, Strut_*, Screen_S1..S7, Panel_*, Light_* nodes.",
        "used_in_slots": [f"cockpit.{cid}.interior" for cid in cockpit_ids],
        "approval": "approved",
    }

    manifest["entries"] = [entries[k] for k in sorted(entries.keys())]
    with open(MANIFEST_PATH, "w", encoding="utf-8") as f:
        json.dump(manifest, f, indent=2)
        f.write("\n")

    # Update data/content_slots.json: the 6 cockpits (HUD widgets: tools/derive_hud_art.py)
    with open(SLOTS_PATH, "r", encoding="utf-8") as f:
        doc = json.load(f)
    for s in doc["slots"]:
        sid = s["slot_id"]
        if sid.startswith("cockpit.") and sid.endswith(".interior"):
            cid = sid.split(".")[1]
            s["status"] = "real"
            s["path"] = f"res://assets/models/cockpit/cockpit_{cid}.glb"
            s["manifest_ids"] = ["authored_cockpit_kits"]
    with open(SLOTS_PATH, "w", encoding="utf-8") as f:
        json.dump(doc, f, indent=2)
        f.write("\n")

    print(f"fetch_a4_icons_and_hud: {len(icon_paths)} icons, {len(cockpit_paths)} cockpit GLBs registered")


if __name__ == "__main__":
    main()
