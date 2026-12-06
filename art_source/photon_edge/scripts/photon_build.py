"""Blender（画面なし）：高エネルギーソード PHOTON EDGE を組み立てて書き出す。
blender -b --python photon_build.py -- <out_dir> [total_length_m]

形は参考画像（photon_edge_ref_straight.png：剣を水平に直して 4 倍に拡大したもの）の上で測った輪郭（ピクセル）から作る。
座標：刀身の先が +Y、刃の上側（Guard_Left の側）が +Z、刀身の平らな面が ±X。原点は Grip_Point（握る位置）。
glTF（Godot）では刀身の先が -Z、上側が +Y になる。
"""
import math
import os
import sys

import bmesh
import bpy
from mathutils import Vector

argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
OUT = argv[0] if argv else os.path.abspath("out")
TOTAL = float(argv[1]) if len(argv) > 1 else 2.3
os.makedirs(OUT, exist_ok=True)

# ---- 参考画像の座標（ピクセル）からの変換 ----
TIP_X, END_X = 47.0, 2890.0  # 刀身の先と柄頭の端
S = TOTAL / (END_X - TIP_X)  # 1 ピクセルあたりの長さ（m）
GRIP_X = 2420.0  # 握る位置（鍔の根元の首輪のすぐ後ろ、手 1 つ分の中心）
AXIS_Y = 290.0  # 柄の軸の高さ
BLADE_BASE_X = 1960.0  # 刀身の根元（刀身の部品の原点）
CORE_X, CORE_Y = 2062.0, 272.0  # エネルギーコアの中心


def P(x, y):
    """画像の (x, y) を、刀身の平面上の (Y, Z) に"""
    return ((GRIP_X - x) * S, (AXIS_Y - y) * S)


def px(v):
    return v * S


# ---- シーンを空にする ----
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.unit_settings.system = "METRIC"


# ---- 材質 ----
def principled(name, base, metallic, rough, emit=None, strength=0.0):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    b = next((n for n in nt.nodes if n.type == "BSDF_PRINCIPLED"), None)
    if b is None:
        b = nt.nodes.new("ShaderNodeBsdfPrincipled")
        o = next((n for n in nt.nodes if n.type == "OUTPUT_MATERIAL"), None) or nt.nodes.new("ShaderNodeOutputMaterial")
        nt.links.new(b.outputs[0], o.inputs["Surface"])
    b.inputs["Base Color"].default_value = (*base, 1)
    b.inputs["Metallic"].default_value = metallic
    b.inputs["Roughness"].default_value = rough
    if emit is not None:
        b.inputs["Emission Color"].default_value = (*emit, 1)
        b.inputs["Emission Strength"].default_value = strength
    m.diffuse_color = (*base, 1)
    return m


MAT = {
    "silver": principled("M_Armor_WhiteSilver", (0.80, 0.82, 0.86), 0.9, 0.2),
    "gun": principled("M_SubArmor_Gunmetal", (0.055, 0.06, 0.07), 0.85, 0.3),
    "grip": principled("M_Grip_BlackRubber", (0.018, 0.018, 0.02), 0.25, 0.68),
    "frame": principled("M_Frame_BlackMetal", (0.035, 0.036, 0.04), 0.8, 0.42),
    "cyan": principled("M_Energy_Blade_Cyan", (0.0, 0.35, 0.8), 0.0, 0.25, (0.0, 0.5, 1.0), 2.2),
    "white": principled("M_Energy_Blade_White", (0.45, 0.78, 1.0), 0.0, 0.15, (0.3, 0.75, 1.0), 2.0),
    "core": principled("M_Energy_Core", (0.05, 0.6, 1.0), 0.0, 0.1, (0.05, 0.65, 1.0), 9.0),
}
MAT_ORDER = list(MAT.keys())


