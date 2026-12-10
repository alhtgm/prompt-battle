"""Blender（画面なし）：両刃の剣 PHOTON TWINBLADE を組み立てて書き出す。
blender -b --python twinblade_build.py -- <out_dir> [render]

PHOTON EDGE（art_source/photon_edge）と同じ作り（白銀の重ね装甲・ガンメタルの装甲帯・シアンの発光の溝とリブ・先端の結晶・
鍔のエネルギーコア・段の付いた黒いグリップ）で、真ん中に持ち手、前後に刃がある。後ろの刃は前の刃を 180 度回した点対称の形。
暴走モードでは持ち手の真ん中の継ぎ目（Coupling）で前後に外れて、片刃の剣 2 本（Half_A・Half_B）になり、刃先から赤い光の刃（Energy_Ext）が伸びる。
光の刃は白く熱い芯（Ext_Core）と外の光の殻（Ext_Aura）の 2 枚で、ゲームが光るシェーダー（fx_energy_blade.gdshader）を付ける。

座標（Blender）：前の刃の先が +Y、刃の上側が +Z、刀身の平らな面が ±X。原点は持ち手の真ん中（Grip_Point）。
glTF（Godot）では前の刃の先が -Z、刃の上側が +Y になる。
"""
import math
import os
import sys

import bmesh
import bpy
from mathutils import Matrix, Vector

argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
OUT = argv[0] if argv else os.path.abspath("out")
DO_RENDER = len(argv) > 1 and argv[1] == "render"
NAME = "photon_twinblade"
os.makedirs(OUT, exist_ok=True)

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.unit_settings.system = "METRIC"

# ---- 大きさ（m。前の刃。後ろは点対称） ----
COUPLE_END = 0.05      # 真ん中の継ぎ目の端（ここから外へグリップ）
GRIP_END = 0.33        # グリップの端
GRIP_POINT = 0.17      # 片側だけ持つとき（双剣）の握る位置
COLLAR_END = 0.39      # 首輪の端
GUARD_FROM, GUARD_TO = 0.37, 0.58   # 鍔
BLADE_BASE = 0.54      # 刀身の根元
LANE_TO = 1.30         # 発光の溝の先
CRYSTAL_FROM = 1.22    # 先端の結晶の根元
TIP = 1.52             # 刃の先（全長は 2 × TIP）
EXT_LEN = 0.85         # 暴走で伸びる光の刃の長さ（刃先から）
EXT_BACK = 0.16        # 光の刃が刃先の結晶へ差し込む長さ

# 厚み（片側）
H_FLOOR, H_INLAY, H_RIB, H_BAND, H_PLATE, H_GUARD, H_SPIKE, H_CRYSTAL = 0.015, 0.0175, 0.0195, 0.026, 0.031, 0.042, 0.028, 0.018


# ---- 材質 ----
def principled(name, base, metallic, rough, emit=None, strength=0.0):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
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
    "seam": principled("M_Energy_Seam", (0.05, 0.4, 0.9), 0.0, 0.2, (0.3, 0.8, 1.0), 3.0),
    "ext": principled("M_Energy_Ext", (1.0, 0.2, 0.08), 0.0, 0.1, (1.0, 0.16, 0.05), 6.0),
}


class Builder:
    def __init__(self):
        self.bm = bmesh.new()
        self.mats = []

    def mi(self, key):
        if key not in self.mats:
            self.mats.append(key)
        return self.mats.index(key)

    def face(self, verts, key):
        f = self.bm.faces.new(verts)
        f.material_index = self.mi(key)
        return f


def ccw(pts):
    a = sum(pts[i][0] * pts[(i + 1) % len(pts)][1] - pts[(i + 1) % len(pts)][0] * pts[i][1] for i in range(len(pts)))
    return pts if a > 0 else list(reversed(pts))


def inset(pts, d, limit=2.6):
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


