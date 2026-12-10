# 起伏のある地面（stages3d.json の terrain）を描く：当たり判定と同じ高さ（battle3d/terrain3d.gd）の地面と、その上の草の束。
# 草は見た目だけ（当たり判定なし）。古いPCでも重くならないよう、十字に組んだ板の束を MultiMesh でまとめて描く
extends Node3D

const Terrain3D := preload("res://battle3d/terrain3d.gd")
const GRASS_SHADER := preload("res://view/shaders/grass.gdshader")

## 地面の色：低い所・高い所の草の色、土手の土の色、土の地肌の模様の1枚の大きさ（m）
const LOW_COLOR := Color(0.33, 0.5, 0.2)
const HIGH_COLOR := Color(0.47, 0.6, 0.27)
const DIRT_COLOR := Color(0.45, 0.38, 0.26)
const GROUND_TILE: float = 4.0
## 草の束：並べる間隔（m）、束の幅と高さ（m）、色のばらつき
const GRASS_STEP: float = 0.7
const GRASS_SIZE := Vector2(0.9, 0.55)
const GRASS_HEIGHT_VAR: float = 0.45
const GRASS_COLOR := Color(0.55, 0.78, 0.33)
## 草を生やさない、障害物の周りの余白（m）と、傾きの上限（度。急な土手ははげる）
const GRASS_CLEAR: float = 0.4
const GRASS_MAX_SLOPE: float = 42.0
## 外周の土手の外に、地平線まで続く草原（土手の高さの平らな面）の大きさ（m）
const OUTSIDE_SIZE: float = 3200.0

var grass: MultiMeshInstance3D


func setup(stage: Dictionary) -> void:
	var t: Dictionary = stage["terrain"]
	_build_ground(t)
	_build_outside(t)
	_build_grass(t, stage.get("props", []), float(stage["half_size"]) + float(t.get("rim", {}).get("width", 0.0)))


## 地面：1 m おきの格子に、高さと傾きで色を変えた頂点色を付け、細かいまだらの絵を重ねる
func _build_ground(t: Dictionary) -> void:
	var n: int = Terrain3D.grid_size(t)
	var half: float = float(n - 1) * 0.5
	var hs: PackedFloat32Array = Terrain3D.grid(t)
	var top: float = 0.01
	for h: float in hs:
		top = maxf(top, h)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for j: int in n:
		for i: int in n:
			var x: float = float(i) - half
			var z: float = float(j) - half
			var h: float = hs[j * n + i]
			var slope: float = Terrain3D.slope_deg(t, x, z)
			var c: Color = LOW_COLOR.lerp(HIGH_COLOR, clampf(h / top, 0.0, 1.0))
			c = c.lerp(DIRT_COLOR, 0.6 * smoothstep(30.0, 50.0, slope))
			c = c.lightened(0.06 * sin(x * 0.7 + z * 0.4))
			st.set_color(c)
			st.set_uv(Vector2(x, z) / GROUND_TILE)
			st.add_vertex(Vector3(x, h, z))
	for j: int in n - 1:
		for i: int in n - 1:
			var a: int = j * n + i
			st.add_index(a)
			st.add_index(a + 1)
			st.add_index(a + n)
			st.add_index(a + 1)
			st.add_index(a + n + 1)
			st.add_index(a + n)
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.albedo_texture = _ground_texture()
	m.roughness = 0.95
	mi.material_override = m
	add_child(mi)


## 外周の外：土手の上の高さで、地面の四角の外を囲む4枚の平らな草地（穴の暗い面が見えないように）
func _build_outside(t: Dictionary) -> void:
	var half: float = float(Terrain3D.grid_size(t) - 1) * 0.5
	var y: float = Terrain3D.height(t, half, half)
	var far: float = OUTSIDE_SIZE * 0.5
	var m := StandardMaterial3D.new()
	m.albedo_color = LOW_COLOR.darkened(0.3)  # 真上から光が当たる平らな面は明るく見えるので、少し暗くしてそろえる
	m.albedo_texture = _ground_texture()
	m.uv1_scale = Vector3(OUTSIDE_SIZE / GROUND_TILE, OUTSIDE_SIZE / GROUND_TILE, 1)
	m.roughness = 0.95
	# [中心, 大きさ]：上下（z）の帯は端から端まで、左右（x）の帯はその間
	var parts: Array = [
		[Vector3(0, y, (half + far) * 0.5), Vector2(far * 2.0, far - half)],
		[Vector3(0, y, -(half + far) * 0.5), Vector2(far * 2.0, far - half)],
		[Vector3((half + far) * 0.5, y, 0), Vector2(far - half, half * 2.0)],
		[Vector3(-(half + far) * 0.5, y, 0), Vector2(far - half, half * 2.0)],
	]
	for part: Array in parts:
		var plane := PlaneMesh.new()
		plane.size = part[1]
		var mi := MeshInstance3D.new()
		mi.mesh = plane
		mi.material_override = m
		mi.position = part[0]
		add_child(mi)


