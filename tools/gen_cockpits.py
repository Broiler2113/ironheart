#!/usr/bin/env python3
"""Blender 4.0.2 generator for all 6 IRONHEART cockpit interior .glb kits (A4).

Run via: blender --background --python tools/gen_cockpits.py
Matches exact coordinates from data/mech/cockpit_bank.tres and guarantees every
required node per Asset Spec 7.3 & Spec v2.1 Section 6:
  Camera_Eye, GlassRegion_*, Strut_*, Screen_S1..S7, Panel_0..Panel_11,
  Light_Interior, Light_ImpactFlash
and clean beveled retro-industrial hard-surface geometry under 300k tris.
"""

import math
import os
import sys

import bpy
import bmesh
from mathutils import Euler, Matrix, Vector

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT_DIR = os.path.join(ROOT, "assets", "models", "cockpit")

# Exact variant definitions mirroring data/mech/cockpit_bank.tres (Godot Y-up, -Z forward).
COCKPITS = {
    "split_dual_pane": {
        "style": "industrial_standard",
        "eye": (0.0, 0.45, -0.35),
        "panes": [
            ("left", (-1.12, 0.50, -2.10), (1.90, 1.65), (0, 0, 0)),
            ("right", (1.12, 0.50, -2.10), (1.90, 1.65), (0, 0, 0)),
        ],
        "struts": [
            ((0.0, 0.50, -2.04), (0.24, 1.75, 0.24), (0, 0, 0)),
            ((-2.14, 0.50, -2.04), (0.16, 1.75, 0.24), (0, 0, 0)),
            ((2.14, 0.50, -2.04), (0.16, 1.75, 0.24), (0, 0, 0)),
        ],
        "screens": {
            "S1": ((-0.96, -0.34, -1.78), (0.54, 0.34)),
            "S2": ((-0.34, -0.34, -1.78), (0.54, 0.34)),
            "S3": ((0.96, -0.34, -1.78), (0.54, 0.34)),
            "S4": ((0.34, -0.34, -1.78), (0.54, 0.34)),
            "S5": ((-1.50, -0.06, -1.42), (0.56, 0.35)),
            "S6": ((1.50, -0.06, -1.42), (0.56, 0.35)),
            "S7": ((1.52, 0.44, -1.28), (0.54, 0.34)),
        },
        "window_top": 1.38,
        "window_bot": -0.36,
    },
    "panoramic_canopy": {
        "style": "canopy_aero",
        "eye": (0.0, 0.45, -0.35),
        "panes": [
            ("main", (0.0, 0.56, -2.10), (3.40, 2.05), (0, 0, 0)),
            ("side_l", (-2.05, 0.56, -1.65), (1.15, 1.90), (0, 38, 0)),
            ("side_r", (2.05, 0.56, -1.65), (1.15, 1.90), (0, -38, 0)),
        ],
        "struts": [
            ((-1.74, 0.56, -2.02), (0.08, 2.05, 0.14), (0, 0, 0)),
            ((1.74, 0.56, -2.02), (0.08, 2.05, 0.14), (0, 0, 0)),
        ],
        "screens": {
            "S1": ((-0.98, -0.44, -1.78), (0.54, 0.34)),
            "S2": ((-0.34, -0.44, -1.80), (0.54, 0.34)),
            "S3": ((0.98, -0.44, -1.78), (0.54, 0.34)),
            "S4": ((0.34, -0.44, -1.80), (0.54, 0.34)),
            "S5": ((-1.55, -0.34, -1.42), (0.54, 0.34)),
            "S6": ((1.55, -0.34, -1.42), (0.54, 0.34)),
            "S7": ((1.62, -0.02, -1.16), (0.52, 0.33)),
        },
        "window_top": 1.62,
        "window_bot": -0.48,
    },
    "wide_visor": {
        "style": "visor_tac",
        "eye": (0.0, 0.45, -0.35),
        "panes": [
            ("visor_center", (0.0, 0.66, -2.10), (4.20, 1.32), (0, 0, 0)),
        ],
        "struts": [
            ((-2.18, 0.66, -2.04), (0.16, 1.40, 0.22), (0, 0, 0)),
            ((2.18, 0.66, -2.04), (0.16, 1.40, 0.22), (0, 0, 0)),
        ],
        "screens": {
            "S1": ((-0.94, -0.30, -1.76), (0.56, 0.34)),
            "S2": ((-0.32, -0.30, -1.76), (0.56, 0.34)),
            "S3": ((0.94, -0.30, -1.76), (0.56, 0.34)),
            "S4": ((0.32, -0.30, -1.76), (0.56, 0.34)),
            "S5": ((-1.48, -0.14, -1.44), (0.56, 0.35)),
            "S6": ((1.48, -0.14, -1.44), (0.56, 0.35)),
            "S7": ((1.52, 0.24, -1.32), (0.54, 0.34)),
        },
        "window_top": 1.36,
        "window_bot": -0.04,
    },
    "quad_pane": {
        "style": "industrial_heavy",
        "eye": (0.0, 0.45, -0.35),
        "panes": [
            ("top_left", (-1.05, 0.96, -2.10), (1.85, 0.78), (0, 0, 0)),
            ("top_right", (1.05, 0.96, -2.10), (1.85, 0.78), (0, 0, 0)),
            ("bot_left", (-1.05, 0.06, -2.10), (1.85, 0.78), (0, 0, 0)),
            ("bot_right", (1.05, 0.06, -2.10), (1.85, 0.78), (0, 0, 0)),
        ],
        "struts": [
            ((0.0, 0.51, -2.04), (0.20, 1.80, 0.24), (0, 0, 0)),
            ((0.0, 0.51, -2.04), (4.10, 0.14, 0.24), (0, 0, 0)),
        ],
        "screens": {
            "S1": ((-0.96, -0.44, -1.74), (0.54, 0.34)),
            "S2": ((-0.34, -0.44, -1.74), (0.54, 0.34)),
            "S3": ((0.96, -0.44, -1.74), (0.54, 0.34)),
            "S4": ((0.34, -0.44, -1.74), (0.54, 0.34)),
            "S5": ((-1.52, -0.18, -1.36), (0.56, 0.35)),
            "S6": ((1.52, -0.18, -1.36), (0.56, 0.35)),
            "S7": ((1.54, 0.34, -1.26), (0.54, 0.34)),
        },
        "window_top": 1.42,
        "window_bot": -0.38,
    },
    "dome": {
        "style": "dome_recon",
        "eye": (0.0, 0.45, -0.35),
        "panes": [
            ("front", (0.0, 0.62, -2.05), (2.60, 1.50), (0, 0, 0)),
            ("upper", (0.0, 1.48, -1.48), (2.50, 1.15), (42, 0, 0)),
            ("dome_l", (-1.78, 0.72, -1.48), (1.45, 1.45), (0, 48, 0)),
            ("dome_r", (1.78, 0.72, -1.48), (1.45, 1.45), (0, -48, 0)),
        ],
        "struts": [
            ((-1.34, 0.62, -1.98), (0.08, 1.55, 0.14), (0, 0, 0)),
            ((1.34, 0.62, -1.98), (0.08, 1.55, 0.14), (0, 0, 0)),
        ],
        "screens": {
            "S1": ((-0.96, -0.34, -1.72), (0.54, 0.34)),
            "S2": ((-0.34, -0.34, -1.74), (0.54, 0.34)),
            "S3": ((0.96, -0.34, -1.72), (0.54, 0.34)),
            "S4": ((0.34, -0.34, -1.74), (0.54, 0.34)),
            "S5": ((-1.45, -0.26, -1.35), (0.54, 0.34)),
            "S6": ((1.45, -0.26, -1.35), (0.54, 0.34)),
            "S7": ((-1.45, 0.18, -1.16), (0.52, 0.33)),
        },
        "window_top": 1.68,
        "window_bot": -0.18,
    },
    "narrow_slit": {
        "style": "bunker_armor",
        "eye": (0.0, 0.45, -0.35),
        "panes": [
            ("slit", (0.0, 0.72, -2.10), (3.10, 0.68), (0, 0, 0)),
        ],
        "struts": [
            ((-1.66, 0.72, -2.02), (0.24, 0.84, 0.28), (0, 0, 0)),
            ((1.66, 0.72, -2.02), (0.24, 0.84, 0.28), (0, 0, 0)),
        ],
        "screens": {
            "S1": ((-0.96, -0.28, -1.76), (0.58, 0.36)),
            "S2": ((-0.32, -0.28, -1.76), (0.58, 0.36)),
            "S3": ((0.96, -0.28, -1.76), (0.58, 0.36)),
            "S4": ((0.32, -0.28, -1.76), (0.58, 0.36)),
            "S5": ((-0.96, 0.12, -1.78), (0.56, 0.34)),
            "S6": ((0.0, 0.12, -1.78), (0.56, 0.34)),
            "S7": ((0.96, 0.12, -1.78), (0.56, 0.34)),
        },
        "window_top": 1.10,
        "window_bot": 0.34,
    },
}


