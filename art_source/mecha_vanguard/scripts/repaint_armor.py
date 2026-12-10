"""Blender（画面なし）：主装甲（M_Armor）の画像を塗り直す。AI の色塗りのまだら模様を、白い装甲板・黒い骨組みのすっきりした塗り分けにする。
blender -b MECH_Vanguard.blend --python repaint_armor.py -- <textures_dir> [save]

1. 頂点ごとに「元の色の明るさ」「外を向いているか（部品の芯から外へ向く面は装甲板）」「くぼみか」を測る
2. 機体の表面に沿って何度もならし（まだらを消す）、白にする量を部品ごとにそろえる
3. 白と黒の境目までの距離（m）を求め、境目に細い溝（パネルライン）、黒い側の少し内側にシアンの発光線を引く
4. くぼみの影（AO）と角の明るさを足して、色・金属らしさ・粗さ・発光の画像を焼く（法線マップは元のまま）
save を付けると、M_Armor の画像を差し替えて .blend を保存し、.glb と .fbx を書き出す
"""
import math
import os
import sys

import bmesh  # noqa: F401  （Blender の中でだけ動く）
import bpy
import numpy as np

argv = sys.argv[sys.argv.index("--") + 1:]
tex_dir = argv[0]
do_save = len(argv) > 1 and argv[1] == "save"
SIZE = 2048

# 塗り分けの決まり
SMOOTH_ITER = 70          # まだらを消すならしの回数
WHITE_FRAC = 0.45         # 部品ごとの白の割合（目安）
WHITE_FRAC_PART = {"BACKPACK_Backpack": 0.3, "BODY_Body_Pelvis": 0.42, "HEAD_Head": 0.55}
W_LUM, W_OUT, W_CAV = 0.55, 0.45, 0.6
DIST_CLAMP = 0.2          # 境目までの距離を測る上限（m）
GAP = 0.007               # 溝の半分の幅（m）
GLOW_AT = 0.035           # 発光線の位置（境目から黒い側へ m）
GLOW_W = 0.009            # 発光線の半分の幅（m）
PANEL_SCALE = 2.6         # 白い板の中のパネルの分割線の数（1 m あたり）
PANEL_LINE = 0.012        # パネルの分割線の太さ（間隔に対する割合）
GLOW_GATE = 0.5           # 発光線を途切れさせる割合（大きいほど短い線になる）
GLOW_TOP = 0.55           # 発光線を引く所：元の発光が多い所の上位の割合

WHITE = (0.66, 0.69, 0.74)
GUN = (0.022, 0.025, 0.032)
GROOVE = (0.006, 0.006, 0.008)
CYAN = (0.25, 0.78, 1.0)


def smoothstep(x, a, b):
    t = np.clip((x - a) / (b - a), 0.0, 1.0)
    return t * t * (3 - 2 * t)


def load_pixels(name):
    im = bpy.data.images[name]
    a = np.empty(im.size[0] * im.size[1] * 4, dtype=np.float32)
    im.pixels.foreach_get(a)
    return a.reshape(im.size[1], im.size[0], 4)


src_col = load_pixels("mech_basecolor.png")
src_emi = load_pixels("mech_emission.png")
src_lum = src_col[..., :3] @ np.array([0.299, 0.587, 0.114], dtype=np.float32)
src_glow = src_emi[..., :3].max(axis=2)


def sample(img, uv):
    h, w = img.shape[:2]
    x = np.clip((uv[:, 0] % 1.0) * w, 0, w - 1).astype(np.int32)
    y = np.clip((uv[:, 1] % 1.0) * h, 0, h - 1).astype(np.int32)
    return img[y, x]


def laplace(val, ev, n, iters, lam=0.6):
    """辺でつながった頂点どうしで値をならす"""
    deg = np.bincount(ev.ravel(), minlength=n).astype(np.float32)
    deg[deg == 0] = 1
    for _ in range(iters):
        acc = np.zeros_like(val)
        np.add.at(acc, ev[:, 0], val[ev[:, 1]])
        np.add.at(acc, ev[:, 1], val[ev[:, 0]])
        val = val * (1 - lam) + lam * acc / deg[:, None] if val.ndim == 2 else val * (1 - lam) + lam * acc / deg
    return val


