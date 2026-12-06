import bpy
import json
import math
import os
from collections import Counter

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
INPUT = os.path.join(ROOT, "output", "NyaMist_Player_Optimized.glb")
OUT = os.path.join(ROOT, "output", "rig_diagnostics.json")

if not os.path.isfile(INPUT):
    raise RuntimeError(f"Missing rigged GLB: {INPUT}")

bpy.ops.object.select_all(action="SELECT")
bpy.ops.object.delete(use_global=False)
bpy.ops.import_scene.gltf(filepath=INPUT)

meshes = [o for o in bpy.context.scene.objects if o.type == "MESH"]
rigs = [o for o in bpy.context.scene.objects if o.type == "ARMATURE"]
if not meshes or not rigs:
    raise RuntimeError("Diagnostic import must contain at least one mesh and one armature.")
rig = max(rigs, key=lambda a: len(a.data.bones))
bone_names = {b.name for b in rig.data.bones}

def components(obj):
    mesh = obj.data
    adjacency = [[] for _ in mesh.vertices]
    for edge in mesh.edges:
        a, b = edge.vertices
        adjacency[a].append(b)
        adjacency[b].append(a)
    seen = set()
    sizes = []
    for start in range(len(mesh.vertices)):
        if start in seen:
            continue
        stack = [start]
        seen.add(start)
        count = 0
        while stack:
            v = stack.pop()
            count += 1
            for n in adjacency[v]:
                if n not in seen:
                    seen.add(n)
                    stack.append(n)
        sizes.append(count)
    sizes.sort(reverse=True)
    return sizes[:20]

mesh_reports = []
all_weight_values = []
for obj in meshes:
    deform_groups = [g for g in obj.vertex_groups if g.name in bone_names]
    missing_groups = sorted(bone_names - {g.name for g in deform_groups})
    weighted_vertices = 0
    unweighted_vertices = 0
    max_influences = 0
    bad_weights = 0
    for v in obj.data.vertices:
        weights = []
        for assignment in v.groups:
            if assignment.group < len(obj.vertex_groups):
                group = obj.vertex_groups[assignment.group]
                if group.name in bone_names and assignment.weight > 0:
                    weights.append(assignment.weight)
        if weights:
            weighted_vertices += 1
            max_influences = max(max_influences, len(weights))
            all_weight_values.extend(weights)
            if not all(math.isfinite(w) and 0 <= w <= 1.0001 for w in weights):
                bad_weights += 1
        else:
            unweighted_vertices += 1
    arm_mods = [m for m in obj.modifiers if m.type == "ARMATURE" and m.object == rig]
    mesh_reports.append({
        "mesh": obj.name,
        "vertices": len(obj.data.vertices),
        "polygons": len(obj.data.polygons),
        "connected_component_vertex_counts_top20": components(obj),
        "armature_modifier_count": len(arm_mods),
        "bone_vertex_groups": len(deform_groups),
        "missing_bone_groups": missing_groups,
        "weighted_vertices": weighted_vertices,
        "unweighted_vertices": unweighted_vertices,
        "max_bone_influences_on_one_vertex": max_influences,
        "invalid_weight_vertices": bad_weights
    })

# Reversible evaluated-deformation tests. Capture evaluated world-space vertices
# after an explicit dependency-graph update, then restore each pose exactly.
pose_tests = []
for obj in meshes:
    for mod in obj.modifiers:
        if mod.type == "ARMATURE" and mod.object == rig:
            mod.show_viewport = True
            mod.show_render = True
            mod.use_vertex_groups = True
            mod.use_bone_envelopes = False

def evaluated_world_vertices(obj):
    bpy.context.view_layer.update()
    depsgraph = bpy.context.evaluated_depsgraph_get()
    depsgraph.update()
    ev = obj.evaluated_get(depsgraph)
    me = ev.to_mesh()
    try:
        return [ev.matrix_world @ v.co.copy() for v in me.vertices]
    finally:
        ev.to_mesh_clear()

candidate_names = [
    "mixamorig:LeftArm", "mixamorig:LeftForeArm",
    "mixamorig:RightArm", "mixamorig:RightForeArm",
    "mixamorig:LeftUpLeg", "mixamorig:LeftLeg",
    "mixamorig:RightUpLeg", "mixamorig:RightLeg",
    "mixamorig:Head"
]
candidates = [rig.pose.bones.get(n) for n in candidate_names]
candidates = [b for b in candidates if b is not None]
for bone in candidates:
    original_mode = bone.rotation_mode
    original_basis = bone.matrix_basis.copy()
    bone.rotation_mode = "XYZ"
    for axis, axis_name in enumerate(("X", "Y", "Z")):
        bone.matrix_basis = original_basis.copy()
        bone.rotation_euler[axis] += math.radians(12.0)
        bpy.context.view_layer.update()
        max_delta = 0.0
        changed_vertices = 0
        for obj in meshes:
            before = evaluated_world_vertices(obj)
            # Restore the baseline, evaluate it, then apply the test rotation.
            bone.matrix_basis = original_basis.copy()
            baseline = evaluated_world_vertices(obj)
            bone.rotation_euler[axis] += math.radians(12.0)
            moved = evaluated_world_vertices(obj)
            for p0, p1 in zip(baseline, moved):
                d = (p1 - p0).length
                if d > 1e-6:
                    changed_vertices += 1
                    max_delta = max(max_delta, d)
        pose_tests.append({
            "bone": bone.name,
            "axis": axis_name,
            "angle_degrees": 12,
            "max_vertex_displacement": max_delta,
            "changed_vertices": changed_vertices,
            "status": "deforms" if changed_vertices > 0 else "no_detectable_deformation"
        })
        bone.matrix_basis = original_basis.copy()
        bpy.context.view_layer.update()
    bone.rotation_mode = original_mode
    bone.matrix_basis = original_basis.copy()
    bpy.context.view_layer.update()

pose_summary = {
    "tests_run": len(pose_tests),
    "deforming_tests": sum(1 for t in pose_tests if t["status"] == "deforms"),
    "no_deformation_tests": sum(1 for t in pose_tests if t["status"] != "deforms"),
    "tests": pose_tests
}

report = {
    "input": os.path.basename(INPUT),
    "armature": rig.name,
    "bone_count": len(rig.data.bones),
    "mesh_count": len(meshes),
    "meshes": mesh_reports,
    "pose_summary": pose_summary,
    "note": "Pose tests explicitly update the dependency graph and compare evaluated world-space mesh vertices against a restored baseline. A passing deformation test confirms that the evaluated skin changes, not that anatomical alignment is correct."
}
with open(OUT, "w", encoding="utf-8") as f:
    json.dump(report, f, indent=2)
print(json.dumps(report, indent=2))
