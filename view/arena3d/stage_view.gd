# 3D物理の実験のステージの見た目。stages3d.json の部品（箱・坂・加速板）を、当たり判定と同じ形で描く。
# 当たり判定は battle3d/stage_builder.gd が作る。ここは描くだけ。速さが分かるよう、床に市松模様を貼る。
# follow(world) すると、サドンデスの予告（崩れる帯を赤く点滅）と崩れ（床を縮め、崩れた所を破片にして落とす）も描く。
extends Node3D

const StageBuilder := preload("res://battle3d/stage_builder.gd")
const Data3D := preload("res://battle3d/data3d.gd")

const FLOOR_COLOR := Color(0.36, 0.36, 0.38)
const RAISED_COLOR := Color(0.55, 0.47, 0.36)
const RAMP_COLOR := Color(0.62, 0.52, 0.3)
const ABYSS_COLOR := Color(0.06, 0.02, 0.02)
## 加速板の板と矢印の色（光って見えるよう、陰をつけない）
const PAD_COLOR := Color(0.1, 0.45, 0.55)
const PAD_ARROW_COLOR := Color(0.55, 1.0, 1.0)
## サドンデス：予告の帯の色と点滅の速さ（1秒あたり）、破片が落ちて消えるまでの秒数
const WARN_COLOR := Color(1.0, 0.15, 0.1)
const WARN_BLINK_HZ: float = 3.0
const DEBRIS_SEC: float = 2.0
## 市松模様の1マスの大きさ（m）
const TILE: float = 1.0


## 床の箱の見た目（stages3d.json の boxes の順。崩れて消えたら null）
var _box_meshes: Array = []
var _stage: Dictionary = {}
var _checker: Texture2D
var _world: Node3D
var _log_read: int = 0
var _warn_nodes: Array[MeshInstance3D] = []
var _warn_t: float = 0.0
var _debris: Array[Dictionary] = []


func setup(stage: Dictionary, fall_y: float) -> void:
	_stage = stage
	_checker = _checker_texture()
	_build_boxes()
	for r: Dictionary in stage.get("ramps", []):
		var prism := PrismMesh.new()
		var size: Array = r["size"]
		prism.size = Vector3(float(size[0]), float(size[1]), float(size[2]))
		prism.left_to_right = 1.0  # 高い側が +x（StageBuilder.ramp_points と同じ形）
		var local := Transform3D(Basis.IDENTITY, Vector3(0, float(size[1]) * 0.5, 0))
		_add(prism, StageBuilder.ramp_transform(r) * local, _material(RAMP_COLOR, _checker))
	for pad: Dictionary in stage.get("boost_pads", []):
		_add_boost_pad(pad)
	# 穴の底の代わりに、落下線より下に暗い面を敷く
	var abyss := PlaneMesh.new()
	abyss.size = Vector2(200, 200)
	var dark := StandardMaterial3D.new()
	dark.albedo_color = ABYSS_COLOR
	_add(abyss, Transform3D(Basis.IDENTITY, Vector3(0, fall_y - 1.0, 0)), dark)


func _build_boxes() -> void:
	for mi: Variant in _box_meshes:
		if mi != null:
			(mi as MeshInstance3D).queue_free()
	_box_meshes.clear()
	for b: Dictionary in _stage.get("boxes", []):
		_box_meshes.append(_box_mesh(Data3D.vec3(b["pos"]), Data3D.vec3(b["size"])))


func _box_mesh(pos: Vector3, size: Vector3) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var top: float = pos.y + size.y * 0.5
	var color: Color = FLOOR_COLOR if top <= 0.01 else RAISED_COLOR
	return _add(mesh, Transform3D(Basis.IDENTITY, pos), _material(color, _checker))


## 試合（BattleWorld）の記録を読んで、サドンデスの予告と崩れも描く
func follow(world: Node3D) -> void:
	_world = world
	_log_read = 0


func _process(delta: float) -> void:
	if _world == null:
		return
	if _log_read > _world.log.size():
		# やり直した：床を元の形に戻す
		_log_read = 0
		_clear_warning()
		_build_boxes()
	while _log_read < _world.log.size():
		var e: Dictionary = _world.log[_log_read]
		_log_read += 1
		if e["type"] == "collapse_warn":
			_show_warning(float(e["half"]), float(e["from"]))
		elif e["type"] == "collapse":
			_clear_warning()
			_apply_collapse(e["removed"])
	_warn_t += delta
	for n: MeshInstance3D in _warn_nodes:
		(n.material_override as StandardMaterial3D).albedo_color.a = 0.25 + 0.25 * sin(_warn_t * TAU * WARN_BLINK_HZ)
	for k: int in range(_debris.size() - 1, -1, -1):
		var d: Dictionary = _debris[k]
		d["t"] = float(d["t"]) + delta
		d["v"] = (d["v"] as Vector3) + Vector3.DOWN * 9.8 * delta
		var n: MeshInstance3D = d["node"]
		n.position += (d["v"] as Vector3) * delta
		n.rotate((d["axis"] as Vector3), float(d["spin"]) * delta)
		if float(d["t"]) >= DEBRIS_SEC:
			n.queue_free()
			_debris.remove_at(k)