armor = [o for o in bpy.data.objects if o.type == "MESH" and o.data.materials and o.data.materials[0]
         and o.data.materials[0].name == "M_Armor"]
fields = {}
glow_all = []
for ob in armor:
    me = ob.data
    n = len(me.vertices)
    co_all = np.empty(n * 3, dtype=np.float32)
    me.vertices.foreach_get("co", co_all)
    co_all = co_all.reshape(n, 3)
    nor_all = np.empty(n * 3, dtype=np.float32)
    me.vertex_normals.foreach_get("vector", nor_all)
    nor_all = nor_all.reshape(n, 3)
    ev_all = np.empty(len(me.edges) * 2, dtype=np.int32)
    me.edges.foreach_get("vertices", ev_all)
    ev_all = ev_all.reshape(-1, 2)
    lv_all = np.empty(len(me.loops), dtype=np.int32)
    me.loops.foreach_get("vertex_index", lv_all)
    uv = np.empty(len(me.loops) * 2, dtype=np.float32)
    me.uv_layers.active.data.foreach_get("uv", uv)
    uv = uv.reshape(-1, 2)
    # AI の形は色の切れ目で頂点が分かれているので、同じ位置の頂点を1つにまとめてから測る（ならしが部品全体に広がるように）
    key = np.round(co_all / 1e-4).astype(np.int64)
    weld = np.unique(key, axis=0, return_inverse=True)[1]
    weld = weld.ravel()
    nw = int(weld.max()) + 1
    wc = np.bincount(weld, minlength=nw).astype(np.float32)
    co = np.stack([np.bincount(weld, weights=co_all[:, k], minlength=nw) for k in range(3)], axis=1) / wc[:, None]
    nor = np.stack([np.bincount(weld, weights=nor_all[:, k], minlength=nw) for k in range(3)], axis=1)
    nor /= np.maximum(np.linalg.norm(nor, axis=1, keepdims=True), 1e-6)
    ev = weld[ev_all]
    ev = ev[ev[:, 0] != ev[:, 1]]
    ev = np.unique(np.sort(ev, axis=1), axis=0)
    lv = weld[lv_all]
    print("WELD", ob.name, n, nw, len(ev))
    n = nw
    cnt = np.bincount(lv, minlength=n).astype(np.float32)
    cnt[cnt == 0] = 1
    lum = np.bincount(lv, weights=sample(src_lum, uv), minlength=n) / cnt
    glo = np.bincount(lv, weights=sample(src_glow, uv), minlength=n) / cnt
    # 外向き：部品の芯（主軸）から外へ向く面
    c = co.mean(axis=0)
    u, s_, vt = np.linalg.svd(co - c, full_matrices=False)
    axis = vt[0]
    rel = co - c
    rad = rel - np.outer(rel @ axis, axis)
    rad /= np.maximum(np.linalg.norm(rad, axis=1, keepdims=True), 1e-6)
    out = np.einsum("ij,ij->i", nor, rad)
    # くぼみ：隣の頂点の平均が法線の前にある
    deg = np.bincount(ev.ravel(), minlength=n).astype(np.float32)
    deg[deg == 0] = 1
    nb = np.zeros_like(co)
    np.add.at(nb, ev[:, 0], co[ev[:, 1]])
    np.add.at(nb, ev[:, 1], co[ev[:, 0]])
    nb /= deg[:, None]
    elen = np.linalg.norm(co[ev[:, 0]] - co[ev[:, 1]], axis=1)
    mean_len = max(float(elen.mean()), 1e-4)
    cav = np.einsum("ij,ij->i", nor, nb - co) / mean_len
    cav = laplace(cav.astype(np.float32), ev, n, 4)
    score = W_LUM * smoothstep(lum, 0.12, 0.55) + W_OUT * np.clip(out * 0.5 + 0.5, 0, 1) - W_CAV * np.clip(cav * 2.0, 0, 1)
    score = laplace(score.astype(np.float32), ev, n, SMOOTH_ITER)
    frac = WHITE_FRAC_PART.get(ob.name, WHITE_FRAC)
    t = float(np.quantile(score, 1.0 - frac))
    sd = score - t
    # 境目までの距離（m）≒ 値 ÷ 傾き
    dv = np.abs(sd[ev[:, 0]] - sd[ev[:, 1]]) / np.maximum(elen, 1e-5)
    grad = np.zeros(n, dtype=np.float32)
    np.add.at(grad, ev[:, 0], dv)
    np.add.at(grad, ev[:, 1], dv)
    grad = laplace(grad / deg, ev, n, 3)
    dist = np.clip(sd / np.maximum(grad, 1e-3), -DIST_CLAMP, DIST_CLAMP)
    glo_s = laplace(glo.astype(np.float32), ev, n, 25)
    fields[ob.name] = (dist[weld], glo_s[weld], out[weld])
    glow_all.append(glo_s)

