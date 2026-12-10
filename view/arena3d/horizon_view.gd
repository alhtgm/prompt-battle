# 3Dのアリーナの外側の見た目：地平線まで続く荒野（砂地・錆びた鉄板・岩・遠くの台地）と、マップを区切る光の障壁。
# 草原のステージ（stages3d.json の horizon が meadow）は、障壁だけを作る（外の草地は view/arena3d/terrain3d_view.gd が地平線まで伸ばす）。
# 障壁は青白く光る半透明の膜で、六角形の模様が流れ、機体が近づくとそこが濃く光る。当たり判定は battle3d/stage_builder.gd の
# build_barrier が作る（ここは描くだけ）。空と霞（霧）は configure_environment で試走場の環境に設定する。乱数は core/rng.gd を決まった種で使う。
extends Node3D

const StageBuilder := preload("res://battle3d/stage_builder.gd")
const Rng := preload("res://core/rng.gd")

## 荒野の地面の高さ（アリーナの床 0 より少し下にして、アリーナが一段高く見えるように）
const GROUND_Y: float = -1.2
## 荒野の地面が続く距離（m。中心から）
const GROUND_FAR: float = 1600.0
## 空と霞の色
const SKY_TOP := Color(0.30, 0.40, 0.53)
const SKY_HORIZON := Color(0.80, 0.68, 0.53)
const SKY_GROUND := Color(0.36, 0.29, 0.22)
const HAZE_COLOR := Color(0.74, 0.63, 0.50)
const FOG_DENSITY: float = 0.0035
## 草原の空と霞の色
const MEADOW_SKY_TOP := Color(0.26, 0.45, 0.78)
const MEADOW_SKY_HORIZON := Color(0.72, 0.82, 0.9)
const MEADOW_SKY_GROUND := Color(0.3, 0.38, 0.22)
const MEADOW_HAZE := Color(0.7, 0.79, 0.86)
const MEADOW_FOG_DENSITY: float = 0.0022
## 荒野の色：砂、暗い砂、錆
const SAND := Color(0.56, 0.45, 0.33)
const SAND_DARK := Color(0.36, 0.29, 0.22)
const RUST := Color(0.38, 0.2, 0.11)
const ROCK := Color(0.42, 0.36, 0.3)
const STEEL := Color(0.3, 0.29, 0.28)
## 崖（障壁の外の、地面の縁から下の面）の色
const CLIFF := Color(0.16, 0.13, 0.11)
## 障壁の色と明るさ、六角形の大きさ（m）、機体が近づいて光る範囲（m）
const BARRIER_COLOR := Color(0.25, 0.62, 1.0)
const BARRIER_ENERGY: float = 1.0
const HEX_SIZE: float = 0.9
const NEAR_RADIUS: float = 4.5
## 散らす物の数と、置く範囲（中心からの距離 m）
const ROCKS: int = 260
const PLATES: int = 140
const GIRDERS: int = 50
const MESAS: int = 26
const SCATTER_NEAR: float = 24.0
const SCATTER_FAR: float = 420.0
const MESA_NEAR: float = 520.0
const MESA_FAR: float = 1150.0
## 散らす物の置き方を決める乱数の種（いつも同じ景色にする）
const SCATTER_SEED: int = 20261210
## 機体の位置を障壁に渡す数（シェーダーの配列の長さと同じ）
const MAX_ROBOTS: int = 4

