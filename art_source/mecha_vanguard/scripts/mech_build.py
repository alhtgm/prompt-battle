"""Blender（画面なし）：AI で作った人型メカを、ゲーム用の部品・骨格・材質に組み立てる。
blender -b --python mech_build.py -- <mech_baked.glb> <maps_prefix> <out_dir>

maps_prefix：<prefix>_basecolor.png / _metallic.png / _roughness.png / _emission.png / _normal.png
out_dir に MECH_Vanguard.blend / .fbx / .glb を書き出す。

座標：Blender の Z が上、機体の正面は -Y、機体の左は +X。身長は約 3 m、足の裏が Z=0。
名前の決まり：オブジェクトは <分類>_<部位>[_L|_R]（例 ARM_ForeArm_L）、骨は <部位>[_L|_R]（例 forearm_L）。
"""
import math
import os
import sys

import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Quaternion, Vector
from mathutils.bvhtree import BVHTree

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import mech_rig as R  # noqa: E402

argv = sys.argv[sys.argv.index("--") + 1:]
glb_path, maps, out_dir = argv[:3]
os.makedirs(out_dir, exist_ok=True)
S = R.SCALE
NAME = "MECH_Vanguard"


def g2b(g):
    """AI の形の glTF 座標 → 仕上がりの Blender 座標"""
    return Vector((g[0], -(g[2] - R.BODY_Z), g[1] - R.FOOT_Y)) * S


def J(name, side=1):
    return g2b(R.j(name, side))


# ------------------------------------------------------------------ 読み込みと位置合わせ
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.unit_settings.system = "METRIC"
bpy.ops.import_scene.gltf(filepath=glb_path)
src = [o for o in scene.objects if o.type == "MESH"][0]
mw = src.matrix_world.copy()
src.parent = None
src.matrix_world = mw
for e in [o for o in scene.objects if o.type == "EMPTY"]:
    bpy.data.objects.remove(e, do_unlink=True)
src.data.transform(src.matrix_world)
src.matrix_world = Matrix.Identity(4)
src.data.transform(Matrix.Scale(S, 4) @ Matrix.Translation(Vector((0, R.BODY_Z, -R.FOOT_Y))))
src.data.update()


# ------------------------------------------------------------------ 材質
def img(path, non_color):
    im = bpy.data.images.load(path, check_existing=True)
    if non_color:
        im.colorspace_settings.name = "Non-Color"
    return im


def principled(name, color, metallic, rough, emit=None, strength=0.0):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = m.node_tree.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = (*color, 1)
    b.inputs["Metallic"].default_value = metallic
    b.inputs["Roughness"].default_value = rough
    if emit is not None:
        b.inputs["Emission Color"].default_value = (*emit, 1)
        b.inputs["Emission Strength"].default_value = strength
    return m


def armor_material():
    """主装甲：AI の色塗りから作った画像で、白銀・ガンメタル・発光を塗り分ける"""
    m = bpy.data.materials.new("M_Armor")
    m.use_nodes = True
    nt = m.node_tree
    b = nt.nodes["Principled BSDF"]

    def tex(suffix, non_color, x, y):
        n = nt.nodes.new("ShaderNodeTexImage")
        n.image = img(f"{maps}_{suffix}.png", non_color)
        n.location = (x, y)
        return n

    nt.links.new(tex("basecolor", False, -600, 400).outputs["Color"], b.inputs["Base Color"])
    nt.links.new(tex("metallic", True, -600, 120).outputs["Color"], b.inputs["Metallic"])
    nt.links.new(tex("roughness", True, -600, -120).outputs["Color"], b.inputs["Roughness"])
    e = tex("emission", False, -600, -380)
    nt.links.new(e.outputs["Color"], b.inputs["Emission Color"])
    b.inputs["Emission Strength"].default_value = 3.0
    n = tex("normal", True, -900, -650)
    nm = nt.nodes.new("ShaderNodeNormalMap")
    nm.location = (-350, -650)
    nt.links.new(n.outputs["Color"], nm.inputs["Color"])
    nt.links.new(nm.outputs["Normal"], b.inputs["Normal"])
    return m