glow_cut = max(float(np.quantile(np.concatenate(glow_all), 1.0 - GLOW_TOP)), 0.03)
for ob in armor:
    dist, glo_s, out = fields[ob.name]
    # 元の発光が多い所と、外を向いた面の縁に発光線を引く
    g = np.maximum(smoothstep(glo_s, glow_cut * 0.8, glow_cut * 1.4), 0.8 * smoothstep(out, 0.15, 0.55)) * smoothstep(out, -0.2, 0.3)
    me = ob.data
    if "paint" in me.color_attributes:
        me.color_attributes.remove(me.color_attributes["paint"])
    attr = me.color_attributes.new("paint", "FLOAT_COLOR", "POINT")
    data = np.zeros((len(me.vertices), 4), dtype=np.float32)
    data[:, 0] = dist / (2 * DIST_CLAMP) + 0.5
    data[:, 1] = g
    data[:, 2] = np.clip(out * 0.5 + 0.5, 0, 1)
    data[:, 3] = 1.0
    attr.data.foreach_set("color", data.ravel())
    print("PART", ob.name, len(me.vertices), "white%.2f" % float((dist > 0).mean()), "glow%.2f" % float((g > 0.5).mean()))


# ------------------------------------------------------------------ 焼くための材質
def bake_material(mode, target):
    m = bpy.data.materials.new("BAKE_" + mode)
    m.use_nodes = True
    nt = m.node_tree
    for nd in list(nt.nodes):
        nt.nodes.remove(nd)
    N = nt.nodes.new
    L = nt.links.new
    outn = N("ShaderNodeOutputMaterial")
    em = N("ShaderNodeEmission")
    L(em.outputs[0], outn.inputs["Surface"])
    at = N("ShaderNodeAttribute")
    at.attribute_name = "paint"
    sep = N("ShaderNodeSeparateColor")
    L(at.outputs["Color"], sep.inputs[0])

    def math_node(op, a, b=None, clamp=False):
        nd = N("ShaderNodeMath")
        nd.operation = op
        nd.use_clamp = clamp
        for i, v in enumerate((a, b)):
            if v is None:
                continue
            if isinstance(v, (int, float)):
                nd.inputs[i].default_value = v
            else:
                L(v, nd.inputs[i])
        return nd.outputs[0]

    def band(x, center, half, soft):
        # 1 − smoothstep(|x − center| を half から half+soft で)
        d = math_node("ABSOLUTE", math_node("SUBTRACT", x, center))
        ms = N("ShaderNodeMapRange")
        ms.interpolation_type = "SMOOTHSTEP"
        L(d, ms.inputs["Value"])
        ms.inputs["From Min"].default_value = half
        ms.inputs["From Max"].default_value = half + soft
        ms.inputs["To Min"].default_value = 1.0
        ms.inputs["To Max"].default_value = 0.0
        return ms.outputs[0]

    def step(x, a, b):
        ms = N("ShaderNodeMapRange")
        ms.interpolation_type = "SMOOTHSTEP"
        L(x, ms.inputs["Value"])
        ms.inputs["From Min"].default_value = a
        ms.inputs["From Max"].default_value = b
        return ms.outputs[0]

    # 距離（m）に戻す
    dist = math_node("MULTIPLY", math_node("SUBTRACT", sep.outputs[0], 0.5), 2 * DIST_CLAMP)
    white = step(dist, -0.0015, 0.0015)
    groove = band(dist, 0.0, GAP, 0.002)
    tc = N("ShaderNodeTexCoord")
    # 発光線は、ゆるいノイズで所々途切れさせる（全部の縁が光るとうるさい）
    gate_n = N("ShaderNodeTexNoise")
    gate_n.inputs["Scale"].default_value = 2.2
    gate_n.inputs["Detail"].default_value = 0.0
    L(tc.outputs["Object"], gate_n.inputs["Vector"])
    gate = step(gate_n.outputs["Fac"], GLOW_GATE - 0.02, GLOW_GATE + 0.02)
    glow = math_node("MULTIPLY", math_node("MULTIPLY", band(dist, -GLOW_AT, GLOW_W, 0.002), sep.outputs[1]), gate)
    # 白い板の中のパネルの分割線：部品の上下方向に一定の間隔で、まっすぐな溝を入れる
    xyz = N("ShaderNodeSeparateXYZ")
    L(tc.outputs["Object"], xyz.inputs[0])
    fr = math_node("FRACT", math_node("MULTIPLY", xyz.outputs["Z"], PANEL_SCALE))
    edge_d = math_node("MINIMUM", fr, math_node("SUBTRACT", 1.0, fr))
    panel = math_node("MULTIPLY", step(edge_d, PANEL_LINE + 0.006, PANEL_LINE), white)
    panel = math_node("MULTIPLY", panel, step(dist, 0.03, 0.05))
    groove = math_node("MAXIMUM", groove, math_node("MULTIPLY", panel, 0.75))
    # 細かい揺らぎ（物体の座標のノイズ）
    nz = N("ShaderNodeTexNoise")
    nz.inputs["Scale"].default_value = 9.0
    nz.inputs["Detail"].default_value = 4.0
    L(tc.outputs["Object"], nz.inputs["Vector"])
    noise = math_node("SUBTRACT", nz.outputs["Fac"], 0.5)

    def mix3(fac, a, b):
        mx = N("ShaderNodeMix")
        mx.data_type = "RGBA"
        L(fac, mx.inputs["Factor"])
        for sock, v in ((mx.inputs[6], a), (mx.inputs[7], b)):
            if isinstance(v, tuple):
                sock.default_value = (*v, 1.0)
            else:
                L(v, sock)
        return mx.outputs[2]

    if mode == "basecolor":
        col = mix3(white, GUN, WHITE)
        col = mix3(groove, col, GROOVE)
        col = mix3(glow, col, (0.04, 0.16, 0.24))
        # くぼみの影
        ao = N("ShaderNodeAmbientOcclusion")
        ao.samples = 16
        ao.inputs["Distance"].default_value = 0.12
        aof = step(ao.outputs["AO"], 0.0, 1.0)
        shade = N("ShaderNodeMapRange")
        L(aof, shade.inputs["Value"])
        shade.inputs["To Min"].default_value = 0.42
        shade.inputs["To Max"].default_value = 1.0
        col_ao = N("ShaderNodeMix")
        col_ao.data_type = "RGBA"
        col_ao.blend_type = "MULTIPLY"
        col_ao.inputs["Factor"].default_value = 1.0
        L(col, col_ao.inputs[6])
        L(shade.outputs[0], col_ao.inputs[7])
        col = col_ao.outputs[2]
        # 出っぱった角を少し明るく（黒い所の縁が光を拾う）
        geo = N("ShaderNodeNewGeometry")
        edge = math_node("MULTIPLY", step(geo.outputs["Pointiness"], 0.53, 0.62), 0.05)
        add = N("ShaderNodeMix")
        add.data_type = "RGBA"
        add.blend_type = "ADD"
        L(edge, add.inputs["Factor"])
        L(col, add.inputs[6])
        add.inputs[7].default_value = (1, 1, 1, 1)
        col = add.outputs[2]
        # 塗装のむら（ごくわずか）
        var = N("ShaderNodeMix")
        var.data_type = "RGBA"
        var.blend_type = "MULTIPLY"
        L(col, var.inputs[6])
        L(math_node("ADD", math_node("MULTIPLY", noise, 0.12), 1.0), var.inputs[7])
        var.inputs["Factor"].default_value = 1.0
        L(var.outputs[2], em.inputs["Color"])
    elif mode == "metallic":
        v = math_node("ADD", math_node("MULTIPLY", white, 0.2 - 0.85), 0.85)
        v = math_node("ADD", math_node("MULTIPLY", groove, -0.35), v)
        v = math_node("MULTIPLY", math_node("SUBTRACT", 1.0, glow), v)
        L(v, em.inputs["Color"])
    elif mode == "roughness":
        v = math_node("ADD", math_node("MULTIPLY", white, 0.28 - 0.42), 0.42)
        v = math_node("ADD", v, math_node("MULTIPLY", noise, 0.14))
        v = math_node("ADD", math_node("MULTIPLY", groove, 0.25), v)
        L(math_node("ADD", v, 0.0, clamp=True), em.inputs["Color"])
    elif mode == "emission":
        c = mix3(glow, (0, 0, 0), CYAN)
        L(c, em.inputs["Color"])
    tn = N("ShaderNodeTexImage")
    tn.image = target
    nt.nodes.active = tn
    return m


