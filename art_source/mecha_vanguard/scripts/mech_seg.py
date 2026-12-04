"""Blender（画面なし）：部位分けの確かめ。面を部位ごとの色で塗り、正面・左・背面・斜め前から撮る。
blender -b --python mech_seg.py -- <mesh.obj|glb> <out.png>
"""
import math
import os
import sys

import bpy
import numpy as np
from mathutils import Vector

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import mech_rig  # noqa: E402

argv = sys.argv[sys.argv.index("--") + 1:]
src, out = argv[:2]
bpy.ops.wm.read_factory_settings(use_empty=True)
if src.endswith(".obj"):
    bpy.ops.wm.obj_import(filepath=src)
else:
    bpy.ops.import_scene.gltf(filepath=src)
o = [x for x in bpy.context.scene.objects if x.type == "MESH"][0]
me = o.data
nf = len(me.polygons)
cen = np.empty(nf * 3)
me.polygons.foreach_get("center", cen)
cen = cen.reshape(-1, 3)
cen = (np.asarray(o.matrix_world)[:3, :3] @ cen.T).T + np.asarray(o.matrix_world)[:3, 3]
g = np.stack([cen[:, 0], cen[:, 2], -cen[:, 1]], axis=1)  # Blender → glTF
label = mech_rig.classify(g)
names = list(mech_rig.PART_COLORS)
me.materials.clear()
for n in names:
    m = bpy.data.materials.new(n)
    m.use_nodes = True
    m.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (*mech_rig.PART_COLORS[n], 1)
    me.materials.append(m)
idx = np.array([names.index(lb) for lb in label], dtype=np.int32)
me.polygons.foreach_set("material_index", idx)
me.update()
for n in names:
    print("PART", n, int((label == n).sum()))

scene = bpy.context.scene
world = bpy.data.worlds.new("w")
world.use_nodes = True
world.node_tree.nodes["Background"].inputs[1].default_value = 1.2
scene.world = world
sun = bpy.data.objects.new("sun", bpy.data.lights.new("sun", "SUN"))
sun.data.energy = 2.5
sun.rotation_euler = (math.radians(50), 0, math.radians(30))
scene.collection.objects.link(sun)
pts = [o.matrix_world @ Vector(c) for c in o.bound_box]
lo = Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts)))
hi = Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts)))
center, size = (lo + hi) / 2, max(hi - lo)
cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
cam.data.type = "ORTHO"
cam.data.ortho_scale = size * 1.1
scene.collection.objects.link(cam)
scene.camera = cam
scene.render.engine = "BLENDER_EEVEE_NEXT" if "BLENDER_EEVEE_NEXT" in [e.identifier for e in bpy.types.RenderSettings.bl_rna.properties["engine"].enum_items] else "BLENDER_EEVEE"
scene.render.resolution_x, scene.render.resolution_y = 480, 600
files = []
for name, az in (("front", 0), ("left", 90), ("back", 180), ("q34", -35)):
    a = math.radians(az)
    d = Vector((math.sin(a), -math.cos(a), 0.0)).normalized()
    cam.location = center + d * size * 3
    cam.rotation_euler = (-d).to_track_quat("-Z", "Y").to_euler()
    f = out.replace(".png", f"_{name}.png")
    scene.render.filepath = f
    bpy.ops.render.render(write_still=True)
    files.append(f)
print("RENDERED", files)
