# プロンプトバトル 設計書（GCP の置き場所）

`docs/cloud.md` の段階B（サーバー側推論）で使う AIサーバー・保存・監視・鍵を、GCP に置く場合の設計。試合サーバーとマッチングは Edgegap のままで、ここでは扱わない。料金とサービスの仕様は 2026-11-26 に調べた値で、変わることがある。

この文書は、試合サーバーとマッチングに Edgegap を使う案（案A）。すべてを GCP の Cloud Run に置く案（案B）は `docs/gcp-cloudrun.md` にある。

言葉の使い方は `docs/cloud.md` と同じ（「試合」は6人の全体、「バトル」は1対1、LLMの計算をサーバーで行うことは「サーバー側推論」）。

## 概要

**GCP に置くもの**

- AIサーバー：pilot-mcp（Go。MCP の受付と振り分け）と llama-server（推論）
- モデル（GGUF）と、あとで残す試合の記録
- 鍵（MCP のトークン、llama-server の鍵）
- ログ・監視・アラート、費用の見張り

**GCP に置かないもの**：試合サーバーとマッチング（Edgegap）、pilot-caller（Edgegap のコンテナの中）

**2つの形**

| | 形1：Compute Engine | 形2：Cloud Run |
| --- | --- | --- |
| 場所 | 東京（asia-northeast1） | シンガポール（asia-southeast1。東京では GPU が使えない） |
| GPU | L4（g2-standard-4） | L4 |
| 動かし方 | VM を決まった時間だけ起動する | 問い合わせが来たときだけ起動し、使われなければ0台まで縮む |
| 向いている使い方 | 決まった時間に開ける。テスト | いつでも開けておきたいが、人はまばら |

まず形1で作って速さを測る。形2は、いつでも遊べるようにしたくなったときに足す。

**設計の方針**

1. **AIサーバーの差し替えは、宛先と鍵だけで済むようにする。** pilot-caller が知っているのは `PILOT_MCP_URL` と `PILOT_MCP_TOKEN` だけ。形1と形2、ほかのクラウドや DGX の間で、Go と Godot のコードを変えずに差し替えられる
2. **外から届くのは、443番の HTTPS の口だけにする。** pilot-mcp の 8080、llama-server の 8399、SSH の 22 は外から届かない
3. **鍵は Secret Manager に置く。** Git、イメージ、起動の手順の中には書かない
4. **使う時間だけ動かす。** 費用の大半は GPU なので、止めている時間を長くする
5. **最初に予算とアラートを設定する。** 消し忘れで料金がかさむのを防ぐ

## 全体構成（形1）

```text
プレイヤーのPC
  ├─ ① HTTPS ─────▶ Edgegap のマッチメーカー
  └─ ② ENet/UDP ──▶ Edgegap のコンテナ（1試合に1つ）
                       ├ 試合サーバー（画面なしの Godot）
                       └ pilot-caller（Go）
                            │ ④ MCP（https://ai.<ドメイン>/mcp・443）
                            ▼
GCP 東京（asia-northeast1）
  Cloud DNS（ai.<ドメイン>）→ 固定の外部 IP
   └ ファイアウォール（443 だけ。SSH は IAP からだけ）
      └ Compute Engine の VM（g2-standard-4・L4）
          ├ Caddy（443 を受ける。証明書を自動で取る）
          ├ pilot-mcp（8080。Docker の網の中だけ）
          └ llama-server（8399。Docker の網の中だけ。GPU を使う）
  Artifact Registry（pilot-mcp のイメージ）・Cloud Storage（モデルと記録）
  Secret Manager（鍵）・Cloud Logging と Monitoring（監視）
  Cloud Billing（予算とアラート）・インスタンス スケジュール（遊ぶ時間だけ起動）
```

## 使う GCP のサービス

