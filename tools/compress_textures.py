#!/usr/bin/env python3
"""Puts the models' textures into block compression in video memory.

Godot extracts a model's textures uncompressed: four to eight times the memory
they need (a *_palette is a table read texel by texel: left as it is). Run this after importing a newly derived model, then import again.
The cockpit's, seen from a metre away, get the finer kind (BC7).
--check (check_assets.sh) only names those that are not compressed.
"""
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def main() -> int:
    left = 0
    for base, _dirs, files in os.walk(os.path.join(ROOT, "assets", "models")):
        for name in files:
            path = os.path.join(base, name)
            text = open(path, encoding="utf-8").read() if name.endswith(".import") else ""
            if 'importer="texture"' not in text or "compress/mode=2" in text or "_palette." in name:
                continue
            left += 1
            if "--check" in sys.argv:
                print("FAIL: uncompressed in video memory: %s (tools/compress_textures.py)" % os.path.relpath(path, ROOT))
                continue
            bump = re.search(r"_nor_|normal", name.lower()) is not None
            for key, value in (("compress/mode", 2), ("compress/normal_map", int(bump)), ("detect_3d/compress_to", 0),
                    ("compress/high_quality", str("cockpit" in base and not bump).lower())):
                text = re.sub(r"(?m)^%s=.*$" % key, "%s=%s" % (key, value), text)
            open(path, "w", encoding="utf-8").write(text)
    if "--check" not in sys.argv:
        print("%d textures set to block compression" % left)
    return int(left > 0 and "--check" in sys.argv)


if __name__ == "__main__":
    sys.exit(main())
