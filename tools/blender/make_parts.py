# パーツの3Dモデル（フレーム・武器・スキル・ジェットパック）を Blender で作り、assets/models/parts/ に .glb で書き出す。
# 形は箱・円柱・回転体・凸包を部品ごとに組み、質感は多脚フレームの脚（青みの鋼と黄土色の板・暗い関節・真鍮の差し色、
# 継ぎ目・角のすり減り・すき間の汚れ・さび）に合わせた手続きの材質を、512px の画像（色・粗さと金属・凹凸）に焼き込む。
# 取り付け位置などの目印は、コードが読む名前で置く（docs/models.md の「今入っているモデル」）。
# 使い方（プロジェクト直下で）：blender -b --factory-startup --python tools/blender/make_parts.py -- [名前 ...] [--out DIR] [--fast]
#   名前を省くと全部作る。--fast は焼き込みのサンプル数を減らして早く試す。決まりは docs/models.md
import bpy
import bmesh
import math
import os
import sys
from mathutils import Matrix, Vector

HERE = os.path.dirname(os.path.abspath(__file__))
OUT_DIR = os.path.normpath(os.path.join(HERE, "..", "..", "assets", "models", "parts"))
TEX_SIZE = 512
BAKE_SAMPLES = 24


# ---- 座標 ----
# ゲームの座標（前 +x・上 +y・右 +z）で形を書き、Blender の座標（前 +x・左 +y・上 +z）へ直す

def B(p) -> Vector:
    return Vector((p[0], -p[2], p[1]))


def _rot(rot) -> Matrix:
    """rot は [("x"|"y"|"z", 度), ...]（ゲームの軸のまわり。並べた順に回す）"""
    m = Matrix.Identity(4)
    for axis, deg in rot or []:
        a = math.radians(deg)
        if axis == "x":
            r = Matrix.Rotation(a, 4, "X")
        elif axis == "y":
            r = Matrix.Rotation(a, 4, "Z")
        else:
            r = Matrix.Rotation(-a, 4, "Y")
        m = r @ m
    return m


def _rot_game(rot) -> Matrix:
    """_rot と同じ回し方を、ゲームの座標のまま点に使う行列"""
    m = Matrix.Identity(4)
    for axis, deg in rot or []:
        a = math.radians(deg)
        m = Matrix.Rotation(a, 4, {"x": "X", "y": "Y", "z": "Z"}[axis]) @ m
    return m


# 回転体・円柱の軸（作るときは Blender の Z）をゲームの軸へ向ける
_AXIS = {
    "y": Matrix.Identity(4),
    "-y": Matrix.Rotation(math.pi, 4, "X"),
    "x": Matrix.Rotation(math.pi / 2, 4, "Y"),
    "-x": Matrix.Rotation(-math.pi / 2, 4, "Y"),
    "z": Matrix.Rotation(math.pi / 2, 4, "X"),
    "-z": Matrix.Rotation(-math.pi / 2, 4, "X"),
}


def srgb(hexstr: str):
    h = hexstr.lstrip("#")
    c = [int(h[i:i + 2], 16) / 255.0 for i in (0, 2, 4)]
    return tuple(((v + 0.055) / 1.055) ** 2.4 if v > 0.04045 else v / 12.92 for v in c) + (1.0,)


# ---- 質感の種類 ----
# 多脚フレームの脚に合わせる：青みの鋼の板・黄土色の板・暗い関節・橙の差し色。どれもつやのある金属
# 板の色（区画ごとに少しずつ違う）・角のすり減った色・粗さ・金属らしさ・さびの量・継ぎ目の濃さ
FAMILIES = {
    "plate": {"patch": ["#8e96a0", "#7f8893", "#97999b", "#868d96"], "wear": "#d6dade",
              "rough": 0.36, "metal": 0.95, "rust": 0.25, "seam": 1.0},
    "tan": {"patch": ["#b8a48b", "#a8937a", "#c1ae95"], "wear": "#e4d8c6",
            "rough": 0.42, "metal": 0.8, "rust": 0.3, "seam": 1.0},
    "dark": {"patch": ["#3b3a3a", "#333436", "#423b35"], "wear": "#8f8d8a",
             "rough": 0.42, "metal": 0.9, "rust": 0.2, "seam": 0.7},
    "steel": {"patch": ["#a9adb2", "#9ea2a7"], "wear": "#e8eaec",
              "rough": 0.28, "metal": 1.0, "rust": 0.05, "seam": 0.3},
    "brass": {"patch": ["#d18f22", "#c47c1c", "#dca03a"], "wear": "#f2d088",
              "rough": 0.38, "metal": 0.85, "rust": 0.15, "seam": 0.4},
    "rubber": {"patch": ["#1d1c1b", "#262321", "#191817"], "wear": "#3f3a35",
               "rough": 0.85, "metal": 0.0, "rust": 0.0, "seam": 0.2},
    "glow": {"patch": ["#ff8a24"], "wear": "#ffd08a", "rough": 0.3, "metal": 0.0, "rust": 0.0, "seam": 0.0},
}
GLOW_COLOR = srgb("#ff7a1a")
GLOW_STRENGTH = 3.0


# ---- 形を組む係 ----

class Model:
    """1つのモデル。部品を群（1つのノードになる）ごとの bmesh に足していき、最後にオブジェクトにする"""

    def __init__(self, name: str, kind: str, meters: float):
        self.name = name
        self.kind = kind
        # モデルの1単位がゲームで何 m くらいに映るか（模様の細かさをそろえる）
        self.unit = meters
        self.mats = []
        self.groups = {}
        self.group_info = {}
        self.marks = []
        # group を省いた部品を入れる群（part で切り替える）
        self.cur = "main"

    # 部品の群を切り替える：これから group を省いて足す形は name の群に入る。爆発でばらける単位になる。
    # parent は親の群か目印の名前（親と一緒に動く。多脚の胴体の部品は "body" の子にする）
    def part(self, name: str, parent=None, origin=None):
        self.group(name, origin=origin, parent=parent)
        self.cur = name
        return name

    # 群：name の bmesh。origin はノードの位置（ゲームの座標。省くと形の真ん中）、parent は親の目印か群の名前
    def group(self, name: str, origin=None, parent=None):
        if name not in self.groups:
            self.groups[name] = bmesh.new()
            self.group_info[name] = {"origin": origin, "parent": parent}
        return name

    def _mat(self, fam: str) -> int:
        if fam not in self.mats:
            self.mats.append(fam)
        return self.mats.index(fam)

    def _merge(self, bm, group: str):
        if group == "main":
            group = self.cur
        me = bpy.data.meshes.new("tmp")
        bm.to_mesh(me)
        bm.free()
        self.group(group)
        self.groups[group].from_mesh(me)
        bpy.data.meshes.remove(me)

    def _add(self, bm, fam: str, group: str, bevel: float = 0.0, segs: int = 1, sharp: float = 35.0):
        if bevel > 0.0:
            edges = [e for e in bm.edges if len(e.link_faces) == 2 and e.calc_face_angle(0.0) > math.radians(40)]
            if edges:
                bmesh.ops.bevel(bm, geom=edges, offset=bevel, offset_type="OFFSET", segments=segs, profile=0.5,
                                affect="EDGES", clamp_overlap=True)
        idx = self._mat(fam)
        for f in bm.faces:
            f.material_index = idx
            f.smooth = True
        lim = math.radians(sharp)
        for e in bm.edges:
            e.smooth = not (len(e.link_faces) != 2 or e.calc_face_angle(0.0) > lim)
        self._merge(bm, group)

    @staticmethod
    def _place(bm, at, rot=None, axis="y"):
        m = Matrix.Translation(B(at)) @ _rot(rot) @ _AXIS[axis]
        bmesh.ops.transform(bm, matrix=m, verts=bm.verts)

    # 箱：size は (前後, 高さ, 左右)
    def box(self, size, at, fam="plate", bevel=0.03, rot=None, group="main", taper=None, segs=1):
        bm = bmesh.new()
        bmesh.ops.create_cube(bm, size=1.0)
        bmesh.ops.scale(bm, vec=Vector((size[0], size[2], size[1])), verts=bm.verts)
        if taper:
            # taper=(前の高さの倍率, 前の幅の倍率)：前（+x）の面を縮める
            for v in bm.verts:
                if v.co.x > 0:
                    v.co.z *= taper[0]
                    v.co.y *= taper[1]
        self._place(bm, at, rot)
        self._add(bm, fam, group, bevel, segs)

    @staticmethod
    def _lathe_bm(profile, segs, closed):
        bm = bmesh.new()
        rings = []
        for r, h in profile:
            if r <= 1e-6:
                rings.append([bm.verts.new((0.0, 0.0, h))])
            else:
                rings.append([bm.verts.new((r * math.cos(2 * math.pi * i / segs), r * math.sin(2 * math.pi * i / segs), h))
                              for i in range(segs)])
        pairs = list(zip(rings, rings[1:]))
        if closed:
            pairs.append((rings[-1], rings[0]))
        for a, b in pairs:
            if len(a) == 1 and len(b) == 1:
                continue
            for i in range(segs):
                j = (i + 1) % segs
                if len(a) == 1:
                    bm.faces.new((a[0], b[i], b[j]))
                elif len(b) == 1:
                    bm.faces.new((a[i], a[j], b[0]))
                else:
                    bm.faces.new((a[i], a[j], b[j], b[i]))
        if not closed:
            if len(rings[0]) > 1:
                bm.faces.new(list(reversed(rings[0])))
            if len(rings[-1]) > 1:
                bm.faces.new(rings[-1])
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        return bm

    # 回転体：profile は [(半径, 軸に沿った位置), ...]。axis はゲームの軸（"x" "-y" など）
    def lathe(self, profile, at, axis="y", fam="plate", segs=12, rot=None, group="main", closed=False, bevel=0.0,
              sharp=35.0, scale=None):
        bm = self._lathe_bm(profile, segs, closed)
        if scale:
            bmesh.ops.scale(bm, vec=Vector(scale), verts=bm.verts)
        self._place(bm, at, rot, axis)
        self._add(bm, fam, group, bevel, sharp=sharp)

    def cyl(self, r, h, at, axis="y", fam="plate", segs=12, r2=None, group="main", rot=None, bevel=0.0):
        self.lathe([(r, -h / 2), (r if r2 is None else r2, h / 2)], at, axis, fam, segs, rot, group, bevel=bevel)

    def cone(self, r, h, at, axis="y", fam="plate", segs=12, group="main", rot=None):
        self.lathe([(r, -h / 2), (0.0, h / 2)], at, axis, fam, segs, rot, group)

    # 球（scale でつぶす：(前後, 高さ, 左右)）
    def sphere(self, r, at, fam="plate", segs=12, rings=6, scale=(1, 1, 1), group="main", rot=None):
        prof = [(r * math.sin(math.pi * k / rings), -r * math.cos(math.pi * k / rings)) for k in range(rings + 1)]
        self.lathe(prof, at, "y", fam, segs, rot, group, sharp=80.0, scale=(scale[0], scale[2], scale[1]))

    def torus(self, R, r, at, axis="y", fam="dark", segs=16, segs2=6, group="main", rot=None):
        prof = [(R + r * math.cos(2 * math.pi * k / segs2), r * math.sin(2 * math.pi * k / segs2)) for k in range(segs2)]
        self.lathe(prof, at, axis, fam, segs, rot, group, closed=True, sharp=80.0)

    # 凸包：points はゲームの座標の点。囲む一番小さい凸な形にする（くさび・刃・装甲板）
    def hull(self, points, fam="plate", bevel=0.03, group="main", segs=1):
        bm = bmesh.new()
        vs = [bm.verts.new(B(p)) for p in points]
        res = bmesh.ops.convex_hull(bm, input=vs, use_existing_faces=False)
        drop = [g for g in res["geom_interior"] + res["geom_unused"] if isinstance(g, bmesh.types.BMVert)]
        if drop:
            bmesh.ops.delete(bm, geom=drop, context="VERTS")
        bmesh.ops.dissolve_limit(bm, angle_limit=math.radians(1.0), verts=bm.verts, edges=bm.edges)
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        self._add(bm, fam, group, bevel, segs)

    # 板を押し出した形：outline は (前後, 高さ) の点（ゲームの x, y。凸でなくてよい）。厚み depth を z に取る
    def slab(self, outline, depth, at, fam="plate", bevel=0.02, rot=None, group="main"):
        n = len(outline)
        bm = bmesh.new()
        vs = [bm.verts.new(B((x, y, -depth / 2))) for x, y in outline] + \
             [bm.verts.new(B((x, y, depth / 2))) for x, y in outline]
        bm.faces.new(vs[:n])
        bm.faces.new(list(reversed(vs[n:])))
        for i in range(n):
            j = (i + 1) % n
            bm.faces.new((vs[i], vs[j], vs[n + j], vs[n + i]))
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        bmesh.ops.triangulate(bm, faces=[f for f in bm.faces if len(f.verts) > 4])
        self._place(bm, at, rot)
        self._add(bm, fam, group, bevel)

    # 管：points をつなぐ円柱（つなぎ目に小さな球）
    def tube(self, points, r, fam="dark", segs=8, group="main", joints=True):
        for a, b in zip(points, points[1:]):
            a, b = Vector(a), Vector(b)
            d = b - a
            if d.length < 1e-5:
                continue
            bm = bmesh.new()
            bmesh.ops.create_cone(bm, cap_ends=True, cap_tris=False, segments=segs, radius1=r, radius2=r, depth=d.length)
            q = Vector((0, 0, 1)).rotation_difference(B(d).normalized())
            m = Matrix.Translation(B((a + b) / 2)) @ q.to_matrix().to_4x4()
            bmesh.ops.transform(bm, matrix=m, verts=bm.verts)
            self._add(bm, fam, group)
        if joints:
            for p in points[1:-1]:
                self.sphere(r * 1.15, p, fam, segs=segs, rings=4, group=group)

    # 鋲：a から b へ n 個、向き normal（"y" "z" "-x" など）に頭を出す
    def rivets(self, a, b, n, normal="y", r=0.035, fam="brass", group="main"):
        for k in range(n):
            t = k / max(1, n - 1)
            p = [a[i] + (b[i] - a[i]) * t for i in range(3)]
            self.lathe([(r, 0.0), (r * 0.75, r * 0.45), (0.0, r * 0.6)], p, normal, fam, 6, None, group)

    # ライト：暗い縁と光るレンズ。facing はレンズの向き
    def lamp(self, at, r=0.12, facing="x", group="main"):
        self.lathe([(r * 1.3, -0.06), (r * 1.3, 0.02), (r * 1.05, 0.04), (r * 1.05, 0.0)], at, facing, "dark", 12,
                   None, group)
        self.lathe([(r, -0.02), (r * 0.9, 0.05), (0.0, 0.07)], at, facing, "glow", 12, None, group)

    # 通気口：板の上に細い溝を並べる。size は (前後, 高さ, 左右)、溝は前後方向に count 本
    def vents(self, size, at, count=4, fam="dark", group="main", rot=None):
        self.box(size, at, fam, bevel=0.01, rot=rot, group=group)
        for k in range(count):
            z = (k + 0.5) / count - 0.5
            self.box((size[0] * 0.85, size[1] * 0.6, size[2] / count * 0.35),
                     (at[0], at[1] + size[1] * 0.35, at[2] + z * size[2]), "rubber", bevel=0.0, rot=rot, group=group)

    # 鋲で留めた板：size の箱の、normal（"y" "-z" など）の向きの面の四隅に鋲を打つ
    def bolted(self, size, at, normal="y", fam="tan", inset=0.06, r=0.03, group="main", rot=None):
        self.box(size, at, fam, 0.015, rot=rot, group=group)
        axis = {"x": 0, "y": 1, "z": 2}[normal[-1]]
        sign = -1.0 if normal.startswith("-") else 1.0
        o1, o2 = [i for i in range(3) if i != axis]
        m = Matrix.Translation(Vector(at)) @ _rot_game(rot) @ Matrix.Translation(-Vector(at))
        for a in (-1, 1):
            for b in (-1, 1):
                p = list(at)
                p[axis] = at[axis] + sign * size[axis] / 2
                p[o1] = at[o1] + a * (size[o1] / 2 - inset)
                p[o2] = at[o2] + b * (size[o2] / 2 - inset)
                q = m @ Vector(p)
                self.lathe([(r, 0.0), (r * 0.75, r * 0.45), (0.0, r * 0.6)], tuple(q), normal, "brass", 6, rot, group)

    # 帯の板：a から b（ゲームの座標。xy 平面の中）へ伸びる厚さ thick・幅 width の板
    def strip(self, a, b, thick, width, fam="rubber", group="main"):
        d = (b[0] - a[0], b[1] - a[1])
        ang = math.degrees(math.atan2(d[1], d[0]))
        mid = ((a[0] + b[0]) / 2, (a[1] + b[1]) / 2, (a[2] + b[2]) / 2)
        self.box((math.hypot(*d), thick, width), mid, fam, 0.0, rot=[("z", ang)], group=group)

    def mark(self, name, at, rot=None):
        self.marks.append((name, at, rot))


