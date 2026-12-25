"""Models made in Sculta (npm sculta-3d), brought into Blender."""
import os
import subprocess
import tempfile

import bpy


def parts(path: str) -> dict:
    """The parts of a .sculta file as meshes, by name."""
    glb = os.path.join(tempfile.mkdtemp(), "parts.glb")
    subprocess.run(["npx", "-y", "sculta-3d@0.5.1", "eval", "--scene", "--no-strict", "--out", glb, path],
                   check=True, stdout=subprocess.DEVNULL)
    bpy.ops.object.select_all(action="DESELECT")
    bpy.ops.import_scene.gltf(filepath=glb)
    found = {}
    for o in list(bpy.context.selected_objects):
        if o.type == "MESH":
            me = o.data.copy()
            me.transform(o.matrix_world)
            me.materials.clear()
            found[o.name] = me
        bpy.data.objects.remove(o, do_unlink=True)
    return found
