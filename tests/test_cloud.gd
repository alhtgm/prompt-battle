# Cloud Run の形の試合サーバーのテスト（server/docs/godot.md・段階 C1）。同じプロセスの中で、WebSocket でつないで確かめる。
# 置き場所の部品（net/hosting/cloudrun_host.gd）が、チケットの人だけを入れ、そろったら始め、終わったらサーバーを終えること。
# サーバーの時間は速めて（time_scale）、締め切りや待ち時間を縮める。
extends "res://tests/support/test_case.gd"

const GameData := preload("res://core/game_data.gd")
const GameServer := preload("res://net/game_server.gd")
const GameClient := preload("res://net/game_client.gd")
const Transport := preload("res://net/transport.gd")
const CloudrunHost := preload("res://net/hosting/cloudrun_host.gd")
const ServerMain := preload("res://net/server_main.gd")
const DefaultAgents := preload("res://agent/default_agents.gd")

## tests/test_online.gd（7391〜7393）とぶつからない番号
const PORT: int = 7381
const SCALE: float = 60.0
## 1つの試合を待つ上限（実時間の秒）
const MATCH_TIMEOUT_SEC: float = 90.0


func _tree() -> SceneTree:
	return Engine.get_main_loop() as SceneTree


func _frame() -> void:
	await _tree().process_frame


## cond が true になるまで待つ（上限 sec 秒）。なったら true
func _wait_until(cond: Callable, sec: float) -> bool:
	var t0: int = Time.get_ticks_msec()
	while not cond.call():
		if Time.get_ticks_msec() - t0 > int(sec * 1000.0):
			return false
		await _frame()
	return true


func _data() -> GameData:
	var d := GameData.new()
	d.load_dir()
	return d


## Cloud Run の形の置き場所の部品。終えるときはプロセスを終えず、finished だけを立てる
func _cloud_host(tickets: Array, join_wait_sec: float = 15.0, idle_quit_sec: float = 120.0) -> Node:
	var host := CloudrunHost.new()
	host.setup("m_test", PackedStringArray(tickets), {"join_wait_sec": join_wait_sec, "idle_quit_sec": idle_quit_sec})
	host.on_finish = func() -> void: pass
	return host


func _server(port: int, hosting: Node) -> Node:
	var server := GameServer.new()
	server.name = "CloudServer%d" % port
	server.time_scale = SCALE
	server.transport_mode = Transport.WEBSOCKET
	server.bind_address = "127.0.0.1"
	server.hosting = hosting
	_tree().root.add_child(server)
	check_eq(server.start(_data(), port), OK, "WebSocket で待ち受けを始める")
	return server


func _client(port: int, player_name: String, ticket: String = "") -> Node:
	var c := GameClient.new()
	c.name = "CloudClient_%d_%d" % [port, Time.get_ticks_usec()]
	c.ticket = ticket
	_tree().root.add_child(c)
	c.connect_to(_data(), DefaultAgents.new(false), "ws://127.0.0.1:%d" % port, 0, player_name)
	return c


func _teardown(nodes: Array) -> void:
	for i: int in range(nodes.size() - 1, -1, -1):
		var n: Node = nodes[i]
		if is_instance_valid(n):
			if n.has_method("close"):
				n.close()
			n.queue_free()
	await _frame()
	await _frame()


func _humans(server: Node) -> int:
	var n: int = 0
	for p: Variant in server.session.players:
		n += 1 if p.is_human else 0
	return n


