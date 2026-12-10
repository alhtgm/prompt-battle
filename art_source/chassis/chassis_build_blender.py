"""Blender (background): build the separate bodies and locomotion units for 3Dbattle (non-humanoid chassis).

blender -b --python chassis_build_blender.py -- <config.json> <out_dir> [preview.png]

config.json: {"<id>": {"path": "<baked>.glb", "yaw": deg, "roll": deg}}  (ids start with body_ or loco_)
Game axes (glTF): front +X, up +Y, right +Z.  Blender axes: X = game X, Y = -game Z, Z = game Y.

body_<id>.glb : mesh "body" (bottom at y=0, length along x = BODY_LEN), empties weapon_0..2, skill_0..1,
                lamp_0..1, drive_0..3 (rear-left, rear-right, front-left, front-right; on the bottom side edges).
loco_<id>.glb : empty "ride" (its y = height of the body bottom above the ground) and one unit node:
                "unit_corner" (one copy at each drive_N) or "unit_side" (one copy per side, length 1 along x,
                stretched to the span between the rear and front drive_N). Units are built for the right side (+z);
                the left copy is turned 180 degrees about y. The unit's transform is relative to the drive mark.
Also writes a preview sheet of every body x locomotion combination.
"""
import json
import math
import os
import sys

import bpy
import numpy as np
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

argv = sys.argv[sys.argv.index("--") + 1:]
cfg = json.load(open(argv[0], encoding="utf-8"))
out_dir = argv[1]
preview = argv[2] if len(argv) > 2 else ""
os.makedirs(out_dir, exist_ok=True)

BODY_LEN = {"body_brick": 2.4, "body_disc": 2.3, "body_wedge": 2.7, "body_dome": 2.2}
METALLIC = 0.2       # Compatibility では反射がないので、金属らしさが高いと黒くつぶれる
TEX = 1024
LEG_THICK = 1.8      # 脚の節の太さの倍率（蟻型の脚の部品を太くして使う）
ANT_RGB = None         # 蟻型の胴体の平均の色（config の "_ant_tex" から）

LOCO = {
    # 1台の部品の大きさ（体の長さ 2.4 前後に合わせる）と、胴体の底の高さ
    "loco_wheel": {"mode": "corner", "size": 0.95, "ride": 0.38},
    "loco_track": {"mode": "side", "size": 0.62, "ride": 0.42},
    "loco_leg": {"mode": "corner", "size": 0.0, "ride": 0.7},
    "loco_hover": {"mode": "corner", "size": 0.95, "ride": 0.55},
}


def g2b(v):
    return Vector((v[0], -v[2], v[1]))


def clear_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def import_one(path, name):
    bpy.ops.import_scene.gltf(filepath=path)
    objs = [o for o in bpy.context.selected_objects if o.type == "MESH"]
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    if len(objs) > 1:
        bpy.ops.object.join()
    o = bpy.context.view_layer.objects.active
    mw = o.matrix_world.copy()
    o.parent = None
    o.matrix_world = mw
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    for e in [x for x in bpy.data.objects if x.type == "EMPTY"]:
        bpy.data.objects.remove(e, do_unlink=True)
    o.name = name
    o.data.name = name
    for slot in o.material_slots:
        slot.material.name = name
    return o


def drop_flat_plates(o):
    """Hunyuan3D が画像の影を薄い板として作ることがあるので、つながっていない平たい大きな塊の面を消す"""
    import bmesh
    lo, hi = bounds(o)
    size = max(hi - lo)
    bm = bmesh.new()
    bm.from_mesh(o.data)
    bm.verts.ensure_lookup_table()
    # 頂点のつながりで塊に分ける（union-find）
    parent = list(range(len(bm.verts)))

    def find(i):
        while parent[i] != i:
            parent[i] = parent[parent[i]]
            i = parent[i]
        return i

    for e in bm.edges:
        a, b = find(e.verts[0].index), find(e.verts[1].index)
        if a != b:
            parent[a] = b
    co = np.array([v.co[:] for v in bm.verts])
    roots = np.array([find(i) for i in range(len(bm.verts))])
    drop = set()
    for r in np.unique(roots):
        pts = co[roots == r]
        e = pts.max(axis=0) - pts.min(axis=0)
        if e[2] < size * 0.03 and max(e[0], e[1]) > size * 0.5:
            print("DROP plate", [round(float(v), 3) for v in e])
            drop.add(int(r))
    if drop:
        bmesh.ops.delete(bm, geom=[v for v in bm.verts if roots[v.index] in drop], context="VERTS")
        bm.to_mesh(o.data)
        o.data.update()
    bm.free()
    return o