## 崩れる帯（範囲 half から from までの外周の輪）を赤く点滅させる
func _show_warning(half: float, from: float) -> void:
	_clear_warning()
	var w: float = from - half
	var y: float = 0.06
	for r: Rect2 in [Rect2(-from, half, from * 2.0, w), Rect2(-from, -from, from * 2.0, w),
			Rect2(-from, -half, w, half * 2.0), Rect2(half, -half, w, half * 2.0)]:
		var plane := BoxMesh.new()
		plane.size = Vector3(r.size.x, 0.02, r.size.y)
		var m := _glow(WARN_COLOR)
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_warn_nodes.append(_add(plane, Transform3D(Basis.IDENTITY, Vector3(r.position.x + r.size.x * 0.5, y,
			r.position.y + r.size.y * 0.5)), m))
	_warn_t = 0.0


func _clear_warning() -> void:
	for n: MeshInstance3D in _warn_nodes:
		n.queue_free()
	_warn_nodes.clear()


## 崩れた：床の箱の見た目をサドンデスの今の形に合わせ、崩れた所を破片にして落とす
func _apply_collapse(removed: Array) -> void:
	var boxes: Array = _world.sudden_death.boxes
	for k: int in mini(boxes.size(), _box_meshes.size()):
		var b: Dictionary = boxes[k]
		var mi: Variant = _box_meshes[k]
		if mi == null:
			continue
		if b.is_empty():
			(mi as MeshInstance3D).queue_free()
			_box_meshes[k] = null
			continue
		var node := mi as MeshInstance3D
		if not ((node.mesh as BoxMesh).size as Vector3).is_equal_approx(b["size"]):
			node.queue_free()
			_box_meshes[k] = _box_mesh(b["pos"], b["size"])
	for piece: Dictionary in removed:
		var pos: Vector3 = piece["pos"]
		var size: Vector3 = piece["size"]
		# 細長い帯を2m前後の破片に分けて、少しずつ違う速さで落とす
		var nx: int = maxi(1, int(ceil(size.x / 2.0)))
		var nz: int = maxi(1, int(ceil(size.z / 2.0)))
		for ix: int in nx:
			for iz: int in nz:
				var cell := Vector3(size.x / nx, size.y, size.z / nz)
				var c := Vector3(pos.x - size.x * 0.5 + cell.x * (ix + 0.5), pos.y, pos.z - size.z * 0.5 + cell.z * (iz + 0.5))
				var node: MeshInstance3D = _box_mesh(c, cell)
				var jitter: float = sin(c.x * 12.9898 + c.z * 78.233) * 0.5 + 0.5  # 場所で決まる0〜1（乱数は使わない）
				_debris.append({"node": node, "t": 0.0, "v": Vector3(0, -0.5 - 2.0 * jitter, 0),
					"axis": Vector3(c.z, 0, -c.x).normalized() if Vector2(c.x, c.z).length() > 0.1 else Vector3.RIGHT,
					"spin": 0.6 + 1.2 * jitter})


## 加速板：薄い板と、打ち出す向きを指す山形の矢印3つ
func _add_boost_pad(pad: Dictionary) -> void:
	var pos: Array = pad["pos"]
	var size: Array = pad["size"]
	var center := Vector3(float(pos[0]), float(pos[1]), float(pos[2]))
	var plate := BoxMesh.new()
	plate.size = Vector3(float(size[0]), 0.04, float(size[1]))
	_add(plate, Transform3D(Basis.IDENTITY, center + Vector3(0, 0.02, 0)), _glow(PAD_COLOR))
	# 板の向きの座標（+x が打ち出す向き）で矢印を並べる
	var dir_basis := Basis(Vector3.UP, -deg_to_rad(float(pad["dir_deg"])))
	var along: float = float(size[0]) if int(pad["dir_deg"]) % 180 == 0 else float(size[1])
	var across: float = float(size[1]) if int(pad["dir_deg"]) % 180 == 0 else float(size[0])
	var arm := BoxMesh.new()
	arm.size = Vector3(across * 0.45, 0.03, 0.18)
	for k: int in 3:
		var x: float = (float(k) - 1.0) * along * 0.28
		for side: float in [-1.0, 1.0]:
			# 「>」の上と下の線。先が +x を指す
			var b := dir_basis * Basis(Vector3.UP, side * deg_to_rad(35.0))
			var local := Vector3(x - across * 0.09, 0.05, side * across * 0.13)
			_add(arm, Transform3D(b, center + dir_basis * local), _glow(PAD_ARROW_COLOR))


func _glow(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = color
	return m


func _add(mesh: Mesh, xform: Transform3D, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.transform = xform
	mi.material_override = mat
	add_child(mi)
	return mi


func _material(color: Color, checker: Texture2D) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.albedo_texture = checker
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_scale = Vector3.ONE / (TILE * 2.0)
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	m.roughness = 0.9
	return m


static func _checker_texture() -> Texture2D:
	var img := Image.create(2, 2, false, Image.FORMAT_RGB8)
	img.set_pixel(0, 0, Color(1, 1, 1))
	img.set_pixel(1, 1, Color(1, 1, 1))
	img.set_pixel(1, 0, Color(0.82, 0.82, 0.82))
	img.set_pixel(0, 1, Color(0.82, 0.82, 0.82))
	return ImageTexture.create_from_image(img)
