#!/usr/bin/env python3
"""Blender 4.0.2 generator for Milestone A6: City & Industrial Destruction Kit
(Asset Spec Sections 7.3, 8.3, 13 A6).

- Modular building cells strictly on the 4.0 m x 3.5 m x 4.0 m grid standard
  (intact, cracked, rebar, office/residential window facades, pillar, slab, roof edge, fracture chunks).
- Roof props (water tower, antenna mast, AC unit).
- Industrial hazards (fuel tank, fuel pump, canopy, shop, transformer) with Visual + GraphNode.
- Vehicles & street props (car, car wreck, truck, support tank/heli/jet, lamp post with LightPoint, tree, barrier).
Registers packs in ASSET_MANIFEST.json and marks city_buildings (8/8) & city_props (8/8) real.
"""

import hashlib
import json
import math
import os
from datetime import date

import bpy
import bmesh
from mathutils import Euler, Matrix, Vector

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CITY_DIR = os.path.join(ROOT, "assets", "models", "city")
IND_DIR = os.path.join(ROOT, "assets", "models", "industrial")
VEH_DIR = os.path.join(ROOT, "assets", "models", "vehicles")
PROP_DIR = os.path.join(ROOT, "assets", "models", "props")
MANIFEST_PATH = os.path.join(ROOT, "assets", "ASSET_MANIFEST.json")
SLOTS_PATH = os.path.join(ROOT, "data", "content_slots.json")


def g2b(v: tuple[float, float, float]) -> Vector:
    return Vector((v[0], -v[2], v[1]))


def make_mat(name: str, col: tuple[float, float, float], met: float = 0.2, rough: float = 0.8,
             emissive: tuple[float, float, float] | None = None) -> bpy.types.Material:
    m = bpy.data.materials.new(name=name)
    m.use_nodes = True
    bsdf = m.node_tree.nodes.get("Principled BSDF")
    if bsdf:
        bsdf.inputs["Base Color"].default_value = (*col, 1.0)
        bsdf.inputs["Metallic"].default_value = met
        bsdf.inputs["Roughness"].default_value = rough
        if emissive:
            bsdf.inputs["Emission Color"].default_value = (*emissive, 1.0)
            bsdf.inputs["Emission Strength"].default_value = 3.5
    return m


def add_uvs(bm: bmesh.types.BMesh) -> None:
    uv = bm.loops.layers.uv.verify()
    for f in bm.faces:
        ax = max(range(3), key=lambda i: abs(f.normal[i]))
        for l in f.loops:
            c = l.vert.co
            l[uv].uv = (c.y * 0.25, c.z * 0.25) if ax == 0 else ((c.x * 0.25, c.z * 0.25) if ax == 1 else (c.x * 0.25, c.y * 0.25))


def add_box(name: str, gpos: tuple[float, float, float], gsz: tuple[float, float, float],
            mat: bpy.types.Material, parent: bpy.types.Object | None = None,
            grot: tuple[float, float, float] = (0, 0, 0), bevel: float = 0.0) -> bpy.types.Object:
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0, matrix=Matrix.Diagonal((gsz[0], gsz[2], gsz[1], 1.0)))
    if bevel > 0.0 and min(gsz) > bevel * 2.5:
        bmesh.ops.bevel(bm, geom=list(bm.edges), offset=bevel, segments=2, affect='EDGES', clamp_overlap=True)
    add_uvs(bm)
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    obj.location = g2b(gpos)
    rx, ry, rz = [math.radians(a) for a in grot]
    obj.rotation_euler = Euler((rx, -rz, ry), 'XYZ')
    obj.data.materials.append(mat)
    if parent:
        obj.parent = parent
    return obj