# ---- 形を作る道具（bmesh に足していく） ----
class Builder:
    def __init__(self):
        self.bm = bmesh.new()
        self.mats = []  # この物体で使う材質（順番が材質の番号）

    def mi(self, key):
        if key not in self.mats:
            self.mats.append(key)
        return self.mats.index(key)

    def face(self, verts, key):
        f = self.bm.faces.new(verts)
        f.material_index = self.mi(key)
        return f

    def finish(self, name, origin=(0.0, 0.0, 0.0), collection=None, bevel=0.0012):
        bmesh.ops.remove_doubles(self.bm, verts=self.bm.verts, dist=1e-6)
        bmesh.ops.recalc_face_normals(self.bm, faces=self.bm.faces)
        me = bpy.data.meshes.new(name)
        self.bm.to_mesh(me)
        self.bm.free()
        for k in self.mats:
            me.materials.append(MAT[k])
        ob = bpy.data.objects.new(name, me)
        (collection or scene.collection).objects.link(ob)
        # 原点をアニメーションしやすい位置に（形は動かさない）
        o = Vector(origin)
        me.transform(__import__("mathutils").Matrix.Translation(-o))
        ob.location = o
        if bevel > 0:
            bv = ob.modifiers.new("Bevel", "BEVEL")
            bv.width = bevel
            bv.segments = 1
            bv.limit_method = "ANGLE"
            bv.angle_limit = math.radians(35)
        return ob


def ccw(pts):
    a = 0.0
    for i in range(len(pts)):
        x1, y1 = pts[i]
        x2, y2 = pts[(i + 1) % len(pts)]
        a += x1 * y2 - x2 * y1
    return pts if a > 0 else list(reversed(pts))


def inset(pts, d, limit=2.6):
    """反時計回りの多角形を d だけ内側へ寄せる（角の伸びすぎは limit 倍で止める）"""
    n = len(pts)
    out = []
    for i in range(n):
        p0, p1, p2 = Vector(pts[i - 1]), Vector(pts[i]), Vector(pts[(i + 1) % n])
        e1 = (p1 - p0).normalized()
        e2 = (p2 - p1).normalized()
        n1 = Vector((-e1.y, e1.x))
        n2 = Vector((-e2.y, e2.x))
        b = n1 + n2
        if b.length < 1e-6:
            b = n1
        b.normalize()
        c = max(b.dot(n1), 1.0 / limit)
        out.append(tuple(p1 + b * (d / c)))
    return out


def slab(bd, pts_px, half_c, half_e, inset_px, inner="gun", chamfer="silver", rim=None, xc=0.0):
    """板：外周は厚み ±half_e、内側（inset_px だけ寄せた形）は厚み ±half_c。断面は面取りした多面体"""
    outer = ccw([P(x, y) for x, y in pts_px])
    inn = inset(outer, px(inset_px))
    rim = rim or chamfer
    vo_p = [bd.bm.verts.new((xc + half_e, y, z)) for y, z in outer]
    vo_n = [bd.bm.verts.new((xc - half_e, y, z)) for y, z in outer]
    vi_p = [bd.bm.verts.new((xc + half_c, y, z)) for y, z in inn]
    vi_n = [bd.bm.verts.new((xc - half_c, y, z)) for y, z in inn]
    n = len(outer)
    bd.face(vi_p, inner)
    bd.face(list(reversed(vi_n)), inner)
    for i in range(n):
        j = (i + 1) % n
        bd.face([vo_p[i], vo_p[j], vi_p[j], vi_p[i]], chamfer)
        bd.face([vo_n[j], vo_n[i], vi_n[i], vi_n[j]], chamfer)
        bd.face([vo_n[i], vo_n[j], vo_p[j], vo_p[i]], rim)