## 草の束を、格子に少しずらして並べる（乱数は使わず、位置から決まるずれ）。障害物の上と、外周の外と、急な土手には生やさない
func _build_grass(t: Dictionary, props: Array, half: float) -> void:
	var xforms: Array[Transform3D] = []
	var colors: Array[Color] = []
	var count: int = int(half * 2.0 / GRASS_STEP)
	for j: int in count:
		for i: int in count:
			var x: float = -half + (float(i) + 0.5 + 0.4 * _hash(i, j, 1.0)) * GRASS_STEP
			var z: float = -half + (float(j) + 0.5 + 0.4 * _hash(i, j, 2.0)) * GRASS_STEP
			if Terrain3D.slope_deg(t, x, z) > GRASS_MAX_SLOPE or _on_prop(props, x, z):
				continue
			var s: float = 1.0 + GRASS_HEIGHT_VAR * _hash(i, j, 3.0)
			var basis := Basis(Vector3.UP, _hash(i, j, 4.0) * PI).scaled(Vector3(1.0, s, 1.0))
			xforms.append(Transform3D(basis, Vector3(x, Terrain3D.height(t, x, z) - 0.03, z)))
			colors.append(GRASS_COLOR.lightened(0.12 * _hash(i, j, 5.0)).darkened(0.1 * absf(_hash(i, j, 6.0))))
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = _clump_mesh()
	mm.instance_count = xforms.size()
	for k: int in xforms.size():
		mm.set_instance_transform(k, xforms[k])
		mm.set_instance_color(k, colors[k])
	grass = MultiMeshInstance3D.new()
	grass.multimesh = mm
	grass.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := ShaderMaterial.new()
	mat.shader = GRASS_SHADER
	mat.set_shader_parameter("blades", _blade_texture())
	grass.material_override = mat
	add_child(grass)


func _on_prop(props: Array, x: float, z: float) -> bool:
	for p: Dictionary in props:
		var pos: Array = p["pos"]
		if Vector2(x - float(pos[0]), z - float(pos[2])).length() < float(p["radius"]) + GRASS_CLEAR:
			return true
	return false


## 草の束の形：根元を原点に、縦の板を3枚、60度ずつ回して十字に組む（UV の v が 0 で先、1 で根元）
func _clump_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var w: float = GRASS_SIZE.x * 0.5
	var h: float = GRASS_SIZE.y
	for k: int in 3:
		var a: float = float(k) * PI / 3.0
		var d := Vector3(cos(a), 0, sin(a)) * w
		var n := Vector3(-sin(a), 0, cos(a))
		var quad: Array = [[-d, Vector2(0, 1)], [d, Vector2(1, 1)], [d + Vector3.UP * h, Vector2(1, 0)], [-d + Vector3.UP * h, Vector2(0, 0)]]
		for idx: int in [0, 1, 2, 0, 2, 3]:
			st.set_normal((n + Vector3.UP * 0.8).normalized())  # 上向きに寄せて、板の向きで明るさが変わりすぎないように
			st.set_uv(quad[idx][1])
			st.add_vertex(quad[idx][0])
	return st.commit()


## 草の葉の絵：根元から先へ細くなる葉を何本も描き、ほかは透明にする
func _blade_texture() -> ImageTexture:
	var size: int = 128
	var img := Image.create(size, size, true, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for b: int in 26:
		var base_x: float = (0.06 + 0.88 * (0.5 + 0.5 * _hash(b, 7, 11.0))) * size
		var tall: float = (0.45 + 0.55 * (0.5 + 0.5 * _hash(b, 3, 12.0))) * size
		var lean: float = _hash(b, 5, 13.0) * 0.35 * size
		var wid: float = 2.2 + 1.6 * (0.5 + 0.5 * _hash(b, 9, 14.0))
		var shade: float = 0.75 + 0.25 * _hash(b, 2, 15.0)
		for y: int in int(tall):
			var u: float = float(y) / tall  # 0 が根元
			var cx: float = base_x + lean * u * u
			var half_w: float = wid * (1.0 - u)
			for x: int in range(int(cx - half_w - 1), int(cx + half_w + 2)):
				if x < 0 or x >= size:
					continue
				if absf(float(x) - cx) <= half_w + 0.5:
					var c := Color(0.55 * shade, 0.85 * shade, 0.4 * shade, 1.0).lerp(Color(0.85, 0.95, 0.55), u * 0.5)
					img.set_pixel(x, size - 1 - y, c)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


## 地面の細かいまだら（明るさの揺らぎだけ。色は頂点色）
func _ground_texture() -> ImageTexture:
	var size: int = 128
	var img := Image.create(size, size, true, Image.FORMAT_RGB8)
	for y: int in size:
		for x: int in size:
			var v: float = 0.86 + 0.08 * _hash(x, y, 21.0) + 0.06 * sin(float(x) * 0.31) * sin(float(y) * 0.23)
			img.set_pixel(x, y, Color(v, v, v))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


## 位置から決まる -1〜1 の値（乱数を使わない見た目のばらつき）
static func _hash(a: int, b: int, c: float) -> float:
	return fposmod(sin(float(a) * 12.9898 + float(b) * 78.233 + c * 37.719) * 43758.5453, 2.0) - 1.0