M_ARMOR = armor_material()
M_FRAME = principled("M_Frame_BlackMetal", (0.018, 0.018, 0.022), 1.0, 0.38)
M_JOINT = principled("M_Joint_DarkGrey", (0.10, 0.105, 0.115), 1.0, 0.27)
M_GLOW = principled("M_Emission_Cyan", (0.02, 0.06, 0.08), 0.0, 0.3, emit=(0.2, 0.75, 1.0), strength=3.5)
M_SILVER = principled("M_Weapon_Silver", (0.86, 0.88, 0.92), 1.0, 0.16)
M_GUN = principled("M_SubArmor_Gunmetal", (0.07, 0.075, 0.09), 0.95, 0.32)
src.data.materials.clear()
src.data.materials.append(M_ARMOR)

# ------------------------------------------------------------------ 面を部位に分ける
me = src.data
nf = len(me.polygons)
cen = np.empty(nf * 3)
me.polygons.foreach_get("center", cen)
cen = cen.reshape(-1, 3) / S
g = np.stack([cen[:, 0], cen[:, 2] + R.FOOT_Y, -cen[:, 1] + R.BODY_Z], axis=1)
label = R.classify(g)

CATEGORY = {"Head": "HEAD", "Body_Pelvis": "BODY", "Body_Chest": "BODY", "Backpack": "BACKPACK",
            "Wing_L": "BACKPACK", "Wing_R": "BACKPACK", "Shoulder_L": "SHOULDER", "Shoulder_R": "SHOULDER"}
for s in ("L", "R"):
    for p in ("UpperArm", "ForeArm", "Hand"):
        CATEGORY[f"{p}_{s}"] = "ARM"
    for p in ("Thigh", "Shin", "Foot"):
        CATEGORY[f"{p}_{s}"] = "LEG"

# 部位 → 回転の中心（関節）と、つなぐ骨
PIVOT = {"Head": ("neck", 1, "head"), "Body_Pelvis": ("pelvis", 1, "pelvis"), "Body_Chest": ("waist", 1, "chest"),
         "Backpack": ("backpack", 1, "backpack")}
for side, s in ((1, "L"), (-1, "R")):
    PIVOT.update({
        f"Wing_{s}": ("wing", side, f"wing_{s}"), f"Shoulder_{s}": ("shoulder", side, f"clavicle_{s}"),
        f"UpperArm_{s}": ("shoulder", side, f"upper_arm_{s}"), f"ForeArm_{s}": ("elbow", side, f"forearm_{s}"),
        f"Hand_{s}": ("wrist", side, f"hand_{s}"), f"Thigh_{s}": ("hip", side, f"thigh_{s}"),
        f"Shin_{s}": ("knee", side, f"shin_{s}"), f"Foot_{s}": ("ankle", side, f"foot_{s}"),
    })

collections = {}
root_col = bpy.data.collections.new(NAME)
scene.collection.children.link(root_col)
for c in ("HEAD", "BODY", "SHOULDER", "ARM", "LEG", "BACKPACK", "WEAPON", "FRAME"):
    col = bpy.data.collections.new(f"{NAME}_{c}")
    root_col.children.link(col)
    collections[c] = col

parts = {}  # 部位名 → (オブジェクト, 骨の名前)


def new_object(name, mesh, cat, pivot):
    ob = bpy.data.objects.new(name, mesh)
    collections[cat].objects.link(ob)
    mesh.transform(Matrix.Translation(-pivot))
    ob.location = pivot
    return ob


for part in R.PART_COLORS:
    mask = label == part
    if not mask.any():
        continue
    m = me.copy()
    bm = bmesh.new()
    bm.from_mesh(m)
    bm.faces.ensure_lookup_table()
    bmesh.ops.delete(bm, geom=[f for f in bm.faces if not mask[f.index]], context="FACES")
    bm.to_mesh(m)
    bm.free()
    jn, side, bone = PIVOT[part]
    m.name = f"{CATEGORY[part]}_{part}"
    ob = new_object(m.name, m, CATEGORY[part], J(jn, side))
    parts[part] = (ob, bone)
    print("PART", m.name, len(m.polygons))
bpy.data.objects.remove(src, do_unlink=True)

