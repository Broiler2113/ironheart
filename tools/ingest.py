#!/usr/bin/env python3
"""Ingests asset packs from assets/_inbox/ into assets/_source/ (Asset Spec 4.3, 4.4, 10).

- Extracts zip/tar packs (or copies loose folders/files) into assets/_source/<pack_id>/
- Computes SHA-256 hashes of source archives/files
- Scans for license files (LICENSE*, OFL.txt, COPYING*, README*) and classifies Tier 1/2/3
- Proposes ASSET_MANIFEST.json entries (approval='proposed')
- Flags any uncertain, missing, or Tier 3 license in assets/REVIEW_QUEUE.md
"""

import argparse
import datetime
import hashlib
import json
import os
import re
import shutil
import tarfile
import zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
INBOX = os.path.join(ROOT, "assets", "_inbox")
SOURCE = os.path.join(ROOT, "assets", "_source")
MANIFEST = os.path.join(ROOT, "assets", "ASSET_MANIFEST.json")
REVIEW_QUEUE = os.path.join(ROOT, "assets", "REVIEW_QUEUE.md")

TIER1_PATTERNS = [
    (r"cc0|creative commons zero|public domain|unlicense|poly haven", "CC0-1.0"),
]
TIER2_PATTERNS = [
    (r"sil open font license|ofl\s*1\.1|ofl-1\.1", "OFL-1.1"),
    (r"cc[-\s]?by\s*4\.0|attribution 4\.0", "CC-BY-4.0"),
    (r"cc[-\s]?by\s*3\.0|attribution 3\.0", "CC-BY-3.0"),
    (r"cc[-\s]?by\s*2\.0|attribution 2\.0", "CC-BY-2.0"),
    (r"pixabay license", "Pixabay"),
    (r"\bmit license\b", "MIT"),
]
TIER3_PATTERNS = [
    (r"cc[-\s]?by[-\s]?(nc|nd|sa)|noncommercial|non-commercial|no\s*derivatives|sharealike|share-alike", "TIER3-CC-RESTRICTED"),
    (r"gnu general public license|\bgpl\b|\bagpl\b|\blgpl\b", "TIER3-GPL"),
    (r"editorial use only|no modification|all rights reserved", "TIER3-RESTRICTED"),
]


def sha256_file(path: str) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def detect_license(folder: str) -> tuple[str, int, str]:
    """Returns (license_name, tier [1|2|3|0=unknown], matched_file)."""
    candidates = []
    for base, _, files in os.walk(folder):
        for fn in files:
            low = fn.lower()
            if any(k in low for k in ("license", "licence", "ofl", "copying", "readme", "credit")):
                candidates.append(os.path.join(base, fn))
    for path in sorted(candidates):
        try:
            text = open(path, "r", encoding="utf-8", errors="ignore").read().lower()
        except OSError:
            continue
        # Check Tier 3 blockers first so CC-BY-NC is never misclassified as CC-BY.
        for pat, name in TIER3_PATTERNS:
            if re.search(pat, text):
                return name, 3, os.path.relpath(path, ROOT)
        for pat, name in TIER1_PATTERNS:
            if re.search(pat, text):
                return name, 1, os.path.relpath(path, ROOT)
        for pat, name in TIER2_PATTERNS:
            if re.search(pat, text):
                return name, 2, os.path.relpath(path, ROOT)
    return "UNKNOWN", 0, ""


def append_review_queue(pack_id: str, reason: str, lic: str, src_path: str) -> None:
    line = f"- **{pack_id}** (`{src_path}`) — license `{lic}`: {reason}\n"
    existing = open(REVIEW_QUEUE, "r", encoding="utf-8").read() if os.path.exists(REVIEW_QUEUE) else ""
    if f"**{pack_id}**" in existing:
        return
    marker = "## Pending License Confirmation\n"
    if marker in existing:
        existing = existing.replace(marker + "\n_(None)_\n", marker + "\n" + line)
        if line not in existing:
            existing = existing.replace(marker, marker + "\n" + line)
    else:
        existing += "\n" + marker + "\n" + line
    with open(REVIEW_QUEUE, "w", encoding="utf-8") as f:
        f.write(existing)


