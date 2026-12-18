#!/usr/bin/env python3
"""Blender 4.0.2 hard-surface generator for Milestone A5 (Asset Spec 8.2 + v2.1 Sec 6):
- 14 arm weapon .glb kits (Visual, Socket_Mount, MuzzlePoint, HeatGlow, EffectPoints)
- 12 mech module .glb kits (head, torso, shoulder, back, legs, utility)
- 9 enemy chassis silhouette .glb kits + wreck husk + subdivided tessellated armor plate
Registers all packs in assets/ASSET_MANIFEST.json and marks all 172 mech_modules +
16 enemy_mechs slots real in data/content_slots.json.
"""

import hashlib
import json
import math
import os
import re
from datetime import date

import bpy
import bmesh
from mathutils import Euler, Matrix, Vector

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
WEAPONS_DIR = os.path.join(ROOT, "assets", "models", "weapons")
MODULES_DIR = os.path.join(ROOT, "assets", "models", "mech", "modules")
ENEMY_DIR = os.path.join(ROOT, "assets", "models", "mech", "enemy")
MANIFEST_PATH = os.path.join(ROOT, "assets", "ASSET_MANIFEST.json")
SLOTS_PATH = os.path.join(ROOT, "data", "content_slots.json")
CATALOG_PATH = os.path.join(ROOT, "data", "items", "item_catalog.tres")


def g2b(v: tuple[float, float, float]) -> Vector:
    return Vector((v[0], -v[2], v[1]))


def make_mat(name: str, col: tuple[float, float, float], met: float = 0.6, rough: float = 0.45,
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
            bsdf.inputs["Emission Strength"].default_value = 3.0
    return m


def add_uvs(bm: bmesh.types.BMesh) -> None:
    uv = bm.loops.layers.uv.verify()
    for f in bm.faces:
        ax = max(range(3), key=lambda i: abs(f.normal[i]))
        for l in f.loops:
            c = l.vert.co
            l[uv].uv = (c.y * 0.4, c.z * 0.4) if ax == 0 else ((c.x * 0.4, c.z * 0.4) if ax == 1 else (c.x * 0.4, c.y * 0.4))


def add_box(name: str, gpos: tuple[float, float, float], gsz: tuple[float, float, float],
            mat: bpy.types.Material, parent: bpy.types.Object | None = None,
            grot: tuple[float, float, float] = (0, 0, 0), bevel: float = 0.08) -> bpy.types.Object:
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
            along_z: bool = True, segs: int = 12) -> bpy.types.Object:
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=True, cap_tris=False, segments=segs, radius1=r1, radius2=r2, depth=length)
    add_uvs(bm)
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    obj.location = g2b(gpos)
    if along_z:
        obj.rotation_euler = Euler((math.radians(90.0), 0.0, 0.0), 'XYZ')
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