## 各クライアントが自分の番の操作をして、最終順位まで進める。返すのはクライアントごとの最終順位
func _play_to_end(clients: Array) -> Array:
	var finals: Array = []
	for c: Variant in clients:
		finals.append([])
	var t0: int = Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < int(MATCH_TIMEOUT_SEC * 1000.0):
		var all_seen: bool = true
		for k: int in clients.size():
			var s: Variant = clients[k].session
			if (finals[k] as Array).is_empty():
				all_seen = false
			if s == null:
				continue
			var me: Variant = s.get_player(s.my_id)
			match s.phase:
				"draft":
					if not me.done_this_phase:
						var picks: Dictionary = {}
						for kind: String in GameData.KINDS:
							picks[kind] = s.draft_offer[kind][0].uid
						s.draft_pick(s.my_id, picks)
				"build":
					if me.alive and not me.done_this_phase and not me.hand.is_empty():
						var frame: int = -1
						var weapons: Array = []
						for part: Variant in me.hand:
							if part.kind == "frame" and frame < 0:
								frame = part.uid
							elif part.kind == "weapon" and weapons.is_empty():
								weapons.append(part.uid)
						s.submit_build(s.my_id, frame, weapons, [], "突撃しろ")
				"loot":
					if me.alive and not me.done_this_phase and not me.perk_choices.is_empty():
						s.choose_perk(s.my_id, me.perk_choices[0])
				"finished":
					if (finals[k] as Array).is_empty():
						var places: Array = []
						for p: Variant in s.players:
							places.append(p.place)
						finals[k] = places
		if all_seen:
			break
		await _frame()
	return finals


func test_transport_is_chosen_by_address() -> void:
	check_eq(Transport.mode_for_address("ws://127.0.0.1:7401"), Transport.WEBSOCKET, "ws:// は WebSocket")
	check_eq(Transport.mode_for_address("wss://game.example/v1/matches/m_1/ws"), Transport.WEBSOCKET, "wss:// は WebSocket")
	check_eq(Transport.mode_for_address("192.168.0.5"), Transport.ENET, "IPアドレスは ENet")
	check_eq(Transport.mode_for_address("127.0.0.1"), Transport.ENET, "127.0.0.1 も ENet")


func test_server_reads_its_launch_arguments() -> void:
	var o: Dictionary = ServerMain.parse_args(PackedStringArray([
		"--transport=websocket", "--hosting=cloudrun", "--port=7401", "--match-id=m_1", "--tickets=t_a, t_b"]), 7350)
	check_eq(o["error"], "", "正しい引数なら問題なし")
	check_eq(o["port"], 7401, "ポートを読む")
	check_eq(o["transport"], Transport.WEBSOCKET, "通信の形を読む")
	check_eq(o["hosting"], "cloudrun", "置き場所を読む")
	check_eq(o["match_id"], "m_1", "試合の番号を読む")
	check(same(Array(o["tickets"]), ["t_a", "t_b"]), "チケットの一覧を読む（空白は除く）")
	var d: Dictionary = ServerMain.parse_args(PackedStringArray(), 7350)
	check(d["error"] == "" and d["port"] == 7350 and d["transport"] == Transport.ENET and d["hosting"] == "local",
		"引数がなければ今の形（ENet・local・既定のポート）")
	check(not str(ServerMain.parse_args(PackedStringArray(["--transport=udp"]), 7350)["error"]).is_empty(),
		"知らない通信の形は問題にする")
	check(not str(ServerMain.parse_args(PackedStringArray(["--hosting=cloudrun"]), 7350)["error"]).is_empty(),
		"cloudrun でチケットがなければ問題にする")


func test_full_match_over_websocket_and_server_finishes_after_final() -> void:
	var host: Node = _cloud_host(["t_a", "t_b"])
	var server: Node = _server(PORT, host)
	var c1: Node = _client(PORT, "あおい", "t_a")
	var c2: Node = _client(PORT, "みどり", "t_b")
	var started: bool = await _wait_until(func() -> bool: return c1.session != null and c2.session != null, 10.0)
	check(started, "2人そろうと、開始を押さなくても試合が始まる")
	if not started:
		await _teardown([server, c1, c2])
		return
	check(server.session.players.size() == 6 and _humans(server) == 2, "2人＋CPU4人の6人戦になる")
	var finals: Array = await _play_to_end([c1, c2])
	check(not (finals[0] as Array).is_empty() and same(finals[0], finals[1]), "WebSocket で2人に同じ最終順位が届く")
	var sorted_places: Array = (finals[0] as Array).duplicate()
	sorted_places.sort()
	check_eq(sorted_places, [1, 2, 3, 4, 5, 6], "順位が 1〜6 に1人ずつ")
	var done: bool = await _wait_until(func() -> bool: return host.finished, 10.0)
	check(done, "最終順位のあとは、待合室に戻らずサーバーを終える")
	await _teardown([server, c1, c2])


