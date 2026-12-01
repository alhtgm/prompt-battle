# 全体の形

## 目標

- インターネットの向こうの人と、マッチングで集まって対戦できる
- 操縦士の LLM はサーバーで動かす（サーバー側推論）。プレイヤーの PC に LLM はいらない
- すべて Google Cloud の Cloud Run で動かす。使われていない間は0台まで縮み、料金がかからない

**含めないもの**：アカウントとランキング、外部観戦、課金、Web版、データベース

## 言葉

| 言葉 | 意味 |
| --- | --- |
| 試合 | 6人で、最後の1人が決まるまでの全体（`MatchSession`） |
| バトル | ラウンドの中の1対1の戦い。6人いれば1ラウンドで3つ同時 |
| 頭脳 | 1体の機体を操縦する操縦士。バトル中の機体1体に1つ |
| サーバー側推論 | LLM の計算を、プレイヤーの PC ではなくサーバーで行うこと |
| サービス | Cloud Run に置くプログラムのまとまり。宛先（URL）を1つ持つ |
| 台 | サービスを動かしている1つの実体（Cloud Run の「インスタンス」） |
| 起動待ち | 0台のサービスを呼んだとき、台が起き終わるまでの待ち時間（コールドスタート） |

企画メモと `docs/design.md`（リポジトリの）では、1対1のバトルを「試合」と呼ぶ所がある。ここでは「試合」と「バトル」を分けて使う。

## 全体の形

```text
プレイヤーの PC（Godot）
  │ ① HTTPS：チケットを出し、試合の宛先を受け取る
  │ ② WSS（WebSocket）：試合のやり取り
  ▼
Cloud Run「game」（東京・最大1台）
  └ コンテナ「game-host」
      ├ game-host（Go）
      │   ├ マッチング（チケットを受け、人を集める）
      │   ├ 試合サーバーの起動と片付け
      │   ├ WebSocket の中継（その試合の Godot へ）
      │   ├ AI の呼び出し役（pilot-caller。試合ごとに窓口を分ける）
      │   └ AI を起こす・試合中は寝かせない
      └ 試合サーバー（画面なしの Godot）× 試合の数（1試合に1プロセス）
              │ ③ HTTP（同じ台の中）
              ▼
          pilot-caller ──④ MCP（HTTPS ＋ Google の ID トークン）──┐
                                                                ▼
Cloud Run「pilot」（シンガポール・最小0台・最大1台）
  ├ コンテナ「pilot-mcp」（受付。CPU だけ）
  │      │ ⑤ HTTP（同じ台の中）
  │      ▼
  └ コンテナ「pilot-llama」（llama-server ＋ モデル。GPU の L4）
```

## サービスとコンテナ

| サービス | 場所 | 台数 | コンテナ |
| --- | --- | --- | --- |
| `game` | 東京（asia-northeast1）。プレイヤーに近い所 | 最小0、最大1 | `game-host` |
| `pilot` | シンガポール（asia-southeast1）。東京では Cloud Run の GPU が使えない | 最小0、最大1 | `pilot-mcp`（受付）、`pilot-llama`（横に置くコンテナ。GPU を付ける） |

**作るイメージは3つ**

| イメージ | 中身 |
| --- | --- |
| `game-host` | Go の `game-host` と、Linux 用に書き出した Godot の試合サーバーを1つに入れる |
| `pilot-mcp` | Go の `pilot-mcp` |
| `pilot-llama` | 公式の llama-server（CUDA 版。版を固定する）に、モデル（Qwen3.5-2B の Q4_K_M）を足しただけのもの |

モデルをイメージに入れるのは、置き場所を Cloud Run のほかに増やさないためと、モデルの版をイメージの版と一緒に固定するため。起動が遅すぎるとわかったら、Cloud Storage から読む形に替える（`cold-start.md`）。

## 通信

| 区間 | 形 | 通る所 |
| --- | --- | --- |
| ① PC → game-host | HTTPS ＋ JSON | インターネット（443） |
| ② PC ⇄ 試合サーバー | WebSocket（wss）。中身は今と同じ、辞書を `var_to_bytes` で詰めたもの | インターネット（443）→ game-host が中継 → 同じ台の中 |
| ③ 試合サーバー ⇄ pilot-caller | HTTP（llama-server と同じ形） | 同じ台の中（127.0.0.1） |
| ④ pilot-caller → pilot-mcp | MCP（JSON-RPC 2.0、Streamable HTTP）＋ Google の ID トークン | Google の網（HTTPS） |
| ⑤ pilot-mcp ⇄ pilot-llama | HTTP（llama-server の `/v1/chat/completions`） | 同じ台の中（127.0.0.1:8399） |

