# MECH_Vanguard（高機動・近接戦闘型の人型メカ）

参考画像（三面図）から AI で立体の形を作り、Blender のスクリプトで部品分け・関節・骨格・材質・武器を組み立てたモデル。
`art_source/` には `.gdignore` があるので、Godot は取り込まない（ゲームで使うときは GLB か FBX をコピーする）。

## ファイル

| ファイル | 中身 |
|---|---|
| `MECH_Vanguard.blend` | Blender のプロジェクト（画像は埋め込み済み、ポーズ 2 つ） |
| `MECH_Vanguard.fbx` | ゲームエンジン向け（骨格・部品・画像の埋め込み・ポーズ） |
| `MECH_Vanguard.glb` | Godot 向け（同じ内容） |
| `textures/` | 主装甲の画像（色・金属らしさ・粗さ・発光・法線、2048） |
| `renders/` | 確認用の画像（正面・側面・背面・斜め前・戦闘ポーズ） |
| `scripts/` | 作り直し用のスクリプト |

## 大きさと向き

- 身長は約 3 m、足の裏が原点の高さ。Blender では正面が -Y、上が +Z、機体の左が +X
- FBX は前 -Z・上 +Y で書き出し

## 部品（コレクションと名前）

名前は `<分類>_<部位>[_L|_R]`。各部品は別のオブジェクトで、原点はその部品が回る関節にある。

- HEAD：`HEAD_Head`（顔・センサー・アンテナ）
- BODY：`BODY_Body_Chest`、`BODY_Body_Pelvis`、`BODY_Core`（エネルギーコア）、`BODY_CoreFrame`
- SHOULDER：`SHOULDER_Shoulder_L/R`
- ARM：`ARM_UpperArm_L/R`、`ARM_ForeArm_L/R`、`ARM_Hand_L/R`
- LEG：`LEG_Thigh_L/R`、`LEG_Shin_L/R`、`LEG_Foot_L/R`
- BACKPACK：`BACKPACK_Backpack`、`BACKPACK_Wing_L/R`。ゲームの EXモードでは翼を隠して、飛ばせる羽根（`art_source/wing_bits/`）に替える
- WEAPON：`WEAPON_EnergyBlade`（取り外せる。骨 `weapon_socket` だけに付いている）。ゲームの EXモードでは隠して、専用の剣 PHOTON EDGE（`art_source/photon_edge/`）を持たせる
- FRAME：関節（玉の関節・肘と膝の蝶番・発光の輪）、内部フレームの芯、腿とすねのピストン

## 骨格（24 本）

`root` → `pelvis` → `spine` → `chest` → `neck` → `head`、`chest` → `backpack` → `wing_L/R`、
`chest` → `clavicle_L/R` → `upper_arm_L/R`（肩）→ `forearm_L/R`（肘）→ `hand_L/R`（手首）、`hand_R` → `weapon_socket`、
`pelvis` → `thigh_L/R`（股関節）→ `shin_L/R`（膝）→ `foot_L/R`（足首）。

- 腕と脚の骨は Z 軸が正面を向くように回してあり、X 軸まわりの回転で前後に振る（肘・膝の曲げも X 軸）
- 各部品は担当の骨に重み 1 で付けてある（固い部品なので変形しない）。武器を替えるときは `weapon_socket` に付け替える
- ポーズ（アクション）：`Pose_Stand`（立ち姿）、`Pose_Combat`（剣を構えた姿）

## ゲームでの動き（EXモード、見た目だけ）

骨は Blender のポーズ（アクション）を使わず、`view/arena3d/mech3d_view.gd` が毎フレーム決める。
右腕と脚は目標の位置へ骨を合わせる（2 本の骨の逆運動学）。姿勢の表は `view/arena3d/mech_moves.gd`、攻撃の進み方は `mech_combo.gd`。

