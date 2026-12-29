#!/usr/bin/env python3
"""Spec v2.4 R0: no procedural art or audio in shipping paths.

Scans scene/resource files (scenes/, assets/, data/) for banned classes
(v2.4 1.3) and GDScript (scripts/, autoload/) for code that builds them.
Every hit must be covered by tools/procedural_allowlist.txt
("path<TAB>token<TAB>count"). The list may only shrink: a count above the
allowlisted one fails, a count below it asks for the list to be lowered,
and the total may never exceed BASELINE.

  tools/lint_procedural.py            check (exit 1 on failure)
  tools/lint_procedural.py --report   inventory by category (markdown)
  tools/lint_procedural.py --write    rewrite the allowlist from the scan
"""
import collections
import os
import re
import sys

ROOT = os.getcwd()  # run from the repo root (check_assets.sh does)
ALLOWLIST = os.path.join(ROOT, "tools", "procedural_allowlist.txt")
# Total allowlisted hits: 304 when R0 landed, 0 since R10.
BASELINE = 0

# token -> category. Tokens are matched as whole words in resources and as
# constructor/helper calls in scripts.
RESOURCE_TOKENS = {
    "BoxMesh": "primitive_mesh", "SphereMesh": "primitive_mesh",
    "CapsuleMesh": "primitive_mesh", "CylinderMesh": "primitive_mesh",
    "PlaneMesh": "primitive_mesh", "PrismMesh": "primitive_mesh",
    "TorusMesh": "primitive_mesh", "TextMesh": "primitive_mesh",
    "PlaceholderMesh": "placeholder", "PlaceholderTexture2D": "placeholder",
    "ProceduralSkyMaterial": "sky", "PhysicalSkyMaterial": "sky",
    "AudioStreamGenerator": "audio", "NoiseTexture2D": "noise_texture",
    "NoiseTexture3D": "noise_texture", "GradientTexture1D": "gradient_texture",
    "GradientTexture2D": "gradient_texture",
}
CSG = re.compile(r"\bCSG\w+3D\b")
SCRIPT_PATTERNS = [(re.compile(r"\b%s\.new\(" % t), t, c) for t, c in RESOURCE_TOKENS.items()] + [
    (re.compile(r"\bCSG\w+3D\.new\("), "CSG", "csg"),
    (re.compile(r"\bMeshUtil\.(box|cylinder|sphere|capsule|torus|plane)\("), "MeshUtil.primitive", "primitive_mesh"),
    (re.compile(r"\b(SurfaceTool|ImmediateMesh)\.new\("), "code_geometry", "code_geometry"),
    (re.compile(r"\bMeshUtil\.(mat|unshaded)\("), "MeshUtil.flat_material", "flat_material"),
    (re.compile(r"\bStandardMaterial3D\.new\("), "StandardMaterial3D", "flat_material"),
    (re.compile(r"\bAudioStreamWAV\.new\("), "AudioStreamWAV", "audio"),
    (re.compile(r"\bdraw_(line|rect|arc|circle|polyline|polygon|colored_polygon|multiline|dashed_line)\("), "draw_call", "hud_draw"),
]
# Technical uses (v2.4 1.2/1.3): particle billboards, trails, fog volumes and
# collision shapes are not matched at all; these few are, up to so many hits.
RAMP = "a colour ramp the grading reads (1.2)"
TECHNICAL = {
    ("autoload/vfx_manager.gd", "PlaneMesh"): (1, "the quad settled decals are drawn on, in their sourced textures"),
    ("autoload/vfx_manager.gd", "StandardMaterial3D"): (1, "puts the decal's sourced textures on that quad"),
    ("scripts/mech/cockpit.gd", "StandardMaterial3D"): (1, "shows a console screen's viewport"),
    ("scripts/util/mesh_util.gd", "StandardMaterial3D"): (1, "pbr_mat: a real texture set"),
    ("scripts/util/mesh_util.gd", "code_geometry"): (2, "merges the pieces of real models"),
    ("scripts/vfx/effect_library.gd", "GradientTexture1D"): (1, "particles' colour over their life (1.2)"),
    ("scripts/vfx/effect_library.gd", "StandardMaterial3D"): (1, "puts sourced sprites on particle billboards"),
    ("scripts/world/ground.gd", "PlaneMesh"): (1, "the land's shape; its surface is the sourced ground arrays"),
    ("scripts/voice/sam_synth.gd", "AudioStreamWAV"): (1, "SAM speech, spec v2.6's one exception (docs/LICENSE_EXCEPTIONS.md)"),
    **{("data/art/grading/%s.tres" % t, "GradientTexture1D"): (1, RAMP)
       for t in ("dawn", "day", "dusk", "night", "overcast", "storm")},
}
SCAN_RES = ("scenes", "assets", "data")
SCAN_GD = ("scripts", "autoload")
SKIP = ("scenes/lookdev", "scripts/lookdev", "scripts/dev", "scenes/dev",
        "assets/_inbox", "assets/_source", "assets/_review", "autoload/debug_overlay.gd")
