#!/usr/bin/env python3
"""Fetches the console screens' and the HUD's icons: Game-Icons.net SVGs
(CC-BY 3.0), one file per meaning, assets/ui/icons/<id>.svg, white on nothing.
The originals stay in assets/_source/game_icons/. IconLibrary.get_icon(id)
loads them.

    python3 tools/fetch_icons.py
"""

import hashlib
import json
import os
import re
import time
import urllib.error
import urllib.request
from datetime import date

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MANIFEST = os.path.join(ROOT, "assets", "ASSET_MANIFEST.json")
ICONS = os.path.join(ROOT, "assets", "ui", "icons")
SOURCE = os.path.join(ROOT, "assets", "_source", "game_icons")
BASE = "https://raw.githubusercontent.com/game-icons/icons/master"
PIXELS = 128  # rasterised size on import

# Icon id -> author folder / icon name in github.com/game-icons/icons.
ICON_SOURCES = {
    # Monster attacks, by AttackStats.id.
    "attack_acid_spit": "lorc/goo-spurt",
    "attack_charge": "delapouite/charging-bull",
    "attack_claw_swipe": "lorc/claw-slashes",
    "attack_core_beam": "lorc/ringed-beam",
    "attack_fire_breath": "lorc/dragon-breath",
    "attack_grab": "lorc/monster-grasp",
    "attack_roar": "lorc/sonic-shout",
    "attack_shock_aura": "lorc/lightning-dissipation",
    "attack_stomp": "lorc/stomp",
    "attack_tail_sweep": "delapouite/reptile-tail",
    "attack_thrash": "lorc/bestial-fangs",
    "attack_wounded_rage": "lorc/daemon-skull",
    # Supports, by SupportDef.id.
    "support_carpet_bomb": "skoll/carpet-bombing",
    "support_napalm": "lorc/fire-bomb",
    "support_precision_strike": "sbed/targeted",
    "support_artillery": "quoting/field-gun",
    "support_danger_close": "delapouite/falling-bomb",
    "support_hail_mary": "lorc/mushroom-cloud",
    "support_smoke_shells": "darkzaitzev/smoke-bomb",
    "support_emp_shell": "delapouite/lightning-dome",
    "support_flare_shells": "lorc/cross-flare",
    "support_attack_drones": "delapouite/delivery-drone",
    "support_repair_drone": "lorc/auto-repair",
    "support_supply_drop": "lorc/parachute",
    # Weather, by WeatherDef.id (night: a clear sky at night).
    "weather_clear": "lorc/sun",
    "weather_night": "lorc/moon",
    "weather_overcast": "lorc/fluffy-cloud",
    "weather_rain": "lorc/raining",
    "weather_storm": "lorc/lightning-storm",
    "weather_fog": "delapouite/fog",
    "weather_snow": "lorc/snowing",
    "weather_blizzard": "lorc/wind-slap",
    "weather_sandstorm": "delapouite/sandstorm",
    "weather_ash": "delapouite/smoking-volcano",
    "weather_heat_wave": "lorc/sunbeams",
    # Missions, by MissionDef.Kind.
    "mission_hunt": "lorc/dinosaur-rex",
    "mission_defend": "lorc/guarded-tower",
    "mission_evacuation": "lorc/run",
    "mission_intercept": "delapouite/barricade",
    "mission_survive": "lorc/sands-of-time",
    "mission_duel": "lorc/crossed-swords",
    "mission_skirmish": "lorc/missile-mech",
    "mission_raid_defence": "delapouite/factory",
    # Damage categories, by MonsterAdaptation.
    "dmg_kinetic": "delapouite/heavy-bullets",
    "dmg_explosive": "lorc/explosion-rays",
    "dmg_plasma": "lorc/plasma-bolt",
    "dmg_fire": "lorc/small-fire",
    "dmg_shock": "sbed/electric",
    "dmg_acid": "lorc/acid-blob",
    "dmg_melee": "lorc/fist",
    # The mech's systems.
    "shield": "lorc/energy-shield",
    "shield_broken": "lorc/cracked-shield",
    "mobility": "delapouite/rocket-thruster",
    "heat": "delapouite/thermometer-hot",
    "overdrive": "lorc/power-lightning",
    "reactor": "sbed/reactor",
    "weight": "delapouite/weight",
    "jets": "lorc/jetpack",
    "boost": "lorc/afterburn",
    "repair": "lorc/spanner",
    # The pilot, comms and warnings.
    "heart": "lorc/heart-organ",
    "lungs": "delapouite/lungs",
    "stress": "lorc/brain",
    "sync": "lorc/linked-rings",
    "speaker": "delapouite/speaker",
    "speaker_off": "delapouite/speaker-off",
    "camera": "delapouite/cctv-camera",
    "skull": "lorc/skull-crossed-bones",
    "warning": "lorc/hazard-sign",
    # The windshield: its care, what lies on it, how it is looked through.
    "wiper": "delapouite/window",
    "washer": "lorc/droplets",
    "defrost": "lorc/heat-haze",
    "frost": "lorc/snowflake-2",
    "grime": "lorc/dust-cloud",
    "etch": "lorc/acid-blob",
    "crack": "lorc/cracked-glass",
    "night": "delapouite/night-vision",
    "thermal": "delapouite/thermometer-hot",
}
AUTHORS = {"lorc": "Lorc", "delapouite": "Delapouite", "skoll": "Skoll", "sbed": "Sbed",
           "quoting": "Quoting", "darkzaitzev": "DarkZaitzev"}


