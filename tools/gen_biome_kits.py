#!/usr/bin/env python3
"""Milestone A9: Blender 4.0.2 headless generator for IRONHEART nature & biome kits.

Run via:
  /usr/bin/blender --background --python tools/gen_biome_kits.py

Exports 12 low-poly glTF 2.0 (.glb) assets under assets/models/nature/:
  Trees (<1200 tris, with LOD_Billboard distant card):
    tree_conifer.glb, tree_broadleaf.glb, tree_burned.glb,
    tree_snow_pine.glb, tree_swamp_cypress.glb
  Landmarks & terrain props (<2500 tris):
    rock_cliff_pillar.glb, rock_boulder_cluster.glb, biome_volcanic_vent.glb,
    biome_oil_derrick.glb, biome_village_hut.glb, biome_dam_buttress.glb,
    biome_ice_floe.glb

Registers `authored_biome_kits` (CC0-1.0) in assets/ASSET_MANIFEST.json and
marks all 8 inland biome slots `real` in data/content_slots.json.
"""

import hashlib
import json
import math
import random
from pathlib import Path

import bmesh
import bpy
from mathutils import Euler, Matrix, Vector

ROOT = Path(__file__).resolve().parent.parent
OUT_DIR = ROOT / "assets" / "models" / "nature"
MANIFEST_PATH = ROOT / "assets" / "ASSET_MANIFEST.json"
SLOTS_PATH = ROOT / "data" / "content_slots.json"


def clear_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def make_mat(name: str, color: tuple, roughness: float = 0.85, metallic: float = 0.0, emission: tuple = None):
    m = bpy.data.materials.get(name)
    if m is None:
        m = bpy.data.materials.new(name=name)
        m.use_nodes = True
        bsdf = m.node_tree.nodes.get("Principled BSDF")
        bsdf.inputs["Base Color"].default_value = (*color, 1.0)
        bsdf.inputs["Roughness"].default_value = roughness
        bsdf.inputs["Metallic"].default_value = metallic
        if emission is not None:
            bsdf.inputs["Emission Color"].default_value = (*emission, 1.0)
            bsdf.inputs["Emission Strength"].default_value = 2.8
    return m


def g2b(x: float, y_up: float, z_back: float) -> Vector:
    # Godot (x, y_up, z_back) -> Blender (x, -z_back, y_up) for glTF export_yup=True
    return Vector((x, -z_back, y_up))


def add_empty(name: str, loc=(0, 0, 0), parent=None):
    ob = bpy.data.objects.new(name, None)
    bpy.context.scene.collection.objects.link(ob)
    ob.location = g2b(*loc)
    if parent is not None:
        ob.parent = parent
    return ob


def finish_mesh(name: str, bm: bmesh.types.BMesh, mat, parent=None, loc=(0, 0, 0)):
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    ob = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(ob)
    ob.location = g2b(*loc)
    ob.data.materials.append(mat)
    if parent is not None:
        ob.parent = parent
    return ob


def add_cylinder(bm, r_bot, r_top, height, segs=8, center=(0, 0, 0), rot_deg=(0, 0, 0)):
    rot = Euler((math.radians(rot_deg[0]), math.radians(rot_deg[2]), math.radians(rot_deg[1])), "XYZ").to_matrix().to_4x4()
    mat = Matrix.Translation(g2b(*center)) @ rot
    bmesh.ops.create_cone(
        bm,
        cap_ends=True,
        cap_tris=False,
        segments=segs,
        radius1=r_bot,
        radius2=r_top,
        depth=height,
        matrix=mat,
    )


def add_box(bm, sx, sy, sz, center=(0, 0, 0), rot_deg=(0, 0, 0)):
    rot = Euler((math.radians(rot_deg[0]), math.radians(rot_deg[2]), math.radians(rot_deg[1])), "XYZ").to_matrix().to_4x4()
    scl = Matrix.Diagonal((sx, sz, sy, 1.0))
    mat = Matrix.Translation(g2b(*center)) @ rot @ scl
    bmesh.ops.create_cube(bm, size=1.0, matrix=mat)


def add_icosphere(bm, radius, subdiv=1, scale=(1, 1, 1), center=(0, 0, 0), jitter=0.0, seed=1):
    rng = random.Random(seed)
    res = bmesh.ops.create_icosphere(bm, subdivisions=subdiv, radius=radius)
    verts = res["verts"]
    c = g2b(*center)
    for v in verts:
        j = 1.0 + rng.uniform(-jitter, jitter) if jitter > 0.0 else 1.0
        v.co = Vector((v.co.x * scale[0] * j, v.co.y * scale[2] * j, v.co.z * scale[1] * j)) + c


