"""Blender（画面なし）：PHOTON EDGE を、刀身の平らな面（厚みの真ん中、x = 0）で縦に2枚へ割れる剣 PHOTON EDGE TWIN にする。
blender -b photon_edge.blend --python twin_split.py -- <out_dir> [render]

- どの部品も x = 0 で切り、切り口をふさいで、切り口の面に発光の材質 M_Energy_Seam を付ける（合わせているときは中に隠れ、割れると光る）
- 割れた2枚は、どちらも元の剣と同じ輪郭の、厚みが半分の剣になる。Half_A（+x 側）は右手、Half_B（-x 側）は左手に持つ
- 原点は元の剣と同じ Grip_Point（握る位置）。どちらの半分も、合わせた位置のまま置く（ゲームで Half_B を左手へ動かす）
- render を付けると、合わせた姿・割れた姿の確認用の画像を out_dir/renders に撮る
"""
import math
import os
import sys

import bmesh
import bpy
from mathutils import Matrix, Vector

argv = sys.argv[sys.argv.index("--") + 1:]
OUT = argv[0]
DO_RENDER = len(argv) > 1 and argv[1] == "render"
NAME = "photon_edge_twin"
SPLIT_GAP = 0.004  # 合わせたときの2枚のすき間（m）。輪郭に沿って切り口の光が細い線で見える
os.makedirs(OUT, exist_ok=True)
scene = bpy.context.scene
dg = bpy.context.evaluated_depsgraph_get()