# ------------------------------------------------------------------ 骨格
arm_data = bpy.data.armatures.new(f"{NAME}_Rig")
rig = bpy.data.objects.new(f"{NAME}_Rig", arm_data)
root_col.objects.link(rig)
bpy.context.view_layer.objects.active = rig
rig.select_set(True)
bpy.ops.object.mode_set(mode="EDIT")
eb = arm_data.edit_bones
FWD = Vector((0, -1, 0))


def bone(name, head, tail, parent=None, roll_to=FWD, connect=False):
    b = eb.new(name)
    b.head, b.tail = head, tail
    b.align_roll(roll_to)
    if parent:
        b.parent = eb[parent]
        b.use_connect = connect
    return b


bone("root", Vector((0, 0, 0)), Vector((0, 0.4, 0)), roll_to=Vector((0, 0, 1)))
bone("pelvis", J("pelvis"), J("waist"), "root")
bone("spine", J("waist"), J("chest"), "pelvis", connect=True)
bone("chest", J("chest"), J("neck"), "spine", connect=True)
bone("neck", J("neck"), J("head"), "chest", connect=True)
bone("head", J("head"), J("head_top"), "neck", connect=True)
bone("backpack", J("backpack"), J("backpack") + Vector((0, 0.35, 0.1)), "chest", roll_to=Vector((0, 0, 1)))
for side, s in ((1, "L"), (-1, "R")):
    bone(f"clavicle_{s}", J("clavicle", side), J("shoulder", side), "chest")
    bone(f"upper_arm_{s}", J("shoulder", side), J("elbow", side), f"clavicle_{s}", connect=True)
    bone(f"forearm_{s}", J("elbow", side), J("wrist", side), f"upper_arm_{s}", connect=True)
    bone(f"hand_{s}", J("wrist", side), J("hand_end", side), f"forearm_{s}", connect=True)
    bone(f"thigh_{s}", J("hip", side), J("knee", side), "pelvis")
    bone(f"shin_{s}", J("knee", side), J("ankle", side), f"thigh_{s}", connect=True)
    bone(f"foot_{s}", J("ankle", side), J("toe", side), f"shin_{s}", connect=True, roll_to=Vector((0, 0, 1)))
    w = J("wing", side)
    bone(f"wing_{s}", w, w + Vector((0.45 * side, 0.25, 0.45)), "backpack", roll_to=Vector((0, 1, 0)))
# 武器の取り付け口：右手の握りの中心から、刃の向き（正面 -Y）へ
grip = (J("wrist", -1) + J("hand_end", -1)) / 2
BLADE_DIR = Vector((0, -0.5, -0.87)).normalized()  # 待機姿勢の刃の向き：前へ傾けて下へ
bone("weapon_socket", grip, grip + BLADE_DIR * 0.3, "hand_R", roll_to=Vector((-1, 0, 0)))
bpy.ops.object.mode_set(mode="OBJECT")
rig.show_in_front = True
arm_data.display_type = "STICK"


def skin(ob, bone_name):
    """部品をひとつの骨に固く付ける（頂点の重み 1）。FBX でも骨付きのメッシュとして出る"""
    vg = ob.vertex_groups.new(name=bone_name)
    vg.add(list(range(len(ob.data.vertices))), 1.0, "REPLACE")
    mod = ob.modifiers.new("Armature", "ARMATURE")
    mod.object = rig
    bpy.context.view_layer.update()  # 直前に動かした位置を matrix_world に反映してから読む
    mw = ob.matrix_world.copy()
    ob.parent = rig
    ob.matrix_parent_inverse = rig.matrix_world.inverted()
    ob.matrix_world = mw


for part, (ob, b) in parts.items():
    skin(ob, b)


