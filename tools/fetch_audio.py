#!/usr/bin/env python3
"""Spec v2.4 R2: fetches the real recordings the game's sounds are made from.

    python3 tools/fetch_audio.py    # then tools/derive_audio.py, tools/gen_credits.py

Downloads each Freesound recording below (its high quality preview) into
assets/_source/freesound/ and Kevin MacLeod's tracks into
assets/_source/incompetech/, checks each sound page's license (CC0 or CC-BY
only, anything else stops the run) and writes one manifest entry per source.
"""
import datetime
import hashlib
import html as html_lib
import json
import os
import re
import sys
import time
import urllib.error
import urllib.request

from fetch_blood import MANIFEST, ROOT

FS_DIR = os.path.join(ROOT, "assets", "_source", "freesound")
MUSIC_DIR = os.path.join(ROOT, "assets", "_source", "incompetech")
UA = {"User-Agent": "Mozilla/5.0 (asset fetch)"}
LICENSES = {  # sound page license link -> manifest license
    "creativecommons.org/publicdomain/zero/1.0": "CC0-1.0",
    "creativecommons.org/licenses/by/4.0": "CC-BY-4.0",
    "creativecommons.org/licenses/by/3.0": "CC-BY-3.0",
}
# key -> Freesound id; derive_audio.py's recipes name the keys.
SOUNDS = {
    # weapons
    "hmg": 165394, "gunshot": 415912,
    "cannon_boom": 186930, "cannon_deep": 853281, "cannon_short": 758072,
    "handgun": 423114, "cannon": 187767, "tank": 239135,
    "cannon2": 448002, "shotgun": 773873, "shotgun_clink": 418435,
    "grenade": 609587, "minigun": 153492,
    "laser_x3": 214990,
    "plasma": 427396, "plasma_round": 15350, "mega_charge": 440147,
    "railgun": 162260, "railgun2": 423118, "rocket": 100772,
    "rocket_loop": 146770, "drill": 199929,
    "generator": 452768,
    # melee and metal
    "swoosh_low": 475135, "semi_whoosh": 175677, "heavy_whoosh": 697432,
    "heavy_whoosh2": 730959, "stick_swish": 794818,
    "metal_hit": 338969, "pipe_hit": 244983, "big_impact": 430977,
    "punch": 493916, "sword_hit": 536104, "metal_impact": 530486,
    "anvil": 103632, "metal_drop": 872962,
    "sword_hits": 481962, "tube_hits": 648403, "blunt_hits": 365574,
    "girders": 675486, "groan": 481787, "clamp": 123253,
    "chair_hydraulic": 180480,
    "servos": 177153, "ratchet": 591529,
    # mech
    "robot_step1": 813056, "robot_step2": 813053,
    "robot_step5": 815039, "prime_steps": 789961, "robot_walk": 837389,
    "mains_hum": 733736, "tube_hum": 541812,
    "wind": 205966, "steam_hiss": 119741, "air_release": 457294,
    "charging": 257229, "charge_up": 610361,
    "power_down": 169994,
    "deep_boom": 248150, "dramatic_hit": 222517,
    # cockpit
    "buzzer": 832414, "alarm_siren": 420661, "bad_beep": 216090,
    "bleep": 429677, "lock_on": 189327, "powerup": 132560,
    "ui_done": 277031, "wipers": 134964, "wipers_dry": 637171, "washer": 50905, "heater_fan": 174842, "ice_crackle": 554597, "dial": 626659,
    "crack_crunch": 422623,
    "ice_break": 329744, "wet_splat": 446115, "splatter": 204027, "click": 213148,
    "ui_click": 536108,
    # impacts and effects
    "mud_splat": 445109, "squirt": 167073, "gore_splat": 414296, "squish_stabs": 851648,
    "bones": 333910, "acid_bubble": 202094, "zap": 315918,
    "electricity": 398274, "sparks": 32682, "force_field": 702771,
    "force_field2": 702772, "bell": 411749, "emp": 110564,
    "tinnitus": 455304, "stab": 718259, "carcass": 234236,
    "juicy_meat": 234237, "sword_flesh": 620354, "squishes": 216882,
    # what lands on the window
    "window_thuds": 245033, "hail_window": 572995, "hail_tin": 352281, "rain_window": 236292,
    "wet_slaps": 157339, "wet_splat2": 495117, "bucket_splash": 418417, "sink_drops": 467709,
    # destruction
    "collapse_close": 197772, "collapse_loud": 197775, "collapse_far": 197773,
    "quake_crack": 222521, "falling_bomb": 506313, "debris_big": 703247,
    "debris_fall": 703248, "wood_house": 487142, "planks": 589866, "tree_crashes": 438343, "dead_tree": 869103,
    "bricks_fall": 77086, "bricks_tumble": 475283, "scrap": 587443, "sheet_metal": 587442, "falling_rock": 202098, "gravel": 567249,
    "rocks": 336023, "explosion1": 235968, "explosion2": 156031,
    "explosion3": 93741, "explosion4": 80401, "bomb": 35643,
    "glass_break": 221528, "glass_shatter": 41348, "glass_jar": 260434,
    # the streets
    "car_horns": 438617, "horn_nissan": 331540, "horn_volvo": 636503,
    "car_crash_glass": 592388, "car_crash": 237375, "car_crash_debris": 847085,
    "crowd_panic": 491405, "crowd_screams": 459101, "body_fall": 673424, "limp_fall": 739009,
    "scream_woman": 609973, "scream_woman2": 261419, "scream_woman3": 767888, "scream_man": 278177, "scream_man2": 172776, "scream_man3": 881520,
    # monsters
    "lion": 212764, "lion2": 559600, "tiger": 149190,
    "elephant": 527845, "monster": 48662, "monster4": 48688,
    "growl": 49127, "snarl": 342204, "deep_growl": 435150,
    "deep_growl2": 435151, "angry_beast": 170454, "dino_hiss": 320345,
    "dino_scream": 219945, "dragon_scream": 219943, "cave_scream": 188827,
    "pig_squeal": 49469, "angry_pig": 352698, "pig_snorts": 233183,
    "bison": 867549, "dying_breath": 276577,
    "beast_grunts": 186673, "breath": 554907, "dragon_growls": 427414,
    "dragon_spit": 423009, "crawl1": 512951, "crawl2": 512952,
    "flesh_loop": 435896, "dino_steps": 192365, "monster_stomp": 753178,
    "huge_steps": 268829, "flamewind": 33943, "fire_massive": 387924,
    "fire_whoosh": 260555, "energy_beam": 585916,
    # world
    "air_raid": 412171, "boom_far": 108640, "boom_far2": 142598,
    "boom_muffled": 149966, "rain_car": 400402, "thunder1": 360328,
    "thunder2": 527664, "thunder3": 121946,
    "water_splash": 469608, "big_splash": 273834, "depth_charges": 674886, "bullets_in_water": 675947,
    # radio
    "squelch": 524205, "radio_end": 47646, "walkie_end": 760245,
    "static": 17804,
}
# key -> track title on incompetech.com (Kevin MacLeod)
MUSIC = {
    "lightless_dawn": "Lightless Dawn", "ritual": "Ritual", "volatile_reaction": "Volatile Reaction",
    "clash_defiant": "Clash Defiant", "five_armies": "Five Armies", "heroic_age": "Heroic Age",
    "unseen_horrors": "Unseen Horrors",
}