# ---- 質感の材質（焼き込み用） ----

def _bake_material(fam: str, unit: float):
    f = FAMILIES[fam]
    mat = bpy.data.materials.new("bake_" + fam)
    mat.use_nodes = True
    nt = mat.node_tree
    nodes, links = nt.nodes, nt.links
    nodes.clear()
    out = nodes.new("ShaderNodeOutputMaterial")
    bsdf = nodes.new("ShaderNodeBsdfPrincipled")
    links.new(bsdf.outputs[0], out.inputs["Surface"])
    if fam == "glow":
        bsdf.inputs["Base Color"].default_value = GLOW_COLOR
        bsdf.inputs["Roughness"].default_value = f["rough"]
        bsdf.inputs["Metallic"].default_value = 0.0
        metal = nodes.new("ShaderNodeValue")
        metal.outputs[0].default_value = 0.0
        metal.name = "METAL"
        return mat
    u = max(unit, 1e-3)
    density = 2.5 * u  # ゲームの 1m あたり2〜3枚の板（モデルの1単位は unit m）
    tc = nodes.new("ShaderNodeTexCoord")
    mp = nodes.new("ShaderNodeMapping")
    mp.inputs["Scale"].default_value = (density, density, density)
    links.new(tc.outputs["Object"], mp.inputs["Vector"])
    # 継ぎはぎ：ボロノイの区画ごとに色を選ぶ
    vor = nodes.new("ShaderNodeTexVoronoi")
    vor.inputs["Scale"].default_value = 1.6
    vor.inputs["Randomness"].default_value = 0.85
    links.new(mp.outputs[0], vor.inputs["Vector"])
    sep = nodes.new("ShaderNodeSeparateColor")
    links.new(vor.outputs["Color"], sep.inputs[0])
    ramp = nodes.new("ShaderNodeValToRGB")
    ramp.color_ramp.interpolation = "CONSTANT"
    pal = f["patch"]
    els = ramp.color_ramp.elements
    els[0].position = 0.0
    els[0].color = srgb(pal[0])
    els[1].position = 1.0 / len(pal) if len(pal) > 1 else 1.0
    els[1].color = srgb(pal[1 % len(pal)])
    for k in range(2, len(pal)):
        e = els.new(k / len(pal))
        e.color = srgb(pal[k])
    links.new(sep.outputs[0], ramp.inputs[0])
    # 板の継ぎ目（区画の境目からの距離）
    edge = nodes.new("ShaderNodeTexVoronoi")
    edge.feature = "DISTANCE_TO_EDGE"
    edge.inputs["Scale"].default_value = 1.6
    edge.inputs["Randomness"].default_value = 0.85
    links.new(mp.outputs[0], edge.inputs["Vector"])
    seam = nodes.new("ShaderNodeMapRange")
    seam.inputs["From Min"].default_value = 0.0
    seam.inputs["From Max"].default_value = 0.02
    links.new(edge.outputs["Distance"], seam.inputs["Value"])  # 継ぎ目で 0、板の上で 1
    # 色むら
    noise = nodes.new("ShaderNodeTexNoise")
    noise.inputs["Scale"].default_value = 3.0
    noise.inputs["Detail"].default_value = 8.0
    noise.inputs["Roughness"].default_value = 0.6
    links.new(mp.outputs[0], noise.inputs["Vector"])
    # さびの斑点
    rn = nodes.new("ShaderNodeTexNoise")
    rn.inputs["Scale"].default_value = 4.0
    rn.inputs["Detail"].default_value = 8.0
    links.new(mp.outputs[0], rn.inputs["Vector"])
    rust = nodes.new("ShaderNodeMapRange")
    rust.inputs["From Min"].default_value = 0.64 - 0.08 * f["rust"]
    rust.inputs["From Max"].default_value = 0.72 - 0.08 * f["rust"]
    rust.inputs["To Max"].default_value = f["rust"]
    links.new(rn.outputs["Fac"], rust.inputs["Value"])
    # 角のすり減り：丸めた法線と面の法線の差（ゲームで 1.5cm くらいの丸み）
    bev = nodes.new("ShaderNodeBevel")
    bev.inputs["Radius"].default_value = 0.015 / u
    bev.samples = 8
    geo = nodes.new("ShaderNodeNewGeometry")
    dot = nodes.new("ShaderNodeVectorMath")
    dot.operation = "DOT_PRODUCT"
    links.new(bev.outputs[0], dot.inputs[0])
    links.new(geo.outputs["Normal"], dot.inputs[1])
    wear = nodes.new("ShaderNodeMapRange")
    wear.inputs["From Min"].default_value = 0.985
    wear.inputs["From Max"].default_value = 0.88
    links.new(dot.outputs["Value"], wear.inputs["Value"])
    wn = nodes.new("ShaderNodeTexNoise")  # すり減りを途切れさせる
    wn.inputs["Scale"].default_value = 9.0
    links.new(mp.outputs[0], wn.inputs["Vector"])
    wgate = nodes.new("ShaderNodeMapRange")
    wgate.inputs["From Min"].default_value = 0.35
    wgate.inputs["From Max"].default_value = 0.6
    links.new(wn.outputs["Fac"], wgate.inputs["Value"])
    wmul = nodes.new("ShaderNodeMath")
    wmul.operation = "MULTIPLY"
    links.new(wear.outputs[0], wmul.inputs[0])
    links.new(wgate.outputs[0], wmul.inputs[1])
    # すき間の汚れ（ゲームで 10cm くらいの奥まり）
    ao = nodes.new("ShaderNodeAmbientOcclusion")
    ao.samples = 12
    ao.inputs["Distance"].default_value = 0.1 / u
    grime = nodes.new("ShaderNodeMapRange")
    grime.inputs["To Min"].default_value = 0.2
    grime.inputs["To Max"].default_value = 1.0
    links.new(ao.outputs["AO"], grime.inputs["Value"])

    def mix(a_sock, b, fac_sock=None, blend="MIX", fac_value=1.0):
        m = nodes.new("ShaderNodeMix")
        m.data_type = "RGBA"
        m.blend_type = blend
        if fac_sock is not None:
            links.new(fac_sock, m.inputs["Factor"])
        else:
            m.inputs["Factor"].default_value = fac_value
        links.new(a_sock, m.inputs["A"])
        if isinstance(b, tuple):
            m.inputs["B"].default_value = b
        else:
            links.new(b, m.inputs["B"])
        return m.outputs["Result"]

    # 色：継ぎはぎ → 色むら → 継ぎ目を暗く → さび → 角のすり減り → すき間の汚れ
    vary = nodes.new("ShaderNodeMapRange")
    vary.inputs["To Min"].default_value = 0.85
    vary.inputs["To Max"].default_value = 1.1
    links.new(noise.outputs["Fac"], vary.inputs["Value"])
    c = mix(ramp.outputs["Color"], vary.outputs[0], blend="MULTIPLY")
    seam_f = nodes.new("ShaderNodeMath")
    seam_f.operation = "MULTIPLY_ADD"
    seam_f.inputs[1].default_value = -0.7 * f["seam"]
    seam_f.inputs[2].default_value = 0.7 * f["seam"]
    links.new(seam.outputs[0], seam_f.inputs[0])  # 継ぎ目で 0.7、板の上で 0
    c = mix(c, srgb("#1a1511"), seam_f.outputs[0])
    c = mix(c, srgb("#6b3416"), rust.outputs[0])
    c = mix(c, srgb(f["wear"]), wmul.outputs[0])
    c = mix(c, grime.outputs[0], blend="MULTIPLY")
    links.new(c, bsdf.inputs["Base Color"])
    # 粗さ：基本 + 色むら + さびで粗く、すり減った角はなめらか
    r1 = nodes.new("ShaderNodeMapRange")
    r1.inputs["To Min"].default_value = f["rough"] - 0.1
    r1.inputs["To Max"].default_value = f["rough"] + 0.1
    links.new(noise.outputs["Fac"], r1.inputs["Value"])
    r2 = nodes.new("ShaderNodeMath")
    r2.operation = "MULTIPLY_ADD"
    r2.inputs[1].default_value = 0.8
    links.new(rust.outputs[0], r2.inputs[0])
    links.new(r1.outputs[0], r2.inputs[2])
    r3 = nodes.new("ShaderNodeMath")
    r3.operation = "MULTIPLY_ADD"
    r3.inputs[1].default_value = -0.2
    r3.use_clamp = True
    links.new(wmul.outputs[0], r3.inputs[0])
    links.new(r2.outputs[0], r3.inputs[2])
    links.new(r3.outputs[0], bsdf.inputs["Roughness"])
    # 金属：さびたところは金属らしさが落ちる
    m1 = nodes.new("ShaderNodeMath")
    m1.operation = "MULTIPLY_ADD"
    m1.inputs[1].default_value = -f["metal"] * 1.2
    m1.inputs[2].default_value = f["metal"]
    m1.use_clamp = True
    m1.name = "METAL"
    links.new(rust.outputs[0], m1.inputs[0])
    links.new(m1.outputs[0], bsdf.inputs["Metallic"])
    # 凹凸：継ぎ目のくぼみ + 細かい傷
    scratch = nodes.new("ShaderNodeTexNoise")
    scratch.inputs["Scale"].default_value = 25.0
    scratch.inputs["Detail"].default_value = 4.0
    links.new(mp.outputs[0], scratch.inputs["Vector"])
    h = nodes.new("ShaderNodeMath")
    h.operation = "MULTIPLY_ADD"
    h.inputs[1].default_value = 0.15
    links.new(scratch.outputs["Fac"], h.inputs[0])
    links.new(seam.outputs[0], h.inputs[2])
    bump = nodes.new("ShaderNodeBump")
    bump.inputs["Strength"].default_value = 0.6 * max(f["seam"], 0.3)
    bump.inputs["Distance"].default_value = 0.01 / u
    links.new(h.outputs[0], bump.inputs["Height"])
    links.new(bump.outputs[0], bsdf.inputs["Normal"])
    return mat


