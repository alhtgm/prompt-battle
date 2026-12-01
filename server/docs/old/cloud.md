# プロンプトバトル 設計書（クラウドのサーバー）

`docs/design.md` の「通信対戦」の続き。IPアドレスを入れてつなぐ今の形から、Edgegap に置いたサーバーでマッチングして遊べる形に進める。料金やサービスの仕様は 2026-11-19 に調べた値で、変わることがある。

**別の案**：Edgegap を使わず、試合サーバー・マッチング・AIサーバーをすべて GCP の Cloud Run に置く案を `docs/gcp-cloudrun.md` にまとめた（案B）。この文書は Edgegap を使う案（案A）。どちらにするかはチームで決める。

**この文書の言葉**：「試合」は6人で最後の1人が決まるまでの全体（`MatchSession`）、「バトル」はその中の1対1の戦い（6人なら1ラウンドで3つ同時）。企画メモと `docs/design.md` には1対1を「試合」と呼ぶ所があるが、この文書では分けて使う。LLMの計算をサーバーで行うことは「サーバー側推論」と呼び、置き場所がクラウドでも自前の機械でも使う。

## 概要

2つの段階に分けて進める。

**段階A：試合サーバーを Edgegap に置く（無料で始められる）**

- 今の画面なしのサーバー（`net/server_main.tscn`）を Edgegap に置き、Edgegap のマッチメーカーで人を集める
- 操縦士のLLMは今と同じく各プレイヤーのPCで動かす。サーバーの遠隔の頭脳（`net/remote_brain.gd`）が問い合わせを各PCへ転送する仕組みが、そのまま使える
- AIの費用はかからない（企画メモ「技術構成」の「AIの継続費用がゼロ」のまま）

**段階B：操縦士のLLMをクラウドに置く（費用がかかる。チームの合意が要る）**

- LLMを GPU のある「AIサーバー」に置き、試合サーバーから呼ぶ
- AIを呼び出す部分（pilot-caller）とAIサーバーの入口（pilot-mcp）は Go で作り、その間は MCP でやり取りする
- 良いところ：プレイヤーのPCの性能に関係なく、全員が同じ速さで答えを受け取れる（企画メモ「PCの性能差で有利不利が出ないようにする」に近づく）。PCにLLMがなくても遊べる
- 気になるところ：企画メモの「AIの継続費用がゼロ」が成り立たなくなる。段階Bに進む前に企画メモを書き換え、チームで合意する

**含めないもの**：外部観戦、アカウントとランキング、課金、Web版、モデルの追加学習

**設計の方針**

1. **試合の結果はサーバーだけが決める。** 今と同じ。
2. **`core/` と `agent/` は変えない。** クラウド用の部品は `net/`（Godot）と `services/`（Go）に新しく足す。
3. **LLMへの指示文と戦況の組み立ては `agent/llm_brain.gd` の1か所だけにする。** Go で同じものを書き直さない。プロンプトの調整が、そのままクラウドにも効く。
4. **どこかが落ちても試合は止めない。** AIが答えなければ、仮の頭脳か「えっと…」で続ける。
5. **IPアドレスでつなぐ今の形（「ホストする」を含む）は残す。** LANでの対戦と開発で使う。

## 全体構成

**段階A**

```text
プレイヤーのPC（Godot：画面 ＋ 自分の頭脳の llama-server）
   │
   ├─① HTTPS ───────────▶ Edgegap のマッチメーカー
   │                        （人を集め、サーバーを割り当てる）
   │
   └─② ENet / UDP ───────▶ Edgegap のコンテナ（1試合に1つ。プレイヤーに近い場所に立つ）
        試合のやり取りと、       └ 画面なしの Godot（試合を計算する）
        頭脳への問い合わせの転送
```

**段階B**

