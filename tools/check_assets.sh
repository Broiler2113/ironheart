#!/usr/bin/env bash
# Asset pipeline validation (Asset Spec 4.3, 7.2, 10, 13 A0):
# - Verifies ASSET_MANIFEST.json schema, license policy (no Tier 3), and file coverage
# - Verifies CREDITS.md and data/art/credits.json are up to date with the manifest
# - Prints the content slot coverage report
# - Runs tests/unit/test_assets.gd under Godot headless
set -u
cd "$(dirname "$0")/.."
GODOT="${GODOT:-godot}"
FAIL=0

echo "--- [assets] manifest & license audit ---"
python3 - <<'PY' || FAIL=1
import json, os, sys

ROOT = os.getcwd()
ASSETS = os.path.join(ROOT, "assets")
MANIFEST = os.path.join(ASSETS, "ASSET_MANIFEST.json")
SLOTS = os.path.join(ROOT, "data", "content_slots.json")

IGNORED_DIRS = {"_inbox", "_source", "_review"}
IGNORED_FILES = {".gitkeep", "ASSET_MANIFEST.json", "REVIEW_QUEUE.md"}
TIER3_BLOCKED = ("CC-BY-NC", "CC-BY-ND", "CC-BY-SA", "GPL", "AGPL", "LGPL", "TIER3", "EDITORIAL", "UNKNOWN", "ALL RIGHTS RESERVED")
VALID_APPROVALS = {"proposed", "approved", "shipping"}
REQUIRED_FIELDS = (
    "id", "name", "type", "source_name", "source_url", "author",
    "license", "license_url", "date_downloaded", "sha256",
    "local_paths", "modifications", "used_in_slots", "approval",
    "provenance", "derived_from",
)
# Spec v2.4 1.1: shippable = sourced or derived; generated needs the small-gap
# fields and human approval (R1 gates release on it); placeholder never ships.
# The user since asked for models made in Sculta: "modelled", by the .sculta
# file its generator names.
PROVENANCE = {"sourced", "derived", "modelled", "generated", "placeholder"}

errors = []
manifest = json.load(open(MANIFEST, "r", encoding="utf-8"))
allow_nc = bool(manifest.get("allow_noncommercial", False))
entries = manifest.get("entries", [])
manifest_by_id = {}
covered_files = set()

for e in entries:
    eid = e.get("id", "<missing>")
    if eid in manifest_by_id:
        errors.append(f"duplicate manifest id: {eid}")
    manifest_by_id[eid] = e
    for field in REQUIRED_FIELDS:
        if field not in e:
            errors.append(f"manifest '{eid}' missing field '{field}'")
    if not str(e.get("source_url", "")).startswith("http"):
        errors.append(f"manifest '{eid}' missing valid source_url")
    if not str(e.get("license_url", "")).startswith("http"):
        errors.append(f"manifest '{eid}' missing valid license_url")
    if e.get("approval") not in VALID_APPROVALS:
        errors.append(f"manifest '{eid}' invalid approval '{e.get('approval')}'")
    if e.get("provenance") not in PROVENANCE:
        errors.append(f"manifest '{eid}' invalid provenance '{e.get('provenance')}'")
    if e.get("provenance") == "derived" and not e.get("derived_from"):
        errors.append(f"manifest '{eid}' is derived but lists no derived_from sources")
    if e.get("provenance") == "modelled" and not (str(e.get("generator")).endswith(".sculta") and os.path.exists(os.path.join(ROOT, e["generator"]))):
        errors.append(f"manifest '{eid}' is modelled but its generator is no .sculta file")
    lic = str(e.get("license", "")).upper()
    if any(b in lic for b in TIER3_BLOCKED):
        if not (allow_nc and "NC" in lic and "ND" not in lic and "SA" not in lic):
            errors.append(f"manifest '{eid}' uses disallowed Tier 3 license '{e.get('license')}'")
    for lp in e.get("local_paths", []):
        norm = lp.replace("res://", "").lstrip("/")
        covered_files.add(norm)
        if not os.path.exists(os.path.join(ROOT, norm)):
            errors.append(f"manifest '{eid}' local_path does not exist: {norm}")