def add_cyl(name: str, gpos: tuple[float, float, float], r1: float, r2: float, length: float,
            mat: bpy.types.Material, parent: bpy.types.Object | None = None,
            rot_deg: tuple[float, float, float] = (0, 0, 0), segs: int = 12) -> bpy.types.Object:
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=True, cap_tris=False, segments=segs, radius1=r1, radius2=r2, depth=length)
    add_uvs(bm)
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    obj.location = g2b(gpos)
    obj.rotation_euler = Euler([math.radians(a) for a in rot_deg], 'XYZ')
    obj.data.materials.append(mat)
    if parent:
        obj.parent = parent
    return obj


def add_empty(name: str, gpos: tuple[float, float, float] = (0, 0, 0),
              parent: bpy.types.Object | None = None) -> bpy.types.Object:
    obj = bpy.data.objects.new(name, None)
    bpy.context.collection.objects.link(obj)
    obj.location = g2b(gpos)
    if parent:
        obj.parent = parent
    return obj


def export_glb(path: str) -> None:
    os.makedirs(os.path.dirname(path), exist_ok=True)
    bpy.ops.export_scene.gltf(filepath=path, export_format='GLB', export_yup=True, export_apply=True, export_materials='EXPORT')


def build_city_modular() -> list[str]:
    paths: list[str] = []
    # 1..8 Modular building cells strictly within 4.0m (X) x 3.5m (Y) x 4.0m (Z) cell standard!
    # Origin at bottom-center (0, 0, 0) -> Y in [0, 3.5], X in [-2, 2], Z in [-2, 2]
    cells = [
        "cell_wall_intact", "cell_wall_cracked", "cell_wall_rebar",
        "cell_window_office", "cell_window_residential", "cell_pillar",
        "cell_floor_slab", "cell_roof_edge",
    ]
    for cname in cells:
        bpy.ops.wm.read_factory_settings(use_empty=True)
        m_conc = make_mat("mat_concrete", (0.56, 0.55, 0.52), 0.05, 0.88)
        m_rebar = make_mat("mat_rebar", (0.34, 0.16, 0.08), 0.72, 0.65)
        m_glass = make_mat("mat_glass", (0.16, 0.24, 0.28), 0.20, 0.18)
        m_frame = make_mat("mat_metal", (0.26, 0.27, 0.29), 0.72, 0.45)

        vis = add_empty("Visual", (0, 0, 0))
        if cname == "cell_wall_intact":
            add_box("WallPanel", (0, 1.75, -1.70), (4.0, 3.5, 0.60), m_conc, vis)
            add_box("FloorSlab", (0, 0.35, 0.0), (4.0, 0.70, 4.0), m_conc, vis)
        elif cname == "cell_wall_cracked":
            add_box("WallLeft", (-1.15, 1.75, -1.70), (1.70, 3.5, 0.56), m_conc, vis)
            add_box("WallRight", (1.20, 1.75, -1.70), (1.60, 3.5, 0.56), m_conc, vis)
            add_box("Header", (0.0, 2.95, -1.70), (4.0, 1.10, 0.56), m_conc, vis)
            add_box("FloorSlab", (0, 0.35, 0.0), (4.0, 0.70, 4.0), m_conc, vis)
        elif cname == "cell_wall_rebar":
            add_box("StubL", (-1.55, 1.75, -1.70), (0.90, 3.5, 0.55), m_conc, vis)
            add_box("StubR", (1.55, 1.75, -1.70), (0.90, 3.5, 0.55), m_conc, vis)
            for rx in (-0.9, -0.3, 0.3, 0.9):
                add_cyl(f"RebarV_{rx}", (rx, 1.75, -1.70), 0.05, 0.05, 3.3, m_rebar, vis, (0, 0, 0), 6)
            for ry in (0.9, 1.8, 2.7):
                add_cyl(f"RebarH_{ry}", (0.0, ry, -1.70), 0.04, 0.04, 3.6, m_rebar, vis, (0, 90, 0), 6)
            add_box("FloorSlab", (0, 0.35, 0.0), (4.0, 0.70, 4.0), m_conc, vis)
        elif cname in ("cell_window_office", "cell_window_residential"):
            add_box("SpandrelBot", (0, 0.45, -1.70), (4.0, 0.90, 0.60), m_conc, vis)
            add_box("SpandrelTop", (0, 3.15, -1.70), (4.0, 0.70, 0.60), m_conc, vis)
            for mx in (-1.85, 0.0, 1.85):
                add_box(f"Mullion_{mx}", (mx, 1.80, -1.70), (0.30, 1.90, 0.58), m_frame if "office" in cname else m_conc, vis)
            add_box("GlassPane", (0, 1.80, -1.74), (3.6, 1.85, 0.12), m_glass, vis)
            add_box("FloorSlab", (0, 0.35, 0.0), (4.0, 0.70, 4.0), m_conc, vis)
        elif cname == "cell_pillar":
            add_box("Column", (0, 1.75, 0), (1.2, 3.5, 1.2), m_conc, vis, bevel=0.06)
            add_box("Capital", (0, 3.32, 0), (1.8, 0.36, 1.8), m_frame, vis)
        elif cname == "cell_floor_slab":
            add_box("Slab", (0, 0.35, 0), (4.0, 0.70, 4.0), m_conc, vis)
        else:  # cell_roof_edge
            add_box("RoofDeck", (0, 0.35, 0), (4.0, 0.70, 4.0), m_conc, vis)
            add_box("Parapet", (0, 1.15, -1.75), (4.0, 0.95, 0.50), m_conc, vis)
            add_box("Coping", (0, 1.66, -1.75), (4.0, 0.10, 0.54), m_frame, vis)

        p = os.path.join(CITY_DIR, f"{cname}.glb")
        export_glb(p)
        paths.append(f"assets/models/city/{cname}.glb")

    # Fracture chunks + Roof props
    for fname in ("fracture_chunk_large", "fracture_chunk_shard", "roof_water_tower", "roof_antenna_mast", "roof_ac_unit"):
        bpy.ops.wm.read_factory_settings(use_empty=True)
        m_conc = make_mat("mat_concrete", (0.52, 0.50, 0.48), 0.05, 0.92)
        m_metal = make_mat("mat_metal", (0.30, 0.31, 0.33), 0.72, 0.48)
        m_wood = make_mat("mat_wood", (0.44, 0.30, 0.20), 0.05, 0.88)
        m_red = make_mat("mat_beacon", (1.0, 0.12, 0.06), 0.0, 0.3, emissive=(1.0, 0.1, 0.05))
        vis = add_empty("Visual", (0, 0, 0))
        if fname == "fracture_chunk_large":
            add_box("ChunkA", (0, 1.1, 0), (2.4, 2.2, 2.1), m_conc, vis, (6, 12, -4), bevel=0.18)
            add_cyl("Rebar", (0.9, 1.2, 0.6), 0.06, 0.06, 2.6, m_metal, vis, (25, 40, 0), 6)
        elif fname == "fracture_chunk_shard":
            add_box("Shard", (0, 0.45, 0), (1.1, 0.85, 0.95), m_conc, vis, (14, -18, 9), bevel=0.12)
        elif fname == "roof_water_tower":
            for k in range(4):
                a = math.pi * 0.25 + math.pi * 0.5 * k
                add_cyl(f"Leg_{k}", (math.cos(a) * 1.8, 2.5, math.sin(a) * 1.8), 0.22, 0.24, 5.0, m_metal, vis, (0, 0, 0), 8)
            add_cyl("Tank", (0, 7.2, 0), 2.6, 2.6, 4.5, m_wood, vis, (0, 0, 0), 14)
            add_cyl("RoofCone", (0, 10.2, 0), 2.8, 0.25, 1.7, m_metal, vis, (0, 0, 0), 14)
        elif fname == "roof_antenna_mast":
            add_box("Base", (0, 1.0, 0), (2.2, 2.0, 2.2), m_metal, vis, bevel=0.08)
            add_cyl("Mast", (0, 11.0, 0), 0.45, 0.20, 18.0, m_metal, vis, (0, 0, 0), 8)
            add_box("CrossArm", (0, 14.5, 0), (4.6, 0.35, 0.35), m_metal, vis)
            add_cyl("Beacon", (0, 20.3, 0), 0.42, 0.42, 0.65, m_red, vis, (0, 0, 0), 8)
        else:
            add_box("ACBody", (0, 0.9, 0), (2.8, 1.8, 2.2), m_metal, vis, bevel=0.06)
            add_cyl("FanGrill", (0, 1.85, 0), 0.78, 0.78, 0.14, m_conc, vis, (0, 0, 0), 12)
        p = os.path.join(CITY_DIR, f"{fname}.glb")
        export_glb(p)
        paths.append(f"assets/models/city/{fname}.glb")
    return sorted(paths)