def build_weapons() -> list[str]:
    specs = [
        ("weapon_rotary", "rotary", -11.0),
        ("weapon_autocannon", "autocannon", -13.9),
        ("weapon_heavy_autocannon", "heavy_autocannon", -14.8),
        ("weapon_hand_cannon", "hand_cannon", -11.5),
        ("weapon_siege_cannon", "siege_cannon", -15.5),
        ("weapon_shotgun", "shotgun", -12.2),
        ("weapon_burst_rifle", "burst_rifle", -13.9),
        ("weapon_marksman", "marksman", -17.1),
        ("weapon_gauss", "gauss", -16.8),
        ("weapon_plasma", "plasma", -8.8),
        ("weapon_flamethrower", "flamer", -10.5),
        ("weapon_acid_sprayer", "acid", -10.2),
        ("weapon_grenade_launcher", "grenade", -11.2),
        ("weapon_melee_bunker", "bunker", -9.5),
    ]
    paths = []
    for fname, kind, muzzle_z in specs:
        bpy.ops.wm.read_factory_settings(use_empty=True)
        m_hull = make_mat("mat_mech_hull", (0.32, 0.34, 0.36), 0.5, 0.55)
        m_dark = make_mat("mat_mech_dark", (0.14, 0.15, 0.16), 0.78, 0.42)
        m_acc = make_mat("mat_mech_accent", (0.82, 0.42, 0.12), 0.35, 0.50)
        m_glow = make_mat("mat_mech_glow", (0.95, 0.55, 0.18), 0.1, 0.25, emissive=(1.0, 0.55, 0.15))

        vis = add_empty("Visual", (0, 0, 0))
        add_empty("Socket_Mount", (0, 0, 0))
        add_empty("MuzzlePoint", (0, 0, muzzle_z))
        add_empty("EffectPoints", (0, 0, muzzle_z * 0.5))

        if kind == "rotary":
            add_box("Receiver", (0, 0, -2.8), (2.2, 2.2, 4.8), m_hull, vis)
            add_box("AmmoDrum", (0, -1.5, -2.5), (1.8, 1.4, 2.6), m_acc, vis)
            barrels = add_empty("Barrels", (0, 0, -7.8), vis)
            for k in range(6):
                a = math.tau * k / 6.0
                add_cyl(f"Barrel_{k}", (math.cos(a) * 0.62, math.sin(a) * 0.62, 0), 0.24, 0.24, 5.4, m_dark, barrels, True, 8)
            add_cyl("Clamp", (0, 0, -1.8), 1.02, 1.02, 0.7, m_acc, barrels, True, 12)
            add_cyl("HeatGlow", (0, 0, -9.8), 0.96, 0.96, 0.6, m_glow, vis, True, 12)
        elif kind in ("plasma", "gauss"):
            is_g = kind == "gauss"
            add_box("Housing", (0, 0, -3.5), (2.0, 2.1, 6.2), m_hull, vis)
            if is_g:
                add_box("RailTop", (0, 0.75, -11.0), (0.65, 0.45, 10.5), m_dark, vis)
                add_box("RailBot", (0, -0.75, -11.0), (0.65, 0.45, 10.5), m_dark, vis)
                add_box("HeatGlow", (0, 0, -11.2), (0.35, 0.65, 9.6), m_glow, vis, bevel=0.02)
            else:
                add_cyl("CoreBarrel", (0, 0, -5.2), 1.15, 1.32, 6.8, m_dark, vis, True, 14)
                add_cyl("HeatGlow", (0, 0, -7.8), 1.38, 1.38, 0.65, m_glow, vis, True, 14)
                add_cyl("CoilMid", (0, 0, -4.6), 1.38, 1.38, 0.55, m_glow, vis, True, 14)
                add_cyl("Spike", (0, -1.9, -5.8), 0.08, 0.52, 4.8, m_acc, vis, True, 8)
        elif kind in ("autocannon", "heavy_autocannon", "siege_cannon", "hand_cannon"):
            sc = 1.25 if "heavy" in kind or "siege" in kind else (0.9 if "hand" in kind else 1.0)
            add_box("Breech", (0, 0, -3.5), (2.6 * sc, 2.5 * sc, 5.6 * sc), m_hull, vis)
            add_box("RecoilSleeve", (0, 0, -7.4), (1.7 * sc, 1.7 * sc, 3.2 * sc), m_dark, vis)
            add_cyl("MainBarrel", (0, 0, muzzle_z * 0.68), 0.62 * sc, 0.72 * sc, abs(muzzle_z) * 0.55, m_dark, vis, True, 12)
            add_box("MuzzleBrake", (0, 0, muzzle_z + 0.8), (1.6 * sc, 1.5 * sc, 1.4), m_acc, vis)
            add_cyl("AmmoBox", (0, -1.5 * sc, -3.0), 1.1 * sc, 1.1 * sc, 1.8 * sc, m_dark, vis, False, 10)
            add_cyl("HeatGlow", (0, 0, muzzle_z + 1.8), 0.78 * sc, 0.78 * sc, 0.55, m_glow, vis, True, 10)
        elif kind == "shotgun":
            add_box("Receiver", (0, 0, -3.0), (2.8, 2.1, 4.8), m_hull, vis)
            for sx in (-0.65, 0.65):
                add_cyl(f"TwinBarrel_{sx}", (sx, 0, -8.4), 0.56, 0.58, 6.8, m_dark, vis, True, 10)
            add_box("HeatShield", (0, 1.1, -6.2), (2.4, 0.35, 5.2), m_acc, vis)
            add_box("HeatGlow", (0, 0, -11.4), (2.2, 0.6, 0.5), m_glow, vis, bevel=0.04)
        elif kind in ("burst_rifle", "marksman"):
            long_b = 9.2 if kind == "marksman" else 4.5
            add_box("UpperRec", (0, 0, -4.4), (1.5, 1.8, 7.6), m_hull, vis)
            add_cyl("Barrel", (0, 0.1, -8.2 - long_b * 0.45), 0.34, 0.40, long_b, m_dark, vis, True, 10)
            add_box("Mag", (0, -1.3, -4.0), (0.95, 2.1, 1.4), m_acc, vis)
            add_box("OpticRail", (0, 1.35, -4.8), (0.85, 0.75, 3.4), m_acc, vis)
            add_cyl("HeatGlow", (0, 0.1, muzzle_z + 1.1), 0.46, 0.46, 0.45, m_glow, vis, True, 10)
        elif kind in ("flamer", "acid", "grenade"):
            add_box("Manifold", (0, 0, -3.2), (2.2, 2.0, 5.2), m_hull, vis)
            for sx in (-0.95, 0.95):
                add_cyl(f"Canister_{sx}", (sx, -0.7, -3.0), 0.62, 0.62, 3.6, m_acc, vis, True, 10)
            add_cyl("Nozzle", (0, 0, -7.8), 0.75 if kind == "grenade" else 0.48, 0.62, 4.4, m_dark, vis, True, 12)
            add_cyl("HeatGlow", (0, 0, muzzle_z + 0.6), 0.65, 0.65, 0.5, m_glow, vis, True, 10)
        else:  # melee_bunker
            add_box("PileHousing", (0, 0, -3.6), (2.6, 2.4, 6.4), m_hull, vis)
            add_cyl("PneumaticCyl", (0, 0.6, -4.2), 0.72, 0.72, 5.2, m_dark, vis, True, 10)
            add_cyl("Spike", (0, 0, -7.8), 0.12, 0.62, 5.6, m_acc, vis, True, 8)
            add_box("HeatGlow", (0, 0, -6.5), (1.4, 1.2, 0.6), m_glow, vis, bevel=0.04)

        p = os.path.join(WEAPONS_DIR, f"{fname}.glb")
        export_glb(p)
        paths.append(f"assets/models/weapons/{fname}.glb")
    return sorted(paths)