| サービス | 何に使うか | 形1 | 形2 |
| --- | --- | --- | --- |
| Cloud Billing（請求先・予算とアラート） | 支払いと、使いすぎの見張り | 使う | 使う |
| IAM（サービスアカウント） | AIサーバーに、必要な読み取りの権限だけを渡す | 使う | 使う |
| Compute Engine | GPU の VM、ディスク、固定の外部 IP、インスタンス スケジュール | 使う | ― |
| VPC ネットワーク（ファイアウォールのルール） | 443 だけを開ける | 使う | ― |
| Cloud Run | 使うときだけ起動する GPU のサービス | ― | 使う |
| Artifact Registry | pilot-mcp のイメージを置く | 使う | 使う |
| Cloud Storage | モデル（GGUF）と、あとで試合の記録を置く | 使う | 使う |
| Secret Manager | MCP のトークンと llama-server の鍵 | 使う | 使う |
| Cloud Logging・Cloud Monitoring | ログ、答えの速さ、失敗の割合、アラーム | 使う | 使う |
| Cloud DNS | `ai.<ドメイン>` を固定の IP に向ける（ドメインはドメイン会社で買う） | 使う | ―（宛先は Cloud Run が用意する） |
| IAP | SSH の 22 を外に開けずに VM に入る | 使う | ― |

最初に有効にする API：`compute`、`artifactregistry`、`storage`、`secretmanager`、`logging`、`monitoring`、`dns`、`iap`（形2では `run` も）

台数を増やすときは、あとからマネージド インスタンス グループと Cloud Load Balancing を足す（`docs/cloud.md` の振り分けの提案と組み合わせる）。

## プロジェクトと名前

- プロジェクトは、まず1つ（例：`prompt-battle`）。一般に公開するときに、開発用と本番用に分けるかを決める
- リージョンは `asia-northeast1`、ゾーンは L4 がある `asia-northeast1-a`（空きと枠しだいで b か c）

| もの | 名前の例 |
| --- | --- |
| VM | `pilot-ai-1` |
| 固定の外部 IP | `pilot-ai-ip` |
| Artifact Registry のリポジトリ | `pilot`（Docker、asia-northeast1） |
| Cloud Storage のバケット | `<プロジェクトID>-pilot`（名前は世界で1つなので、プロジェクトIDを付ける） |
| Secret Manager の鍵 | `pilot-mcp-token`、`llama-api-key` |
| サービスアカウント | `pilot-ai@<プロジェクトID>.iam.gserviceaccount.com` |
| ファイアウォールのルール | `allow-https-pilot`（tcp:443）、`allow-iap-ssh`（tcp:22、IAP の範囲 35.235.240.0/20 からだけ） |
| ネットワークタグ | `pilot-ai`（ファイアウォールのルールをこの VM にだけ当てる） |
| インスタンス スケジュール | `pilot-ai-hours` |
| Cloud DNS のゾーンと名前 | ゾーン `prompt-battle`、名前 `ai.<ドメイン>` |

## 形1：Compute Engine

### VM

| 項目 | 値 |
| --- | --- |
| マシン | g2-standard-4（4 vCPU、16GB、L4 ×1。GPU のメモリは 24GB） |
| 起動イメージ | NVIDIA のドライバーを入れた Linux。GPU のドライバー入りの Deep Learning VM のイメージか、Ubuntu の長期サポート版に起動の手順でドライバーと Docker（NVIDIA Container Toolkit）を入れる（どちらにするかは作るときに決める） |
| ディスク | 100GB（pd-balanced）。止めている間も料金がかかる |
| 外部 IP | 固定（`pilot-ai-ip`）。止めている間も料金がかかる |
| ネットワークタグ | `pilot-ai` |
| サービスアカウント | `pilot-ai`（下の「鍵と権限」） |
| 起動の手順 | `deploy/gcp/startup.sh`（メタデータの startup-script に入れる） |
| 監視 | Ops Agent を入れる（ログと、GPU の使い具合の数字を送る） |
| 起動と停止 | インスタンス スケジュール `pilot-ai-hours`（例：18:30 起動、23:30 停止。日本時間）。使うには、Compute Engine のサービスエージェントに VM を起動・停止する権限を渡す |

