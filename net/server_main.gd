# 通信対戦の専用サーバーの入口。画面なしで起動し、待ち受けを始める。
# 起動（今の形）：godot --headless --path . res://net/server_main.tscn -- --port=7350
# 起動（Cloud Run の形。server/docs/game-host.md）：godot --headless --max-fps 60 res://net/server_main.tscn --
#   --transport=websocket --hosting=cloudrun --port=7401 --match-id=m_1 --tickets=t_a,t_b
extends Node

const GameData := preload("res://core/game_data.gd")
const GameServer := preload("res://net/game_server.gd")
const Transport := preload("res://net/transport.gd")
const CloudrunHost := preload("res://net/hosting/cloudrun_host.gd")

const HOSTING_LOCAL: String = "local"
const HOSTING_CLOUDRUN: String = "cloudrun"


func _ready() -> void:
	var data := GameData.new()
	if not data.load_dir():
		printerr("data/ が読めない：\n" + "\n".join(data.errors))
		get_tree().quit(1)
		return
	var opts: Dictionary = parse_args(OS.get_cmdline_user_args(), int(data.rule("online.port")))
	if not str(opts["error"]).is_empty():
		printerr(opts["error"])
		get_tree().quit(1)
		return
	var server := GameServer.new()
	server.name = "GameServer"
	server.time_scale = float(opts["time_scale"])
	server.transport_mode = str(opts["transport"])
	if opts["hosting"] == HOSTING_CLOUDRUN:
		var config: Dictionary = CloudrunHost.load_config().get("server", {})
		var host := CloudrunHost.new()
		host.setup(str(opts["match_id"]), opts["tickets"], config)
		server.hosting = host
		server.bind_address = str(config.get("bind_address", "127.0.0.1"))
	add_child(server)
	if server.start(data, int(opts["port"])) != OK:
		printerr(server.last_error)
		get_tree().quit(1)
		return
	print("プロンプトバトルのサーバーを起動しました（ポート %d、%s、%s）" % [opts["port"], opts["transport"], opts["hosting"]])


## 起動の引数を読む。返す辞書：port, time_scale, transport, hosting, match_id, tickets, error（問題がなければ空）
static func parse_args(args: PackedStringArray, default_port: int) -> Dictionary:
	var opts: Dictionary = {
		"port": default_port, "time_scale": 1.0, "transport": Transport.ENET, "hosting": HOSTING_LOCAL,
		"match_id": "", "tickets": PackedStringArray(), "error": "",
	}
	for arg: String in args:
		var value: String = arg.get_slice("=", 1)
		if arg.begins_with("--port="):
			opts["port"] = int(value)
		elif arg.begins_with("--time-scale="):
			opts["time_scale"] = float(value)
		elif arg.begins_with("--transport="):
			opts["transport"] = value
		elif arg.begins_with("--hosting="):
			opts["hosting"] = value
		elif arg.begins_with("--match-id="):
			opts["match_id"] = value
		elif arg.begins_with("--tickets="):
			var tickets := PackedStringArray()
			for t: String in value.split(",", false):
				tickets.append(t.strip_edges())
			opts["tickets"] = tickets
	if not [Transport.ENET, Transport.WEBSOCKET].has(opts["transport"]):
		opts["error"] = "--transport は enet か websocket にする（今は %s）" % opts["transport"]
	elif not [HOSTING_LOCAL, HOSTING_CLOUDRUN].has(opts["hosting"]):
		opts["error"] = "--hosting は local か cloudrun にする（今は %s）" % opts["hosting"]
	elif opts["hosting"] == HOSTING_CLOUDRUN and (opts["tickets"] as PackedStringArray).is_empty():
		opts["error"] = "--hosting=cloudrun では --tickets が要る"
	return opts