def add_billboard_card(parent, width: float, height: float, mat):
    # Crossed low-poly LOD_Billboard card (4 tris) for distant forest silhouettes
    bm = bmesh.new()
    for ang in (0.0, math.pi * 0.5):
        ca, sa = math.cos(ang), math.sin(ang)
        hw = width * 0.5
        v0 = bm.verts.new(g2b(-hw * ca, 0.0, -hw * sa))
        v1 = bm.verts.new(g2b(hw * ca, 0.0, hw * sa))
        v2 = bm.verts.new(g2b(hw * ca, height, hw * sa))
        v3 = bm.verts.new(g2b(-hw * ca, height, -hw * sa))
        bm.faces.new((v0, v1, v2, v3))
    ob = finish_mesh("LOD_Billboard", bm, mat, parent=parent)
    return ob


def export_glb(filename: str) -> str:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    out = OUT_DIR / filename
    bpy.ops.export_scene.gltf(
        filepath=str(out),
        export_format="GLB",
        export_yup=True,
        export_apply=True,
        export_materials="EXPORT",
    )
    tris = sum(len(o.data.polygons) * 2 for o in bpy.data.objects if o.type == "MESH")
    print(f"exported {out.relative_to(ROOT)} (~{tris} tris)")
    return f"assets/models/nature/{filename}"


def build_tree_conifer(snow: bool = False):
    clear_scene()
    root = add_empty("Visual")
    bark = make_mat("bark", (0.28, 0.19, 0.12), 0.92)
    foliage = make_mat("canopy", (0.78, 0.85, 0.90) if snow else (0.16, 0.30, 0.14), 0.88)

    bm_t = bmesh.new()
    add_cylinder(bm_t, 0.45, 0.18, 4.2, segs=7, center=(0, 2.1, 0))
    finish_mesh("Trunk", bm_t, bark, parent=root)

    bm_c = bmesh.new()
    tiers = [(2.9, 0.3, 3.2, 3.4), (2.3, 0.25, 2.8, 5.4), (1.7, 0.2, 2.4, 7.1), (1.1, 0.06, 2.0, 8.6)]
    for r0, r1, h, cy in tiers:
        add_cylinder(bm_c, r0, r1, h, segs=7, center=(0, cy, 0))
    finish_mesh("Canopy", bm_c, foliage, parent=root)
    add_billboard_card(root, 4.4, 9.4, foliage)
    return export_glb("tree_snow_pine.glb" if snow else "tree_conifer.glb")


def build_tree_broadleaf():
    clear_scene()
    root = add_empty("Visual")
    bark = make_mat("bark", (0.30, 0.22, 0.15), 0.92)
    foliage = make_mat("canopy", (0.22, 0.36, 0.16), 0.85)

    bm_t = bmesh.new()
    add_cylinder(bm_t, 0.55, 0.28, 4.8, segs=7, center=(0, 2.4, 0))
    add_cylinder(bm_t, 0.25, 0.12, 2.6, segs=6, center=(0.9, 4.8, 0.2), rot_deg=(0, 0, -32))
    add_cylinder(bm_t, 0.24, 0.12, 2.4, segs=6, center=(-0.8, 4.6, -0.3), rot_deg=(12, 0, 28))
    finish_mesh("Trunk", bm_t, bark, parent=root)

    bm_c = bmesh.new()
    clusters = [(0.0, 6.8, 0.0, 2.6), (1.7, 5.8, 0.5, 1.9), (-1.6, 5.9, -0.5, 2.0), (0.3, 6.0, -1.5, 1.8), (-0.4, 7.6, 0.8, 1.6)]
    for i, (x, y, z, r) in enumerate(clusters):
        add_icosphere(bm_c, r, subdiv=1, scale=(1.1, 0.85, 1.1), center=(x, y, z), jitter=0.18, seed=10 + i)
    finish_mesh("Canopy", bm_c, foliage, parent=root)
    add_billboard_card(root, 5.4, 9.2, foliage)
    return export_glb("tree_broadleaf.glb")


