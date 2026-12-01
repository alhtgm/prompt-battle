# Cloud Run の形の置き場所の部品（server/docs/godot.md）。game-host が起動時に渡した試合の番号とチケットの一覧で動く。
# チケットの人だけを入れ、全員そろうか待ち時間が過ぎたら試合を始め、最終順位のあとはサーバーごと終える。
# 誰も来ないまま待ち時間が過ぎたときも終える。入り直しはチケットで見分ける。数値は data/cloud.json の server。
extends "res://net/hosting/hosting.gd"

const CONFIG_PATH: String = "res://data/cloud.json"

var match_id: String = ""
var tickets: PackedStringArray = PackedStringArray()
## 最初の1人が入ってから、チケットの人が全員そろうのを待つ上限（サーバーの時間の秒）
var join_wait_sec: float = 15.0
## 誰も来ないまま、サーバーを終えるまで（サーバーの時間の秒）
var idle_quit_sec: float = 120.0
## 終えるときに呼ぶもの（テストで差し替える）。空ならプロセスを終える
var on_finish: Callable
## 終えたか（二度は終えない）
var finished: bool = false

var _since_launch: float = 0.0
var _since_first_join: float = -1.0


## 試合の番号、チケットの一覧、data/cloud.json の server の値を受け取る
func setup(id: String, ticket_list: PackedStringArray, config: Dictionary) -> void:
	match_id = id
	tickets = ticket_list
	join_wait_sec = float(config.get("join_wait_sec", join_wait_sec))
	idle_quit_sec = float(config.get("idle_quit_sec", idle_quit_sec))


func allows_manual_start() -> bool:
	return false


func check_join(msg: Dictionary) -> String:
	var ticket: String = str(msg.get("ticket", ""))
	if ticket.is_empty() or not tickets.has(ticket):
		return "この試合のチケットではない"
	if server != null:
		for e: Dictionary in server.lobby:
			if str(e.get("key", "")) == ticket:
				return "このチケットはもう入っている"
	return ""


func seat_key(_name: String, msg: Dictionary) -> String:
	return str(msg.get("ticket", ""))


func ends_after_match() -> bool:
	return true


func finish() -> void:
	if finished:
		return
	finished = true
	if on_finish.is_valid():
		on_finish.call()
	else:
		get_tree().quit()


func _process(delta: float) -> void:
	if server == null or finished or server.session != null:
		return
	var d: float = delta * float(server.time_scale)
	_since_launch += d
	if server.lobby.is_empty():
		_since_first_join = -1.0
		if _since_launch >= idle_quit_sec:
			finish()  # 誰も来ない
		return
	_since_first_join = maxf(_since_first_join, 0.0) + d
	if server.lobby.size() >= tickets.size() or _since_first_join >= join_wait_sec:
		server.start_match_now()


## data/cloud.json を読む。読めなければ空の辞書（部品の既定の値を使う）
static func load_config() -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(CONFIG_PATH))
	return parsed if parsed is Dictionary else {}
