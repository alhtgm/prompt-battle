"""Blender（画面なし）：完成した .blend を暗いスタジオで撮る（正面・側面・背面・斜め前、戦闘ポーズ）。
blender -b <MECH.blend> --python render_final.py -- <out_dir> [samples]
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
rig = next(o for o in scene.objects if o.type == "ARMATURE")
rig.hide_render = True

# 床（つやのある暗い床）
bpy.ops.mesh.primitive_plane_add(size=40, location=(0, 0, 0))
floor = bpy.context.active_object
fm = bpy.data.materials.new("floor")
fm.use_nodes = True
fb = next((n for n in fm.node_tree.nodes if n.type == "BSDF_PRINCIPLED"), None)
if fb is None:
    fb = fm.node_tree.nodes.new("ShaderNodeBsdfPrincipled")
    fo = next((n for n in fm.node_tree.nodes if n.type == "OUTPUT_MATERIAL"), None) or fm.node_tree.nodes.new("ShaderNodeOutputMaterial")
    fm.node_tree.links.new(fb.outputs[0], fo.inputs["Surface"])
fb.inputs["Base Color"].default_value = (0.012, 0.013, 0.018, 1)
fb.inputs["Roughness"].default_value = 0.38
fb.inputs["Metallic"].default_value = 0.0
floor.data.materials.append(fm)

world = bpy.data.worlds.new("w")
world.use_nodes = True
bg = next((n for n in world.node_tree.nodes if n.type == "BACKGROUND"), None)
if bg is None:
    bg = world.node_tree.nodes.new("ShaderNodeBackground")
    wo = next((n for n in world.node_tree.nodes if n.type == "OUTPUT_WORLD"), None) or world.node_tree.nodes.new("ShaderNodeOutputWorld")
    world.node_tree.links.new(bg.outputs[0], wo.inputs["Surface"])
bg.inputs[0].default_value = (0.02, 0.025, 0.04, 1)
bg.inputs[1].default_value = 1.0
scene.world = world


def area(name, loc, energy, color, size):
    ld = bpy.data.lights.new(name, "AREA")
    ld.energy = energy
    ld.color = color
    ld.size = size
    o = bpy.data.objects.new(name, ld)
    o.location = loc
    o.rotation_euler = (Vector((0, 0, 1.5)) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()
    scene.collection.objects.link(o)
    return o


area("key", (-3.0, -4.0, 4.5), 900, (1.0, 0.98, 0.95), 3.0)
area("fill", (4.0, -3.0, 2.0), 250, (0.75, 0.85, 1.0), 4.0)
area("rim_l", (-3.5, 3.5, 3.5), 700, (0.45, 0.65, 1.0), 2.0)
area("rim_r", (3.5, 3.5, 3.5), 700, (0.45, 0.65, 1.0), 2.0)
area("top", (0, 0, 7), 300, (1, 1, 1), 4.0)

cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
cam.data.lens = 50
scene.collection.objects.link(cam)
scene.camera = cam
scene.render.engine = "CYCLES"
scene.cycles.device = "CPU"
scene.cycles.samples = samples
scene.cycles.use_denoising = True
scene.render.resolution_x = 1000
scene.render.resolution_y = 1250
scene.view_settings.view_transform = "AgX"
scene.view_settings.look = "AgX - Punchy" if "AgX - Punchy" in [i.identifier for i in scene.view_settings.bl_rna.properties["look"].enum_items] else "None"

# 光のにじみ（発光部分）。Blender 5 は合成のノードを node group で持つ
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
    for key, val in (("Type", "Fog Glow"), ("Threshold", 1.0), ("Size", 0.6), ("Strength", 0.8)):
        if key in glare.inputs:
            try:
                glare.inputs[key].default_value = val
            except Exception as ex:
                print("GLARE_INPUT", key, ex)
    if hasattr(glare, "glare_type"):
        glare.glare_type = "FOG_GLOW"
    ng.links.new(rl.outputs["Image"], glare.inputs["Image"])
    ng.links.new(glare.outputs["Image"], out.inputs[0])
    print("GLARE_ON")
except Exception as ex:
    print("GLARE_SKIPPED", ex)


def shoot(name, az, el, dist, target_z=1.45, lens=50):
    a, e = math.radians(az), math.radians(el)
    d = Vector((math.sin(a) * math.cos(e), -math.cos(a) * math.cos(e), math.sin(e)))
    tgt = Vector((0, 0, target_z))
    cam.location = tgt + d * dist
    cam.rotation_euler = (-d).to_track_quat("-Z", "Y").to_euler()
    cam.data.lens = lens
    scene.render.filepath = os.path.join(out_dir, name + ".png")
    bpy.ops.render.render(write_still=True)
    print("SHOT", scene.render.filepath)


acts = {a.name: a for a in bpy.data.actions}
rig.animation_data.action = acts["Pose_Stand"]
scene.frame_set(1)
shoot("front", 0, 4, 8.0)
shoot("side", 90, 4, 8.0)
shoot("back", 180, 4, 8.0)
shoot("front_34", -35, 10, 7.5)
rig.animation_data.action = acts["Pose_Combat"]
scene.frame_set(1)
shoot("combat_34", -40, 12, 7.5)
