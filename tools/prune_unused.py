#!/usr/bin/env python3
"""Detects (and optionally removes) asset files under assets/ that are not
referenced by ASSET_MANIFEST.json or data/content_slots.json (Asset Spec 12)."""

import argparse
import json
import os

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ASSETS_DIR = os.path.join(ROOT, "assets")
MANIFEST_PATH = os.path.join(ASSETS_DIR, "ASSET_MANIFEST.json")
SLOTS_PATH = os.path.join(ROOT, "data", "content_slots.json")

IGNORED_DIRS = {"_inbox", "_source", "_review"}
IGNORED_FILES = {".gitkeep", "ASSET_MANIFEST.json", "REVIEW_QUEUE.md"}


def norm(p: str) -> str:
    return p.replace("res://", "").lstrip("/")


def main() -> None:
    ap = argparse.ArgumentParser(description="Find unused asset files outside manifest/slots.")
    ap.add_argument("--delete", action="store_true", help="Delete unreferenced files")
    args = ap.parse_args()

    referenced: set[str] = set()
    if os.path.exists(MANIFEST_PATH):
        m = json.load(open(MANIFEST_PATH, "r", encoding="utf-8"))
        for e in m.get("entries", []):
            for lp in e.get("local_paths", []):
                referenced.add(norm(lp))
    if os.path.exists(SLOTS_PATH):
        s = json.load(open(SLOTS_PATH, "r", encoding="utf-8"))
        for slot in s.get("slots", []):
            if slot.get("status") == "real":
                referenced.add(norm(slot.get("path", "")))

    unused: list[str] = []
    for base, dirs, files in os.walk(ASSETS_DIR):
        dirs[:] = [d for d in dirs if d not in IGNORED_DIRS]
        for fn in files:
            if fn in IGNORED_FILES or fn.endswith(".import") or fn.endswith(".uid"):
                continue
            rel = os.path.relpath(os.path.join(base, fn), ROOT).replace("\\", "/")
            if rel not in referenced:
                unused.append(rel)

    if not unused:
        print("prune_unused: 0 unreferenced asset files")
        return
    print(f"prune_unused: {len(unused)} unreferenced asset file(s):")
    for u in sorted(unused):
        print(f"  {u}")
        if args.delete:
            os.remove(os.path.join(ROOT, u))


if __name__ == "__main__":
    main()
