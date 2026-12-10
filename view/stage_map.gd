# ステージの見取り図（上から見た小さな図）。組み立ての画面で、そのラウンドのステージを見せる。
# ステージの辞書（data/stages.json の1つ、または3Dの data/stages3d.json の1つ）を読んで描くだけ。
# 3Dのステージは、床の箱を高さで明るさを変えて描き、坂・穴・跳ね板・丘・障害物を重ねる。
extends Control

const COL_FLOOR := Color(0.2, 0.19, 0.17)
const COL_WALL := Color(0.55, 0.5, 0.42)
const COL_PIT := Color(0.0, 0.0, 0.0)
const COL_PIT_EDGE := Color(0.85, 0.65, 0.15)
const COL_PACK := Color(0.45, 0.85, 1.0)
const SPAWN_COLORS: Array[Color] = [Color(0.3, 0.6, 1.0), Color(1.0, 0.55, 0.2)]
## 3Dのステージ：何もない所（落ちる）、床の高さごとの明るさ（低い→高い）、坂・跳ね板・丘・障害物
const COL_VOID := Color(0.03, 0.03, 0.03)
const COL_LOW := Color(0.18, 0.17, 0.15)
const COL_HIGH := Color(0.52, 0.47, 0.38)
const HEIGHT_FULL: float = 3.0
const COL_RAMP := Color(0.62, 0.52, 0.3)
const COL_PAD := Color(0.3, 0.9, 0.75)
const COL_HILL := Color(0.3, 0.42, 0.22)
const COL_PROP := Color(0.8, 0.3, 0.2)

var stage: Dictionary = {}


func set_stage(st: Dictionary) -> void:
	stage = st
	queue_redraw()


func _draw() -> void:
	if stage.is_empty():
		return
	var side: float = minf(size.x, size.y)
	var origin := Vector2((size.x - side) * 0.5, (size.y - side) * 0.5)
	var half: float = float(stage["half_size"])
	var k: float = side / (2.0 * half)
	var to_px := func(x: float, z: float) -> Vector2:
		return origin + Vector2(x + half, z + half) * k
	if stage.has("boxes") or stage.has("terrain"):
		_draw_3d(origin, half, k, to_px)
		return
	draw_rect(Rect2(origin, Vector2(side, side)), COL_FLOOR)
	draw_rect(Rect2(origin, Vector2(side, side)), COL_WALL, false, 2.0)
	for p: Dictionary in stage["packs"]:
		draw_circle(to_px.call(float(p["x"]), float(p["z"])), maxf(2.0, 0.6 * k), COL_PACK)
	for pit: Dictionary in stage["pits"]:
		var c: Vector2 = to_px.call(float(pit["x"]), float(pit["z"]))
		draw_circle(c, float(pit["r"]) * k, COL_PIT)
		draw_arc(c, float(pit["r"]) * k, 0.0, TAU, 32, COL_PIT_EDGE, 1.5)
	for i: int in stage["spawns"].size():
		var s: Dictionary = stage["spawns"][i]
		draw_circle(to_px.call(float(s["x"]), float(s["z"])), maxf(3.0, 1.0 * k), SPAWN_COLORS[i % 2])


## 3Dのステージ（stages3d.json）を上から描く
func _draw_3d(origin: Vector2, half: float, k: float, to_px: Callable) -> void:
	var side: float = 2.0 * half * k
	var has_terrain: bool = stage.get("terrain") is Dictionary
	draw_rect(Rect2(origin, Vector2(side, side)), COL_LOW if has_terrain else COL_VOID)
	if has_terrain:
		for h: Variant in (stage["terrain"] as Dictionary).get("hills", []):
			var hp: Array = h["pos"]
			var c: Color = COL_HILL.lerp(COL_HIGH, clampf(float(h.get("height", 1.0)) / HEIGHT_FULL, 0.0, 1.0) * 0.5)
			draw_circle(to_px.call(float(hp[0]), float(hp[1])), float(h["radius"]) * k, c)
	# 床の箱：上面の低い順に描き、高い所ほど明るくする
	var boxes: Array = []
	for b: Variant in stage.get("boxes", []):
		if b is Dictionary and not bool((b as Dictionary).get("invisible", false)):
			boxes.append(b)
	boxes.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["pos"][1]) + float(a["size"][1]) * 0.5 < float(b["pos"][1]) + float(b["size"][1]) * 0.5)
	for b: Dictionary in boxes:
		var top: float = float(b["pos"][1]) + float(b["size"][1]) * 0.5
		var c: Color = COL_LOW.lerp(COL_HIGH, clampf(top / HEIGHT_FULL, 0.0, 1.0))
		draw_rect(_rect3d(b["pos"][0], b["pos"][2], b["size"][0], b["size"][2], to_px), c)
		draw_rect(_rect3d(b["pos"][0], b["pos"][2], b["size"][0], b["size"][2], to_px), c.darkened(0.35), false, 1.0)
	for r: Variant in stage.get("ramps", []):
		var rp: Array = r["pos"]
		var rs: Array = r["size"]
		var along_x: bool = int(r.get("dir_deg", 0)) % 180 == 0
		var w: float = float(rs[0]) if along_x else float(rs[2])
		var d: float = float(rs[2]) if along_x else float(rs[0])
		var rect: Rect2 = _rect3d(rp[0], rp[2], w, d, to_px)
		draw_rect(rect, COL_RAMP)
		# 登る向きの矢印
		var dir_rad: float = deg_to_rad(float(r.get("dir_deg", 0)))
		var dv := Vector2(cos(dir_rad), sin(dir_rad)) * minf(rect.size.x, rect.size.y) * 0.35
		var c0: Vector2 = rect.get_center()
		draw_line(c0 - dv, c0 + dv, COL_HIGH.lightened(0.3), 2.0)
	for p: Variant in stage.get("pits", []):
		var pp: Array = p["pos"]
		var ps: Array = p["size"]
		var rect: Rect2 = _rect3d(pp[0], pp[1], ps[0], ps[1], to_px)
		draw_rect(rect, COL_PIT)
		draw_rect(rect, COL_PIT_EDGE, false, 1.5)
	for pad: Variant in stage.get("boost_pads", []):
		var bp: Array = pad["pos"]
		var bs: Array = pad["size"]
		draw_rect(_rect3d(bp[0], bp[2], bs[0], bs[1], to_px), COL_PAD, false, 2.0)
	for pr: Variant in stage.get("props", []):
		var prp: Array = pr["pos"]
		draw_circle(to_px.call(float(prp[0]), float(prp[2])), maxf(1.5, 0.45 * k), COL_PROP)
	draw_rect(Rect2(origin, Vector2(side, side)), COL_WALL, false, 2.0)
	for i: int in stage["spawns"].size():
		var s: Dictionary = stage["spawns"][i]
		draw_circle(to_px.call(float(s["x"]), float(s["z"])), maxf(3.0, 1.0 * k), SPAWN_COLORS[i % 2])


## 中心 (x, z) と大きさ (sx, sz) の長方形を画面の長方形にする
func _rect3d(x: Variant, z: Variant, sx: Variant, sz: Variant, to_px: Callable) -> Rect2:
	var a: Vector2 = to_px.call(float(x) - float(sx) * 0.5, float(z) - float(sz) * 0.5)
	var b: Vector2 = to_px.call(float(x) + float(sx) * 0.5, float(z) + float(sz) * 0.5)
	return Rect2(a, b - a)
