class_name WorldBuilder
extends RefCounted
## 단색 로우폴리 세계를 코드로 만든다. (에디터 없이도 고칠 수 있게)
## 공통(도로, 적재 구역, 벽, 말뚝, 바깥 눈, 배경) + 구역 종류별 건물(_deco_*).

const FONT_PATH := "res://assets/fonts/ui_font.tres"

const C_SNOW := Color("e9eef4")
const C_DUMP_GROUND := Color("5b5850")
const C_LINE := Color("d9b43c")
const C_WHITE_LINE := Color("eeeeea")
const C_WALL := Color("d6cbb0")
const C_WALL_2 := Color("c9c3b2")
const C_ROOF := Color("4f6b47")
const C_ROOF_2 := Color("7a4a3a")
const C_WINDOW := Color("2f3f52")
const C_DOOR := Color("6b4f3a")
const C_POLE := Color("e8762c")
const C_POLE_TIP := Color("f2f2f2")
const C_FENCE := Color("3f5238")
const C_TREE := Color("355c45")
const C_TRUNK := Color("5a4334")
const C_MOUNTAIN := Color("8f9cab")
const C_BARRIER_A := Color("e8762c")
const C_BARRIER_B := Color("f2f2f2")
const C_UNIFORM := Color("5d6b4a")
const C_UNIFORM_DARK := Color("434d36")
const C_SKIN := Color("deb592")
const C_BOOT := Color("2a2a2a")
const C_CRATE := Color("6e6a45")
const C_CRATE_EDGE := Color("55522f")
const C_METAL := Color("8a9299")
const C_METAL_DARK := Color("596068")
const C_GLASS := Color("6f8fa8")
const C_RED := Color("b8402f")
const C_GUARDRAIL := Color("b9bec4")

static var _mats: Dictionary = {}


# ---------- 부품 ----------

static func mat(c: Color, unshaded: bool = false) -> StandardMaterial3D:
	var key := c.to_html() + ("u" if unshaded else "")
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 1.0
	m.metallic_specular = 0.0
	if unshaded:
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mats[key] = m
	return m


static func box(parent: Node, size: Vector3, pos: Vector3, color: Color, collide: bool = false) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat(color)
	mi.position = pos
	parent.add_child(mi)
	if collide:
		wall(parent, size, pos)
	return mi


## 보이지 않는 충돌 상자.
static func wall(parent: Node, size: Vector3, pos: Vector3) -> void:
	var sb := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = size
	cs.shape = sh
	sb.add_child(cs)
	sb.position = pos
	parent.add_child(sb)


static func cylinder(parent: Node, top_r: float, bottom_r: float, h: float, pos: Vector3, color: Color, segments: int = 8) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = top_r
	cm.bottom_radius = bottom_r
	cm.height = h
	cm.radial_segments = segments
	cm.rings = 1
	mi.mesh = cm
	mi.material_override = mat(color)
	mi.position = pos
	parent.add_child(mi)
	return mi


static func label(parent: Node, text: String, pos: Vector3, size: int = 48, color: Color = Color.WHITE) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font = load(FONT_PATH)
	l.font_size = size
	l.outline_size = 12
	l.modulate = color
	l.outline_modulate = Color(0, 0, 0, 0.75)
	l.pixel_size = 0.006
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.position = pos
	parent.add_child(l)
	return l


static func tree(parent: Node, pos: Vector3, s: float) -> void:
	cylinder(parent, 0.12 * s, 0.15 * s, 0.8 * s, pos + Vector3(0, 0.4 * s, 0), C_TRUNK, 6)
	cylinder(parent, 0.0, 1.1 * s, 1.6 * s, pos + Vector3(0, 1.4 * s, 0), C_TREE, 6)
	cylinder(parent, 0.0, 0.8 * s, 1.3 * s, pos + Vector3(0, 2.3 * s, 0), C_TREE, 6)
	cylinder(parent, 0.0, 0.42 * s, 0.6 * s, pos + Vector3(0, 2.8 * s, 0), C_SNOW, 6)