- 構え：右足を前に半身で腰を落とし、剣先を少し上げて前へ向ける。速く走ると腰を落として大きく前傾し、剣を右の腰へ下げて腕を大きく振り、踵を高く蹴り上げる。ブーストでは前へのめって剣を後ろへ引く
- 歩き：1 周期で進む距離を速さに合わせ、地面に着いている足を体の速さで後ろへ動かす（足が滑らない）。坂や段では足ごとに地面の高さへ合わせる。
  その場で向きを変えるときは足踏みする。加速で前へ、減速で後ろへ体重が移り、曲がると内へ傾く。空中では膝を抱え、着地で沈み込む
- 通常攻撃（J／左クリック）：縦切り（0.5 秒）→ 横切り（0.55 秒）→ 回転切り（0.95 秒、体ごと 1 回転）。どの段も大きく振りかぶって一瞬溜め、一気に振って深く振り抜く。振っている途中で押すと次の段へつながり、
  0.55 秒押さなければ 1 段目に戻る。回転切りの後は 0.6 秒のスキ（試走場では手の運転が止まる）。届くと振りが一瞬止まり（ヒットストップ）、当たった所が光る
- 発光：装甲・関節の輪・コア・羽根のシアンはゆっくり脈打ち（2.4 秒周期）、ブーストと攻撃の間は強く光り、剣が当たった瞬間はもう一段光る（刀身の光は剣の軌跡と一緒に強まる）

## 材質

| 材質 | 用途 |
|---|---|
| `M_Armor` | 主装甲。外を向いた装甲板は白（光沢の塗装）、内側・くぼみは黒いガンメタル。境目に細い溝、黒い側にシアンの発光線、白い板に上下方向のパネルの分割線。法線マップで細部 |
| `M_SubArmor_Gunmetal` | 剣の中央の溝 |
| `M_Frame_BlackMetal` | 内部フレーム・握り |
| `M_Joint_DarkGrey` | 関節 |
| `M_Emission_Cyan` | 発光（関節の輪・コア・剣の刃先） |
| `M_Weapon_Silver` | 剣の刃・関節のふた・ピストン |

## 作り方（作り直す手順）

1. 参考画像の正面図・背面図を切り出し、`prep_mv.py` で 4 倍に拡大して背景を消す（DGX Spark）
2. `gen_mv.py`（Hunyuan3D-2mv）で正面と背面の 2 枚から形を作る（種 1、細かさ 512）
3. `paint_mech.py`（Hunyuan3D-2.1 の色塗り、9 万面、2048 の画像）で色を塗る
4. `bake_blender.py` で細かい形を法線マップに焼き込む
5. `back_project.py` で背面図を背中側の面に投影して色を直す
6. `make_maps.py` で色から材質の画像（金属らしさ・粗さ・発光）を作る
7. `mech_build.py` で部品分け・関節・骨格・材質・武器・ポーズを組み立て、.blend / .fbx / .glb を書き出す（部位の境目の決まりは `mech_rig.py`）
8. `render_final.py` で確認用の画像を撮る
9. `repaint_armor.py` で主装甲を塗り直す（AI の色塗りのまだら模様を、白い装甲板・黒い骨組み・溝・発光線のすっきりした塗り分けにする）。
   `blender -b MECH_Vanguard.blend --python scripts/repaint_armor.py -- textures save` で、画像を焼き、.blend を保存し、.glb / .fbx を書き出す。
   書き出した .glb は `assets/models/mecha/mech_vanguard.glb` にコピーする

## 注意

- 形は AI が作ったため、表面に少し溶けたような柔らかさがある。商用の主役機にするなら、装甲の面を手で整え直す（リトポロジーとハードサーフェスの作り直し）とよい
- 部品の境目は面ごとに分けたので、切り口がぎざぎざ。関節の部品で隠しているが、大きく動かすと隙間が見えることがある。翼の小さな破片が脚のそばに残っている所もある
- 背中の色は背面図を投影して足したもので、正面ほど細かくない
- Hunyuan3D のライセンスは EU・英国・韓国では使えない（作った形も含む）。月間 100 万人を超える利用には別の契約が要る
