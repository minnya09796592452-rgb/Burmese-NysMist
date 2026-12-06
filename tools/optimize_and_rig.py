import bpy
import os
import sys
import json
from mathutils import Vector

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
SOURCE_FBX = os.path.join(ROOT, "assets", "source", "character_source.fbx")
TARGET_GLB = os.path.join(ROOT, "assets", "source", "nyamist_player_source.glb")
OUT = os.path.join(ROOT, "output")
os.makedirs(OUT, exist_ok=True)

def meshes():
    return [o for o in bpy.context.scene.objects if o.type == "MESH"]

def armatures():
    return [o for o in bpy.context.scene.objects if o.type == "ARMATURE"]

def deselect_all():
    bpy.ops.object.select_all(action="DESELECT")

def world_bounds(objects):
    pts = [o.matrix_world @ Vector(corner) for o in objects for corner in o.bound_box]
    if not pts:
        raise RuntimeError("Target GLB contains no mesh geometry.")
    return Vector(tuple(min(p[i] for p in pts) for i in range(3))), Vector(tuple(max(p[i] for p in pts) for i in range(3)))

# Start clean, import the supplied Mixamo FBX as the skeleton donor.
bpy.ops.object.select_all(action="SELECT")
bpy.ops.object.delete(use_global=False)
bpy.ops.import_scene.fbx(filepath=SOURCE_FBX)
donor_armatures = armatures()
if not donor_armatures:
    raise RuntimeError("The downloaded FBX has no armature/skeleton; cannot transfer its bones.")
rig = max(donor_armatures, key=lambda a: len(a.data.bones))
rig.name = "NyaMist_Mixamo_Rig"
rig.data.name = "NyaMist_Mixamo_Skeleton"
donor_meshes = meshes()

# Keep the donor armature only. The donor character mesh is not the target body.
for obj in donor_meshes:
    bpy.data.objects.remove(obj, do_unlink=True)
for other in list(armatures()):
    if other != rig:
        bpy.data.objects.remove(other, do_unlink=True)

# Import the Burmese target character.
bpy.ops.import_scene.gltf(filepath=TARGET_GLB)
target_meshes = meshes()
if not target_meshes:
    raise RuntimeError("The supplied GLB contains no mesh objects.")

# Measure and report the target before modifying it.
bpy.context.view_layer.update()
lo, hi = world_bounds(target_meshes)
target_height = hi.z - lo.z
if target_height <= 0:
    raise RuntimeError("Target model has invalid height/bounds.")

# Fit donor skeleton's overall height and vertical placement to the target.
# Bone-by-bone joint fitting is intentionally not guessed; verify pose alignment in Mixamo.
rig_height = max((rig.matrix_world @ b.tail_local).z for b in rig.data.bones) - min((rig.matrix_world @ b.head_local).z for b in rig.data.bones)
if rig_height > 1e-6:
    scale = target_height / rig_height
    rig.scale = (scale, scale, scale)
    bpy.context.view_layer.update()
rig.location.z = lo.z
bpy.context.view_layer.update()

# Decimate conservatively toward a total budget of about 25k triangles.
def tri_count(obj):
    deps = bpy.context.evaluated_depsgraph_get()
    eval_obj = obj.evaluated_get(deps)
    mesh = eval_obj.to_mesh()
    count = sum(max(0, len(p.vertices) - 2) for p in mesh.polygons)
    eval_obj.to_mesh_clear()
    return count

before = sum(tri_count(o) for o in target_meshes)
budget = 25000
ratio = min(1.0, budget / max(before, 1))
for obj in target_meshes:
    mod = obj.modifiers.new(name="Mobile_Optimization_Decimate", type="DECIMATE")
    mod.decimate_type = "COLLAPSE"
    mod.ratio = ratio
    mod.use_collapse_triangulate = True
    deselect_all()
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.modifier_apply(modifier=mod.name)

# Bind every target mesh to the donor armature using Blender automatic weights.
# This preserves the target's geometry/materials while using the downloaded FBX bones.
failures = []
for obj in target_meshes:
    deselect_all()
    rig.select_set(True)
    obj.select_set(True)
    bpy.context.view_layer.objects.active = rig
    try:
        bpy.ops.object.parent_set(type="ARMATURE_AUTO")
    except Exception as exc:
        failures.append(f"{obj.name}: {exc}")

if failures:
    raise RuntimeError("Automatic skin weighting failed: " + " | ".join(failures))

# Confirm that meshes received vertex groups and an armature modifier.
for obj in target_meshes:
    if not obj.vertex_groups or not any(m.type == "ARMATURE" and m.object == rig for m in obj.modifiers):
        raise RuntimeError(f"Mesh {obj.name} did not receive valid armature weights/modifier.")

after = sum(tri_count(o) for o in target_meshes)
# Export optimized GLB with the armature and target meshes.
deselect_all()
rig.select_set(True)
for obj in target_meshes:
    obj.select_set(True)
bpy.context.view_layer.objects.active = rig
glb_out = os.path.join(OUT, "NyaMist_Player_Optimized.glb")
bpy.ops.export_scene.gltf(filepath=glb_out, export_format="GLB", use_selection=True, export_apply=True)

# Export FBX for Mixamo upload. Keep the donor skeleton and target mesh only.
fbx_out = os.path.join(OUT, "NyaMist_Player_Mixamo.fbx")
bpy.ops.export_scene.fbx(
    filepath=fbx_out,
    use_selection=True,
    object_types={"ARMATURE", "MESH"},
    add_leaf_bones=False,
    bake_anim=False,
    apply_scale_options="FBX_SCALE_ALL",
    path_mode="COPY",
    embed_textures=True
)

report = {
    "source_glb": os.path.basename(TARGET_GLB),
    "donor_fbx": os.path.basename(SOURCE_FBX),
    "rig_name": rig.name,
    "bone_count": len(rig.data.bones),
    "mesh_count": len(target_meshes),
    "triangles_before": before,
    "triangles_after": after,
    "target_height": target_height,
    "automatic_weights": "success",
    "warning": "Automatic weights and global rig height fit were applied. Inspect joint alignment, A/T-pose match, and deformations in Blender/Mixamo before production use."
}
with open(os.path.join(OUT, "processing_report.json"), "w", encoding="utf-8") as f:
    json.dump(report, f, indent=2)
print(json.dumps(report, indent=2))

# Re-run pipeline after configuring Blender OpenColorIO environment in workflow.
