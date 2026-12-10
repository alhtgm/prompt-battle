# PHOTON EDGE（高エネルギーソード）

EXモードの人型メカ MECH_Vanguard（`art_source/mecha_vanguard/`）が持つ近接武器です。
ゲームでは、これを刀身の平らな面で縦に2枚へ割れるようにした **PHOTON EDGE TWIN**（`photon_edge_twin.*`）を使います（下の「PHOTON EDGE TWIN」）。
参考画像（`reference/photon_edge_ref.png`）の輪郭と発光の模様を測り、Blender のスクリプトで硬い面のモデルとして組みました。
ゲームでは `assets/models/mecha/photon_edge.glb` を使います。EXモードの人型メカは元の剣 `WEAPON_EnergyBlade` を隠し、これを右手に持ちます。

## ファイル

| ファイル | 中身 |
|---|---|
| `photon_edge.blend` | Blender のプロジェクト（部品・材質・Grip_Point） |
| `photon_edge.fbx` | ゲームエンジン向け（部品と材質。前 -Z・上 +Y で書き出し） |
| `photon_edge.glb` | Godot 向け（同じ内容） |
| `renders/` | 確認用の画像（正面・背面・側面・斜め 45 度・柄の拡大・刀身の拡大・横向き・一覧 `sheet.png`・ゲームの中 `ingame_*.png`） |
| `reference/` | 参考画像と、剣を水平に直して 4 倍に拡大したもの（輪郭を測るのに使った） |
| `scripts/` | 作り直し用のスクリプト |

## 大きさと向き

- 全長 2.3 m（刀身の先から柄頭まで）。メカの身長は約 3 m、握りは長さ 0.33 m・太さ 0.074 m で、メカの手 2 つ分
- 原点は `Grip_Point`（握る位置。鍔の根元の首輪のすぐ後ろ、手 1 つ分の中心）。手に付けるときはここを手の取り付け口に合わせる
- Blender：刀身の先が +Y、刃の上側（`Guard_Left` の側）が +Z、刀身の平らな面が ±X
- FBX と glTF（Godot）：刀身の先が -Z、刃の上側が +Y

## 部品

刀身と柄は別々の親に分けてあります。演出で刀身だけを伸ばす・消す・光らせることができます。

- `PHOTON_EDGE`（一番上の空）
  - `Grip_Point`（握る位置の空）
  - `Blade_Root`（刀身の親。原点は刀身の根元。Y 方向に縮めれば刀身が根元へ引っ込む）
    - `Blade_Core`：刀身の基本形。芯・上下の装甲帯・重ね装甲・発光を区切るリブ・ボルト
    - `Blade_Energy`：刀身の発光部分。先端の結晶・溝の中の発光の筋・細い発光の切れ目・根元の発光口
    - `Blade_Edge`：刀身の外周の刃（上下）
  - `Hilt_Root`（柄の親）
    - `Guard_Left` / `Guard_Right`：鍔の上側・下側（角と、刀身の根元へのびるひれ）。原点はコアの中心なので、回せば鍔が開く
    - `Energy_Core`：鍔の中央の円いコア（六角の白銀の枠・強く光る芯・両面のレンズ）
    - `Handle`：首輪（ガンメタル）と、段の付いたグリップ（黒）
    - `Handle_End`：柄頭（白銀の輪と尖り、発光の輪）
    - `Mechanical_Details`：鍔のまわりのピストン・ボルト・排気口

断面はどの部品も面取りした多面体です（外周は薄く、内側は厚い）。刃先と角は鋭く尖らせてあります。

## 材質

| 材質 | 用途 |
|---|---|
| `M_Armor_WhiteSilver` | 白銀の金属（金属らしさ 0.9）。重ね装甲・刃・角・面取り |
| `M_SubArmor_Gunmetal` | ダークガンメタル。装甲帯・鍔の本体・首輪 |
| `M_Frame_BlackMetal` | 黒い金属。芯・リブ・排気口 |
| `M_Grip_BlackRubber` | 黒いつや消しのゴム。グリップ |
| `M_Energy_Blade_Cyan` | シアンの発光。発光の筋・結晶の面取り・柄頭の輪 |
| `M_Energy_Blade_White` | 青白い発光。結晶の面・発光口 |
| `M_Energy_Core` | 強く光るシアン。コア |

発光は発光用の材質だけに付けてあり、金属の材質は光りません。

## 作り直す手順

1. 参考画像を水平に直して切り出し、`up.py` で 4 倍に拡大する（DGX Spark の Real-ESRGAN）
2. `blender -b --python scripts/photon_build.py -- <出力先> [全長 m]` で組み立て、.blend / .fbx / .glb を書き出す。
   輪郭の点は拡大した参考画像のピクセルの座標で書いてあるので、形を直すときはその点を動かす
3. `blender -b photon_edge.blend --python scripts/photon_render.py -- <出力先> [サンプル数]` で確認用の画像を撮る

## 注意

- 参考画像は斜めから見た 1 枚なので、平らな面の模様は両面同じにしてあります
- ゲームの試走場（映り込む空がない）では、金属らしさを抑えて表示します（`view/arena3d/mech3d_view.gd`）。そのため Blender の画像より白っぽく見えます
- ゲームでは剣を体の前に構えて持ちます（構えと攻撃の動きは `art_source/mecha_vanguard/README.md` の「ゲームでの動き」）

## PHOTON EDGE TWIN（縦に割れて双剣になる）

暴走モードで、剣が縦に割れて左右の手の双剣になります。`scripts/twin_split.py` で PHOTON EDGE から作ります。

- どの部品も刀身の平らな面（厚みの真ん中、x = 0）で切り、切り口をふさいで発光の材質 `M_Energy_Seam` を付けた。割れた2枚はどちらも元と同じ輪郭の、厚みが半分の剣になる
- 2枚の間に 4 mm のすき間があり、合わせているときも輪郭に沿って切り口の光が細い線で見える（割れる剣だとわかる）
- 部品：`PHOTON_EDGE_TWIN` → `Grip_Point`（握る位置）、`Half_A`（右手。`Blade_Root_A` の下に刀身、`Hilt_Root_A` の下に柄）、`Half_B`（暴走で左手へ移る。同じく `_B`）
- 原点・向きは PHOTON EDGE と同じ（刀身の先が -Z、刃の上側が +Y、原点が握る位置）
- 作り直す：`blender -b photon_edge.blend --python scripts/twin_split.py -- <出力先> [render]`。書き出した `photon_edge_twin.glb` を `assets/models/mecha/` にコピーする
- 確認用の画像：`renders/twin_combined.png`（合わせた姿）、`renders/twin_split.png`・`renders/twin_split_edge.png`（割れた姿）
