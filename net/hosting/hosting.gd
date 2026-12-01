# 置き場所の部品が共通で持つ形。試合サーバー（net/game_server.gd）は、入ってよい人、入り直しの見分け方、
# 試合を始める方法、試合が終わったあとの動きをここに聞く。中身は置き場所ごとの部品（local_host.gd・cloudrun_host.gd）が決める。
# 時間で決まること（そろうのを待つ、誰も来なければ終える）は、部品が自分の _process で見張る。
extends Node

## 試合サーバー（net/game_server.gd）。試合サーバーが自分の子にするときに入れる
var server: Node = null


## 待合室の先頭の人が「開始」を押して、試合を始められるか
func allows_manual_start() -> bool:
	return true


## hello を受け付けるか。よければ空文字、だめなら断る理由
func check_join(_msg: Dictionary) -> String:
	return ""


## 入り直しのときに、元の席を見分ける鍵。name は待合室で決まった名前
func seat_key(name: String, _msg: Dictionary) -> String:
	return name


## 試合が終わったとき（人間が全員抜けたときも）、サーバーごと終えるか。false なら待合室に戻る
func ends_after_match() -> bool:
	return false


## サーバーを終える（ends_after_match が true の部品だけが使う）
func finish() -> void:
	pass
