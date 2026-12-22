#!/usr/bin/env python3
"""Mech redesign (spec v2.4 R5): fetches the two real mech models the player's
chassis is kitbashed from and keeps the files it uses.

    python3 tools/fetch_mech.py [UNIT_666.zip Mech.zip]   # local copies skip the slow download

Writes assets/_source/oga_unit666/unit666_low.zip (the low-poly FBX and its 2K
PBR maps; the high-poly FBX and the .blend files are left out) and
assets/_source/oga_mech_character/mech_character.zip (the FBX and its three
maps; the Unity duplicates are left out), and upserts their ASSET_MANIFEST.json
entries. Then run tools/derive_mech.py and tools/gen_credits.py.
"""
import datetime
import hashlib
import io
import json
import os
import sys
import urllib.request
import zipfile

ROOT = os.getcwd()
SRC = os.path.join(ROOT, "assets", "_source")
MANIFEST = os.path.join(ROOT, "assets", "ASSET_MANIFEST.json")
OGA = "https://opengameart.org/sites/default/files/"

# id, archive written, source file, members kept (prefix match), name, page, author, license, url
PACKS = [
    ("oga_unit666", "unit666_low.zip", "UNIT_666.zip", ["UNIT_666/Mech_low"], "UNIT 666 mech",
        "https://opengameart.org/content/unit-666-mech", "Esteban Lopez (elopez7)", "CC-BY-4.0",
        "https://creativecommons.org/licenses/by/4.0/"),
    ("oga_mech_character", "mech_character.zip", "Mech.zip",
        ["Mech/Mech.FBX", "Mech/Mech_D.tga", "Mech/Mech_N.tga", "Mech/Mech_S.tga"], "Mech Character Model",
        "https://opengameart.org/content/mech-character-model", "Colorado Stark", "CC0-1.0",
        "https://creativecommons.org/publicdomain/zero/1.0/"),
]


def fetch_packs(packs: list, local: list, slots: list, what: str) -> None:
    """Downloads each OpenGameArt pack (or reads its local copy), keeps the
    listed members and upserts its manifest entry; `what` names what uses it."""
    manifest = json.load(open(MANIFEST, encoding="utf-8"))
    entries = {e["id"]: e for e in manifest["entries"]}
    today = datetime.date.today().isoformat()
    for n, (mid, out, src, keep, name, page, author, lic, lic_url) in enumerate(packs):
        folder = os.path.join(SRC, mid)
        os.makedirs(folder, exist_ok=True)
        path = os.path.join(folder, out)
        if not os.path.exists(path):
            if n < len(local):
                data = open(local[n], "rb").read()
            else:
                req = urllib.request.Request(OGA + src, headers={"User-Agent": "Mozilla/5.0 (asset fetch)"})
                data = urllib.request.urlopen(req, timeout=600).read()
            zin = zipfile.ZipFile(io.BytesIO(data))
            with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as zout:
                for info in zin.infolist():
                    if not info.is_dir() and any(info.filename.startswith(k) for k in keep):
                        zout.writestr(info, zin.read(info))
        entries[mid] = {
            "id": mid, "name": name, "type": "model", "source_name": "OpenGameArt.org", "source_url": page,
            "author": author, "license": lic, "license_url": lic_url,
            "date_downloaded": entries.get(mid, {}).get("date_downloaded", today),
            "local_paths": ["assets/_source/%s/%s" % (mid, out)],
            "modifications": "Repacked: only the files the derived %s uses (%s)." % (what, ", ".join(keep)),
            "used_in_slots": slots, "approval": "approved", "provenance": "sourced",
            "derived_from": [], "sha256": hashlib.sha256(open(path, "rb").read()).hexdigest(),
        }
    manifest["entries"] = list(entries.values())
    json.dump(manifest, open(MANIFEST, "w", encoding="utf-8"), indent=2)
    open(MANIFEST, "a").write("\n")


if __name__ == "__main__":
    fetch_packs(PACKS, sys.argv[1:], ["mech.player.chassis"], "chassis")