def crop_round(o, frac):
    """上から見て丸い部品の外にある面（影の四角い板）を消す。frac は半分の幅に対する半径の割合"""
    import bmesh
    lo, hi = bounds(o)
    c = (lo + hi) / 2
    r = max(hi.x - lo.x, hi.y - lo.y) / 2 * frac
    bm = bmesh.new()
    bm.from_mesh(o.data)
    bad = [f for f in bm.faces if math.hypot(f.calc_center_median().x - c.x, f.calc_center_median().y - c.y) > r]
    print("CROP", o.name, len(bad), "of", len(bm.faces))
    bmesh.ops.delete(bm, geom=bad, context="FACES")
    bm.to_mesh(o.data)
    o.data.update()
    bm.free()


def cut_bottom(o, frac):
    """底から高さの frac までにある面を消す（胴体の下に垂れた余計なかけら。胴体の底は足回りに隠れる）"""
    import bmesh
    lo, hi = bounds(o)
    y = lo.z + (hi.z - lo.z) * frac
    bm = bmesh.new()
    bm.from_mesh(o.data)
    bad = [f for f in bm.faces if f.calc_center_median().z < y]
    print("CUT_BOTTOM", o.name, len(bad))
    bmesh.ops.delete(bm, geom=bad, context="FACES")
    bm.to_mesh(o.data)
    o.data.update()
    bm.free()


def bounds(o):
    co = np.empty(len(o.data.vertices) * 3)
    o.data.vertices.foreach_get("co", co)
    co = co.reshape(-1, 3)
    M = np.array(o.matrix_world)
    w = co @ M[:3, :3].T + M[:3, 3]
    return Vector(w.min(axis=0)), Vector(w.max(axis=0))


def tf(o, M):
    o.data.transform(M)
    o.data.update()


def images_of(o):
    out = {}
    for slot in o.material_slots:
        for n in slot.material.node_tree.nodes:
            if n.type == "TEX_IMAGE" and n.image:
                out[n.image.name] = n.image
    return out


def pixels(img):
    px = np.empty(len(img.pixels), dtype=np.float32)
    img.pixels.foreach_get(px)
    return px.reshape(-1, img.channels)


def fix_material(o, tint_to, desat=0.0):
    """色を蟻型の平均に寄せ、金属らしさを抑え、画像を TEX に縮める"""
    for slot in o.material_slots:
        nt = slot.material.node_tree
        bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
        for inp, kind in (("Base Color", "col"), ("Metallic", "met")):
            links = bsdf.inputs[inp].links
            if not links:
                continue
            node = links[0].from_node
            while node.type != "TEX_IMAGE" and node.inputs and node.inputs[0].links:
                node = node.inputs[0].links[0].from_node
            if node.type != "TEX_IMAGE" or node.image is None:
                continue
            img = node.image
            px = pixels(img)
            if kind == "col" and tint_to is not None:
                mask = px[:, :3].sum(axis=1) > 0.1
                mean = px[mask, :3].mean(axis=0)
                gain = (np.asarray(tint_to) / np.maximum(mean, 1e-3)) ** 0.7
                px[:, :3] = np.clip(px[:, :3] * gain, 0, 1)
            if kind == "col" and desat > 0.0:
                lum = px[:, :3] @ np.array([0.299, 0.587, 0.114])
                px[:, :3] = px[:, :3] * (1.0 - desat) + lum[:, None] * desat
            if kind == "met":
                continue
            img.pixels.foreach_set(px.ravel())
            img.update()
        # 金属らしさは画像をやめて一定の値にする（glTF の係数に入り、ゲームでも同じ値になる）
        for l in list(bsdf.inputs["Metallic"].links):
            nt.links.remove(l)
        bsdf.inputs["Metallic"].default_value = METALLIC
    for img in images_of(o).values():
        if img.size[0] > TEX:
            img.scale(TEX, TEX)
        img.pack()