def godot_to_blender(v: tuple[float, float, float]) -> Vector:
    # Godot (X, Y_up, Z_back) -> Blender (X, -Z_forward, Y_up) so glTF export (+Y up) restores Godot exactly!
    return Vector((v[0], -v[2], v[1]))


def make_mat(name: str, color: tuple[float, float, float], metallic: float = 0.35, roughness: float = 0.65,
             emission: tuple[float, float, float] | None = None) -> bpy.types.Material:
    m = bpy.data.materials.new(name=name)
    m.use_nodes = True
    bsdf = m.node_tree.nodes.get("Principled BSDF")
    if bsdf:
        bsdf.inputs["Base Color"].default_value = (*color, 1.0)
        bsdf.inputs["Metallic"].default_value = metallic
        bsdf.inputs["Roughness"].default_value = roughness
        if emission:
            bsdf.inputs["Emission Color"].default_value = (*emission, 1.0)
            bsdf.inputs["Emission Strength"].default_value = 2.5
    return m


def add_box(name: str, g_pos: tuple[float, float, float], g_size: tuple[float, float, float],
            mat: bpy.types.Material, g_rot_deg: tuple[float, float, float] = (0.0, 0.0, 0.0),
            bevel: float = 0.018) -> bpy.types.Object:
    bm = bmesh.new()
    # Blender size: (sx, sz, sy) because Y/Z swapped
    bmesh.ops.create_cube(bm, size=1.0, matrix=Matrix.Diagonal((g_size[0], g_size[2], g_size[1], 1.0)))
    if bevel > 0.0 and min(g_size) > bevel * 3.0:
        bmesh.ops.bevel(bm, geom=list(bm.edges), offset=bevel, segments=2, affect='EDGES', clamp_overlap=True)
    # Assign clean box UVs
    uv_layer = bm.loops.layers.uv.verify()
    for f in bm.faces:
        n = f.normal
        ax = max(range(3), key=lambda i: abs(n[i]))
        for l in f.loops:
            co = l.vert.co
            if ax == 0:
                l[uv_layer].uv = (co.y * 0.5, co.z * 0.5)
            elif ax == 1:
                l[uv_layer].uv = (co.x * 0.5, co.z * 0.5)
            else:
                l[uv_layer].uv = (co.x * 0.5, co.y * 0.5)
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    obj.location = godot_to_blender(g_pos)
    rx, ry, rz = [math.radians(a) for a in g_rot_deg]
    obj.rotation_euler = Euler((rx, -rz, ry), 'XYZ')
    obj.data.materials.append(mat)
    return obj