CATEGORY_PLAN = {
    "primitive_mesh": "real or kitbashed models (R5-R9)",
    "code_geometry": "real meshes; runtime merging of real pieces stays (derived)",
    "csg": "real models",
    "placeholder": "real assets",
    "sky": "Poly Haven HDRI skies (R3)",
    "audio": "real recordings (R2)",
    "noise_texture": "sourced textures, or utility-only use",
    "gradient_texture": "utility ramps only (particle colour), or sourced textures",
    "flat_material": "master materials with real PBR sets (R3)",
    "hud_draw": "real UI kit art; shaders keep scanline/glow/glitch (R4)",
}


def scan():
    hits = collections.Counter()
    for top in SCAN_RES + SCAN_GD:
        for dirpath, _dirs, files in os.walk(os.path.join(ROOT, top)):
            for f in files:
                path = os.path.relpath(os.path.join(dirpath, f), ROOT)
                if path.startswith(SKIP):
                    continue
                if f.endswith((".tscn", ".tres")) and top in SCAN_RES:
                    text = open(os.path.join(ROOT, path), encoding="utf-8", errors="replace").read()
                    for t in RESOURCE_TOKENS:
                        n = len(re.findall(r'type="%s"' % t, text))
                        if n:
                            hits[(path, t)] += n
                    n = len(CSG.findall(text))
                    if n:
                        hits[(path, "CSG")] += n
                elif f.endswith(".gd") and top in SCAN_GD:
                    for line in open(os.path.join(ROOT, path), encoding="utf-8"):
                        code = line.split("#", 1)[0]
                        for rx, token, _cat in SCRIPT_PATTERNS:
                            n = len(rx.findall(code))
                            if n:
                                hits[(path, token)] += n
    return +(hits - collections.Counter({k: n for k, (n, _why) in TECHNICAL.items()}))


def category(token):
    if token in RESOURCE_TOKENS:
        return RESOURCE_TOKENS[token]
    for _rx, t, c in SCRIPT_PATTERNS:
        if t == token:
            return c
    return "csg"


def load_allowlist():
    allowed = {}
    if os.path.exists(ALLOWLIST):
        for line in open(ALLOWLIST, encoding="utf-8"):
            line = line.strip()
            if line and not line.startswith("#"):
                path, token, count = line.split("\t")
                allowed[(path, token)] = int(count)
    return allowed


def main():
    hits = scan()
    if "--write" in sys.argv:
        with open(ALLOWLIST, "w", encoding="utf-8") as out:
            out.write("# Known procedural-art hits (spec v2.4 R0). Generated by\n"
                      "# tools/lint_procedural.py --write. May only shrink; empty at R10.\n")
            for (path, token), n in sorted(hits.items()):
                out.write("%s\t%s\t%d\n" % (path, token, n))
        print("wrote %d entries, %d hits" % (len(hits), sum(hits.values())))
        return 0
    if "--report" in sys.argv:
        by_cat = collections.defaultdict(collections.Counter)
        for (path, token), n in hits.items():
            by_cat[category(token)][path] += n
        print("| Category | Hits | Files | Replacement |\n|---|---|---|---|")
        for cat in sorted(by_cat, key=lambda c: -sum(by_cat[c].values())):
            print("| %s | %d | %d | %s |" % (cat, sum(by_cat[cat].values()), len(by_cat[cat]), CATEGORY_PLAN[cat]))
        for cat in sorted(by_cat):
            print("\n**%s**: %s" % (cat, ", ".join("`%s` (%d)" % (p, n) for p, n in by_cat[cat].most_common())))
        return 0
    allowed = load_allowlist()
    errors = []
    for key, n in sorted(hits.items()):
        cap = allowed.get(key, 0)
        if n > cap:
            errors.append("%s: %s x%d (allowlisted %d): new procedural art" % (key[0], key[1], n, cap))
    for key, cap in sorted(allowed.items()):
        if hits.get(key, 0) < cap:
            errors.append("%s: %s now x%d, allowlist says %d: lower it" % (key[0], key[1], hits.get(key, 0), cap))
    total = sum(allowed.values())
    if total > BASELINE:
        errors.append("allowlist grew: %d > baseline %d" % (total, BASELINE))
    for e in errors:
        print("FAIL " + e)
    print("procedural lint: %d hits in %d places, allowlist %d/%d" % (sum(hits.values()), len(hits), total, BASELINE))
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
