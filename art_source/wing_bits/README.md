# 背中の羽根（ビット）

EXモードの人型メカ MECH_Vanguard の背中の翼を、1 枚ずつ飛ばせる羽根（ビット）に作り直したもの。
元の翼は AI で作った形で、羽根同士が溶け合って左右それぞれ 1 つの塊だったので、同じ並び（左右 3 枚ずつ）で Blender のスクリプトで作り直した。
ゲームでは `assets/models/mecha/wing_bit.glb` と `wing_rack_l.glb` を使う。EXモードの人型メカは元の翼 `BACKPACK_Wing_L/R` を隠し、取り付け台と羽根を付ける。

## ゲームでの動き（見た目だけ。試合の結果は変えない）

- F キー（EXモードで手で運転しているとき）で、羽根 6 枚が翼から後ろ・上へ離れて飛び立つ。CPU の EX 機体は、相手が 16 m 以内に来ると自動で飛ばす
- 羽根は相手のまわりを回りながら、先端からビームを撃つ（1 枚あたり約 1.1 秒ごと）。先端に光が集まる溜め（約 0.22 秒）→ 一瞬で伸びる白い芯の光線 → 細くなって消える、の順。当たった所に閃光・火花・輪・煙・照明が出て、画面が少し揺れる。飛んでいる間は後ろへ青い噴射の炎を出す（view/arena3d/thruster_fx.gd）
- 6 秒たつと翼へ戻り、4 秒待つと次に飛ばせる。計器に「F 背中のビットを飛ばす（使える／攻撃中／戻り中／待ち）」と出る
- 動きは `view/arena3d/wing_bits.gd`、取り付けは `view/arena3d/mech3d_view.gd`、キーは `view/arena3d/sandbox_3d.gd`

## ファイル

| ファイル | 中身 |
|---|---|
| `wing_bits.blend` | Blender のプロジェクト（羽根 1 枚と左の取り付け台） |
| `wing_bit.glb` / `.fbx` | 羽根 1 枚 |
| `wing_rack_l.glb` / `.fbx` | 左の翼の取り付け台（右は左右を反転して使う） |
| `renders/` | 確認用の画像（羽根の横・斜め・上、ゲームの中の待機・飛び立ち・攻撃） |
| `scripts/` | 作り直し用のスクリプト（`hs_tools.py` は PHOTON EDGE と同じ作り方の道具） |

## 羽根（wing_bit）

- 全長 1.42 m。原点は根元（取り付け口）。Blender では先端が +Y、背（上側）が +Z、平らな面が ±X。glTF（Godot）では先端が -Z
- 先端の空 `Muzzle_Point` からビームを撃つ
- 部品：`Bit_Body`（胴）、`Bit_Armor`（重ね装甲と背の小翼）、`Bit_Emitter`（先端の発射口と発光の筋）、`Bit_Thruster`（根元の噴射口）、`Bit_Details`（ボルトと腹のひれ）
- 材質は PHOTON EDGE と同じ（白銀・ダークガンメタル・黒い金属・シアンの発光）

## 取り付け台（wing_rack_l）

- メカの座標（Blender：前 -Y、上 +Z、左 +X）でそのまま置いてある。ゲームでは骨 `wing_L` / `wing_R` に付けるので、ブーストで翼を広げると羽根も一緒に動く
- 空 `Mount_A`（外の長い羽根）・`Mount_B`（内の長い羽根）・`Mount_C`（上の短い羽根）が、羽根を付ける位置・向き・大きさ。
  空の Y（glTF では -Z）が羽根の先の向き、大きさが羽根の倍率（A 1.39、B 1.24、C 0.54）。位置を直すときは `wing_bits_build.py` の `MOUNTS` を変える

## 作り直す手順

1. `blender -b --python scripts/wing_bits_build.py -- <出力先>` で組み立て、.blend / .glb / .fbx を書き出す
2. `blender -b wing_bits.blend --python scripts/bits_render.py -- <出力先> [サンプル数]` で確認用の画像を撮る
3. `wing_bit.glb` と `wing_rack_l.glb` を `assets/models/mecha/` へコピーする