def add_cyl(name: str, g_pos: tuple[float, float, float], r: float, depth: float,
            mat: bpy.types.Material, segs: int = 12,
            b_rot_deg: tuple[float, float, float] = (0.0, 0.0, 0.0)) -> bpy.types.Object:
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=True, cap_tris=False, segments=segs, radius1=r, radius2=r, depth=depth)
    uv_layer = bm.loops.layers.uv.verify()
    for f in bm.faces:
        for l in f.loops:
            l[uv_layer].uv = (l.vert.co.x, l.vert.co.z)
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    obj.location = godot_to_blender(g_pos)
    obj.rotation_euler = Euler([math.radians(a) for a in b_rot_deg], 'XYZ')
    obj.data.materials.append(mat)
    return obj


def add_empty(name: str, g_pos: tuple[float, float, float], g_rot_deg: tuple[float, float, float] = (0.0, 0.0, 0.0)) -> bpy.types.Object:
    obj = bpy.data.objects.new(name, None)
    bpy.context.collection.objects.link(obj)
    obj.location = godot_to_blender(g_pos)
    rx, ry, rz = [math.radians(a) for a in g_rot_deg]
    obj.rotation_euler = Euler((rx, -rz, ry), 'XYZ')
    return obj


def build_cockpit(cid: str, cfg: dict) -> None:
    bpy.ops.wm.read_factory_settings(use_empty=True)

    # Retro-industrial material palette (mapped to master PBR materials on import/runtime)
    mat_hull = make_mat("mat_cockpit_hull", (0.16, 0.17, 0.15), metallic=0.40, roughness=0.62)
    mat_frame = make_mat("mat_cockpit_frame", (0.24, 0.25, 0.26), metallic=0.72, roughness=0.45)
    mat_trim = make_mat("mat_cockpit_trim", (0.64, 0.44, 0.10), metallic=0.35, roughness=0.52)
    mat_rubber = make_mat("mat_cockpit_rubber", (0.09, 0.095, 0.10), metallic=0.05, roughness=0.88)
    mat_amber = make_mat("mat_cockpit_amber", (0.95, 0.65, 0.12), metallic=0.1, roughness=0.3, emission=(1.0, 0.68, 0.12))
    mat_green = make_mat("mat_cockpit_green", (0.18, 0.85, 0.35), metallic=0.1, roughness=0.3, emission=(0.2, 0.9, 0.35))

    # Required node: Camera_Eye
    add_empty("Camera_Eye", cfg["eye"])

    # Heavy beveled hull shell: floor deck + side bulkheads + overhead roll-cage ribs + rear armor
    add_box("Hull_Floor", (0.0, -1.52, -0.15), (5.2, 0.16, 4.5), mat_hull, bevel=0.03)
    add_box("Hull_Floor_Grate", (0.0, -1.42, -0.55), (2.4, 0.04, 2.2), mat_frame, bevel=0.01)
    add_box("Hull_RearBulkhead", (0.0, 0.15, 2.15), (5.2, 3.4, 0.20), mat_hull, bevel=0.03)
    for side in (-1, 1):
        add_box(f"Hull_SideWall_{side}", (2.68 * side, -0.15, 0.0), (0.18, 3.1, 4.4), mat_hull, bevel=0.03)
        # Side conduit rails & hydraulic hoses
        add_cyl(f"Conduit_Upper_{side}", (2.48 * side, 0.85, -0.2), 0.055, 3.8, mat_frame, 10, (90, 0, 0))
        add_cyl(f"Conduit_Lower_{side}", (2.46 * side, -0.55, -0.3), 0.065, 3.6, mat_rubber, 10, (90, 0, 0))
        add_box(f"Rib_Side_{side}_A", (2.52 * side, 0.15, -0.9), (0.18, 3.0, 0.18), mat_frame, bevel=0.02)
        add_box(f"Rib_Side_{side}_B", (2.52 * side, 0.15, 0.55), (0.18, 3.0, 0.18), mat_frame, bevel=0.02)

    # Overhead ceiling & armored ribs (leave top open for Observation Dome upper glass!)
    if cid != "dome":
        add_box("Hull_Ceiling", (0.0, 1.84, -0.05), (5.2, 0.16, 4.4), mat_hull, bevel=0.03)
        for z_rib in (-1.55, -0.55, 0.45):
            add_box(f"Ceiling_Rib_{z_rib:.2f}", (0.0, 1.72, z_rib), (5.0, 0.14, 0.16), mat_frame, bevel=0.02)
    else:
        add_box("Hull_Ceiling_Rear", (0.0, 1.84, 0.65), (5.2, 0.16, 2.8), mat_hull, bevel=0.03)
        add_box("Dome_Arch_Ring", (0.0, 1.66, -0.78), (4.8, 0.14, 0.18), mat_frame, bevel=0.02)

    # Lower front armored chin bulkhead & glare shield below window
    wbot = cfg["window_bot"]
    wtop = cfg["window_top"]
    chin_h = max(0.35, wbot + 1.52)
    add_box("Bulkhead_FrontLower", (0.0, -1.52 + chin_h * 0.5, -2.14), (5.2, chin_h, 0.22), mat_hull, bevel=0.03)
    # Upper visor armor brow above window
    brow_h = max(0.22, 1.84 - wtop)
    add_box("Bulkhead_FrontBrow", (0.0, wtop + brow_h * 0.5, -2.12), (5.2, brow_h, 0.28), mat_hull, bevel=0.03)
    add_box("Brow_HazardTrim", (0.0, wtop + 0.04, -1.96), (3.8, 0.045, 0.05), mat_trim, bevel=0.008)

    # Narrow-slit bunker extra armor cheeks & side shutters
    if cid == "narrow_slit":
        for side in (-1, 1):
            add_box(f"Bunker_Cheek_{side}", (2.22 * side, 0.72, -2.06), (0.92, 0.92, 0.34), mat_hull, bevel=0.03)

    # Variant-specific armored window struts (Required Strut_* nodes!)
    for idx, (spos, ssz, srot) in enumerate(cfg["struts"]):
        add_box(f"Strut_{idx}", spos, ssz, mat_frame, srot, bevel=0.018)
        # Riveted gusset plates at top & bottom of vertical struts
        if ssz[1] > ssz[0]:
            add_box(f"Strut_{idx}_GussetTop", (spos[0], spos[1] + ssz[1] * 0.44, spos[2] + 0.04),
                    (ssz[0] + 0.08, 0.16, ssz[2] + 0.06), mat_hull, srot, bevel=0.012)
            add_box(f"Strut_{idx}_GussetBot", (spos[0], spos[1] - ssz[1] * 0.44, spos[2] + 0.04),
                    (ssz[0] + 0.08, 0.16, ssz[2] + 0.06), mat_hull, srot, bevel=0.012)

    # Required GlassRegion_* markers (exact pose matching CockpitDef.glass_panes)
    for pid, ppos, psz, prot in cfg["panes"]:
        add_empty(f"GlassRegion_{pid}", ppos, prot)
        # Thin perimeter rubber gasket frame around each pane
        add_box(f"Gasket_{pid}_Top", (ppos[0], ppos[1] + psz[1] * 0.5, ppos[2] + 0.02), (psz[0] + 0.04, 0.05, 0.06), mat_rubber, prot, bevel=0.006)
        add_box(f"Gasket_{pid}_Bot", (ppos[0], ppos[1] - psz[1] * 0.5, ppos[2] + 0.02), (psz[0] + 0.04, 0.05, 0.06), mat_rubber, prot, bevel=0.006)

    # Shared retro-industrial lower console desk, knee bolsters, throttle & stick grips
    # Seated below S1..S7 screen bottoms so CRT quads remain 100% unobstructed.
    add_box("Console_DeskMain", (0.0, -0.84, -1.62), (4.4, 0.14, 1.05), mat_hull, (22.0, 0.0, 0.0), bevel=0.025)
    add_box("Console_Pedestal", (0.0, -1.24, -1.68), (4.2, 0.72, 0.88), mat_hull, bevel=0.03)
    add_box("Console_GlareLip", (0.0, -0.66, -1.16), (4.45, 0.06, 0.08), mat_trim, bevel=0.012)
    add_box("Console_PadLeft", (-1.92, -0.66, -0.95), (0.55, 0.28, 1.15), mat_hull, (0.0, 18.0, 0.0), bevel=0.02)
    add_box("Console_PadRight", (1.92, -0.66, -0.95), (0.55, 0.28, 1.15), mat_hull, (0.0, -18.0, 0.0), bevel=0.02)

    # Left throttle quadrant & right HOTAS control column (beveled industrial hardware)
    add_box("Throttle_Base", (-0.82, -0.92, -0.78), (0.28, 0.16, 0.42), mat_frame, bevel=0.015)
    add_cyl("Throttle_Arm", (-0.82, -0.72, -0.82), 0.022, 0.34, mat_frame, 10, (-18, 0, 0))
    add_box("Throttle_Grip", (-0.82, -0.58, -0.88), (0.22, 0.07, 0.08), mat_rubber, bevel=0.012)
    add_box("Stick_Base", (0.78, -0.94, -0.72), (0.26, 0.18, 0.26), mat_frame, bevel=0.015)
    add_cyl("Stick_Shaft", (0.78, -0.72, -0.74), 0.024, 0.38, mat_rubber, 10, (12, 0, 0))
    add_box("Stick_Head", (0.78, -0.54, -0.78), (0.09, 0.12, 0.11), mat_frame, bevel=0.012)

    # Required Screen_S1..S7 mount markers (beveled screen housings oriented to eye by Cockpit)
    for sid, (spos, _ssz) in cfg["screens"].items():
        add_empty(f"Screen_{sid}", spos)

    # 12 physical Panel_* switch/button/lever housings along lower console rail
    for idx in range(12):
        px = (idx - 5.5) * 0.20
        py = -0.58
        pz = -1.26
        add_empty(f"Panel_{idx}", (px, py, pz))
        # Guarded switch bezel & indicator bezel
        add_box(f"SwitchHousing_{idx}", (px, py - 0.02, pz), (0.14, 0.04, 0.12), mat_frame, (26.0, 0.0, 0.0), bevel=0.006)
        if idx in (5, 7, 8, 9, 10, 11):
            add_box(f"SwitchGuard_{idx}", (px, py + 0.015, pz - 0.02), (0.09, 0.035, 0.06), mat_trim, (26.0, 0.0, 0.0), bevel=0.004)

    # Analog industrial pressure/heat dial cluster on left & right cheek consoles
    for side in (-1, 1):
        for k in range(3):
            dx = 1.72 * side
            dy = -0.34
            dz = -0.75 - k * 0.22
            add_cyl(f"GaugeRim_{side}_{k}", (dx, dy, dz), 0.075, 0.04, mat_frame, 14, (0, 0, 0))
            add_cyl(f"GaugeFace_{side}_{k}", (dx, dy + 0.018, dz), 0.06, 0.01, mat_amber if k == 0 else mat_green, 12, (0, 0, 0))

    # Armored pilot ejection seat + side bolsters + 5-point harness straps
    add_box("Seat_Pan", (0.0, -0.78, 0.35), (1.02, 0.24, 1.02), mat_rubber, bevel=0.03)
    add_box("Seat_Back", (0.0, 0.14, 0.96), (0.98, 1.62, 0.24), mat_rubber, bevel=0.03)
    add_box("Seat_Headrest", (0.0, 1.08, 0.88), (0.62, 0.36, 0.22), mat_frame, bevel=0.025)
    for side in (-1, 1):
        add_box(f"Seat_Bolster_{side}", (0.56 * side, -0.05, 0.72), (0.14, 1.15, 0.38), mat_hull, bevel=0.02)
        add_box(f"Harness_Strap_{side}", (0.26 * side, 0.22, 0.81), (0.09, 1.18, 0.04), mat_trim, bevel=0.008)

    # Required Light_* nodes
    add_empty("Light_Interior", (0.0, 1.50, 0.20))
    add_empty("Light_ImpactFlash", (0.0, 0.80, -1.60))
    add_box("Overhead_LampFixture", (0.0, 1.66, 0.20), (0.52, 0.07, 0.22), mat_frame, bevel=0.01)

    os.makedirs(OUT_DIR, exist_ok=True)
    out_path = os.path.join(OUT_DIR, f"cockpit_{cid}.glb")
    bpy.ops.export_scene.gltf(
        filepath=out_path,
        export_format='GLB',
        export_yup=True,
        export_apply=True,
        export_materials='EXPORT',
    )
    tris = sum(len(o.data.polygons) * 2 for o in bpy.data.objects if o.type == 'MESH')
    print(f"gen_cockpits: exported {out_path} (~{tris} tris, {len(bpy.data.objects)} nodes)")


def main() -> None:
    for cid, cfg in COCKPITS.items():
        build_cockpit(cid, cfg)


if __name__ == "__main__":
    main()