def _final_material(name: str, images):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    nt = mat.node_tree
    nodes, links = nt.nodes, nt.links
    bsdf = next(n for n in nodes if n.type == "BSDF_PRINCIPLED")
    if name.endswith("glow"):
        bsdf.inputs["Base Color"].default_value = GLOW_COLOR
        bsdf.inputs["Emission Color"].default_value = GLOW_COLOR
        bsdf.inputs["Emission Strength"].default_value = GLOW_STRENGTH
        bsdf.inputs["Roughness"].default_value = 0.4
        return mat
    alb = nodes.new("ShaderNodeTexImage")
    alb.image = images["albedo"]
    alb.interpolation = "Closest"
    links.new(alb.outputs["Color"], bsdf.inputs["Base Color"])
    orm = nodes.new("ShaderNodeTexImage")
    orm.image = images["orm"]
    orm.interpolation = "Closest"
    sep = nodes.new("ShaderNodeSeparateColor")
    links.new(orm.outputs["Color"], sep.inputs[0])
    links.new(sep.outputs["Green"], bsdf.inputs["Roughness"])
    links.new(sep.outputs["Blue"], bsdf.inputs["Metallic"])
    nor = nodes.new("ShaderNodeTexImage")
    nor.image = images["normal"]
    nor.interpolation = "Closest"
    nmap = nodes.new("ShaderNodeNormalMap")
    links.new(nor.outputs["Color"], nmap.inputs["Color"])
    links.new(nmap.outputs["Normal"], bsdf.inputs["Normal"])
    return mat


# ---- オブジェクトにする・広げる・焼く・書き出す ----

def _build_objects(model: Model):
    coll = bpy.context.scene.collection
    empties = {}
    for name, at, rot in model.marks:
        e = bpy.data.objects.new(name, None)
        e.empty_display_type = "PLAIN_AXES"
        e.empty_display_size = 0.2
        e.matrix_world = Matrix.Translation(B(at)) @ _rot(rot)
        coll.objects.link(e)
        empties[name] = e
    bake_mats = [_bake_material(f, model.unit) for f in model.mats]
    objs = []
    placed = {}  # 名前 → (オブジェクト, 世界の位置)
    for name, e in empties.items():
        placed[name] = (e, e.matrix_world.translation.copy())
    for gname, bm in model.groups.items():
        info = model.group_info[gname]
        if len(bm.verts) == 0:
            bm.free()
            continue
        if info["origin"] is not None:
            origin = B(info["origin"])
        else:
            lo = Vector((min(v.co.x for v in bm.verts), min(v.co.y for v in bm.verts), min(v.co.z for v in bm.verts)))
            hi = Vector((max(v.co.x for v in bm.verts), max(v.co.y for v in bm.verts), max(v.co.z for v in bm.verts)))
            origin = (lo + hi) / 2
        bmesh.ops.translate(bm, vec=-origin, verts=bm.verts)
        me = bpy.data.meshes.new(gname)
        bm.to_mesh(me)
        bm.free()
        for mt in bake_mats:
            me.materials.append(mt)
        ob = bpy.data.objects.new(gname, me)
        coll.objects.link(ob)
        parent = placed.get(info["parent"]) if info["parent"] else None
        if parent is not None:
            ob.parent = parent[0]
            ob.matrix_parent_inverse = Matrix.Identity(4)
            ob.location = origin - parent[1]
        else:
            ob.location = origin
        placed[gname] = (ob, origin.copy())
        objs.append(ob)
    bpy.context.view_layer.update()
    return objs, bake_mats


def _unwrap(objs):
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(60), island_margin=0.012, area_weight=0.0,
                             correct_aspect=True, scale_to_bounds=False)
    bpy.ops.uv.pack_islands(margin=0.008, rotate=True)
    bpy.ops.object.mode_set(mode="OBJECT")


def _new_image(name: str, color_data: bool):
    img = bpy.data.images.new(name, TEX_SIZE, TEX_SIZE, alpha=False)
    img.colorspace_settings.name = "sRGB" if color_data else "Non-Color"
    return img


def _bake(objs, bake_mats, name: str):
    import numpy as np
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    sc.cycles.device = "CPU"
    sc.cycles.samples = BAKE_SAMPLES
    sc.render.bake.margin = 6
    imgs = {"albedo": _new_image(name, True), "rough": _new_image(name + "_rough", False),
            "metal": _new_image(name + "_metal", False), "normal": _new_image(name + "_normal", False)}
    holders = []
    for mt in bake_mats:
        n = mt.node_tree.nodes.new("ShaderNodeTexImage")
        n.name = "BAKE_TARGET"
        mt.node_tree.nodes.active = n
        holders.append(n)
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]

    def run(key, btype, **kw):
        for n in holders:
            n.image = imgs[key]
        bpy.ops.object.bake(type=btype, margin=6, use_clear=True, **kw)

    def run_emit(key, pick):
        # 色や金属らしさを光として出して焼く（拡散色の焼き込みは金属で黒くなるため）
        saved = []
        for mt in bake_mats:
            nt = mt.node_tree
            out = next(n for n in nt.nodes if n.type == "OUTPUT_MATERIAL")
            bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
            em = nt.nodes.new("ShaderNodeEmission")
            src = pick(nt, bsdf)
            if isinstance(src, bpy.types.NodeSocket):
                nt.links.new(src, em.inputs["Color"])
            else:
                em.inputs["Color"].default_value = src
            saved.append((nt, out, out.inputs["Surface"].links[0].from_socket, em))
            nt.links.new(em.outputs[0], out.inputs["Surface"])
        run(key, "EMIT")
        for nt, out, sock, em in saved:
            nt.links.new(sock, out.inputs["Surface"])
            nt.nodes.remove(em)

    def pick_color(nt, bsdf):
        s = bsdf.inputs["Base Color"]
        return s.links[0].from_socket if s.links else tuple(s.default_value)

    def pick_metal(nt, bsdf):
        src = nt.nodes.get("METAL")
        return src.outputs[0] if src is not None else (0.0, 0.0, 0.0, 1.0)

    run_emit("albedo", pick_color)
    run_emit("metal", pick_metal)
    run("rough", "ROUGHNESS")
    run("normal", "NORMAL", normal_space="TANGENT")
    # 粗さ（G）と金属（B）を1枚にまとめる（glTF の決まり）
    px = TEX_SIZE * TEX_SIZE
    rough = np.empty(px * 4, dtype=np.float32)
    metal = np.empty(px * 4, dtype=np.float32)
    imgs["rough"].pixels.foreach_get(rough)
    imgs["metal"].pixels.foreach_get(metal)
    orm = np.ones(px * 4, dtype=np.float32)
    orm[1::4] = rough[0::4]
    orm[2::4] = metal[0::4]
    imgs["orm"] = _new_image(name + "_orm", False)
    imgs["orm"].pixels.foreach_set(orm)
    # 色の画像は sRGB のまま書き出すと色の設定（ICC）が付き、Godot が JPEG を読めない。
    # 同じ値を Non-Color の画像へ写して、それを書き出す（作った画像の設定を変えると焼いた中身が消えるため）
    color = np.empty(px * 4, dtype=np.float32)
    imgs["albedo"].pixels.foreach_get(color)
    imgs["albedo"].name = name + "_baked"
    imgs["albedo"] = _new_image(name, False)
    imgs["albedo"].pixels.foreach_set(color)
    for k in ("albedo", "orm", "normal"):
        imgs[k].pack()
    return imgs


def _finish(objs, model: Model, imgs):
    # 材質は2つだけにする：焼いた画像の金属と、光る部分
    metal = _final_material(model.name + "_metal", imgs)
    glow = _final_material(model.name + "_glow", imgs) if "glow" in model.mats else None
    gi = model.mats.index("glow") if glow is not None else -1
    for o in objs:
        me = o.data
        lit = False
        for p in me.polygons:
            if p.material_index == gi:
                p.material_index = 1
                lit = True
            else:
                p.material_index = 0
        me.materials.clear()
        me.materials.append(metal)
        if lit:
            me.materials.append(glow)


def _export(path: str):
    bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", export_yup=True, export_apply=True,
                              export_image_format="JPEG", export_jpeg_quality=90, export_materials="EXPORT",
                              export_cameras=False, export_lights=False, export_extras=False, export_animations=False)


def make(name: str, out_dir: str):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.context.scene.view_settings.view_transform = "Standard"  # 画像を書き出すときに色を変えない
    kind, meters, builder = MODELS[name]
    model = Model(name, kind, meters)
    builder(model)
    objs, bake_mats = _build_objects(model)
    _unwrap(objs)
    imgs = _bake(objs, bake_mats, name)
    _finish(objs, model, imgs)
    path = os.path.join(out_dir, name + ".glb")
    _export(path)
    faces = sum(len(o.data.polygons) for o in objs)
    print("作った：%s（面 %d・ノード %d）" % (path, faces, len(objs)))


# ---- フレーム ----

def _wheel(m: Model, idx: int, at, r, w, tread=True, spokes=5, hub="dark"):
    """車輪：目印 wheel_N の子に、タイヤ・ホイール・ボルトを置く（目印の z 軸のまわりを回る）。
    子の名前は wheel で始めない（view/arena/motion_fx_view.gd が wheel で始まる節をすべて回すため）"""
    mark = "wheel_%d" % idx
    m.mark(mark, at)
    g = m.group("tire_%d" % idx, origin=at, parent=mark)
    side = 1.0 if at[2] > 0 else -1.0
    m.lathe([(r * 0.62, -w / 2), (r * 0.92, -w / 2), (r, -w * 0.3), (r, w * 0.3), (r * 0.92, w / 2), (r * 0.62, w / 2)],
            at, "z", "rubber", 16, None, g, closed=True, sharp=50.0)
    m.cyl(r * 0.66, w * 0.8, at, "z", hub, 12, group=g)
    m.cyl(r * 0.3, w * 0.25, (at[0], at[1], at[2] + side * w * 0.45), "z", "brass", 8, group=g)
    for k in range(spokes):
        a = 2 * math.pi * k / spokes
        p = (at[0] + math.cos(a) * r * 0.46, at[1] + math.sin(a) * r * 0.46, at[2] + side * w * 0.42)
        m.cyl(r * 0.07, w * 0.1, p, "z", "steel", 6, group=g)
    if tread:
        for k in range(10):
            a = 2 * math.pi * k / 10
            p = (at[0] + math.cos(a) * r * 0.98, at[1] + math.sin(a) * r * 0.98, at[2])
            m.box((r * 0.12, r * 0.08, w * 0.9), p, "rubber", 0.0, rot=[("z", math.degrees(a))], group=g)