const BARRIER_SHADER := """
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

uniform vec3 color : source_color = vec3(0.35, 0.78, 1.0);
uniform float energy = 1.0;
uniform float hex_size = 0.9;
uniform float base_y = 0.0;
uniform float top_y = 14.0;
uniform float bottom_y = -9.0;
uniform float near_radius = 4.5;
uniform vec4 robots[4];

varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

// 六角形の格子：x は縁までの近さ（縁で 0.5）、yz はマスの番号
vec3 hex(vec2 p) {
	const vec2 s = vec2(1.0, 1.7320508);
	vec4 hc = floor(vec4(p, p - vec2(0.5, 1.0)) / s.xyxy) + 0.5;
	vec4 h = vec4(p - hc.xy * s, p - (hc.zw + 0.5) * s);
	bool first = dot(h.xy, h.xy) < dot(h.zw, h.zw);
	vec2 g = first ? h.xy : h.zw;
	vec2 id = first ? hc.xy : hc.zw + 0.5;
	vec2 a = abs(g);
	return vec3(max(dot(a, s * 0.5), a.x), id);
}

void fragment() {
	// 壁に沿った向き（x か z の変わる方）と高さで模様を描く
	vec2 p = vec2(wpos.x + wpos.z, wpos.y) / hex_size;
	vec3 h = hex(p);
	float line = smoothstep(0.40, 0.5, h.x);
	float cell = hash(h.yz);
	// マスごとにゆっくり明滅し、ときどき強く光る
	float flick = 0.5 + 0.5 * sin(TIME * (0.6 + cell * 1.4) + cell * 6.28);
	float spark = step(0.985, fract(cell * 7.3 + TIME * 0.07)) * 0.8;
	// 下から上へ流れる光の帯
	float band = pow(0.5 + 0.5 * sin(wpos.y * 0.9 - TIME * 1.6 + (wpos.x - wpos.z) * 0.05), 10.0);
	// 上へ行くほど薄く、床の高さの所で一番明るい（床と接する光の線）
	float up = 1.0 - smoothstep(top_y - 7.0, top_y, wpos.y);
	float down = smoothstep(bottom_y, base_y, wpos.y);
	float floor_line = exp(-abs(wpos.y - base_y) * 2.5) * 0.6;
	// 機体が近いほど濃く光る
	float near = 0.0;
	for (int i = 0; i < 4; i++) {
		if (robots[i].w > 0.5) {
			float d = distance(wpos, robots[i].xyz);
			near += exp(-(d * d) / (near_radius * near_radius));
		}
	}
	near = min(near, 1.5);
	float lum = 0.012 + line * (0.12 + 0.16 * flick) + band * 0.07 + spark * line;
	lum = lum * up * down + floor_line;
	lum += near * (0.25 + line * 2.2);
	// 見る向きが壁に沿うほど（かすめて見るほど）明るい
	float rim = 1.0 - abs(dot(normalize(NORMAL), normalize(VIEW)));
	lum *= 0.7 + rim * 0.6;
	ALBEDO = color * energy * lum;
}
"""

const GROUND_SHADER := """
shader_type spatial;
render_mode cull_disabled;

uniform vec3 sand : source_color;
uniform vec3 sand_dark : source_color;
uniform vec3 rust : source_color;

varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int k = 0; k < 4; k++) {
		v += a * noise(p);
		p *= 2.03;
		a *= 0.5;
	}
	return v;
}

void fragment() {
	vec2 p = wpos.xz;
	// 砂の濃淡（大きなまだらと細かい粒）
	float big = fbm(p * 0.02);
	float fine = noise(p * 1.7);
	vec3 c = mix(sand_dark, sand, smoothstep(0.3, 0.75, big));
	c *= 0.9 + 0.2 * fine;
	// 風紋：細い筋
	c *= 0.94 + 0.06 * sin(p.x * 0.9 + p.y * 0.35 + fbm(p * 0.1) * 6.0);
	// 錆びた鉄板：6m のます目の一部に、錆の板が砂から出ている
	vec2 cell = floor(p / 6.0);
	vec2 f = fract(p / 6.0);
	float has = step(0.72, hash(cell)) * step(0.06, f.x) * step(f.x, 0.94) * step(0.06, f.y) * step(f.y, 0.94);
	float buried = smoothstep(0.35, 0.65, fbm(p * 0.3 + cell));
	float plate = has * buried;
	vec3 rc = rust * (0.7 + 0.5 * noise(p * 3.0));
	c = mix(c, rc, plate);
	// ひび割れ
	float crack = smoothstep(0.03, 0.0, abs(noise(p * 0.25) - 0.5)) * (1.0 - plate);
	c *= 1.0 - crack * 0.35;
	ALBEDO = c;
	ROUGHNESS = mix(0.95, 0.6, plate);
	METALLIC = plate * 0.3;
}
"""

