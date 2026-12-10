# モデルを AI で作ってゲームに入れる手順（Spark ＋ Blender ＋ Godot）

機体のパーツ（胴体・足回り・武器・スキル・障害物など）の3Dモデルを、文 → 参考画像 → 3D → 仕上げ → ゲームの順に作る手順。
チームのだれでも、自分の Claude Code に「この手順で○○のモデルを作って」と頼めば同じことができるように書いてある。
置き方・向き・大きさの決まりは `docs/models.md`、Docker の使い方は `docs/docker.md`。

## 全体の流れ

| 段 | すること | どこで | 道具 |
|---|---|---|---|
| 1 | 作りたいものを英語の文（プロンプト）にする | 手元 | `*_prompts.json` |
| 2 | 文から参考画像を描かせ、良いものを選ぶ | Spark（GPU） | `pb3d img`（Z-Image-Turbo） |
| 3 | 画像から3Dの形と色を作る | Spark（GPU） | `pb3d 3d`（簡易）か `pb3d shape` ＋ `pb3d paint`（高精細） |
| 4 | 法線を焼き、向き・大きさ・取り付けの目印をそろえる | 手元の Docker | `docker compose run --rm blender ...`（Blender 5.2.3） |
| 5 | `assets/models/` に置き、テストと試走場で確かめる | 手元 | Godot 4.5.1、`tests/` |

## 準備（1回だけ）

1. **Spark に入れるようにする**：自分のアカウントで `ssh <アカウント名>@<Spark の IP アドレス>` が通ること。IP アドレスはチームの連絡で聞く
2. **モデル作りの仕組みを読めるようにしてもらう**：k-riu に頼み、`tools/spark_model_access.sh add <アカウント名>` を実行してもらう（下の「管理」）
3. Spark で、短い名前を付けておく（任意）：

```bash
echo 'alias pb3d=/home/k-riu/hunyuan3d/pb3d' >> ~/.bashrc && source ~/.bashrc
pb3d          # 使い方が出れば OK
```

4. 手元で Docker の開発環境を作っておく（`docs/docker.md`。Blender を使う）

## Spark での使い方（`pb3d`）

仕組み（`/home/k-riu/hunyuan3d`）と AI の重み（約58GB）は k-riu のホームにあり、**読むだけ**で共有している。出力は必ず**自分のホームのフォルダ**に書く（例：`~/pb3d-out/<作るもの>`）。

| 命令 | すること | 時間の目安 |
|---|---|---|
| `pb3d img <prompts.json> <出力> [seeds] [ids]` | 文から 1024px の参考画像。seed ごとに1枚（`1,2,3,4` のように並べる） | 読み込み約1分＋1枚約13秒 |
| `pb3d 3d <出力> <画像...>` | 画像から色付きの GLB（`<名前>.glb`、形だけの `<名前>_shape.glb`） | 1つ約2.5〜3分 |
| `pb3d shape <出力> <画像...>` | 形だけ（`_shape.glb`）と背景を抜いた画像（`_cut.png`） | 1つ約1.5分 |
| `pb3d paint <shape.glb> <cut.png> <出力> <名前> [下を切る割合]` | 約4万面に減らし、8方向から 2048px の色・金属・粗さを塗る。法線を焼く用の `<名前>_high.glb` も残す | 1つ数分 |
| `pb3d post preview <入力> <確認.jpg>` | 4方向から見た確認用の絵 | すぐ |
| `pb3d mv` / `pb3d prep` | 人型メカのように、正面・背面など複数の絵から形を作る（`art_source/mecha_vanguard/README.md`） | |
| `pb3d py <スクリプト>` | 自分で書いたスクリプトを同じ環境で動かす | |

- 面の数を変える：`HY3D_TARGET_FACES=8000 pb3d 3d ...`（既定より少なく・多く）
- 初回だけ、背景を抜く部品（`~/.u2net/u2net.onnx`、約170MB）を自分のホームに取ってくる
- GPU は研究室の共有。始める前に `nvidia-smi` で、ほかの大きな計算が動いていないか見る。操縦士の頭脳（llama-server、約2.5GB）は常に動いているが、気にしなくてよい
- 長くかかるときは `tmux` の中で動かす（ssh が切れても止まらない）

### プロンプトの書き方

`{"_style": "...{subject}...", "<id>": "<作るものの説明>", ...}` の形の JSON。`_style` は共通の画風（さびた鉄・荒い質感）で、`{subject}` に各 id の説明が入る。共通の画風は Spark の `/home/k-riu/hunyuan3d/parts_prompts.json`、これまでのものは `art_source/chassis/*_prompts.json` にある。

- **「robot」と書かない**：脚の付いたロボット全体を描いてしまう
- **胴体に「vehicle chassis」と書かない**：車輪を足してしまう。「sitting directly flat on the ground」がよく効く
- 1つの部品だけを、白い背景の真ん中に、少し斜め上から描かせる。「nothing else」で余計な物を減らす
- 同じ文でも seed で大きく変わる。4〜8枚描かせて選ぶ