```text
プレイヤーのPC（Godot：画面だけ。LLMはいらない）
   │
   ├─① HTTPS ───────────▶ Edgegap のマッチメーカー
   │
   └─② ENet / UDP ───────▶ Edgegap のコンテナ（1試合に1つ）
        試合のやり取りだけ       ├ 画面なしの Godot
                                │    │③ HTTP（127.0.0.1:8400）
                                │    ▼
                                └ pilot-caller（Go。AIを呼び出す部分）
                                     │④ MCP（Streamable HTTP ＋ TLS、トークンで認証）
                                     ▼
                                AIサーバー（GPU のあるサーバー）
                                ├ pilot-mcp（Go。MCP サーバー）
                                │    │⑤ HTTP（127.0.0.1:8399）
                                │    ▼
                                └ llama-server ＋ Qwen3.5-2B（今と同じモデル）
```

## 通信のやり取り

| 区間 | 段階 | やり取りの形 | 理由 |
| --- | --- | --- | --- |
| ① クライアント → マッチメーカー | A・B | HTTPS ＋ JSON（Edgegap Gen2 の REST API） | Edgegap の仕組みをそのまま使う |
| ② クライアント ⇄ 試合サーバー | A・B | ENet / UDP（今の `net/protocol.gd`） | すでに動いている。チケットの照合だけ足す |
| ③ 試合サーバー ⇄ pilot-caller | B | HTTP/1.1 ＋ JSON（コンテナの中だけ）。llama-server と同じ形 | `LlmBrain` の `external_server` がそのまま使える。Godot 側に TLS と認証を足さずに済む |
| ④ pilot-caller ⇄ pilot-mcp | B | MCP（JSON-RPC 2.0、Streamable HTTP、HTTPS） | AIを呼ぶ口を、型の決まった1つの道具にまとめる。AIサーバーを増やしやすい |
| ⑤ pilot-mcp ⇄ llama-server | B | HTTP（AIサーバーの中だけ） | llama-server を外に出さない |

### ① マッチメーカー

- クライアントの `net/matchmaker_client.gd`（HTTPRequest ノードを使う）が、Edgegap Gen2 マッチメーカーにチケットを出す
- 流れ：チケットを作る → 一定の間隔で状態を見に行く → 状態が `HOST_ASSIGNED` になったら、割り当てられたサーバーの宛先（ホスト名と外向きのポート）に ② でつなぐ
- 最少人数まで集まらなかったチケットは `CANCELLED` になる。そのときは画面に「もう一度さがす」を出す
- サーバーを立てる場所は、Edgegap が各プレイヤーからの近さを測って決める
- マッチメーカーのトークンは、Edgegap API のトークンとは別のもので、ゲームに入れてよいと公式に書かれている。ただし Git には入れず、`data/cloud.local.json`（Git に入れない）に置く。Edgegap API のトークンは、ゲームにも Git にも入れない

### ② 試合

今の `net/protocol.gd` のまま（ENet、UDP、辞書を `var_to_bytes` にして送る）。変えるのは次のところだけ。

- `hello` に `ticket_id` を任意の項目として足す。`Protocol.VERSION` は上げない（チケットを送らないクライアントは、Edgegap では照らし合わせではじかれ、IPアドレスでつなぐ形ではそのまま入れる）。こうすると `net/protocol.gd` を変えずに済む
- Edgegap で動いているとき：
  - サーバーは `MM_TICKET_IDS` にあるチケットの人だけを入れる。IPアドレスでつなぐ形では、チケットを見ない
  - 「最初に入った人が開始する」をやめ、チケットの人が全員そろうか、待ち時間が過ぎたら始める。足りない席は今と同じく CPU で埋める
  - 入り直したときは、名前ではなくチケットIDで元の席に戻す（ほかの人が同じ名前で入って席を奪うのを防ぐ）
  - 最終順位を見せたら、待合室に戻らずにサーバーごと終わる（「置き場所」の「止まり方」）
- 段階Bでは `brain_begin` / `brain_request` / `brain_answer` を使わない（頭脳はサーバー側で動かす）

### ③ 試合サーバー ⇄ pilot-caller（段階B）

- pilot-caller は 127.0.0.1:8400 だけで待ち受け、コンテナの外には出さない
- llama-server と同じ形にする：`GET /health` と `POST /v1/chat/completions`
  - `LlmBrain` は `data/llm.json` の `external_server` で、すでにこの形のサーバーにつなげる（`tools/claude_bridge.py` と同じ使い方）
  - 問い合わせの本文は `LlmBrain` が送るものをそのまま受ける（messages、grammar、max_tokens、temperature など）
  - 答えは `{"choices":[{"message":{"content":"…"}}]}` の形で返す
