# PHOTON TWINBLADE（両刃の剣）

EXモードの人型メカ MECH_Vanguard（`art_source/mecha_vanguard/`）が持つ近接武器です。真ん中に持ち手、前後に刃がある両刃の剣（ツインブレード）。
PHOTON EDGE（`art_source/photon_edge/`）と同じ作り（白銀の重ね装甲・ガンメタルの装甲帯・シアンの発光の溝とリブ・先端の結晶・鍔のエネルギーコア・段の付いた黒いグリップ）で、Blender のスクリプトで組み立てました。
ゲームでは `assets/models/mecha/photon_twinblade.glb` を使います。

暴走モードでは、持ち手の真ん中の継ぎ目で前後に外れて片刃の剣 2 本（双剣）になり、刃先から赤い光の刃が伸びます。

## ファイル

| ファイル | 中身 |
|---|---|
| `photon_twinblade.blend` | Blender のプロジェクト |
| `photon_twinblade.fbx` | ゲームエンジン向け（前 -Z・上 +Y で書き出し） |
| `photon_twinblade.glb` | Godot 向け（同じ内容） |
| `renders/` | 確認用の画像（横から `twinblade_side.png`・持ち手の拡大 `twinblade_grip.png`・外れた姿 `twinblade_split.png`） |
| `scripts/twinblade_build.py` | 組み立てて書き出すスクリプト |

## 大きさと向き

- 全長 3.04 m（片側の刃先まで 1.52 m）。メカの身長は約 3 m
- 原点は `Grip_Point`（持ち手の真ん中。右手で握る位置）
- Blender：前の刃の先が +Y、刃の上側が +Z、刀身の平らな面が ±X。glTF（Godot）：前の刃の先が -Z、刃の上側が +Y
- 後ろの刃は、前の刃を刃の上側の軸（Blender の Z）まわりに 180 度回した点対称の形

## 部品

- `PHOTON_TWINBLADE`（一番上の空）
  - `Grip_Point`（持ち手の真ん中）
  - `Half_A`（前の半分。原点は持ち手の真ん中の継ぎ目）
    - `Grip_Point_A`（片刃の剣として持つときの握る位置。真ん中から 0.17 m）
    - `Blade_Root_A` → `Blade_Core_A`（芯・装甲帯・重ね装甲・リブ・ボルト）、`Blade_Energy_A`（結晶・発光の筋・発光口）、`Blade_Edge_A`（外周の刃）
    - `Hilt_Root_A` → `Guard_A`（鍔・角・ピストン・排気口）、`Energy_Core_A`（鍔のコア）、`Handle_A`（継ぎ目・グリップ・首輪）
    - `Energy_Ext_A`（暴走で伸びる光の刃の親の空。原点が刃先で、ゲームが刃の向きに伸ばす。長さ 0.85 m）→ `Ext_Core_A`（白く熱い芯）、`Ext_Aura_A`（外の光の殻）。どちらも UV 付きのなめらかなレンズ形で、ゲームが `fx_energy_blade.gdshader` を付ける
  - `Half_B`（後ろの半分。同じく `_B`）

継ぎ目の真ん中の面（外れたときに見える面）には発光の材質 `M_Energy_Seam` を付けてあります。

## 材質

PHOTON EDGE と同じ材質（`M_Armor_WhiteSilver`・`M_SubArmor_Gunmetal`・`M_Frame_BlackMetal`・`M_Grip_BlackRubber`・`M_Energy_Blade_Cyan`・`M_Energy_Blade_White`・`M_Energy_Core`）に、
継ぎ目の切り口 `M_Energy_Seam` と、光の刃 `M_Energy_Ext`（赤い発光）を足した。

## 作り直す手順

`blender -b --python scripts/twinblade_build.py -- <出力先> [render]` で組み立てて .blend / .fbx / .glb を書き出す（render を付けると確認用の画像も撮る）。
書き出した `photon_twinblade.glb` を `assets/models/mecha/` にコピーする。大きさ（刃・グリップ・鍔の位置）はスクリプトの先頭の定数で変えられる。

## ゲームでの使い方

- ふだん：持ち手の真ん中を右手で握り、体の右横で車輪のように回して振る（構えと攻撃は `art_source/mecha_vanguard/README.md` の「ゲームでの動き」）
- 暴走：持ち手の真ん中で外れ、`Half_A` は右手の中で `Grip_Point_A` まで滑り、`Half_B` は回って刃を前へ向けて左手へ移る。外れる間は外れた口どうしを赤い光の糸がつなぎ、外れ終わると刃先から光の刃が伸びる