## 창문 줄이 있는 단순한 건물. front_z_dir: 앞면이 +z(1)인지 -z(-1)인지, 또는 x면(axis="x").
static func building(parent: Node, center: Vector3, size: Vector3, wall_c: Color, roof_c: Color, front: String) -> void:
	box(parent, size, center + Vector3(0, size.y * 0.5, 0), wall_c, true)
	box(parent, Vector3(size.x + 0.5, 0.3, size.z + 0.5), center + Vector3(0, size.y + 0.15, 0), roof_c)
	box(parent, Vector3(size.x + 0.4, 0.1, size.z + 0.4), center + Vector3(0, size.y + 0.35, 0), C_SNOW)
	var floors := maxi(1, int(size.y / 3.0))
	for f in range(floors):
		var y := 1.6 + f * 3.0
		if front == "z+" or front == "z-":
			var s := 1.0 if front == "z+" else -1.0
			var x := center.x - size.x * 0.5 + 1.4
			while x < center.x + size.x * 0.5 - 1.0:
				box(parent, Vector3(1.2, 1.0, 0.06), Vector3(x, y, center.z + s * (size.z * 0.5 + 0.03)), C_WINDOW)
				x += 2.6
		else:
			var s := 1.0 if front == "x+" else -1.0
			var z := center.z - size.z * 0.5 + 1.4
			while z < center.z + size.z * 0.5 - 1.0:
				box(parent, Vector3(0.06, 1.0, 1.2), Vector3(center.x + s * (size.x * 0.5 + 0.03), y, z), C_WINDOW)
				z += 2.6


## 보급관 같은 NPC(단색 로우폴리 병사). 앞(-z)이 얼굴 쪽. 반환한 노드를 돌려서 플레이어를 보게 한다.
static func npc(parent: Node3D, pos: Vector3) -> Node3D:
	var n := Node3D.new()
	n.position = pos
	parent.add_child(n)
	for side in [-1.0, 1.0]:
		box(n, Vector3(0.17, 0.78, 0.19), Vector3(0.1 * side, 0.45, 0), C_UNIFORM_DARK)
		box(n, Vector3(0.19, 0.12, 0.27), Vector3(0.1 * side, 0.06, -0.03), C_BOOT)
		box(n, Vector3(0.13, 0.58, 0.15), Vector3(0.31 * side, 1.1, 0), C_UNIFORM)
		box(n, Vector3(0.11, 0.1, 0.11), Vector3(0.31 * side, 0.76, 0), C_SKIN)
	box(n, Vector3(0.48, 0.62, 0.27), Vector3(0, 1.12, 0), C_UNIFORM)
	box(n, Vector3(0.5, 0.06, 0.29), Vector3(0, 0.84, 0), C_BOOT)
	box(n, Vector3(0.26, 0.28, 0.26), Vector3(0, 1.58, 0), C_SKIN)
	box(n, Vector3(0.05, 0.04, 0.02), Vector3(-0.06, 1.6, -0.13), C_BOOT)
	box(n, Vector3(0.05, 0.04, 0.02), Vector3(0.06, 1.6, -0.13), C_BOOT)
	box(n, Vector3(0.29, 0.13, 0.29), Vector3(0, 1.77, 0), C_UNIFORM_DARK)
	box(n, Vector3(0.27, 0.03, 0.12), Vector3(0, 1.72, -0.19), C_UNIFORM_DARK)
	wall(parent, Vector3(0.6, 1.9, 0.6), pos + Vector3(0, 0.95, 0))
	return n


## 보급 상자 더미(NPC 옆 장식).
static func crates(parent: Node3D, pos: Vector3) -> void:
	for c in [Vector3(0.0, 0.22, 0.0), Vector3(0.5, 0.22, -0.05), Vector3(0.2, 0.62, -0.02)]:
		box(parent, Vector3(0.48, 0.42, 0.42), pos + c, C_CRATE)
		box(parent, Vector3(0.5, 0.05, 0.44), pos + c + Vector3(0, 0.12, 0), C_CRATE_EDGE)


static func rects(zone: Dictionary) -> Dictionary:
	var r: Array = zone.road
	var w: Array = zone.get("walk", r)
	var dw: float = float(zone.get("dump_width", 0.0))
	var sides: Array = zone.get("dump_sides", [])
	var g := [
		float(r[0]) - (dw if sides.has("x-") else 0.0), float(r[1]) + (dw if sides.has("x+") else 0.0),
		float(r[2]) - (dw if sides.has("z-") else 0.0), float(r[3]) + (dw if sides.has("z+") else 0.0)]
	return {"road": [float(r[0]), float(r[1]), float(r[2]), float(r[3])],
		"walk": [float(w[0]), float(w[1]), float(w[2]), float(w[3])], "grid": g, "sides": sides, "dw": dw}


# ---------- 구역 만들기 ----------