var _barrier_mat: ShaderMaterial
var _world: Node3D
var _robots := PackedVector4Array()


## stage：stages3d.json のステージ。cfg：rules.json の battle3d（barrier と fall_y を読む）
func setup(stage: Dictionary, cfg: Dictionary) -> void:
	var barrier: Dictionary = cfg["barrier"]
	var fall_y: float = float(cfg["fall_y"])
	var inner: float = StageBuilder.barrier_half(stage, barrier)
	var outer: float = inner + float(barrier["thickness"])
	var bottom: float = fall_y - float(barrier["depth"])
	var base: float = StageBuilder.barrier_base(stage, inner)
	_robots.resize(MAX_ROBOTS)
	_build_barrier(inner + float(barrier["thickness"]) * 0.5, base, base + float(barrier["height"]), bottom)
	if theme(stage) == "wasteland":
		_build_ground(outer, bottom)
		_scatter(outer)


## ステージの外の景色（stages3d.json の horizon。省略で wasteland）
static func theme(stage: Dictionary) -> String:
	return str(stage.get("horizon", "wasteland"))


## 機体の位置を読んで、近くの障壁を光らせる（状態は書き換えない）
func follow(world: Node3D) -> void:
	_world = world


## 試走場の環境に、空と霞（遠くほどかすむ霧）を設定する。horizon：ステージの外の景色（theme の値）
static func configure_environment(env: Environment, horizon: String = "wasteland") -> void:
	var meadow: bool = horizon == "meadow"
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = MEADOW_SKY_TOP if meadow else SKY_TOP
	sky_mat.sky_horizon_color = MEADOW_SKY_HORIZON if meadow else SKY_HORIZON
	sky_mat.ground_horizon_color = MEADOW_SKY_HORIZON if meadow else SKY_HORIZON
	sky_mat.ground_bottom_color = MEADOW_SKY_GROUND if meadow else SKY_GROUND
	sky_mat.sky_curve = 0.12
	sky_mat.sun_angle_max = 20.0
	var sky := Sky.new()
	sky.sky_material = sky_mat
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.fog_enabled = true
	env.fog_light_color = MEADOW_HAZE if meadow else HAZE_COLOR
	env.fog_density = MEADOW_FOG_DENSITY if meadow else FOG_DENSITY
	env.fog_sky_affect = 0.35


func _process(_delta: float) -> void:
	if _barrier_mat == null:
		return
	for k: int in MAX_ROBOTS:
		_robots[k] = Vector4(0, 0, 0, 0)
	if _world != null:
		var robots: Array = _world.robots
		for k: int in mini(robots.size(), MAX_ROBOTS):
			var r: Node3D = robots[k]
			if is_instance_valid(r):
				var p: Vector3 = r.global_position
				_robots[k] = Vector4(p.x, p.y, p.z, 1.0)
	_barrier_mat.set_shader_parameter("robots", _robots)


# ---- 荒野の地面と崖 ----