### 出てきた3Dのくせ

- Hunyuan3D の出力は、画像の正面が **+Z** を向く。ゲームは **+X が前**なので、仕上げで回す（yaw）
- 画像の地面の影を、薄い板として形に焼き込むことがある → `paint` の「下を切る割合」（例：0.02〜0.3）で切る
- 対称な部品を2つ組で作ることがある（脚など）→ 1つだけ残す

## 手元で仕上げる（Blender）

Spark の出力を手元へ持ってくる（PowerShell、プロジェクトのフォルダで）：

```powershell
scp -r <アカウント名>@<Spark の IP アドレス>:pb3d-out/<作るもの> work/
```

`work/` は Git に入れない作業用のフォルダ。仕上げは Docker の Blender で動かす（パスはプロジェクトからの相対）：

```powershell
# 法線を焼き、色・金属・粗さ・法線をまとめた GLB にする
docker compose run --rm blender --python art_source/chassis/bake_blender.py -- work/<名前>.obj work/<名前>_high.glb work/<名前>_baked.glb
# 武器：向き・大きさ・取り付けの目印をそろえ、色を機体に合わせる
docker compose run --rm blender --python art_source/chassis/weapon_build_blender.py -- work/<名前>_baked.glb assets/models/chassis/weapon_<名前>.glb <yaw>
```

| 作るもの | 仕上げのスクリプト | 置き場所 |
|---|---|---|
| 胴体・足回り | `art_source/chassis/chassis_build_blender.py`（設定は `config_example.json` の形） | `assets/models/chassis/` |
| 武器 | `art_source/chassis/weapon_build_blender.py` | `assets/models/chassis/weapon_*.glb` |
| ブースター | `art_source/chassis/booster_build_blender.py` | `assets/models/chassis/booster.glb` |
| 人型メカ・光の剣・ビット | `art_source/<名前>/scripts/`（各フォルダの README.md） | `assets/models/mecha/` など |

各スクリプトの引数は、ファイルの先頭のコメントに書いてある。新しい種類の部品は、いちばん近いスクリプトを写して作る。

## ゲームに入れて確かめる

1. 決まった名前で `assets/models/...` に置く（`docs/models.md` の決まり：+X が前、+Y が上、取り付けの目印など）
2. テスト：`docker compose run --rm test`（モデルを確かめるテストは `test_part_models.gd`・`test_chassis_models.gd` など）
3. 見た目：手元の Godot で試走場（`view/arena3d/sandbox_3d.tscn`）を開き、付いた姿・向き・大きさ・色を見る
4. `.glb` と画像は Git LFS。ブランチを切ってコミットし、プルリクエストにする。作り方（プロンプト・seed・yaw・切った割合）は `docs/models.md` に1段落書き足す

## Claude Code への頼み方の例

> `docs/model-pipeline.md` の手順で、武器「ハンマー」のモデルを作ってゲームに入れて。Spark のアカウントは a-ryo。参考画像は8枚描いて、選ぶ前に見せて。

- Claude Code は、Spark へ ssh で命令を送り、画像を手元に持ってきて見せ、Blender と Godot で仕上げて確かめる
- 画像を選ぶ・見た目を決めるところは、人が決める（Claude Code に「見せて」と頼む）

## 気をつけること

- Hunyuan3D-2.1 の使用許諾は、EU・英国・韓国での使用と、その出力の利用を除いている
- Spark はほかの研究にも使う共有の計算機。長い計算は夜にまとめるなど、ほかの人に配慮する
- 共有している仕組みは読むだけ。仕組みそのものを直したいときは k-riu に頼む

## 管理（k-riu のアカウントで行う）

- **メンバーを足す・外す**（手元のプロジェクトのフォルダから）：

```powershell
scp tools/spark_model_access.sh k-riu@<Spark の IP アドレス>:/tmp/
ssh k-riu@<Spark の IP アドレス> "bash /tmp/spark_model_access.sh add <アカウント名>"
ssh k-riu@<Spark の IP アドレス> "bash /tmp/spark_model_access.sh list"
```

  外すときは `remove`。読めるのは `~/hunyuan3d`・AI の重み（`~/.cache/huggingface`）・Python 本体（`~/.local/share/uv`）だけで、ホームのほかのフォルダは見えない
- **`pb3d` を入れ直す**：`scp tools/spark_pb3d.sh k-riu@<Spark の IP アドレス>:hunyuan3d/pb3d` のあと `chmod 755 ~/hunyuan3d/pb3d`
- `~/hunyuan3d` のスクリプトは、どのアカウントから動かしても自分の置き場所を基準に探すように直してある（2026-12-11。元は `~/hunyuan3d/.bak_20261211/`）