def slab(bd, pts, half_c, half_e, ins, inner="gun", chamfer="silver", rim=None):
    """板：pts は刀身の平面の (Y, Z)。外周は厚み ±half_e、ins だけ内へ寄せた形は ±half_c。断面は面取りした多面体"""
    outer = ccw(pts)
    inn = inset(outer, ins)
    rim = rim or chamfer
    vo_p = [bd.bm.verts.new((half_e, y, z)) for y, z in outer]
    vo_n = [bd.bm.verts.new((-half_e, y, z)) for y, z in outer]
    vi_p = [bd.bm.verts.new((half_c, y, z)) for y, z in inn]
    vi_n = [bd.bm.verts.new((-half_c, y, z)) for y, z in inn]
    bd.face(vi_p, inner)
    bd.face(list(reversed(vi_n)), inner)
    n = len(outer)
    for i in range(n):
        j = (i + 1) % n
        bd.face([vo_p[i], vo_p[j], vi_p[j], vi_p[i]], chamfer)
        bd.face([vo_n[j], vo_n[i], vi_n[i], vi_n[j]], chamfer)
        bd.face([vo_n[i], vo_n[j], vo_p[j], vo_p[i]], rim)


def strip(bd, line, width, half, key, ins=0.0025, half_e=None):
    pts = [Vector(p) for p in line]
    left, right = [], []
    for i, p in enumerate(pts):
        if i == 0:
            t = (pts[1] - p).normalized()
        elif i == len(pts) - 1:
            t = (p - pts[i - 1]).normalized()
        else:
            t = ((p - pts[i - 1]).normalized() + (pts[i + 1] - p).normalized()).normalized()
        nrm = Vector((-t.y, t.x))
        left.append(tuple(p + nrm * width * 0.5))
        right.append(tuple(p - nrm * width * 0.5))
    slab(bd, left + list(reversed(right)), half, half_e if half_e is not None else half * 0.8, ins, key, key, key)


def lathe(bd, prof, sides, axis="Y", center=(0.0, 0.0, 0.0), keys=None, phase=0.0, cap0=None, cap1=None):
    """回転体。prof は (軸の向きの位置, 半径) の列。cap0・cap1 は両端のふたの材質（None なら keys の端）"""
    c = Vector(center)
    rings = []
    for (t, r) in prof:
        ring = []
        for k in range(sides):
            a = 2 * math.pi * k / sides + phase
            u, v = math.cos(a) * r, math.sin(a) * r
            p = c + (Vector((u, t, v)) if axis == "Y" else Vector((t, u, v)))
            ring.append(bd.bm.verts.new(p))
        rings.append(ring)
    for i in range(len(rings) - 1):
        key = keys[i] if keys else "silver"
        a, b = rings[i], rings[i + 1]
        for k in range(sides):
            m = (k + 1) % sides
            bd.face([a[k], a[m], b[m], b[k]], key)
    if prof[0][1] > 1e-6:
        bd.face(list(reversed(rings[0])), cap0 or (keys[0] if keys else "silver"))
    if prof[-1][1] > 1e-6:
        bd.face(rings[-1], cap1 or (keys[-1] if keys else "silver"))


def rod(bd, a, b, r, key, x=0.0, sides=8):
    a = Vector((x, *a))
    b = Vector((x, *b))
    z = (b - a).normalized()
    ref = Vector((1, 0, 0)) if abs(z.x) < 0.9 else Vector((0, 1, 0))
    u = z.cross(ref).normalized()
    v = z.cross(u)
    ra = [bd.bm.verts.new(a + (u * math.cos(2 * math.pi * k / sides) + v * math.sin(2 * math.pi * k / sides)) * r) for k in range(sides)]
    rb = [bd.bm.verts.new(b + (u * math.cos(2 * math.pi * k / sides) + v * math.sin(2 * math.pi * k / sides)) * r) for k in range(sides)]
    for k in range(sides):
        m = (k + 1) % sides
        bd.face([ra[k], ra[m], rb[m], rb[k]], key)
    bd.face(list(reversed(ra)), key)
    bd.face(rb, key)


def bolt(bd, y, z, x_face, r=0.0055, h=0.005, key="silver"):
    for sgn in (1, -1):
        prof = [(sgn * (x_face - 0.0015), r), (sgn * (x_face + h), r), (sgn * (x_face + h * 1.4), r * 0.55)]
        lathe(bd, prof, 6, axis="X", center=(0, y, z), keys=[key, key])


