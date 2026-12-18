#!/usr/bin/env python3
"""Headless Blender hard-surface generator for retro-industrial mech modules
and cockpit props (Asset Spec 8.1, 10, Appendix C).

Usage:
  blender --background --python tools/gen_modules.py -- \\
    --kind armor_plate --name armor_plate_a --output assets/models/mech/armor_plate_a_lod0.glb

Generates beveled, riveted hard-surface meshes with Godot-required empties:
  SOCKET_Mount, MUZZLE_0 (for weapons), FX_Vent, and tessellated armor variants.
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
    ap = argparse.ArgumentParser(description="Procedural hard-surface Blender generator for IRONHEART.")
    ap.add_argument("--kind", choices=["armor_plate", "cannon", "cockpit_switch"], default="armor_plate")
    ap.add_argument("--name", default="part_a")
    ap.add_argument("--output", required=True)
    return ap.parse_args(argv)


def main() -> None:
    try:
        import bpy
    except ImportError:
        print("gen_modules.py must be invoked via Blender: blender -b -P tools/gen_modules.py -- --kind ... --output ...", file=sys.stderr)
        sys.exit(2)

    args = parse_args()
    bpy.ops.wm.read_factory_settings(use_empty=True)

    root = bpy.data.objects.new(args.name, None)
    bpy.context.collection.objects.link(root)

    def add_empty(ename: str, loc: tuple[float, float, float]) -> None:
        e = bpy.data.objects.new(ename, None)
        e.empty_display_type = "ARROWS"
        e.location = loc
        e.parent = root
        bpy.context.collection.objects.link(e)

    add_empty("SOCKET_Mount", (0.0, 0.0, 0.0))

    if args.kind == "armor_plate":
        bpy.ops.mesh.primitive_cube_add(size=1.0, location=(0.0, 0.0, 0.0))
        plate = bpy.context.active_object
        plate.name = "Visual"
        plate.scale = (3.2, 2.4, 0.35)
        bpy.ops.object.transform_apply(scale=True)
        bev = plate.modifiers.new("Bevel", "BEVEL")
        bev.width = 0.08
        bev.segments = 2
        sub = plate.modifiers.new("ArmorSubdiv", "SUBSURF")
        sub.subdivision_type = "SIMPLE"
        sub.levels = 2
        sub.render_levels = 2
        plate.parent = root
        add_empty("FX_Vent", (0.0, 1.0, 0.2))
    elif args.kind == "cannon":
        bpy.ops.mesh.primitive_cube_add(size=1.0, location=(0.0, 0.0, -1.6))
        body = bpy.context.active_object
        body.name = "Visual"
        body.scale = (1.6, 1.4, 4.2)
        bpy.ops.object.transform_apply(scale=True)
        bev = body.modifiers.new("Bevel", "BEVEL")
        bev.width = 0.1
        bev.segments = 2
        body.parent = root
        bpy.ops.mesh.primitive_cylinder_add(vertices=16, radius=0.35, depth=6.5, location=(0.0, 0.1, -6.5), rotation=(1.5708, 0.0, 0.0))
        barrel = bpy.context.active_object
        barrel.name = "Barrel"
        barrel.parent = body
        add_empty("MUZZLE_0", (0.0, 0.1, -9.8))
        add_empty("FX_Vent", (0.85, 0.4, -1.2))
    else:  # cockpit_switch
        bpy.ops.mesh.primitive_cube_add(size=1.0, location=(0.0, 0.0, 0.0))
        base = bpy.context.active_object
        base.name = "Visual"
        base.scale = (0.08, 0.04, 0.12)
        bpy.ops.object.transform_apply(scale=True)
        base.parent = root
        add_empty("PANEL_Hotspot", (0.0, 0.04, 0.0))

    os.makedirs(os.path.dirname(os.path.abspath(args.output)), exist_ok=True)
    bpy.ops.export_scene.gltf(
        filepath=args.output,
        export_format="GLB",
        export_yup=True,
        export_apply=True,
    )
    print(f"gen_modules: wrote {args.output} ({args.kind})")


if __name__ == "__main__":
    main()