## 障壁の外から地平線まで、真ん中が四角く空いた地面（4枚）と、地面の縁から下へ落ちる崖
func _build_ground(hole: float, bottom: float) -> void:
	var sh := Shader.new()
	sh.code = GROUND_SHADER
	var mat := ShaderMaterial.new()
	mat.shader = sh
	mat.set_shader_parameter("sand", SAND)
	mat.set_shader_parameter("sand_dark", SAND_DARK)
	mat.set_shader_parameter("rust", RUST)
	var w: float = GROUND_FAR - hole
	for k: int in 4:
		var q := PlaneMesh.new()
		var c: float = hole + w * 0.5
		var pos: Vector3
		if k < 2:
			q.size = Vector2(w, GROUND_FAR * 2.0)
			pos = Vector3(c if k == 0 else -c, GROUND_Y, 0)
		else:
			q.size = Vector2(hole * 2.0, w)
			pos = Vector3(0, GROUND_Y, c if k == 2 else -c)
		_mesh(q, Transform3D(Basis.IDENTITY, pos), mat, "Ground%d" % k)
	var cliff := StandardMaterial3D.new()
	cliff.albedo_color = CLIFF
	cliff.roughness = 1.0
	var depth: float = GROUND_Y - bottom
	for k: int in 4:
		var b := BoxMesh.new()
		var pos: Vector3
		var t: float = 0.6
		if k < 2:
			b.size = Vector3(t, depth, (hole + t) * 2.0)
			pos = Vector3((hole + t * 0.5) * (1.0 if k == 0 else -1.0), GROUND_Y - depth * 0.5, 0)
		else:
			b.size = Vector3((hole + t) * 2.0, depth, t)
			pos = Vector3(0, GROUND_Y - depth * 0.5, (hole + t * 0.5) * (1.0 if k == 2 else -1.0))
		_mesh(b, Transform3D(Basis.IDENTITY, pos), cliff, "Cliff%d" % k)


# ---- 光の障壁 ----

## 4枚の光る膜（当たり判定の壁の真ん中の面）
func _build_barrier(mid: float, base: float, top: float, bottom: float) -> void:
	var sh := Shader.new()
	sh.code = BARRIER_SHADER
	_barrier_mat = ShaderMaterial.new()
	_barrier_mat.shader = sh
	_barrier_mat.set_shader_parameter("color", Color(BARRIER_COLOR.r, BARRIER_COLOR.g, BARRIER_COLOR.b))
	_barrier_mat.set_shader_parameter("energy", BARRIER_ENERGY)
	_barrier_mat.set_shader_parameter("hex_size", HEX_SIZE)
	_barrier_mat.set_shader_parameter("base_y", base)
	_barrier_mat.set_shader_parameter("top_y", top)
	_barrier_mat.set_shader_parameter("bottom_y", bottom)
	_barrier_mat.set_shader_parameter("near_radius", NEAR_RADIUS)
	_barrier_mat.set_shader_parameter("robots", _robots)
	var h: float = top - bottom
	for k: int in 4:
		var q := QuadMesh.new()
		q.size = Vector2(mid * 2.0, h)
		# QuadMesh は -z 向きの面。壁ごとに向きを回して置く
		var yaw: float = [PI * 0.5, -PI * 0.5, 0.0, PI][k]
		var pos: Vector3 = [Vector3(mid, 0, 0), Vector3(-mid, 0, 0), Vector3(0, 0, mid), Vector3(0, 0, -mid)][k]
		pos.y = (top + bottom) * 0.5
		var mi := _mesh(q, Transform3D(Basis(Vector3.UP, yaw), pos), _barrier_mat, "BarrierWall%d" % k)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


# ---- 荒野に散らす物 ----

