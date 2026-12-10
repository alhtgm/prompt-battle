"""硬い面のモデルを Blender のスクリプトで組むための道具（PHOTON EDGE と同じ作り方）。
平面の輪郭（m）を面取りした板にする slab、帯 strip、回転体 lathe、棒 rod / rod3、ボルト bolt、材質 MAT。
座標：板の平面は (Y, Z)、厚みは X。import した時点でシーンを空にする。
"""
import math

import bmesh
import bpy
from mathutils import Matrix, Vector


def P(y, z):
    """板の平面上の点（m）"""
    return (y, z)


def px(v):
    return v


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
        me.transform(Matrix.Translation(-o))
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




def empty(name, loc, parent=None, size=0.1, kind="PLAIN_AXES", collection=None):
    e = bpy.data.objects.new(name, None)
    e.empty_display_type = kind
    e.empty_display_size = size
    e.location = loc
    (collection or scene.collection).objects.link(e)
    if parent:
        e.parent = parent
    return e




def rod3(bd, a, b, r, key, sides=8):
    """3D の 2 点を結ぶ棒"""
    a, b = Vector(a), Vector(b)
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


def transform_new(bd, before, matrix):
    """bd に足した頂点のうち、before 個目より後のものを matrix で動かす（部品を傾けて置くため）"""
    bd.bm.verts.ensure_lookup_table()
    for v in bd.bm.verts[before:]:
        v.co = matrix @ v.co


def attach(ob, parent):
    """親を付けても見た目の位置が変わらないように（先に view_layer.update() で matrix_world を最新にしておく）"""
    w = ob.matrix_world.copy()
    ob.parent = parent
    ob.matrix_parent_inverse = parent.matrix_world.inverted()
    ob.matrix_world = w
