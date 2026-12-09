import bpy
import sys
from pathlib import Path

args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
source = Path(args[0])
target = Path(args[1])
target.parent.mkdir(parents=True, exist_ok=True)

bpy.ops.object.select_all(action="SELECT")
bpy.ops.object.delete(use_global=False)

if hasattr(bpy.ops.wm, "obj_import"):
    bpy.ops.wm.obj_import(filepath=str(source))
else:
    bpy.ops.import_scene.obj(filepath=str(source))

objects = [obj for obj in bpy.context.scene.objects if obj.type in {"MESH", "ARMATURE", "EMPTY"}]
if not any(obj.type == "MESH" for obj in objects):
    raise RuntimeError(f"No mesh geometry imported from {source}")

bpy.ops.object.select_all(action="DESELECT")
for obj in objects:
    obj.select_set(True)
bpy.context.view_layer.objects.active = next(obj for obj in objects if obj.type == "MESH")
bpy.ops.export_scene.gltf(filepath=str(target), export_format="GLB", use_selection=True)
print(f"Converted {source} -> {target}")