- `/health` は、AIサーバーに届くときだけ 200 を返し、届かなければ 503 を返す。`LlmServer` は起動のときに `/health` が 200 になるのを待ち、待ち時間を過ぎたら「使えない」として、`LlmBrain` の中の仮の頭脳に切り替える
- pilot-caller が答えを待つ上限は、`data/llm.json` の `request_timeout_sec`（8秒）より短い7秒にする。間に合わなければ 504 を返す。`LlmBrain` はこれを失敗として扱い、「えっと…」と言って前の方針を続ける（今と同じ）
- 1つの頭脳が同時に出す問い合わせは1つだけ（`LlmBrain` がすでにそうしている）。答えはすぐ古くなるので、pilot-caller はやり直しをしない

**試合の途中でAIサーバーが落ちたとき**：`LlmServer` が `/health` を確かめるのは起動のときだけなので、途中で落ちると仮の頭脳には切り替わらず、毎回「えっと…」になる。そこで `net/cloud_brain.gd` を新しく作り、`LlmBrain` と仮の頭脳を中に持たせる。続けて何回か失敗したら、そのラウンドの間は仮の頭脳に切り替える。`agent/` のファイルは変えない。

### ④ pilot-caller ⇄ pilot-mcp（段階B、MCP）

- MCP（JSON-RPC 2.0）を Streamable HTTP で送る。HTTPS を必ず使う
- 公式の Go SDK（`github.com/modelcontextprotocol/go-sdk`）を使う。セッションを持たない形（stateless。v1.7.0 から 2026-07-28 版の仕様に対応）にして、AIサーバーが何台あっても、どのサーバーに送ってもよいようにする。設定の名前は、作るときに公式の説明で確かめる
- 認証は `Authorization: Bearer <トークン>`。トークンは Edgegap のアプリ版の環境変数（`PILOT_MCP_TOKEN`）とAIサーバーにだけ置き、Git に入れない
- 道具（tool）は `pilot_decide` の1つだけにする

**`pilot_decide` の入力**

| 名前 | 型 | 中身 |
| --- | --- | --- |
| `messages` | 配列 | system（変わらない部分）と user（戦況）。`LlmBrain` が組み立てたもの |
| `grammar` | 文字列 | 出力を縛る文法（GBNF） |
| `max_tokens` | 整数 | 答えの長さの上限 |
| `temperature` | 数 | 答えのばらつき |
| `affinity` | 文字列 | system の中身のハッシュ。同じ頭脳の問い合わせを同じサーバーの同じ枠に回し、変わらない前半部分の計算を使い回すため |
| `deadline_ms` | 整数 | これを過ぎたら答えを捨てる |

**`pilot_decide` の出力**（structuredContent）

| 名前 | 型 | 中身 |
| --- | --- | --- |
| `content` | 文字列 | モデルの答え（`{"intent":…}` の JSON の文字列） |
| `model` | 文字列 | 使ったモデル |
| `infer_ms` | 整数 | 推論にかかった時間 |

時間切れや llama-server が答えないときは、道具の結果を `isError` にして理由を返す。

- 入力と出力の型は `services/internal/pilotproto` の1か所だけで決める。Godot 側は ③ の llama-server の形しか知らないので、型を2か所で持たずに済む
- LLMに MCP の道具を何度も呼ばせる形（エージェントが道具で戦況を読みに行く形）にはしない。小さいモデルでは往復が増えて遅くなり、答えも崩れやすい。答えは今と同じく文法で縛り、1回で返させる

### ⑤ pilot-mcp ⇄ llama-server（段階B）

- 127.0.0.1 の llama-server の `/v1/chat/completions` に、受けた中身をそのまま渡す
- llama-server は 127.0.0.1 だけで待ち受ける。AIサーバーの外から届くのは、pilot-mcp の MCP の口だけ

## 置き場所（ホスティング）

### 試合サーバー：Edgegap