## 반환: {"npcs": [{node, base, name}]}
static func build(root: Node3D, zone: Dictionary) -> Dictionary:
	var R := rects(zone)
	var road: Array = R.road
	var walk: Array = R.walk
	var g: Array = R.grid
	var sides: Array = R.sides
	var road_c := Color(str(zone.get("road_color", "3b3f45")))

	# 바닥 충돌(넓게)
	wall(root, Vector3(800, 1, 800), Vector3(0, -0.5, 0))

	# 도로 바닥 + 적재 구역 바닥
	_slab(root, road, -0.01, 0.02, road_c)
	for s in sides:
		_slab(root, _side_rect(road, g, s), -0.01, 0.02, C_DUMP_GROUND)
	# 걷는 곳 중 격자 밖(건물 앞 보도 등)
	_slab(root, walk, -0.03, 0.02, road_c.darkened(0.15))

	# 격자 밖은 이미 쌓인 눈(움직이지 않는 판)
	var far := 300.0
	_slab(root, [g[0] - far, g[1] + far, g[2] - far, g[2]], 0.06, 0.12, C_SNOW, walk)
	_slab(root, [g[0] - far, g[1] + far, g[3], g[3] + far], 0.06, 0.12, C_SNOW, walk)
	_slab(root, [g[0] - far, g[0], g[2], g[3]], 0.06, 0.12, C_SNOW, walk)
	_slab(root, [g[1], g[1] + far, g[2], g[3]], 0.06, 0.12, C_SNOW, walk)

	# 걷는 곳 둘레 벽(보이지 않음)
	var wx: float = walk[1] - walk[0]
	var wz: float = walk[3] - walk[2]
	var cx: float = (walk[0] + walk[1]) * 0.5
	var cz: float = (walk[2] + walk[3]) * 0.5
	wall(root, Vector3(0.2, 4.0, wz + 1.0), Vector3(walk[0] - 0.1, 2.0, cz))
	wall(root, Vector3(0.2, 4.0, wz + 1.0), Vector3(walk[1] + 0.1, 2.0, cz))
	wall(root, Vector3(wx + 1.0, 4.0, 0.2), Vector3(cx, 2.0, walk[2] - 0.1))
	wall(root, Vector3(wx + 1.0, 4.0, 0.2), Vector3(cx, 2.0, walk[3] + 0.1))

	# 적재 구역 경계: 주황 말뚝 + 줄
	for s in sides:
		_pole_line(root, road, walk, s)
	# 적재 구역이 아닌 쪽 둘레: 울타리(건물 쪽 빼고)
	for e in ["x-", "x+", "z-", "z+"]:
		if sides.has(e) or e == str(zone.get("building_side", "")):
			continue
		_fence_edge(root, walk, g, e)

	var npc_info := {}
	match str(zone.get("type", "barracks")):
		"barracks":
			_deco_barracks(root, road, walk, g)
		"parade":
			_deco_parade(root, road, walk, g)
		"entry":
			_deco_entry(root, road, walk, g)
		"runway":
			_deco_runway(root, road, walk, g)
		"highway":
			_deco_highway(root, road, walk, g)
		"base":
			_deco_base(root, road, walk, g)

	_background(root, g, str(zone.get("type", "")))

	# 보급관(상점): 도로 가운데 쪽을 본다
	var npcs := []
	if zone.has("shop_npc"):
		var sn: Dictionary = zone.shop_npc
		var base := Vector3(float(sn.x), 0.0, float(sn.z))
		var node := npc(root, base)
		var to := Vector3((road[0] + road[1]) * 0.5, 0, (road[2] + road[3]) * 0.5) - base
		node.rotation.y = atan2(-to.x, -to.z)
		var side := node.basis.x.normalized()
		crates(root, base + side * 0.9 + Vector3(0, 0, 0))
		npcs.append({"node": node, "base": base, "name": str(sn.name)})
	return {"npcs": npcs}


## 직사각형 [x0,x1,z0,z1] 판. hole이 있으면 그 직사각형과 겹치는 부분은 건너뛴다(대략: 겹치면 잘라 냄).
static func _slab(root: Node, r: Array, y: float, h: float, c: Color, hole: Array = []) -> void:
	var x0: float = r[0]
	var x1: float = r[1]
	var z0: float = r[2]
	var z1: float = r[3]
	if not hole.is_empty():
		# 바깥 눈 판이 보도(걷는 곳)와 겹치면 그 부분을 비운다(4조각으로 나눔)
		var hx0: float = hole[0]
		var hx1: float = hole[1]
		var hz0: float = hole[2]
		var hz1: float = hole[3]
		if hx1 > x0 and hx0 < x1 and hz1 > z0 and hz0 < z1:
			_slab(root, [x0, x1, z0, maxf(z0, hz0)], y, h, c)
			_slab(root, [x0, x1, minf(z1, hz1), z1], y, h, c)
			_slab(root, [x0, maxf(x0, hx0), maxf(z0, hz0), minf(z1, hz1)], y, h, c)
			_slab(root, [minf(x1, hx1), x1, maxf(z0, hz0), minf(z1, hz1)], y, h, c)
			return
	if x1 - x0 < 0.01 or z1 - z0 < 0.01:
		return
	box(root, Vector3(x1 - x0, h, z1 - z0), Vector3((x0 + x1) * 0.5, y, (z0 + z1) * 0.5), c)


