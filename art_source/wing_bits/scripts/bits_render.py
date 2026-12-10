"""Blender（画面なし）：翼の羽根（ビット）を暗いスタジオで撮る（横・斜め・背・取り付け台）。
blender -b wing_bits.blend --python bits_render.py -- <out_dir> [samples]
.blend は保存しない。
"""
import math
import os
import sys

import bpy
from mathutils import Vector

argv = sys.argv[sys.argv.index("--") + 1:]
out_dir = argv[0]
samples = int(argv[1]) if len(argv) > 1 else 64
os.makedirs(out_dir, exist_ok=True)
scene = bpy.context.scene
root = bpy.data.objects["WING_BIT"]
rack = bpy.data.objects["WING_RACK_L"]
for ob in scene.objects:
    if ob.type == "EMPTY":
        ob.hide_render = True

world = bpy.data.worlds.new("w")
world.use_nodes = True
bg = next((n for n in world.node_tree.nodes if n.type == "BACKGROUND"), None)
if bg is None:
    bg = world.node_tree.nodes.new("ShaderNodeBackground")
    wo = next((n for n in world.node_tree.nodes if n.type == "OUTPUT_WORLD"), None) or world.node_tree.nodes.new("ShaderNodeOutputWorld")
    world.node_tree.links.new(bg.outputs[0], wo.inputs["Surface"])
bg.inputs[0].default_value = (0.012, 0.014, 0.022, 1)
bg.inputs[1].default_value = 1.0
scene.world = world


def area(name, loc, energy, color, size, target):
    ld = bpy.data.lights.new(name, "AREA")
    ld.energy = energy
    ld.color = color
    ld.size = size
    o = bpy.data.objects.new(name, ld)
    o.location = loc
    o.rotation_euler = (Vector(target) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()
    scene.collection.objects.link(o)
    return o


cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
scene.collection.objects.link(cam)
scene.camera = cam
scene.render.engine = "CYCLES"
scene.cycles.device = "CPU"
scene.cycles.samples = samples
scene.cycles.use_denoising = True
scene.view_settings.view_transform = "AgX"
looks = [i.identifier for i in scene.view_settings.bl_rna.properties["look"].enum_items]
scene.view_settings.look = "AgX - Punchy" if "AgX - Punchy" in looks else "None"

try:
    if hasattr(scene, "compositing_node_group"):
        ng = bpy.data.node_groups.new("glow", "CompositorNodeTree")
        ng.interface.new_socket("Image", in_out="OUTPUT", socket_type="NodeSocketColor")
        scene.compositing_node_group = ng
        rl = ng.nodes.new("CompositorNodeRLayers")
        out = ng.nodes.new("NodeGroupOutput")
    else:
        scene.use_nodes = True
        ng = scene.node_tree
        rl = ng.nodes.get("Render Layers") or ng.nodes.new("CompositorNodeRLayers")
        out = ng.nodes.get("Composite") or ng.nodes.new("CompositorNodeComposite")
    glare = ng.nodes.new("CompositorNodeGlare")
    for key, val in (("Type", "Fog Glow"), ("Threshold", 1.0), ("Size", 0.55), ("Strength", 0.7)):
        if key in glare.inputs:
            try:
                glare.inputs[key].default_value = val
            except Exception as ex:
                print("GLARE_INPUT", key, ex)
    if hasattr(glare, "glare_type"):
        glare.glare_type = "FOG_GLOW"
    ng.links.new(rl.outputs["Image"], glare.inputs["Image"])
    ng.links.new(glare.outputs["Image"], out.inputs[0])
except Exception as ex:
    print("GLARE_SKIPPED", ex)


def shoot(name, az, el, dist, target, lens=50, res=(900, 1400)):
    a, e = math.radians(az), math.radians(el)
    d = Vector((math.sin(a) * math.cos(e), -math.cos(a) * math.cos(e), math.sin(e)))
    tgt = Vector(target)
    cam.location = tgt + d * dist
    cam.rotation_euler = (-d).to_track_quat("-Z", "Y").to_euler()
    cam.data.lens = lens
    scene.render.resolution_x, scene.render.resolution_y = res
    scene.render.filepath = os.path.join(out_dir, name + ".png")
    bpy.ops.render.render(write_still=True)
    print("SHOT", scene.render.filepath, flush=True)


mid = (0, 0.71, 0)
for ob in [rack] + list(rack.children_recursive):
    ob.hide_render = True
area("key", (2.5, -1.5, 2.5), 300, (1.0, 0.98, 0.95), 1.0, mid)
area("fill", (-2.5, -1.0, 0.5), 50, (0.75, 0.85, 1.0), 2.0, mid)
area("rim_a", (1.5, 3.0, 1.5), 300, (0.45, 0.65, 1.0), 1.0, mid)
area("rim_b", (-1.5, 3.0, 1.5), 300, (0.45, 0.65, 1.0), 1.0, mid)


def softbox(name, loc, size, strength):
    bpy.ops.mesh.primitive_plane_add(size=1, location=loc)
    o = bpy.context.active_object
    o.scale = size
    o.rotation_euler = (Vector(mid) - Vector(loc)).to_track_quat("Z", "Y").to_euler()
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    for n in list(nt.nodes):
        nt.nodes.remove(n)
    em = nt.nodes.new("ShaderNodeEmission")
    em.inputs[1].default_value = strength
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    nt.links.new(em.outputs[0], out.inputs[0])
    o.data.materials.append(m)
    o.visible_camera = False
    o.visible_shadow = False


softbox("sb_l", (3.0, 0.7, 1.0), (1.0, 3.0, 1), 1.6)
softbox("sb_r", (-3.0, 0.7, 1.0), (1.0, 3.0, 1), 1.6)
softbox("sb_t", (0.0, 0.7, 3.0), (3.0, 1.0, 1), 1.0)
shoot("bit_side", 90, 8, 2.4, mid, res=(1600, 800))
shoot("bit_34", 130, 22, 2.2, mid, res=(1600, 1000))
shoot("bit_top", 180, 70, 2.2, mid, res=(1600, 1000))
print("RENDER_DONE")
