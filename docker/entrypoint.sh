#!/bin/sh
# 開発環境のコンテナの入口。/project に共有したプロジェクトのフォルダで、次のどれかをする。
#   test [引数]   … モデルなどを取り込んでから、全テストを画面なしで回す（引数は run_all.gd へ。例：--only=test_ex_mode）
#   import        … モデルなどの取り込みだけ
#   server [引数] … 取り込んでから、通信対戦の専用サーバーを起動する（例：--port=7350）
#   それ以外      … そのまま実行する（例：bash、godot --version）
# 速さのため、/project（Windows のフォルダ。読むだけ）を /work（Docker の保存領域、Linux のファイル）へ写してから動かす。
# Windows のフォルダの上で Godot に取り込ませると、細かい読み書きが遅く、3D のモデルが入った版では数時間かかるため。
# 取り込みで出来るもの（.godot・.import・.uid・取り出した画像）は /work にだけ残り、Windows のフォルダは汚さない
set -e

if [ ! -f /project/project.godot ]; then
	echo "/project に project.godot がない。プロジェクトのフォルダを /project に共有して起動する（docs/docker.md）" >&2
	exit 1
fi

# 写す。--delete で Windows 側で消したコードやテストは消すが、取り込みで出来たものは消さない（P = 守る）。
# assets の下は、モデルから取り出した画像（.png・.jpg）が出来るので丸ごと守る。
# -u：/work の方が新しいファイル（取り込みで書き直された .import など）は上書きしない
sync_work() {
	echo "== プロジェクトを写す（/project → /work）"
	rsync -a -u --delete \
		--exclude=/.git --exclude=/.godot \
		--filter='P *.import' --filter='P *.uid' --filter='P /assets/**' \
		/project/ /work/
}
sync_work
cd /work

# Git LFS の本体を取らずに clone すると、モデルが「LFS の目印」だけのファイルになっている
lfs_check() {
	for f in $(find assets -name '*.glb' 2>/dev/null | head -n 20); do
		if head -c 40 "$f" | grep -q "git-lfs"; then
			echo "注意：$f が Git LFS の目印のまま。手元で git lfs pull をしてから動かす" >&2
			return
		fi
	done
}

godot_import() {
	echo "== モデルなどを取り込む（初回は数分かかる）"
	if ! godot --headless --path . --import > /tmp/import.log 2>&1; then
		tail -n 30 /tmp/import.log >&2
		echo "取り込みに失敗した（上の記録を見る）" >&2
		exit 1
	fi
}

cmd="${1:-test}"
case "$cmd" in
	test)
		shift || true
		lfs_check
		godot_import
		echo "== 全テストを回す"
		exec godot --headless --fixed-fps 60 --path . -s tests/run_all.gd -- "$@"
		;;
	import)
		lfs_check
		godot_import
		echo "取り込みが終わった"
		;;
	server)
		shift || true
		lfs_check
		godot_import
		exec godot --headless --path . res://net/server_main.tscn -- "$@"
		;;
	*)
		exec "$@"
		;;
esac
