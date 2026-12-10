# 3D物理の機体の、胴体と足回りによる性能の違い（data/chassis3d.json）。ノードを使わない計算だけ。
# rules.json の battle3d.robot（基本の値）に、全体の大きさ scale と、胴体・足回りの stats の倍率をかけた値を返す。
extends RefCounted

## stats に書ける倍率と、かける先（battle3d.robot の項目）。size は [長さ, 高さ, 幅] の倍率
const MULT_KEYS: Array[String] = [
	"mass", "max_hp", "max_speed", "max_accel", "turn_rate_deg", "grip", "ride_height", "ray_extra",
	"friction", "chamfer", "angular_damp", "com_height_ratio", "spring_hz",
]


## base（battle3d.robot）を、chassis（chassis3d.json の中身）の body_id と loco_id で直した値。
## どちらかが見つからなければ base のまま（蟻型）。ram_mult（体当たりで与えるダメージの倍率、ふだん 1）も入れる
static func make_cfg(base: Dictionary, chassis: Dictionary, body_id: String, loco_id: String) -> Dictionary:
	var cfg: Dictionary = base.duplicate(true)
	cfg["ram_mult"] = 1.0
	var b: Dictionary = find(chassis, "bodies", body_id)
	var l: Dictionary = find(chassis, "locos", loco_id)
	if b.is_empty() or l.is_empty():
		return cfg
	var scale: float = float(chassis.get("scale", 1.0))
	var size: Array = cfg["size"]
	var sb: Array = (b.get("stats", {}) as Dictionary).get("size", [1.0, 1.0, 1.0])
	cfg["size"] = [float(size[0]) * scale * float(sb[0]), float(size[1]) * scale * float(sb[1]),
		float(size[2]) * scale * float(sb[2])]
	# 大きくした分、重さは大きさの3乗ではなく、そのまま scale 倍（手触りを大きく変えないため）。段差の削りと車高も scale 倍
	cfg["mass"] = float(cfg["mass"]) * scale
	cfg["chamfer"] = float(cfg["chamfer"]) * scale
	cfg["ride_height"] = float(cfg["ride_height"]) * scale
	for part: Dictionary in [b, l]:
		var st: Dictionary = part.get("stats", {})
		for key: String in MULT_KEYS:
			if st.has(key):
				cfg[key] = float(cfg[key]) * float(st[key])
		if st.has("ram_mult"):
			cfg["ram_mult"] = float(cfg["ram_mult"]) * float(st["ram_mult"])
	return cfg


## chassis の list（bodies か locos）から id の項目を探す。なければ空
static func find(chassis: Dictionary, list: String, id: String) -> Dictionary:
	for e: Variant in chassis.get(list, []):
		if e is Dictionary and str((e as Dictionary).get("id", "")) == id:
			return e
	return {}


## 中身を確かめる。問題を文字列で返す（なければ空）
static func validate(chassis: Dictionary) -> PackedStringArray:
	var errs := PackedStringArray()
	if float(chassis.get("scale", 1.0)) <= 0.0:
		errs.append("chassis3d.json：scale は 0 より大きくする")
	for list: String in ["bodies", "locos"]:
		var a: Variant = chassis.get(list)
		if not (a is Array) or (a as Array).is_empty():
			errs.append("chassis3d.json：%s を1つ以上書く" % list)
			continue
		for e: Variant in a:
			if not (e is Dictionary) or str((e as Dictionary).get("id", "")).is_empty():
				errs.append("chassis3d.json：%s の項目に id を書く" % list)
				continue
			var st: Variant = (e as Dictionary).get("stats", {})
			if not (st is Dictionary):
				errs.append("chassis3d.json：%s の stats は { } で書く" % e["id"])
				continue
			for key: String in st:
				if key == "size":
					var s: Variant = st[key]
					if not (s is Array) or (s as Array).size() != 3:
						errs.append("chassis3d.json：%s の size は数3つ" % e["id"])
					else:
						for v: Variant in s:
							if not (v is float or v is int) or float(v) <= 0.0:
								errs.append("chassis3d.json：%s の size は 0 より大きい数" % e["id"])
				elif not MULT_KEYS.has(key) and key != "ram_mult":
					errs.append("chassis3d.json：%s の stats に知らない項目 %s" % [e["id"], key])
				elif not (st[key] is float or st[key] is int) or float(st[key]) <= 0.0:
					errs.append("chassis3d.json：%s の %s は 0 より大きい数" % [e["id"], key])
	return errs