- 1試合に1つのコンテナ（Edgegap では「デプロイ」と呼ぶ）を立て、試合が終わったら消す
- **イメージ**：Linux 用に書き出した Godot 4.5.1 の画面なしのサーバー。段階Bでは pilot-caller の実行ファイルも同じイメージに入れる
  - 土台は Ubuntu などの長期サポート版にし、root では動かさない（Edgegap の推奨）
  - 起動の手順（`deploy/edgegap/entrypoint.sh`）：段階Bなら先に pilot-caller を起動する → サーバーを `--headless … -- --port=$ARBITRIUM_PORT_GAMEPORT_INTERNAL` で起動する
- **アプリ版の設定**
  - ポート：名前 `gameport`、7350、UDP
  - vCPU：まず 1（メモリは自動で 2GB）。負荷を測って決める
  - 試合の最大時間（Game Max Duration）：60分（仮）。Edgegap はどのデプロイも24時間で止める
  - 環境変数（段階B）：`PILOT_MCP_URL`、`PILOT_MCP_TOKEN`
- **サーバーが読む環境変数**（Edgegap が入れる）

| 変数 | 使い道 |
| --- | --- |
| `ARBITRIUM_REQUEST_ID` | デプロイの番号。これがあれば Edgegap で動いていると判断する。ログにも残す |
| `ARBITRIUM_PORT_GAMEPORT_INTERNAL` | 待ち受けるポート |
| `ARBITRIUM_DELETE_URL` / `ARBITRIUM_DELETE_TOKEN` | 自分で止まるときに呼ぶ先と、そのときに付ける鍵 |
| `MM_TICKET_IDS`、`MM_MATCH_ID` ほか `MM_*` | 入ってよいチケットと試合の番号。中身は JSON の文字列 |

- **止まり方**：次のどれかになったら `ARBITRIUM_DELETE_URL` を呼んで止まる。Edgegap から止められたとき（SIGTERM）は、そのまま終わる
  - 最終順位を見せ終わった
  - 誰も来ないまま待ち時間が過ぎた
  - 人間が全員抜けた
- 環境変数の読み取りと自分で止まる処理は `net/edgegap.gd` にまとめる

### マッチング：Edgegap のマッチメーカー（Gen2）

- 全員を6人の1チームとして集める。待ち時間が延びたら、最少人数を下げる（expansions）。足りない席は CPU で埋める
- テスト中は無料で使える

### AIサーバー（段階B）

GCP に置く場合の設計（使うサービス、VM の中のコンテナ、起動の手順、守り、監視、作る順番）は `docs/gcp.md` にまとめる。

- **本番の候補**：東京の GPU のVM 1台（AWS EC2 g6.xlarge、NVIDIA L4）。GCP を使うなら、東京にある GCE の G2（L4）でも同じ形で動く。Cloud Run の GPU は東京では使えない
- **中身**：pilot-mcp（Go）、llama-server（Linux の CUDA 版）、モデルは今と同じ Qwen3.5-2B（Q4_K_M。`tools/fetch_llm.ps1` と同じ版、同じ SHA256）
- モデルはVMのディスクに置き、起動のときに1回だけ読み込んで、あとは載せたままにする（呼べばすぐ答える）
- llama-server が同時に答える数（`-np`）は 16（仮）。文脈の長さ（`-c`）は、1つあたり今と同じ 4096 になるよう 4096×16 にする
- **試す段階の候補**（費用を抑える）

| 候補 | 費用 | 気をつけること |
| --- | --- | --- |
| チームの DGX（企画メモ「技術構成」の「開発」） | 追加の費用なし | 外からつなぐ方法（トンネルなど）と、セキュリティの確認が要る |
| Modal | 毎月30ドル分が無料 | 使わない間は0円。止まっていた後の最初の1回は起動とモデルの読み込みで待たされる。日本で L4 が使えるかは公式に書かれていない |
| GCP の新規クレジット | 300ドル分（90日） | GPU を使うには、有料アカウントへの切り替え（クレジットは残る）と GPU の枠の申請が要る。申請が通るとは限らない |
| Oracle Cloud の Always Free | ずっと無料 | CPU だけ（Arm 4コア）。動作の確認（1〜2人分）にしか使えない |

AWS の無料プランでは GPU のVMは作れない。

## 速さの見込み

