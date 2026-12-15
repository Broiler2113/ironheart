#!/usr/bin/env python3
"""Generates data/content_slots.json from the project's data resources so every
v2 and v2.1 placeholder asset has a tracked slot id (Asset Spec 7.1 + v2.1 Sec 6).
Preserves existing slot overrides (e.g. status='real', path, manifest_ids) when re-run."""

import glob
import json
import os
import re

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT_PATH = os.path.join(ROOT, "data", "content_slots.json")


def read(rel_path: str) -> str:
    with open(os.path.join(ROOT, rel_path), "r", encoding="utf-8") as f:
        return f.read()


def subresource_ids(rel_path: str) -> list[str]:
    return re.findall(r'\nid = &"([^"]+)"', read(rel_path))


def main() -> None:
    existing_slots: dict[str, dict] = {}
    if os.path.exists(OUT_PATH):
        with open(OUT_PATH, "r", encoding="utf-8") as f:
            prev = json.load(f)
            for s in prev.get("slots", []):
                existing_slots[s["slot_id"]] = s

    slots: list[dict] = []

    def add(slot_id: str, category: str, priority: int, fallback_path: str) -> None:
        prev = existing_slots.get(slot_id)
        if prev is not None:
            entry = dict(prev)
            entry["category"] = category
            entry["priority"] = priority
            entry["fallback_path"] = fallback_path
            slots.append(entry)
        else:
            slots.append({
                "slot_id": slot_id,
                "category": category,
                "priority": priority,
                "status": "placeholder",
                "path": fallback_path,
                "fallback_path": fallback_path,
                "manifest_ids": [],
            })

    # 1. Master materials & art direction (A1, highest priority 1)
    for mat_id in [
        "metal_painted", "metal_bare", "concrete", "brick",
        "asphalt", "glass", "rubber", "organic",
    ]:
        add(f"material.master.{mat_id}", "materials", 1, "res://shaders/armor_plate.gdshader")

    # 2. Skies / HDRIs (A1/A2)
    for sky_id in ["dawn", "day", "dusk", "night", "overcast", "storm"]:
        add(f"sky.hdri.{sky_id}", "skies", 1, "res://data/weather/weather_table.tres")

    # 3. UI fonts & icons (A1/A4)
    for font_id in ["hud_mono", "ui_heading", "banner_display"]:
        add(f"ui.font.{font_id}", "ui_fonts", 1, "res://scenes/main_menu/main_menu.tscn")

    # 4. Cockpits (v2.1 X3 / Asset Spec 8.1, A4)
    for cid in subresource_ids("data/mech/cockpit_bank.tres"):
        add(f"cockpit.{cid}.interior", "cockpits", 2, "res://data/mech/cockpit_bank.tres")

    # 5. Enemy mechs: archetypes & 9 chassis silhouettes (v2.1 X6 / Asset Spec A5)
    ebank = read("data/enemy_mech/enemy_mech_bank.tres")
    for eid in re.findall(r'\narchetype = &"([^"]+)"', ebank):
        add(f"enemy_mech.archetype.{eid}", "enemy_mechs", 2, "res://data/enemy_mech/enemy_mech_bank.tres")
    for sid in re.findall(r'&"([a-z_]+)":\s*Vector3\(', ebank):
        add(f"enemy_mech.silhouette.{sid}.mesh", "enemy_mechs", 2, "res://data/enemy_mech/enemy_mech_bank.tres")

    # 6. HUD widgets & condition events (v2.1 X2/X4/X5 / Asset Spec Sec 6)
    hw_src = read("scripts/ui/hud_widget_registry.gd")
    for wid in re.findall(r'HudWidgetDef\.make\(&"([^"]+)"', hw_src):
        add(f"hud.widget.{wid}", "hud_widgets", 2, "res://scripts/ui/hud_widget_registry.gd")
    for cid in subresource_ids("data/ui/condition_events.tres"):
        add(f"hud.condition.{cid.lower()}", "hud_widgets", 2, "res://data/ui/condition_events.tres")

    # 7. Impact profiles (v2.1 X1/X8 / Asset Spec Sec 6)
    for pid in subresource_ids("data/impact/impact_bank.tres"):
        add(f"impact.profile.{pid}", "impact_profiles", 2, "res://data/impact/impact_bank.tres")

    # 8. Mech modules (172 modules from ItemCatalog, A5)
    for mid in subresource_ids("data/items/item_catalog.tres"):
        add(f"module.{mid}.mesh", "mech_modules", 3, "res://data/items/item_catalog.tres")

    # 9. Audio events (119 sound events from SoundBank, A3/A10)
    for sid in subresource_ids("data/audio/sound_bank.tres"):
        add(f"sfx.{sid}", "audio", 2, "res://data/audio/sound_bank.tres")

    # 10. City buildings & props (A6)
    for p in sorted(glob.glob(os.path.join(ROOT, "data/city/building_archetype_*.tres"))):
        name = os.path.basename(p).replace("building_archetype_", "").replace(".tres", "")
        add(f"city.building.{name}", "city_buildings", 3, f"res://data/city/{os.path.basename(p)}")
    add("city.fracture.patterns", "city_buildings", 3, "res://data/city/fracture_patterns.tres")
    for p in sorted(glob.glob(os.path.join(ROOT, "data/city/props/*.tres"))):
        name = os.path.basename(p).replace(".tres", "")
        add(f"city.prop.{name}", "city_props", 3, f"res://data/city/props/{os.path.basename(p)}")

    # 11. Monsters (A7)
    for part in ["head", "jaw", "torso", "left_arm", "right_arm", "left_leg", "right_leg", "tail", "plate", "core"]:
        add(f"monster.part.{part}", "monsters", 4, "res://data/monster/monster_stats.tres")
    for plan in ["biped", "quadruped", "serpentine", "flyer", "hive"]:
        add(f"monster.plan.{plan}", "monsters", 4, "res://data/monster/monster_gen.tres")

    # 12. VFX effects (A8)
    vfx_src = read("scripts/vfx/effect_library.gd")
    for vid in re.findall(r'\t&"([a-z0-9_]+)":\s*\{', vfx_src):
        add(f"vfx.{vid}", "vfx", 4, "res://scripts/vfx/effect_library.gd")

    # 13. Biome kits (A9)
    for p in sorted(glob.glob(os.path.join(ROOT, "data/world/biomes/*.tres"))):
        name = os.path.basename(p).replace(".tres", "")
        add(f"biome.{name}.kit", "biomes", 5, f"res://data/world/biomes/{os.path.basename(p)}")

    # Deduplicate by slot_id preserving order
    seen: set[str] = set()
    unique_slots: list[dict] = []
    for s in slots:
        if s["slot_id"] not in seen:
            seen.add(s["slot_id"])
            unique_slots.append(s)

    doc = {
        "schema_version": 1,
        "slot_count": len(unique_slots),
        "slots": unique_slots,
    }
    with open(OUT_PATH, "w", encoding="utf-8") as f:
        json.dump(doc, f, indent=2)
        f.write("\n")
    print(f"gen_content_slots: wrote {len(unique_slots)} slots -> {OUT_PATH}")


if __name__ == "__main__":
    main()
