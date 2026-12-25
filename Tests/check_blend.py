import bpy
import json
import sys
from pathlib import Path
from mathutils import Matrix

assets, baked = sys.argv[sys.argv.index("--") + 1 :]
meta = json.loads((Path(assets) / "Doxie.json").read_text())
keys = json.loads(Path(baked).read_text())
rig = bpy.data.objects["Biscuit"]
scene = bpy.context.scene
joints = [rig.pose.bones[b["name"]] for b in meta["bones"]]
assert len(joints) == len(rig.pose.bones) == 40
assert len(keys) == len(bpy.data.actions) == 9
count = 0
overall = 0
for obj in bpy.data.objects:
    if obj.type != "MESH":
        continue
    assert any(m.type == "ARMATURE" and m.object == rig for m in obj.modifiers)
    assert len(obj.data.materials) > 0
    for v in obj.data.vertices:
        assert abs(sum(g.weight for g in v.groups) - 1) < 0.0001, (obj.name, v.index)
for name, frames in keys.items():
    rig.animation_data.action = bpy.data.actions[name]
    worst = 0
    for step in frames:
        scene.frame_set(step["frame"])
        for bone, seq in zip(joints, step["matrices"]):
            goal = Matrix([seq[i : i + 4] for i in range(0, 16, 4)]).transposed()
            actual = bone.matrix @ bone.bone.matrix_local.inverted()
            err = max(abs(actual[i][j] - goal[i][j]) for i in range(4) for j in range(4))
            worst = max(worst, err)
            count += 1
    print(name, len(frames), "max", round(worst, 8))
    overall = max(overall, worst)
    assert worst < 0.0001, (name, worst)
print("PASS matrices", count, "worst", round(overall, 8))
