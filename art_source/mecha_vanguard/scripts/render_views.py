"""Blender（画面なし）：1つの GLB を正面・左・背面・斜め前から撮り、横に並べた1枚にする。
blender -b --python render_views.py -- <out.png> <in.glb> [front_axis=-Y]
Blender 座標で、機体の正面は -Y 向き（glTF の +Z が正面のとき）を前提にする。
"""
import math
import sys

import bpy
from mathutils import Vector

argv = sys.argv[sys.argv.index("--") + 1:]
out, path = argv[0], argv[1]
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=path)
objs = [o for o in bpy.context.scene.objects if o.type == "MESH"]
pts = [o.matrix_world @ Vector(c) for o in objs for c in o.bound_box]
lo = Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts)))
hi = Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts)))
center = (lo + hi) / 2
size = max(hi - lo)
scene = bpy.context.scene
for o in objs:
    if not o.data.materials:
        m = bpy.data.materials.new("clay")
        m.use_nodes = True
        b = m.node_tree.nodes["Principled BSDF"]
        b.inputs["Base Color"].default_value = (0.75, 0.75, 0.78, 1)
        b.inputs["Roughness"].default_value = 0.45
        o.data.materials.append(m)
world = bpy.data.worlds.new("w")
world.use_nodes = True
world.node_tree.nodes["Background"].inputs[0].default_value = (0.18, 0.19, 0.22, 1)
world.node_tree.nodes["Background"].inputs[1].default_value = 1.0
scene.world = world
for i, (rx, rz, e) in enumerate(((50, 30, 3.0), (60, -120, 1.5), (120, 0, 2.0))):
    ld = bpy.data.lights.new(f"l{i}", "SUN")
    ld.energy = e
    lo_ = bpy.data.objects.new(f"l{i}", ld)
    lo_.rotation_euler = (math.radians(rx), 0, math.radians(rz))
    scene.collection.objects.link(lo_)
cam = bpy.data.cameras.new("cam")
cam.type = "ORTHO"
cam.ortho_scale = size * 1.1
co = bpy.data.objects.new("cam", cam)
scene.collection.objects.link(co)
scene.camera = co
scene.render.engine = "CYCLES"
scene.cycles.device = "CPU"
scene.cycles.samples = 32
scene.render.resolution_x = 640
scene.render.resolution_y = 800
scene.render.film_transparent = False
shots = []
# 正面（-Y から）、左（機体の左 = +X から見る）、背面、斜め前
for name, az in (("front", 0), ("left", 90), ("back", 180), ("q34", -35)):
    a = math.radians(az)
    d = Vector((math.sin(a), -math.cos(a), 0.12 if name == "q34" else 0.0)).normalized()
    co.location = center + d * size * 3
    co.rotation_euler = (-d).to_track_quat("-Z", "Y").to_euler()
    f = out.replace(".png", f"_{name}.png")
    scene.render.filepath = f
    bpy.ops.render.render(write_still=True)
    shots.append(f)
# 横に並べる
imgs = [bpy.data.images.load(f) for f in shots]
W, H = 640, 800
big = bpy.data.images.new("sheet", W * len(imgs), H)
px = [0.0] * (W * len(imgs) * H * 4)
for k, im in enumerate(imgs):
    p = list(im.pixels)
    for y in range(H):
        row = p[y * W * 4:(y + 1) * W * 4]
        s = (y * W * len(imgs) + k * W) * 4
        px[s:s + W * 4] = row
big.pixels = px
big.filepath_raw = out
big.file_format = "PNG"
big.save()
print("RENDERED", out)