GPU の枠：新しいプロジェクトでは L4 の枠が0なので、`NVIDIA_L4_GPUS`（asia-northeast1）と `GPUS_ALL_REGIONS` をそれぞれ1以上にする申請を、最初に出す。通るまで時間がかかることがあり、通るとは限らない。

### VM の中のコンテナ（deploy/gcp/compose.yaml）

| コンテナ | イメージ | 待ち受け | 役目 |
| --- | --- | --- | --- |
| `caddy` | 公式の Caddy | 443（外に出す唯一の口） | HTTPS を受けて pilot-mcp に渡す。443 だけで証明書を自動で取る（TLS-ALPN という方式） |
| `pilot-mcp` | Artifact Registry の自分たちのイメージ | 8080（Docker の網の中だけ） | MCP の受付、トークンの確認、llama-server への受け渡し、`/health` |
| `llama-server` | 公式の CUDA 版（`ghcr.io/ggml-org/llama.cpp` の server-cuda。版を固定する） | 8399（Docker の網の中だけ） | 推論。GPU を使う |

- llama-server の主な設定：モデル `/models/Qwen3.5-2B-Q4_K_M.gguf`、すべての層を GPU に載せる、同時に答える数 `-np 16`、文脈の長さは1つの枠あたり4096（合計 `-c 65536`）、鍵 `--api-key-file`
- pilot-mcp の主な設定：`LLAMA_URL=http://llama-server:8399`、`LLAMA_API_KEY`、`PILOT_MCP_TOKEN`、待ち受け `:8080`
- 8080 と 8399 は VM の外に出さない（Docker の網の中だけ）。`docs/cloud.md` の「127.0.0.1 だけで待ち受ける」は、コンテナにするとこの形になる

### 起動から停止まで

1. インスタンス スケジュールで VM が起動する
2. `startup.sh` が Secret Manager から鍵を読み、root だけが読めるファイルに書く
3. モデルがディスクになければ Cloud Storage から取り、SHA256 を照らし合わせる（2回目からはディスクに残っている）
4. Artifact Registry から pilot-mcp のイメージを取る
5. `docker compose up -d` で3つのコンテナを動かす
6. pilot-mcp の `/health` が 200 になったら、ログに「受付開始」と書く
7. 停止の時刻にインスタンス スケジュールが VM を止める。ディスクと IP は残るので、次の起動は速い

起動してから受け付けられるまでは、1〜3分ほどの見込み（推定。測って書き直す）。受付が始まる前に試合が始まっても、試合サーバーは仮の頭脳で動く（`docs/cloud.md` の「うまくいかないとき」）。

### ネットワーク

- ファイアウォール：`allow-https-pilot`（tcp:443、どこからでも）、`allow-iap-ssh`（tcp:22、35.235.240.0/20 からだけ）。そのほかの受信はすべて閉じる
- 443 をどこからでも受けるのは、Edgegap のコンテナの IP アドレスが毎回変わるため。守りはトークンで行う
- DNS：ドメインはドメイン会社で買い、Cloud DNS のゾーンに名前の管理を任せる。`ai.<ドメイン>` の A レコードを固定の IP に向ける
- 外向きの通信（イメージとモデルを取る）は許す

## 形2：Cloud Run