def strip(bd, line_px, width_px, half, key, inset_px=3.0, half_e=None):
    """折れ線に幅を付けた帯（発光の筋など）"""
    pts = [Vector(p) for p in line_px]
    left, right = [], []
    for i, p in enumerate(pts):
        if i == 0:
            t = (pts[1] - p).normalized()
        elif i == len(pts) - 1:
            t = (p - pts[i - 1]).normalized()
        else:
            t = ((p - pts[i - 1]).normalized() + (pts[i + 1] - p).normalized()).normalized()
        nrm = Vector((-t.y, t.x))
        left.append(tuple(p + nrm * width_px * 0.5))
        right.append(tuple(p - nrm * width_px * 0.5))
    slab(bd, left + list(reversed(right)), half, half_e if half_e is not None else half * 0.8, inset_px, key, key, key)


def lathe(bd, prof, sides, axis="Y", center=(0.0, 0.0, 0.0), keys=None, phase=0.0):
    """回転体。prof は (軸の向きの位置 m, 半径 m) の列。keys は各段の材質"""
    c = Vector(center)
    rings = []
    for (t, r) in prof:
        ring = []
        for k in range(sides):
            a = 2 * math.pi * k / sides + phase
            u, v = math.cos(a) * r, math.sin(a) * r
            if axis == "Y":
                p = c + Vector((u, t, v))
            else:  # X 軸まわり
                p = c + Vector((t, u, v))
            ring.append(bd.bm.verts.new(p))
        rings.append(ring)
    for i in range(len(rings) - 1):
        key = keys[i] if keys else "silver"
        a, b = rings[i], rings[i + 1]
        for k in range(sides):
            m = (k + 1) % sides
            bd.face([a[k], a[m], b[m], b[k]], key)
    # 両端をふさぐ（半径 0 の段はふさがない）
    if prof[0][1] > 1e-6:
        bd.face(list(reversed(rings[0])), keys[0] if keys else "silver")
    if prof[-1][1] > 1e-6:
        bd.face(rings[-1], keys[-1] if keys else "silver")


def rod(bd, a_px, b_px, r_px, key, x=0.0, sides=8):
    a = Vector((x, *P(*a_px)))
    b = Vector((x, *P(*b_px)))
    d = b - a
    L = d.length
    z = d.normalized()
    ref = Vector((1, 0, 0)) if abs(z.x) < 0.9 else Vector((0, 1, 0))
    u = z.cross(ref).normalized()
    v = z.cross(u)
    r = px(r_px)
    ra = [bd.bm.verts.new(a + (u * math.cos(2 * math.pi * k / sides) + v * math.sin(2 * math.pi * k / sides)) * r) for k in range(sides)]
    rb = [bd.bm.verts.new(b + (u * math.cos(2 * math.pi * k / sides) + v * math.sin(2 * math.pi * k / sides)) * r) for k in range(sides)]
    for k in range(sides):
        m = (k + 1) % sides
        bd.face([ra[k], ra[m], rb[m], rb[k]], key)
    bd.face(list(reversed(ra)), key)
    bd.face(rb, key)
    return L


def bolt(bd, x_px, y_px, x_face, r_px=7.0, h=0.006, key="silver"):
    """板の面（x = ±x_face）に付ける六角ボルト。両面に付ける"""
    y, z = P(x_px, y_px)
    for sgn in (1, -1):
        prof = [(sgn * x_face - sgn * 0.002, px(r_px)), (sgn * (x_face + h), px(r_px)), (sgn * (x_face + h * 1.4), px(r_px) * 0.55)]
        if sgn < 0:
            prof = [(p, r) for p, r in prof]
        lathe(bd, prof, 6, axis="X", center=(0, y, z), keys=[key, key])


# ---- コレクションと親 ----
def coll(name):
    c = bpy.data.collections.new(name)
    scene.collection.children.link(c)
    return c


C_BLADE, C_HILT, C_HELP = coll("BLADE"), coll("HILT"), coll("HELPERS")


def empty(name, loc, parent=None, size=0.1, kind="PLAIN_AXES", collection=C_HELP):
    e = bpy.data.objects.new(name, None)
    e.empty_display_type = kind
    e.empty_display_size = size
    e.location = loc
    collection.objects.link(e)
    if parent:
        e.parent = parent
    return e


