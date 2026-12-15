#!/usr/bin/env python3
"""Headless Blender model normalizer (Asset Spec 5.1, 5.2, 8.1, 10).

Usage:
  blender --background --python tools/normalize_models.py -- \\
    --input path/to/raw.fbx --output assets/models/weapons/wpn_example_lod0.glb \\
    --scale 1.0 --pivot bottom --tessellate-armor

Converts FBX/OBJ/GLB/BLEND into Godot-ready glTF 2.0 (.glb) with:
- +Y up, -Z forward orientation & applied transforms
- Pivot placement (origin / bottom / center)
- Duplicate vertex welding
- Optional even-topology subdivision for tessellated mech armor plates (damage marks)
"""

import argparse
import os
import sys


def parse_args() -> argparse.Namespace:
    argv = sys.argv
    if "--" in argv:
        argv = argv[argv.index("--") + 1 :]
    else:
        argv = []
    ap = argparse.ArgumentParser(description="Normalize 3D assets to Godot glTF 2.0 (.glb) via Blender.")
    ap.add_argument("--input", required=True, help="Input model path (.fbx, .obj, .glb, .gltf, .blend)")
    ap.add_argument("--output", required=True, help="Output .glb path")
    ap.add_argument("--scale", type=float, default=1.0, help="Uniform scale factor to apply")
    ap.add_argument("--pivot", choices=["keep", "bottom", "center"], default="bottom")
    ap.add_argument("--merge-dist", type=float, default=0.0005, help="Merge-by-distance threshold (m)")
    ap.add_argument("--tessellate-armor", action="store_true", help="Add simple subdivision for armor damage-mark displacement")
    ap.add_argument("--subdiv-levels", type=int, default=2, help="Subdivision levels when --tessellate-armor is set")
    return ap.parse_args(argv)


def main() -> None:
    try:
        import bpy
        import bmesh
        from mathutils import Vector
    except ImportError:
        print("normalize_models.py must be invoked via Blender: blender -b -P tools/normalize_models.py -- --input ... --output ...", file=sys.stderr)
        sys.exit(2)

    args = parse_args()
    bpy.ops.wm.read_factory_settings(use_empty=True)

    ext = os.path.splitext(args.input)[1].lower()
    if ext == ".fbx":
        bpy.ops.import_scene.fbx(filepath=args.input)
    elif ext == ".obj":
        bpy.ops.wm.obj_import(filepath=args.input)
    elif ext in (".glb", ".gltf"):
        bpy.ops.import_scene.gltf(filepath=args.input)
    elif ext == ".blend":
        bpy.ops.wm.open_mainfile(filepath=args.input)
    else:
        raise ValueError(f"Unsupported input format: {ext}")

    meshes = [o for o in bpy.context.scene.objects if o.type == "MESH"]
    if not meshes:
        raise RuntimeError(f"No mesh objects found in {args.input}")

    # Apply uniform scale & compute combined bounding box
    for obj in meshes:
        obj.scale = (obj.scale.x * args.scale, obj.scale.y * args.scale, obj.scale.z * args.scale)
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)

    if args.pivot != "keep":
        min_v = Vector((1e9, 1e9, 1e9))
        max_v = Vector((-1e9, -1e9, -1e9))
        for obj in meshes:
            for corner in obj.bound_box:
                wc = obj.matrix_world @ Vector(corner)
                min_v.x, min_v.y, min_v.z = min(min_v.x, wc.x), min(min_v.y, wc.y), min(min_v.z, wc.z)
                max_v.x, max_v.y, max_v.z = max(max_v.x, wc.x), max(max_v.y, wc.y), max(max_v.z, wc.z)
        cx = (min_v.x + max_v.x) * 0.5
        cy = (min_v.y + max_v.y) * 0.5
        cz = min_v.z if args.pivot == "bottom" else (min_v.z + max_v.z) * 0.5
        shift = Vector((-cx, -cy, -cz))
        for obj in bpy.context.scene.objects:
            if obj.parent is None:
                obj.location += shift
        bpy.ops.object.transform_apply(location=True, rotation=False, scale=False)

    # Weld duplicates and optional armor tessellation
    for obj in meshes:
        bm = bmesh.new()
        bm.from_mesh(obj.data)
        bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=args.merge_dist)
        bm.to_mesh(obj.data)
        bm.free()
        if args.tessellate_armor:
            mod = obj.modifiers.new(name="ArmorSubdiv", type="SUBSURF")
            mod.subdivision_type = "SIMPLE"
            mod.levels = args.subdiv_levels
            mod.render_levels = args.subdiv_levels
            bpy.context.view_layer.objects.active = obj
            bpy.ops.object.modifier_apply(modifier=mod.name)

    os.makedirs(os.path.dirname(os.path.abspath(args.output)), exist_ok=True)
    bpy.ops.export_scene.gltf(
        filepath=args.output,
        export_format="GLB",
        export_yup=True,
        export_apply=True,
        export_texcoords=True,
        export_normals=True,
    )
    print(f"normalize_models: exported {args.output} ({len(meshes)} mesh objects)")


if __name__ == "__main__":
    main()
