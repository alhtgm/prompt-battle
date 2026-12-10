#!/bin/sh
# 操縦士の頭脳のコンテナの入口。モデルを /models（Docker の保存領域）に取り、SHA-256 で確かめてから llama-server を起動する
# モデルは環境変数 LLM_MODEL で選ぶ：qwen2b（既定。data/llm.json と同じ）/ qwen0.8b / lfm-jp。版と SHA-256 は tools/fetch_llm.ps1 と同じ
# サーバーの設定は data/llm.json に合わせる（-c 8192 / -np 2 / -t 8）。変えるときは LLM_CTX・LLM_PARALLEL・LLM_THREADS
set -e
case "${LLM_MODEL:-qwen2b}" in
	qwen2b)
		file="Qwen3.5-2B-Q4_K_M.gguf"
		url="https://huggingface.co/unsloth/Qwen3.5-2B-GGUF/resolve/f6d5376be1edb4d416d56da11e5397a961aca8ae/Qwen3.5-2B-Q4_K_M.gguf"
		sha="aaf42c8b7c3cab2bf3d69c355048d4a0ee9973d48f16c731c0520ee914699223" ;;
	qwen0.8b)
		file="Qwen3.5-0.8B-Q4_K_M.gguf"
		url="https://huggingface.co/unsloth/Qwen3.5-0.8B-GGUF/resolve/6ab461498e2023f6e3c1baea90a8f0fe38ab64d0/Qwen3.5-0.8B-Q4_K_M.gguf"
		sha="bd258782e35f7f458f8aced1adc053e6e92e89bc735ba3be89d38a06121dc517" ;;
	lfm-jp)
		file="LFM2.5-1.2B-JP-202606-Q4_K_M.gguf"
		url="https://huggingface.co/LiquidAI/LFM2.5-1.2B-JP-202606-GGUF/resolve/448ba3f7d408c2f5c32cec8038612f7c1ed9f054/LFM2.5-1.2B-JP-202606-Q4_K_M.gguf"
		sha="23d4d4060cb06463563f6e8644bbbc7d1cb0bfe4cf21d5edf3ccc6f515fd44bb" ;;
	*)
		echo "LLM_MODEL が分からない：$LLM_MODEL（qwen2b / qwen0.8b / lfm-jp）" >&2
		exit 1 ;;
esac

path="/models/$file"
if [ ! -f "$path" ] || ! echo "$sha  $path" | sha256sum -c - > /dev/null 2>&1; then
	echo "== モデルを取る：$file（初回だけ。1GB ほど）"
	curl -fL --retry 5 -o "$path.part" "$url"
	echo "$sha  $path.part" | sha256sum -c -
	mv "$path.part" "$path"
fi
echo "== llama-server を起動する：$file（ポート 8399）"
exec llama-server -m "$path" --host 0.0.0.0 --port 8399 \
	-c "${LLM_CTX:-8192}" -np "${LLM_PARALLEL:-2}" -t "${LLM_THREADS:-8}" "$@"