| 項目 | 値 |
| --- | --- |
| リージョン | asia-southeast1（シンガポール） |
| サービス | `pilot` |
| コンテナ | 受付のコンテナ `pilot-mcp`（CPU だけ）と、横に置くコンテナ `llama-server`（GPU の L4 を付ける）。GPU を付けられるのは1つのコンテナだけ |
| 大きさ | 2つ合わせて 4 vCPU・16GB 以上（L4 を使うときの下限） |
| 台数 | 最小0台、最大は GPU の枠に合わせる（まず1台） |
| 1台が同時に受ける数 | 16（llama-server の `-np` に合わせる） |
| 料金の方式 | インスタンス単位（GPU を使うときはこの方式だけ）。ゾーンの冗長化はなし（安い方） |
| 起動の確認 | llama-server の `/health` が答えてから、pilot-mcp が受け付ける |
| モデル | イメージに入れるか、Cloud Storage をつないで読む。起動の速さを比べて決める |
| 鍵 | Secret Manager から環境変数で渡す |
| 宛先 | `https://pilot-〜.run.app`（証明書は自動で付く。自分のドメインも付けられる） |
| 認証 | Cloud Run の入口は誰でも通し、pilot-mcp がトークンで確かめる（Edgegap のコンテナは Google のアカウントを持たないため） |

- 0台から起こすと、十数秒〜20秒ほど待つ（Google の例では、4B のモデルで約19秒）。待合室やパーツ選びの間に pilot-caller が問い合わせて起こしておけば、バトルの開始には間に合う見込み（`docs/cloud.md` の提案「対戦前の準備」）
- DNS、固定の IP、ファイアウォール、IAP、Caddy は要らない

## 鍵と権限

| 鍵 | 使う所 | 置き場所 |
| --- | --- | --- |
| `pilot-mcp-token` | pilot-caller → pilot-mcp（④） | Secret Manager と、Edgegap のアプリ版の環境変数（`PILOT_MCP_TOKEN`） |
| `llama-api-key` | pilot-mcp → llama-server（⑤） | Secret Manager |

鍵を替えるときは、Secret Manager に新しい版を足す → Edgegap のアプリ版の環境変数を替える → AIサーバーを再起動する、の順で行う。

サービスアカウント `pilot-ai` に渡す権限（これ以外は渡さない）：

| 権限 | 範囲 |
| --- | --- |
| Artifact Registry の読み取り | リポジトリ `pilot` |
| Cloud Storage のオブジェクトの読み取り | バケット `<プロジェクトID>-pilot` |
| Secret Manager の鍵の読み取り | `pilot-mcp-token`、`llama-api-key` |
| ログの書き込み、監視の数字の書き込み | プロジェクト |

人の権限：プロジェクトの管理者は1〜2人に絞る。ほかのメンバーは見るだけの権限から始める。

## 監視とアラート

pilot-mcp は、1回の問い合わせごとに1行の JSON ログを書く（試合の番号、頭脳の番号、推論の時間、結果。プロンプトの中身はログに書かない）。

| 見るもの | 取り方 | アラートの目安（仮） |
| --- | --- | --- |
| 答えにかかった時間 | ログから作る数字 | 95% の答えが 3秒を超えた状態が5分続く |
| 失敗の割合 | ログから作る数字 | 10% を超えた状態が5分続く |
| AIサーバーが答えるか | 外から `/health` を確かめる（uptime check） | 2回続けて答えない（動かす時間の間だけ） |
| GPU の使い具合 | Ops Agent | 9割を超えた状態が続く（台数を増やす合図） |
| 費用 | 予算とアラート | 予算の 50%・90%・100% でメール |

## Edgegap 側の設定

Edgegap のアプリ版の環境変数に、次の2つを設定する。

- `PILOT_MCP_URL`：形1なら `https://ai.<ドメイン>/mcp`、形2なら Cloud Run の宛先
- `PILOT_MCP_TOKEN`：Secret Manager の `pilot-mcp-token` と同じ値

## 費用の目安（AIサーバーの部分）

形1は1時間 約0.91ドル（スポットなら約0.36ドル。外部サイトの値）、形2は動いている間だけ1時間 約1〜1.2ドル。形1にはほかに、ディスク・IP・DNS などで月15〜20ドルほどの固定費がかかる。Edgegap の分は1試合 約0.03ドル（`docs/cloud.md`）。

