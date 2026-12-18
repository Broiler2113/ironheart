#!/usr/bin/env python3
"""Generates CREDITS.md and data/art/credits.json from assets/ASSET_MANIFEST.json
(Asset Spec 4.3, 10). Pass --check in CI to verify generated outputs are up to date."""

import argparse
import json
import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MANIFEST_PATH = os.path.join(ROOT, "assets", "ASSET_MANIFEST.json")
CREDITS_MD = os.path.join(ROOT, "CREDITS.md")
CREDITS_JSON = os.path.join(ROOT, "data", "art", "credits.json")

TIER2_PREFIXES = ("CC-BY", "OFL", "SIL", "MIT", "PIXABAY", "APACHE", "BSD")


def is_attribution_required(lic: str) -> bool:
    u = lic.upper()
    if "CC0" in u or "PUBLIC DOMAIN" in u or "UNLICENSE" in u:
        return False
    return any(u.startswith(p) for p in TIER2_PREFIXES) or bool(u)


def build_outputs(manifest: dict) -> tuple[str, dict]:
    entries = sorted(manifest.get("entries", []), key=lambda e: (e.get("type", ""), e.get("id", "")))
    tier2 = [e for e in entries if is_attribution_required(e.get("license", ""))]
    tier1 = [e for e in entries if not is_attribution_required(e.get("license", ""))]

    lines = [
        "# Credits & Third-Party Asset Attributions",
        "",
        "Generated automatically from `assets/ASSET_MANIFEST.json` by `tools/gen_credits.py`.",
        "Do not edit by hand; update the manifest and re-run `python3 tools/gen_credits.py`.",
        "",
        "## Required Attributions (CC-BY, SIL OFL, Permissive)",
        "",
    ]
    if not tier2:
        lines.append("_(No Tier 2 attributed assets currently in manifest.)_")
    else:
        for e in tier2:
            lines.append(
                f"- **{e['name']}** (`{e['type']}`) — by {e['author']}. "
                f"License: [{e['license']}]({e['license_url']}). "
                f"Source: [{e['source_name']}]({e['source_url']})."
            )
            if e.get("modifications"):
                lines.append(f"  - Modifications: {e['modifications']}")

    lines.extend([
        "",
        "## Public Domain / CC0 Acknowledgments",
        "",
    ])
    if not tier1:
        lines.append("_(No CC0 assets currently in manifest.)_")
    else:
        for e in tier1:
            lines.append(
                f"- **{e['name']}** (`{e['type']}`) — by {e['author']}. "
                f"License: [{e['license']}]({e['license_url']}). "
                f"Source: [{e['source_name']}]({e['source_url']})."
            )

    lines.append("")
    md_text = "\n".join(lines)

    credits_data = {
        "schema_version": 1,
        "attributed": [
            {
                "id": e["id"],
                "name": e["name"],
                "type": e["type"],
                "author": e["author"],
                "license": e["license"],
                "license_url": e["license_url"],
                "source_name": e["source_name"],
                "source_url": e["source_url"],
                "approval": e.get("approval", "proposed"),
            }
            for e in tier2
        ],
        "cc0": [
            {
                "id": e["id"],
                "name": e["name"],
                "type": e["type"],
                "author": e["author"],
                "license": e["license"],
                "license_url": e["license_url"],
                "source_name": e["source_name"],
                "source_url": e["source_url"],
                "approval": e.get("approval", "proposed"),
            }
            for e in tier1
        ],
    }
    return md_text, credits_data


def main() -> None:
    ap = argparse.ArgumentParser(description="Generate CREDITS.md and data/art/credits.json from ASSET_MANIFEST.json.")
    ap.add_argument("--check", action="store_true", help="Exit 1 if generated credits differ from disk.")
    args = ap.parse_args()

    with open(MANIFEST_PATH, "r", encoding="utf-8") as f:
        manifest = json.load(f)
    md_text, credits_data = build_outputs(manifest)
    json_text = json.dumps(credits_data, indent=2) + "\n"

    if args.check:
        ok_md = os.path.exists(CREDITS_MD) and open(CREDITS_MD, "r", encoding="utf-8").read() == md_text
        ok_js = os.path.exists(CREDITS_JSON) and open(CREDITS_JSON, "r", encoding="utf-8").read() == json_text
        if not (ok_md and ok_js):
            print("gen_credits: CREDITS.md or data/art/credits.json is out of date with ASSET_MANIFEST.json", file=sys.stderr)
            sys.exit(1)
        print("gen_credits: credits up to date")
        return

    os.makedirs(os.path.dirname(CREDITS_JSON), exist_ok=True)
    with open(CREDITS_MD, "w", encoding="utf-8") as f:
        f.write(md_text)
    with open(CREDITS_JSON, "w", encoding="utf-8") as f:
        f.write(json_text)
    print(f"gen_credits: wrote {CREDITS_MD} and {CREDITS_JSON} ({len(manifest.get('entries', []))} entries)")


if __name__ == "__main__":
    main()