# ---- 前の刃の部品（+Y 側）。後ろは 180 度回して作る ----
def build_blade_core():
    bd = Builder()
    # 溝の底（芯）
    slab(bd, [(BLADE_BASE, 0.045), (LANE_TO, 0.04), (LANE_TO, -0.045), (BLADE_BASE, -0.05)], H_FLOOR, 0.005, 0.006, "frame", "gun")
    # 上の装甲帯（先へ向かって細くなり、先は斜めに切れる）
    slab(bd, [(BLADE_BASE, 0.028), (LANE_TO - 0.02, 0.024), (CRYSTAL_FROM + 0.02, 0.05), (CRYSTAL_FROM - 0.06, 0.098),
              (0.9, 0.112), (BLADE_BASE, 0.118)], H_BAND, 0.005, 0.011, "gun", "silver")
    # 下の装甲帯
    slab(bd, [(BLADE_BASE, -0.03), (LANE_TO - 0.02, -0.027), (CRYSTAL_FROM + 0.01, -0.06), (CRYSTAL_FROM - 0.1, -0.105),
              (0.8, -0.122), (BLADE_BASE, -0.13)], H_BAND, 0.005, 0.011, "gun", "silver")
    # 背の上の重ね装甲（2 枚）と、下のひれ
    slab(bd, [(0.6, 0.108), (0.63, 0.13), (0.92, 0.128), (0.96, 0.112), (0.92, 0.09), (0.63, 0.09)], H_PLATE, 0.007, 0.007, "silver", "gun")
    slab(bd, [(0.98, 0.1), (1.01, 0.12), (1.17, 0.108), (1.2, 0.092), (1.16, 0.075), (1.01, 0.08)], H_PLATE, 0.007, 0.007, "silver", "gun")
    slab(bd, [(0.62, -0.112), (0.66, -0.14), (0.95, -0.128), (0.98, -0.112), (0.66, -0.095)], H_PLATE, 0.007, 0.007, "silver", "gun")
    # 中段の装甲（帯の段差）
    slab(bd, [(0.66, 0.05), (0.88, 0.048), (0.91, 0.07), (0.88, 0.085), (0.68, 0.088)], H_BAND + 0.003, 0.007, 0.006, "gun", "silver")
    slab(bd, [(0.7, -0.055), (0.98, -0.055), (1.01, -0.075), (0.98, -0.09), (0.72, -0.09)], H_BAND + 0.003, 0.007, 0.006, "gun", "silver")
    # 発光の溝を区切るリブ
    n = int((LANE_TO - BLADE_BASE - 0.04) // 0.045)
    for k in range(1, n):
        y = BLADE_BASE + 0.02 + k * 0.045
        slab(bd, [(y - 0.004, -0.024), (y + 0.004, -0.024), (y + 0.004, 0.024), (y - 0.004, 0.024)], H_RIB, H_RIB * 0.85, 0.0015, "frame", "frame")
    for (y, z) in [(0.66, 0.11), (0.9, 0.11), (1.05, 0.1), (1.15, 0.095), (0.7, -0.118), (0.92, -0.118)]:
        bolt(bd, y, z, H_PLATE)
    return bd


def build_blade_energy():
    bd = Builder()
    # 先端の結晶（装甲の下へ差し込む）
    slab(bd, [(CRYSTAL_FROM - 0.05, 0.06), (CRYSTAL_FROM + 0.03, 0.085), (TIP, -0.005), (CRYSTAL_FROM + 0.05, -0.095),
              (CRYSTAL_FROM - 0.05, -0.075), (CRYSTAL_FROM - 0.02, -0.01)], H_CRYSTAL, 0.001, 0.026, "white", "cyan", "cyan")
    strip(bd, [(CRYSTAL_FROM + 0.0, 0.0), (TIP - 0.03, -0.004)], 0.008, H_CRYSTAL + 0.002, "white", 0.002, H_CRYSTAL)
    # 溝の中の発光の筋
    strip(bd, [(BLADE_BASE + 0.01, 0.0), (LANE_TO, 0.0)], 0.044, H_INLAY, "cyan", 0.003)
    # 装甲帯の細い発光の切れ目
    strip(bd, [(0.72, 0.098), (0.88, 0.1)], 0.007, H_BAND + 0.004, "cyan", 0.0015, H_BAND + 0.0015)
    strip(bd, [(0.8, -0.1), (1.05, -0.096)], 0.006, H_BAND + 0.002, "cyan", 0.0015, H_BAND)
    # 根元の発光口
    slab(bd, [(BLADE_BASE - 0.005, 0.03), (BLADE_BASE + 0.045, 0.026), (BLADE_BASE + 0.05, -0.028), (BLADE_BASE - 0.005, -0.032)],
         H_BAND + 0.004, H_BAND, 0.008, "white", "cyan", "cyan")
    return bd


def build_blade_edge():
    bd = Builder()
    slab(bd, [(BLADE_BASE, 0.118), (0.9, 0.112), (CRYSTAL_FROM - 0.06, 0.098), (CRYSTAL_FROM - 0.06, 0.108), (0.9, 0.122), (BLADE_BASE, 0.128)],
         0.01, 0.0007, 0.004, "silver", "silver")
    slab(bd, [(BLADE_BASE, -0.13), (0.8, -0.122), (CRYSTAL_FROM - 0.1, -0.105), (CRYSTAL_FROM - 0.1, -0.115), (0.8, -0.132), (BLADE_BASE, -0.14)],
         0.01, 0.0007, 0.004, "silver", "silver")
    return bd


def build_guard():
    bd = Builder()
    core_y = (GUARD_FROM + GUARD_TO) * 0.5
    # 鍔の本体（上下へ張り出す）
    slab(bd, [(GUARD_FROM, 0.09), (GUARD_FROM + 0.06, 0.15), (GUARD_TO - 0.02, 0.14), (GUARD_TO, 0.09), (GUARD_TO, -0.1),
              (GUARD_TO - 0.02, -0.15), (GUARD_FROM + 0.06, -0.16), (GUARD_FROM, -0.1)], H_GUARD, 0.011, 0.013, "gun", "silver")
    # 角（刃の向きへ反った爪）
    slab(bd, [(GUARD_FROM + 0.05, 0.14), (GUARD_TO + 0.09, 0.24), (GUARD_TO + 0.06, 0.26), (GUARD_FROM + 0.12, 0.17)], H_SPIKE, 0.003, 0.015, "silver", "gun")
    slab(bd, [(GUARD_FROM + 0.05, -0.15), (GUARD_TO + 0.12, -0.26), (GUARD_TO + 0.09, -0.28), (GUARD_FROM + 0.12, -0.18)], H_SPIKE, 0.003, 0.015, "silver", "gun")
    slab(bd, [(GUARD_FROM - 0.02, 0.1), (GUARD_FROM + 0.02, 0.19), (GUARD_FROM + 0.05, 0.18), (GUARD_FROM + 0.04, 0.12)], H_SPIKE * 0.8, 0.003, 0.01, "silver", "gun")
    # ピストンとボルト
    for sgn in (1, -1):
        xf = sgn * (H_GUARD + 0.004)
        rod(bd, (GUARD_FROM + 0.04, 0.07), (GUARD_TO - 0.01, 0.13), 0.005, "silver", x=xf)
        rod(bd, (GUARD_FROM + 0.04, -0.08), (GUARD_TO - 0.01, -0.14), 0.005, "silver", x=xf)
    for (y, z) in [(GUARD_FROM + 0.025, 0.11), (GUARD_FROM + 0.025, -0.12), (GUARD_TO - 0.02, 0.11), (GUARD_TO - 0.02, -0.12)]:
        bolt(bd, y, z, H_GUARD, 0.006)
    # 排気口
    for k in range(3):
        z = -0.04 - k * 0.018
        slab(bd, [(core_y + 0.06, z), (GUARD_TO - 0.005, z - 0.003), (GUARD_TO - 0.005, z + 0.006), (core_y + 0.06, z + 0.008)],
             H_GUARD - 0.003, H_GUARD - 0.004, 0.0015, "frame", "frame")
    return bd, core_y


def build_core(core_y):
    """鍔の中央の円いコア（六角の白銀の枠・強く光る芯・両面のレンズ）"""
    bd = Builder()
    c = (0, core_y, -0.005)
    lathe(bd, [(-0.052, 0.058), (-0.052, 0.04), (0.052, 0.04), (0.052, 0.058), (-0.052, 0.058)], 6, axis="X", center=c,
          keys=["silver"] * 4, phase=math.pi / 6)
    lathe(bd, [(-0.047, 0.0), (-0.047, 0.038), (0.047, 0.038), (0.047, 0.0)], 24, axis="X", center=c, keys=["core"] * 3)
    for sgn in (1, -1):
        lathe(bd, [(sgn * 0.047, 0.033), (sgn * 0.054, 0.033), (sgn * 0.054, 0.028), (sgn * 0.047, 0.028)], 24, axis="X", center=c, keys=["silver"] * 3)
        lathe(bd, [(sgn * 0.046, 0.018), (sgn * 0.057, 0.015), (sgn * 0.061, 0.007), (sgn * 0.062, 0.0)], 16, axis="X", center=c, keys=["core", "core", "white"])
    return bd


def build_handle():
    """継ぎ目（白銀の六角の輪と、シアンの発光の輪。真ん中の端は外れたときに光る切り口）→ 段の付いたグリップ → 首輪"""
    bd = Builder()
    # 継ぎ目：真ん中の端（y = 0）のふたは発光する切り口
    lathe(bd, [(0.0, 0.05), (0.012, 0.05), (0.014, 0.056), (COUPLE_END - 0.004, 0.056), (COUPLE_END, 0.048)], 6, axis="Y",
          keys=["silver", "silver", "silver", "silver"], phase=math.pi / 6, cap0="seam", cap1="frame")
    lathe(bd, [(0.018, 0.0575), (0.019, 0.06), (0.03, 0.06), (0.031, 0.0575)], 24, axis="Y", keys=["cyan", "cyan", "cyan"])
    # グリップ
    prof, keys = [(COUPLE_END, 0.036)], []
    y = COUPLE_END + 0.004
    while y < GRIP_END - 0.02:
        prof += [(y, 0.033), (y + 0.003, 0.0365), (y + 0.02, 0.0365), (y + 0.023, 0.033)]
        keys += ["grip", "grip", "grip", "grip"]
        y += 0.024
    prof.append((GRIP_END, 0.035))
    keys.append("frame")
    lathe(bd, prof, 8, axis="Y", keys=keys, phase=math.pi / 8)
    # 首輪（ガンメタル）と、首輪の発光の輪
    lathe(bd, [(GRIP_END - 0.004, 0.044), (GRIP_END, 0.05), (COLLAR_END, 0.05), (COLLAR_END + 0.01, 0.043)], 8, axis="Y",
          keys=["gun", "gun", "gun"], phase=math.pi / 8)
    lathe(bd, [(GRIP_END + 0.02, 0.0505), (GRIP_END + 0.021, 0.053), (GRIP_END + 0.032, 0.053), (GRIP_END + 0.033, 0.0505)], 24, axis="Y",
          keys=["cyan", "cyan", "cyan"])
    for y in (GRIP_END + 0.01, COLLAR_END - 0.01):
        for a in range(4):
            ang = a * math.pi / 2 + math.pi / 4
            bolt_pos = (math.cos(ang) * 0.05, y, math.sin(ang) * 0.05)
            lathe(bd, [(0.0, 0.004), (0.004, 0.004), (0.006, 0.002)], 6, axis="X", center=bolt_pos, keys=["silver", "silver"])
    return bd


def energy_blade(width, thick, sides=12, rings=22):
    """暴走で伸びる光の刃の形（刃先から先へ伸びる、細く尖った断面のレンズ形）。UV の u は周り、v は根元 0 → 先 1"""
    bd = Builder()
    uv_layer = bd.bm.loops.layers.uv.new("UVMap")
    grid = []
    for r in range(rings + 1):
        t = r / rings
        y = TIP - EXT_BACK + (EXT_LEN + EXT_BACK) * t
        # 根元は結晶に差し込んで細く、少し先で一番太く、先へ向かって鋭く尖る
        h = width * (min(1.0, t / 0.12) ** 0.5) * ((1.0 - t) ** 0.85) + 0.0015
        ring = []
        for k in range(sides):
            a = 2 * math.pi * k / sides
            # レンズ形：刃の幅（Z）は広く、厚み（X）は薄い。刃の縁を少し尖らせる
            z = math.cos(a) * h
            x = math.sin(a) * h * thick * (0.6 + 0.4 * abs(math.sin(a)))
            ring.append(bd.bm.verts.new((x, y, z)))
        grid.append(ring)
    for r in range(rings):
        for k in range(sides):
            m = (k + 1) % sides
            f = bd.face([grid[r][k], grid[r][m], grid[r + 1][m], grid[r + 1][k]], "ext")
            for loop, (u, v) in zip(f.loops, [(k / sides, r / rings), ((k + 1) / sides, r / rings), ((k + 1) / sides, (r + 1) / rings), (k / sides, (r + 1) / rings)]):
                loop[uv_layer].uv = (u, v)
    bd.smooth = True
    return bd


# ---- 組み立て ----
def to_object(bd, name, origin, parent, rot_z=False, bevel=0.001):
    if not getattr(bd, "smooth", False):
        bmesh.ops.remove_doubles(bd.bm, verts=bd.bm.verts, dist=1e-6)
    bmesh.ops.recalc_face_normals(bd.bm, faces=bd.bm.faces)
    me = bpy.data.meshes.new(name)
    o = Vector(origin)
    bd.bm.transform(Matrix.Translation(-o))
    bd.bm.to_mesh(me)
    for k in bd.mats:
        me.materials.append(MAT[k])
    for p in me.polygons:
        p.use_smooth = getattr(bd, "smooth", False)
    ob = bpy.data.objects.new(name, me)
    scene.collection.objects.link(ob)
    ob.location = o
    if bevel > 0:
        bv = ob.modifiers.new("Bevel", "BEVEL")
        bv.width = bevel
        bv.segments = 1
        bv.limit_method = "ANGLE"
        bv.angle_limit = math.radians(35)
    ob.parent = parent
    ob.matrix_parent_inverse = parent.matrix_world.inverted()
    return ob


def empty(name, loc, parent=None, size=0.1):
    e = bpy.data.objects.new(name, None)
    e.empty_display_size = size
    scene.collection.objects.link(e)
    e.location = loc
    if parent is not None:
        e.parent = parent
        e.matrix_parent_inverse = parent.matrix_world.inverted()
    bpy.context.view_layer.update()
    return e


root = empty("PHOTON_TWINBLADE", (0, 0, 0), size=0.3)
empty("Grip_Point", (0, 0, 0), root, 0.08)
parts = []
for side, sgn in (("A", 1.0), ("B", -1.0)):
    # 後ろ（B）は前（A）を Z 軸（刃の上側）まわりに 180 度回した形：(x, y, z) → (-x, -y, z)
    rot = Matrix.Rotation(math.pi, 4, "Z") if sgn < 0 else Matrix.Identity(4)
    half = empty("Half_" + side, (0, 0, 0), root, 0.2)
    empty("Grip_Point_" + side, rot @ Vector((0, GRIP_POINT, 0)), half, 0.06)
    blade_root = empty("Blade_Root_" + side, rot @ Vector((0, BLADE_BASE, 0)), half, 0.15)
    hilt_root = empty("Hilt_Root_" + side, (0, 0, 0), half, 0.12)
    guard, core_y = build_guard()
    builders = [
        (build_blade_core(), "Blade_Core", BLADE_BASE, blade_root, 0.001),
        (build_blade_energy(), "Blade_Energy", BLADE_BASE, blade_root, 0.0),
        (build_blade_edge(), "Blade_Edge", BLADE_BASE, blade_root, 0.0),
        (guard, "Guard", core_y, hilt_root, 0.001),
        (build_core(core_y), "Energy_Core", core_y, hilt_root, 0.0),
        (build_handle(), "Handle", 0.0, hilt_root, 0.0),
    ]
    for bd, nm, oy, parent, bevel in builders:
        bd.bm.transform(rot)
        parts.append(to_object(bd, f"{nm}_{side}", rot @ Vector((0, oy, 0)), parent, bevel=bevel))
    # 暴走で伸びる光の刃：白く熱い芯と、外の光の殻。親の空（原点が刃先）をゲームが刃の向きに伸ばす
    ext_root = empty(f"Energy_Ext_{side}", rot @ Vector((0, TIP, 0)), half, 0.1)
    for nm, w, th in (("Ext_Core", 0.026, 0.45), ("Ext_Aura", 0.075, 0.6)):
        eb = energy_blade(w, th)
        eb.bm.transform(rot)
        parts.append(to_object(eb, f"{nm}_{side}", rot @ Vector((0, TIP, 0)), ext_root, bevel=0.0))

bpy.context.view_layer.update()
pts = [o.matrix_world @ v.co for o in parts if not o.name.startswith("Ext_") for v in o.data.vertices]
print("BOUNDS", [round(min(p[i] for p in pts), 3) for i in range(3)], [round(max(p[i] for p in pts), 3) for i in range(3)])
for o in parts:
    print("PART", o.name, len(o.data.polygons), o.parent.name, [m.name for m in o.data.materials])

bpy.ops.wm.save_as_mainfile(filepath=os.path.join(OUT, NAME + ".blend"))
bpy.ops.export_scene.fbx(filepath=os.path.join(OUT, NAME + ".fbx"), use_selection=False, apply_unit_scale=True,
                         apply_scale_options="FBX_SCALE_ALL", axis_forward="-Z", axis_up="Y", use_mesh_modifiers=True,
                         object_types={"EMPTY", "MESH"}, add_leaf_bones=False, path_mode="AUTO", bake_space_transform=False)
bpy.ops.export_scene.gltf(filepath=os.path.join(OUT, NAME + ".glb"), export_format="GLB", export_apply=True, export_yup=True)
print("BUILD_DONE")

if DO_RENDER:
    rdir = os.path.join(OUT, "renders")
    os.makedirs(rdir, exist_ok=True)
    world = bpy.data.worlds.new("w")
    world.use_nodes = True
    bg = next(n for n in world.node_tree.nodes if n.type == "BACKGROUND")
    bg.inputs[0].default_value = (0.015, 0.018, 0.03, 1)
    scene.world = world

    def area(name, loc, energy, color, size):
        ld = bpy.data.lights.new(name, "AREA")
        ld.energy, ld.color, ld.size = energy, color, size
        lo = bpy.data.objects.new(name, ld)
        lo.location = loc
        lo.rotation_euler = (Vector((0, 0, 0)) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()
        scene.collection.objects.link(lo)

    area("key", (3.0, -1.5, 3.0), 700, (1, 0.97, 0.94), 2.5)
    area("rim", (-3.0, 2.0, 1.5), 450, (0.5, 0.7, 1.0), 2.5)
    cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
    scene.collection.objects.link(cam)
    scene.camera = cam
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = 40
    scene.cycles.use_denoising = True
    scene.render.resolution_x, scene.render.resolution_y = 1400, 640
    scene.view_settings.view_transform = "AgX"
    exts = [o for o in parts if o.name.startswith("Ext_")]

    def shoot(name, loc, target, lens=50):
        cam.location = loc
        cam.data.lens = lens
        cam.rotation_euler = (Vector(target) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()
        scene.render.filepath = os.path.join(rdir, name + ".png")
        bpy.ops.render.render(write_still=True)
        print("SHOT", scene.render.filepath)

    for e in exts:
        e.hide_render = True
    shoot("twinblade_side", (4.2, 0.0, 0.4), (0, 0, 0), 42)
    shoot("twinblade_grip", (0.9, 0.25, 0.35), (0, 0.15, 0), 50)
    # 外れた姿：B を回して離し、光の刃を出す
    hb = bpy.data.objects["Half_B"]
    hb.location = (-0.35, -0.5, -0.1)
    hb.rotation_euler = (0, 0, math.radians(170))
    for e in exts:
        e.hide_render = False
    shoot("twinblade_split", (3.6, -0.6, 1.6), (-0.15, 0.4, 0), 40)