| 場面 | 形1 | 形2 |
| --- | --- | --- |
| テスト（月40時間） | 約36ドル＋固定費。300ドルのクレジットで0円にできる | 約40〜50ドル |
| 毎晩4時間（月120時間） | 約110ドル＋固定費 | 約140〜160ドル |
| 24時間開けておき、遊ばれるのは月60時間 | 約660ドル＋固定費 | 約75〜90ドル |

## 足すファイル

| ファイル | 中身 |
| --- | --- |
| `deploy/gcp/setup.sh` | GCP の準備をまとめて行う（API の有効化、リポジトリ、バケット、鍵の入れ物、サービスアカウントと権限、ファイアウォール、固定 IP、VM、スケジュール、DNS）。何度実行しても壊れないように書く |
| `deploy/gcp/compose.yaml` | VM で動かす3つのコンテナ |
| `deploy/gcp/Caddyfile` | HTTPS の設定 |
| `deploy/gcp/startup.sh` | VM の起動の手順（鍵、モデル、イメージ、コンテナ） |
| `deploy/gcp/cloudrun.yaml` | 形2の設定（2つのコンテナ） |
| `services/cmd/pilot-mcp/` | 直す：MCP とは別に `/health` を足し、1行の JSON ログを書く |

GCP の操作は gcloud コマンドで行う。Terraform などの道具は、台数や環境が増えてから考える。

## 作る順番

`docs/cloud.md` の段階B2（AIサーバーをクラウドに置く）を、次の順に分けて進める。各段階の完成の目安を確かめてから次に進む。

1. **G0：準備**：プロジェクト、有料アカウントへの切り替え、予算とアラート、API の有効化、**GPU の枠の申請**（待ち時間があるので最初に出す）。完成の目安：予算のアラートのメールが届く
2. **G1：入れ物を作る**：`setup.sh` で、リポジトリ、バケット、鍵、サービスアカウントを作り、モデルとイメージを置く。完成の目安：VM の権限で、鍵とモデルとイメージが読める
3. **G2：VM で動かす**：VM を作り、`startup.sh` と `compose.yaml` で起動する。完成の目安：手元の pilot-caller から VM につなぎ、1人用で操縦士が答える
4. **G3：門を閉める**：DNS、HTTPS、ファイアウォール、IAP。完成の目安：外から 443 だけが届き、8080・8399・22 には届かない。トークンのない問い合わせは断られる
5. **G4：見張りと時間割**：監視とアラート、インスタンス スケジュール。完成の目安：決めた時刻に起動・停止し、AIサーバーを止めるとアラートが来る
6. **G5：測る**：負荷の試験（`services/cmd/pilot-load/`）で、答えの速さと同時に考えられる頭脳の数を測る。完成の目安：`docs/cloud.md` の「速さの見込み」の表を実測値に書き直す
7. **G6（必要になったら）：形2を作る**：Cloud Run で同じものを動かし、起動の待ち時間と費用を形1と比べる

## 仮置きした値

| 項目 | 仮の値 | 決まり具合 |
| --- | --- | --- |
| リージョン | asia-northeast1（形2は asia-southeast1） | 仮 |
| VM | g2-standard-4（L4） | 仮 |
| ディスク | 100GB（pd-balanced） | 仮 |
| 同時に答える数（`-np`） | 16 | 仮。G5 で決める |
| 動かす時間 | 18:30〜23:30（日本時間） | 仮 |
| 予算 | 月50ドル（テストの間） | 仮 |
| アラート | 95% が 3秒、失敗 10%（どちらも5分） | 仮 |
| 形2の最大台数 | 1 | 仮。GPU の枠に合わせる |

## まだ決まっていないこと

- ドメイン名と、どこで買うか
- プロジェクトを開発用と本番用に分けるか
- VM の起動イメージ（Deep Learning VM か、Ubuntu にドライバーを入れるか）
- 形2を使うか。使うなら、モデルをイメージに入れるか Cloud Storage から読むか
- GCP の管理者を誰にするか
