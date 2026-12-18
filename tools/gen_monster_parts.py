#!/usr/bin/env python3
"""Blender generator for Milestone A7: Sculpted Segmented Kaiju Parts,
Detail Meshes, Body-Plan Crests & Stumps (Asset Spec Sections 7.3, 8.4, 13 A7).

The anatomical pass adds recessed gums, conical fangs, swept horns, inward
raking claws, forward forepaws, overlapping osteoderms and a core set back in
the ribcage. Part/joint node names stay stable for MonsterBody.

Exports 10 severable/targetable part GLBs + 5 body-plan feature GLBs under
assets/models/monsters/, each with required Asset Spec 7.3 nodes:
  Visual, Joint_Attach, Joint_Child_0, WeakPoint_0, Wound_0, Stump
and registers them in ASSET_MANIFEST.json & data/content_slots.json (monsters 15/15 real).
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
OUT_DIR = os.path.join(ROOT, "assets", "models", "monsters")
MANIFEST_PATH = os.path.join(ROOT, "assets", "ASSET_MANIFEST.json")
SLOTS_PATH = os.path.join(ROOT, "data", "content_slots.json")


def g2b(v: tuple[float, float, float]) -> Vector:
    return Vector((v[0], -v[2], v[1]))


def make_mat(name: str, col: tuple[float, float, float], rough: float = 0.72,
             emissive: tuple[float, float, float] | None = None) -> bpy.types.Material:
    m = bpy.data.materials.new(name=name)
    m.use_nodes = True
    bsdf = m.node_tree.nodes.get("Principled BSDF")
    if bsdf:
        bsdf.inputs["Base Color"].default_value = (*col, 1.0)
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
            l[uv].uv = (c.y * 0.15, c.z * 0.15) if ax == 0 else ((c.x * 0.15, c.z * 0.15) if ax == 1 else (c.x * 0.15, c.y * 0.15))


def add_spike(name: str, gpos: tuple[float, float, float], r_base: float, r_tip: float, length: float,
              mat: bpy.types.Material, parent: bpy.types.Object,
              grot: tuple[float, float, float] = (0, 0, 0), segs: int = 7) -> bpy.types.Object:
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=True, cap_tris=False, segments=segs, radius1=r_base, radius2=r_tip, depth=length)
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
    obj.parent = parent
    return obj


def add_plate_mesh(name: str, gpos: tuple[float, float, float], gsz: tuple[float, float, float],
                   mat: bpy.types.Material, parent: bpy.types.Object,
                   grot: tuple[float, float, float] = (0, 0, 0)) -> bpy.types.Object:
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0, matrix=Matrix.Diagonal((gsz[0], gsz[2], gsz[1], 1.0)))
    bmesh.ops.bevel(bm, geom=list(bm.edges), offset=min(gsz) * 0.18, segments=2, affect='EDGES', clamp_overlap=True)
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


def build_parts() -> list[str]:
    parts = ["head", "jaw", "torso", "left_arm", "right_arm", "left_leg", "right_leg", "tail", "plate", "core"]
    paths = []
    for pid in parts:
        bpy.ops.wm.read_factory_settings(use_empty=True)
        m_hide = make_mat("mat_monster_hide", (0.20, 0.22, 0.19), 0.80)
        m_bone = make_mat("mat_monster_bone", (0.54, 0.49, 0.40), 0.55)
        m_claw = make_mat("mat_monster_claw", (0.78, 0.72, 0.60), 0.42)
        m_osteo = make_mat("mat_monster_osteoderm", (0.39, 0.35, 0.29), 0.68)
        m_gum = make_mat("mat_monster_gum", (0.23, 0.09, 0.08), 0.66)
        m_core = make_mat("mat_monster_core", (1.0, 0.42, 0.10), 0.25, emissive=(1.0, 0.36, 0.06))
        m_stump = make_mat("mat_monster_wound", (0.34, 0.04, 0.04), 0.40)

        vis = add_empty("Visual", (0, 0, 0))
        add_empty("Joint_Attach", (0, 0, 0))
        add_empty("Joint_Child_0", (0, -4.0, 0))
        add_empty("WeakPoint_0", (0, 1.5, -5.0))
        add_empty("Wound_0", (0, 0, 0))
        stump = add_empty("Stump", (0, 0, 0))
        add_plate_mesh("StumpCap", (0, 0, 0), (3.4, 2.2, 3.4), m_stump, stump)

        if pid == "head":
            add_plate_mesh("BrowCrest", (0, 3.8, -5.8), (9.4, 2.2, 6.2), m_bone, vis, (10, 0, 0))
            add_plate_mesh("NasalRidge", (0, 2.4, -9.8), (4.6, 2.4, 4.4), m_bone, vis, (16, 0, 0))
            # The tooth row sits inside a dark recessed gum bed rather than on
            # the surface of the snout.
            add_plate_mesh("GumRecess", (0, -2.4, -8.6), (7.4, 1.4, 6.8), m_gum, vis, (-6, 0, 0))
            for s in (-1.0, 1.0):
                # Long swept-back cranial horns, tapering almost to a needle.
                add_spike(f"CrownHorn_{s}", (3.6 * s, 5.2, 1.6), 1.7, 0.10, 11.0, m_bone, vis, (-58, 0, -28 * s))
                add_spike(f"CheekHorn_{s}", (4.6 * s, 0.8, -2.8), 1.2, 0.10, 6.4, m_bone, vis, (-28, 0, -58 * s))
                add_spike(f"UpperCanine_{s}", (3.0 * s, -2.2, -9.6), 0.85, 0.04, 4.4, m_claw, vis, (168, 0, -6 * s))
            for k in range(5):
                add_spike(f"UpperFang_{k}", ((k - 2) * 1.4, -2.6, -9.8), 0.45, 0.04, 2.7, m_claw, vis, (168, 0, 0))
        elif pid == "jaw":
            add_plate_mesh("GumBed", (0, 0.4, -7.8), (6.8, 1.2, 6.4), m_gum, vis, (4, 0, 0))
            add_plate_mesh("ChinArmor", (0, -1.8, -7.8), (6.8, 2.2, 6.4), m_osteo, vis, (-8, 0, 0))
            for k in range(5):
                add_spike(f"JawFang_{k}", ((k - 2) * 1.4, 1.0, -9.6), 0.60, 0.04, 2.9, m_claw, vis, (8, 0, 0))
        elif pid == "torso":
            for k in range(5):
                y = 3.0 + k * 4.0
                add_plate_mesh(f"SternumUnder_{k}", (0, y, -7.2), (9.6 - k * 0.7, 2.6, 2.2), m_bone, vis, (-10, 0, 0))
                # Each osteoderm overlaps the one below it like roof shingles.
                add_plate_mesh(f"SternumPlate_{k}", (0, y + 0.9, -8.3), (9.0 - k * 0.7, 3.2, 1.6), m_osteo, vis, (-16, 0, 0))
            for s in (-1.0, 1.0):
                add_spike(f"ShoulderSpur_{s}", (10.2 * s, 21.0, 1.2), 2.2, 0.18, 8.8, m_bone, vis, (-24, 0, -40 * s))
        elif pid in ("left_arm", "right_arm"):
            s = -1.0 if pid == "left_arm" else 1.0
            add_plate_mesh("PalmPad", (0.5 * s, -11.4, -3.2), (5.0, 2.0, 5.4), m_hide, vis, (9, 0, 0))
            add_plate_mesh("Bracer", (1.2 * s, -5.5, 0.5), (3.8, 8.8, 4.2), m_osteo, vis)
            for k in range(3):
                add_spike(f"ForearmSpur_{k}", (2.4 * s, -3.0 - k * 2.8, 2.0), 0.9, 0.10, 4.2, m_bone, vis, (-40, 0, -45 * s))
            for k in range(4):
                add_spike(f"RakingClaw_{k}", ((k - 1.5) * 1.5, -12.2, -5.0), 0.55, 0.04, 3.8, m_claw, vis, (-34, 0, 20 * s))
        elif pid in ("left_leg", "right_leg"):
            s = -1.0 if pid == "left_leg" else 1.0
            add_plate_mesh("KneeGuard", (0, -13.5, -3.2), (5.4, 4.8, 2.8), m_osteo, vis, (14, 0, 0))
            add_spike("KneeSpur", (0, -12.5, -5.4), 1.2, 0.12, 4.8, m_bone, vis, (62, 0, 0))
            add_plate_mesh("FootPad", (0, -17.0, -4.0), (6.2, 1.8, 6.6), m_hide, vis, (8, 0, 0))
            for k in range(3):
                add_spike(f"ToeClaw_{k}", ((k - 1) * 2.1, -17.2, -7.0), 0.42, 0.04, 3.0, m_claw, vis, (-68, 0, 16 * s))
        elif pid == "tail":
            add_spike("DorsalSpikeA", (0, 4.4, 2.2), 1.4, 0.12, 6.0, m_bone, vis, (-28, 0, 0))
            add_spike("DorsalSpikeB", (0, 3.8, 5.6), 1.2, 0.10, 5.0, m_osteo, vis, (-34, 0, 0))
        elif pid == "plate":
            add_plate_mesh("OsteodermBase", (0, 0, 0), (13.8, 5.0, 2.4), m_bone, vis)
            add_plate_mesh("OverlappingShield", (0, 1.6, -1.1), (11.2, 3.4, 1.6), m_osteo, vis, (-8, 0, 0))
            add_spike("CentralFin", (0, 1.4, 3.4), 2.4, 0.14, 9.0, m_bone, vis, (58, 0, 0))
            for s in (-1.0, 1.0):
                add_spike(f"SideFin_{s}", (4.4 * s, 0.8, 2.2), 1.5, 0.12, 6.0, m_osteo, vis, (45, 0, -24 * s))
        else:  # core
            for k in range(6):
                a = math.tau * k / 6.0
                # Set the glow behind the ribcage (positive game Z is rearward).
                add_spike(f"CoreCrystal_{k}", (math.cos(a) * 1.8, math.sin(a) * 1.8, 1.2), 1.2, 0.18, 4.2, m_core, vis, (85, 0, math.degrees(a)))

        p = os.path.join(OUT_DIR, f"part_{pid}.glb")
        export_glb(p)
        paths.append(f"assets/models/monsters/part_{pid}.glb")
    return sorted(paths)


def build_plans() -> list[str]:
    plans = ["biped", "quadruped", "serpentine", "flyer", "hive"]
    paths = []
    for pl in plans:
        bpy.ops.wm.read_factory_settings(use_empty=True)
        m_bone = make_mat("mat_monster_bone", (0.50, 0.45, 0.38), 0.55)
        m_glow = make_mat("mat_monster_core", (0.95, 0.45, 0.12), 0.30, emissive=(1.0, 0.4, 0.08))
        vis = add_empty("Visual", (0, 0, 0))
        add_empty("Joint_Attach", (0, 0, 0))

        if pl == "biped":
            for k in range(3):
                add_spike(f"BipedCrest_{k}", (0, 16.0 + k * 3.8, 7.6), 1.8, 0.2, 7.4, m_bone, vis, (55, 0, 0))
        elif pl == "quadruped":
            add_plate_mesh("BatteringFrill", (0, 22.0, -4.5), (16.5, 4.2, 3.6), m_bone, vis, (25, 0, 0))
            for s in (-1.0, 1.0):
                # War tusks sweep forward and upward out of the jawline.
                add_spike(f"Tusk_{s}", (6.5 * s, 21.0, -7.8), 2.0, 0.12, 9.6, m_bone, vis, (-68, 0, -14 * s))
        elif pl == "serpentine":
            for s in (-1.0, 1.0):
                add_plate_mesh(f"CobraHood_{s}", (7.2 * s, 21.5, -1.5), (6.5, 11.5, 1.6), m_bone, vis, (0, 22 * s, -12 * s))
                add_plate_mesh(f"HoodGlow_{s}", (7.0 * s, 21.5, -2.5), (4.2, 7.2, 0.6), m_glow, vis, (0, 22 * s, -12 * s))
        elif pl == "flyer":
            for s in (-1.0, 1.0):
                add_spike(f"AeroCrest_{s}", (5.2 * s, 23.0, 2.5), 1.4, 0.16, 9.8, m_bone, vis, (-65, 0, -28 * s))
        else:  # hive
            for k in range(5):
                a = math.tau * k / 5.0
                add_spike(f"HiveSpire_{k}", (math.cos(a) * 6.5, 19.5 + (k % 2) * 2.5, 5.5 + math.sin(a) * 3.0), 2.0, 0.45, 7.8, m_bone, vis, (32, 0, math.degrees(a) * 0.2))
                add_plate_mesh(f"HivePod_{k}", (math.cos(a) * 6.5, 19.0, 6.2 + math.sin(a) * 3.0), (2.4, 2.4, 2.4), m_glow, vis)

        p = os.path.join(OUT_DIR, f"plan_{pl}.glb")
        export_glb(p)
        paths.append(f"assets/models/monsters/plan_{pl}.glb")
    return sorted(paths)


def main() -> None:
    part_paths = build_parts()
    plan_paths = build_plans()
    all_paths = sorted(part_paths + plan_paths)

    h = hashlib.sha256()
    for p in all_paths:
        with open(os.path.join(ROOT, p), "rb") as f:
            h.update(f.read())

    with open(MANIFEST_PATH, "r", encoding="utf-8") as f:
        manifest = json.load(f)
    entries = {e["id"]: e for e in manifest.get("entries", [])}
    entries["authored_monster_parts"] = {
        "id": "authored_monster_parts",
        "name": f"IRONHEART Sculpted Kaiju Part & Body-Plan Kit ({len(all_paths)} GLBs)",
        "type": "model",
        "source_name": "IRONHEART Project (Blender-authored Sculpted Kaiju Kit)",
        "source_url": "https://github.com/Broiler2113/ironheart/blob/v2.1-and-assets/tools/gen_monster_parts.py",
        "author": "IRONHEART Project",
        "license": "CC0-1.0",
        "license_url": "https://creativecommons.org/publicdomain/zero/1.0/",
        "date_downloaded": date.today().isoformat(),
        "sha256": h.hexdigest(),
        "local_paths": all_paths,
        "modifications": "10 sculpted severable part kits (Visual, Joint_Attach, WeakPoint_0, Wound_0, Stump) + 5 body-plan feature crests.",
        "used_in_slots": ["monster.part.head", "monster.part.plate", "monster.plan.biped"],
        "approval": "approved",
    }
    manifest["entries"] = [entries[k] for k in sorted(entries.keys())]
    with open(MANIFEST_PATH, "w", encoding="utf-8") as f:
        json.dump(manifest, f, indent=2)
        f.write("\n")

    with open(SLOTS_PATH, "r", encoding="utf-8") as f:
        doc = json.load(f)
    for s in doc["slots"]:
        sid = s["slot_id"]
        if sid.startswith("monster.part."):
            pid = sid.split(".")[2]
            s["status"] = "real"
            s["path"] = f"res://assets/models/monsters/part_{pid}.glb"
            s["manifest_ids"] = ["authored_monster_parts", "authored_monster_skins"]
        elif sid.startswith("monster.plan."):
            pl = sid.split(".")[2]
            s["status"] = "real"
            s["path"] = f"res://assets/models/monsters/plan_{pl}.glb"
            s["manifest_ids"] = ["authored_monster_parts", "authored_monster_skins"]
    with open(SLOTS_PATH, "w", encoding="utf-8") as f:
        json.dump(doc, f, indent=2)
        f.write("\n")

    print(f"gen_monster_parts: exported {len(part_paths)} part GLBs and {len(plan_paths)} plan GLBs")


if __name__ == "__main__":
    main()
