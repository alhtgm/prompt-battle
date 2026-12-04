"""Blender (background) normal-map bake: high-poly shape -> painted low-poly, then export a full-PBR GLB.

blender -b --python bake_blender.py -- <low.obj> <high.glb> <out.glb> [tex_size]
The low OBJ comes from Hunyuan3D paint (<name>.obj + <name>.jpg + <name>_metallic.jpg + <name>_roughness.jpg).
"""
import os
import sys

import bpy
from mathutils import Vector

argv = sys.argv[sys.argv.index("--") + 1:]
low_path, high_path, out_path = argv[:3]
size = int(argv[3]) if len(argv) > 3 else 2048
base = os.path.splitext(low_path)[0]

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.wm.obj_import(filepath=low_path)
low = bpy.context.selected_objects[0]
bpy.ops.import_scene.gltf(filepath=high_path)
highs = [o for o in bpy.context.selected_objects if o.type == "MESH"]


def world_bounds(o):
    pts = [o.matrix_world @ Vector(c) for c in o.bound_box]
    return [tuple(round(min(p[i] for p in pts), 3) for i in range(3)), tuple(round(max(p[i] for p in pts), 3) for i in range(3))]


print("LOW", low.name, len(low.data.polygons), world_bounds(low))
print("HIGH", sum(len(h.data.polygons) for h in highs), world_bounds(highs[0]))

# 材質を組み直す：色・金属らしさ・粗さの画像と、焼き付ける法線マップ
mat = bpy.data.materials.new(os.path.basename(base))
mat.use_nodes = True
nt = mat.node_tree
bsdf = nt.nodes["Principled BSDF"]


def tex(path, non_color):
    n = nt.nodes.new("ShaderNodeTexImage")
    if path and os.path.exists(path):
        n.image = bpy.data.images.load(path)
        if non_color:
            n.image.colorspace_settings.name = "Non-Color"
    return n


col = tex(base + ".jpg", False)
nt.links.new(col.outputs["Color"], bsdf.inputs["Base Color"])
met = tex(base + "_metallic.jpg", True)
if met.image:
    nt.links.new(met.outputs["Color"], bsdf.inputs["Metallic"])
rou = tex(base + "_roughness.jpg", True)
if rou.image:
    nt.links.new(rou.outputs["Color"], bsdf.inputs["Roughness"])
nimg = bpy.data.images.new(os.path.basename(base) + "_normal", size, size, alpha=False, float_buffer=False)
nimg.colorspace_settings.name = "Non-Color"
ntex = nt.nodes.new("ShaderNodeTexImage")
ntex.image = nimg
nmap = nt.nodes.new("ShaderNodeNormalMap")
low.data.materials.clear()
low.data.materials.append(mat)

# 焼き付け：高い面数の形を選び、低い面数を作業の対象にする
scene = bpy.context.scene
scene.render.engine = "CYCLES"
scene.cycles.device = "CPU"
scene.cycles.samples = 1
bpy.ops.object.select_all(action="DESELECT")
for h in highs:
    h.select_set(True)
low.select_set(True)
bpy.context.view_layer.objects.active = low
nt.nodes.active = ntex  # 焼き先の画像
dim = max(low.dimensions)
bpy.ops.object.bake(type="NORMAL", use_selected_to_active=True, cage_extrusion=dim * 0.02,
                    max_ray_distance=dim * 0.08, margin=8)
nimg.filepath_raw = base + "_normal.png"
nimg.file_format = "PNG"
nimg.save()
nt.links.new(ntex.outputs["Color"], nmap.inputs["Color"])
nt.links.new(nmap.outputs["Normal"], bsdf.inputs["Normal"])
print("BAKED", nimg.filepath_raw)

# 低い面数だけを書き出す
for h in highs:
    bpy.data.objects.remove(h, do_unlink=True)
bpy.ops.object.select_all(action="DESELECT")
low.select_set(True)
bpy.ops.export_scene.gltf(filepath=out_path, export_format="GLB", use_selection=True,
                          export_image_format="JPEG", export_yup=True)
print("EXPORTED", out_path)