def _band(m: Model, pts, z, width, thick=0.08, rib=0.17):
    """履帯の帯：pts は (x, y) の折れ線（左回りに並べ、閉じる）。辺ごとに板を置き、外側に山を並べる"""
    n = len(pts)
    for i in range(n):
        a, b = pts[i], pts[(i + 1) % n]
        dx, dy = b[0] - a[0], b[1] - a[1]
        length = math.hypot(dx, dy)
        ang = math.degrees(math.atan2(dy, dx))
        m.strip((a[0], a[1], z), (b[0], b[1], z), thick, width, "rubber")
        nx, ny = dy / length, -dx / length
        for k in range(max(1, int(length / rib))):
            t = (k + 0.5) / max(1, int(length / rib))
            p = (a[0] + dx * t + nx * thick * 0.5, a[1] + dy * t + ny * thick * 0.5, z)
            m.box((0.05, 0.035, width * 0.96), p, "dark", 0.0, rot=[("z", ang)])


def build_frame_light(m: Model):
    # 軽量フレーム：低く細長い骨組みのバギー。前へとがった鼻、むき出しの管の枠、後ろに機関と排気管
    for idx, x, z in ((2, -0.8, -0.75), (3, -0.8, 0.75), (4, 0.8, -0.75), (5, 0.8, 0.75)):
        _wheel(m, idx, (x, 0.32, z), 0.32, 0.24)
    m.part("hull")
    # 胴：前へ細くなる低い船形
    m.hull([(-1.35, 0.22, -0.42), (-1.35, 0.22, 0.42), (-1.35, 0.62, -0.42), (-1.35, 0.62, 0.42),
            (1.15, 0.24, -0.36), (1.15, 0.24, 0.36), (1.15, 0.58, -0.34), (1.15, 0.58, 0.34),
            (1.68, 0.3, -0.14), (1.68, 0.3, 0.14), (1.62, 0.46, -0.12), (1.62, 0.46, 0.12)], "plate", 0.04, segs=2)
    m.part("cockpit")
    # 上の装甲板と操縦席のふくらみ
    m.hull([(-0.5, 0.6, -0.3), (-0.5, 0.6, 0.3), (0.7, 0.58, -0.28), (0.7, 0.58, 0.28),
            (-0.3, 0.92, -0.2), (-0.3, 0.92, 0.2), (0.25, 0.88, -0.18), (0.25, 0.88, 0.18)], "tan", 0.03, segs=2)
    m.box((0.36, 0.07, 0.34), (0.05, 0.93, 0), "dark", 0.01)
    m.box((0.3, 0.03, 0.26), (0.05, 0.97, 0), "glow", 0.0)  # 操縦席ののぞき窓
    m.part("cage")
    # 管の枠（転がっても守る）
    for sz in (-1, 1):
        m.tube([(-1.1, 0.62, sz * 0.4), (-0.6, 1.12, sz * 0.32), (0.4, 1.1, sz * 0.32), (0.95, 0.6, sz * 0.36)],
               0.045, "dark")
        # 車輪の腕と緩衝器
        for x in (-0.8, 0.8):
            m.part("arm_%d_%d" % (x > 0, sz > 0))
            m.box((0.18, 0.1, 0.4), (x, 0.34, sz * 0.5), "dark", 0.02)
            m.tube([(x + 0.12, 0.62, sz * 0.4), (x + 0.04, 0.36, sz * 0.62)], 0.035, "brass", joints=False)
        # 泥よけ
        for x0, x1 in ((-1.12, -0.48), (0.48, 1.12)):
            m.part("fender_%d_%d" % (x0 > 0, sz > 0))
            m.hull([(x0, 0.6, sz * 0.6), (x1, 0.6, sz * 0.6), (x0 + 0.12, 0.72, sz * 0.9), (x1 - 0.12, 0.72, sz * 0.9),
                    (x0, 0.62, sz * 0.9), (x1, 0.62, sz * 0.9)], "plate", 0.02)
        m.rivets((-0.9, 0.63, sz * 0.42), (0.9, 0.59, sz * 0.37), 7, "z" if sz > 0 else "-z", 0.03, group="hull")
    m.part("cage")
    m.tube([(-0.6, 1.12, -0.32), (-0.6, 1.12, 0.32)], 0.045, "dark", joints=False)
    m.tube([(0.4, 1.1, -0.32), (0.4, 1.1, 0.32)], 0.045, "dark", joints=False)
    m.part("engine")
    # 後ろの機関：箱と通気口と排気管2本
    m.box((0.55, 0.3, 0.6), (-1.05, 0.72, 0), "dark", 0.04)
    m.vents((0.4, 0.06, 0.45), (-1.05, 0.87, 0), 4)
    for sz in (-1, 1):
        m.part("exhaust_%d" % (sz > 0))
        m.tube([(-1.25, 0.62, sz * 0.22), (-1.45, 0.8, sz * 0.22), (-1.5, 1.05, sz * 0.22)], 0.05, "brass")
        m.cyl(0.065, 0.08, (-1.5, 1.1, sz * 0.22), "y", "dark", 8)
    # 鼻の補強と前の灯り
    m.part("nose")
    m.box((0.12, 0.2, 0.5), (1.3, 0.42, 0), "steel", 0.03)
    for sz in (-1, 1):
        m.part("light_%d" % (sz > 0))
        m.box((0.12, 0.14, 0.14), (1.17, 0.62, sz * 0.42), "dark", 0.02)
        m.lamp((1.25, 0.62, sz * 0.42), 0.07)
    m.mark("weapon_0", (1.7, 0.45, 0.0))
    m.mark("skill_0", (-0.8, 0.58, -0.3))
    m.mark("skill_1", (-0.8, 0.58, 0.3))
    m.mark("lamp_0", (1.25, 0.62, -0.42))
    m.mark("lamp_1", (1.25, 0.62, 0.42))


def build_frame_standard(m: Model):
    # 標準フレーム：4輪の装甲車。前へ傾いた装甲の車体、屋根に点検口、後ろに排気筒とアンテナ
    for idx, x, z in ((3, -0.85, -0.85), (4, -0.85, 0.85), (5, 0.75, -0.85), (6, 0.75, 0.85)):
        _wheel(m, idx, (x, 0.35, z), 0.35, 0.28)
    m.part("chassis")
    m.box((2.3, 0.18, 1.2), (-0.05, 0.4, 0), "dark", 0.03)  # 車台
    m.part("hull")
    m.hull([(-1.3, 0.45, -0.68), (-1.3, 0.45, 0.68), (-1.3, 1.28, -0.64), (-1.3, 1.28, 0.64),
            (0.7, 1.3, -0.64), (0.7, 1.3, 0.64), (1.22, 1.02, -0.68), (1.22, 1.02, 0.68),
            (1.3, 0.45, -0.68), (1.3, 0.45, 0.68)], "plate", 0.05, segs=2)
    for sz in (-1, 1):
        n = "z" if sz > 0 else "-z"
        # 泥よけ
        for x in (-0.85, 0.75):
            m.part("fender_%d_%d" % (x > 0, sz > 0))
            m.hull([(x - 0.46, 0.74, sz * 0.66), (x + 0.46, 0.74, sz * 0.66), (x - 0.32, 0.88, sz * 0.66),
                    (x + 0.32, 0.88, sz * 0.66), (x - 0.46, 0.74, sz * 0.99), (x + 0.46, 0.74, sz * 0.99),
                    (x - 0.32, 0.86, sz * 0.99), (x + 0.32, 0.86, sz * 0.99)], "plate", 0.02)
        # 車輪の間の装甲板と、横の鋲の列・工具箱
        m.part("skirt_%d" % (sz > 0))
        m.bolted((0.7, 0.36, 0.05), (-0.05, 0.62, sz * 0.7), n)
        m.rivets((-1.2, 1.16, sz * 0.655), (0.6, 1.17, sz * 0.655), 8, n, 0.028, group="hull")
        m.part("toolbox_%d" % (sz > 0))
        m.box((0.5, 0.18, 0.08), (-0.6, 1.02, sz * 0.69), "dark", 0.02)
        # 前の灯り
        m.part("light_%d" % (sz > 0))
        m.box((0.14, 0.18, 0.2), (1.18, 1.02, sz * 0.6), "dark", 0.03)
        m.lamp((1.26, 1.02, sz * 0.6), 0.07)
        m.box((0.08, 0.08, 0.12), (1.32, 0.45, sz * 0.55), "brass", 0.01)  # 引っ掛け
        # 排気筒
        m.part("exhaust_%d" % (sz > 0))
        m.tube([(-1.12, 1.2, sz * 0.42), (-1.12, 1.85, sz * 0.42)], 0.07, "brass", joints=False)
        m.cyl(0.09, 0.06, (-1.12, 1.88, sz * 0.42), "y", "dark", 10)
        m.cyl(0.085, 0.05, (-1.12, 1.6, sz * 0.42), "y", "dark", 10)
    # 屋根の板・点検口・スキルの台・通気口
    m.part("roof")
    m.bolted((1.7, 0.05, 1.1), (-0.3, 1.31, 0), "y")
    m.part("hatch")
    m.cyl(0.24, 0.08, (0.3, 1.37, 0), "y", "dark", 14)
    m.cyl(0.2, 0.05, (0.3, 1.42, 0), "y", "plate", 14)
    m.tube([(0.2, 1.46, -0.1), (0.2, 1.5, 0.0), (0.2, 1.46, 0.1)], 0.018, "steel")
    m.part("roof")
    m.cyl(0.22, 0.04, (-0.5, 1.35, 0), "y", "dark", 14)
    m.vents((0.45, 0.04, 0.7), (-1.0, 1.34, 0), 5)
    # 前ののぞき窓（斜面に沿わせる）と前の緩衝板
    m.part("hull")
    m.box((0.3, 0.05, 0.86), (0.97, 1.17, 0), "dark", 0.01, rot=[("z", -28)])
    m.box((0.2, 0.03, 0.7), (0.98, 1.2, 0), "glow", 0.0, rot=[("z", -28)])
    m.part("bumper")
    m.box((0.1, 0.18, 1.3), (1.33, 0.42, 0), "steel", 0.03)
    m.rivets((1.385, 0.42, -0.5), (1.385, 0.42, 0.5), 5, "x", 0.028)
    # 後ろの扉とアンテナ
    m.part("door")
    m.bolted((0.05, 0.5, 0.7), (-1.31, 0.85, 0), "-x")
    m.part("antenna")
    m.tube([(-0.95, 1.3, 0.55), (-0.95, 2.0, 0.55)], 0.015, "steel", joints=False)
    m.sphere(0.035, (-0.95, 2.02, 0.55), "glow", 8, 4)
    m.mark("weapon_0", (1.25, 0.6, -0.4))
    m.mark("weapon_1", (1.25, 0.6, 0.4))
    m.mark("skill_0", (-0.5, 1.37, 0.0))
    m.mark("lamp_0", (1.26, 1.02, -0.6))
    m.mark("lamp_1", (1.26, 1.02, 0.6))