ROOT = empty("PHOTON_EDGE", (0, 0, 0), size=0.25, kind="ARROWS")
GRIP = empty("Grip_Point", (0, 0, 0), ROOT, size=0.08, kind="SPHERE")
bb_y, bb_z = P(BLADE_BASE_X, AXIS_Y)
BLADE_ROOT = empty("Blade_Root", (0, bb_y, 0), ROOT, size=0.15)
HILT_ROOT = empty("Hilt_Root", (0, 0, 0), ROOT, size=0.12)


def attach(ob, parent):
    """親を付けても見た目の位置が変わらないように"""
    w = ob.matrix_world.copy()
    ob.parent = parent
    ob.matrix_parent_inverse = parent.matrix_world.inverted()
    ob.matrix_world = w


# 厚み（片側、m）
H_FLOOR = 0.016  # 刀身の芯（発光の溝の底）
H_INLAY = 0.0185  # 発光の筋
H_RIB = 0.0205  # 筋を区切るリブ
H_BAND = 0.027  # 上下の装甲帯
H_PLATE = 0.032  # 背の上の重ね装甲・下のひれ
H_GUARD = 0.044  # 鍔の本体
H_SPIKE = 0.03  # 鍔の角
H_CRYSTAL = 0.019  # 先端の結晶

# 溝の中心線（刀身の発光レーン）：根元から先へ段の付いた形
LANE = [(520, 296), (1150, 296), (1262, 256), (1905, 256)]
LANE_HALF = 31.0

# ======== Blade_Core：刀身の芯と装甲帯・重ね装甲・リブ ========
bd = Builder()
# 溝の底（芯）
slab(bd, [(520, 255), (1150, 255), (1262, 215), (1960, 215), (1960, 300), (1262, 300), (1150, 340), (520, 340)],
     H_FLOOR, 0.006, 8, "frame", "gun")
# 上の装甲帯（左端は斜めに尖る）
slab(bd, [(560, 296 - LANE_HALF), (1150, 296 - LANE_HALF), (1262, 256 - LANE_HALF), (1960, 256 - LANE_HALF),
          (1960, 112), (1065, 103), (772, 106)], H_BAND, 0.006, 14, "gun", "silver")
# 下の装甲帯
slab(bd, [(540, 296 + LANE_HALF), (1150, 296 + LANE_HALF), (1262, 256 + LANE_HALF), (1960, 256 + LANE_HALF),
          (1960, 430), (1250, 410), (566, 410), (520, 372)], H_BAND, 0.006, 14, "gun", "silver")