def orient(o, yaw, roll=0.0, pitch=0.0):
    """Hunyuan3D の正面（glTF の +Z、Blender の -Y）を、ゲームの前（+X）へ。yaw は上から見た追加の回転"""
    tf(o, Matrix.Rotation(math.radians(roll), 4, "X"))
    tf(o, Matrix.Rotation(math.radians(pitch), 4, "Y"))
    tf(o, Matrix.Rotation(math.radians(90 + yaw), 4, "Z"))


def center_origin(o):
    lo, hi = bounds(o)
    c = (lo + hi) / 2
    tf(o, Matrix.Translation(-c))
    o.location = c
    bpy.context.view_layer.update()


def empty(name, loc, parent=None):
    e = bpy.data.objects.new(name, None)
    e.empty_display_size = 0.15
    e.location = loc
    bpy.context.scene.collection.objects.link(e)
    if parent is not None:
        e.parent = parent
    return e


def export(objs, path):
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", use_selection=True,
                              export_image_format="JPEG", export_jpeg_quality=88, export_yup=True)


def build_body(bid, c):
    clear_scene()
    o = drop_flat_plates(import_one(c["path"], "body"))
    o.name = "body"
    if "crop_radius" in c:
        crop_round(o, c["crop_radius"])
    if "cut_bottom" in c:
        cut_bottom(o, c["cut_bottom"])
    orient(o, c.get("yaw", 0.0), c.get("roll", 0.0), c.get("pitch", 0.0))
    lo, hi = bounds(o)
    tf(o, Matrix.Scale(BODY_LEN.get(bid, 2.4) / (hi.x - lo.x), 4))
    lo, hi = bounds(o)
    tf(o, Matrix.Translation(Vector((-(lo.x + hi.x) / 2, -(lo.y + hi.y) / 2, -lo.z))))
    fix_material(o, ANT_RGB)
    lo, hi = bounds(o)
    L = hi.x - lo.x
    W = (hi.y - lo.y) / 2
    H = hi.z - lo.z
    center_origin(o)
    bvh = BVHTree.FromObject(o, bpy.context.evaluated_depsgraph_get())

    def ray(origin_g, dir_b, fallback_g):
        for d in (0, 0.05, -0.05, 0.12, -0.12, 0.25):
            org = g2b(origin_g) + Vector((0, 0, d)) if dir_b.z == 0 else g2b(origin_g) + Vector((d, 0, 0))
            hit = bvh.ray_cast(org - o.location, dir_b)
            if hit[0] is not None:
                return hit[0] + o.location
        return g2b(fallback_g)

    marks = []
    for i, zf in enumerate((-0.4, 0.4)):  # 前の左右
        marks.append(empty(f"weapon_{i}", ray((hi.x + 1, H * 0.4, zf * W), Vector((-1, 0, 0)), (hi.x, H * 0.4, zf * W))))
    marks.append(empty("weapon_2", ray((L * 0.15, hi.z + 1, 0), Vector((0, 0, -1)), (L * 0.15, hi.z, 0))))
    for i, xf in enumerate((-0.15, -0.32)):
        marks.append(empty(f"skill_{i}", ray((xf * L, hi.z + 1, 0), Vector((0, 0, -1)), (xf * L, hi.z, 0))))
    for i, zf in enumerate((-0.22, 0.22)):
        marks.append(empty(f"lamp_{i}", ray((hi.x + 1, H * 0.55, zf * W), Vector((-1, 0, 0)), (hi.x, H * 0.55, zf * W))))
    # 足回りの付け根：底の横の縁（後ろ左、後ろ右、前左、前右）
    n = 0
    for xf in (-0.3, 0.3):
        for sz in (-1, 1):
            # 上から下へ光線を落とし、その前後の位置で胴体がある一番外の横幅を探す（丸い胴体でも縁に付く）
            edge = 0.0
            z = 0.0
            while z < W * 1.05:
                if bvh.ray_cast(g2b((xf * L, hi.z + 1, sz * z)) - o.location, Vector((0, 0, -1)))[0] is not None:
                    edge = z
                z += 0.02
            marks.append(empty(f"drive_{n}", g2b((xf * L, 0.0, sz * edge * 0.92))))
            n += 1
    export([o] + marks, os.path.join(out_dir, bid + ".glb"))
    print("BODY", bid, "L", round(L, 3), "W", round(2 * W, 3), "H", round(H, 3))
    return {"L": L, "W": W, "H": H}


