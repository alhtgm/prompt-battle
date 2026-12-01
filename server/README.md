# サーバー側（Cloud Run）

通信対戦をインターネットで遊ぶための、サーバー側の設計書と、これから作るプログラムを置くフォルダ。マッチング、試合サーバー、操縦士の LLM（AIサーバー）を、**すべて Google Cloud の Cloud Run で動かす**。

- 状態：段階 C1（Godot の試合サーバーを WebSocket と Cloud Run の形で動かせるようにする）まで作った。Go のプログラムはまだない（進み具合は `docs/plan.md`）
- このフォルダには `.gdignore` を置き、Godot に読み込ませない

## 元の文書との関係

- `docs/` の文書（`design.md`、`game-rules.md` など）は変えない。ここの設計は、`docs/design.md` の「通信対戦」（IPアドレスでつなぐ形）の続き
- ここの設計が元の文書と違う所は、`docs/architecture.md` の「元の設計との違い」にまとめる。採用が決まったら、元の文書をどう直すかはチームで決める
- ゲームの中身（`core/`、`agent/`）は変えない。Godot 側で変えるのは `net/` と、通信対戦の画面（`view/online/`）だけ（`docs/godot.md`）

## 読む順番

| 文書 | 中身 |
| --- | --- |
| `docs/architecture.md` | 全体の形、サービスとコンテナ、通信、元の設計との違い |
| `docs/cold-start.md` | Cloud Run の起動待ち（0台から起こすときの待ち時間）の扱い |
| `docs/game-host.md` | game サービス：マッチング、試合サーバーの起動と片付け、WebSocket の中継、AI の呼び出し役 |
| `docs/pilot.md` | pilot サービス：AIサーバー（pilot-mcp と llama-server） |
| `docs/godot.md` | Godot 側（`net/`）の変更 |
| `docs/operations.md` | GCP の準備、権限、守り、監視、費用、置き方の手順 |
| `docs/plan.md` | 作る順番、仮置きした値、まだ決まっていないこと |
| `docs/old/` | 以前の案（Edgegap を使う案など）。参考として残す。中の文書の置き場所の書き方（`docs/cloud.md` など）は、移す前のまま |

## フォルダ構成（これから作るものを含む）

```text
server/
├─ .gdignore            Godot に読み込ませない
├─ README.md            この文書
├─ docs/                設計書
├─ go.mod               Go のモジュール（段階 C2 から）
├─ cmd/
│  ├─ game-host/        game サービスのプログラム（C2 から）
│  └─ pilot-mcp/        pilot サービスの受付（C4 から）
├─ internal/            Go の部品（C2 から）
└─ deploy/              イメージの作り方、サービスの設定、GCP の準備の手順（C3 から）
```

Godot 側の変更（`net/` のファイル）と、Linux 用の書き出し設定（`export_presets.cfg`）は、Godot のプロジェクトに入れる必要があるので、このフォルダの外に置く。

## テストの実行

- Go：`server/` で `go test ./...`
- Godot：今までどおり `godot --headless --path . -s tests/run_all.gd`