# 背の上の重ね装甲（2 枚）
slab(bd, [(1040, 112), (1072, 86), (1500, 84), (1552, 96), (1505, 132), (1075, 132)], H_PLATE, 0.008, 9, "silver", "gun")
slab(bd, [(1560, 104), (1602, 92), (1900, 98), (1958, 128), (1905, 160), (1612, 150)], H_PLATE, 0.008, 9, "silver", "gun")
# 刀身の上側の中段の装甲（参考画像の上の帯の段差）
slab(bd, [(820, 150), (1180, 140), (1240, 168), (1215, 196), (860, 205)], H_BAND + 0.003, 0.008, 8, "gun", "silver")
slab(bd, [(1300, 150), (1750, 152), (1795, 178), (1760, 200), (1320, 196)], H_BAND + 0.003, 0.008, 8, "gun", "silver")
# 下側の重ね装甲（下の帯の上に重なる）
slab(bd, [(700, 345), (1120, 345), (1160, 368), (1120, 392), (720, 392)], H_BAND + 0.003, 0.008, 8, "gun", "silver")
slab(bd, [(1290, 305), (1700, 305), (1745, 330), (1700, 352), (1310, 352)], H_BAND + 0.003, 0.008, 8, "gun", "silver")
# 下のひれ（前へ向いた鋭角の板）
slab(bd, [(1245, 428), (1290, 396), (1560, 352), (1588, 372), (1330, 446)], H_PLATE, 0.008, 9, "silver", "gun")
# 発光の筋を区切るリブ（溝を横切る短い棒）
for (a, b) in zip(LANE[:-1], LANE[1:]):
    A, B = Vector(a), Vector(b)
    L = (B - A).length
    n = int(L // 52)
    for k in range(1, n):
        p = A + (B - A) * (k / n)
        slab(bd, [(p.x - 5, p.y - LANE_HALF + 2), (p.x + 5, p.y - LANE_HALF + 2), (p.x + 5, p.y + LANE_HALF - 2), (p.x - 5, p.y + LANE_HALF - 2)],
             H_RIB, H_RIB * 0.85, 2, "frame", "frame")
# 重ね装甲のボルト
for (x, y) in [(1100, 108), (1470, 106), (1640, 118), (1870, 122), (1300, 408), (1520, 375)]:
    bolt(bd, x, y, H_PLATE, 6.0)
blade_core = bd.finish("Blade_Core", (0, bb_y, 0), C_BLADE)

# ======== Blade_Energy：先端の結晶・発光の筋・刃の根元の発光口 ========
bd = Builder()
# 先端の結晶（刀身の先。装甲の下へ差し込む）
crystal = [(47, 335), (705, 106), (748, 124), (800, 124), (590, 268), (522, 270), (522, 332), (545, 375), (575, 410), (420, 376), (250, 350)]
outer = ccw([P(x, y) for x, y in crystal])
slab(bd, crystal, H_CRYSTAL, 0.0012, 34, "white", "cyan", "cyan")
# 中央の稜線（先端の結晶の面を 2 枚に割る浅い山）
strip(bd, [(70, 336), (420, 300), (655, 218)], 10, H_CRYSTAL + 0.0025, "white", 3, H_CRYSTAL)
# 溝の中の発光の筋
strip(bd, LANE, LANE_HALF * 2 - 10, H_INLAY, "cyan", 4)
# 上下の装甲帯の細い発光の切れ目
strip(bd, [(1600, 176), (1880, 172)], 9, H_BAND + 0.0045, "cyan", 2, H_BAND + 0.002)
strip(bd, [(760, 330), (1080, 330)], 8, H_BAND + 0.0012, "cyan", 2, H_BAND)
# 根元の発光口（コアから刀身へ力が流れる口）
slab(bd, [(1868, 238), (1935, 246), (1950, 296), (1935, 306), (1868, 300)], H_BAND + 0.004, H_BAND, 10, "white", "cyan", "cyan")
blade_energy = bd.finish("Blade_Energy", (0, bb_y, 0), C_BLADE, bevel=0.0)

# ======== Blade_Edge：刀身の外周の刃（上下） ========
bd = Builder()
slab(bd, [(772, 108), (1065, 105), (1960, 114), (1960, 101), (1065, 92), (800, 96)], 0.012, 0.0008, 6, "silver", "silver")
slab(bd, [(566, 408), (1250, 408), (1960, 428), (1960, 440), (1250, 423), (600, 421)], 0.012, 0.0008, 6, "silver", "silver")
blade_edge = bd.finish("Blade_Edge", (0, bb_y, 0), C_BLADE, bevel=0.0)

# ======== 鍔：左（上側 +Z）・右（下側 -Z） ========
core_y, core_z = P(CORE_X, CORE_Y)
bd = Builder()
slab(bd, [(1940, 118), (2010, 128), (2075, 152), (2170, 186), (2240, 240), (2240, 290), (1940, 290)], H_GUARD, 0.012, 16, "gun", "silver")
slab(bd, [(1985, 176), (2085, 46), (2142, 74), (2085, 196)], H_SPIKE, 0.003, 20, "silver", "gun")
slab(bd, [(2105, 176), (2150, 96), (2198, 118), (2172, 206)], H_SPIKE * 0.85, 0.003, 15, "silver", "gun")
slab(bd, [(1905, 150), (1960, 112), (2030, 130), (1990, 168)], H_SPIKE, 0.003, 12, "silver", "gun")
guard_l = bd.finish("Guard_Left", (0, core_y, core_z), C_HILT)

bd = Builder()
slab(bd, [(1940, 290), (2240, 290), (2240, 340), (2165, 398), (2065, 432), (1940, 448)], H_GUARD, 0.012, 16, "gun", "silver")
slab(bd, [(1985, 408), (2110, 506), (2152, 490), (2095, 386)], H_SPIKE, 0.003, 20, "silver", "gun")
slab(bd, [(2140, 372), (2272, 500), (2300, 480), (2222, 342)], H_SPIKE * 0.85, 0.003, 15, "silver", "gun")
# 下のひれ（刀身の根元から鍔へつながる長いひれ）
slab(bd, [(1600, 452), (1640, 428), (1955, 338), (1975, 366), (1662, 464)], H_PLATE, 0.008, 9, "silver", "gun")
guard_r = bd.finish("Guard_Right", (0, core_y, core_z), C_HILT)

# ======== Energy_Core：鍔の中央の円いコア（両面） ========
bd = Builder()
c = (0, core_y, core_z)
lathe(bd, [(-0.056, px(70)), (-0.056, px(48)), (0.056, px(48)), (0.056, px(70)), (-0.056, px(70))], 6, axis="X", center=c,
      keys=["silver", "silver", "silver", "silver"], phase=math.pi / 6)
lathe(bd, [(-0.0505, 0.0), (-0.0505, px(46)), (0.0505, px(46)), (0.0505, 0.0)], 24, axis="X", center=c, keys=["core", "core", "core"])
for sgn in (1, -1):  # 両面の輪と、中央のレンズ
    lathe(bd, [(sgn * 0.051, px(40)), (sgn * 0.058, px(40)), (sgn * 0.058, px(34)), (sgn * 0.051, px(34))], 24, axis="X", center=c,
          keys=["silver", "silver", "silver"])
    lathe(bd, [(sgn * 0.050, px(22)), (sgn * 0.062, px(18)), (sgn * 0.066, px(8)), (sgn * 0.067, 0.0)], 16, axis="X", center=c,
          keys=["core", "core", "white"])
energy_core = bd.finish("Energy_Core", c, C_HILT, bevel=0.0)

# ======== Handle：首輪（ガンメタル）とグリップ（黒） ========
bd = Builder()
prof, keys = [], []
for x, r, k in [(2226, 58, "gun"), (2236, 66, "gun"), (2316, 66, "gun"), (2330, 52, "frame")]:
    prof.append((P(x, AXIS_Y)[0], px(r)))
    keys.append(k)
x = 2336.0
while x < 2738:
    prof += [(P(x, AXIS_Y)[0], px(42)), (P(x + 4, AXIS_Y)[0], px(46)), (P(x + 26, AXIS_Y)[0], px(46)), (P(x + 30, AXIS_Y)[0], px(42))]
    keys += ["grip", "grip", "grip", "grip"]
    x += 31.0
prof.append((P(2742, AXIS_Y)[0], px(44)))
keys.append("frame")
lathe(bd, prof, 8, axis="Y", keys=keys, phase=math.pi / 8)
handle = bd.finish("Handle", (0, 0, 0), C_HILT, bevel=0.0)

# ======== Handle_End：柄頭（白銀の輪と尖り、発光の輪） ========
bd = Builder()
pe = [(2740, 46), (2750, 60), (2760, 70), (2798, 72), (2806, 63), (2816, 63), (2824, 70), (2842, 66), (2850, 48), (2892, 0)]
lathe(bd, [(P(x, AXIS_Y)[0], px(r)) for x, r in pe], 12, axis="Y", keys=["silver"] * 9, phase=math.pi / 12)
lathe(bd, [(P(2804, AXIS_Y)[0], px(64)), (P(2804, AXIS_Y)[0], px(66)), (P(2818, AXIS_Y)[0], px(66)), (P(2818, AXIS_Y)[0], px(64))], 24,
      axis="Y", keys=["cyan", "cyan", "cyan"])
he_y, _ = P(2740, AXIS_Y)
handle_end = bd.finish("Handle_End", (0, he_y, 0), C_HILT)

# ======== Mechanical_Details：鍔のまわりの細かい部品 ========
bd = Builder()
for sgn in (1, -1):
    xf = sgn * (H_GUARD + 0.004)
    rod(bd, (2012, 210), (2070, 140), 6, "silver", x=xf)  # 上の角を支えるピストン
    rod(bd, (2012, 372), (2078, 430), 6, "silver", x=xf)  # 下の角を支えるピストン
    rod(bd, (2150, 238), (2228, 262), 6, "frame", x=xf)
    rod(bd, (2150, 330), (2228, 318), 6, "frame", x=xf)
for (x, y) in [(1965, 150), (2200, 250), (2200, 330), (1965, 425), (2120, 165), (2120, 410)]:
    bolt(bd, x, y, H_GUARD, 7.0)
for (x, y) in [(2250, 246), (2250, 334), (2300, 246), (2300, 334)]:
    bolt(bd, x, y, px(66) * 0.92, 5.0, key="silver")
# 鍔の面の排気口（細い溝の板）
for k in range(4):
    yy = 312 + k * 16
    slab(bd, [(2150, yy), (2215, yy - 4), (2215, yy + 5), (2150, yy + 9)], H_GUARD - 0.0035, H_GUARD - 0.0045, 2, "frame", "frame")
mech = bd.finish("Mechanical_Details", (0, core_y, core_z), C_HILT, bevel=0.0)

bpy.context.view_layer.update()  # matrix_world を最新にしてから親を付ける
for ob in (blade_core, blade_energy, blade_edge):
    attach(ob, BLADE_ROOT)
for ob in (guard_l, guard_r, energy_core, handle, handle_end, mech):
    attach(ob, HILT_ROOT)
for ob in scene.objects:
    if ob.type == "MESH":
        for p in ob.data.polygons:
            p.use_smooth = False

bpy.context.view_layer.update()
# 大きさの確認
mn = Vector((1e9, 1e9, 1e9))
mx = Vector((-1e9, -1e9, -1e9))
for ob in scene.objects:
    if ob.type == "MESH":
        for v in ob.data.vertices:
            w = ob.matrix_world @ v.co
            mn = Vector(map(min, mn, w))
            mx = Vector(map(max, mx, w))
print("BOUNDS", tuple(round(v, 4) for v in mn), tuple(round(v, 4) for v in mx), "LEN", round(mx.y - mn.y, 4))
for ob in scene.objects:
    if ob.type == "MESH":
        print("PART", ob.name, len(ob.data.polygons), [m.name for m in ob.data.materials], tuple(round(v, 3) for v in ob.location))

bpy.ops.wm.save_as_mainfile(filepath=os.path.join(OUT, "photon_edge.blend"))
bpy.ops.export_scene.fbx(filepath=os.path.join(OUT, "photon_edge.fbx"), use_selection=False, apply_unit_scale=True,
                         apply_scale_options="FBX_SCALE_ALL", axis_forward="-Z", axis_up="Y", use_mesh_modifiers=True,
                         object_types={"EMPTY", "MESH"}, add_leaf_bones=False, path_mode="AUTO", bake_space_transform=False)
bpy.ops.export_scene.gltf(filepath=os.path.join(OUT, "photon_edge.glb"), export_format="GLB", export_apply=True,
                          export_yup=True)
print("BUILD_DONE")