- Cloud Run は UDP を受けられないので、② は今の ENet（UDP）ではなく WebSocket にする。LAN と「IPアドレスでつなぐ」形は ENet のまま残す
- WebSocket は TCP の上で動くので、1つ落ちると後ろが待たされる。このゲームはプレイヤーが機体をリアルタイムで操作せず見守る作りなので、影響は小さい
- WebSocket は1本の接続が最長60分（Cloud Run の上限）。1試合は12〜16分の見込みなので収まる。切れたら、同じチケットでつなぎ直せば元の席に戻る

## 使う GCP のサービス

| サービス | 何に使うか |
| --- | --- |
| Cloud Run | `game` と `pilot` の2つのサービス |
| Artifact Registry | 3つのイメージの置き場所 |
| IAM | サービスアカウント（`game-run`、`pilot-run`）と人の権限 |
| Cloud Logging・Monitoring | ログと監視（Cloud Run が自動で送る） |
| Cloud Billing | 予算とアラート |
| Cloud Scheduler（任意） | 遊ぶ時間だけ台数の下限を1にして、起動待ちをなくす |

鍵を保管するサービス（Secret Manager）、データベース、固定の IP、DNS、VM は使わない。

- サービスどうしは、Google のサービスアカウントで認証する（`game-run` だけが `pilot` を呼べる）
- llama-server は同じ台の外に口を出さないので、鍵がなくても外からは使えない
- 宛先と HTTPS の証明書は Cloud Run が用意する。自分のドメインを付けたくなったら、あとで足す

## 設計の方針

1. **起動待ちを前提にする。** AI を起こすきっかけをできるだけ早くし、操縦士の答えが初めて要る最初のバトルまでに起き終わるようにする。間に合わなければ仮の頭脳で動く（`cold-start.md`）
2. **同じ試合の人は、必ず同じ台に届ける。** Cloud Run の「なるべく同じ台へ送る」設定は保証がないので、`game` の台数は最大1台にする。1台に収まらなくなったときの形は下の「台数を増やすとき」
3. **試合の結果はサーバーだけが決める。** 今の `net/game_server.gd` の作りのまま
4. **外から届くのは、443 の HTTPS と WSS だけ。** `pilot` は `game` からしか呼べない
5. **鍵を持たない。** サービスどうしはサービスアカウントで認証する。ゲームの中にも鍵を入れない
6. **数値をコードに直書きしない。** Godot 側は `data/` に、Go 側は環境変数か設定ファイルに置く（リポジトリの CLAUDE.md の決まりに合わせる）

## 台数を増やすとき

`game` が1台に収まらなくなったら（同時の試合が上限に届くことが多くなったら）、次の形に分ける。すべて Cloud Run のままで、データベースも使わない。

```text
Cloud Run「lobby」（最大1台）：チケットを受け、人を集め、どの game に入るかを決める
  ├ Cloud Run「game-1」（最大1台）：試合サーバーと中継
  ├ Cloud Run「game-2」（最大1台）
  └ …
```

- `lobby` は、試合が決まったら `game-N` に「この試合を立てて」と頼み（サービスアカウントで認証）、プレイヤーに `game-N` の宛先を返す
- `game-N` はどれも同じイメージで、マッチングの機能を使わない設定で動かす
- `pilot` を増やすときは、最大台数を上げる（同じ台に何人分を回すかは pilot-mcp の振り分けで決める。`pilot.md`）

## 元の設計との違い

リポジトリの `docs/` の文書は変えず、この設計で次の所を上書きする。

| 元の文書 | 元の内容 | この設計 |
| --- | --- | --- |
| `docs/design.md`「通信対戦」 | IPアドレスでつなぐ。ENet（UDP） | インターネットでは WebSocket（wss）でつなぎ、マッチングで集まる。LAN と IPアドレスでつなぐ形は ENet のまま残す |
| `docs/design.md`「通信対戦」 | サーバーは AI を動かさない。考えるのは各 PC | サーバー側推論。考えるのは `pilot` サービス。プレイヤーの PC に LLM はいらない |
| `docs/game-rules.md`「技術構成」 | AI の継続費用がゼロ（各 PC で動かす） | AI の費用がかかる（`operations.md` の「費用」）。使われていない間は0台なので、かかるのは遊ばれている時間の分だけ |
| `docs/game-rules.md`「技術構成」 | 対戦サーバーの置き場所は未定（Edgegap など） | Cloud Run |
