# pilot サービス（AIサーバー）

操縦士の LLM を動かすサービス。受付の `pilot-mcp` と、推論の `pilot-llama`（llama-server ＋ モデル）の2つのコンテナでできている。

## サービスの設定

| 項目 | 値（仮） |
| --- | --- |
| 場所 | asia-southeast1（シンガポール。東京では Cloud Run の GPU が使えない） |
| コンテナ | 受付の `pilot-mcp`（CPU だけ）と、横に置く `pilot-llama`（GPU の L4 を付ける。GPU を付けられるのは1つのコンテナだけ） |
| 大きさ | 2つ合わせて 4 vCPU・16GB 以上（L4 を使うときの下限）。例：`pilot-mcp` に 1 vCPU・1GB、`pilot-llama` に 3 vCPU・15GB |
| 台数 | 最小0、最大1（GPU の枠に合わせる） |
| 1台が同時に受ける数 | 16（llama-server の `-np` に合わせる） |
| 料金の方式 | インスタンス単位（GPU を使うときはこの方式だけ）。ゾーンの冗長化はなし（安い方） |
| 起動の順番 | `pilot-llama` の `/health` が答えてから、`pilot-mcp` が受け付ける（コンテナの起動の順番と、起動の確認を設定する） |
| 入口 | 認証あり。サービスアカウント `game-run` だけが呼べる |
| サービスアカウント | `pilot-run`（ログを書く権限だけ） |

## pilot-mcp（受付）

- 公式の MCP の Go SDK を使い、`/mcp` で MCP を受ける（Streamable HTTP。セッションを持たない形）
- MCP とは別に `GET /health` を出す。`pilot-llama` の `/health` が 200 なら 200
- 受けた中身を `pilot-llama`（127.0.0.1:8399）の `/v1/chat/completions` にそのまま渡す。指示文と戦況の組み立ては、今と同じくリポジトリの `agent/llm_brain.gd` だけで行い、ここでは作り直さない
- 同じ頭脳は同じ枠に回す：頭脳の番号から枠の番号（0〜15）を決め、llama-server の `id_slot` で指定する。変わらない前半の計算を使い回すため
- 混みすぎたらすぐ断る：枠が全部使われていて、2秒以上待たせそうなら、待たせずに「混んでいる」と返す。試合サーバーはすぐ「えっと…」にする
- ログは1件ごとに1行の JSON（試合の番号、頭脳の番号、推論の時間、結果）。プロンプトの中身は書かない

### 道具 `pilot_decide`

| 入力 | 型 | 中身 |
| --- | --- | --- |
| `messages` | 配列 | system（変わらない前半）と user（戦況）。`LlmBrain` が組み立てたもの |
| `grammar` | 文字列 | 出力を縛る文法（GBNF） |
| `max_tokens` | 整数 | 答えの長さの上限 |
| `temperature` | 数 | 答えのばらつき |
| `match_id` | 文字列 | 試合の番号（game-host が付ける） |
| `brain_key` | 文字列 | 頭脳の番号（system の中身のハッシュ。game-host が付ける） |
| `deadline_ms` | 整数 | これを過ぎたら答えを捨てる |

| 出力（structuredContent） | 型 | 中身 |
| --- | --- | --- |
| `content` | 文字列 | モデルの答え（`{"intent":…,"skill":…,"say":…}` の文字列） |
| `match_id`・`brain_key` | 文字列 | 入力と同じ値。game-host が照らし合わせる |
| `infer_ms` | 整数 | 推論にかかった時間 |

時間切れ、混みすぎ、`pilot-llama` が答えないときは、道具の結果を `isError` にして理由（`timeout`・`busy`・`unavailable`）を返す。入力と出力の型は `internal/pilotproto/` の1か所だけで決める。

組み立て画面での先読み（変わらない前半を先に読ませる道具 `pilot_prepare`）は、リポジトリの `feature/llm-prompt-tuning` の先読みの仕組みが取り込まれてから足す。

## pilot-llama（推論）

| 項目 | 値 |
| --- | --- |
| もとにするイメージ | 公式の llama-server の CUDA 版（`ghcr.io/ggml-org/llama.cpp` の server-cuda。版を固定する） |
| 足すもの | モデル `Qwen3.5-2B-Q4_K_M.gguf`。イメージを作るときに、`tools/fetch_llm.ps1`（リポジトリの）と同じ配布元から取り、SHA256（`aaf42c8b7c3cab2bf3d69c355048d4a0ee9973d48f16c731c0520ee914699223`）を照らし合わせる |
| 待ち受け | 127.0.0.1:8399（同じ台の中だけ） |
| 主な設定 | すべての層を GPU に載せる、同時に答える数 `-np 16`、文脈の長さは1つの枠あたり4096（合計 `-c 65536`） |

## 何人分まで答えられるか

- 見積もりでは、L4 1台で同時に約40の頭脳まで（以前に調べた、L4 で 2B クラスのモデルを動かした例からの推定。段階 C6 で測る）
- LLM で動かすのは人間の席だけ（CPU の席は仮の頭脳）。`game` の同時の試合は最大4（仮）なので、多くても 4×6＝24 の頭脳で、1台に収まる見込み
- 足りなくなったら `pilot` の最大台数を上げる。Cloud Run は台を選んで送れないので、前半の使い回しが効きにくくなるが、答えは返る

## テスト（go test）

- 偽の llama-server で、受けた中身をそのまま渡し、答えを `pilot_decide` の形で返す
- 番号（`match_id`・`brain_key`）がそのまま返る
- 混みすぎたら `busy`、時間切れなら `timeout` を返す
- `/health` が `pilot-llama` の状態を反映する
