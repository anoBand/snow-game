class_name Interact
extends RefCounted
## 상호작용 판정(순수 계산). NPC는 세로로 선 원기둥으로 본다.


## 시선 광선이 NPC(바닥 base, 반지름 radius, 키 height)를 맞히면 거리, 아니면 -1.
static func ray_hits_npc(origin: Vector3, dir: Vector3, base: Vector3, radius: float, height: float, max_dist: float) -> float:
	var d2 := Vector2(dir.x, dir.z)
	var len2 := d2.length_squared()
	if len2 < 1e-6:
		return -1.0
	var rel := Vector2(base.x - origin.x, base.z - origin.z)
	var t := rel.dot(d2) / len2
	if t < 0.0 or t > max_dist:
		return -1.0
	var p := origin + dir * t
	if Vector2(p.x - base.x, p.z - base.z).length() > radius:
		return -1.0
	if p.y < base.y or p.y > base.y + height:
		return -1.0
	return t