def build_frame_heavy(m: Model):
    # 重装甲フレーム：履帯の上に厚い装甲の箱。前に大きな衝角、上に操縦席、後ろに太い排気筒2本
    for sz in (-1, 1):
        z = sz * 0.96
        m.part("track_%d" % (sz > 0))
        _band(m, [(-1.15, 0.19), (1.25, 0.19), (1.48, 0.5), (1.3, 0.81), (-1.2, 0.81), (-1.38, 0.5)], z, 0.34)
        for x in (-1.2, 1.28):
            m.cyl(0.24, 0.3, (x, 0.5, z), "z", "dark", 12)
            m.cyl(0.1, 0.34, (x, 0.5, z), "z", "brass", 8)
        for x in (-0.75, -0.2, 0.35, 0.9):
            m.cyl(0.21, 0.28, (x, 0.42, z), "z", "dark", 12)
            m.cyl(0.08, 0.31, (x, 0.42, z), "z", "steel", 8)
        # 履帯の上を覆う横の装甲
        m.part("skirt_%d" % (sz > 0))
        m.bolted((2.5, 0.32, 0.06), (0.05, 0.92, sz * 1.15), "z" if sz > 0 else "-z")
        m.box((2.6, 0.06, 0.42), (0.05, 1.07, sz * 0.97), "plate", 0.02)
    # 車体
    m.part("hull")
    m.hull([(-1.4, 0.45, -0.78), (-1.4, 0.45, 0.78), (-1.4, 1.7, -0.78), (-1.4, 1.7, 0.78),
            (0.9, 1.7, -0.78), (0.9, 1.7, 0.78), (1.35, 1.25, -0.8), (1.35, 1.25, 0.8),
            (1.35, 0.45, -0.8), (1.35, 0.45, 0.8)], "plate", 0.06, segs=2)
    # 前の衝角（武器はこの面から前へ出る）
    m.part("ram")
    m.hull([(1.2, 0.32, -0.98), (1.2, 0.32, 0.98), (1.2, 1.2, -0.98), (1.2, 1.2, 0.98),
            (1.9, 0.38, -0.9), (1.9, 0.38, 0.9), (1.85, 0.96, -0.9), (1.85, 0.96, 0.9)], "tan", 0.05, segs=2)
    m.box((0.08, 0.12, 1.9), (1.88, 0.42, 0), "steel", 0.02)
    for sz in (-1, 1):
        m.rivets((1.9, 0.9, sz * 0.82), (1.9, 0.48, sz * 0.82), 4, "x", 0.032)
    m.rivets((1.88, 0.98, -0.6), (1.88, 0.98, 0.6), 5, "x", 0.032)
    # 前の灯り（衝角の上の角）
    for sz in (-1, 1):
        m.part("light_%d" % (sz > 0))
        m.box((0.2, 0.22, 0.24), (1.2, 1.42, sz * 0.72), "dark", 0.03)
        m.lamp((1.3, 1.42, sz * 0.72), 0.08)
    # 操縦席
    m.part("cab")
    m.hull([(-0.15, 1.68, -0.6), (-0.15, 1.68, 0.6), (-0.15, 2.05, -0.5), (-0.15, 2.05, 0.5),
            (0.55, 2.05, -0.5), (0.55, 2.05, 0.5), (0.95, 1.68, -0.62), (0.95, 1.68, 0.62)], "tan", 0.04, segs=2)
    m.box((0.3, 0.06, 0.8), (0.74, 1.87, 0), "dark", 0.01, rot=[("z", -42)])
    for k in range(4):
        m.box((0.18, 0.025, 0.12), (0.76, 1.88, -0.27 + k * 0.18), "glow", 0.0, rot=[("z", -42)])
    m.cyl(0.18, 0.06, (0.2, 2.08, 0), "y", "dark", 12)
    # 後ろの甲板：スキルの台・通気口・排気筒
    m.part("deck")
    m.cyl(0.26, 0.04, (-0.6, 1.72, 0), "y", "dark", 14)
    m.vents((0.5, 0.05, 1.0), (-1.1, 1.72, 0), 6)
    for sz in (-1, 1):
        z = sz * 0.5
        m.part("exhaust_%d" % (sz > 0))
        m.tube([(-1.2, 1.6, z), (-1.2, 2.45, z)], 0.1, "brass", joints=False)
        m.cyl(0.13, 0.08, (-1.2, 2.5, z), "y", "dark", 12)
        m.cyl(0.12, 0.06, (-1.2, 2.1, z), "y", "dark", 12)
        m.rivets((-1.3, 1.6, sz * 0.785), (0.8, 1.6, sz * 0.785), 9, "z" if sz > 0 else "-z", 0.03, group="hull")
    m.part("door")
    m.bolted((0.05, 0.7, 1.1), (-1.42, 1.05, 0), "-x", "dark")
    m.mark("weapon_0", (1.75, 0.7, -0.45))
    m.mark("weapon_1", (1.75, 0.7, 0.45))
    m.mark("skill_0", (-0.6, 1.74, 0.0))
    m.mark("lamp_0", (1.3, 1.42, -0.72))
    m.mark("lamp_1", (1.3, 1.42, 0.72))


def build_frame_wedge(m: Model):
    # くさび型フレーム：前の刃から後ろへせり上がる斜面の車体。後ろの2輪で走り、前は刃で地面をすくう
    _wheel(m, 3, (-0.9, 0.3, -0.85), 0.3, 0.26)
    _wheel(m, 4, (-0.9, 0.3, 0.85), 0.3, 0.26)
    slope = math.degrees(math.atan2(0.85, 2.75))
    m.part("hull")
    m.hull([(1.5, 0.02, -0.9), (1.5, 0.02, 0.9), (1.5, 0.1, -0.9), (1.5, 0.1, 0.9),
            (-1.25, 0.95, -0.7), (-1.25, 0.95, 0.7), (-1.25, 0.18, -0.7), (-1.25, 0.18, 0.7)], "plate", 0.04, segs=2)
    # 前の刃
    m.part("blade")
    m.hull([(1.505, 0.0, -0.95), (1.505, 0.0, 0.95), (1.505, 0.07, -0.95), (1.505, 0.07, 0.95),
            (1.0, 0.05, -0.95), (1.0, 0.05, 0.95), (1.0, 0.29, -0.93), (1.0, 0.29, 0.93)], "steel", 0.015)
    m.rivets((1.25, 0.2, -0.8), (1.25, 0.2, 0.8), 7, "y", 0.03)
    # 斜面の真ん中の装甲板と、縁の真鍮の帯
    m.part("plate")
    m.bolted((1.7, 0.05, 0.7), (0.05, 0.6, 0), "y", rot=[("z", -slope)])
    for sz in (-1, 1):
        m.tube([(1.45, 0.13, sz * 0.88), (-1.2, 0.96, sz * 0.69)], 0.025, "brass", joints=False, group="hull")
        # 前の灯り
        m.part("light_%d" % (sz > 0))
        m.box((0.18, 0.14, 0.18), (1.08, 0.27, sz * 0.6), "dark", 0.02)
        m.lamp((1.18, 0.3, sz * 0.6), 0.06)
        # 後ろの尾翼
        m.part("fin_%d" % (sz > 0))
        m.slab([(0.0, 0.0), (0.38, 0.0), (0.1, 0.38), (-0.04, 0.38)], 0.05, (-1.58, 1.0, sz * 0.5), "tan", 0.01)
        m.rivets((-1.3, 0.35, sz * 0.66), (-1.3, 0.85, sz * 0.66), 3, "z" if sz > 0 else "-z", 0.028, group="engine")
    # 武器の台・スキルの台
    m.part("hull")
    m.box((0.2, 0.12, 0.32), (1.3, 0.2, 0), "dark", 0.02)
    m.cyl(0.2, 0.05, (-1.0, 0.9, 0), "y", "dark", 14, rot=[("z", -slope)])
    # 後ろの機関の箱
    m.part("engine")
    m.box((0.45, 0.85, 1.3), (-1.38, 0.6, 0), "dark", 0.05, segs=2)
    m.vents((0.3, 0.04, 0.9), (-1.4, 1.04, 0), 5)
    m.bolted((0.04, 0.4, 0.8), (-1.6, 0.6, 0), "-x", "tan")
    for sz in (-1, 1):
        m.cyl(0.06, 0.12, (-1.62, 0.32, sz * 0.4), "x", "brass", 8)
    m.mark("weapon_0", (1.4, 0.25, 0.0))
    m.mark("skill_0", (-1.0, 0.95, 0.0))
    m.mark("lamp_0", (1.18, 0.3, -0.6))
    m.mark("lamp_1", (1.18, 0.3, 0.6))


def build_frame_tank(m: Model):
    # 戦車フレーム：左右の履帯（転輪が回る）に、傾いた装甲の車体と砲塔。正面に武器3つ、後ろに機関
    for sz in (-1, 1):
        z = sz * 1.8
        m.part("track_%d" % (sz > 0))
        _band(m, [(-2.5, 0.04), (2.5, 0.04), (3.05, 0.72), (2.85, 1.2), (-2.85, 1.2), (-3.05, 0.72)], z, 0.5,
              0.09, 0.22)
        for x in (-2.75, 2.75):
            m.cyl(0.32, 0.46, (x, 0.76, z), "z", "dark", 14)
            m.cyl(0.12, 0.5, (x, 0.76, z), "z", "brass", 8)
        for x in (-1.8, -0.6, 0.6, 1.8):
            m.cyl(0.08, 0.3, (x, 1.07, z), "z", "steel", 8)
        for k, x in enumerate((-2.4, -1.2, 0.0, 1.2, 2.4)):
            _wheel(m, k + (5 if sz > 0 else 0), (x, 0.55, z), 0.45, 0.32, tread=False, spokes=6)
        # 横の装甲（転輪の上半分を隠さない高さ）
        m.part("skirt_%d" % (sz > 0))
        m.bolted((5.8, 0.55, 0.07), (0.0, 1.55, sz * 2.15), "z" if sz > 0 else "-z", inset=0.12)
        m.rivets((-2.6, 1.42, sz * 2.19), (2.6, 1.42, sz * 2.19), 12, "z" if sz > 0 else "-z", 0.035)
    # 車体
    m.part("hull")
    m.hull([(-3.0, 0.5, -1.5), (-3.0, 0.5, 1.5), (-3.0, 2.0, -2.05), (-3.0, 2.0, 2.05), (-3.0, 1.3, -2.05),
            (-3.0, 1.3, 2.05), (2.5, 2.05, -2.05), (2.5, 2.05, 2.05), (3.2, 1.55, -2.0), (3.2, 1.55, 2.0),
            (3.1, 0.6, -1.5), (3.1, 0.6, 1.5), (3.1, 1.3, -2.0), (3.1, 1.3, 2.0)], "plate", 0.08, segs=2)
    # 正面の灯りと武器の台
    for sz in (-1, 1):
        m.part("light_%d" % (sz > 0))
        m.box((0.25, 0.25, 0.3), (2.95, 1.8, sz * 1.2), "dark", 0.04)
        m.lamp((3.07, 1.8, sz * 1.2), 0.1)
    m.part("hull")
    for z in (-1.1, 0.0, 1.1):
        m.box((0.2, 0.32, 0.42), (3.08, 1.3, z), "dark", 0.04)
    m.rivets((3.2, 1.56, -1.8), (3.2, 1.56, 1.8), 10, "y", 0.035)
    # 砲塔
    m.part("turret")
    m.hull([(-1.9, 2.0, -1.25), (-1.9, 2.0, 1.25), (0.6, 2.0, -1.25), (0.6, 2.0, 1.25), (1.1, 2.5, -0.9),
            (1.1, 2.5, 0.9), (-1.9, 3.1, -1.0), (-1.9, 3.1, 1.0), (0.5, 3.1, -0.85), (0.5, 3.1, 0.85)],
           "tan", 0.08, segs=2)
    m.bolted((1.8, 0.05, 1.4), (-0.7, 3.12, 0), "y", "plate", inset=0.1)
    m.part("cupola", parent="turret")
    m.cyl(0.4, 0.35, (-1.1, 3.25, 0.45), "y", "dark", 16)
    m.cyl(0.36, 0.08, (-1.1, 3.46, 0.45), "y", "plate", 16)
    m.box((0.18, 0.12, 0.12), (-0.75, 3.3, 0.45), "steel", 0.02)
    m.part("turret")
    m.box((0.2, 0.15, 0.3), (0.2, 3.2, -0.5), "dark", 0.02)
    m.box((0.06, 0.05, 0.24), (0.31, 3.22, -0.5), "glow", 0.0)
    for sz in (-1, 1):
        m.part("smoke_%d" % (sz > 0), parent="turret")
        for k in range(3):
            m.cyl(0.07, 0.3, (0.55 - k * 0.15, 2.75, sz * (1.0 + k * 0.04)), "x", "brass", 8,
                  rot=[("y", sz * 25)])
    m.part("stowage", parent="turret")
    m.box((0.5, 0.55, 1.9), (-2.15, 2.55, 0), "dark", 0.04)
    for z in (-0.6, 0.6):
        m.box((0.54, 0.6, 0.08), (-2.15, 2.55, z), "brass", 0.01)
    m.part("antenna", parent="turret")
    m.tube([(-1.6, 3.1, -0.8), (-1.6, 4.58, -0.8)], 0.03, "steel", joints=False)
    m.sphere(0.06, (-1.6, 4.6, -0.8), "glow", 8, 4)
    # 後ろの甲板：通気口と排気管
    m.part("hull")
    m.vents((1.0, 0.05, 2.4), (-2.5, 2.04, 0), 7)
    for sz in (-1, 1):
        m.part("exhaust_%d" % (sz > 0))
        m.tube([(-2.9, 1.5, sz * 1.1), (-3.15, 1.5, sz * 1.1), (-3.15, 1.9, sz * 1.1)], 0.09, "brass")
    m.mark("weapon_0", (3.0, 1.3, 0.0))
    m.mark("weapon_1", (3.0, 1.3, 1.1))
    m.mark("weapon_2", (3.0, 1.3, -1.1))
    m.mark("lamp_0", (3.07, 1.8, -1.2))
    m.mark("lamp_1", (3.07, 1.8, 1.2))


# 多脚の脚の付け根（ant_legs.gd の FEET と同じ順：0〜2 が左の前・中・後ろ、3〜5 が右）
SPIDER_HIPS = [(0.7, 0.98, -0.32), (0.38, 0.98, -0.4), (0.06, 0.98, -0.32),
               (0.7, 0.98, 0.32), (0.38, 0.98, 0.4), (0.06, 0.98, 0.32)]