def build_leg(lid, c):
    """脚：蟻型の脚の部品（coxa / femur / tibia、関節が原点で +X に長さ 1）をつないだ1本。右（+z）へ開く"""
    clear_scene()
    spec = LOCO[lid]
    ride = spec["ride"]
    hip = g2b((0.0, 0.05, 0.12))
    knee = g2b((0.0, 0.45, 0.55))
    foot = g2b((0.0, -ride + 0.04, 0.95))
    parts = []
    for seg, a, b, sc in (("coxa", None, None, 0.34), ("femur", hip, knee, 0), ("tibia", knee, foot, 0)):
        o = import_one(c[seg], "leg_" + seg)
        fix_material(o, None)
        if a is None:
            lo, hi = bounds(o)
            tf(o, Matrix.Translation(-(lo + hi) / 2))
            tf(o, Matrix.Scale(sc / max(hi - lo), 4))
            tf(o, Matrix.Translation(hip))
        else:
            v = b - a
            q = Vector((1, 0, 0)).rotation_difference(v.normalized())
            # 太さは長さの LEG_THICK 倍（ごつい脚にする）
            tf(o, Matrix.Translation(a) @ q.to_matrix().to_4x4()
               @ Matrix.Diagonal((v.length, v.length * LEG_THICK, v.length * LEG_THICK, 1.0)))
        center_origin(o)
        parts.append(o)
    unit = empty("unit_corner", Vector((0, 0, 0)))  # import_one が空のノードを消すので最後に作る
    for o in parts:
        mw = o.matrix_world.copy()
        o.parent = unit
        o.matrix_world = mw
    r = empty("ride", g2b((0, ride, 0)))
    export([unit, r] + parts, os.path.join(out_dir, lid + ".glb"))
    print("LOCO", lid, "leg built")


def build_loco(lid, c):
    clear_scene()
    spec = LOCO[lid]
    o = drop_flat_plates(import_one(c["path"], "mesh_" + lid))
    o.name = "mesh_" + lid
    if "crop_radius" in spec:
        crop_round(o, spec["crop_radius"])
    orient(o, c.get("yaw", 0.0), c.get("roll", 0.0), c.get("pitch", 0.0))
    fix_material(o, None if c.get("no_tint") else ANT_RGB, float(c.get("desat", 0.0)))  # タイヤのゴムは色を寄せると青くなるので寄せない
    lo, hi = bounds(o)
    ext = hi - lo
    s = spec["size"]
    ride = spec["ride"]
    if lid == "loco_wheel" or lid == "loco_hover":
        # 車輪：直径 s（前後と上下の大きいほう）。ホバー：幅 s
        k = s / (max(ext.x, ext.z) if lid == "loco_wheel" else max(ext.x, ext.y))
    elif lid == "loco_track":
        k = s / ext.z  # 高さ s、長さはあとで 1 にそろえる
    tf(o, Matrix.Scale(k, 4))
    lo, hi = bounds(o)
    ext = hi - lo
    if lid == "loco_track":
        tf(o, Matrix.Scale(1.0 / ext.x, 4, Vector((1, 0, 0))))
        lo, hi = bounds(o)
        ext = hi - lo
    # 地面（-ride）に底をつけ、付け根（原点）の外側（右 = Blender の -Y）に置く
    if lid == "loco_hover":
        # 胴体の角の下へ（右側の付け根から少し内側）
        off = Vector((-(lo.x + hi.x) / 2, -(lo.y + hi.y) / 2 + 0.15, -ride + 0.08 - lo.z))
        tf(o, Matrix.Translation(off))
    else:
        off = Vector((-(lo.x + hi.x) / 2, -hi.y - 0.02, -ride - lo.z))
        tf(o, Matrix.Translation(off))
    center_origin(o)
    unit = empty("unit_" + spec["mode"], Vector((0, 0, 0)))
    mw = o.matrix_world.copy()
    o.parent = unit
    o.matrix_world = mw
    r = empty("ride", g2b((0, ride, 0)))
    export([unit, o, r], os.path.join(out_dir, lid + ".glb"))
    lo, hi = bounds(o)
    print("LOCO", lid, "bounds(game)", [round(v, 3) for v in (lo.x, lo.z, -hi.y)], [round(v, 3) for v in (hi.x, hi.z, -lo.y)])


