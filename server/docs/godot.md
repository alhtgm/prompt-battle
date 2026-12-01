# Godot 側の変更

Cloud Run で動かすために、リポジトリの Godot のプロジェクトで変える所。

## 方針

- `core/`、`agent/`、`net/protocol.gd` は変えない
- LAN と「IPアドレスでつなぐ」（「ホストする」を含む）は、今の ENet のまま残す
- どの形で動くかは、試合サーバーは起動時の引数、クライアントはつなぐ先の書き方（`wss://` で始まるか）で決める
- 数値は `data/cloud.json`（新しく作る）に置く

## 新しく作るファイル

| ファイル | 中身 |
| --- | --- |
| `net/transport.gd` | 通信の切り替え口。ENet と WebSocket のどちらかで、サーバーとクライアントの通信（`MultiplayerPeer`）を作る。相手を切る命令も、どちらでも使える形でここにまとめる |
| `net/hosting/hosting.gd` | 置き場所の部品が共通で持つ形：待ち受けるポート、入ってよい人、試合を始める条件、試合が終わったあとの動き |
| `net/hosting/local_host.gd` | 今の形（待合室、最初に入った人が開始、終わったら待合室に戻る） |
| `net/hosting/cloudrun_host.gd` | Cloud Run の形。起動時の引数（ポート、試合の番号、チケットの一覧）を読む。チケットの人が全員そろうか、待ち時間が過ぎたら始める。最終順位を見せ終わったら終了する。誰も来ないまま120秒たっても終了する |
| `net/matchmaker_client.gd` | game-host にチケットを出し、1秒おきに状態を見て、試合の宛先（`wss://…`）を受け取る。game が起きている途中で失敗したら、間を空けてやり直す |
| `net/cloud_agents.gd` | 試合に渡す頭脳とCPUの判断のセット。人間の席は `cloud_brain.gd`、CPU の席は仮の頭脳。`LlmConfig` の差し替え（override）で、試合ごとの AI の呼び出し口（`--pilot-port`）につなぐ。`data/llm.json` は変えない |
| `net/cloud_brain.gd` | 人間の席の頭脳。中に `LlmBrain` と仮の頭脳を持つ。AI の準備ができるまでは仮の頭脳で動かし、準備ができたら LLM に切り替える。続けて3回失敗したら、そのラウンドの間は仮の頭脳（`cold-start.md`） |
| `data/cloud.json` | game の宛先、状態を見に行く間隔、やり直しの間隔、AI の準備を待つ上限（300秒）、切り替えるまでの失敗の数（3） |
| `export_presets.cfg` | Linux 用の、画面なしサーバーの書き出し設定（リポジトリの一番上に置く必要がある） |
| `tests/test_cloud.gd` | 下の「テスト」 |

## 直すファイル

| ファイル | 直す所 |
| --- | --- |
| `net/server_main.gd` | 引数を読む：`--transport`（enet か websocket）、`--hosting`（local か cloudrun）、`--match-id`、`--tickets`、`--pilot-port`。それに合わせて通信・置き場所の部品・頭脳のセットを選ぶ |
| `net/game_server.gd` | 通信を `ENetMultiplayerPeer` で直接作る所を、`transport.gd` で作るように替える。ENet だけの命令（`_peer.get_peer(peer_id).peer_disconnect_later()`）を、どちらでも使える命令に替える。`hello` のチケットの確認、試合を始める条件、試合が終わったあとの動き（待合室に戻るか終了か）を、置き場所の部品に聞くようにする。頭脳のセット（今は `NetAgents.new(self)`）を、外から渡せるようにする。最初のラウンドだけ、AI の準備ができるまで（最大30秒）バトルを始めない条件を、全員が操作し終えたときに進める所（`_advance_if_all_done`）と、組み立ての時間を進める所（`_process`）に足す（`cold-start.md` の「早く進みすぎたとき」） |
| `net/game_client.gd` | つなぐ先が `wss://` か `ws://` で始まれば WebSocket、そうでなければ今の ENet でつなぐ。`hello` にチケットを入れる（任意の項目なので `net/protocol.gd` の版は上げない） |
| `view/online/online_screen.gd` | 「対戦をさがす」ボタンと、「サーバーを起こしています」「人を集めています（n/6）」の表示。宛先を受け取ったら、今ある `main.start_online()` に宛先（`wss://…`）を渡してつなぐ（`view/main.gd` は変えない） |