static func _side_rect(road: Array, g: Array, s: String) -> Array:
	match s:
		"x-":
			return [g[0], road[0], road[2], road[3]]
		"x+":
			return [road[1], g[1], road[2], road[3]]
		"z-":
			return [g[0], g[1], g[2], road[2]]
		_:
			return [g[0], g[1], road[3], g[3]]


## 도로와 적재 구역 경계에 말뚝 줄.
static func _pole_line(root: Node, road: Array, walk: Array, s: String) -> void:
	var along_x := s == "z-" or s == "z+"
	var fixed: float = 0.0
	match s:
		"x-":
			fixed = road[0]
		"x+":
			fixed = road[1]
		"z-":
			fixed = road[2]
		"z+":
			fixed = road[3]
	var a0: float = walk[0] if along_x else walk[2]
	var a1: float = walk[1] if along_x else walk[3]
	var length := a1 - a0
	var step := clampf(length / 16.0, 1.25, 4.0)
	var a := a0 + 0.3
	while a <= a1 - 0.2:
		var p := Vector3(a, 0, fixed) if along_x else Vector3(fixed, 0, a)
		cylinder(root, 0.03, 0.035, 1.0, p + Vector3(0, 0.5, 0), C_POLE, 6)
		cylinder(root, 0.03, 0.03, 0.14, p + Vector3(0, 0.95, 0), C_POLE_TIP, 6)
		a += step
	var mid := (a0 + a1) * 0.5
	if along_x:
		box(root, Vector3(length, 0.02, 0.02), Vector3(mid, 0.75, fixed), C_POLE)
	else:
		box(root, Vector3(0.02, 0.02, length), Vector3(fixed, 0.75, mid), C_POLE)


## 걷는 곳 가장자리 울타리(보기용, 충돌은 둘레 벽).
static func _fence_edge(root: Node, walk: Array, g: Array, e: String) -> void:
	var along_x := e == "z-" or e == "z+"
	var fixed: float = 0.0
	match e:
		"x-":
			fixed = walk[0] - 0.2
		"x+":
			fixed = walk[1] + 0.2
		"z-":
			fixed = walk[2] - 0.2
		"z+":
			fixed = walk[3] + 0.2
	var a0: float = (g[0] if along_x else g[2]) - 0.5
	var a1: float = (g[1] if along_x else g[3]) + 0.5
	var step := clampf((a1 - a0) / 20.0, 2.0, 4.0)
	var a := a0
	while a <= a1:
		var p := Vector3(a, 0.7, fixed) if along_x else Vector3(fixed, 0.7, a)
		box(root, Vector3(0.1, 1.4, 0.1), p, C_FENCE)
		a += step
	var mid := (a0 + a1) * 0.5
	for y in [0.55, 1.15]:
		if along_x:
			box(root, Vector3(a1 - a0, 0.06, 0.05), Vector3(mid, y, fixed), C_FENCE)
		else:
			box(root, Vector3(0.05, 0.06, a1 - a0), Vector3(fixed, y, mid), C_FENCE)


static func _background(root: Node, g: Array, kind: String) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(kind)
	var gx0: float = g[0]
	var gx1: float = g[1]
	var gz0: float = g[2]
	var gz1: float = g[3]
	var cx := (gx0 + gx1) * 0.5
	var cz := (gz0 + gz1) * 0.5
	var ext := maxf(gx1 - gx0, gz1 - gz0) * 0.5
	var ring := 10.0 + ext * 0.4
	var count := 70 if kind != "base" else 40
	var placed := 0
	var guard := 0
	while placed < count and guard < 2000:
		guard += 1
		var tx := rng.randf_range(gx0 - ring - 25.0, gx1 + ring + 25.0)
		var tz := rng.randf_range(gz0 - ring - 25.0, gz1 + ring + 25.0)
		# 격자(+여유) 안이나 건물 쪽 가까이는 피한다
		if tx > gx0 - 6.0 and tx < gx1 + 6.0 and tz > gz0 - 12.0 and tz < gz1 + 6.0:
			continue
		tree(root, Vector3(tx, 0.1, tz), rng.randf_range(0.9, 1.9))
		placed += 1
	var dist := maxf(110.0, ext * 1.6)
	for k in range(11):
		var ang := lerpf(0.0, TAU, k / 11.0) + 0.3
		var d := dist * rng.randf_range(0.95, 1.25)
		var mx := cx + sin(ang) * d
		var mz := cz + cos(ang) * d
		var mh := rng.randf_range(25.0, 50.0) * (d / 120.0)
		var mr := rng.randf_range(30.0, 50.0) * (d / 120.0)
		cylinder(root, 0.0, mr, mh, Vector3(mx, mh * 0.5 - 2.0, mz), C_MOUNTAIN, 5)
		cylinder(root, 0.0, mr * 0.35, mh * 0.35, Vector3(mx, mh * 0.825 - 2.0, mz), C_SNOW, 5)


