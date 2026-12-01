# 通信の切り替え口。ENet（UDP。LAN と IPアドレスでつなぐ形）と WebSocket（Cloud Run の形。server/docs/）の
# どちらかで、サーバーとクライアントの通信（MultiplayerPeer）を作る。相手を切る命令も、どちらでも使える形でここにまとめる。
extends RefCounted

const ENET: String = "enet"
const WEBSOCKET: String = "websocket"
## WebSocket の送受信の入れ物の大きさ。バトルの動きは1回で数KBになるので、余裕を持たせる
const WS_BUFFER_BYTES: int = 1 << 20
## WebSocket で相手を切るまで待つ時間（秒）。すぐ切ると、直前に送ったものが届かない
const KICK_DELAY_SEC: float = 1.0

var mode: String = ENET
var peer: MultiplayerPeer = null
## 失敗したときの理由（画面とログ用）
var error_text: String = ""


## サーバーとして待ち受ける。bind_address は WebSocket のときだけ使う（"*" ならすべて。Cloud Run の中では "127.0.0.1"）
func listen(transport_mode: String, port: int, max_clients: int, bind_address: String = "*") -> Error:
	mode = transport_mode
	var err: Error = OK
	match mode:
		ENET:
			var e := ENetMultiplayerPeer.new()
			err = e.create_server(port, max_clients)
			peer = e
		WEBSOCKET:
			var w := _new_websocket()
			err = w.create_server(port, bind_address)
			peer = w
		_:
			error_text = "知らない通信の形：%s" % mode
			return ERR_INVALID_PARAMETER
	if err != OK:
		error_text = "ポート %d で待ち受けられない（%d）" % [port, err]
	return err


## クライアントとしてつなぐ。address が ws:// か wss:// で始まれば WebSocket（port は使わない）、そうでなければ ENet
func connect_to(address: String, port: int) -> Error:
	mode = mode_for_address(address)
	var err: Error = OK
	if mode == WEBSOCKET:
		var w := _new_websocket()
		err = w.create_client(address)
		peer = w
	else:
		var e := ENetMultiplayerPeer.new()
		err = e.create_client(address, port)
		peer = e
	if err != OK:
		error_text = "つなげない（%d）" % err
	return err


## 相手をすぐ切ると、送りかけのものが消えるか。WebSocket は消えるので、呼ぶ側が KICK_DELAY_SEC だけ待ってから kick する
func kick_drops_unsent() -> bool:
	return mode == WEBSOCKET


## 相手を切る。ENet は直前に送ったもの（入れない理由など）を送り終えてから切る
func kick(peer_id: int) -> void:
	if peer == null:
		return
	if peer is ENetMultiplayerPeer:
		var p: ENetPacketPeer = (peer as ENetMultiplayerPeer).get_peer(peer_id)
		if p != null:
			p.peer_disconnect_later()
	else:
		peer.disconnect_peer(peer_id)


func close() -> void:
	if peer != null:
		peer.close()


## つなぐ先の書き方から、通信の形を決める
static func mode_for_address(address: String) -> String:
	return WEBSOCKET if address.begins_with("ws://") or address.begins_with("wss://") else ENET


static func _new_websocket() -> WebSocketMultiplayerPeer:
	var w := WebSocketMultiplayerPeer.new()
	w.inbound_buffer_size = WS_BUFFER_BYTES
	w.outbound_buffer_size = WS_BUFFER_BYTES
	return w