def ingest_item(item_path: str, source_url: str, license_url: str, author: str, asset_type: str, dry_run: bool) -> None:
    name = os.path.basename(item_path)
    pack_id = re.sub(r"[^a-z0-9_]+", "_", os.path.splitext(name)[0].lower()).strip("_")
    dest = os.path.join(SOURCE, pack_id)
    os.makedirs(dest, exist_ok=True)

    digest = sha256_file(item_path) if os.path.isfile(item_path) else "directory"
    if not dry_run:
        if zipfile.is_zipfile(item_path):
            with zipfile.ZipFile(item_path, "r") as zf:
                zf.extractall(dest)
        elif tarfile.is_tarfile(item_path):
            with tarfile.open(item_path, "r:*") as tf:
                tf.extractall(dest)
        elif os.path.isfile(item_path):
            shutil.copy2(item_path, os.path.join(dest, name))
        elif os.path.isdir(item_path):
            shutil.copytree(item_path, dest, dirs_exist_ok=True)

    lic, tier, matched = detect_license(dest)
    print(f"ingest: {pack_id} -> license={lic} (tier {tier}, matched={matched or 'none'})")
    if tier in (0, 3) or not source_url or not license_url:
        reason = (
            "Tier 3 disallowed license (blocked by policy)" if tier == 3
            else "No clear license file or missing source_url/license_url; requires human confirmation"
        )
        if not dry_run:
            append_review_queue(pack_id, reason, lic, os.path.relpath(dest, ROOT))
        print(f"  flagged in REVIEW_QUEUE.md: {reason}")
        return

    with open(MANIFEST, "r", encoding="utf-8") as f:
        manifest = json.load(f)
    if any(e.get("id") == pack_id for e in manifest.get("entries", [])):
        print(f"  manifest already contains '{pack_id}', skipping append")
        return
    entry = {
        "id": pack_id,
        "name": pack_id.replace("_", " ").title(),
        "type": asset_type,
        "source_name": source_url.split("/")[2] if "://" in source_url else "local",
        "source_url": source_url,
        "author": author or "Unknown (confirm before approval)",
        "license": lic,
        "license_url": license_url,
        "date_downloaded": datetime.date.today().isoformat(),
        "sha256": digest,
        "local_paths": [],
        "modifications": "Extracted from _inbox to _source; awaiting placement in target slot.",
        "used_in_slots": [],
        "approval": "proposed",
    }
    if not dry_run:
        manifest["entries"].append(entry)
        with open(MANIFEST, "w", encoding="utf-8") as f:
            json.dump(manifest, f, indent=2)
            f.write("\n")
    print(f"  proposed manifest entry '{pack_id}' (approval='proposed')")


def main() -> None:
    ap = argparse.ArgumentParser(description="Ingest asset packs from assets/_inbox/ into _source/ and ASSET_MANIFEST.json.")
    ap.add_argument("--source-url", default="", help="Origin download URL for ingested packs")
    ap.add_argument("--license-url", default="", help="Origin license URL for ingested packs")
    ap.add_argument("--author", default="", help="Author/creator name")
    ap.add_argument("--type", default="texture", choices=["model", "texture", "audio", "font", "icon", "hdri"])
    ap.add_argument("--dry-run", action="store_true")
    args = ap.parse_args()

    items = [
        os.path.join(INBOX, fn)
        for fn in sorted(os.listdir(INBOX))
        if not fn.startswith(".")
    ] if os.path.isdir(INBOX) else []
    if not items:
        print("ingest: assets/_inbox/ is empty (nothing to ingest)")
        return
    for item in items:
        ingest_item(item, args.source_url, args.license_url, args.author, args.type, args.dry_run)


if __name__ == "__main__":
    main()
