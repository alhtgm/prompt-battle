# 3D物理の実験の釣り合いを測る道具。CPUどうしの試合を別々の世界で同時に回し、決着の内訳・武器ごとの勝率などを表示する。
# 実行（プロジェクト直下で）：godot --headless --fixed-fps 60 --path . -s tools/battle3d_balance.gd
#   試合数：-- --count=100　同時に回す数：-- --parallel=25　種の始まり：-- --seed=1000　制限時間（秒）：-- --time=75
#   機体のHP（rules.json の battle3d.robot.max_hp の代わりに）：-- --hp=80　ステージ（stages3d.json のID）：-- --stage=bowl
extends SceneTree

const Runner := preload("res://tests/support/battle3d_runner.gd")


func _initialize() -> void:
	_run()


func _run() -> void:
	await process_frame
	var runner := Runner.new()
	for arg: String in OS.get_cmdline_user_args():
		var v: String = arg.get_slice("=", 1)
		if arg.begins_with("--count="):
			runner.matches = int(v)
		elif arg.begins_with("--parallel="):
			runner.parallel = maxi(1, int(v))
		elif arg.begins_with("--seed="):
			runner.seed_base = int(v)
		elif arg.begins_with("--time="):
			runner.time_limit = float(v)
		elif arg.begins_with("--hp="):
			runner.max_hp = float(v)
		elif arg.begins_with("--stage="):
			runner.stage_id = v
	var t0: int = Time.get_ticks_msec()
	var results: Array[Dictionary] = await runner.run(self)
	var wall: float = float(Time.get_ticks_msec() - t0) / 1000.0
	if results.is_empty():
		quit(1)
		return
	print("ステージ %s" % runner.stage_id)
	for line: String in Runner.report_lines(Runner.summarize(results), wall):
		print(line)
	quit(0)
