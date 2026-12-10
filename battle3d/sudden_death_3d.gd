# 3Dのバトルのサドンデス（docs/design-3d.md「ギミック」）。試合の終盤、予告のあと外周の床が帯の形で崩れて、戦える範囲が狭まる。
# 崩れる帯にかかった床の箱は、当たり判定を縮めるか消す（外周の壁は残す）。崩れたら経路探索の網を作り直す。
# 崩れる時刻と範囲は試合時間だけで決まる。数値は rules.json の battle3d.gimmicks.sudden_death。
extends RefCounted

const Data3D := preload("res://battle3d/data3d.gd")
const StageBuilder := preload("res://battle3d/stage_builder.gd")

## BattleWorld（stage, stage_bodies, time, time_limit, data, log, nav_region を使う）。循環して読み込まないよう型は Node3D
var world: Node3D
## このステージで動くか
var enabled: bool = false
## 今の安全な範囲（中心から外周までの距離）。崩れる前は INF
var safe_half: float = INF
## 予告している次の範囲（予告していなければ INF）と、崩れる試合時間
var warn_half: float = INF
var warn_at: float = INF
## 崩れた回数
var collapses: int = 0
## 床の箱（stages3d.json の boxes の順）の今の形 { pos: Vector3, size: Vector3 }。消えた箱は空の辞書
var boxes: Array[Dictionary] = []
## 床の箱の当たり判定（boxes と同じ順。消えた箱は null）
var box_bodies: Array = []

var _cfg: Dictionary = {}
var _half_size: float = 15.0


func _init(battle_world: Node3D) -> void:
	world = battle_world
	_cfg = world.data.cfg["gimmicks"]["sudden_death"]
	enabled = bool(world.stage.get("sudden_death", false))
	_half_size = float(world.stage["half_size"])


## 試合の始めに戻す。床の箱の当たり判定（StageBuilder.build が返した順の、箱の分）を受け取る
func reset(bodies: Array) -> void:
	safe_half = INF
	warn_half = INF
	warn_at = INF
	collapses = 0
	boxes.clear()
	box_bodies = bodies.duplicate()
	for b: Dictionary in world.stage.get("boxes", []):
		boxes.append({"pos": Data3D.vec3(b["pos"]), "size": Data3D.vec3(b["size"])})


## k 回目（1から）に崩れる試合時間と、崩れたあとの範囲。崩れないなら空の辞書
func schedule(k: int) -> Dictionary:
	if not enabled:
		return {}
	var start: float = world.time_limit - float(_cfg["start_left_sec"])
	if start < float(_cfg["warn_sec"]):
		return {}  # 制限時間が短い（テストなど）ときは崩さない
	var half: float = _half_size - float(k) * float(_cfg["step"])
	if half < float(_cfg["min_half"]) - 1e-4:
		return {}
	return {"t": start + float(k - 1) * float(_cfg["interval_sec"]), "half": half}


## 刻みごとに呼ぶ。予告と崩れを進める
func step() -> void:
	if not enabled:
		return
	var next: Dictionary = schedule(collapses + 1)
	if next.is_empty():
		return
	var t: float = world.time
	if warn_at == INF and t >= float(next["t"]) - float(_cfg["warn_sec"]):
		warn_half = float(next["half"])
		warn_at = float(next["t"])
		world.log.append({"type": "collapse_warn", "t": t, "half": warn_half, "at": warn_at, "from": safe_half_or_size()})
	if t >= float(next["t"]):
		_collapse(float(next["half"]))


## 今の安全な範囲（崩れる前ならステージの広さ）
func safe_half_or_size() -> float:
	return minf(safe_half, _half_size)


## CPUが行き先を収める範囲（予告中なら崩れたあとの範囲）から keep_in 内側。サドンデスがなければ INF
func keep_half() -> float:
	var h: float = minf(safe_half, warn_half)
	return INF if h == INF else h - float(_cfg["keep_in"])


## 次に崩れるまでの秒数（予告していなければ -1）
func time_to_collapse() -> float:
	return maxf(0.0, warn_at - world.time) if warn_at != INF else -1.0


## 上から見た点が、崩れて床がなくなった所にあるか
func is_collapsed(p: Vector3) -> bool:
	return safe_half != INF and maxf(absf(p.x), absf(p.z)) > safe_half