# ---------- 구역별 건물 · 장식 ----------

## 1. 생활관 앞: 도로 뒤(z-)에 생활관, 도로 양 끝이 적재 구역.
static func _deco_barracks(root: Node3D, road: Array, walk: Array, _g: Array) -> void:
	var cx: float = (road[0] + road[1]) * 0.5
	var cz: float = (road[2] + road[3]) * 0.5
	var w: float = road[1] - road[0]
	var x: float = road[0] + 1.0
	while x < road[1] - 1.0:
		box(root, Vector3(1.2, 0.004, 0.12), Vector3(x + 0.6, 0.002, cz), C_LINE)
		x += 2.4
	var bz0: float = walk[2]
	var depth := 6.0
	var bw := w - 2.0
	var bh := 6.6
	box(root, Vector3(bw, bh, depth), Vector3(cx, bh * 0.5, bz0 - depth * 0.5), C_WALL, true)
	box(root, Vector3(bw + 0.6, 0.35, depth + 0.6), Vector3(cx, bh + 0.17, bz0 - depth * 0.5), C_ROOF)
	box(root, Vector3(bw + 0.5, 0.12, depth + 0.5), Vector3(cx, bh + 0.4, bz0 - depth * 0.5), C_SNOW)
	box(root, Vector3(bw, 0.18, 0.25), Vector3(cx, 3.3, bz0 + 0.12), C_ROOF)
	for floor_y in [1.7, 4.8]:
		var wx := cx - bw * 0.5 + 1.4
		while wx < cx + bw * 0.5 - 1.0:
			if absf(wx - cx) > 1.4 or floor_y > 3.0:
				box(root, Vector3(1.3, 1.1, 0.06), Vector3(wx, floor_y, bz0 + 0.03), C_WINDOW)
			wx += 2.6
	box(root, Vector3(1.8, 2.3, 0.08), Vector3(cx, 1.15, bz0 + 0.04), C_DOOR)
	box(root, Vector3(2.6, 0.15, 1.2), Vector3(cx, 2.5, bz0 + 0.6), C_ROOF)
	label(root, "제1생활관", Vector3(cx, 3.0, bz0 + 0.2), 64, Color("2b2b2b")).billboard = BaseMaterial3D.BILLBOARD_DISABLED


## 2. 연병장: 뒤(z-)에 사열대와 깃대, 땅에 흰 선.
static func _deco_parade(root: Node3D, road: Array, walk: Array, g: Array) -> void:
	var cx: float = (road[0] + road[1]) * 0.5
	# 흰 선(눈 밑)
	var x0: float = road[0] + 1.0
	var x1: float = road[1] - 1.0
	var z0: float = road[2] + 1.0
	var z1: float = road[3] - 1.0
	box(root, Vector3(x1 - x0, 0.004, 0.12), Vector3(cx, 0.002, z0), C_WHITE_LINE)
	box(root, Vector3(x1 - x0, 0.004, 0.12), Vector3(cx, 0.002, z1), C_WHITE_LINE)
	box(root, Vector3(0.12, 0.004, z1 - z0), Vector3(x0, 0.002, (z0 + z1) * 0.5), C_WHITE_LINE)
	box(root, Vector3(0.12, 0.004, z1 - z0), Vector3(x1, 0.002, (z0 + z1) * 0.5), C_WHITE_LINE)
	# 사열대
	var sz: float = walk[2] - 2.0
	box(root, Vector3(10.0, 1.0, 3.6), Vector3(cx, 0.5, sz), C_WALL_2, true)
	box(root, Vector3(3.0, 0.5, 0.8), Vector3(cx, 0.25, sz + 2.1), C_WALL_2)
	for px in [-4.6, 4.6]:
		for pz in [-1.6, 1.4]:
			box(root, Vector3(0.25, 3.0, 0.25), Vector3(cx + px, 2.5, sz + pz), C_WALL)
	box(root, Vector3(10.6, 0.3, 4.2), Vector3(cx, 4.1, sz), C_ROOF_2)
	box(root, Vector3(10.4, 0.1, 4.0), Vector3(cx, 4.3, sz), C_SNOW)
	box(root, Vector3(1.6, 1.1, 0.6), Vector3(cx, 1.55, sz + 0.6), C_DOOR)
	# 깃대 3개
	for k in range(3):
		var fx := cx + (k - 1) * 3.0
		var fz: float = sz - 3.6
		cylinder(root, 0.05, 0.07, 9.0, Vector3(fx, 4.5, fz), C_METAL, 6)
		var flag_c: Color = [Color("3b5ba5"), Color("eeeeee"), Color("4f6b47")][k]
		box(root, Vector3(1.6, 1.0, 0.03), Vector3(fx + 0.85, 8.3, fz), flag_c)
	# 멀리 생활관들
	building(root, Vector3(cx - 14.0, 0, g[3] + 14.0), Vector3(18, 6.6, 7), C_WALL, C_ROOF, "z-")
	building(root, Vector3(cx + 14.0, 0, g[3] + 14.0), Vector3(18, 6.6, 7), C_WALL, C_ROOF, "z-")
	building(root, Vector3(g[0] - 12.0, 0, 0), Vector3(7, 6.6, 16), C_WALL, C_ROOF, "x+")
	building(root, Vector3(g[1] + 12.0, 0, 0), Vector3(7, 6.6, 16), C_WALL, C_ROOF, "x-")