## 岩・錆びた鉄板・折れた鉄骨・遠くの台地を、決まった種の乱数で散らす（いつも同じ景色）
func _scatter(hole: float) -> void:
	var rng := Rng.new(SCATTER_SEED)
	var near: float = maxf(SCATTER_NEAR, hole + 3.0)
	# 岩：低い多面体を押しつぶして半分埋める
	var rock := SphereMesh.new()
	rock.radial_segments = 7
	rock.rings = 4
	var rocks := _multi(rock, _lit(ROCK, 0.95, 0.0), ROCKS, "Rocks")
	for k: int in ROCKS:
		var p: Vector3 = _ring_point(rng, near, SCATTER_FAR)
		var s: float = lerpf(0.6, 4.5, pow(rng.randf(), 2.0)) * (1.0 + p.length() / SCATTER_FAR * 2.0)
		var basis := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s * rng.randf_range(0.8, 1.6), s * rng.randf_range(0.4, 0.9), s))
		rocks.multimesh.set_instance_transform(k, Transform3D(basis, Vector3(p.x, GROUND_Y + s * 0.1, p.z)))
	# 錆びた鉄板：斜めに砂から突き出る
	var plate := BoxMesh.new()
	plate.size = Vector3(1, 0.06, 1)
	var plates := _multi(plate, _lit(RUST, 0.75, 0.35), PLATES, "Plates")
	for k: int in PLATES:
		var p: Vector3 = _ring_point(rng, near, SCATTER_FAR * 0.7)
		var tilt: float = deg_to_rad(rng.randf_range(5.0, 55.0))
		var basis := Basis(Vector3.UP, rng.randf() * TAU) * Basis(Vector3.RIGHT, tilt)
		basis = basis.scaled(Vector3(rng.randf_range(2.0, 6.0), 1.0, rng.randf_range(1.5, 4.0)))
		plates.multimesh.set_instance_transform(k, Transform3D(basis, Vector3(p.x, GROUND_Y + 0.2, p.z)))
	# 折れた鉄骨：傾いた細長い柱
	var girder := BoxMesh.new()
	girder.size = Vector3(0.5, 1, 0.5)
	var girders := _multi(girder, _lit(STEEL, 0.6, 0.5), GIRDERS, "Girders")
	for k: int in GIRDERS:
		var p: Vector3 = _ring_point(rng, near + 6.0, SCATTER_FAR)
		var h: float = rng.randf_range(4.0, 16.0)
		var basis := Basis(Vector3.UP, rng.randf() * TAU) * Basis(Vector3.RIGHT, deg_to_rad(rng.randf_range(-35.0, 35.0)))
		basis = basis.scaled(Vector3(1, h, 1))
		girders.multimesh.set_instance_transform(k, Transform3D(basis, Vector3(p.x, GROUND_Y + h * 0.4, p.z)))
	# 遠くの台地：霞の中に並ぶ大きな平たい山
	var mesa := CylinderMesh.new()
	mesa.radial_segments = 9
	mesa.rings = 1
	mesa.top_radius = 0.7
	mesa.bottom_radius = 1.0
	mesa.height = 1.0
	var mesas := _multi(mesa, _lit(SAND_DARK, 1.0, 0.0), MESAS, "Mesas")
	for k: int in MESAS:
		var a: float = (float(k) + rng.randf_range(-0.35, 0.35)) / float(MESAS) * TAU
		var d: float = rng.randf_range(MESA_NEAR, MESA_FAR)
		var r: float = rng.randf_range(50.0, 150.0)
		var h: float = rng.randf_range(25.0, 90.0)
		var basis := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(r * rng.randf_range(0.7, 1.3), h, r))
		mesas.multimesh.set_instance_transform(k, Transform3D(basis, Vector3(cos(a) * d, GROUND_Y + h * 0.5, sin(a) * d)))


## 中心から near〜far の点で、上から見て障壁の正方形（半分の大きさ near）の外にあるもの（一様に近い散らばり）
func _ring_point(rng: Rng, near: float, far: float) -> Vector3:
	while true:
		var a: float = rng.randf() * TAU
		var d: float = sqrt(lerpf(near * near, far * far, rng.randf()))
		var p := Vector3(cos(a) * d, 0, sin(a) * d)
		if maxf(absf(p.x), absf(p.z)) >= near:
			return p
	return Vector3.ZERO


# ---- 部品 ----

func _mesh(mesh: Mesh, xform: Transform3D, mat: Material, node_name: String) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = mesh
	mi.material_override = mat
	mi.transform = xform
	add_child(mi)
	return mi


func _multi(mesh: Mesh, mat: Material, count: int, node_name: String) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = count
	var mmi := MultiMeshInstance3D.new()
	mmi.name = node_name
	mmi.multimesh = mm
	mmi.material_override = mat
	add_child(mmi)
	return mmi


static func _lit(color: Color, roughness: float, metallic: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = roughness
	m.metallic = metallic
	return m

