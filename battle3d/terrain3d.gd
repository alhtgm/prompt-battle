# 起伏のある地面（stages3d.json の terrain）の高さを決める。当たり判定（stage_builder.gd）・見た目（view/arena3d/stage_view.gd）・
# 障害物と出る位置の高さ合わせで同じ式を使う。乱数は使わず、丘（なだらかな盛り上がり）・外周の土手・細かいうねり（sin の重ね合わせ）で決まる
extends RefCounted


## 地面の (x, z) での高さ（m）
static func height(t: Dictionary, x: float, z: float) -> float:
	var h: float = 0.0
	for hill: Dictionary in t.get("hills", []):
		var c: Array = hill["pos"]
		var r: float = float(hill["radius"])
		var d: float = Vector2(x - float(c[0]), z - float(c[1])).length()
		if d < r:
			h += float(hill["height"]) * (0.5 + 0.5 * cos(PI * d / r))  # 真ん中が一番高く、縁で平らにつながる
	var rim: Dictionary = t.get("rim", {})
	if not rim.is_empty():
		var half: float = float(t["half"])
		var edge: float = maxf(absf(x), absf(z))
		var w: float = float(rim["width"])
		h += float(rim["height"]) * smoothstep(half - w, half, edge)
	var ripple: float = float(t.get("ripple", 0.0))
	if ripple > 0.0:
		h += ripple * (sin(x * 0.37 + 1.3) * sin(z * 0.29 + 0.7) + 0.5 * sin(x * 0.81 - z * 0.63 + 2.1))
	return h


## 格子の1辺の点の数（1 m おき。端から端まで）
static func grid_size(t: Dictionary) -> int:
	return int(roundf(float(t["half"]) * 2.0)) + 1


## 1 m おきの格子の高さ（HeightMapShape3D と同じ並び：x が速く変わり、z が遅く変わる。左上が (-half, -half)）
static func grid(t: Dictionary) -> PackedFloat32Array:
	var n: int = grid_size(t)
	var half: float = float(n - 1) * 0.5
	var out := PackedFloat32Array()
	out.resize(n * n)
	for j: int in n:
		for i: int in n:
			out[j * n + i] = height(t, float(i) - half, float(j) - half)
	return out


## 円（中心 x, z、半径 r）の中で一番低い所の高さ（障害物の底を地面に埋めるのに使う）
static func lowest_under(t: Dictionary, x: float, z: float, r: float) -> float:
	var low: float = height(t, x, z)
	for k: int in 8:
		var a: float = float(k) * TAU / 8.0
		low = minf(low, height(t, x + cos(a) * r, z + sin(a) * r))
	return low


## 地面の (x, z) での傾き（度）
static func slope_deg(t: Dictionary, x: float, z: float) -> float:
	var e: float = 0.25
	var dx: float = (height(t, x + e, z) - height(t, x - e, z)) / (2.0 * e)
	var dz: float = (height(t, x, z + e) - height(t, x, z - e)) / (2.0 * e)
	return rad_to_deg(atan(Vector2(dx, dz).length()))
