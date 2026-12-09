"""Blender (background): build one weapon part for 3Dbattle as weapon_<name>.glb.

blender -b --python weapon_build_blender.py -- <baked.glb> <out.glb> <yaw_deg> [ant_body.jpg] [spin_from] [roll_deg] [pitch_deg] [squash]

Game axes (glTF): front +X, up +Y, right +Z. The weapon points forward (+X).
Writes mesh "weapon" with its back face at x=0, bottom at y=0, centred on z, and length along x = 1, and an empty "tip"
at the centre of the front-most vertices (where sparks, flames and bullets come out).
spin_from (0-1, optional): the part in front of this fraction of the length is split off as mesh "spin" (a drill bit that
turns around the x axis); its origin is on the turning axis.
"""
import math
import os
import sys

import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Vector

argv = sys.argv[sys.argv.index("--") + 1:]
src, out = argv[0], argv[1]
yaw = float(argv[2]) if len(argv) > 2 else 0.0
ant_tex = argv[3] if len(argv) > 3 else ""
spin_from = float(argv[4]) if len(argv) > 4 and argv[4] else 0.0
roll = float(argv[5]) if len(argv) > 5 else 0.0
pitch = float(argv[6]) if len(argv) > 6 else 0.0
squash = float(argv[7]) if len(argv) > 7 else 1.0  # 高さだけ縮める倍率（背の高すぎる板を低くする）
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
o.name = o.data.name = "weapon"

# 向き：Hunyuan3D の正面（Blender の -Y）を、ゲームの前（+X）から yaw だけ回した向きへ。roll・pitch は寝ている形を起こす
o.data.transform(Matrix.Rotation(math.radians(90 + yaw), 4, "Z"))
if roll:
    o.data.transform(Matrix.Rotation(math.radians(roll), 4, "X"))
if pitch:
    o.data.transform(Matrix.Rotation(math.radians(pitch), 4, "Y"))
if squash != 1.0:
    o.data.transform(Matrix.Diagonal((1.0, 1.0, squash, 1.0)))
co = verts(o)
lo, hi = co.min(axis=0), co.max(axis=0)
o.data.transform(Matrix.Scale(1.0 / (hi[0] - lo[0]), 4))
co = verts(o)
lo, hi = co.min(axis=0), co.max(axis=0)
# 後ろの面を x=0、底を z=0（ゲームの y）、左右（Blender の y）は真ん中に
o.data.transform(Matrix.Translation(Vector((-lo[0], -(lo[1] + hi[1]) / 2, -lo[2]))))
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
        gain = (np.asarray(mean_target) / np.maximum(px[mask, :3].mean(axis=0), 1e-3)) ** 0.5
        px[:, :3] = np.clip(px[:, :3] * gain, 0, 1)
        img.pixels.foreach_set(px.ravel())
        img.update()
    for n in nt.nodes:
        if n.type == "TEX_IMAGE" and n.image:
            if n.image.size[0] > TEX:
                n.image.scale(TEX, TEX)
            n.image.pack()

# 先：いちばん前（+x）の 3% にある頂点の中心
co = verts(o)
hi = co.max(axis=0)
front = co[co[:, 0] > hi[0] - 0.03]
tip = Vector((hi[0], front[:, 1].mean(), front[:, 2].mean()))
e = bpy.data.objects.new("tip", None)
e.location = tip
bpy.context.scene.collection.objects.link(e)
marks = [e]
print("TIP game", [round(tip.x, 3), round(tip.z, 3), round(-tip.y, 3)])

# 回る部分（ドリルの刃）：spin_from より前を切り離す。回る軸は先の高さ・左右を通る x の向き
if spin_from > 0.0:
    bm = bmesh.new()
    bm.from_mesh(o.data)
    geom = bm.verts[:] + bm.edges[:] + bm.faces[:]
    bmesh.ops.bisect_plane(bm, geom=geom, plane_co=(spin_from, 0, 0), plane_no=(1, 0, 0))
    bm.to_mesh(o.data)
    bm.free()
    bpy.context.view_layer.objects.active = o
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="DESELECT")
    bpy.ops.object.mode_set(mode="OBJECT")
    for p in o.data.polygons:
        p.select = p.center.x > spin_from
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.separate(type="SELECTED")
    bpy.ops.object.mode_set(mode="OBJECT")
    spin = [x for x in bpy.context.selected_objects if x != o][0]
    spin.name = spin.data.name = "spin"
    axis = Vector((spin_from, tip.y, tip.z))
    spin.data.transform(Matrix.Translation(-axis))
    spin.location = axis
    marks.append(spin)
    print("SPIN axis game", [round(axis.x, 3), round(axis.z, 3), round(-axis.y, 3)])

bpy.ops.object.select_all(action="DESELECT")
for x in [o] + marks:
    x.select_set(True)
bpy.ops.export_scene.gltf(filepath=out, export_format="GLB", use_selection=True,
                          export_image_format="JPEG", export_jpeg_quality=88, export_yup=True)
print("EXPORTED", out)