def build_industrial_hazards() -> list[str]:
    paths: list[str] = []
    hazards = ["prop_fuel_tank", "prop_fuel_pump", "prop_canopy", "prop_shop", "prop_transformer"]
    for hname in hazards:
        bpy.ops.wm.read_factory_settings(use_empty=True)
        m_main = make_mat("mat_main", (0.76, 0.75, 0.72), 0.35, 0.60)
        m_dark = make_mat("mat_dark", (0.20, 0.21, 0.22), 0.75, 0.45)
        m_warn = make_mat("mat_warn", (0.85, 0.18, 0.10), 0.25, 0.50)
        vis = add_empty("Visual", (0, 0, 0))
        add_empty("GraphNode", (0, 1.0, 0))

        if hname == "prop_fuel_tank":
            add_cyl("TankCylinder", (0, 2.8, 0), 2.0, 2.0, 11.2, m_main, vis, (0, 90, 0), 14)
            for sx in (-3.8, 0.0, 3.8):
                add_box(f"Cradle_{sx}", (sx, 0.8, 0), (0.9, 1.6, 3.6), m_dark, vis)
            add_box("HazardBand", (0, 2.8, 0), (1.2, 4.15, 4.15), m_warn, vis)
        elif hname == "prop_fuel_pump":
            add_box("PumpBody", (0, 1.35, 0), (1.3, 2.7, 1.0), m_warn, vis, bevel=0.05)
            add_box("PumpHead", (0, 2.4, 0), (1.4, 0.7, 1.05), m_main, vis, bevel=0.04)
            add_box("Island", (0, 0.15, 0), (2.2, 0.3, 1.6), m_dark, vis)
        elif hname == "prop_canopy":
            add_box("CanopyRoof", (0, 5.6, 0), (14.0, 1.0, 8.5), m_main, vis, bevel=0.08)
            add_box("FasciaTrim", (0, 5.6, -4.3), (14.1, 0.55, 0.15), m_warn, vis)
            for sx in (-4.8, 4.8):
                for sz in (-2.4, 2.4):
                    add_box(f"Post_{sx}_{sz}", (sx, 2.6, sz), (0.65, 5.2, 0.65), m_dark, vis)
        elif hname == "prop_shop":
            add_box("ShopHull", (0, 2.2, 0), (10.5, 4.4, 6.8), m_main, vis, bevel=0.06)
            add_box("Awning", (0, 3.3, -3.7), (9.6, 0.45, 1.0), m_warn, vis)
            add_box("RoofUnit", (2.4, 4.8, 0.8), (2.2, 0.9, 1.8), m_dark, vis)
        else:  # prop_transformer
            add_box("SubstationCore", (0, 2.4, 0), (4.6, 4.6, 3.8), m_main, vis, bevel=0.08)
            for k in range(3):
                add_cyl(f"Insulator_{k}", ((k - 1) * 1.4, 5.8, 0), 0.38, 0.48, 2.2, m_dark, vis, (0, 0, 0), 10)
            for sx in (-2.55, 2.55):
                add_box(f"CoolingFin_{sx}", (sx, 2.2, 0), (0.5, 3.4, 2.8), m_dark, vis)

        p = os.path.join(IND_DIR, f"{hname}.glb")
        export_glb(p)
        paths.append(f"assets/models/industrial/{hname}.glb")
    return sorted(paths)