## 3. 부대 진입로: 긴 도로, 오른쪽 끝(x+)에 위병소와 차단기, 길 양옆이 적재 구역.
static func _deco_entry(root: Node3D, road: Array, _walk: Array, g: Array) -> void:
	var cz: float = (road[2] + road[3]) * 0.5
	var x: float = road[0] + 1.0
	while x < road[1] - 1.0:
		box(root, Vector3(2.0, 0.004, 0.12), Vector3(x + 1.0, 0.002, cz), C_LINE)
		x += 4.0
	var ex: float = road[1]
	# 위병소
	building(root, Vector3(ex + 4.0, 0, road[2] - 1.5), Vector3(3.0, 3.0, 3.0), C_WALL_2, C_ROOF, "x-")
	box(root, Vector3(0.06, 1.0, 1.4), Vector3(ex + 2.47, 1.6, road[2] - 1.5), C_GLASS)
	# 차단기(빨강·흰 줄무늬 팔)
	cylinder(root, 0.12, 0.15, 1.1, Vector3(ex + 0.6, 0.55, road[2] - 0.4), C_METAL_DARK, 6)
	var n := 8
	var len_arm: float = road[3] - road[2]
	for i in range(n):
		box(root, Vector3(0.1, 0.1, len_arm / n), Vector3(ex + 0.6, 1.05, road[2] + (i + 0.5) * len_arm / n), C_RED if i % 2 == 0 else C_BARRIER_B)
	# 정문 기둥
	for zz in [g[2] - 0.8, g[3] + 0.8]:
		box(root, Vector3(1.2, 3.2, 1.2), Vector3(ex + 2.0, 1.6, zz), C_WALL_2, true)
		box(root, Vector3(1.4, 0.2, 1.4), Vector3(ex + 2.0, 3.3, zz), C_SNOW)
	# 길 양옆 가로수
	var tx: float = road[0]
	while tx <= road[1]:
		tree(root, Vector3(tx, 0.1, g[2] - 2.5), 1.3)
		tree(root, Vector3(tx + 3.0, 0.1, g[3] + 2.5), 1.3)
		tx += 6.0
	# 왼쪽 끝 통제 바리케이드
	var bz: float = road[2]
	var i := 0
	while bz < road[3]:
		box(root, Vector3(0.25, 0.9, 1.0), Vector3(road[0] - 0.6, 0.45, bz + 0.5), C_BARRIER_A if i % 2 == 0 else C_BARRIER_B)
		bz += 1.0
		i += 1