scene = bpy.context.scene
scene.render.engine = "CYCLES"
scene.cycles.device = "CPU"
scene.render.bake.margin = 8
scene.render.bake.use_clear = True
orig_mats = {ob.name: list(ob.data.materials) for ob in armor}
for ob in bpy.data.objects:
    ob.select_set(False)
for ob in armor:
    ob.hide_set(False)
    ob.hide_render = False
    ob.select_set(True)
bpy.context.view_layer.objects.active = armor[0]
os.makedirs(tex_dir, exist_ok=True)
images = {}
for mode in ("basecolor", "metallic", "roughness", "emission"):
    im = bpy.data.images.new("mech_" + mode, SIZE, SIZE, alpha=False, float_buffer=False)
    if mode in ("metallic", "roughness"):
        im.colorspace_settings.name = "Non-Color"
    bm = bake_material(mode, im)
    for ob in armor:
        ob.data.materials[0] = bm
    scene.cycles.samples = 24 if mode == "basecolor" else 1
    bpy.ops.object.bake(type="EMIT")
    path = os.path.join(tex_dir, f"mech_{mode}.png")
    im.filepath_raw = path
    im.file_format = "PNG"
    im.save()
    images[mode] = im
    print("BAKED", mode, path)
for ob in armor:
    for i, m in enumerate(orig_mats[ob.name]):
        ob.data.materials[i] = m
    ob.data.color_attributes.remove(ob.data.color_attributes["paint"])

