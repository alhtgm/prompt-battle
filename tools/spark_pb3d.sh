#!/bin/bash
# リポジトリでの置き場所は tools/spark_pb3d.sh。Spark には /home/k-riu/hunyuan3d/pb3d として置く（入れ直し：docs/model-pipeline.md の「管理」）
# プロンプトバトルのモデル作り（Spark）の入口。どのアカウントから動かしても、k-riu の環境と AI の重みを使う（読むだけ）。
# 出力は必ず自分のフォルダに書く（例：~/pb3d-out）。この ~/hunyuan3d には書けない。使い方はリポジトリの docs/model-pipeline.md
#   pb3d img   <prompts.json> <出力フォルダ> [seeds] [ids]   … 文から参考画像（Z-Image-Turbo）
#   pb3d 3d    <出力フォルダ> <画像...>                     … 画像から色付きの GLB（Hunyuan3D-2.1、1つ約2.5分）
#   pb3d shape <出力フォルダ> <画像...>                     … 形だけ（高精細の色塗り paint の前段）
#   pb3d paint <shape.glb> <cut.png> <出力フォルダ> <名前> [下を切る割合]  … 高精細の色塗り（約4万面、2048 の PBR）
#   pb3d mv    ...  / pb3d prep ...                          … 人型メカ用の多視点（gen_mv.py / prep_mv.py）
#   pb3d post  preview|export ...                           … 向きをそろえ、絵を縮め、確認用の絵を作る（post3d.py）
#   pb3d py    <スクリプト> [引数...]                        … 自分で書いたスクリプトを同じ環境で動かす
set -euo pipefail
H=/home/k-riu/hunyuan3d
export HF_HOME=/home/k-riu/.cache/huggingface
export HF_HUB_OFFLINE=1 TRANSFORMERS_OFFLINE=1 HF_HUB_DISABLE_TELEMETRY=1
# 重みのフォルダには書けないので、diffusers・transformers が作るコードの写しは自分のホームに置く
export HF_MODULES_CACHE="$HOME/.cache/pb3d/hf_modules"

cmd="${1:-}"
[ -n "$cmd" ] && shift
case "$cmd" in
	img)   exec "$H/venv_img/bin/python" "$H/gen_img.py" "$@" ;;
	3d)    exec "$H/venv/bin/python" "$H/gen3d.py" "$@" ;;
	shape) exec "$H/venv/bin/python" "$H/shape3d.py" "$@" ;;
	paint) exec "$H/venv/bin/python" "$H/paint_hq.py" "$@" ;;
	mv)    exec "$H/venv/bin/python" "$H/gen_mv.py" "$@" ;;
	prep)  exec "$H/venv/bin/python" "$H/prep_mv.py" "$@" ;;
	post)  exec "$H/venv/bin/python" "$H/post3d.py" "$@" ;;
	py)    exec "$H/venv/bin/python" "$@" ;;
	*)
		sed -n '2,13p' "$0" | sed 's/^# \{0,1\}//'
		[ -z "$cmd" ] && exit 0 || exit 1 ;;
esac