def build_frame_spider(m: Model):
    # 多脚フレームの胴体：蟻の形（頭・胸・くびれ・節のある腹）。脚の模型（frame_spider_*.glb）と同じ作り
    # 胴体は "body" にまとめる（view/arena3d/robot3d_view.gd が "body" だけ残し、脚は ant_legs.gd が描く）
    g = m.part("body", origin=(0.38, 1.0, 0.0))
    # 胸
    m.lathe([(0.0, -0.45), (0.2, -0.43), (0.32, -0.33), (0.36, -0.15), (0.36, 0.12), (0.31, 0.3), (0.2, 0.42),
             (0.0, 0.45)], (0.38, 1.0, 0), "x", "plate", 16, group=g, scale=(0.85, 1.1, 1.0))
    m.sphere(0.42, (0.38, 1.2, 0), "tan", 16, 6, scale=(1.08, 0.38, 0.95), group=g)
    m.rivets((0.0, 1.26, -0.33), (0.76, 1.26, -0.33), 6, "-z", 0.026, group=g)
    m.rivets((0.0, 1.26, 0.33), (0.76, 1.26, 0.33), 6, "z", 0.026, group=g)
    # 脚の付け根の玉と真鍮の輪
    for i, p in enumerate(SPIDER_HIPS):
        m.part("hip_%d" % i, parent="body")
        m.sphere(0.12, p, "dark", 10, 5)
        m.torus(0.12, 0.03, p, "z" if p[2] > 0 else "-z", "brass", 12, 5)
    # 首と頭
    m.part("neck", parent="body")
    g = "neck"
    m.lathe([(0.12, -0.12), (0.16, -0.07), (0.12, -0.02), (0.16, 0.03), (0.12, 0.08), (0.14, 0.12)],
            (0.85, 1.03, 0), "x", "dark", 10, group=g)
    g = m.part("head", parent="body")
    m.sphere(0.3, (1.08, 1.05, 0), "plate", 16, 6, scale=(1.0, 0.85, 1.05), group=g)
    m.sphere(0.31, (1.06, 1.17, 0), "tan", 14, 5, scale=(0.95, 0.42, 0.92), group=g)
    m.box((0.1, 0.1, 0.44), (1.3, 1.02, 0), "dark", 0.02, rot=[("y", 0)], group=g)
    for sz in (-1, 1):
        m.lamp((1.31, 1.12, sz * 0.15), 0.055, group=g)
        # 大顎の付け根（武器の銃身はここに付く）
        m.box((0.16, 0.12, 0.12), (1.27, 0.9, sz * 0.2), "dark", 0.02, group=g)
        # 触角
        m.tube([(1.15, 1.25, sz * 0.1), (1.38, 1.45, sz * 0.24), (1.6, 1.5, sz * 0.36)], 0.02, "dark", 6, group=g)
        # 胸から頭への油圧管
        m.tube([(0.7, 1.15, sz * 0.2), (0.9, 1.22, sz * 0.18), (1.0, 1.15, sz * 0.16)], 0.025, "brass", 6, group=g)
    # くびれ
    g = m.part("waist", parent="body")
    m.lathe([(0.13, -0.2), (0.17, -0.13), (0.12, -0.07), (0.17, 0.0), (0.12, 0.07), (0.17, 0.13), (0.13, 0.2)],
            (-0.22, 1.02, 0), "x", "dark", 12, group=g)
    # 節のある腹
    g = m.part("abdomen", parent="body")
    m.lathe([(0.0, -0.44), (0.16, -0.42), (0.29, -0.35), (0.36, -0.26), (0.32, -0.23), (0.4, -0.17), (0.43, -0.06),
             (0.38, -0.03), (0.43, 0.01), (0.42, 0.12), (0.36, 0.16), (0.38, 0.2), (0.33, 0.3), (0.24, 0.38),
             (0.12, 0.43), (0.0, 0.45)], (-0.78, 1.08, 0), "x", "plate", 18, group=g, scale=(0.9, 1.02, 1.0))
    m.sphere(0.36, (-0.72, 1.38, 0), "tan", 14, 5, scale=(1.05, 0.3, 0.7), group=g)
    m.cyl(0.08, 0.12, (-1.25, 1.06, 0), "x", "brass", 10, group=g)
    m.cyl(0.05, 0.06, (-1.33, 1.06, 0), "x", "dark", 10, group=g)
    # 背中のスキルの台
    g = "body"
    for sz in (-1, 1):
        m.cyl(0.12, 0.04, (0.38, 1.36, sz * 0.2), "y", "dark", 12, group=g)
    # 脚（view/arena の画面用。leg_N の子にして付け根で振る。3D物理の画面では使わない）
    for i, (hx, hy, hz) in enumerate(SPIDER_HIPS):
        mark = "leg_%d" % i
        m.mark(mark, (hx, hy, hz))
        limb = m.group("limb_%d" % i, origin=(hx, hy, hz), parent=mark)
        sz = 1.0 if hz > 0 else -1.0
        dx = (hx - 0.38) * 1.4
        knee = (hx + dx, 1.5, sz * 0.95)
        foot = (hx + dx * 2.2, 0.06, sz * 1.44)
        m.tube([(hx, hy, hz), knee], 0.065, "plate", 8, group=limb, joints=False)
        m.sphere(0.085, knee, "brass", 8, 4, group=limb)
        m.tube([knee, foot], 0.045, "dark", 8, group=limb, joints=False)
        m.cyl(0.06, 0.12, ((knee[0] + foot[0]) / 2, (knee[1] + foot[1]) / 2, (knee[2] + foot[2]) / 2), "y", "tan", 8,
              group=limb)
    m.mark("weapon_0", (1.3, 0.9, -0.2))
    m.mark("weapon_1", (1.3, 0.9, 0.2))
    m.mark("skill_0", (0.38, 1.38, -0.2))
    m.mark("skill_1", (0.38, 1.38, 0.2))
    m.mark("lamp_0", (1.31, 1.12, -0.15))
    m.mark("lamp_1", (1.31, 1.12, 0.15))


# ---- 武器（後ろの面 x=0 から前 +x へ伸びる） ----

def _arc(cx, r_out, r_in, a0, a1, n=10):
    """(x, z) の弧の板の輪郭：中心 (cx, 0)、外の半径 r_out・内の半径 r_in、角度 a0〜a1（度）"""
    out = [(cx + r_out * math.cos(math.radians(a0 + (a1 - a0) * k / n)), r_out * math.sin(math.radians(a0 + (a1 - a0) * k / n)))
           for k in range(n + 1)]
    inn = [(cx + r_in * math.cos(math.radians(a1 - (a1 - a0) * k / n)), r_in * math.sin(math.radians(a1 - (a1 - a0) * k / n)))
           for k in range(n + 1)]
    return out + inn


def _mount_plate(m: Model, h, w, depth=0.08):
    """武器の付け根の板（後ろの面）と四隅の鋲"""
    m.part("mount")
    m.bolted((depth, h, w), (depth / 2, 0.0, 0.0), "-x", "dark", inset=0.05, r=0.025)


def build_weapon_bumper(m: Model):
    # バンパー：前へ弧を描く分厚い鋼の板を、2本の緩衝器で付け根の板から支える
    _mount_plate(m, 0.3, 0.7)
    m.part("plate")
    m.slab(_arc(-1.2, 1.75, 1.6, -28, 28, 12), 0.4, (0, 0, 0), "plate", 0.03, rot=[("x", 90)])
    m.slab(_arc(-1.2, 1.79, 1.74, -26, 26, 12), 0.12, (0, 0, 0), "rubber", 0.01, rot=[("x", 90)])
    for k in range(7):
        a = math.radians(-24 + k * 8)
        p = (-1.2 + 1.755 * math.cos(a), 0.14, 1.755 * math.sin(a))
        m.lathe([(0.03, 0.0), (0.022, 0.014), (0.0, 0.018)], p, "x", "brass", 6, rot=[("y", -math.degrees(a))])
        m.lathe([(0.03, 0.0), (0.022, 0.014), (0.0, 0.018)], (p[0], -0.14, p[2]), "x", "brass", 6,
                rot=[("y", -math.degrees(a))])
    for sz in (-1, 1):
        m.part("shock_%d" % (sz > 0))
        m.cyl(0.07, 0.2, (0.18, 0.0, sz * 0.28), "x", "dark", 10)
        m.cyl(0.045, 0.2, (0.36, 0.0, sz * 0.28), "x", "steel", 10)
        m.torus(0.06, 0.014, (0.3, 0.0, sz * 0.28), "x", "brass", 10, 4)
        m.torus(0.06, 0.014, (0.34, 0.0, sz * 0.28), "x", "brass", 10, 4)


def build_weapon_drill(m: Model):
    # ドリル：鋲の並ぶ機関の筒、真鍮の締め具、らせんの溝のある円錐の刃
    _mount_plate(m, 0.4, 0.4)
    m.part("motor")
    m.lathe([(0.2, 0.06), (0.22, 0.12), (0.22, 0.42), (0.19, 0.5), (0.17, 0.56)], (0, 0, 0), "x", "plate", 16)
    for k in range(4):
        m.torus(0.222, 0.012, (0.18 + k * 0.07, 0, 0), "x", "dark", 16, 4)
    m.rivets((0.12, 0.2, 0.0), (0.12, 0.2, 0.0), 1, "y", 0.03)
    m.vents((0.22, 0.03, 0.16), (0.3, 0.215, 0.0), 3)
    m.part("collar")
    m.cyl(0.19, 0.08, (0.6, 0, 0), "x", "brass", 16)
    m.part("bit")
    m.lathe([(0.17, 0.64), (0.16, 0.7), (0.12, 0.9), (0.08, 1.1), (0.04, 1.3), (0.0, 1.45)], (0, 0, 0), "x",
            "steel", 16, sharp=60.0)
    for ph in range(3):
        pts = []
        for k in range(14):
            t = k / 13
            r = 0.165 * (1 - t) + 0.012
            a = ph * 2 * math.pi / 3 + t * 3.2 * math.pi
            pts.append((0.66 + t * 0.74, r * math.cos(a), r * math.sin(a)))
        m.tube(pts, 0.018, "dark", 6, joints=False)


def build_weapon_flamethrower(m: Model):
    # 火炎放射器：箱の本体に燃料の筒2本、穴あきの覆いをかぶせた銃身、先に種火
    _mount_plate(m, 0.24, 0.36)
    m.part("body")
    m.box((0.5, 0.22, 0.3), (0.32, 0.0, 0.0), "plate", 0.03, segs=2)
    m.rivets((0.12, 0.0, 0.155), (0.52, 0.0, 0.155), 4, "z", 0.022)
    m.rivets((0.12, 0.0, -0.155), (0.52, 0.0, -0.155), 4, "-z", 0.022)
    for sz in (-1, 1):
        m.part("tank_%d" % (sz > 0))
        m.lathe([(0.0, -0.33), (0.06, -0.32), (0.08, -0.28), (0.08, 0.28), (0.06, 0.32), (0.0, 0.33)],
                (0.35, 0.17, sz * 0.12), "x", "brass", 12)
        m.torus(0.082, 0.012, (0.2, 0.17, sz * 0.12), "x", "dark", 12, 4)
        m.torus(0.082, 0.012, (0.5, 0.17, sz * 0.12), "x", "dark", 12, 4)
        m.tube([(0.68, 0.17, sz * 0.12), (0.8, 0.1, sz * 0.08), (0.9, 0.04, sz * 0.03)], 0.018, "dark", 6)
    m.part("barrel")
    m.cyl(0.055, 1.1, (1.12, 0.0, 0.0), "x", "dark", 10)
    m.lathe([(0.085, 0.72), (0.09, 0.76), (0.09, 1.38), (0.075, 1.42)], (0, 0, 0), "x", "tan", 14)
    for k in range(6):
        m.box((0.05, 0.02, 0.18), (0.82 + k * 0.1, 0.09, 0.0), "rubber", 0.0)
    m.lathe([(0.06, 1.6), (0.08, 1.64), (0.11, 1.76)], (0, 0, 0), "x", "steel", 12)
    m.part("pilot")
    m.cyl(0.02, 0.18, (1.62, -0.085, 0.0), "x", "brass", 6)
    m.sphere(0.03, (1.72, -0.085, 0.0), "glow", 8, 4)