# ------------------------------------------------------------------ 関節と内部フレーム（Blender で作る機械部品）
def finish(ob, mat, bevel=0.0, cat="FRAME", bone_name=None, smooth=True):
    ob.data.materials.clear()
    if isinstance(mat, list):
        for mm in mat:
            ob.data.materials.append(mm)
    else:
        ob.data.materials.append(mat)
    for c in list(ob.users_collection):
        c.objects.unlink(ob)
    collections[cat].objects.link(ob)
    if bevel > 0:
        mod = ob.modifiers.new("Bevel", "BEVEL")
        mod.width = bevel
        mod.segments = 3
        mod.limit_method = "ANGLE"
        mod.angle_limit = math.radians(35)
        bpy.context.view_layer.objects.active = ob
        bpy.ops.object.modifier_apply(modifier=mod.name)
    if smooth:
        for p in ob.data.polygons:
            p.use_smooth = True
        if hasattr(ob.data, "set_sharp_from_angle"):
            ob.data.set_sharp_from_angle(angle=math.radians(40))
    if bone_name:
        skin(ob, bone_name)
    return ob


def place_origin(ob, pivot):
    bpy.context.view_layer.update()
    ob.data.transform(Matrix.Translation(ob.location - pivot))
    ob.location = pivot


def cylinder(name, a, b, r, verts=24):
    d = b - a
    bpy.ops.mesh.primitive_cylinder_add(vertices=verts, radius=r, depth=d.length, location=(a + b) / 2)
    ob = bpy.context.active_object
    ob.rotation_euler = Vector((0, 0, 1)).rotation_difference(d.normalized()).to_euler()
    bpy.ops.object.transform_apply(location=False, rotation=True, scale=False)
    ob.name = ob.data.name = name
    return ob


def ball(name, c, r):
    bpy.ops.mesh.primitive_uv_sphere_add(segments=32, ring_count=16, radius=r, location=c)
    ob = bpy.context.active_object
    ob.name = ob.data.name = name
    return ob


def ring(name, c, axis, r, minor):
    bpy.ops.mesh.primitive_torus_add(major_radius=r, minor_radius=minor, major_segments=40, minor_segments=8,
                                     location=c)
    ob = bpy.context.active_object
    ob.rotation_euler = Vector((0, 0, 1)).rotation_difference(axis.normalized()).to_euler()
    bpy.ops.object.transform_apply(location=False, rotation=True, scale=False)
    ob.name = ob.data.name = name
    return ob


def lateral(a, b):
    d = (b - a).normalized()
    x = d.cross(FWD)
    return x.normalized() if x.length > 1e-4 else Vector((1, 0, 0))


# 関節の大きさ（AI の形の単位。仕上がりは S 倍）
JR = {"neck": 0.045, "waist": 0.075, "shoulder": 0.07, "elbow": 0.055, "wrist": 0.04, "hip": 0.08,
      "knee": 0.065, "ankle": 0.05}

# 玉の関節：首・腰・肩・手首・股・足首（金属の玉＋細い発光の輪）
ball_joints = [("Neck", "neck", 1, "neck", FWD), ("Waist", "waist", 1, "spine", Vector((0, 0, 1)))]
for side, s in ((1, "L"), (-1, "R")):
    ball_joints += [(f"Shoulder_{s}", "shoulder", side, f"upper_arm_{s}", Vector((side, 0, 0))),
                    (f"Wrist_{s}", "wrist", side, f"hand_{s}", J("hand_end", side) - J("wrist", side)),
                    (f"Hip_{s}", "hip", side, f"thigh_{s}", Vector((side, 0, 0))),
                    (f"Ankle_{s}", "ankle", side, f"foot_{s}", Vector((side, 0, 0)))]
for nm, jn, side, bname, axis in ball_joints:
    c = J(jn, side)
    r = JR[jn] * S
    b = ball(f"FRAME_Joint_{nm}", c, r)
    finish(b, M_JOINT)
    rg = ring(f"FRAME_JointRing_{nm}", c, axis, r * 1.0, r * 0.04)
    finish(rg, M_GLOW)
    for ob in (b, rg):
        place_origin(ob, c)
        skin(ob, bname)