def build_modules() -> list[str]:
    mods = [
        ("mod_head_radar", "radar"),
        ("mod_head_visor", "visor"),
        ("mod_torso_reactor", "reactor"),
        ("mod_torso_armor", "armor"),
        ("mod_shoulder_missile_pod", "missile_pod"),
        ("mod_shoulder_tesla", "tesla"),
        ("mod_back_jump_pack", "jump_pack"),
        ("mod_back_heat_sinks", "heat_sinks"),
        ("mod_back_shield_gen", "shield_gen"),
        ("mod_legs_sprinter", "sprinter"),
        ("mod_legs_heavy_tread", "heavy_tread"),
        ("mod_utility_pod", "utility"),
    ]
    paths = []
    for fname, kind in mods:
        bpy.ops.wm.read_factory_settings(use_empty=True)
        m_hull = make_mat("mat_mech_hull", (0.34, 0.36, 0.38), 0.5, 0.55)
        m_dark = make_mat("mat_mech_dark", (0.14, 0.15, 0.16), 0.75, 0.45)
        m_acc = make_mat("mat_mech_accent", (0.85, 0.48, 0.12), 0.35, 0.48)
        m_glow = make_mat("mat_mech_glow", (0.35, 0.85, 1.0), 0.1, 0.25, emissive=(0.35, 0.85, 1.0))

        vis = add_empty("Visual", (0, 0, 0))
        add_empty("Socket_Mount", (0, 0, 0))

        if kind == "radar":
            add_box("MastBase", (0, 0.4, 0), (2.2, 1.0, 2.0), m_hull, vis)
            add_box("DishFrame", (0, 1.6, 0.2), (3.4, 1.2, 0.4), m_acc, vis, (-18, 0, 0))
            add_cyl("SensorEye", (0, 0.6, -1.1), 0.42, 0.42, 0.6, m_glow, vis, True, 10)
        elif kind == "visor":
            add_box("SensorPod", (0, 0.5, 0), (2.8, 1.3, 2.2), m_hull, vis)
            add_box("OpticStrip", (0, 0.55, -1.15), (2.3, 0.42, 0.25), m_glow, vis, bevel=0.02)
            add_box("Antenna", (1.2, 1.7, 0.5), (0.18, 2.0, 0.18), m_dark, vis, bevel=0.02)
        elif kind == "reactor":
            add_box("CoreCasing", (0, 0, 0), (4.6, 3.2, 2.2), m_dark, vis)
            add_cyl("CoreRing", (0, 0, -1.0), 1.1, 1.1, 0.6, m_glow, vis, True, 14)
            for sx in (-1.7, 1.7):
                add_box(f"Rib_{sx}", (sx, 0, -0.6), (0.65, 2.8, 1.2), m_hull, vis)
        elif kind == "armor":
            add_box("MainSlab", (0, 0, 0), (6.4, 3.6, 1.2), m_hull, vis, bevel=0.14)
            add_box("EraBlockL", (-1.8, 0.4, -0.7), (2.0, 1.5, 0.45), m_acc, vis)
            add_box("EraBlockR", (1.8, 0.4, -0.7), (2.0, 1.5, 0.45), m_acc, vis)
        elif kind == "missile_pod":
            add_box("PodBox", (0, 0, 0), (3.0, 2.4, 4.0), m_hull, vis)
            for row in (-0.5, 0.5):
                for col in (-0.8, 0.0, 0.8):
                    add_cyl(f"Tube_{row}_{col}", (col, row, -2.05), 0.28, 0.28, 0.4, m_acc, vis, True, 8)
        elif kind == "tesla":
            add_box("CoilBase", (0, 0, 0), (2.6, 1.6, 3.0), m_dark, vis)
            add_cyl("Spire", (0, 1.8, 0), 0.35, 0.55, 2.8, m_hull, vis, False, 10)
            for ry in (1.2, 2.0, 2.7):
                add_cyl(f"Ring_{ry}", (0, ry, 0), 1.0, 1.0, 0.22, m_glow, vis, False, 12)
        elif kind == "jump_pack":
            add_box("PackCore", (0, 0, 0), (5.2, 4.2, 2.2), m_hull, vis)
            for sx in (-1.9, 1.9):
                add_cyl(f"Thruster_{sx}", (sx, -1.8, 0.6), 0.72, 1.05, 2.4, m_dark, vis, False, 12)
                add_cyl(f"NozzleGlow_{sx}", (sx, -3.0, 0.6), 0.82, 0.82, 0.3, m_glow, vis, False, 12)
        elif kind == "heat_sinks":
            add_box("Spine", (0, 0, 0), (4.8, 3.8, 1.6), m_dark, vis)
            for k in range(5):
                add_box(f"Fin_{k}", ((k - 2) * 1.0, 0.4, 1.1), (0.28, 4.4, 1.8), m_acc, vis, bevel=0.03)
        elif kind == "shield_gen":
            add_box("GenCore", (0, 0, 0), (4.4, 3.4, 2.0), m_hull, vis)
            add_cyl("Emitter", (0, 0.6, 1.2), 1.35, 1.35, 0.8, m_glow, vis, True, 14)
        elif kind == "sprinter":
            for sx in (-1.6, 1.6):
                add_box(f"Piston_{sx}", (sx, 0, 0), (1.2, 3.8, 1.8), m_acc, vis)
        elif kind == "heavy_tread":
            add_box("Skirt", (0, 0, 0), (5.8, 2.8, 2.4), m_hull, vis)
            add_box("Bumper", (0, -0.8, -1.3), (5.2, 1.0, 0.6), m_dark, vis)
        else:
            add_box("UtilCase", (0, 0, 0), (2.4, 2.2, 2.6), m_hull, vis)
            add_box("Cap", (0, 1.15, 0), (2.0, 0.4, 2.2), m_acc, vis)

        p = os.path.join(MODULES_DIR, f"{fname}.glb")
        export_glb(p)
        paths.append(f"assets/models/mech/modules/{fname}.glb")
    return sorted(paths)