def build_weapon_hammer(m: Model):
    # ハンマー：軸（pivot_0）の真鍮の筒から柄を伸ばし、先に下が打撃面の大きな頭。柄に沿って油圧の筒
    m.part("hub")
    m.cyl(0.13, 0.34, (0.26, 0.0, 0.0), "z", "brass", 16)
    m.cyl(0.07, 0.4, (0.26, 0.0, 0.0), "z", "dark", 10)
    m.box((0.22, 0.24, 0.26), (0.1, 0.0, 0.0), "dark", 0.03)  # 後ろのおもり
    m.part("handle")
    m.box((1.0, 0.13, 0.13), (0.78, 0.0, 0.0), "plate", 0.025, segs=2)
    m.cyl(0.045, 0.6, (0.62, 0.13, 0.0), "x", "steel", 8)
    m.cyl(0.06, 0.35, (0.48, 0.13, 0.0), "x", "dark", 10)
    m.box((0.06, 0.12, 0.06), (0.93, 0.08, 0.0), "dark", 0.01)
    m.rivets((0.45, 0.0, 0.065), (1.15, 0.0, 0.065), 5, "z", 0.02)
    m.rivets((0.45, 0.0, -0.065), (1.15, 0.0, -0.065), 5, "-z", 0.02)
    m.part("head")
    m.box((0.36, 0.66, 0.46), (1.42, -0.02, 0.0), "tan", 0.05, segs=2)
    m.box((0.4, 0.1, 0.49), (1.42, -0.39, 0.0), "steel", 0.03)  # 打撃面
    m.box((0.38, 0.06, 0.48), (1.42, 0.28, 0.0), "dark", 0.02)
    m.box((0.3, 0.06, 0.4), (1.42, 0.34, 0.0), "plate", 0.02)
    for sz in (-1, 1):
        m.bolted((0.26, 0.4, 0.03), (1.42, -0.02, sz * 0.235), "z" if sz > 0 else "-z", "plate", inset=0.05, r=0.022)
    m.mark("pivot_0", (0.26, 0.0, 0.0))


def build_weapon_harpoon(m: Model):
    # 銛の発射機：箱の本体と横の鎖の巻き取り、長い銃身。先の 0.4 は銛の頭（別の部品。撃つと隠れる）
    _mount_plate(m, 0.3, 0.3)
    m.part("body")
    m.box((0.6, 0.26, 0.28), (0.38, 0.0, 0.0), "plate", 0.03, segs=2)
    m.box((0.4, 0.06, 0.2), (0.4, 0.15, 0.0), "dark", 0.02)
    m.cyl(0.035, 0.3, (0.42, 0.22, 0.0), "x", "steel", 8)  # 照準
    m.cyl(0.045, 0.05, (0.58, 0.22, 0.0), "x", "dark", 8)
    m.lamp((0.6, 0.22, 0.0), 0.025)
    m.rivets((0.12, 0.0, -0.145), (0.62, 0.0, -0.145), 4, "-z", 0.02)
    m.part("reel")
    m.cyl(0.14, 0.12, (0.35, -0.01, 0.22), "z", "dark", 16)
    m.torus(0.1, 0.03, (0.35, -0.01, 0.22), "z", "brass", 14, 5)
    m.cyl(0.05, 0.16, (0.35, -0.01, 0.24), "z", "steel", 8)
    m.cyl(0.03, 0.12, (0.35, -0.01, 0.33), "z", "brass", 6)
    m.part("barrel")
    m.lathe([(0.09, 0.66), (0.08, 0.7), (0.07, 0.72), (0.07, 1.48), (0.085, 1.5), (0.085, 1.6), (0.06, 1.61)],
            (0, 0, 0), "x", "dark", 12)
    for k in range(3):
        m.torus(0.075, 0.012, (0.85 + k * 0.22, 0.0, 0.0), "x", "brass", 12, 4)
    m.tube([(0.5, -0.1, 0.2), (0.8, -0.1, 0.08), (1.4, -0.08, 0.075)], 0.014, "steel", 6)  # 鎖の通る管
    # 銛の頭（x > 1.61 に原点が来る部品）
    m.part("head")
    m.lathe([(0.04, 1.62), (0.05, 1.68), (0.03, 1.78), (0.06, 1.8), (0.0, 2.01)], (0, 0, 0), "x", "steel", 10,
            sharp=60.0)
    for k in range(3):
        a = k * 120.0
        m.slab([(0.0, 0.0), (0.12, 0.0), (0.0, 0.11)], 0.02, (1.76, 0.0, 0.0), "steel", 0.0, rot=[("x", a)])


def build_weapon_lifter(m: Model):
    # リフター：付け根の柱と油圧の筒2本、前へ伸びる平たい爪2本
    m.part("mast")
    m.box((0.12, 0.42, 0.76), (0.06, 0.04, 0.0), "dark", 0.03, segs=2)
    m.box((0.08, 0.36, 0.6), (0.15, 0.04, 0.0), "plate", 0.02)
    m.rivets((0.19, 0.18, -0.25), (0.19, 0.18, 0.25), 4, "x", 0.022)
    m.rivets((0.19, -0.1, -0.25), (0.19, -0.1, 0.25), 4, "x", 0.022)
    for sz in (-1, 1):
        m.part("ram_%d" % (sz > 0))
        m.cyl(0.05, 0.3, (0.08, 0.07, sz * 0.32), "y", "brass", 10)
        m.cyl(0.03, 0.12, (0.08, 0.24, sz * 0.32), "y", "steel", 8)
        m.part("fork_%d" % (sz > 0))
        m.box((0.08, 0.3, 0.12), (0.2, -0.02, sz * 0.24), "plate", 0.02)
        m.box((0.96, 0.05, 0.14), (0.66, -0.15, sz * 0.24), "steel", 0.015, taper=(0.5, 0.85))
        m.rivets((0.25, -0.123, sz * 0.24), (0.55, -0.123, sz * 0.24), 3, "y", 0.018)


def build_weapon_mg(m: Model):
    # 機関銃：機関部の箱、横の弾薬箱と弾帯、冷却の覆いをかぶせた銃身と先の制退器
    _mount_plate(m, 0.26, 0.26)
    m.part("receiver")
    m.box((0.5, 0.22, 0.2), (0.32, 0.0, 0.0), "plate", 0.03, segs=2)
    m.box((0.36, 0.05, 0.16), (0.32, 0.13, 0.0), "dark", 0.01)
    m.cyl(0.03, 0.1, (0.6, 0.08, 0.0), "y", "steel", 6)
    m.part("ammo")
    m.bolted((0.3, 0.22, 0.14), (0.3, -0.03, 0.24), "z", "tan", inset=0.04, r=0.02)
    for k in range(5):
        m.cyl(0.018, 0.08, (0.2 + k * 0.05, 0.1, 0.13), "z", "brass", 6)
    m.part("barrel")
    m.cyl(0.035, 0.9, (0.98, 0.0, 0.0), "x", "dark", 8)
    m.lathe([(0.065, 0.58), (0.07, 0.6), (0.07, 1.08), (0.06, 1.1)], (0, 0, 0), "x", "plate", 12)
    for k in range(5):
        m.box((0.05, 0.02, 0.09), (0.66 + k * 0.09, 0.068, 0.0), "rubber", 0.0)
    m.lathe([(0.05, 1.28), (0.055, 1.3), (0.055, 1.4), (0.045, 1.4)], (0, 0, 0), "x", "steel", 10)
    for sz in (-1, 1):
        m.box((0.06, 0.02, 0.03), (1.35, 0.0, sz * 0.05), "rubber", 0.0)


def build_weapon_rocket(m: Model):
    # ロケット：四角い箱に2×2の発射筒。筒の口から弾の先が見える
    _mount_plate(m, 0.45, 0.45)
    m.part("pod")
    m.box((0.9, 0.5, 0.5), (0.5, 0.0, 0.0), "plate", 0.04, segs=2)
    m.box((0.7, 0.06, 0.4), (0.5, 0.27, 0.0), "tan", 0.02)
    for sz in (-1, 1):
        m.rivets((0.15, 0.2, sz * 0.25), (0.85, 0.2, sz * 0.25), 5, "z" if sz > 0 else "-z", 0.022)
        m.rivets((0.15, -0.2, sz * 0.25), (0.85, -0.2, sz * 0.25), 5, "z" if sz > 0 else "-z", 0.022)
    for y in (-0.12, 0.12):
        for z in (-0.12, 0.12):
            m.part("tube_%d_%d" % (y > 0, z > 0))
            m.lathe([(0.1, 0.9), (0.11, 0.95), (0.11, 1.12), (0.095, 1.175), (0.08, 1.175), (0.08, 1.0)],
                    (0, y, z), "x", "dark", 12)
            m.lathe([(0.075, 1.0), (0.06, 1.08), (0.0, 1.15)], (0, y, z), "x", "brass", 10)


def build_weapon_saw(m: Model):
    # 丸のこ：腕の先に歯の並ぶ円盤、上半分に覆い、真ん中に真鍮の軸
    _mount_plate(m, 0.3, 0.12)
    m.part("arm")
    m.box((0.68, 0.16, 0.1), (0.42, 0.0, 0.0), "plate", 0.025, segs=2)
    m.rivets((0.15, 0.0, 0.05), (0.65, 0.0, 0.05), 4, "z", 0.018)
    m.rivets((0.15, 0.0, -0.05), (0.65, 0.0, -0.05), 4, "-z", 0.018)
    m.part("blade")
    m.cyl(0.54, 0.024, (0.9, 0.0, 0.0), "z", "steel", 32)
    for k in range(28):
        a = 360.0 * k / 28
        m.slab([(0.52, -0.04), (0.6, 0.015), (0.52, 0.04)], 0.02, (0.9, 0.0, 0.0), "steel", 0.0, rot=[("z", a)])
    for k in range(6):
        a = 2 * math.pi * k / 6
        m.cyl(0.06, 0.03, (0.9 + math.cos(a) * 0.3, math.sin(a) * 0.3, 0.0), "z", "dark", 8)
    m.part("hub")
    m.cyl(0.12, 0.08, (0.9, 0.0, 0.0), "z", "brass", 14)
    m.cyl(0.05, 0.1, (0.9, 0.0, 0.0), "z", "dark", 8)
    m.part("guard")
    m.slab([(0.9 + r * math.cos(math.radians(a)), r * math.sin(math.radians(a)))
            for r, a in [(0.63, 35 + k * 10) for k in range(12)] + [(0.5, 145 - k * 10) for k in range(12)]],
           0.1, (0.0, 0.0, 0.0), "tan", 0.015)


def build_weapon_spike(m: Model):
    # スパイク：鋲で留めた付け根の板から、真ん中の長い杭と周りの短い杭が前へ出る
    m.part("plate")
    m.bolted((0.12, 0.55, 0.7), (0.06, 0.0, 0.0), "x", "plate", inset=0.06, r=0.025)
    m.box((0.06, 0.45, 0.6), (0.15, 0.0, 0.0), "dark", 0.02)
    m.part("spike_0")
    m.lathe([(0.12, 0.15), (0.1, 0.25), (0.0, 1.05)], (0, 0, 0), "x", "steel", 12, sharp=60.0)
    m.torus(0.11, 0.02, (0.2, 0.0, 0.0), "x", "brass", 12, 4)
    for k, (y, z) in enumerate(((0.16, -0.22), (0.16, 0.22), (-0.16, -0.22), (-0.16, 0.22))):
        m.part("spike_%d" % (k + 1))
        m.lathe([(0.07, 0.15), (0.06, 0.22), (0.0, 0.7)], (0, y, z), "x", "steel", 10, sharp=60.0)
        m.torus(0.065, 0.014, (0.19, y, z), "x", "brass", 10, 4)


# ---- スキル（底 y=0 に乗る） ----

def build_skill_booster(m: Model):
    # ブースター：台の上の箱の機関と、後ろ（-x）へ向く2つの噴射口（出口は x=-0.3・高さ 0.28・左右 0.13）
    m.part("base")
    m.box((0.46, 0.06, 0.5), (-0.03, 0.03, 0.0), "dark", 0.015)
    m.part("body")
    m.hull([(-0.2, 0.06, -0.26), (-0.2, 0.06, 0.26), (-0.2, 0.4, -0.22), (-0.2, 0.4, 0.22),
            (0.12, 0.4, -0.2), (0.12, 0.4, 0.2), (0.2, 0.3, -0.24), (0.2, 0.3, 0.24),
            (0.2, 0.06, -0.26), (0.2, 0.06, 0.26)], "plate", 0.03, segs=2)
    m.vents((0.18, 0.03, 0.3), (0.0, 0.41, 0.0), 4)
    for sz in (-1, 1):
        m.rivets((-0.15, 0.2, sz * 0.255), (0.15, 0.2, sz * 0.255), 3, "z" if sz > 0 else "-z", 0.018)
        m.part("nozzle_%d" % (sz > 0))
        m.lathe([(0.075, 0.2), (0.08, 0.22), (0.085, 0.24), (0.11, 0.3), (0.095, 0.3), (0.07, 0.25)],
                (0.0, 0.28, sz * 0.13), "-x", "dark", 14, closed=False)
        m.torus(0.085, 0.014, (-0.22, 0.28, sz * 0.13), "x", "brass", 12, 4)
        m.tube([(0.1, 0.4, sz * 0.12), (0.0, 0.43, sz * 0.13), (-0.16, 0.36, sz * 0.13)], 0.014, "brass", 6)


