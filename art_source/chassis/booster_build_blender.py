"""Blender (background): build the twin booster for 3Dbattle as booster.glb.

blender -b --python booster_build_blender.py -- <baked.glb> <out.glb> [yaw_deg] [ant_body.jpg]

Game axes (glTF): front +X, up +Y, right +Z. The exhaust nozzles face backward (-X).
Writes mesh "booster" (bottom at y=0, length along x = 1) and empties nozzle_0 (left, -z) / nozzle_1 (right, +z)
at the centres of the two exhaust openings, found from the rear-most vertices.
"""
import math
import os
import sys

import bpy
import numpy as np
from mathutils import Matrix, Vector

argv = sys.argv[sys.argv.index("--") + 1:]
src, out = argv[0], argv[1]
yaw = float(argv[2]) if len(argv) > 2 else 180.0
ant_tex = argv[3] if len(argv) > 3 else ""
METALLIC = 0.2
TEX = 1024


def verts(o):
    co = np.empty(len(o.data.vertices) * 3)
    o.data.vertices.foreach_get("co", co)
    return co.reshape(-1, 3)


bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=src)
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
o.name = o.data.name = "booster"

# 向き：Hunyuan3D の正面（Blender の -Y）を、ゲームの前（+X）から yaw だけ回した向きへ（180 で噴射口が後ろ）
o.data.transform(Matrix.Rotation(math.radians(90 + yaw), 4, "Z"))
co = verts(o)
lo, hi = co.min(axis=0), co.max(axis=0)
o.data.transform(Matrix.Scale(1.0 / (hi[0] - lo[0]), 4))
co = verts(o)
lo, hi = co.min(axis=0), co.max(axis=0)
o.data.transform(Matrix.Translation(Vector((-(lo[0] + hi[0]) / 2, -(lo[1] + hi[1]) / 2, -lo[2]))))
o.data.update()

# 材質：色を蟻型の平均に寄せ、金属らしさは一定の値、画像は TEX に
mean_target = None
if ant_tex and os.path.exists(ant_tex):
    img = bpy.data.images.load(ant_tex)
    px = np.empty(len(img.pixels), dtype=np.float32)
    img.pixels.foreach_get(px)
    px = px.reshape(-1, 4)
    mean_target = px[px[:, :3].sum(axis=1) > 0.1, :3].mean(axis=0)
for slot in o.material_slots:
    nt = slot.material.node_tree
    bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    for l in list(bsdf.inputs["Metallic"].links):
        nt.links.remove(l)
    bsdf.inputs["Metallic"].default_value = METALLIC
    links = bsdf.inputs["Base Color"].links
    if links and mean_target is not None and links[0].from_node.type == "TEX_IMAGE":
        img = links[0].from_node.image
        px = np.empty(len(img.pixels), dtype=np.float32)
        img.pixels.foreach_get(px)
        px = px.reshape(-1, img.channels)
        mask = px[:, :3].sum(axis=1) > 0.1
        gain = (np.asarray(mean_target) / np.maximum(px[mask, :3].mean(axis=0), 1e-3)) ** 0.7
        px[:, :3] = np.clip(px[:, :3] * gain, 0, 1)
        img.pixels.foreach_set(px.ravel())
        img.update()
    for n in nt.nodes:
        if n.type == "TEX_IMAGE" and n.image:
            if n.image.size[0] > TEX:
                n.image.scale(TEX, TEX)
            n.image.pack()

# 噴射口：いちばん後ろ（-x）の 6% にある頂点を、左右（Blender の y の正負）に分けた中心
co = verts(o)
lo = co.min(axis=0)
rear = co[co[:, 0] < lo[0] + 0.06]
marks = []
for i, side in enumerate((1.0, -1.0)):  # Blender の +y はゲームの -z（左）
    pts = rear[rear[:, 1] * side > 0]
    if len(pts) == 0:
        continue
    c = Vector(((pts[:, 0].min()), pts[:, 1].mean(), pts[:, 2].mean()))
    e = bpy.data.objects.new(f"nozzle_{i}", None)
    e.location = c
    bpy.context.scene.collection.objects.link(e)
    marks.append(e)
    print("NOZZLE", e.name, "game", [round(c.x, 3), round(c.z, 3), round(-c.y, 3)])

# 原点を形の中心へ（爆発の部品は原点から飛ぶので）
co = verts(o)
c = Vector(((co.min(axis=0) + co.max(axis=0)) / 2).tolist())
o.data.transform(Matrix.Translation(-c))
o.location = c
bpy.ops.object.select_all(action="DESELECT")
for x in [o] + marks:
    x.select_set(True)
bpy.ops.export_scene.gltf(filepath=out, export_format="GLB", use_selection=True,
                          export_image_format="JPEG", export_jpeg_quality=88, export_yup=True)
print("EXPORTED", out)