ant = cfg.pop("_ant_tex", None)
if ant:
    img = bpy.data.images.load(ant)
    px = pixels(img)
    ANT_RGB = px[px[:, :3].sum(axis=1) > 0.1, :3].mean(axis=0)
    print("ANT_RGB", ANT_RGB)
for k, c in cfg.items():
    if k.startswith("body_"):
        build_body(k, c)
    elif k == "loco_leg":
        build_leg(k, c)
    elif k.startswith("loco_"):
        build_loco(k, c)

# ---- 組み合わせの見本：行が胴体、列が足回り
if preview:
    clear_scene()
    bodies = sorted(f for f in os.listdir(out_dir) if f.startswith("body_") and f.endswith(".glb"))
    locos = sorted(f for f in os.listdir(out_dir) if f.startswith("loco_") and f.endswith(".glb"))

    def load(path):
        before = set(bpy.data.objects)
        bpy.ops.import_scene.gltf(filepath=path)
        return [o for o in bpy.data.objects if o not in before]

    GAP = 4.2
    for r, bf in enumerate(bodies):
        for cidx, lf in enumerate(locos):
            origin = Vector((cidx * GAP, -r * GAP, 0))
            lob = load(os.path.join(out_dir, lf))
            ride = next(o for o in lob if o.name.startswith("ride")).location.z
            unit = next(o for o in lob if o.name.startswith("unit_"))
            side = unit.name.startswith("unit_side")
            bob = load(os.path.join(out_dir, bf))
            root = bpy.data.objects.new("root", None)
            bpy.context.scene.collection.objects.link(root)
            root.location = origin + Vector((0, 0, ride))
            for o in bob:
                if o.parent is None:
                    o.parent = root
            bpy.context.view_layer.update()
            drives = {int(o.name.split("_")[1].split(".")[0]): o for o in bob if o.name.startswith("drive_")}
            places = []
            if side:
                for left in (True, False):
                    a = drives[0 if left else 1].matrix_world.translation
                    b = drives[2 if left else 3].matrix_world.translation
                    places.append(((a + b) / 2, left, (b - a).length + 0.9))
            else:
                for i, d in drives.items():
                    places.append((d.matrix_world.translation, i % 2 == 0, 1.0))
            for pos, left, sx in places:
                holder = bpy.data.objects.new("holder", None)
                bpy.context.scene.collection.objects.link(holder)
                holder.matrix_world = (Matrix.Translation(pos) @ Matrix.Rotation(math.pi if left else 0, 4, "Z")
                                       @ Matrix.Diagonal((sx, 1, 1, 1)))
                for o in [unit] + list(unit.children):
                    cp = o.copy()
                    bpy.context.scene.collection.objects.link(cp)
                    if o is unit:
                        cp.parent = holder
                        cp.matrix_parent_inverse = Matrix.Identity(4)
                        cp.matrix_basis = Matrix.Identity(4)
                        top = cp
                    else:
                        cp.parent = top
            for o in lob:
                bpy.data.objects.remove(o, do_unlink=True)
    scene = bpy.context.scene
    scene.render.engine = "BLENDER_EEVEE"
    scene.render.resolution_x = 1600
    scene.render.resolution_y = 1600
    world = bpy.data.worlds.new("w")
    world.color = (0.55, 0.57, 0.6)
    scene.world = world
    sun = bpy.data.objects.new("sun", bpy.data.lights.new("sun", "SUN"))
    sun.data.energy = 4.0
    sun.rotation_euler = (math.radians(45), 0, math.radians(30))
    scene.collection.objects.link(sun)
    cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
    cam.data.type = "ORTHO"
    nb, nl = max(len(bodies), 1), max(len(locos), 1)
    cam.data.ortho_scale = max(nb, nl) * GAP * 1.05
    cx, cy = (nl - 1) * GAP / 2, -(nb - 1) * GAP / 2
    d = 40
    cam.location = (cx + d * 0.55, cy - d * 0.6, d * 0.55)
    look = Vector((cx, cy, 0.5)) - Vector(cam.location)
    cam.rotation_euler = look.to_track_quat("-Z", "Y").to_euler()
    scene.collection.objects.link(cam)
    scene.camera = cam
    scene.render.filepath = preview
    bpy.ops.render.render(write_still=True)
    print("PREVIEW", preview)