def build_tree_burned():
    clear_scene()
    root = add_empty("Visual")
    char = make_mat("charred_bark", (0.11, 0.10, 0.09), 0.96)
    ember = make_mat("ash_crown", (0.22, 0.18, 0.15), 0.94)

    bm_t = bmesh.new()
    add_cylinder(bm_t, 0.55, 0.22, 7.2, segs=7, center=(0, 3.6, 0), rot_deg=(3, 0, -4))
    add_cylinder(bm_t, 0.22, 0.06, 3.4, segs=6, center=(1.2, 5.6, 0.3), rot_deg=(8, 0, -42))
    add_cylinder(bm_t, 0.20, 0.05, 3.0, segs=6, center=(-1.1, 4.9, -0.4), rot_deg=(-12, 0, 38))
    add_cylinder(bm_t, 0.16, 0.04, 2.4, segs=5, center=(0.2, 6.8, -0.9), rot_deg=(35, 0, 6))
    finish_mesh("Trunk", bm_t, char, parent=root)

    bm_c = bmesh.new()
    add_cylinder(bm_c, 0.14, 0.03, 1.8, segs=5, center=(-0.6, 7.2, 0.7), rot_deg=(-28, 0, 22))
    add_cylinder(bm_c, 0.12, 0.03, 1.6, segs=5, center=(0.9, 6.6, -0.3), rot_deg=(15, 0, -35))
    finish_mesh("Branches", bm_c, ember, parent=root)
    add_billboard_card(root, 3.6, 8.2, char)
    return export_glb("tree_burned.glb")


def build_tree_swamp_cypress():
    clear_scene()
    root = add_empty("Visual")
    bark = make_mat("bark", (0.24, 0.20, 0.14), 0.93)
    moss = make_mat("canopy", (0.20, 0.29, 0.16), 0.88)

    bm_t = bmesh.new()
    # Flared buttress root trunk + cypress knees
    add_cylinder(bm_t, 1.15, 0.38, 2.6, segs=7, center=(0, 1.3, 0))
    add_cylinder(bm_t, 0.42, 0.20, 5.2, segs=7, center=(0, 5.0, 0))
    for k in range(4):
        ang = k * math.pi * 0.5 + 0.4
        add_cylinder(bm_t, 0.22, 0.07, 1.4, segs=5, center=(math.cos(ang) * 1.4, 0.7, math.sin(ang) * 1.4))
    finish_mesh("Trunk", bm_t, bark, parent=root)

    bm_c = bmesh.new()
    for i, (x, y, z, rx, ry) in enumerate([(0, 7.6, 0, 3.2, 1.3), (1.9, 6.7, 0.6, 1.9, 1.0), (-1.8, 6.9, -0.5, 2.0, 1.1)]):
        add_icosphere(bm_c, 1.0, subdiv=1, scale=(rx, ry, rx * 0.9), center=(x, y, z), jitter=0.16, seed=40 + i)
    finish_mesh("Canopy", bm_c, moss, parent=root)
    add_billboard_card(root, 5.8, 9.0, moss)
    return export_glb("tree_swamp_cypress.glb")


def build_rock_cliff_pillar():
    clear_scene()
    root = add_empty("Visual")
    rock = make_mat("cliff_rock", (0.36, 0.34, 0.32), 0.96)
    bm = bmesh.new()
    add_cylinder(bm, 6.2, 3.2, 18.0, segs=8, center=(0, 9.0, 0))
    add_icosphere(bm, 4.8, subdiv=2, scale=(1.1, 1.8, 0.9), center=(1.8, 6.5, -1.2), jitter=0.22, seed=51)
    add_icosphere(bm, 3.6, subdiv=1, scale=(1.2, 1.4, 1.1), center=(-2.2, 12.0, 1.0), jitter=0.20, seed=52)
    finish_mesh("CliffMesh", bm, rock, parent=root)
    return export_glb("rock_cliff_pillar.glb")


def build_rock_boulder_cluster():
    clear_scene()
    root = add_empty("Visual")
    rock = make_mat("boulder_rock", (0.34, 0.33, 0.31), 0.95)
    bm = bmesh.new()
    boulders = [(0.0, 2.1, 0.0, 3.2, (1.2, 0.85, 1.0)), (3.2, 1.2, 1.1, 2.1, (1.0, 0.75, 1.2)), (-2.8, 1.4, -0.8, 2.3, (1.1, 0.8, 0.9)), (0.6, 0.8, -2.6, 1.5, (1.0, 0.65, 1.1))]
    for i, (x, y, z, r, sc) in enumerate(boulders):
        add_icosphere(bm, r, subdiv=1, scale=sc, center=(x, y, z), jitter=0.24, seed=60 + i)
    finish_mesh("BoulderMesh", bm, rock, parent=root)
    return export_glb("rock_boulder_cluster.glb")