段階Bで、試合サーバーが問い合わせてから、方針がクライアントの画面に届くまで。GPU の数字は推定で、まだ測っていない。段階B2 で測り、この表を書き直す。

| 区間 | 東京の GPU（L4） |
| --- | --- |
| 試合サーバー → pilot-caller（同じコンテナの中） | 1ms 未満 |
| pilot-caller ⇄ AIサーバー（MCP、往復） | 数ms〜40ms（Edgegap のサーバーが日本に立った場合） |
| 推論（Qwen3.5-2B、答えは約25トークン） | 0.2〜0.5秒（推定） |
| 方針を反映して、画面に届くまで | 最大50ms（バトルの動きを送るのは毎秒20回）＋ 回線の片道 10〜30ms |
| **合計** | **約0.3〜0.7秒（推定）** |

比べるための数字（`docs/design.md`「本番の頭脳」の実測。Ryzen 7 7735U・CPUだけ・Qwen3.5-2B）：頭脳が1つなら約2.7秒、2つ同時なら4.5〜7秒。段階Aの答えの速さは、この数字と同じく各プレイヤーのPC次第になる。

答えが速くなっても、考える回数は増えない。頭脳に問い合わせる間隔は `data/rules.json` の `think_interval_sec` で2秒と決まっている。速くなる効果は「判断が今の戦況に近くなる」こと。

## 費用（2026-11-19 に調べた値）

| もの | 料金 |
| --- | --- |
| Edgegap（試合サーバー） | 1 vCPU で1分 0.00115ドル。1試合20分なら約0.023ドル。外へ送るデータは 1GB 0.10ドル。月に1回でも使えば最低1ドル。無料トライアルあり（カード不要、使える量に上限あり） |
| Edgegap のマッチメーカー | テスト中は無料 |
| AIサーバー（g6.xlarge、東京） | 1時間およそ1.17ドル（外部サイトの価格）。つけっぱなしなら月850ドル前後。テストの時間以外は止める |
| Modal（L4） | 1秒 0.000222ドル（地域を指定すると1.15〜1.75倍）。毎月30ドル分は無料 |

段階Aだけなら、テスト中はほぼ無料で、本番でかかるのも Edgegap の使った分だけ。費用の大半は段階Bの GPU。

## 言語

| 部品 | 言語 | 理由 |
| --- | --- | --- |
| ゲーム本体・試合サーバー | GDScript | 今のまま |
| pilot-caller | Go | 1つの実行ファイルで動き、軽い。同時の処理が得意。MCP の公式 SDK がある |
| pilot-mcp | Go | サーバー側を1つの言語にそろえる |
| 追加学習と評価（将来） | Python | 学習の道具がいちばんそろっている。pilot-mcp とは分けて作る |

## 守ること

- 知らない人を試合に入れない（② のチケットの照合）
- 鍵は Git に入れない：Edgegap API のトークン、`PILOT_MCP_TOKEN`、マッチメーカーのトークン
- プレイヤーのプロンプトはLLMへの入力になる。答えは文法で縛り、バトル側が確かめる（今と同じ）
- AIサーバーが受け付けるのは `pilot_decide` だけにする。llama-server は外に出さない

## フォルダ構成（足すもの）

```text
prompt-battle/
├─ services/                 Go（.gdignore を置き、Godot に読ませない）
│  ├─ .gdignore
│  ├─ go.mod                 Go のモジュールは1つにする
│  ├─ cmd/
│  │  ├─ pilot-caller/       AIを呼び出す部分（Edgegap のコンテナの中で動く）
│  │  └─ pilot-mcp/          MCP サーバー（AIサーバーで動く）
│  └─ internal/
│     ├─ pilotproto/         道具 pilot_decide の入力と出力の型（ここだけで決める）
│     ├─ llamacompat/        llama-server と同じ形の受け口（pilot-caller が使う）
│     └─ llama/              llama-server への問い合わせ（pilot-mcp が使う）
├─ deploy/                   置き場所ごとの設定（.gdignore を置く）
│  ├─ .gdignore
│  ├─ edgegap/               Dockerfile、entrypoint.sh
│  └─ ai-server/             AIサーバーの起動の設定
├─ export_presets.cfg        Linux 用のサーバーの書き出し設定
├─ net/
│  ├─ edgegap.gd             Edgegap の環境変数を読む、自分で止まる
│  ├─ matchmaker_client.gd   マッチメーカーにチケットを出し、割り当てを待つ（クライアント）
│  ├─ cloud_agents.gd        段階B：人間の機体の頭脳をクラウドの頭脳にする
│  └─ cloud_brain.gd         段階B：LlmBrain と仮の頭脳を持ち、失敗が続いたら切り替える
├─ data/
│  ├─ cloud.json             クラウド用の数値（待ち時間、ポート、間隔など）
│  └─ cloud.local.json       マッチメーカーの宛先とトークン（Git に入れない）
├─ tests/
│  └─ test_cloud.gd          環境変数の読み取り、チケットの照合、開始の条件、頭脳の切り替え
└─ docs/
   └─ cloud.md               この文書
```