## 4. 비행장 활주로: 콘크리트, 중앙선 · 끝 표시, 왼쪽(x-)에 격납고 · 전투기, 오른쪽에 관제탑.
static func _deco_runway(root: Node3D, road: Array, _walk: Array, g: Array) -> void:
	var cz: float = (road[2] + road[3]) * 0.5
	var x: float = road[0] + 6.0
	while x < road[1] - 6.0:
		box(root, Vector3(3.0, 0.004, 0.3), Vector3(x + 1.5, 0.002, cz), C_WHITE_LINE)
		x += 6.0
	for ex in [road[0] + 1.5, road[1] - 1.5]:
		var z: float = road[2] + 1.5
		while z < road[3] - 1.0:
			box(root, Vector3(2.4, 0.004, 0.6), Vector3(ex, 0.002, z), C_WHITE_LINE)
			z += 1.6
	for zz in [road[2] + 0.3, road[3] - 0.3]:
		box(root, Vector3(road[1] - road[0], 0.004, 0.2), Vector3((road[0] + road[1]) * 0.5, 0.002, zz), C_WHITE_LINE)
	# 활주로 등(적재 구역 바깥 끝)
	var lx: float = road[0]
	while lx <= road[1]:
		for zz in [g[2] - 0.3, g[3] + 0.3]:
			box(root, Vector3(0.2, 0.3, 0.2), Vector3(lx, 0.15, zz), C_METAL_DARK)
			box(root, Vector3(0.14, 0.1, 0.14), Vector3(lx, 0.35, zz), Color("ffd36b"))
		lx += 8.0
	# 격납고 + 전투기(왼쪽 끝)
	var hx: float = road[0] - 9.0
	box(root, Vector3(10.0, 7.0, 16.0), Vector3(hx, 3.5, road[2] + 2.0), C_METAL, true)
	box(root, Vector3(10.6, 0.6, 16.6), Vector3(hx, 7.2, road[2] + 2.0), C_METAL_DARK)
	box(root, Vector3(10.4, 0.15, 16.4), Vector3(hx, 7.55, road[2] + 2.0), C_SNOW)
	box(root, Vector3(0.08, 5.5, 10.0), Vector3(hx + 5.02, 2.75, road[2] + 2.0), Color("3a3f45"))
	_jet_plane(root, Vector3(road[0] - 6.0, 0, road[3] + 1.5))
	# 관제탑(오른쪽 끝 바깥)
	var tx: float = road[1] + 8.0
	var tz: float = g[2] - 8.0
	box(root, Vector3(3.0, 14.0, 3.0), Vector3(tx, 7.0, tz), C_WALL_2, true)
	box(root, Vector3(5.0, 2.4, 5.0), Vector3(tx, 15.2, tz), C_GLASS)
	box(root, Vector3(5.6, 0.4, 5.6), Vector3(tx, 16.6, tz), C_METAL_DARK)
	box(root, Vector3(5.4, 0.15, 5.4), Vector3(tx, 16.9, tz), C_SNOW)


static func _jet_plane(root: Node3D, p: Vector3) -> void:
	box(root, Vector3(8.0, 1.2, 1.3), p + Vector3(0, 1.6, 0), C_METAL)
	cylinder(root, 0.0, 0.62, 1.6, p + Vector3(4.6, 1.6, 0), C_METAL_DARK, 6).rotation.z = -PI / 2.0
	box(root, Vector3(2.6, 0.12, 7.0), p + Vector3(0.2, 1.5, 0), C_METAL_DARK)
	box(root, Vector3(1.2, 1.8, 0.12), p + Vector3(-3.4, 2.9, 0), C_METAL_DARK)
	box(root, Vector3(1.2, 0.1, 2.8), p + Vector3(-3.4, 1.7, 0), C_METAL_DARK)
	box(root, Vector3(1.4, 0.5, 0.8), p + Vector3(2.2, 2.4, 0), C_GLASS)
	for wz in [-0.5, 0.5]:
		cylinder(root, 0.2, 0.2, 1.0, p + Vector3(1.5, 0.5, wz * 1.6), C_BOOT, 6)
	box(root, Vector3(7.6, 0.08, 1.0), p + Vector3(0, 2.25, 0), C_SNOW)