def build_biome_volcanic_vent():
    clear_scene()
    root = add_empty("Visual")
    basalt = make_mat("basalt_rock", (0.14, 0.13, 0.13), 0.94)
    lava = make_mat("lava_glow", (1.0, 0.36, 0.05), 0.55, 0.0, emission=(1.0, 0.32, 0.04))

    bm = bmesh.new()
    # Jagged volcanic caldera cone matching BiomeWorld's 12m base -> 4m top x 10m height
    add_cylinder(bm, 12.0, 4.4, 10.0, segs=12, center=(0, 5.0, 0))
    for k in range(6):
        ang = k * math.pi / 3.0
        add_icosphere(bm, 3.8, subdiv=1, scale=(1.1, 1.5, 0.9), center=(math.cos(ang) * 7.8, 3.2, math.sin(ang) * 7.8), jitter=0.22, seed=70 + k)
    for k in range(8):
        ang = k * math.pi * 0.25
        add_box(bm, 1.8, 2.6, 1.5, center=(math.cos(ang) * 4.2, 9.8, math.sin(ang) * 4.2), rot_deg=(14, math.degrees(ang), 8))
    finish_mesh("Caldera", bm, basalt, parent=root)

    bm_l = bmesh.new()
    add_cylinder(bm_l, 3.6, 3.6, 0.6, segs=12, center=(0, 9.4, 0))
    finish_mesh("LavaCore", bm_l, lava, parent=root)
    return export_glb("biome_volcanic_vent.glb")


def build_biome_oil_derrick():
    clear_scene()
    root = add_empty("Visual")
    steel = make_mat("steel_rust", (0.30, 0.26, 0.22), 0.65, 0.65)
    trim = make_mat("hazard_yellow", (0.76, 0.54, 0.12), 0.55, 0.20)

    bm = bmesh.new()
    # Base pad + 4 angled lattice legs + crown platform
    add_box(bm, 8.0, 0.8, 8.0, center=(0, 0.4, 0))
    for sx in (-1, 1):
        for sz in (-1, 1):
            add_box(bm, 0.55, 22.0, 0.55, center=(sx * 2.4, 11.2, sz * 2.4), rot_deg=(-sz * 6.5, 0, sx * 6.5))
    for y in (5.0, 10.5, 16.0, 21.0):
        w = 6.2 - (y / 22.0) * 3.2
        add_box(bm, w, 0.45, 0.45, center=(0, y, w * 0.5))
        add_box(bm, w, 0.45, 0.45, center=(0, y, -w * 0.5))
        add_box(bm, 0.45, 0.45, w, center=(w * 0.5, y, 0))
        add_box(bm, 0.45, 0.45, w, center=(-w * 0.5, y, 0))
    add_box(bm, 3.6, 0.8, 3.6, center=(0, 22.0, 0))
    finish_mesh("DerrickFrame", bm, steel, parent=root)

    bm_p = bmesh.new()
    # Pumpjack walking beam & horsehead
    add_box(bm_p, 8.5, 0.9, 1.0, center=(0, 6.4, 0), rot_deg=(0, 0, 14))
    add_box(bm_p, 1.2, 2.8, 1.4, center=(4.2, 7.2, 0))
    finish_mesh("PumpBeam", bm_p, trim, parent=root)
    return export_glb("biome_oil_derrick.glb")


def build_biome_village_hut():
    clear_scene()
    root = add_empty("Visual")
    wall = make_mat("timber_wall", (0.42, 0.34, 0.25), 0.90)
    roof = make_mat("shingle_roof", (0.28, 0.21, 0.17), 0.88)

    bm_w = bmesh.new()
    add_box(bm_w, 7.2, 4.2, 5.4, center=(0, 2.1, 0))
    add_box(bm_w, 1.1, 2.6, 1.1, center=(2.2, 5.4, -1.2))  # chimney
    finish_mesh("Walls", bm_w, wall, parent=root)

    bm_r = bmesh.new()
    # Pitched gable roof slabs
    add_box(bm_r, 8.2, 0.4, 4.2, center=(0, 5.1, 1.55), rot_deg=(32, 0, 0))
    add_box(bm_r, 8.2, 0.4, 4.2, center=(0, 5.1, -1.55), rot_deg=(-32, 0, 0))
    finish_mesh("Roof", bm_r, roof, parent=root)
    return export_glb("biome_village_hut.glb")


