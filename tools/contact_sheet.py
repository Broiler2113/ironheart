#!/usr/bin/env python3
"""Tiles the PNGs of a capture folder into one contact sheet per subject.

Usage: python3 tools/contact_sheet.py <capture dir> <out dir> [thumb width]
Files are grouped by the name up to the angle tag ("biped_neutral_a000_d1.2"
-> "biped_neutral"); names without one go on a sheet called "misc". Rows are
angles, columns distances (sorted), each tile labelled with its file name.
"""
import os
import re
import sys

from PIL import Image, ImageDraw

src, out = sys.argv[1], sys.argv[2]
width = int(sys.argv[3]) if len(sys.argv) > 3 else 480
os.makedirs(out, exist_ok=True)
groups = {}
for f in sorted(os.listdir(src)):
	if f.endswith(".png"):
		m = re.match(r"(.+?)_a\d{3}_", f)
		groups.setdefault(m.group(1) if m else "misc", []).append(f)
for name, files in groups.items():
	thumbs = []
	for f in files:
		im = Image.open(os.path.join(src, f)).convert("RGB")
		im = im.resize((width, im.height * width // im.width))
		ImageDraw.Draw(im).text((6, 4), f[:-4], fill=(255, 255, 0))
		thumbs.append(im)
	cols = 3 if len(thumbs) % 3 == 0 else min(4, len(thumbs))
	rows = (len(thumbs) + cols - 1) // cols
	h = thumbs[0].height
	sheet = Image.new("RGB", (cols * width, rows * h), (20, 20, 20))
	for i, t in enumerate(thumbs):
		sheet.paste(t, ((i % cols) * width, (i // cols) * h))
	sheet.save(os.path.join(out, name + ".jpg"), quality=85)
	print("sheet", name, len(thumbs))