# 蝶番の関節：肘・膝（横向きの軸の円柱＋両側の板）
for side, s in ((1, "L"), (-1, "R")):
    for nm, jn, prev, nxt, bname in (("Elbow", "elbow", "shoulder", "wrist", f"forearm_{s}"),
                                      ("Knee", "knee", "hip", "ankle", f"shin_{s}")):
        c = J(jn, side)
        r = JR[jn] * S
        ax = lateral(J(prev, side), J(nxt, side))
        hub = cylinder(f"FRAME_Joint_{nm}_{s}", c - ax * r * 1.1, c + ax * r * 1.1, r * 0.85, 32)
        finish(hub, M_JOINT, bevel=r * 0.12)
        cap = cylinder(f"FRAME_JointCap_{nm}_{s}", c + ax * r * 1.1, c + ax * r * 1.22, r * 0.55, 32)
        finish(cap, M_SILVER, bevel=r * 0.03)
        cap2 = cylinder(f"FRAME_JointCap2_{nm}_{s}", c - ax * r * 1.22, c - ax * r * 1.1, r * 0.55, 32)
        finish(cap2, M_SILVER, bevel=r * 0.03)
        glow1 = ring(f"FRAME_JointRing_{nm}_{s}", c + ax * r * 1.23, ax, r * 0.36, r * 0.035)
        finish(glow1, M_GLOW)
        glow2 = ring(f"FRAME_JointRing2_{nm}_{s}", c - ax * r * 1.23, ax, r * 0.36, r * 0.035)
        finish(glow2, M_GLOW)
        for ob in (hub, cap, cap2, glow1, glow2):
            place_origin(ob, c)
            skin(ob, bname)

# 内部フレーム：骨に沿った黒い金属の芯と、腿とすねのピストン
frames = [("Spine", J("pelvis"), J("neck"), 0.035, "spine")]
for side, s in ((1, "L"), (-1, "R")):
    frames += [(f"UpperArm_{s}", J("shoulder", side), J("elbow", side), 0.028, f"upper_arm_{s}"),
               (f"ForeArm_{s}", J("elbow", side), J("wrist", side), 0.025, f"forearm_{s}"),
               (f"Thigh_{s}", J("hip", side), J("knee", side), 0.034, f"thigh_{s}"),
               (f"Shin_{s}", J("knee", side), J("ankle", side), 0.03, f"shin_{s}")]
for nm, a, b, r, bname in frames:
    ob = cylinder(f"FRAME_Core_{nm}", a, b, r * S, 16)
    finish(ob, M_FRAME, bevel=r * S * 0.1)
    place_origin(ob, a)
    skin(ob, bname)
for side, s in ((1, "L"), (-1, "R")):
    for nm, a, b, bname in ((f"Thigh_{s}", J("hip", side), J("knee", side), f"thigh_{s}"),
                            (f"Shin_{s}", J("knee", side), J("ankle", side), f"shin_{s}")):
        d = (b - a)
        off = FWD * 0.05 * S
        p0, p1 = a + d * 0.2 + off, a + d * 0.8 + off
        rod = cylinder(f"FRAME_Piston_{nm}", p0, p1, 0.011 * S, 12)
        sleeve = cylinder(f"FRAME_PistonSleeve_{nm}", p0, p0 + (p1 - p0) * 0.55, 0.018 * S, 16)
        finish(rod, M_SILVER)
        finish(sleeve, M_JOINT, bevel=0.002 * S)
        for ob in (rod, sleeve):
            place_origin(ob, a)
            skin(ob, bname)

# エネルギーコア：胸の表面に半分埋めた多面体の発光体
chest_ob = parts["Body_Chest"][0]
dg = bpy.context.evaluated_depsgraph_get()
bvh = BVHTree.FromObject(chest_ob, dg)
target = g2b((0.0, 0.385, 0.40))
origin = chest_ob.matrix_world.inverted() @ (target + Vector((0, -2.0, 0)))
hit = bvh.ray_cast(origin, Vector((0, 1, 0)))
core_pos = (chest_ob.matrix_world @ hit[0]) if hit[0] is not None else target + Vector((0, -0.25, 0))
bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=1, radius=0.045 * S, location=core_pos + Vector((0, 0.01 * S, 0)))
core = bpy.context.active_object
core.name = core.data.name = "BODY_Core"
core.scale = (1.0, 0.55, 1.25)
bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
finish(core, M_GLOW, cat="BODY", smooth=False)
rim = ring("BODY_CoreFrame", core_pos + Vector((0, 0.012 * S, 0)), FWD, 0.05 * S, 0.008 * S)
rim.scale = (1.0, 1.25, 1.0)
bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
finish(rim, M_SILVER, cat="BODY")
for ob in (core, rim):
    place_origin(ob, core_pos)
    skin(ob, "chest")