def build_biome_dam_buttress():
    clear_scene()
    root = add_empty("Visual")
    conc = make_mat("dam_concrete", (0.50, 0.51, 0.50), 0.92)
    bm = bmesh.new()
    # Sloped heavy hydroelectric concrete pier + spillway crest
    add_box(bm, 6.0, 26.0, 10.0, center=(0, 13.0, 0))
    add_box(bm, 5.4, 24.0, 8.0, center=(0, 11.0, 5.6), rot_deg=(22, 0, 0))
    add_box(bm, 7.2, 2.4, 12.0, center=(0, 26.2, -0.5))
    finish_mesh("Buttress", bm, conc, parent=root)
    return export_glb("biome_dam_buttress.glb")


def build_biome_ice_floe():
    clear_scene()
    root = add_empty("Visual")
    ice = make_mat("glacial_ice", (0.68, 0.82, 0.90), 0.24)
    bm = bmesh.new()
    # Fractured jagged ice ridge
    add_box(bm, 9.0, 2.2, 6.5, center=(0, 1.1, 0), rot_deg=(4, 15, -3))
    add_box(bm, 5.0, 4.8, 3.2, center=(1.4, 2.8, -0.8), rot_deg=(-18, -22, 16))
    add_box(bm, 4.2, 3.6, 2.8, center=(-2.2, 2.2, 1.0), rot_deg=(14, 34, -12))
    finish_mesh("IceRidge", bm, ice, parent=root)
    return export_glb("biome_ice_floe.glb")


BIOME_SLOT_TO_FILE = {
    "biome.city.kit": "tree_broadleaf.glb",
    "biome.dam.kit": "biome_dam_buttress.glb",
    "biome.desert.kit": "biome_oil_derrick.glb",
    "biome.forest.kit": "tree_conifer.glb",
    "biome.mountains.kit": "rock_cliff_pillar.glb",
    "biome.swamp.kit": "tree_swamp_cypress.glb",
    "biome.tundra.kit": "biome_ice_floe.glb",
    "biome.volcanic.kit": "biome_volcanic_vent.glb",
}


def main():
    files_rel = [
        build_tree_conifer(snow=False),
        build_tree_conifer(snow=True),
        build_tree_broadleaf(),
        build_tree_burned(),
        build_tree_swamp_cypress(),
        build_rock_cliff_pillar(),
        build_rock_boulder_cluster(),
        build_biome_volcanic_vent(),
        build_biome_oil_derrick(),
        build_biome_village_hut(),
        build_biome_dam_buttress(),
        build_biome_ice_floe(),
    ]

    h = hashlib.sha256()
    for rel in sorted(files_rel):
        h.update((ROOT / rel).read_bytes())

    manifest = json.loads(MANIFEST_PATH.read_text(encoding="utf-8"))
    entries = [e for e in manifest["entries"] if e["id"] != "authored_biome_kits"]
    entries.append({
        "id": "authored_biome_kits",
        "name": "IRONHEART Inland Biome Nature & Landmark Kit (12 GLBs)",
        "type": "model",
        "source_name": "IRONHEART Project (Blender 4.0.2 bpy Authoring)",
        "source_url": "https://github.com/Broiler2113/ironheart/blob/v2.1-and-assets/tools/gen_biome_kits.py",
        "author": "IRONHEART Project",
        "license": "CC0-1.0",
        "license_url": "https://creativecommons.org/publicdomain/zero/1.0/",
        "date_downloaded": "2026-12-16",
        "sha256": h.hexdigest(),
        "local_paths": sorted(files_rel),
        "modifications": "5 low-poly inland tree variants with LOD_Billboard cards plus 7 terrain/biome landmark GLBs (volcanic caldera vent, desert oil derrick, mountain cliff pillar, boulder cluster, rural village hut, dam buttress, glacial ice ridge).",
        "used_in_slots": sorted(BIOME_SLOT_TO_FILE.keys()),
        "approval": "approved",
    })
    entries.sort(key=lambda e: e["id"])
    manifest["entries"] = entries
    MANIFEST_PATH.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")

    slots_doc = json.loads(SLOTS_PATH.read_text(encoding="utf-8"))
    updated = 0
    for slot in slots_doc["slots"]:
        if slot["category"] == "biomes":
            fname = BIOME_SLOT_TO_FILE[slot["slot_id"]]
            slot["path"] = f"res://assets/models/nature/{fname}"
            slot["status"] = "real"
            slot["manifest_ids"] = ["authored_biome_kits", "ph_rock_face_03", "ph_snow_02", "ph_volcanic_rock_tiles", "ph_brown_mud_02", "ph_sand_01", "ph_sparse_grass"]
            updated += 1
    SLOTS_PATH.write_text(json.dumps(slots_doc, indent=2) + "\n", encoding="utf-8")
    print(f"updated content_slots.json: biomes={updated}")


if __name__ == "__main__":
    main()
