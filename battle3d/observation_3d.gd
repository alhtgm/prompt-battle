# 3Dのバトルで操縦士に渡す戦況（docs/design-3d.md「CPU操縦」）。今のバトルの戦況（core/observation.gd）と同じ形にして、
# 今の頭脳（agent/mock_brain.gd）をそのまま使えるようにする。高さ・ひっくり返り・相手が高い所にいるかを足す。
extends RefCounted

const Observation := preload("res://core/observation.gd")

## 相手がこれより高い所にいたら「相手が高い所にいる」
const HIGHER_DIFF: float = 1.0


## world は BattleWorld、i は戦況を渡す機体の番号
static func build(world: Node3D, i: int) -> Dictionary:
	var me = world.robots[i]
	var en = world.robots[1 - i]
	var mr = world.rules[i]
	var er = world.rules[1 - i]
	var back_angle: float = deg_to_rad(float(world.data.cfg["hit"]["back_angle_deg"]))
	var p: Vector3 = me.global_position
	var e: Vector3 = en.global_position
	var ex: float = e.x - p.x
	var ez: float = e.z - p.z
	var th_me: float = _heading(me)
	var th_en: float = _heading(en)
	var rel_me: float = angle_difference(th_me, atan2(ez, ex))
	var rel_en: float = angle_difference(th_en, atan2(-ez, -ex))
	var my_h: float = p.y - me.rest_height()
	var en_h: float = e.y - en.rest_height()
	var near: float = float(world.data.cfg["driver"]["near_pit_dist"])
	return {
		"t": snappedf(world.time, 0.1),
		"time_left": snappedf(world.time_left(), 0.1),
		"me": {
			"hp": roundi(mr.hp_ratio() * 100.0),
			"pos": [snappedf(p.x, 0.1), snappedf(p.z, 0.1)],
			"height": snappedf(my_h, 0.1),
			"facing": roundi(rad_to_deg(th_me)),
			"ammo": world.weapons.ammo_total(i),
			"stunned": is_flipped(me),
			"flipped": is_flipped(me),
			"burning": false,
			"near_pit": near_pit(world, p, near),
			"intent": mr.intent,
			"skills": world.skills.observation(i),
		},
		"enemy": {
			"hp": roundi(er.hp_ratio() * 100.0),
			"dist": snappedf(sqrt(ex * ex + ez * ez), 0.1),
			"dir": Observation.direction_text(rel_me),
			"near_pit": near_pit(world, e, near),
			"behind_me": absf(rel_me) > back_angle,
			"facing_me": absf(rel_en) < PI - back_angle,
			"stunned": is_flipped(en),
			"flipped": is_flipped(en),
			"burning": false,
			"higher": en_h - my_h > HIGHER_DIFF,
		},
		"repair": null,
		"collapse": _collapse(world),
		"events": mr.notes.duplicate(),
	}


## サドンデスの様子（今のバトルの戦況と同じ形）。サドンデスのないステージでは null
## { "in": 次に崩れるまでの秒数（予告していなければ -1）, "safe_half": 今の安全な範囲の半分の幅 }
static func _collapse(world: Node3D) -> Variant:
	var sd = world.sudden_death
	if sd == null or not sd.enabled:
		return null
	return {"in": snappedf(sd.time_to_collapse(), 0.1), "safe_half": snappedf(sd.safe_half_or_size(), 0.1)}


## 穴の縁（サドンデスで崩れた縁も）から dist 以内か
static func near_pit(world: Node3D, p: Vector3, dist: float) -> bool:
	var pit: Dictionary = world.nearest_drop(p)  # 穴の縁と、サドンデスで崩れた縁
	return not pit.is_empty() and float(pit["dist"]) < dist


## ひっくり返っている・横倒しか（上の向きが60度より傾いている）
static func is_flipped(r: Node3D) -> bool:
	return r.global_transform.basis.y.normalized().dot(Vector3.UP) < 0.5


## 上から見た向き（+x から +z へ回る角度。stages3d.json の facing_deg と同じ向き）
static func _heading(r: Node3D) -> float:
	var f: Vector3 = r.global_transform.basis.x
	return atan2(f.z, f.x)