# 切り口の発光（割れると見える）
seam = bpy.data.materials.new("M_Energy_Seam")
seam.use_nodes = True
b = next(n for n in seam.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
b.inputs["Base Color"].default_value = (0.05, 0.4, 0.9, 1)
b.inputs["Metallic"].default_value = 0.0
b.inputs["Roughness"].default_value = 0.2
b.inputs["Emission Color"].default_value = (0.3, 0.8, 1.0, 1)
b.inputs["Emission Strength"].default_value = 3.0

src_meshes = [o for o in scene.objects if o.type == "MESH"]
src_empties = {o.name: o for o in scene.objects if o.type == "EMPTY"}
blade_root_w = src_empties["Blade_Root"].matrix_world.translation.copy()
hilt_root_w = src_empties["Hilt_Root"].matrix_world.translation.copy()
blade_parts = {"Blade_Core", "Blade_Energy", "Blade_Edge"}


def new_empty(name, loc, parent=None, size=0.1):
    e = bpy.data.objects.new(name, None)
    e.empty_display_size = size
    scene.collection.objects.link(e)
    e.location = loc
    if parent is not None:
        e.parent = parent
        e.matrix_parent_inverse = Matrix.Identity(4)
        e.location = Vector(loc) - parent.matrix_world.translation
    bpy.context.view_layer.update()
    return e


root = new_empty("PHOTON_EDGE_TWIN", (0, 0, 0), size=0.25)
grip = new_empty("Grip_Point", (0, 0, 0), root, 0.08)
halves = {}
for side, sgn in (("A", 1.0), ("B", -1.0)):
    h = new_empty("Half_" + side, (0, 0, 0), root, 0.2)
    br = new_empty("Blade_Root_" + side, blade_root_w, h, 0.15)
    hr = new_empty("Hilt_Root_" + side, hilt_root_w, h, 0.12)
    halves[side] = (sgn, h, br, hr)

made = []
for ob in src_meshes:
    ev = ob.evaluated_get(dg)
    me_src = ev.to_mesh()
    origin = ob.matrix_world.translation.copy()
    for side, (sgn, h, br, hr) in halves.items():
        bm = bmesh.new()
        bm.from_mesh(me_src)
        bm.transform(ob.matrix_world)
        geom = bm.verts[:] + bm.edges[:] + bm.faces[:]
        # 法線 (sgn, 0, 0) の側を残す
        bmesh.ops.bisect_plane(bm, geom=geom, dist=1e-6, plane_co=(0, 0, 0), plane_no=(sgn, 0, 0),
                               clear_inner=True, clear_outer=False)
        # 切り口（x = 0 の上の、片側にしか面のない辺）をふさぐ
        cut = [e for e in bm.edges if e.is_boundary and all(abs(v.co.x) < 1e-5 for v in e.verts)]
        before = set(bm.faces)
        if cut:
            bmesh.ops.holes_fill(bm, edges=cut, sides=0)
        new_faces = [f for f in bm.faces if f not in before]
        if not bm.faces:
            bm.free()
            continue
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        # 割れたあとの外へ少しずらしておく（合わせたときのすき間）
        if SPLIT_GAP > 0:
            bmesh.ops.translate(bm, verts=bm.verts, vec=(sgn * SPLIT_GAP * 0.5, 0, 0))
        me = bpy.data.meshes.new(f"{ob.name}_{side}")
        mats = list(ob.data.materials)
        for m in mats:
            me.materials.append(m)
        if new_faces:
            me.materials.append(seam)
            seam_index = len(mats)
            for f in new_faces:
                f.material_index = seam_index
        bm.transform(Matrix.Translation(-origin))
        bm.to_mesh(me)
        bm.free()
        for p in me.polygons:
            p.use_smooth = False
        o = bpy.data.objects.new(f"{ob.name}_{side}", me)
        scene.collection.objects.link(o)
        parent = br if ob.name in blade_parts else hr
        o.parent = parent
        o.matrix_parent_inverse = Matrix.Identity(4)
        o.location = origin - parent.matrix_world.translation
        made.append(o)
    ev.to_mesh_clear()

# 元の部品と空を消す
for ob in src_meshes:
    bpy.data.objects.remove(ob, do_unlink=True)
for ob in src_empties.values():
    bpy.data.objects.remove(ob, do_unlink=True)
for c in list(bpy.data.collections):
    if not c.objects and not c.children:
        bpy.data.collections.remove(c)
# 元の空を消したので、握る位置の名前を元と同じにする（作ったときは名前がぶつかって Grip_Point.001 になっている）
grip.name = "Grip_Point"
bpy.context.view_layer.update()

for o in made:
    print("PART", o.name, len(o.data.polygons), o.parent.name, [m.name for m in o.data.materials])
pts = [o.matrix_world @ v.co for o in made for v in o.data.vertices]
print("BOUNDS", [round(min(p[i] for p in pts), 4) for i in range(3)], [round(max(p[i] for p in pts), 4) for i in range(3)])

bpy.ops.wm.save_as_mainfile(filepath=os.path.join(OUT, NAME + ".blend"))
bpy.ops.export_scene.fbx(filepath=os.path.join(OUT, NAME + ".fbx"), use_selection=False, apply_unit_scale=True,
                         apply_scale_options="FBX_SCALE_ALL", axis_forward="-Z", axis_up="Y", use_mesh_modifiers=True,
                         object_types={"EMPTY", "MESH"}, add_leaf_bones=False, path_mode="AUTO", bake_space_transform=False)
bpy.ops.export_scene.gltf(filepath=os.path.join(OUT, NAME + ".glb"), export_format="GLB", export_apply=True, export_yup=True)
print("TWIN_DONE")

if DO_RENDER:
    rdir = os.path.join(OUT, "renders")
    os.makedirs(rdir, exist_ok=True)
    world = bpy.data.worlds.new("w")
    world.use_nodes = True
    bg = next(n for n in world.node_tree.nodes if n.type == "BACKGROUND")
    bg.inputs[0].default_value = (0.015, 0.018, 0.03, 1)
    scene.world = world

    def area(name, loc, energy, color, size):
        ld = bpy.data.lights.new(name, "AREA")
        ld.energy, ld.color, ld.size = energy, color, size
        lo = bpy.data.objects.new(name, ld)
        lo.location = loc
        lo.rotation_euler = (Vector((0, 0.6, 0)) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()
        scene.collection.objects.link(lo)

    area("key", (2.5, -1.5, 2.5), 400, (1, 0.97, 0.94), 2.0)
    area("rim", (-2.5, 2.0, 1.5), 300, (0.5, 0.7, 1.0), 2.0)
    cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
    scene.collection.objects.link(cam)
    scene.camera = cam
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = 48
    scene.cycles.use_denoising = True
    scene.render.resolution_x, scene.render.resolution_y = 1200, 700
    scene.view_settings.view_transform = "AgX"

    def shoot(name, loc, target):
        cam.location = loc
        cam.rotation_euler = (Vector(target) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()
        scene.render.filepath = os.path.join(rdir, name + ".png")
        bpy.ops.render.render(write_still=True)
        print("SHOT", scene.render.filepath)

    hb = halves["B"][1]
    shoot("twin_combined", (2.6, 0.55, 0.9), (0, 0.55, 0))
    # 割れた姿：Half_B を横へ離して少し傾ける
    hb.location = (-0.45, 0.0, -0.05)
    hb.rotation_euler = (0.0, 0.0, math.radians(-6))
    shoot("twin_split", (2.4, 0.4, 1.6), (-0.2, 0.55, 0))
    shoot("twin_split_edge", (0.0, -1.2, 0.9), (-0.22, 0.9, 0))