def build_skill_emp(m: Model):
    # EMP：台の上の太い柱に真鍮の巻き線を重ね、てっぺんに光る放電の玉
    m.part("base")
    m.lathe([(0.15, 0.0), (0.15, 0.06), (0.12, 0.09), (0.0, 0.09)], (0, 0, 0), "y", "dark", 16)
    m.rivets((0.12, 0.06, 0.0), (0.12, 0.06, 0.0), 1, "y", 0.015)
    m.part("coil")
    m.cyl(0.06, 0.6, (0, 0.39, 0), "y", "plate", 12)
    for k in range(7):
        m.torus(0.085 - k * 0.004, 0.022, (0, 0.16 + k * 0.065, 0), "y", "brass", 14, 5)
    m.part("tip")
    m.torus(0.09, 0.018, (0, 0.7, 0), "y", "dark", 14, 4)
    m.sphere(0.07, (0, 0.77, 0), "glow", 12, 6)
    for k in range(3):
        a = 2 * math.pi * k / 3
        m.tube([(0.1 * math.cos(a), 0.66, 0.1 * math.sin(a)), (0.13 * math.cos(a), 0.83, 0.13 * math.sin(a))], 0.012,
               "steel", 6, joints=False)


def build_skill_overclock(m: Model):
    # オーバークロック：放熱の板の並ぶ機関の箱、上に回る送風機、横に光る炉ののぞき窓
    m.part("block")
    m.box((0.4, 0.28, 0.36), (0.0, 0.14, 0.0), "plate", 0.03, segs=2)
    for k in range(6):
        m.box((0.02, 0.2, 0.4), (-0.17 + k * 0.068, 0.15, 0.0), "dark", 0.0)
    m.box((0.14, 0.1, 0.02), (0.06, 0.14, 0.19), "dark", 0.01)
    m.box((0.1, 0.06, 0.012), (0.06, 0.14, 0.2), "glow", 0.0)
    m.part("fan")
    m.cyl(0.16, 0.06, (0.0, 0.31, 0.0), "y", "dark", 16)
    m.torus(0.16, 0.015, (0.0, 0.34, 0.0), "y", "brass", 16, 4)
    for k in range(6):
        m.box((0.13, 0.012, 0.04), (0.0, 0.345, 0.0), "steel", 0.0,
              rot=[("x", 25), ("y", k * 60)])
    m.cyl(0.04, 0.05, (0.0, 0.36, 0.0), "y", "brass", 8)
    m.part("pipe")
    m.tube([(0.18, 0.2, 0.12), (0.24, 0.34, 0.12), (0.18, 0.45, 0.12)], 0.025, "brass", 6)


def build_skill_repair(m: Model):
    # 応急修理：取っ手つきの工具箱と、横に折れた小さな腕の先の溶接の火口
    m.part("box")
    m.bolted((0.42, 0.2, 0.32), (-0.03, 0.1, 0.0), "y", "tan", inset=0.04, r=0.018)
    m.box((0.44, 0.03, 0.34), (-0.03, 0.17, 0.0), "dark", 0.01)
    m.tube([(-0.12, 0.2, 0.0), (-0.12, 0.27, 0.0), (0.06, 0.27, 0.0), (0.06, 0.2, 0.0)], 0.014, "steel", 6)
    m.part("arm")
    m.cyl(0.05, 0.05, (0.15, 0.225, 0.1), "y", "dark", 10)
    m.tube([(0.15, 0.25, 0.1), (0.2, 0.33, 0.12), (0.25, 0.28, 0.16)], 0.022, "plate", 8)
    m.sphere(0.03, (0.2, 0.33, 0.12), "brass", 8, 4)
    m.cyl(0.012, 0.06, (0.26, 0.25, 0.17), "y", "steel", 6)
    m.sphere(0.016, (0.26, 0.22, 0.17), "glow", 6, 3)


def build_skill_self_destruct(m: Model):
    # 自爆装置：3本の爆薬の筒を真鍮の帯で束ね、正面に光る時計の箱と配線
    m.part("charges")
    for k in range(3):
        a = 2 * math.pi * k / 3 + math.pi / 2
        p = (0.1 * math.cos(a), 0.3, 0.1 * math.sin(a))
        m.lathe([(0.0, -0.3), (0.09, -0.3), (0.1, -0.27), (0.1, 0.27), (0.08, 0.3), (0.0, 0.31)], p, "y", "plate", 12)
        m.cyl(0.03, 0.04, (p[0], 0.63, p[2]), "y", "dark", 8)
    for y in (0.12, 0.48):
        m.torus(0.2, 0.02, (0, y, 0), "y", "brass", 18, 4)
    m.part("timer")
    m.box((0.08, 0.14, 0.18), (0.2, 0.3, 0.0), "dark", 0.015)
    m.box((0.01, 0.06, 0.13), (0.245, 0.32, 0.0), "glow", 0.0)
    m.tube([(0.2, 0.38, 0.06), (0.12, 0.6, 0.08), (0.05, 0.66, 0.1)], 0.01, "brass", 6)
    m.tube([(0.2, 0.38, -0.06), (0.1, 0.62, -0.1), (0.02, 0.66, -0.05)], 0.01, "dark", 6)
    m.part("cap")
    m.cyl(0.05, 0.06, (0.0, 0.66, 0.0), "y", "dark", 10)
    m.sphere(0.03, (0.0, 0.7, 0.0), "glow", 8, 4)


def build_skill_shield(m: Model):
    # シールド：台の上の丸い発生器、周りに3つの投射器、てっぺんの光る核
    m.part("base")
    m.lathe([(0.26, 0.0), (0.26, 0.06), (0.22, 0.09), (0.0, 0.09)], (0, 0, 0), "y", "dark", 18)
    m.part("dome")
    m.lathe([(0.2, 0.09), (0.2, 0.2), (0.17, 0.3), (0.11, 0.37), (0.0, 0.39)], (0, 0, 0), "y", "plate", 18,
            sharp=60.0)
    m.torus(0.2, 0.018, (0, 0.2, 0), "y", "brass", 18, 4)
    for k in range(3):
        a = 2 * math.pi * k / 3
        m.part("emitter_%d" % k)
        p = (0.22 * math.cos(a), 0.2, 0.22 * math.sin(a))
        m.tube([(0.16 * math.cos(a), 0.12, 0.16 * math.sin(a)), (p[0], 0.3, p[2])], 0.02, "steel", 6, joints=False)
        m.sphere(0.04, (p[0], 0.32, p[2]), "dark", 8, 4)
        m.sphere(0.022, (p[0], 0.35, p[2]), "glow", 6, 3)
    m.part("core")
    m.cyl(0.06, 0.08, (0, 0.42, 0), "y", "dark", 12)
    m.sphere(0.055, (0, 0.47, 0), "glow", 12, 6)


def build_skill_shockwave(m: Model):
    # 衝撃波：台の輪の上に縦の打ち込み機。太い筒の上に、溝の入った重い円盤のおもり
    m.part("base")
    m.lathe([(0.24, 0.0), (0.24, 0.05), (0.2, 0.08), (0.0, 0.08)], (0, 0, 0), "y", "dark", 18)
    for k in range(6):
        a = 2 * math.pi * k / 6
        m.rivets((0.21 * math.cos(a), 0.065, 0.21 * math.sin(a)), (0.21 * math.cos(a), 0.065, 0.21 * math.sin(a)), 1,
                 "y", 0.016)
    m.part("piston")
    m.cyl(0.09, 0.3, (0, 0.23, 0), "y", "plate", 14)
    m.cyl(0.05, 0.1, (0, 0.42, 0), "y", "steel", 10)
    for sz in (-1, 1):
        m.cyl(0.03, 0.3, (0.12, 0.25, sz * 0.08), "y", "brass", 8)
    m.part("weight")
    m.lathe([(0.0, 0.44), (0.2, 0.44), (0.21, 0.46), (0.21, 0.54), (0.19, 0.555), (0.0, 0.555)], (0, 0, 0), "y",
            "tan", 20)
    for k in range(8):
        m.box((0.03, 0.06, 0.02), (0.205, 0.5, 0.0), "dark", 0.0, rot=[("y", k * 45)])


# ---- ジェットパック（view/arena3d/robot3d_view.gd が左右に1つずつ置く。大きさはそのまま m） ----

def build_jetpack(m: Model):
    # ジェットパックの片側：縦のタンク（上は丸い）、真鍮の帯、下向きの噴射口、胴へ伸びる腕（-z）。
    # タンクの真ん中が原点、噴射口の出口に exit_0 の目印
    m.part("tank")
    m.lathe([(0.0, -0.28), (0.13, -0.275), (0.15, -0.25), (0.15, 0.25), (0.13, 0.33), (0.08, 0.39), (0.0, 0.41)],
            (0, 0, 0), "y", "plate", 16)
    for y in (-0.15, 0.08):
        m.torus(0.152, 0.016, (0, y, 0), "y", "brass", 16, 4)
    m.bolted((0.12, 0.2, 0.03), (0.0, -0.03, 0.15), "z", "tan", inset=0.03, r=0.015)
    m.part("nozzle")
    m.lathe([(0.075, -0.275), (0.08, -0.31), (0.1, -0.4), (0.14, -0.495), (0.12, -0.495), (0.085, -0.42)],
            (0, 0, 0), "y", "dark", 16)
    m.part("arm")
    m.box((0.16, 0.08, 0.44), (0.0, 0.1, -0.22), "dark", 0.02)
    m.tube([(0.05, 0.24, -0.02), (0.05, 0.3, -0.2), (0.05, 0.2, -0.42)], 0.016, "brass", 6)
    m.mark("exit_0", (0.0, -0.495, 0.0))


# 名前 → (種類, 1単位がゲームで何 m か, 組む関数)
MODELS = {
    "frame_light": ("frame", 0.75, build_frame_light),
    "frame_standard": ("frame", 0.9, build_frame_standard),
    "frame_heavy": ("frame", 0.75, build_frame_heavy),
    "frame_wedge": ("frame", 0.78, build_frame_wedge),
    "frame_tank": ("frame", 0.42, build_frame_tank),
    "frame_spider": ("frame", 1.0, build_frame_spider),
    "weapon_bumper": ("weapon", 0.55, build_weapon_bumper),
    "weapon_drill": ("weapon", 0.62, build_weapon_drill),
    "weapon_flamethrower": ("weapon", 0.6, build_weapon_flamethrower),
    "weapon_hammer": ("weapon", 0.7, build_weapon_hammer),
    "weapon_harpoon": ("weapon", 0.55, build_weapon_harpoon),
    "weapon_lifter": ("weapon", 0.75, build_weapon_lifter),
    "weapon_mg": ("weapon", 0.65, build_weapon_mg),
    "weapon_rocket": ("weapon", 0.9, build_weapon_rocket),
    "weapon_saw": ("weapon", 0.6, build_weapon_saw),
    "weapon_spike": ("weapon", 0.85, build_weapon_spike),
    "skill_booster": ("skill", 1.3, build_skill_booster),
    "skill_emp": ("skill", 0.75, build_skill_emp),
    "skill_overclock": ("skill", 1.3, build_skill_overclock),
    "skill_repair": ("skill", 1.2, build_skill_repair),
    "skill_self_destruct": ("skill", 0.85, build_skill_self_destruct),
    "skill_shield": ("skill", 1.1, build_skill_shield),
    "skill_shockwave": ("skill", 1.1, build_skill_shockwave),
    "jetpack": ("jetpack", 1.0, build_jetpack),
}


def main():
    global BAKE_SAMPLES
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    out_dir = OUT_DIR
    names = []
    i = 0
    while i < len(argv):
        if argv[i] == "--out":
            out_dir = argv[i + 1]
            i += 2
            continue
        if argv[i] == "--fast":
            BAKE_SAMPLES = 4
        else:
            names.append(argv[i])
        i += 1
    os.makedirs(out_dir, exist_ok=True)
    for n in names or list(MODELS.keys()):
        make(n, out_dir)


if __name__ == "__main__":
    main()