def build_enemy_chassis() -> list[str]:
    # 9 distinct enemy mech silhouette crests / carapace assemblies mounted onto MechBody
    silhouettes = [
        ("strider", "light_scout"),
        ("mantis", "light_sniper"),
        ("jackal", "light_ecm"),
        ("vanguard", "med_assault"),
        ("centurion", "med_flamer"),
        ("ronin", "med_blade"),
        ("bastion", "heavy_shield"),
        ("goliath", "heavy_siege"),
        ("colossus", "heavy_boss"),
    ]
    paths = []
    for cid, arch in silhouettes:
        bpy.ops.wm.read_factory_settings(use_empty=True)
        m_hull = make_mat("mat_enemy_hull", (0.42, 0.22, 0.18), 0.55, 0.52)
        m_dark = make_mat("mat_enemy_dark", (0.14, 0.15, 0.16), 0.78, 0.42)
        m_acc = make_mat("mat_enemy_accent", (0.95, 0.52, 0.14), 0.35, 0.45)
        m_eye = make_mat("mat_enemy_eye", (1.0, 0.22, 0.12), 0.1, 0.2, emissive=(1.0, 0.25, 0.12))

        vis = add_empty("Visual", (0, 0, 0))
        add_empty("Socket_Mount", (0, 0, 0))

        # Distinct torso carapace, head/visor crest, and shoulder pauldrons per silhouette
        if arch == "light_scout":
            add_box("Cowl", (0, 3.6, -2.2), (4.6, 2.2, 5.2), m_hull, vis, (14, 0, 0))
            add_box("Visor", (0, 3.8, -4.9), (3.4, 0.65, 0.4), m_eye, vis, bevel=0.03)
            for sx in (-4.8, 4.8):
                add_box(f"Fin_{sx}", (sx, 3.2, 1.2), (1.0, 3.4, 4.2), m_acc, vis, (0, 0, -18 if sx > 0 else 18))
        elif arch == "light_sniper":
            add_box("LongHead", (0, 4.8, -1.8), (3.2, 2.0, 6.4), m_hull, vis)
            add_box("MonoEye", (0, 4.9, -5.1), (1.6, 0.55, 0.35), m_eye, vis, bevel=0.03)
            add_box("SpineFin", (0, 6.8, 1.6), (0.6, 4.8, 3.6), m_acc, vis, (-16, 0, 0))
        elif arch == "light_ecm":
            add_box("RadomeHead", (0, 4.4, -1.5), (4.2, 2.2, 4.4), m_hull, vis)
            add_cyl("RadomeDish", (0, 7.0, 0.8), 3.4, 3.4, 0.8, m_acc, vis, False, 14)
            add_box("SensorGlow", (0, 4.4, -3.8), (2.8, 0.6, 0.3), m_eye, vis, bevel=0.03)
        elif arch == "med_assault":
            add_box("ChestWedge", (0, 1.2, -3.8), (8.6, 4.4, 2.4), m_hull, vis, (10, 0, 0))
            add_box("HeadBox", (0, 5.2, -1.2), (3.8, 2.4, 3.8), m_dark, vis)
            add_box("Visor", (0, 5.3, -3.2), (2.6, 0.65, 0.3), m_eye, vis, bevel=0.03)
            for sx in (-6.8, 6.8):
                add_box(f"Pauldron_{sx}", (sx, 3.4, 0.2), (3.2, 3.0, 5.4), m_acc, vis, (0, 0, -14 if sx > 0 else 14))
        elif arch == "med_flamer":
            add_box("BoilerChest", (0, 0.8, -3.4), (9.2, 5.0, 2.6), m_hull, vis)
            for sx in (-3.2, 3.2):
                add_cyl(f"FuelTank_{sx}", (sx, 2.6, 4.8), 1.6, 1.6, 6.4, m_acc, vis, False, 12)
            add_box("MaskVisor", (0, 5.0, -3.4), (3.2, 0.9, 0.4), m_eye, vis, bevel=0.03)
        elif arch == "med_blade":
            add_box("CrestHelm", (0, 5.6, -1.2), (3.4, 2.6, 4.2), m_hull, vis)
            add_box("VCrest", (0, 7.6, -2.4), (5.2, 1.1, 0.5), m_acc, vis, (0, 0, 0), bevel=0.04)
            add_box("Visor", (0, 5.4, -3.4), (2.4, 0.55, 0.3), m_eye, vis, bevel=0.03)
            for sx in (-7.2, 7.2):
                add_box(f"WingPauldron_{sx}", (sx, 3.6, 0.5), (2.2, 4.4, 5.8), m_hull, vis, (0, 0, -28 if sx > 0 else 28))
        elif arch == "heavy_shield":
            add_box("FortressProw", (0, 1.4, -4.4), (10.8, 5.6, 2.8), m_hull, vis, bevel=0.16)
            add_box("CollarArmor", (0, 4.8, -1.8), (8.4, 2.2, 5.2), m_dark, vis)
            add_box("SlitEye", (0, 5.0, -4.5), (3.6, 0.55, 0.35), m_eye, vis, bevel=0.03)
            for sx in (-7.6, 7.6):
                add_box(f"Bulwark_{sx}", (sx, 3.8, -0.2), (3.8, 5.2, 6.4), m_acc, vis)
        elif arch == "heavy_siege":
            add_box("SiegeHull", (0, 1.2, -3.8), (11.2, 5.8, 3.2), m_hull, vis, bevel=0.16)
            for sx in (-4.4, 4.4):
                add_cyl(f"HowitzerTube_{sx}", (sx, 6.2, -1.6), 1.05, 1.15, 7.4, m_dark, vis, True, 12)
            add_box("BunkerEye", (0, 4.8, -4.2), (4.0, 0.65, 0.35), m_eye, vis, bevel=0.03)
        else:  # heavy_boss (colossus)
            add_box("TitanChest", (0, 1.6, -4.4), (12.0, 6.4, 3.6), m_hull, vis, bevel=0.18)
            add_box("CrownTurret", (0, 6.0, -1.2), (5.8, 3.2, 5.4), m_dark, vis)
            add_box("CrownVisor", (0, 6.1, -4.0), (4.4, 0.85, 0.4), m_eye, vis, bevel=0.04)
            for sx in (-8.2, 8.2):
                add_box(f"TitanShoulder_{sx}", (sx, 4.6, 0.4), (4.4, 5.6, 7.0), m_acc, vis)

        p = os.path.join(ENEMY_DIR, f"chassis_{cid}.glb")
        export_glb(p)
        paths.append(f"assets/models/mech/enemy/chassis_{cid}.glb")

    # Destroyed mech wreck husk
    bpy.ops.wm.read_factory_settings(use_empty=True)
    m_wreck = make_mat("mat_wreck", (0.12, 0.11, 0.10), 0.4, 0.92)
    m_ember = make_mat("mat_ember", (0.95, 0.30, 0.05), 0.0, 0.5, emissive=(1.0, 0.28, 0.04))
    vis = add_empty("Visual", (0, 0, 0))
    add_box("BrokenTorso", (0, 2.2, 0), (8.4, 4.2, 6.6), m_wreck, vis, (12, 18, -22), bevel=0.12)
    add_box("TornShoulder", (-5.2, 1.4, -1.5), (3.4, 2.8, 4.0), m_wreck, vis, (-18, 25, 34))
    add_box("GlowingCore", (0, 2.0, -2.4), (2.4, 1.6, 1.4), m_ember, vis, (12, 18, -22), bevel=0.06)
    wp = os.path.join(ENEMY_DIR, "chassis_wreck.glb")
    export_glb(wp)
    paths.append("assets/models/mech/enemy/chassis_wreck.glb")

    # Tessellated armor plate (subdivided grid for v2 damage marks)
    bpy.ops.wm.read_factory_settings(use_empty=True)
    m_plate = make_mat("mat_armor_plate", (0.35, 0.37, 0.36), 0.5, 0.55)
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0, matrix=Matrix.Diagonal((4.0, 0.4, 3.0, 1.0)))
    bmesh.ops.subdivide_edges(bm, edges=list(bm.edges), cuts=4, use_grid_fill=True)
    add_uvs(bm)
    mesh = bpy.data.meshes.new("ArmorPlate")
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new("Visual", mesh)
    bpy.context.collection.objects.link(obj)
    obj.data.materials.append(m_plate)
    ap = os.path.join(ENEMY_DIR, "armor_plate_subdiv.glb")
    export_glb(ap)
    paths.append("assets/models/mech/enemy/armor_plate_subdiv.glb")

    return sorted(paths)


