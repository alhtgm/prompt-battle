#!/bin/bash
# 操縦士の頭脳（llama-server）を Spark の GPU で動かす。チームで1つのサーバーを共有し、各自のゲームから LAN でつなぐ。
# Spark に ssh で入り、このファイルを送って実行する（使い方は docs/docker.md の「頭脳を Spark で動かす」）：
#   bash spark_llm.sh start   … 取ってきて（初回だけ）、tmux のセッション pb-llm で起動する
#   bash spark_llm.sh stop    … 止める
#   bash spark_llm.sh status  … 動いているか確かめる
# 版とモデルは tools/fetch_llm.ps1・docker/llm.Dockerfile と同じ（llama.cpp b12400、Qwen3.5-2B）。CUDA 13 の arm64 版を使う
set -euo pipefail

DIR="${PB_LLM_DIR:-$HOME/prompt-battle-llm}"
PORT="${PB_LLM_PORT:-8399}"
# 何人もつなぐので、同時に答える数を多めにする。1つの頭脳の文脈は CTX / PARALLEL（既定 8192 / 2 と同じ 4096）
PARALLEL="${PB_LLM_PARALLEL:-16}"
CTX="${PB_LLM_CTX:-65536}"
BUILD=b12400
TAR="llama-${BUILD}-bin-ubuntu-cuda-13.5-arm64.tar.gz"
TAR_SHA="237348bf7c40c69f98d7d020c37b1cbba51d088021670f5d612204080db79e1c"
MODEL="Qwen3.5-2B-Q4_K_M.gguf"
MODEL_URL="https://huggingface.co/unsloth/Qwen3.5-2B-GGUF/resolve/f6d5376be1edb4d416d56da11e5397a961aca8ae/${MODEL}"
MODEL_SHA="aaf42c8b7c3cab2bf3d69c355048d4a0ee9973d48f16c731c0520ee914699223"

fetch() {
	mkdir -p "$DIR/bin" "$DIR/models"
	cd "$DIR"
	if [ ! -x bin/llama-server ]; then
		echo "== llama.cpp ${BUILD} を取る"
		curl -fL --retry 5 -o "$TAR" "https://github.com/ggml-org/llama.cpp/releases/download/${BUILD}/${TAR}"
		echo "${TAR_SHA}  ${TAR}" | sha256sum -c -
		tar -xzf "$TAR" -C bin --strip-components=1
		rm "$TAR"
	fi
	if ! echo "${MODEL_SHA}  models/${MODEL}" | sha256sum -c - > /dev/null 2>&1; then
		echo "== モデルを取る：${MODEL}"
		curl -fL --retry 5 -o "models/${MODEL}.part" "$MODEL_URL"
		echo "${MODEL_SHA}  models/${MODEL}.part" | sha256sum -c -
		mv "models/${MODEL}.part" "models/${MODEL}"
	fi
}

case "${1:-status}" in
	start)
		fetch
		if tmux has-session -t pb-llm 2>/dev/null; then
			echo "もう動いている（止めるときは stop）"
			exit 0
		fi
		tmux new -d -s pb-llm "LD_LIBRARY_PATH='$DIR/bin' '$DIR/bin/llama-server' -m '$DIR/models/${MODEL}' \
			--host 0.0.0.0 --port ${PORT} -c ${CTX} -np ${PARALLEL} -ngl 99 2>&1 | tee '$DIR/server.log'"
		for _ in $(seq 1 60); do
			curl -fs "http://127.0.0.1:${PORT}/health" > /dev/null 2>&1 && break
			sleep 2
		done
		curl -fs "http://127.0.0.1:${PORT}/health" > /dev/null && echo "起動した：ポート ${PORT}（記録は $DIR/server.log）" \
			|| { echo "起動できなかった（$DIR/server.log を見る）" >&2; exit 1; }
		;;
	stop)
		tmux kill-session -t pb-llm 2>/dev/null && echo "止めた" || echo "動いていない"
		;;
	status)
		if curl -fs "http://127.0.0.1:${PORT}/health" > /dev/null 2>&1; then
			echo "動いている：ポート ${PORT}"
		else
			echo "動いていない"
		fi
		;;
	*)
		echo "使い方：bash spark_llm.sh start | stop | status" >&2
		exit 1
		;;
esac
