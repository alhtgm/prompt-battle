"""Blender（画面なし）：参考画像の背面図を、後ろを向いた面に投影して色の画像へ焼き込む。
blender -b --python back_project.py -- <mesh.obj> <base.jpg> <back_rgba.png> <out.png> [size]
AI の色塗りは正面の絵だけを見るので、背中側が暗くなる。背面図を正射影で貼り、後ろ向きの度合いで混ぜる。
"""
import sys

import bpy
import numpy as np

argv = sys.argv[sys.argv.index("--") + 1:]
obj_path, base_path, back_path, out_path = argv[:4]
size = int(argv[4]) if len(argv) > 4 else 2048

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.wm.obj_import(filepath=obj_path)
o = bpy.context.selected_objects[0]
me = o.data

# 背面図の、機体が写っている範囲（画素）
back = bpy.data.images.load(back_path)
w, h = back.size
px = np.empty(w * h * 4, dtype=np.float32)
back.pixels.foreach_get(px)
alpha = px.reshape(h, w, 4)[:, :, 3]  # 行 0 が画像の下
rows = np.where(alpha.max(axis=1) > 0.5)[0]
cols = np.where(alpha.max(axis=0) > 0.5)[0]
iy0, iy1, ix0, ix1 = rows.min(), rows.max(), cols.min(), cols.max()

# 頂点（glTF 座標：x, y）→ 背面図の UV。背面から見ると機体の左（+x）が画像の左
co = np.empty(len(me.vertices) * 3)
me.vertices.foreach_get("co", co)
co = co.reshape(-1, 3)
gx, gy = co[:, 0], co[:, 2]
u = (ix0 + (gx.max() - gx) / (gx.max() - gx.min()) * (ix1 - ix0)) / w
v = (iy0 + (gy - gy.min()) / (gy.max() - gy.min()) * (iy1 - iy0)) / h
uv_back = me.uv_layers.new(name="back_proj")
li = np.empty(len(me.loops), dtype=np.int64)
me.loops.foreach_get("vertex_index", li)
uv_back.data.foreach_set("uv", np.stack([u[li], v[li]], axis=1).ravel())
base_uv = me.uv_layers[0].name

# 焼き込み用の材質：元の色と背面図を、後ろ向きの度合い（法線の Blender +Y）で混ぜて発光として出す
mat = bpy.data.materials.new("proj")
mat.use_nodes = True
nt = mat.node_tree
for n in list(nt.nodes):
    nt.nodes.remove(n)
out = nt.nodes.new("ShaderNodeOutputMaterial")
emit = nt.nodes.new("ShaderNodeEmission")
mix = nt.nodes.new("ShaderNodeMix")
mix.data_type = "RGBA"
ta = nt.nodes.new("ShaderNodeTexImage")
ta.image = bpy.data.images.load(base_path)
ua = nt.nodes.new("ShaderNodeUVMap")
ua.uv_map = base_uv
tb = nt.nodes.new("ShaderNodeTexImage")
tb.image = back
ub = nt.nodes.new("ShaderNodeUVMap")
ub.uv_map = "back_proj"
geo = nt.nodes.new("ShaderNodeNewGeometry")
sep = nt.nodes.new("ShaderNodeSeparateXYZ")
mr = nt.nodes.new("ShaderNodeMapRange")
mr.inputs["From Min"].default_value = 0.15
mr.inputs["From Max"].default_value = 0.6
mul = nt.nodes.new("ShaderNodeMath")
mul.operation = "MULTIPLY"
nt.links.new(ua.outputs["UV"], ta.inputs["Vector"])
nt.links.new(ub.outputs["UV"], tb.inputs["Vector"])
nt.links.new(geo.outputs["Normal"], sep.inputs["Vector"])
nt.links.new(sep.outputs["Y"], mr.inputs["Value"])
nt.links.new(mr.outputs["Result"], mul.inputs[0])
nt.links.new(tb.outputs["Alpha"], mul.inputs[1])
nt.links.new(mul.outputs["Value"], mix.inputs["Factor"])
nt.links.new(ta.outputs["Color"], mix.inputs[6])
nt.links.new(tb.outputs["Color"], mix.inputs[7])
nt.links.new(mix.outputs[2], emit.inputs["Color"])
nt.links.new(emit.outputs["Emission"], out.inputs["Surface"])
me.materials.clear()
me.materials.append(mat)

dst = bpy.data.images.new("baked", size, size, alpha=False)
tn = nt.nodes.new("ShaderNodeTexImage")
tn.image = dst
nt.nodes.active = tn
me.uv_layers.active = me.uv_layers[base_uv]
scene = bpy.context.scene
scene.render.engine = "CYCLES"
scene.cycles.device = "CPU"
scene.cycles.samples = 1
bpy.context.view_layer.objects.active = o
o.select_set(True)
bpy.ops.object.bake(type="EMIT", margin=8)
dst.filepath_raw = out_path
dst.file_format = "PNG"
dst.save()
print("BACK_BAKED", out_path, (ix0, ix1, iy0, iy1))
