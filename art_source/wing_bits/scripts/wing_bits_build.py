"""Blender（画面なし）：人型メカ MECH_Vanguard の背中の翼を、飛ばせる羽根（ビット）と取り付け台に作り直して書き出す。
blender -b --python wing_bits_build.py -- <out_dir>

- wing_bit：羽根 1 枚（全長 1.42 m）。原点は取り付け口（根元）。先端が +Y、背（上側）が +Z、平らな面が ±X。
  先端の空 Muzzle_Point からビームを撃つ。glTF（Godot）では先端が -Z
- wing_rack_l：左の翼の取り付け台。メカの座標（Blender：前 -Y、上 +Z、左 +X）でそのまま置く。
  空 Mount_A / Mount_B / Mount_C が羽根を付ける位置・向き・大きさ（空の Y が羽根の先の向き、X が後ろ寄りの面の向き、
  大きさ＝羽根の倍率）。右の翼は左右を反転して使う
"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bpy  # noqa: E402
from mathutils import Matrix, Vector  # noqa: E402

import hs_tools as hs  # noqa: E402  （import でシーンを空にする）
from hs_tools import Builder, MAT, attach, bolt, coll, empty, lathe, rod3, slab, strip  # noqa: E402

argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
OUT = argv[0] if argv else os.path.abspath("out")
os.makedirs(OUT, exist_ok=True)
scene = hs.scene

BIT_LEN = 1.42  # 羽根の全長（根元から先端まで）

# ======================================================================== 羽根（ビット）
C_BIT = coll("BIT")
ROOT = empty("WING_BIT", (0, 0, 0), size=0.2, kind="ARROWS", collection=C_BIT)
MUZZLE = empty("Muzzle_Point", (0, BIT_LEN, 0), ROOT, size=0.06, kind="SPHERE", collection=C_BIT)

# 胴：先が尖った羽根の形。断面は面取りした多面体
bd = Builder()
body = [(0.0, -0.075), (0.0, 0.085), (0.22, 0.118), (0.62, 0.10), (1.06, 0.05), (1.40, 0.004), (1.40, -0.004),
        (1.02, -0.045), (0.55, -0.085), (0.22, -0.095)]
slab(bd, body, 0.034, 0.004, 0.024, "gun", "silver")
# 胴の芯（根元の太い部分）
slab(bd, [(0.0, -0.05), (0.0, 0.06), (0.30, 0.07), (0.42, 0.0), (0.30, -0.06)], 0.046, 0.02, 0.014, "frame", "gun")
bit_body = bd.finish("Bit_Body", (0, 0, 0), C_BIT)

# 装甲：背の重ね板（白銀）と腹の板（ガンメタル）。両面にある
bd = Builder()
slab(bd, [(0.10, 0.03), (0.10, 0.112), (0.50, 0.104), (0.70, 0.07), (0.52, 0.03)], 0.043, 0.012, 0.012, "silver", "gun")
slab(bd, [(0.60, 0.012), (0.76, 0.075), (1.02, 0.046), (0.86, 0.004)], 0.040, 0.010, 0.010, "silver", "gun")
slab(bd, [(0.12, -0.03), (0.40, -0.086), (0.78, -0.058), (0.50, -0.022)], 0.040, 0.010, 0.010, "gun", "silver")
# 背の鋭い小翼（根元の上に立つ）
slab(bd, [(0.10, 0.10), (0.16, 0.20), (0.40, 0.13), (0.34, 0.10)], 0.012, 0.002, 0.012, "silver", "gun")
bit_armor = bd.finish("Bit_Armor", (0, 0, 0), C_BIT)

# 発光：先端の発射口（結晶）と、胴の両面の発光の筋
bd = Builder()
slab(bd, [(1.02, 0.036), (1.43, 0.0), (1.02, -0.034), (0.96, 0.0)], 0.026, 0.002, 0.016, "white", "cyan", "cyan")
strip(bd, [(0.18, 0.0), (0.55, 0.0), (0.66, 0.02), (0.95, 0.02)], 0.016, 0.0365, "cyan", 0.003, 0.0345)
bit_emitter = bd.finish("Bit_Emitter", (0, 0, 0), C_BIT, bevel=0.0)

# 噴射口：根元の後ろ（-Y）に、白銀の輪と光る芯
bd = Builder()
lathe(bd, [(0.01, 0.050), (-0.03, 0.062), (-0.075, 0.058), (-0.075, 0.046), (-0.04, 0.042)], 12, axis="Y",
      center=(0, 0, 0.005), keys=["gun", "silver", "silver", "frame"])
lathe(bd, [(-0.07, 0.0), (-0.07, 0.043), (-0.05, 0.043), (-0.05, 0.0)], 12, axis="Y", center=(0, 0, 0.005),
      keys=["core", "core", "core"])
bit_thruster = bd.finish("Bit_Thruster", (0, 0, 0), C_BIT, bevel=0.0)

# 細かい部品：ボルト、腹の小さなひれ
bd = Builder()
for (y, z) in [(0.16, 0.08), (0.44, 0.09), (0.70, 0.055), (0.30, -0.06)]:
    bolt(bd, y, z, 0.043, 0.008, 0.004)
slab(bd, [(0.16, -0.09), (0.22, -0.15), (0.36, -0.10), (0.30, -0.085)], 0.010, 0.002, 0.010, "silver", "gun")
bit_details = bd.finish("Bit_Details", (0, 0, 0), C_BIT, bevel=0.0)

bpy.context.view_layer.update()
for ob in (bit_body, bit_armor, bit_emitter, bit_thruster, bit_details):
    attach(ob, ROOT)

# ======================================================================== 左の翼の取り付け台
C_RACK = coll("RACK")
RACK = empty("WING_RACK_L", (0, 0, 0), size=0.2, kind="ARROWS", collection=C_RACK)
WING_BONE = Vector((0.21, 0.42, 2.25))  # 骨 wing_L の根元（メカの座標）
HUB = Vector((0.58, 0.56, 2.50))
# 羽根を付ける位置：根元 → 先端（メカの座標）。A が外の長い羽根、B が内の長い羽根、C が上の短い羽根
MOUNTS = {
    "Mount_A": (Vector((0.66, 0.52, 2.62)), Vector((1.40, 0.86, 0.82))),
    "Mount_B": (Vector((0.54, 0.66, 2.36)), Vector((1.08, 1.10, 0.74))),
    "Mount_C": (Vector((0.64, 0.50, 2.66)), Vector((1.04, 0.60, 3.30))),
}
BACK = Vector((0, 1, 0))  # 羽根の平らな面を向ける向き（メカの後ろ）

bd = Builder()
rod3(bd, WING_BONE, HUB, 0.045, "gun")
lathe(bd, [(-0.07, 0.0), (-0.07, 0.05), (-0.035, 0.085), (0.035, 0.085), (0.07, 0.05), (0.07, 0.0)], 12, axis="X",
      center=tuple(HUB), keys=["silver"] * 5)
lathe(bd, [(-0.072, 0.03), (-0.076, 0.03), (-0.076, 0.045), (-0.072, 0.045)], 12, axis="X", center=tuple(HUB), keys=["cyan"] * 3)
lathe(bd, [(0.072, 0.03), (0.076, 0.03), (0.076, 0.045), (0.072, 0.045)], 12, axis="X", center=tuple(HUB), keys=["cyan"] * 3)
for name, (a, b) in MOUNTS.items():
    d = (b - a).normalized()
    rod3(bd, HUB, a - d * 0.03, 0.022, "frame")
    rod3(bd, a - d * 0.07, a - d * 0.02, 0.06, "gun", sides=10)  # 羽根の根元を受ける受け口
    rod3(bd, a - d * 0.02, a - d * 0.005, 0.048, "cyan", sides=10)
rack_arm = bd.finish("Rack_Arm", tuple(WING_BONE), C_RACK)
bpy.context.view_layer.update()
attach(rack_arm, RACK)

for name, (a, b) in MOUNTS.items():
    y = (b - a)
    s = y.length / BIT_LEN
    y.normalize()
    x = (BACK - y * BACK.dot(y)).normalized()
    z = x.cross(y)
    e = empty(name, (0, 0, 0), RACK, size=0.1, kind="ARROWS", collection=C_RACK)
    m = Matrix((
        (x.x * s, y.x * s, z.x * s, a.x),
        (x.y * s, y.y * s, z.y * s, a.y),
        (x.z * s, y.z * s, z.z * s, a.z),
        (0, 0, 0, 1)))
    bpy.context.view_layer.update()
    e.matrix_world = m
    print("MOUNT", name, "scale", round(s, 3), "root", tuple(round(v, 3) for v in a))

for ob in scene.objects:
    if ob.type == "MESH":
        for p in ob.data.polygons:
            p.use_smooth = False
        print("PART", ob.name, len(ob.data.polygons), [m.name for m in ob.data.materials])

bpy.ops.wm.save_as_mainfile(filepath=os.path.join(OUT, "wing_bits.blend"))


def export(root, name):
    bpy.ops.object.select_all(action="DESELECT")
    for ob in [root] + list(root.children_recursive):
        ob.select_set(True)
    bpy.ops.export_scene.gltf(filepath=os.path.join(OUT, name + ".glb"), export_format="GLB", export_apply=True,
                              export_yup=True, use_selection=True)
    bpy.ops.export_scene.fbx(filepath=os.path.join(OUT, name + ".fbx"), use_selection=True, apply_unit_scale=True,
                             apply_scale_options="FBX_SCALE_ALL", axis_forward="-Z", axis_up="Y", use_mesh_modifiers=True,
                             object_types={"EMPTY", "MESH"}, add_leaf_bones=False)


export(ROOT, "wing_bit")
export(RACK, "wing_rack_l")
print("BUILD_DONE")
