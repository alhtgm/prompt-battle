# Docker Desktop で開発環境を共有する

開発に使う道具を、誰の PC でも同じ版・同じ手順で動かすための仕組み。入っているのは次の4つ。

| 動かし方 | 中身 | 版 |
|---|---|---|
| `test` | 全テスト（画面なし） | Godot 4.5.1 |
| `server` | 通信対戦の専用サーバー（UDP 7350） | Godot 4.5.1 |
| `llm` | 操縦士の頭脳（llama-server、TCP 8399） | llama.cpp b12400（CPU 版）、モデル Qwen3.5-2B |
| `blender` | モデル作りのスクリプト（画面なし） | Blender 5.2.3 LTS、Python 3（numpy・Pillow） |

ゲームの画面（エディタ・試走場・観戦画面）は、今までどおり各自の PC の Godot 4.5.1 で開く。Docker の中では画面を出さない。
AI でモデルの形と色を作る部分（Hunyuan3D・Z-Image）は GPU のある Spark で動かすので、Docker には入れていない。

## 入っているもの

| ファイル | 役割 |
|---|---|
| `compose.yaml` | 4つの動かし方（`test`・`server`・`llm`・`blender`） |
| `docker/Dockerfile` | Godot 4.5.1 の Linux 版を、公式のリリースから取って SHA-512 で確かめて入れたイメージ |
| `docker/entrypoint.sh` | Godot のコンテナの入口。取り込み（`--import`）をしてから、テストかサーバーを動かす |
| `docker/llm.Dockerfile` | llama.cpp b12400 の Linux 版（公式、SHA-256 で確かめる） |
| `docker/llm-entrypoint.sh` | 頭脳のコンテナの入口。モデルを取って SHA-256 で確かめ、llama-server を起動する |
| `docker/blender.Dockerfile` | Blender 5.2.3 LTS の Linux 版（公式、SHA-256 で確かめる） |

道具の版を上げるときは、これらのファイルの版と SHA を書き換えてプルリクエストにする。全員が `docker compose build` し直せば、同じ版にそろう。

プロジェクトのフォルダはそのまま `/project` に共有する。コードはいつものエディタで直し、保存したものがすぐコンテナから見える。
`.godot`（取り込んだモデルなどのキャッシュ）は Windows の Godot と混ざらないよう、Docker の保存領域（`godot-cache`）に分けて置く。

## はじめに

1. Docker Desktop を入れて起動する
2. リポジトリを clone し、大きいファイルも取る：`git lfs pull`
   （取っていないと、モデルが「Git LFS の目印」だけのファイルになり、モデルを確かめるテストが落ちる。そのときは入口が注意を出す）
3. プロジェクトのフォルダで、イメージを作る（初回だけ。数分〜十数分）：

```powershell
docker compose --profile llm --profile tools build
```

`llm` と `blender` は使う人だけでよいので、ふだんの `docker compose up` では動かない（profile で分けてある）。名前を指定すれば動く。

## テストを回す

```powershell
docker compose run --rm test
```

- 最初の1回は、モデルなどの取り込みに時間がかかる。2回目からは変わった分だけ（取り込んだものは `godot-cache` に残る）
  - 今の main（モデルの少ない2D中心の版）：取り込みとテストで約6分
  - 3Dの機体・武器モデルが入った版（PR #31）：初回は約4時間かかった（テストそのものは約21分）。Windows のフォルダを Docker に共有すると、ファイルの読み書きが遅いため。初回だけ、時間のあるときに流しておく
- 1つのテストのファイルだけ回す：`docker compose run --rm test test --only=test_ex_mode`
- 最後に `結果：成功 N / 失敗 0` と出れば全部通った。失敗があると `[失敗]` と、確かめた内容が出る

## 通信対戦のサーバーを立てる

```powershell
docker compose up -d server
```

- UDP の 7350 番で待ち受ける。みんなは自分のゲームの「通信対戦」から、サーバーを立てた PC の IP アドレスと 7350 番でつなぐ
- 記録を見る：`docker compose logs -f server`（`プロンプトバトルのサーバーを起動しました（ポート 7350）` と出ていれば待ち受けている）
- 止める：`docker compose down`
- 別の PC からつなぐときは、Windows のファイアウォールで UDP 7350 の受信を許す

## 操縦士の頭脳（llama-server）を動かす

```powershell
docker compose up -d llm
```

- 初回は、モデル（Qwen3.5-2B、約1.3GB）を Docker の保存領域（`llm-models`）に取る。2回目からは取らない
- 記録を見る：`docker compose logs -f llm`（`listening on http://0.0.0.0:8399` と出れば使える）
- ゲームから使うには、プロジェクトに `data/llm.local.json` を作り、自分で llama-server を起動せずにこのサーバーへつなぐようにする（このファイルは Git に入らない）：

```json
{ "external_server": true, "external_label": "Docker の頭脳", "host": "127.0.0.1", "port": 8399 }
```

- 別のモデルを使う：`$env:LLM_MODEL="lfm-jp"; docker compose up -d llm`（`qwen2b` / `qwen0.8b` / `lfm-jp`。tools/fetch_llm.ps1 と同じもの）
- 止める：`docker compose stop llm`
- CPU だけで動くので、GPU で動かすより遅い。速さを比べるときは各自の PC の llama-server と同じ条件か確かめる

## Blender でモデル作りのスクリプトを動かす

`blender -b`（画面なし）に続く引数をそのまま渡す。プロジェクトのフォルダは `/project` なので、パスはプロジェクトからの相対で書く。

```powershell
docker compose run --rm blender --version
docker compose run --rm blender --python art_source/chassis/chassis_build_blender.py -- art_source/chassis/config_example.json out/chassis
```

- 各スクリプトの使い方は、そのファイルの先頭のコメントに書いてある
- Blender の外で画像をいじるときは：`docker compose run --rm --entrypoint python3 blender スクリプト.py`
- 書き出したファイルは、プロジェクトのフォルダにそのまま残る

## そのほか

- コンテナの中で操作する：`docker compose run --rm test bash`（`godot --headless --path . ...` をそのまま打てる）
- 取り込みだけやり直す：`docker compose run --rm test import`
- キャッシュを消して最初からやり直す：`docker compose down -v`
- Godot の版を変えるときは `docker/Dockerfile` の `GODOT_VERSION` を変えて `docker compose build`（チームの版は CLAUDE.md の「技術」に合わせる）
- 起動のときに出る `libfontconfig.so.1: cannot open shared object file` は、画面なしでは使わない部品なので気にしなくてよい