## ほかのブランチとぶつからないための決まり

- **新しいファイルで足す。** 既存のファイルで直すのは `net/server_main.gd`、`net/game_server.gd`、`net/game_client.gd`、`view/online/online_screen.gd`、`.gitignore` だけにし、変更は小さくする
- **作り始める前に、最新の main を取り込む。** main では `net/game_server.gd`、`net/protocol.gd`、`net/net_agents.gd`、`agent/llm_brain.gd`、`view/main.gd` が先に進んでいる
- **次のファイルは触らない**（2026-11-25 の時点で、ほかのブランチが書き換えている）

| ブランチ | 書き換えているファイル |
| --- | --- |
| `feature/llm-prompt-tuning` | `agent/llm_brain.gd`、`agent/llm_server.gd`、`agent/default_agents.gd`、`data/llm.json`、`tests/test_llm.gd`、`tools/llm_bench.gd`、`view/garage/garage_screen.gd` |
| `feature/spectacle` | `core/battle_sim.gd`、`core/game_data.gd`、`core/observation.gd`、`data/parts.json`、`net/protocol.gd`、`net/remote_sim.gd`、`view/main.gd`、`view/arena/` などの画面 |
| `feature/r` | `view/garage/`、`view/draft/`、`view/results/`、`view/screen_base.gd`、`view/look.gd` などの画面 |

- 数値は新しい `data/cloud.json` に置く。`data/rules.json` と `data/llm.json` には足さない。`data/llm.json` の値を変えたいとき（`startup_timeout_sec` を短くするなど）は、`LlmConfig.load_config()` の override で差し替える
- `docs/design.md` は、「通信対戦」の終わりにこの文書への案内を1行足すだけにする
- `services/` と `deploy/` に `.gdignore` を置く。Godot がこのフォルダを読み込まず、`.uid` も作らない
- pilot-caller のポートは 8400 にする。ゲームが自分で立てる llama-server（8399）と、手元で同時に動かしてもぶつからない
- `.uid` ファイル：Godot 4.4 からは `.gd` ごとに `.uid` ができる。中のIDは人ごとにランダムなので、各自がコミットすると必ずぶつかる。main で1回だけまとめてコミットするか、`.gitignore` に入れるかをチームで決める（「まだ決まっていないこと」）

## 作る順番

段階Aを先に作る。段階Bは、チームで合意してから始める。各段階の完成の目安を満たしたら、次に進む。

**段階A**

1. **A1：サーバーを Linux 用に書き出し、コンテナで動かす**：`export_presets.cfg`、`deploy/edgegap/`、`net/edgegap.gd`。完成の目安：手元の Docker で起動したサーバーに、Windows のクライアントから「IPアドレスでつなぐ」で入り、1試合を最後まで遊べる。自動テストで、`ARBITRIUM_*` と `MM_*`（JSON の文字列）を正しく読めることを確かめる
2. **A2：Edgegap に載せる（手で起動する）**：Edgegap にイメージを送り、アプリ版を作り、ダッシュボードから起動する。試合が終わったら自分で止まる。完成の目安：別々の回線の2人が、今の通信対戦の画面に Edgegap のホスト名と外向きのポートを入れてつなぎ、最後まで遊べる。試合のあと、デプロイが自分で止まる。自動テストで、最終順位のあとに止める処理が呼ばれることを確かめる（止める先はテスト用に差し替える）
3. **A3：マッチメイキング**：`net/matchmaker_client.gd`、通信対戦の画面の「対戦をさがす」、`hello` の `ticket_id`、サーバーのチケットの照合と開始の条件。完成の目安：2人が「対戦をさがす」を押すだけで同じサーバーに入り、遊べる。自動テストで、①知らないチケットは入れない、②全員そろうか待ち時間が過ぎたら始まる、③チケットIDで元の席に戻れる、を確かめる