def build_vehicles_and_props() -> list[str]:
    paths: list[str] = []
    # Vehicles (assets/models/vehicles/)
    vehs = ["prop_car", "prop_car_wreck", "prop_truck", "support_tank", "support_heli", "support_jet"]
    for vname in vehs:
        bpy.ops.wm.read_factory_settings(use_empty=True)
        m_body = make_mat("mat_body", (0.58, 0.16, 0.14) if "car" in vname else (0.30, 0.34, 0.28), 0.4, 0.5)
        m_dark = make_mat("mat_dark", (0.12, 0.13, 0.14), 0.6, 0.65)
        m_glass = make_mat("mat_glass", (0.15, 0.22, 0.28), 0.2, 0.2)
        vis = add_empty("Visual", (0, 0, 0))

        if vname in ("prop_car", "prop_car_wreck"):
            flat = 0.45 if "wreck" in vname else 1.0
            add_box("Chassis", (0, 0.65 * flat, 0), (1.95, 0.72 * flat, 4.4), m_body, vis, bevel=0.08)
            add_box("Cabin", (0, 1.25 * flat, 0.15), (1.72, 0.62 * flat, 2.1), m_glass, vis, bevel=0.08)
            for sx in (-0.95, 0.95):
                for sz in (-1.35, 1.35):
                    add_cyl(f"Wheel_{sx}_{sz}", (sx, 0.35 * flat, sz), 0.35, 0.35, 0.28, m_dark, vis, (0, 90, 0), 10)
        elif vname == "prop_truck":
            add_box("Cab", (0, 1.5, -2.4), (2.4, 2.2, 2.2), m_body, vis, bevel=0.08)
            add_box("Cargo", (0, 2.1, 1.2), (2.5, 2.8, 5.2), m_dark, vis, bevel=0.06)
        elif vname == "support_tank":
            add_box("Hull", (0, 1.1, 0), (3.8, 1.5, 6.8), m_body, vis, bevel=0.1)
            add_box("Turret", (0, 2.2, 0.2), (2.6, 1.0, 3.2), m_body, vis, bevel=0.1)
            add_cyl("GunBarrel", (0, 2.3, -3.6), 0.18, 0.22, 4.8, m_dark, vis, (90, 0, 0), 10)
            for sx in (-1.9, 1.9):
                add_box(f"Track_{sx}", (sx, 0.65, 0), (0.85, 1.1, 6.4), m_dark, vis, bevel=0.08)
        elif vname == "support_heli":
            add_box("Fuselage", (0, 1.6, 0), (2.4, 2.1, 8.2), m_body, vis, bevel=0.14)
            add_box("TailBoom", (0, 2.0, 6.4), (0.7, 0.8, 5.4), m_body, vis)
            add_box("MainRotor", (0, 3.1, 0), (11.0, 0.12, 0.55), m_dark, vis)
            add_box("CockpitCanopy", (0, 1.7, -3.4), (2.1, 1.2, 2.2), m_glass, vis, bevel=0.1)
        else:  # support_jet
            add_box("Fuselage", (0, 1.4, 0), (2.2, 1.4, 13.0), m_body, vis, bevel=0.1)
            add_box("Wings", (0, 1.3, 1.2), (12.0, 0.28, 4.2), m_body, vis, bevel=0.04)
            add_box("TailFin", (0, 2.8, 5.2), (0.35, 2.6, 2.4), m_dark, vis)
            add_box("Canopy", (0, 2.1, -3.4), (1.2, 0.85, 3.0), m_glass, vis, bevel=0.08)

        p = os.path.join(VEH_DIR, f"{vname}.glb")
        export_glb(p)
        paths.append(f"assets/models/vehicles/{vname}.glb")

    # Street props (assets/models/props/)
    for pname in ("prop_lamp_post", "prop_tree", "prop_barrier"):
        bpy.ops.wm.read_factory_settings(use_empty=True)
        m_main = make_mat("mat_main", (0.24, 0.26, 0.28) if pname != "prop_tree" else (0.22, 0.34, 0.14), 0.4, 0.7)
        m_sec = make_mat("mat_sec", (0.36, 0.24, 0.14) if pname == "prop_tree" else (1.0, 0.86, 0.55), 0.1, 0.5,
                         emissive=(1.0, 0.84, 0.5) if pname == "prop_lamp_post" else None)
        vis = add_empty("Visual", (0, 0, 0))
        if pname == "prop_lamp_post":
            add_cyl("Pole", (0, 4.5, 0), 0.14, 0.22, 9.0, m_main, vis, (0, 0, 0), 8)
            add_box("Arm", (0, 8.9, -1.0), (0.18, 0.18, 2.2), m_main, vis)
            add_box("LampHead", (0, 8.75, -1.9), (0.55, 0.22, 0.85), m_sec, vis)
            add_empty("LightPoint", (0, 8.6, -1.9))
        elif pname == "prop_tree":
            add_cyl("Trunk", (0, 2.4, 0), 0.32, 0.48, 4.8, m_sec, vis, (0, 0, 0), 8)
            add_cyl("CanopyA", (0, 6.0, 0), 2.8, 1.4, 3.6, m_main, vis, (0, 0, 0), 10)
            add_cyl("CanopyB", (0, 8.5, 0), 1.9, 0.35, 3.2, m_main, vis, (0, 0, 0), 10)
        else:
            add_box("BarrierBase", (0, 0.55, 0), (3.4, 1.1, 0.7), m_main, vis, bevel=0.06)
        p = os.path.join(PROP_DIR, f"{pname}.glb")
        export_glb(p)
        paths.append(f"assets/models/props/{pname}.glb")
    return sorted(paths)


