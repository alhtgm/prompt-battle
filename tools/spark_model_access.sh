#!/bin/bash
# Spark のモデル作りの仕組み（k-riu の ~/hunyuan3d と AI の重み）を、チームのメンバーが読めるようにする（ACL）。
# k-riu のアカウントで Spark に入って実行する。読むだけで、消したり書き換えたりはできない。ホームのほかのフォルダは見えない。
#   bash spark_model_access.sh add <アカウント名>...      … 読めるようにする（新しいメンバーが入ったとき）
#   bash spark_model_access.sh remove <アカウント名>...   … 読めなくする
#   bash spark_model_access.sh list                        … 今読める人
# 使い方はリポジトリの docs/model-pipeline.md
set -euo pipefail

HOME_DIR=/home/k-riu
# 通り抜けるだけのフォルダ（中の一覧は見えない）
PASS=("$HOME_DIR" "$HOME_DIR/.cache" "$HOME_DIR/.local" "$HOME_DIR/.local/share")
# 中まで読めるフォルダ：仕組み・AI の重み・Python 本体（venv が指している）
READ=("$HOME_DIR/hunyuan3d" "$HOME_DIR/.cache/huggingface" "$HOME_DIR/.local/share/uv")

check_user() {
	if ! getent passwd "$1" > /dev/null; then
		echo "Spark にないアカウント：$1" >&2
		exit 1
	fi
}

case "${1:-list}" in
	add)
		shift
		[ $# -gt 0 ] || { echo "アカウント名を書く" >&2; exit 1; }
		for u in "$@"; do
			check_user "$u"
			setfacl -m "u:$u:x" "${PASS[@]}"
			for d in "${READ[@]}"; do
				setfacl -R -m "u:$u:rX" "$d"
				# これから出来るファイルも読めるように（フォルダの既定の ACL）
				find "$d" -type d -exec setfacl -d -m "u:$u:rX" {} +
			done
			echo "読めるようにした：$u"
		done
		;;
	remove)
		shift
		[ $# -gt 0 ] || { echo "アカウント名を書く" >&2; exit 1; }
		for u in "$@"; do
			check_user "$u"
			setfacl -x "u:$u" "${PASS[@]}"
			for d in "${READ[@]}"; do
				setfacl -R -x "u:$u" "$d"
				find "$d" -type d -exec setfacl -d -x "u:$u" {} +
			done
			echo "読めなくした：$u"
		done
		;;
	list)
		getfacl -p "$HOME_DIR/hunyuan3d" 2>/dev/null | sed -n 's/^user:\([^:][^:]*\):.*/\1/p' | sort -u
		;;
	*)
		sed -n '2,7p' "$0" | sed 's/^# \{0,1\}//'
		exit 1
		;;
esac