**段階B**

1. **B1：Go の骨組み（手元で動かす）**：`services/` に pilot-caller と pilot-mcp を作り、手元の llama-server（CPU）につなぐ。完成の目安：`data/llm.local.json` の `external_server` で 127.0.0.1:8400 につなぎ、1人用で操縦士が答える。`go test` で、時間切れのときに 504 を返すこと、AIサーバーが止まっていると `/health` が 503 になることを確かめる
2. **B2：AIサーバーをクラウドに置く**：まず試す段階の置き場所（DGX か Modal など）、次に本番の候補（東京の GPU のVM）。HTTPS とトークンを付ける。完成の目安：`tools/llm_bench.gd` を pilot-caller 経由で動かし、答えの速さを測って「速さの見込み」の表を実測値に書き直す。6人分の頭脳から2秒おきに同時に問い合わせても、8秒の上限を超えない
3. **B3：試合サーバーから使う**：`net/cloud_agents.gd` と `net/cloud_brain.gd`。Edgegap のイメージに pilot-caller を入れる。完成の目安：Edgegap 上の試合で、人間の機体がクラウドの頭脳で動き、PCにLLMがなくても遊べる。自動テストで、AIサーバーを試合の途中で止めても、試合が最後まで進むこと（仮の頭脳に切り替わること）を確かめる

## 仮置きした値

どれも `data/cloud.json`（段階Bの一部は Edgegap とAIサーバーの設定）で変えられるようにし、動かしてみて調整する。

| 項目 | 仮の値 | 決まり具合 |
| --- | --- | --- |
| ゲームのポート | 7350/UDP（名前 `gameport`） | 決定（今と同じ） |
| Edgegap の vCPU | 1（メモリは自動で 2GB） | 仮。負荷を測って決める |
| 試合の最大時間（Game Max Duration） | 60分 | 仮。1試合にかかる時間を測って決める |
| 誰も来ないときに止まるまで | 120秒 | 仮 |
| 人数がそろうのを待つ時間 | 30秒。過ぎたら今いる人で始め、CPU で埋める | 仮 |
| マッチメーカーの最少人数の下げ方 | 0秒：6人、30秒：4人、60秒：2人 | 仮 |
| チケットの状態を見に行く間隔 | 1秒 | 仮 |
| pilot-caller のポート | 8400 | 仮 |
| pilot-caller が答えを待つ上限 | 7秒（`request_timeout_sec` の8秒より短く） | 仮 |
| クラウドで `/health` を待つ上限 | 10秒（override で `startup_timeout_sec` を差し替える） | 仮 |
| 仮の頭脳に切り替えるまでの失敗の数 | 続けて3回 | 仮 |
| llama-server が同時に答える数（`-np`） | 16 | 仮 |
| AIサーバー | 東京の g6.xlarge 1台 | 仮（段階Bに進むと決まってから決める） |
| モデル | Qwen3.5-2B（Q4_K_M） | 決定（今と同じ） |
| CPU の席の頭脳 | 仮の頭脳（クラウドの頭脳は人間の機体だけ） | 仮。費用を抑えるため |

## まだ決まっていないこと

- 段階Bに進むか（AIの費用がかかる）。進むなら、企画メモ「技術構成」の「対戦サーバー」と「操縦エージェント」の行を書き換える
- 段階Bで、プレイヤーのPCのLLMを使う道も残すか。残せば費用は下がるが、PCの性能で答えの速さが変わる
- CPU の席もクラウドの頭脳で動かすか。見応えは上がるが、費用が増える
- AIサーバーの置き場所（AWS / GCP / DGX）
- `.uid` ファイルの扱い（main でまとめてコミットするか、Git に入れないか）