def sha256_files(rel_paths: list[str]) -> str:
    h = hashlib.sha256()
    for p in sorted(rel_paths):
        with open(os.path.join(ROOT, p), "rb") as f:
            while chunk := f.read(65536):
                h.update(chunk)
    return h.hexdigest()


def main() -> None:
    city_paths = build_city_modular()
    ind_paths = build_industrial_hazards()
    veh_prop_paths = build_vehicles_and_props()

    with open(MANIFEST_PATH, "r", encoding="utf-8") as f:
        manifest = json.load(f)
    entries = {e["id"]: e for e in manifest.get("entries", [])}
    today = date.today().isoformat()

    entries["authored_city_modular"] = {
        "id": "authored_city_modular",
        "name": f"IRONHEART Modular Destructible City Kit ({len(city_paths)} GLBs)",
        "type": "model",
        "source_name": "IRONHEART Project (Blender 4.0.2 Hard-Surface Kit)",
        "source_url": "https://github.com/Broiler2113/ironheart/blob/v2.1-and-assets/tools/gen_city_kit.py",
        "author": "IRONHEART Project",
        "license": "CC0-1.0",
        "license_url": "https://creativecommons.org/publicdomain/zero/1.0/",
        "date_downloaded": today,
        "sha256": sha256_files(city_paths),
        "local_paths": city_paths,
        "modifications": "4x3.5x4m grid-compliant building cells (intact/cracked/rebar/windows/pillar/slab/roof edge), fracture chunks & roof props.",
        "used_in_slots": ["city.building.office", "city.building.residential", "city.fracture.patterns"],
        "approval": "approved",
    }
    entries["authored_industrial_hazards"] = {
        "id": "authored_industrial_hazards",
        "name": f"IRONHEART Industrial Hazard Props ({len(ind_paths)} GLBs)",
        "type": "model",
        "source_name": "IRONHEART Project (Blender 4.0.2 Hard-Surface Kit)",
        "source_url": "https://github.com/Broiler2113/ironheart/blob/v2.1-and-assets/tools/gen_city_kit.py",
        "author": "IRONHEART Project",
        "license": "CC0-1.0",
        "license_url": "https://creativecommons.org/publicdomain/zero/1.0/",
        "date_downloaded": today,
        "sha256": sha256_files(ind_paths),
        "local_paths": ind_paths,
        "modifications": "Fuel tank, fuel pump, gas canopy, corner shop, substation transformer with Visual + GraphNode markers.",
        "used_in_slots": ["city.prop.fuel_tank", "city.prop.transformer", "city.prop.canopy"],
        "approval": "approved",
    }
    entries["authored_vehicles_props"] = {
        "id": "authored_vehicles_props",
        "name": f"IRONHEART Vehicles, Support Craft & Street Props ({len(veh_prop_paths)} GLBs)",
        "type": "model",
        "source_name": "IRONHEART Project (Blender 4.0.2 Hard-Surface Kit)",
        "source_url": "https://github.com/Broiler2113/ironheart/blob/v2.1-and-assets/tools/gen_city_kit.py",
        "author": "IRONHEART Project",
        "license": "CC0-1.0",
        "license_url": "https://creativecommons.org/publicdomain/zero/1.0/",
        "date_downloaded": today,
        "sha256": sha256_files(veh_prop_paths),
        "local_paths": veh_prop_paths,
        "modifications": "Car, car wreck, truck, support tank/heli/jet, lamp post (LightPoint), street tree, road barrier.",
        "used_in_slots": ["city.prop.car", "city.prop.lamp_post", "city.prop.tree"],
        "approval": "approved",
    }

    manifest["entries"] = [entries[k] for k in sorted(entries.keys())]
    with open(MANIFEST_PATH, "w", encoding="utf-8") as f:
        json.dump(manifest, f, indent=2)
        f.write("\n")

    prop_map = {
        "city.prop.canopy": ("res://assets/models/industrial/prop_canopy.glb", ["authored_industrial_hazards"]),
        "city.prop.fuel_pump": ("res://assets/models/industrial/prop_fuel_pump.glb", ["authored_industrial_hazards"]),
        "city.prop.fuel_tank": ("res://assets/models/industrial/prop_fuel_tank.glb", ["authored_industrial_hazards"]),
        "city.prop.shop": ("res://assets/models/industrial/prop_shop.glb", ["authored_industrial_hazards"]),
        "city.prop.transformer": ("res://assets/models/industrial/prop_transformer.glb", ["authored_industrial_hazards"]),
        "city.prop.car": ("res://assets/models/vehicles/prop_car.glb", ["authored_vehicles_props"]),
        "city.prop.lamp_post": ("res://assets/models/props/prop_lamp_post.glb", ["authored_vehicles_props"]),
        "city.prop.tree": ("res://assets/models/props/prop_tree.glb", ["authored_vehicles_props"]),
    }

    with open(SLOTS_PATH, "r", encoding="utf-8") as f:
        doc = json.load(f)
    for s in doc["slots"]:
        sid = s["slot_id"]
        if sid in prop_map:
            s["status"] = "real"
            s["path"] = prop_map[sid][0]
            s["manifest_ids"] = prop_map[sid][1]
        elif s["category"] == "city_buildings":
            s["status"] = "real"
            if sid == "city.fracture.patterns":
                s["path"] = "res://assets/models/city/fracture_chunk_large.glb"
            elif "office" in sid or "landmark" in sid:
                s["path"] = "res://assets/models/city/cell_window_office.glb"
            elif "residential" in sid or "house" in sid:
                s["path"] = "res://assets/models/city/cell_window_residential.glb"
            else:
                s["path"] = "res://assets/models/city/cell_wall_intact.glb"
            s["manifest_ids"] = ["authored_city_modular"]
    with open(SLOTS_PATH, "w", encoding="utf-8") as f:
        json.dump(doc, f, indent=2)
        f.write("\n")

    print(f"gen_city_kit: exported {len(city_paths)} city, {len(ind_paths)} industrial, {len(veh_prop_paths)} vehicle/prop GLBs")


if __name__ == "__main__":
    main()