# ------------------------------------------------------------------ 近接武器：エネルギーブレード（取り外せる）
def build_weapon():
    """刃は六角の断面。刃先の斜面だけ発光の材質にして、切れ刃が青く光る"""
    bm = bmesh.new()
    L_blade, W, T = 1.4, 0.15, 0.034  # 仕上がりの m
    stations = [(0.0, 1.0), (0.05, 1.08), (0.55, 1.0), (0.85, 0.82), (0.95, 0.5), (1.0, 0.0)]
    rings = []
    for t, k in stations:
        y = -(0.17 + t * L_blade)  # 握りの中心から正面（-Y）へ
        w = max(W * k, 0.002)
        th = max(T * (k if t > 0.9 else 1.0), 0.002)
        prof = [(w, 0), (0.62 * w, th / 2), (-0.62 * w, th / 2), (-w, 0), (-0.62 * w, -th / 2),
                (0.62 * w, -th / 2)]
        rings.append([bm.verts.new((px, y, pz)) for px, pz in prof])
    edge_faces = []
    for a, b in zip(rings, rings[1:]):
        for i in range(6):
            f = bm.faces.new((a[i], a[(i + 1) % 6], b[(i + 1) % 6], b[i]))
            if i in (0, 5, 2, 3):  # 両側の刃先の斜面
                edge_faces.append(f)
    bm.faces.new(list(reversed(rings[0])))
    tip = bm.verts.new((0, -(0.17 + L_blade + 0.02), 0))
    for i in range(6):
        bm.faces.new((rings[-1][i], rings[-1][(i + 1) % 6], tip))
    for f in bm.faces:
        f.material_index = 1 if f in edge_faces else 0
    blade_me = bpy.data.meshes.new("WEAPON_Blade")
    bm.to_mesh(blade_me)
    bm.free()
    blade = bpy.data.objects.new("WEAPON_Blade", blade_me)
    scene.collection.objects.link(blade)
    finish(blade, [M_SILVER, M_GLOW], cat="WEAPON", smooth=False)
    # 刃の中央の溝（暗い金属）
    bpy.ops.mesh.primitive_cube_add(size=1, location=(0, -(0.17 + L_blade * 0.42), 0))
    fuller = bpy.context.active_object
    fuller.scale = (W * 0.5, L_blade * 0.62, T * 0.62)
    bpy.ops.object.transform_apply(scale=True)
    finish(fuller, M_GUN, bevel=0.004, cat="WEAPON")
    # 鍔：横へ張り出した鋭角の板
    bpy.ops.mesh.primitive_cube_add(size=1, location=(0, -0.15, 0))
    guard = bpy.context.active_object
    guard.scale = (0.30, 0.05, 0.06)
    bpy.ops.object.transform_apply(scale=True)
    bmg = bmesh.new()
    bmg.from_mesh(guard.data)
    for v in bmg.verts:
        if abs(v.co.x) > 0.1:
            v.co.y -= 0.04 * (1 if v.co.y < -0.15 else 0.4)
            v.co.z *= 0.45
    bmg.to_mesh(guard.data)
    bmg.free()
    finish(guard, M_SILVER, bevel=0.006, cat="WEAPON")
    gcore = ball("WEAPON_GuardCore", Vector((0, -0.13, 0)), 0.028)
    finish(gcore, M_GLOW, cat="WEAPON")
    # 握りと柄頭
    grip_ob = cylinder("WEAPON_Grip", Vector((0, 0.12, 0)), Vector((0, -0.12, 0)), 0.03, 20)
    finish(grip_ob, M_FRAME, bevel=0.003, cat="WEAPON")
    for k in range(5):
        y = 0.09 - k * 0.045
        rr = ring(f"WEAPON_GripRing{k}", Vector((0, y, 0)), Vector((0, 1, 0)), 0.031, 0.005)
        finish(rr, M_JOINT, cat="WEAPON")
    pom = ball("WEAPON_Pommel", Vector((0, 0.14, 0)), 0.035)
    finish(pom, M_SILVER, cat="WEAPON")
    # ひとつのオブジェクトにまとめる（原点は握りの中心）
    objs = [o for o in collections["WEAPON"].objects]
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = blade
    bpy.ops.object.join()
    w = bpy.context.active_object
    w.name = w.data.name = "WEAPON_EnergyBlade"
    return w