def get(url: str) -> tuple:
    """The response's bytes and final URL."""
    for wait in (5, 20, 60, 120, 240, 0):  # Freesound answers 403 to bursts of requests
        try:
            r = urllib.request.urlopen(urllib.request.Request(url, headers=UA), timeout=300)
            return r.read(), r.geturl()
        except urllib.error.HTTPError as e:
            if e.code not in (403, 429) or not wait:
                raise
            time.sleep(wait)


def source_path(key: str) -> str:
    """The downloaded file behind a recipe key."""
    if key in MUSIC:
        return os.path.join(MUSIC_DIR, key + ".mp3")
    return os.path.join(FS_DIR, "fs_%d.mp3" % SOUNDS[key])


def missing(path: str) -> bool:
    return not os.path.exists(path) or os.path.getsize(path) == 0


def save(path: str, url: str) -> None:
    data = get(url)[0]
    if not data:
        sys.exit("empty download: " + url)
    open(path, "wb").write(data)


def main() -> None:
    manifest = json.load(open(MANIFEST, encoding="utf-8"))
    entries = {e["id"]: e for e in manifest["entries"]}
    today = datetime.date.today().isoformat()
    os.makedirs(FS_DIR, exist_ok=True)
    os.makedirs(MUSIC_DIR, exist_ok=True)
    for key, sid in SOUNDS.items():
        mid = "fs_%d" % sid
        path = source_path(key)
        old = entries.get(mid)
        if old is None or missing(path):
            time.sleep(8)
            data, page = get("https://freesound.org/s/%d/" % sid)
            html = data.decode("utf-8", "replace")
            m = re.search(r'title="Go to the full license text" href="https?://([^"]+?)/?"', html)
            lic = LICENSES.get(m.group(1).replace("/legalcode", "")) if m else None
            if lic is None:
                sys.exit("%s (%s): license not CC0 or CC-BY: %s" % (key, page, m.group(1) if m else "none found"))
            title, user = re.search(r"<title>Freesound - (.*) by (.*?)</title>", html).groups()
            mp3 = re.search(r'https://cdn\.freesound\.org/previews/[^"]*-hq\.mp3', html).group(0)
            if missing(path):
                save(path, mp3)
            old = {"name": html_lib.unescape(title), "author": user, "license": lic, "source_url": page,
                "date_downloaded": today}
            print("%s: %s by %s (%s)" % (key, old["name"], user, lic))
        entries[mid] = {
            "id": mid, "name": old["name"], "type": "sfx", "source_name": "Freesound", "source_url": old["source_url"],
            "author": old["author"], "license": old["license"], "license_url": "https://" + next(
                k for k, v in LICENSES.items() if v == old["license"]) + "/",
            "date_downloaded": old["date_downloaded"], "local_paths": [os.path.relpath(path, ROOT)],
            "modifications": "The Freesound high quality preview (MP3), cut, layered and mastered by tools/derive_audio.py.",
            "used_in_slots": [], "approval": "approved", "provenance": "sourced", "derived_from": [],
            "sha256": hashlib.sha256(open(path, "rb").read()).hexdigest(),
        }
    for key, title in MUSIC.items():
        mid = "incompetech_" + key
        path = source_path(key)
        url = "https://incompetech.com/music/royalty-free/mp3-royaltyfree/%s.mp3" % urllib.request.quote(title)
        if missing(path):
            save(path, url)
        entries[mid] = {
            "id": mid, "name": '"%s" Kevin MacLeod (incompetech.com)' % title, "type": "music",
            "source_name": "incompetech.com", "source_url": url, "author": "Kevin MacLeod",
            "license": "CC-BY-4.0", "license_url": "https://creativecommons.org/licenses/by/4.0/",
            "date_downloaded": entries.get(mid, {}).get("date_downloaded", today),
            "local_paths": [os.path.relpath(path, ROOT)],
            "modifications": "Cut into loops and stingers and mastered by tools/derive_audio.py.",
            "used_in_slots": [], "approval": "approved", "provenance": "sourced", "derived_from": [],
            "sha256": hashlib.sha256(open(path, "rb").read()).hexdigest(),
        }
    manifest["entries"] = list(entries.values())
    json.dump(manifest, open(MANIFEST, "w", encoding="utf-8"), indent=2)
    open(MANIFEST, "a").write("\n")


if __name__ == "__main__":
    main()