def fetch(url: str) -> bytes:
    for wait in (5, 15, 30, 60, 0):  # the host answers 429 to a burst
        try:
            req = urllib.request.Request(url, headers={"User-Agent": "Mozilla/5.0 (asset fetch)"})
            with urllib.request.urlopen(req, timeout=30) as r:
                time.sleep(0.5)
                return r.read()
        except urllib.error.HTTPError as e:
            if e.code != 429 or not wait:
                raise
            time.sleep(wait)
    raise RuntimeError(url)


def white_on_nothing(svg: str) -> str:
    """The icon without its black square, at PIXELS across."""
    out = re.sub(r'<path d="M0 0h512v512H0z"\s*/>', "", svg)
    assert out != svg and 'fill="#fff"' in out, "unexpected Game-Icons markup"
    return out.replace("<svg ", f'<svg width="{PIXELS}" height="{PIXELS}" ', 1)


def main() -> None:
    os.makedirs(ICONS, exist_ok=True)
    os.makedirs(SOURCE, exist_ok=True)
    paths = []
    for icon, src in ICON_SOURCES.items():
        kept = os.path.join(SOURCE, src.split("/")[1] + ".svg")
        if not os.path.exists(kept):
            original = fetch(f"{BASE}/{src}.svg")
            with open(kept, "wb") as f:
                f.write(original)
        with open(kept, encoding="utf-8") as f:
            svg = white_on_nothing(f.read())
        paths.append(f"assets/ui/icons/{icon}.svg")
        with open(os.path.join(ROOT, paths[-1]), "w", encoding="utf-8") as f:
            f.write(svg)

    h = hashlib.sha256()
    for p in sorted(paths):
        with open(os.path.join(ROOT, p), "rb") as f:
            h.update(f.read())
    authors = sorted({AUTHORS[s.split("/")[0]] for s in ICON_SOURCES.values()})
    with open(MANIFEST, encoding="utf-8") as f:
        doc = json.load(f)
    entry = next(e for e in doc["entries"] if e["id"] == "game_icons_cc_by")
    entry.update({
        "name": f"Game-Icons.net icons ({len(paths)} SVGs)",
        "author": ", ".join(authors) + " (via Game-Icons.net)",
        "date_downloaded": date.today().isoformat() if entry["sha256"] != h.hexdigest() else entry["date_downloaded"],
        "sha256": h.hexdigest(),
        "local_paths": sorted(paths),
        "modifications": "tools/fetch_icons.py: background square removed, rasterised at 128 px on import; "
                         "unmodified originals in assets/_source/game_icons/.",
        "used_in_slots": ["hud.widget.*"],
    })
    with open(MANIFEST, "w", encoding="utf-8") as f:
        json.dump(doc, f, indent=2)
        f.write("\n")
    print(f"fetch_icons: {len(paths)} icons")


if __name__ == "__main__":
    main()