weapon = build_weapon()
# 刃は -Y 向きに作ったので、刃の向き（BLADE_DIR）へ回してから、取り付け口の位置へ動かす
weapon.data.transform(Matrix.Translation(-weapon.location))
weapon.data.transform(Vector((0, -1, 0)).rotation_difference(BLADE_DIR).to_matrix().to_4x4())
weapon.location = grip
skin(weapon, "weapon_socket")

# ------------------------------------------------------------------ ポーズ（動き）
pose_bones = rig.pose.bones
for pb in pose_bones:
    pb.rotation_mode = "XYZ"


def set_pose(values):
    for pb in pose_bones:
        pb.rotation_euler = (0, 0, 0)
        pb.location = (0, 0, 0)
    for name, rot in values.items():
        if name == "root_loc":
            pose_bones["root"].location = rot
            continue
        pose_bones[name].rotation_euler = [math.radians(a) for a in rot]


def make_action(name, values):
    rig.animation_data_create()
    act = bpy.data.actions.new(name)
    act.use_fake_user = True
    rig.animation_data.action = act
    set_pose(values)
    for pb in pose_bones:
        pb.keyframe_insert("rotation_euler", frame=1)
        pb.keyframe_insert("location", frame=1)
    return act


STAND = {"upper_arm_L": (0, 0, -6), "upper_arm_R": (0, 0, 6), "forearm_L": (12, 0, 0), "forearm_R": (12, 0, 0),
         "wing_L": (0, 0, 0), "wing_R": (0, 0, 0)}
COMBAT = {
    "root_loc": (0, -0.12, 0),
    "pelvis": (0, -12, 0), "spine": (6, 10, 0), "chest": (4, 14, 0), "head": (-6, -14, 0),
    "upper_arm_R": (60, 0, 25), "forearm_R": (70, 0, 0), "hand_R": (35, 0, 0),
    "upper_arm_L": (35, 0, -20), "forearm_L": (70, 0, 0), "hand_L": (10, 0, 0),
    "thigh_L": (28, 0, -6), "shin_L": (-38, 0, 0), "foot_L": (12, 0, 0),
    "thigh_R": (-18, 0, 8), "shin_R": (-22, 0, 0), "foot_R": (20, 0, 0),
    "wing_L": (0, 18, 0), "wing_R": (0, -18, 0),
}
act_combat = make_action("Pose_Combat", COMBAT)
act_stand = make_action("Pose_Stand", STAND)
scene.frame_set(1)

# ------------------------------------------------------------------ 書き出し
bpy.ops.file.pack_all()
blend_path = os.path.join(out_dir, f"{NAME}.blend")
bpy.ops.wm.save_as_mainfile(filepath=blend_path)
bpy.ops.object.select_all(action="DESELECT")
bpy.ops.export_scene.fbx(filepath=os.path.join(out_dir, f"{NAME}.fbx"), use_selection=False,
                         object_types={"ARMATURE", "MESH"}, add_leaf_bones=False, bake_anim=True,
                         bake_anim_use_all_actions=True, bake_anim_use_nla_strips=False, path_mode="COPY",
                         embed_textures=True, axis_forward="-Z", axis_up="Y", mesh_smooth_type="FACE",
                         use_armature_deform_only=False)
bpy.ops.export_scene.gltf(filepath=os.path.join(out_dir, f"{NAME}.glb"), export_format="GLB",
                          export_image_format="JPEG", export_animations=True, export_yup=True)
# 報告
for c, col in collections.items():
    print("COLLECTION", c, sorted(o.name for o in col.objects))
print("BONES", [b.name for b in arm_data.bones])
pts = [o.matrix_world @ Vector(cc) for o in scene.objects if o.type == "MESH" for cc in o.bound_box]
print("BOUNDS", [round(min(p[i] for p in pts), 3) for i in range(3)], [round(max(p[i] for p in pts), 3) for i in range(3)])
print("SAVED", blend_path)