if do_save:
    arm = bpy.data.materials["M_Armor"]
    nt = arm.node_tree
    bsdf = next(nd for nd in nt.nodes if nd.type == "BSDF_PRINCIPLED")
    feeds = {"Base Color": "basecolor", "Metallic": "metallic", "Roughness": "roughness", "Emission Color": "emission"}
    for sock, mode in feeds.items():
        link = next((lk for lk in nt.links if lk.to_socket == bsdf.inputs[sock]), None)
        if link is None or link.from_node.type != "TEX_IMAGE":
            print("WARN no image for", sock)
            continue
        im = images[mode]
        im.pack()
        link.from_node.image = im
    for im in list(bpy.data.images):
        if im.users == 0:
            bpy.data.images.remove(im)
    blend = bpy.data.filepath
    out_dir = os.path.dirname(blend)
    name = os.path.splitext(os.path.basename(blend))[0]
    bpy.ops.wm.save_as_mainfile(filepath=blend)
    for ob in bpy.data.objects:
        ob.select_set(False)
    bpy.ops.export_scene.fbx(filepath=os.path.join(out_dir, f"{name}.fbx"), use_selection=False,
                             object_types={"ARMATURE", "MESH"}, add_leaf_bones=False, bake_anim=True,
                             bake_anim_use_all_actions=True, bake_anim_use_nla_strips=False, path_mode="COPY",
                             embed_textures=True, axis_forward="-Z", axis_up="Y", mesh_smooth_type="FACE",
                             use_armature_deform_only=False)
    bpy.ops.export_scene.gltf(filepath=os.path.join(out_dir, f"{name}.glb"), export_format="GLB",
                              export_image_format="JPEG", export_animations=True, export_yup=True)
    print("SAVED", blend)