## 崩れた縁で、上から見た点 p に一番近い点と距離（崩れていなければ空の辞書。形は StageBuilder.nearest_pit_edge と同じ）
func nearest_edge(p: Vector3) -> Dictionary:
	if safe_half == INF:
		return {}
	var h: float = safe_half
	var q := Vector3(clampf(p.x, -h, h), 0.0, clampf(p.z, -h, h))
	if absf(p.x) <= h and absf(p.z) <= h:
		# 内側にいるときは、一番近い辺へ出す
		if h - absf(p.x) < h - absf(p.z):
			q.x = signf(p.x if p.x != 0.0 else 1.0) * h
		else:
			q.z = signf(p.z if p.z != 0.0 else 1.0) * h
	var d: float = maxf(0.0, h - maxf(absf(p.x), absf(p.z)))
	return {"point": q, "dist": d, "center": q + Vector3(signf(q.x) if absf(q.x) >= h else 0.0, 0.0,
		signf(q.z) if absf(q.z) >= h else 0.0)}


## 外周を崩して、安全な範囲を half にする
func _collapse(half: float) -> void:
	var removed: Array[Dictionary] = []
	for k: int in boxes.size():
		var b: Dictionary = boxes[k]
		if b.is_empty() or _is_wall(b):
			continue
		var pos: Vector3 = b["pos"]
		var size: Vector3 = b["size"]
		var x0: float = maxf(pos.x - size.x * 0.5, -half)
		var x1: float = minf(pos.x + size.x * 0.5, half)
		var z0: float = maxf(pos.z - size.z * 0.5, -half)
		var z1: float = minf(pos.z + size.z * 0.5, half)
		var body: StaticBody3D = box_bodies[k]
		removed.append_array(_cut_pieces(pos, size, half))
		if x1 - x0 <= 1e-4 or z1 - z0 <= 1e-4:
			# 箱ごと外側：消す
			boxes[k] = {}
			box_bodies[k] = null
			if body != null:
				body.get_parent().remove_child(body)
				body.queue_free()
			continue
		var new_size := Vector3(x1 - x0, size.y, z1 - z0)
		if new_size.is_equal_approx(size):
			continue
		var new_pos := Vector3((x0 + x1) * 0.5, pos.y, (z0 + z1) * 0.5)
		boxes[k] = {"pos": new_pos, "size": new_size}
		if body != null:
			body.position = new_pos
			var cs: CollisionShape3D = body.get_child(0)
			var shape := BoxShape3D.new()
			shape.size = new_size
			cs.shape = shape
	safe_half = half
	warn_half = INF
	warn_at = INF
	collapses += 1
	# 崩れた形で経路探索の網を作り直す（消した当たり判定は木から外してあるので、網に入らない）
	if world.nav_region != null:
		world.nav_region.navigation_mesh = StageBuilder.bake_navmesh(world, world.data.cfg["nav"])
	world.log.append({"type": "collapse", "t": world.time, "half": half, "removed": removed})


## 外周の壁（中心がステージの広さより外にある箱）は崩さない
func _is_wall(b: Dictionary) -> bool:
	var pos: Vector3 = b["pos"]
	return absf(pos.x) > _half_size or absf(pos.z) > _half_size


## 箱のうち、範囲 half の外に出ている部分（最大4つの箱）。見た目の破片に使う
static func _cut_pieces(pos: Vector3, size: Vector3, half: float) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var x0: float = pos.x - size.x * 0.5
	var x1: float = pos.x + size.x * 0.5
	var z0: float = pos.z - size.z * 0.5
	var z1: float = pos.z + size.z * 0.5
	var ix0: float = clampf(x0, -half, half)
	var ix1: float = clampf(x1, -half, half)
	# x の外側（左右の帯。奥行きは箱全体）
	if x0 < -half:
		out.append(_piece(x0, minf(x1, -half), z0, z1, pos.y, size.y))
	if x1 > half:
		out.append(_piece(maxf(x0, half), x1, z0, z1, pos.y, size.y))
	# x の内側のうち、z の外側（手前と奥の帯）
	if ix1 > ix0:
		if z0 < -half:
			out.append(_piece(ix0, ix1, z0, minf(z1, -half), pos.y, size.y))
		if z1 > half:
			out.append(_piece(ix0, ix1, maxf(z0, half), z1, pos.y, size.y))
	return out.filter(func(d: Dictionary) -> bool: return (d["size"] as Vector3).x > 1e-4 and (d["size"] as Vector3).z > 1e-4)


static func _piece(x0: float, x1: float, z0: float, z1: float, y: float, h: float) -> Dictionary:
	return {"pos": Vector3((x0 + x1) * 0.5, y, (z0 + z1) * 0.5), "size": Vector3(x1 - x0, h, z1 - z0)}