## 5. 보급로: 4차선, 갓길 밖 가드레일, 오른쪽 끝(x+)에 제설 기지, 왼쪽 끝에 터널.
static func _deco_highway(root: Node3D, road: Array, _walk: Array, g: Array) -> void:
	var cz: float = (road[2] + road[3]) * 0.5
	var hw: float = (road[3] - road[2]) * 0.5
	for lane_z in [cz - hw * 0.5, cz + hw * 0.5]:
		var x: float = road[0] + 2.0
		while x < road[1] - 2.0:
			box(root, Vector3(3.0, 0.004, 0.15), Vector3(x + 1.5, 0.002, lane_z), C_WHITE_LINE)
			x += 9.0
	box(root, Vector3(road[1] - road[0], 0.004, 0.15), Vector3((road[0] + road[1]) * 0.5, 0.002, cz - 0.15), C_LINE)
	box(root, Vector3(road[1] - road[0], 0.004, 0.15), Vector3((road[0] + road[1]) * 0.5, 0.002, cz + 0.15), C_LINE)
	# 가드레일
	for zz in [g[2] - 0.3, g[3] + 0.3]:
		box(root, Vector3(g[1] - g[0], 0.3, 0.08), Vector3((g[0] + g[1]) * 0.5, 0.65, zz), C_GUARDRAIL)
		var px: float = g[0]
		while px <= g[1]:
			box(root, Vector3(0.12, 0.8, 0.12), Vector3(px, 0.4, zz), C_METAL_DARK)
			px += 6.0
	# 제설 기지(오른쪽 끝)
	var bx: float = road[1] + 9.0
	building(root, Vector3(bx, 0, road[3] - 2.0), Vector3(10.0, 6.0, 12.0), C_WALL_2, C_RED, "x-")
	box(root, Vector3(0.08, 4.5, 7.0), Vector3(bx - 5.02, 2.25, road[3] - 2.0), Color("3a3f45"))
	cylinder(root, 0.0, 4.0, 4.5, Vector3(bx + 2.0, 2.25, road[2] - 4.0), Color("8c7f6a"), 7)
	cylinder(root, 0.0, 1.6, 1.0, Vector3(bx + 2.0, 4.0, road[2] - 4.0), C_SNOW, 7)
	# 터널(왼쪽 끝)
	var tx: float = road[0] - 2.0
	box(root, Vector3(4.0, 9.0, g[3] - g[2] + 8.0), Vector3(tx - 2.0, 4.5, cz), C_WALL_2)
	box(root, Vector3(0.1, 6.0, road[3] - road[2]), Vector3(tx - 0.0, 3.0, cz), Color("1c1f24"))
	box(root, Vector3(4.4, 0.3, g[3] - g[2] + 8.4), Vector3(tx - 2.0, 9.15, cz), C_SNOW)
	cylinder(root, 0.0, 45.0, 30.0, Vector3(tx - 40.0, 13.0, cz), C_MOUNTAIN, 6)
	cylinder(root, 0.0, 16.0, 10.0, Vector3(tx - 40.0, 23.0, cz), C_SNOW, 6)


## 6. 부대 전체: 넓은 흙 마당. 뒤(z-)에 행정반, 둘레에 생활관 · 식당 · 창고.
static func _deco_base(root: Node3D, road: Array, walk: Array, g: Array) -> void:
	var cx: float = (road[0] + road[1]) * 0.5
	building(root, Vector3(cx, 0, walk[2] - 6.0), Vector3(22.0, 9.0, 10.0), C_WALL, C_ROOF, "z+")
	box(root, Vector3(2.0, 2.4, 0.1), Vector3(cx, 1.2, walk[2] - 0.95), C_DOOR)
	label(root, "행정반", Vector3(cx, 3.4, walk[2] - 0.8), 72, Color("2b2b2b")).billboard = BaseMaterial3D.BILLBOARD_DISABLED
	cylinder(root, 0.06, 0.08, 12.0, Vector3(cx + 14.0, 6.0, walk[2] - 3.0), C_METAL, 6)
	box(root, Vector3(2.0, 1.3, 0.03), Vector3(cx + 15.05, 11.2, walk[2] - 3.0), Color("3b5ba5"))
	for k in range(3):
		building(root, Vector3(road[0] + 14.0 + k * 22.0, 0, g[3] + 9.0), Vector3(16.0, 6.6, 8.0), C_WALL, C_ROOF, "z-")
	building(root, Vector3(g[0] - 10.0, 0, -12.0), Vector3(9.0, 5.0, 18.0), C_WALL_2, C_ROOF_2, "x+")
	building(root, Vector3(g[0] - 10.0, 0, 14.0), Vector3(9.0, 5.0, 14.0), C_WALL_2, C_ROOF, "x+")
	building(root, Vector3(g[1] + 10.0, 0, -8.0), Vector3(9.0, 7.0, 20.0), C_METAL, C_METAL_DARK, "x-")
	building(root, Vector3(g[1] + 10.0, 0, 18.0), Vector3(9.0, 5.0, 12.0), C_WALL, C_ROOF, "x-")
	# 급수탑
	var wx: float = g[1] + 6.0
	var wz: float = g[3] + 6.0
	for dx in [-1.2, 1.2]:
		for dz in [-1.2, 1.2]:
			box(root, Vector3(0.2, 10.0, 0.2), Vector3(wx + dx, 5.0, wz + dz), C_METAL_DARK)
	cylinder(root, 2.2, 2.2, 3.0, Vector3(wx, 11.5, wz), C_METAL, 8)
	cylinder(root, 0.0, 2.4, 1.2, Vector3(wx, 13.6, wz), C_SNOW, 8)