func test_only_listed_tickets_join_and_rejoin_by_ticket() -> void:
	var host: Node = _cloud_host(["t_a", "t_b"])
	var server: Node = _server(PORT + 1, host)
	var stranger: Node = _client(PORT + 1, "よそ者", "t_x")
	var no_ticket: Node = _client(PORT + 1, "なし")
	var refused: bool = await _wait_until(func() -> bool:
		return stranger.status == GameClient.Status.CLOSED and no_ticket.status == GameClient.Status.CLOSED, 5.0)
	check(refused, "一覧にないチケットと、チケットのない人は入れない")
	check(str(stranger.reason).contains("チケット"), "断った理由が届く（%s）" % stranger.reason)
	check(server.session == null, "知らない人では試合が始まらない")

	var c1: Node = _client(PORT + 1, "あおい", "t_a")
	var c2: Node = _client(PORT + 1, "みどり", "t_b")
	var started: bool = await _wait_until(func() -> bool:
		return server.session != null and c2.session != null and c2.session.phase == "draft", 10.0)
	check(started, "チケットの2人がそろうと試合が始まる")
	if not started:
		await _teardown([server, stranger, no_ticket, c1, c2])
		return
	var twin: Node = _client(PORT + 1, "にせもの", "t_a")
	var twin_refused: bool = await _wait_until(func() -> bool: return twin.status == GameClient.Status.CLOSED, 5.0)
	check(twin_refused, "つながっている人のチケットでは、ほかの人は入れない")

	var pid: int = c2.session.my_id
	c2.close()
	var handed: bool = await _wait_until(func() -> bool: return not server.session.get_player(pid).is_human, 5.0)
	check(handed, "切れた人の席は CPU が引き継ぐ")
	var back: Node = _client(PORT + 1, "べつの名前", "t_b")
	var reseated: bool = await _wait_until(func() -> bool:
		return server.session != null and server.session.get_player(pid).is_human and back.session != null, 5.0)
	check(reseated, "同じチケットで入り直すと、名前が違っても元の席に戻る")
	if reseated:
		check_eq(back.session.my_id, pid, "戻った席は元のプレイヤー")

	c1.close()
	back.close()
	var done: bool = await _wait_until(func() -> bool: return host.finished, 5.0)
	check(done, "人間が全員抜けたら、サーバーを終える")
	await _teardown([server, stranger, no_ticket, c1, c2, twin, back])


func test_starts_with_whoever_came_when_the_wait_is_over() -> void:
	# 待つのは15秒（サーバーの時間）。SCALE 60 なので実時間では 0.25秒
	var host: Node = _cloud_host(["t_a", "t_b", "t_c"])
	var server: Node = _server(PORT + 2, host)
	var c1: Node = _client(PORT + 2, "あおい", "t_a")
	var started: bool = await _wait_until(func() -> bool: return server.session != null, 5.0)
	check(started, "全員そろわなくても、待ち時間が過ぎたら今いる人で始める")
	if started:
		check(server.session.players.size() == 6 and _humans(server) == 1, "来なかった席は CPU で埋める")
	await _teardown([server, c1])


func test_server_finishes_when_nobody_comes() -> void:
	# 誰も来ないまま120秒（サーバーの時間）。SCALE 60 なので実時間では2秒
	var host: Node = _cloud_host(["t_a"])
	var server: Node = _server(PORT + 3, host)
	var done: bool = await _wait_until(func() -> bool: return host.finished, 6.0)
	check(done, "誰も来なければ、サーバーを終える")
	check(server.session == null, "試合は始まっていない")
	await _teardown([server])