def map_module_to_glb(mod_id: str, slot_int: int) -> tuple[str, str]:
    """Maps any of the 172 ItemCatalog module IDs to its real GLB path & manifest ID."""
    mid = mod_id.lower()
    if slot_int == 2:  # Arms (weapons)
        if "rotary" in mid or "minigun" in mid or "vulcan" in mid:
            return "res://assets/models/weapons/weapon_rotary.glb", "authored_weapon_kit"
        if "heavy_autocannon" in mid:
            return "res://assets/models/weapons/weapon_heavy_autocannon.glb", "authored_weapon_kit"
        if "autocannon" in mid:
            return "res://assets/models/weapons/weapon_autocannon.glb", "authored_weapon_kit"
        if "siege" in mid or "thunder" in mid:
            return "res://assets/models/weapons/weapon_siege_cannon.glb", "authored_weapon_kit"
        if "hand_cannon" in mid or "cannon" in mid:
            return "res://assets/models/weapons/weapon_hand_cannon.glb", "authored_weapon_kit"
        if "shotgun" in mid or "scattergun" in mid or "equalizer" in mid:
            return "res://assets/models/weapons/weapon_shotgun.glb", "authored_weapon_kit"
        if "marksman" in mid or "longbow" in mid or "sniper" in mid:
            return "res://assets/models/weapons/weapon_marksman.glb", "authored_weapon_kit"
        if "gauss" in mid or "rail" in mid:
            return "res://assets/models/weapons/weapon_gauss.glb", "authored_weapon_kit"
        if "plasma" in mid or "ion" in mid:
            return "res://assets/models/weapons/weapon_plasma.glb", "authored_weapon_kit"
        if "flame" in mid or "napalm" in mid or "thermal" in mid:
            return "res://assets/models/weapons/weapon_flamethrower.glb", "authored_weapon_kit"
        if "acid" in mid or "caustic" in mid:
            return "res://assets/models/weapons/weapon_acid_sprayer.glb", "authored_weapon_kit"
        if "grenade" in mid or "mortar" in mid:
            return "res://assets/models/weapons/weapon_grenade_launcher.glb", "authored_weapon_kit"
        if "fist" in mid or "bunker" in mid or "melee" in mid or "blade" in mid or "claw" in mid:
            return "res://assets/models/weapons/weapon_melee_bunker.glb", "authored_weapon_kit"
        return "res://assets/models/weapons/weapon_burst_rifle.glb", "authored_weapon_kit"
    if slot_int == 0:  # Head / relics / affixes
        return ("res://assets/models/mech/modules/mod_head_radar.glb" if ("radar" in mid or "scan" in mid) else "res://assets/models/mech/modules/mod_head_visor.glb"), "authored_mech_modules"
    if slot_int == 1:  # Torso
        return ("res://assets/models/mech/modules/mod_torso_armor.glb" if ("armor" in mid or "plat" in mid or "hull" in mid) else "res://assets/models/mech/modules/mod_torso_reactor.glb"), "authored_mech_modules"
    if slot_int == 3:  # Shoulder
        return ("res://assets/models/mech/modules/mod_shoulder_tesla.glb" if ("tesla" in mid or "arc" in mid or "shock" in mid) else "res://assets/models/mech/modules/mod_shoulder_missile_pod.glb"), "authored_mech_modules"
    if slot_int == 4:  # Back
        if "heat" in mid or "sink" in mid or "cool" in mid:
            return "res://assets/models/mech/modules/mod_back_heat_sinks.glb", "authored_mech_modules"
        if "shield" in mid or "nanite" in mid or "aegis" in mid:
            return "res://assets/models/mech/modules/mod_back_shield_gen.glb", "authored_mech_modules"
        return "res://assets/models/mech/modules/mod_back_jump_pack.glb", "authored_mech_modules"
    if slot_int == 5:  # Legs
        return ("res://assets/models/mech/modules/mod_legs_heavy_tread.glb" if ("track" in mid or "siege" in mid or "stomp" in mid or "heavy" in mid) else "res://assets/models/mech/modules/mod_legs_sprinter.glb"), "authored_mech_modules"
    return "res://assets/models/mech/modules/mod_utility_pod.glb", "authored_mech_modules"


