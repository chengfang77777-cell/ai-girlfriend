"""Mixamo 动作（FBX，下载时选 Without Skin）→ VRM 动作文件（.vrma）。

在 Blender 后台运行（要用装了 VRM 插件的那份用户配置，所以不能加 --factory-startup）：

    D:\\blender\\blender.exe -b --python tool/mixamo_to_vrma.py -- <FBX 文件或目录> <输出目录>

做法：导入 FBX，把 Mixamo 的骨骼一一对应到 VRM 1.0 的标准人形骨骼（含手指），用 VRM 插件
（VRM format 4.5.0）的 VRM Animation 导出器导出。.vrma 存的是标准人形骨骼相对 T 姿势的旋转，
应用里由 three-vrm 重定向到当前模型上，和现有的 10 个动作文件一样，7 个模型共用一份。
Mixamo 的骨架静止姿势就是 T 姿势，正好对上 VRM 的约定。
"""
from __future__ import annotations

import sys
from pathlib import Path

import bpy

# Mixamo 骨骼名（去掉 "mixamorig:" 这类前缀后）→ VRM 插件里 VRM 1.0 人形骨骼的属性名
MIXAMO_TO_VRM: dict[str, str] = {
    "Hips": "hips",
    "Spine": "spine",
    "Spine1": "chest",
    "Spine2": "upper_chest",
    "Neck": "neck",
    "Head": "head",
    "LeftShoulder": "left_shoulder",
    "LeftArm": "left_upper_arm",
    "LeftForeArm": "left_lower_arm",
    "LeftHand": "left_hand",
    "RightShoulder": "right_shoulder",
    "RightArm": "right_upper_arm",
    "RightForeArm": "right_lower_arm",
    "RightHand": "right_hand",
    "LeftUpLeg": "left_upper_leg",
    "LeftLeg": "left_lower_leg",
    "LeftFoot": "left_foot",
    "LeftToeBase": "left_toes",
    "RightUpLeg": "right_upper_leg",
    "RightLeg": "right_lower_leg",
    "RightFoot": "right_foot",
    "RightToeBase": "right_toes",
}
_FINGERS: dict[str, str] = {"Thumb": "thumb", "Index": "index", "Middle": "middle", "Ring": "ring", "Pinky": "little"}
for _side, _vrm_side in (("Left", "left"), ("Right", "right")):
    for _mixamo, _vrm in _FINGERS.items():
        # Mixamo 拇指 1/2/3 = 掌骨/近节/远节；其余四指 1/2/3 = 近节/中节/远节（4 是指尖末端，不用）
        joints = ("metacarpal", "proximal", "distal") if _vrm == "thumb" else ("proximal", "intermediate", "distal")
        for _i, _joint in enumerate(joints, start=1):
            MIXAMO_TO_VRM[f"{_side}Hand{_mixamo}{_i}"] = f"{_vrm_side}_{_vrm}_{_joint}"


def parse_args() -> tuple[list[Path], Path]:
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    if len(argv) < 2:
        raise SystemExit("用法：blender -b --python mixamo_to_vrma.py -- <FBX 文件或目录...> <输出目录>")
    out_dir = Path(argv[-1])
    inputs: list[Path] = []
    for raw in argv[:-1]:
        path = Path(raw)
        inputs.extend(sorted(path.glob("*.fbx")) if path.is_dir() else [path])
    return inputs, out_dir


def convert(fbx: Path, out_dir: Path) -> Path:
    bpy.ops.wm.read_homefile(use_empty=True)
    bpy.ops.import_scene.fbx(
        filepath=str(fbx),
        use_anim=True,
        # 不丢末端骨骼：没有末端骨骼的文件里头、指尖本身就是末端，丢了就对不上；
        # Mixamo 自带的 HeadTop_End、指尖第 4 节对不上任何人形骨骼，留着也不影响
        ignore_leaf_bones=False,
        automatic_bone_orientation=False,
    )
    armatures = [o for o in bpy.context.scene.objects if o.type == "ARMATURE"]
    if len(armatures) != 1:
        raise RuntimeError(f"{fbx.name}: 应该正好有一个骨架，实际 {len(armatures)} 个")
    armature = armatures[0]
    bpy.context.view_layer.objects.active = armature
    armature.select_set(True)

    ext = armature.data.vrm_addon_extension
    ext.spec_version = "1.0"
    human_bones = ext.vrm1.humanoid.human_bones
    assigned: list[str] = []
    for bone in armature.data.bones:
        vrm_name = MIXAMO_TO_VRM.get(bone.name.split(":")[-1])
        if vrm_name:
            getattr(human_bones, vrm_name).node.bone_name = bone.name
            assigned.append(vrm_name)
    if not human_bones.bones_are_correctly_assigned():
        raise RuntimeError(f"{fbx.name}: 必需的人形骨骼没对上（已对上 {len(assigned)} 根）")

    action = armature.animation_data.action if armature.animation_data else None
    if action is None:
        raise RuntimeError(f"{fbx.name}: 没有动作")
    start, end = action.frame_range
    scene = bpy.context.scene
    scene.frame_start, scene.frame_end = int(round(start)), int(round(end))

    out_dir.mkdir(parents=True, exist_ok=True)
    out = out_dir / (fbx.stem + ".vrma")
    result = bpy.ops.export_scene.vrma(filepath=str(out), armature_object_name=armature.name)
    if result != {"FINISHED"} or not out.exists():
        raise RuntimeError(f"{fbx.name}: 导出失败 {result}")
    fps = scene.render.fps / scene.render.fps_base
    print(f"[mixamo_to_vrma] {fbx.name} → {out.name}：{scene.frame_end - scene.frame_start + 1} 帧，"
          f"{fps:g} 帧/秒，对上 {len(assigned)} 根人形骨骼")
    return out


def main() -> None:
    inputs, out_dir = parse_args()
    if not inputs:
        raise SystemExit("没有找到 FBX 文件")
    failed = 0
    for fbx in inputs:
        try:
            convert(fbx, out_dir)
        except Exception as error:  # 一个文件失败不影响其他文件
            failed += 1
            print(f"[mixamo_to_vrma] 失败 {fbx.name}: {error}")
    print(f"[mixamo_to_vrma] 完成 {len(inputs) - failed}/{len(inputs)}")
    if failed:
        sys.exit(1)


if __name__ == "__main__":
    main()
