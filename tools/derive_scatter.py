"""Derive the dense-scatter game meshes (spec v2.3 S6; v2.4 derived processing
of real models) from the Poly Haven glTFs tools/fetch_scatter.py fetched.

    blender -b --factory-startup --python tools/derive_scatter.py

Each model keeps one variant of a set (a rock, a shrub, a fence panel and its
post), is decimated to its triangle budget, gets its origin at the centre of
its base and is written with its 1K PBR maps to
assets/models/scatter/<slug>.glb. Godot makes the LODs on import.
"""
import bpy, os, math

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "assets", "models", "scatter")

# Poly Haven id: (slug, triangle budget, nodes kept (prefix match; all when empty))
MODELS = {
    "fire_hydrant": ("hydrant", 500, []),
    "concrete_road_barrier_02": ("barrier", 300, []),
    "metal_trash_can": ("trash_can", 500, []),
    "painted_wooden_bench": ("bench", 700, []),
    "trashbag": ("trash_bag", 300, []),
    "cardboard_box_01": ("box", 200, []),
    "wooden_crate_02": ("crate", 300, []),
    "Barrel_01": ("barrel", 500, []),
    "plastic_crate_03": ("plastic_crate", 400, []),
    "propane_tank": ("propane_tank", 500, []),
    "small_lpg_tank": ("lpg_tank", 600, []),
    "rusted_wheel_rim_01": ("wheel_rim", 300, []),
    "planter_box_01": ("planter", 500, []),
    "modular_chainlink_fence": ("fence", 600, ["modular_chainlink_fence", "modular_chainlink_fence_post"]),
    "rock_moss_set_01": ("rock_moss", 300, ["rock_moss_set_01_rock01"]),
    "rock_07": ("rock", 400, []),
    "rock_09": ("rock_flat", 400, []),
    "boulder_01": ("boulder", 900, []),
    "shrub_02": ("shrub", 1500, ["shrub_02_a"]),
    "shrub_04": ("shrub_tall", 1500, []),
    "fern_02": ("fern", 800, ["fern_02_a"]),
    "tree_stump_01": ("stump", 400, []),
    "dead_tree_trunk": ("log", 700, []),
}


def tris(o):
    return sum(len(p.vertices) - 2 for p in o.data.polygons)


def derive(pid, slug, budget, keep):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=os.path.join(ROOT, "assets", "_source", "ph_" + pid, pid + "_1k.gltf"))
    meshes = [o for o in bpy.context.scene.objects if o.type == "MESH"]
    if keep:  # exact names first: "fence" must not also keep "fence_post_bracket"
        meshes = [o for o in meshes if o.name in keep]
    for o in bpy.context.scene.objects:
        if o not in meshes:
            bpy.data.objects.remove(o, do_unlink=True)
    bpy.ops.object.select_all(action="DESELECT")
    for o in meshes:
        o.select_set(True)
    bpy.context.view_layer.objects.active = meshes[0]
    if len(meshes) > 1:
        bpy.ops.object.join()
    o = bpy.context.view_layer.objects.active
    o.parent = None
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    if o.data.shape_keys:
        o.shape_key_clear()
    before = tris(o)
    # glTF splits vertices along UV and normal seams; welded, the collapse
    # can work across them (UVs stay per corner).
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.mesh.remove_doubles(threshold=0.0001)
    bpy.ops.object.mode_set(mode="OBJECT")
    for _pass in range(4):  # collapse stops short on seams: go again
        if tris(o) <= budget * 1.2:
            break
        mod = o.modifiers.new("decimate", "DECIMATE")
        mod.ratio = budget / tris(o)
        mod.use_collapse_triangulate = True
        bpy.ops.object.modifier_apply(modifier=mod.name)
    # Origin at the centre of the base (Blender z is up).
    vs = [v.co for v in o.data.vertices]
    lo = [min(v[i] for v in vs) for i in range(3)]
    hi = [max(v[i] for v in vs) for i in range(3)]
    shift = ((lo[0] + hi[0]) / 2, (lo[1] + hi[1]) / 2, lo[2])
    for v in o.data.vertices:
        v.co.x -= shift[0]
        v.co.y -= shift[1]
        v.co.z -= shift[2]
    o.location = (0, 0, 0)
    o.name = slug
    o.data.name = slug
    bpy.ops.export_scene.gltf(filepath=os.path.join(OUT, slug + ".glb"), export_format="GLB",
        use_selection=True, export_image_format="AUTO", export_apply=True)
    print("%-14s %7d -> %5d tris, %.2f x %.2f x %.2f m" % (slug, before, tris(o), hi[0] - lo[0], hi[1] - lo[1], hi[2] - lo[2]))


os.makedirs(OUT, exist_ok=True)
for pid, (slug, budget, keep) in MODELS.items():
    derive(pid, slug, budget, keep)