def sha256_files(rel_paths: list[str]) -> str:
    h = hashlib.sha256()
    for p in sorted(rel_paths):
        with open(os.path.join(ROOT, p), "rb") as f:
            while chunk := f.read(65536):
                h.update(chunk)
    return h.hexdigest()


def main() -> None:
    weapon_paths = build_weapons()
    mod_paths = build_modules()
    enemy_paths = build_enemy_chassis()

    # Parse slot numbers for every item in ItemCatalog
    txt = open(CATALOG_PATH, "r", encoding="utf-8").read()
    slot_by_id: dict[str, int] = {}
    for b in txt.split('[sub_resource type="Resource"')[1:]:
        m_id = re.search(r'\nid = &"([^"]+)"', b)
        m_sl = re.search(r'\nslot = (\d+)', b)
        if m_id:
            slot_by_id[m_id.group(1)] = int(m_sl.group(1)) if m_sl else 0

    # Update ASSET_MANIFEST.json
    with open(MANIFEST_PATH, "r", encoding="utf-8") as f:
        manifest = json.load(f)
    entries = {e["id"]: e for e in manifest.get("entries", [])}
    today = date.today().isoformat()

    entries["authored_weapon_kit"] = {
        "id": "authored_weapon_kit",
        "name": f"IRONHEART Mech Arm Weapon Kit ({len(weapon_paths)} GLBs)",
        "type": "model",
        "source_name": "IRONHEART Project (Blender 4.0.2 Hard-Surface Kit)",
        "source_url": "https://github.com/Broiler2113/ironheart/blob/v2.1-and-assets/tools/gen_mech_assets.py",
        "author": "IRONHEART Project",
        "license": "CC0-1.0",
        "license_url": "https://creativecommons.org/publicdomain/zero/1.0/",
        "date_downloaded": today,
        "sha256": sha256_files(weapon_paths),
        "local_paths": weapon_paths,
        "modifications": "14 beveled arm weapons with Visual, Socket_Mount, MuzzlePoint, HeatGlow, EffectPoints nodes.",
        "used_in_slots": ["module.rotary.mesh", "module.autocannon.mesh", "module.plasma.mesh"],
        "approval": "approved",
    }
    entries["authored_mech_modules"] = {
        "id": "authored_mech_modules",
        "name": f"IRONHEART Mech Slot Module Kit ({len(mod_paths)} GLBs)",
        "type": "model",
        "source_name": "IRONHEART Project (Blender 4.0.2 Hard-Surface Kit)",
        "source_url": "https://github.com/Broiler2113/ironheart/blob/v2.1-and-assets/tools/gen_mech_assets.py",
        "author": "IRONHEART Project",
        "license": "CC0-1.0",
        "license_url": "https://creativecommons.org/publicdomain/zero/1.0/",
        "date_downloaded": today,
        "sha256": sha256_files(mod_paths),
        "local_paths": mod_paths,
        "modifications": "12 hard-surface module attachments across head, torso, shoulder, back, legs, and utility slots.",
        "used_in_slots": ["module.jump_pack.mesh", "module.missiles.mesh", "module.thermal_vision.mesh"],
        "approval": "approved",
    }
    entries["authored_enemy_chassis"] = {
        "id": "authored_enemy_chassis",
        "name": f"IRONHEART Enemy Mech Chassis Silhouettes & Wreck Kit ({len(enemy_paths)} GLBs)",
        "type": "model",
        "source_name": "IRONHEART Project (Blender 4.0.2 Hard-Surface Kit)",
        "source_url": "https://github.com/Broiler2113/ironheart/blob/v2.1-and-assets/tools/gen_mech_assets.py",
        "author": "IRONHEART Project",
        "license": "CC0-1.0",
        "license_url": "https://creativecommons.org/publicdomain/zero/1.0/",
        "date_downloaded": today,
        "sha256": sha256_files(enemy_paths),
        "local_paths": enemy_paths,
        "modifications": "9 enemy chassis silhouettes (strider..colossus), destroyed wreck husk, and tessellated armor plate.",
        "used_in_slots": [
            "enemy_mech.silhouette.strider.mesh", "enemy_mech.silhouette.vanguard.mesh",
            "enemy_mech.silhouette.colossus.mesh",
        ],
        "approval": "approved",
    }

    manifest["entries"] = [entries[k] for k in sorted(entries.keys())]
    with open(MANIFEST_PATH, "w", encoding="utf-8") as f:
        json.dump(manifest, f, indent=2)
        f.write("\n")

    # Map enemy archetypes -> chassis GLBs
    arch_chassis = {
        "skirmisher": "strider",
        "assault": "vanguard",
        "sniper": "mantis",
        "jammer": "jackal",
        "flamer": "centurion",
        "siege": "goliath",
        "repair_support": "bastion",
    }

    # Update data/content_slots.json: all 172 mech_modules + all 16 enemy_mechs -> real!
    with open(SLOTS_PATH, "r", encoding="utf-8") as f:
        doc = json.load(f)
    for s in doc["slots"]:
        sid = s["slot_id"]
        if sid.startswith("module.") and sid.endswith(".mesh"):
            mid = sid.split(".")[1]
            glb_path, m_id = map_module_to_glb(mid, slot_by_id.get(mid, 0))
            s["status"] = "real"
            s["path"] = glb_path
            s["manifest_ids"] = [m_id]
        elif sid.startswith("enemy_mech.silhouette.") and sid.endswith(".mesh"):
            cid = sid.split(".")[2]
            s["status"] = "real"
            s["path"] = f"res://assets/models/mech/enemy/chassis_{cid}.glb"
            s["manifest_ids"] = ["authored_enemy_chassis"]
        elif sid.startswith("enemy_mech.archetype."):
            aid = sid.split(".")[2]
            cid = arch_chassis.get(aid, "vanguard")
            s["status"] = "real"
            s["path"] = f"res://assets/models/mech/enemy/chassis_{cid}.glb"
            s["manifest_ids"] = ["authored_enemy_chassis", "authored_weapon_kit"]

    with open(SLOTS_PATH, "w", encoding="utf-8") as f:
        json.dump(doc, f, indent=2)
        f.write("\n")

    print(f"gen_mech_assets: exported {len(weapon_paths)} weapons, {len(mod_paths)} modules, {len(enemy_paths)} enemy chassis GLBs")


if __name__ == "__main__":
    main()
