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

# Measure a reversible small pose test on one arm/leg bone. No file is modified.
pose_test = {"tested": False, "bone": None, "max_vertex_displacement": None, "status": "not_run"}
candidate = next((b for b in rig.pose.bones if any(k in b.name.lower() for k in ("leftarm", "left_arm", "leftforearm", "left_forearm", "leftupleg", "left_up_leg"))), None)
if candidate and meshes:
    depsgraph = bpy.context.evaluated_depsgraph_get()
    before = {}
    for obj in meshes:
        ev = obj.evaluated_get(depsgraph)
        me = ev.to_mesh()
        before[obj.name] = [obj.matrix_world @ v.co for v in me.vertices]
        ev.to_mesh_clear()
    candidate.rotation_mode = "XYZ"
    candidate.rotation_euler.x += math.radians(10)
    bpy.context.view_layer.update()
    depsgraph = bpy.context.evaluated_depsgraph_get()
    max_delta = 0.0
    for obj in meshes:
        ev = obj.evaluated_get(depsgraph)
        me = ev.to_mesh()
        old = before[obj.name]
        for i, v in enumerate(me.vertices):
            if i < len(old):
                max_delta = max(max_delta, ((obj.matrix_world @ v.co) - old[i]).length)
        ev.to_mesh_clear()
    candidate.rotation_euler.x -= math.radians(10)
    bpy.context.view_layer.update()
    pose_test = {
        "tested": True,
        "bone": candidate.name,
        "max_vertex_displacement": max_delta,
        "status": "deforms" if max_delta > 1e-6 else "no_detectable_deformation"
    }

report = {
    "input": os.path.basename(INPUT),
    "armature": rig.name,
    "bone_count": len(rig.data.bones),
    "mesh_count": len(meshes),
    "meshes": mesh_reports,
    "pose_test": pose_test,
    "note": "This report checks topology connectivity, skin weights, armature modifiers and a reversible sample pose. It does not prove anatomical joint alignment; inspect the rendered character and test multiple animation poses."
}
with open(OUT, "w", encoding="utf-8") as f:
    json.dump(report, f, indent=2)
print(json.dumps(report, indent=2))