# Every non-meta file under assets/ (excluding _inbox, _source, _review) must be in the manifest.
for base, dirs, files in os.walk(ASSETS):
    dirs[:] = [d for d in dirs if d not in IGNORED_DIRS]
    for fn in files:
        if fn in IGNORED_FILES or fn.endswith(".import") or fn.endswith(".uid"):
            continue
        rel = os.path.relpath(os.path.join(base, fn), ROOT).replace("\\", "/")
        if rel not in covered_files:
            errors.append(f"asset file not covered by ASSET_MANIFEST.json: {rel}")

# Content slots integrity
slots_doc = json.load(open(SLOTS, "r", encoding="utf-8"))
for s in slots_doc.get("slots", []):
    sid = s.get("slot_id", "<missing>")
    fb = s.get("fallback_path", "").replace("res://", "").lstrip("/")
    if not fb or not os.path.exists(os.path.join(ROOT, fb)):
        errors.append(f"slot '{sid}' missing fallback_path on disk: {fb}")
    status = s.get("status")
    if status not in ("real", "generated", "placeholder"):
        errors.append(f"slot '{sid}' invalid status '{status}'")
    shippable = all(manifest_by_id.get(mid, {}).get("provenance") in ("sourced", "derived", "modelled") for mid in s.get("manifest_ids", []))
    if status == "real" and not shippable:
        errors.append(f"slot '{sid}' is marked real but uses generated/placeholder assets")
    if status != "placeholder":
        rp = s.get("path", "").replace("res://", "").lstrip("/")
        if not rp or not os.path.exists(os.path.join(ROOT, rp)):
            errors.append(f"bound slot '{sid}' missing path on disk: {rp}")
        mids = s.get("manifest_ids", [])
        if not mids:
            errors.append(f"real slot '{sid}' must reference at least one manifest_id")
        for mid in mids:
            if mid not in manifest_by_id:
                errors.append(f"real slot '{sid}' references unknown manifest_id '{mid}'")

if errors:
    for err in errors:
        print("FAIL:", err, file=sys.stderr)
    sys.exit(1)
print(f"ok    manifest & slots ({len(entries)} manifest entries, {len(slots_doc.get('slots', []))} slots)")
PY

echo "--- [assets] no procedural art (spec v2.4 R0) ---"
python3 tools/lint_procedural.py || FAIL=1

echo "--- [assets] the kaiju's cells of hide (spec v2.9 6.1) ---"
python3 tools/validate_shell.py || FAIL=1
python3 tools/validate_fracture.py || FAIL=1

echo "--- [assets] model textures are compressed in video memory ---"
python3 tools/compress_textures.py --check || FAIL=1

echo "--- [assets] small-gap policy (spec v2.4 R1) ---"
python3 tools/asset_policy.py --selftest || FAIL=1
python3 tools/asset_policy.py || FAIL=1

echo "--- [assets] credits freshness ---"
python3 tools/gen_credits.py --check || FAIL=1

echo "--- [assets] coverage report ---"
"$GODOT" --headless --path . --script res://tools/asset_coverage.gd || FAIL=1

echo "--- [assets] Godot asset unit tests ---"
BAD='SCRIPT ERROR|^ERROR|^WARNING|USER ERROR|USER WARNING|Parse Error|leaked at exit|still in use at exit'
LOG="${TMPDIR:-/tmp}/ironheart-check/assets_unit.log"
mkdir -p "$(dirname "$LOG")"
"$GODOT" --headless --path . -s addons/gut/gut_cmdln.gd -gconfig=res://.gutconfig.json -gselect=test_assets >"$LOG" 2>&1
EC=$?
BAD_OUT=$(grep -E "$BAD" "$LOG" | head -20)
if [ $EC -ne 0 ] || [ -n "$BAD_OUT" ]; then
	echo "FAIL  test_assets (exit $EC) - see $LOG"
	[ -n "$BAD_OUT" ] && echo "$BAD_OUT"
	tail -20 "$LOG"
	FAIL=1
else
	echo "ok    test_assets"
fi

exit $FAIL