## 作った所（段階 C1・2026-12-01）

- 作った：`net/transport.gd`、`net/hosting/hosting.gd`・`local_host.gd`・`cloudrun_host.gd`、`data/cloud.json`（今は `server` の値だけ。クライアントの値は C2 で足す）、`tests/test_cloud.gd`
- 直した：`net/server_main.gd`（引数を読む）、`net/game_server.gd`、`net/game_client.gd`
- まだ：`net/matchmaker_client.gd`・`view/online/online_screen.gd`（C2）、`net/cloud_agents.gd`・`net/cloud_brain.gd` と「最初のバトルは AI の準備を待つ」（C4）、`export_presets.cfg`（C3）
- 置き場所の部品は Node にして、時間で決まること（そろうのを待つ、誰も来なければ終える）を部品の `_process` で見張る。`net/game_server.gd` の `_process` は変えていない（ほかのブランチが書き換えているため）
- 入り直しの見分け方は「鍵」にした。今の形では名前、Cloud Run の形ではチケット
- 設計から足した決まり：
  - WebSocket では、相手をすぐ切ると直前に送った「入れない理由」が届かない。そのため、理由を送ってから1秒待って切る（ENet は今までどおり、送り終えてから切る）
  - サーバーは、ほかの人の出入りの知らせをクライアントに送らない（`server_relay = false`）。このゲームの通信はいつもサーバーとだけなので困らない。切りかけの相手に知らせを送ろうとしてエラーが出るのを防ぐ
  - チケットの人がそろうのを待つのは、最初の1人が入ってから15秒（`data/cloud.json` の `server.join_wait_sec`）

## 起動の例

```text
Cloud Run の中（game-host が起動する）：
  godot --headless --max-fps 60 res://net/server_main.tscn --
    --transport=websocket --hosting=cloudrun
    --port=7401 --match-id=m_… --tickets=t_a,t_b --pilot-port=8401

今の形（変わらない）：
  godot --headless --path . res://net/server_main.tscn -- --port=7350
```

## AI の準備ができるまでの動き（cloud_brain.gd）

```text
試合の始め   LlmServer が game-host の /health を確かめ始める（準備中）
準備中       仮の頭脳で動く。画面には「操縦士：準備中（仮の頭脳）」
/health 200  LlmServer が使える状態になる → 次の問い合わせから LLM
失敗が3回    そのラウンドの間は仮の頭脳。次のラウンドの始めに LLM に戻す
300秒たっても準備ができない  その試合の間は仮の頭脳
```

## ほかのブランチとぶつからないように

作り始める前に、まだ取り込まれていないブランチが触っているファイルを確かめ直す。2026-11-25 の時点では次のとおりで、上の「直すファイル」はどれとも重ならない。

| ブランチ | 書き換えているファイル |
| --- | --- |
| `feature/llm-prompt-tuning` | `agent/llm_brain.gd`、`agent/llm_server.gd`、`agent/default_agents.gd`、`data/llm.json` など |
| `feature/spectacle` | `net/protocol.gd`、`net/remote_sim.gd`、`view/main.gd`、`core/` の一部など |
| `feature/r` | `view/garage/`、`view/draft/`、`view/results/` などの画面 |

## テスト（tests/test_cloud.gd）

- WebSocket で、今の通信対戦のテストと同じ流れ（つなぐ → 試合 → 最終順位）が最後まで進む
- `cloudrun_host.gd`：渡されたチケットだけが入れる。全員そろうか待ち時間が過ぎたら始まる。最終順位のあとに終了の処理が呼ばれる（終了の先はテスト用に差し替える）。最初のラウンドは、AI の準備ができるまで（最大30秒）バトルが始まらない
- `cloud_brain.gd`：準備中は仮の頭脳で動き、準備ができたら LLM に切り替わる。続けて3回失敗するとそのラウンドは仮の頭脳に戻り、次のラウンドで LLM に戻る
- ENet の今の形（`tests/test_online.gd`）がそのまま通る
