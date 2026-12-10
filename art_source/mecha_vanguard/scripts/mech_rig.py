"""人型メカの骨格と部位分けの決まり（AI が作った形の glTF 座標で書く。+Y が上、+Z が正面、機体の左は +X）。
mech_seg.py と mech_build.py が読む。
"""
import numpy as np

# 胴体の奥行きの中心（glTF z）。組み立てではここを 0 に寄せる
BODY_Z = 0.40
# 足の裏（glTF y）
FOOT_Y = -1.0
# 仕上がりの身長の倍率（AI の形は高さ約 2 → 約 3 m）
SCALE = 1.5

# 関節の位置（glTF 座標）。左（+x）だけ書き、右は x を反転する
J = {
    "pelvis": (0.0, 0.08, 0.40),
    "waist": (0.0, 0.22, 0.40),
    "chest": (0.0, 0.42, 0.40),
    "neck": (0.0, 0.56, 0.42),
    "head": (0.0, 0.64, 0.43),
    "head_top": (0.0, 0.80, 0.43),
    "clavicle": (0.08, 0.50, 0.40),
    "shoulder": (0.27, 0.52, 0.40),
    "elbow": (0.42, 0.31, 0.42),
    "wrist": (0.50, 0.15, 0.45),
    "hand_end": (0.53, 0.04, 0.47),
    "hip": (0.13, 0.02, 0.42),
    "knee": (0.27, -0.42, 0.46),
    "ankle": (0.38, -0.85, 0.42),
    "toe": (0.43, -0.98, 0.62),
    "backpack": (0.0, 0.45, 0.20),
    "wing": (0.14, 0.50, 0.12),
}


def j(name, side=1):
    x, y, z = J[name]
    return np.array([x * side, y, z], dtype=float)


# 部位ごとの骨（始点 → 終点）。最も近い骨の部位に面を割り当てる
def bone_segments():
    segs = {
        "Body_Pelvis": [(j("pelvis") - [0, 0.12, 0], j("waist"))],
        "Body_Chest": [(j("waist"), j("neck"))],
        "Head": [(j("neck"), j("head_top"))],
    }
    for side, s in ((1, "L"), (-1, "R")):
        segs[f"UpperArm_{s}"] = [(j("shoulder", side), j("elbow", side))]
        segs[f"ForeArm_{s}"] = [(j("elbow", side), j("wrist", side))]
        segs[f"Hand_{s}"] = [(j("wrist", side), j("hand_end", side))]
        segs[f"Thigh_{s}"] = [(j("hip", side), j("knee", side))]
        segs[f"Shin_{s}"] = [(j("knee", side), j("ankle", side))]
        segs[f"Foot_{s}"] = [(j("ankle", side), j("toe", side)), (j("ankle", side), j("ankle", side) + [0, -0.13, -0.2])]
    return segs


def seg_dist(p, a, b):
    """点の集まり p（N×3）から線分 ab までの距離"""
    ab = b - a
    t = np.clip(((p - a) @ ab) / max(ab @ ab, 1e-9), 0, 1)
    return np.linalg.norm(p - (a + t[:, None] * ab), axis=1)


def classify(c):
    """面の中心 c（N×3、glTF 座標）→ 部位名の配列"""
    n = len(c)
    label = np.empty(n, dtype=object)
    x, y, z = c[:, 0], c[:, 1], c[:, 2]
    # 1. 背中より後ろ：背部ユニットとウイング
    back = ((z < 0.22) & (y > -0.62)) | ((np.abs(x) > 0.45) & (y > 0.72))  # 肩の上の外側のとげもウイング
    core = back & (np.abs(x) < 0.13) & (y > 0.05)
    label[back & ~core & (x >= 0)] = "Wing_L"
    label[back & ~core & (x < 0)] = "Wing_R"
    label[core] = "Backpack"
    rest = label == None  # noqa: E711
    # 2. 頭（アンテナを含む）
    head = rest & (y > 0.57) & (np.abs(x) < 0.2) & (z > 0.25)
    label[head] = "Head"
    rest = label == None  # noqa: E711
    # 3. 肩の大きな装甲
    for side, s in ((1, "L"), (-1, "R")):
        sc = np.array([0.40 * side, 0.64, 0.40])
        d = np.linalg.norm((c - sc) * [1.0, 0.8, 1.2], axis=1)
        sh = rest & (d < 0.22) & (x * side > 0.2) & (y > 0.44)
        label[sh] = f"Shoulder_{s}"
    rest = label == None  # noqa: E711
    # 4. 残りは最も近い骨
    segs = bone_segments()
    names = list(segs)
    p = c[rest]
    dist = np.stack([np.min([seg_dist(p, a, b) for a, b in segs[k]], axis=0) for k in names], axis=1)
    label[rest] = np.asarray(names, dtype=object)[np.argmin(dist, axis=1)]
    return label


PART_COLORS = {
    "Head": (1.0, 0.85, 0.1), "Body_Chest": (0.9, 0.2, 0.2), "Body_Pelvis": (0.6, 0.1, 0.1),
    "Backpack": (0.3, 0.3, 0.3), "Wing_L": (0.2, 0.5, 1.0), "Wing_R": (0.1, 0.3, 0.7),
    "Shoulder_L": (0.9, 0.5, 0.1), "Shoulder_R": (0.7, 0.35, 0.05),
    "UpperArm_L": (0.2, 0.9, 0.3), "UpperArm_R": (0.1, 0.6, 0.2),
    "ForeArm_L": (0.6, 1.0, 0.6), "ForeArm_R": (0.4, 0.7, 0.4),
    "Hand_L": (1.0, 1.0, 1.0), "Hand_R": (0.8, 0.8, 0.8),
    "Thigh_L": (0.8, 0.2, 0.9), "Thigh_R": (0.5, 0.1, 0.6),
    "Shin_L": (0.2, 0.9, 0.9), "Shin_R": (0.1, 0.6, 0.6),
    "Foot_L": (0.95, 0.6, 0.7), "Foot_R": (0.7, 0.4, 0.5),
}
