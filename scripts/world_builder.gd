class_name WorldBuilder
extends RefCounted
## 단색 로우폴리 세계를 코드로 만든다. (에디터 없이도 고칠 수 있게)

const FONT_PATH := "res://assets/fonts/ui_font.tres"

const C_SNOW := Color("e9eef4")
const C_ASPHALT := Color("3b3f45")
const C_DUMP_GROUND := Color("5b5850")
const C_LINE := Color("d9b43c")
const C_WALL := Color("d6cbb0")
const C_ROOF := Color("4f6b47")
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

static var _mats: Dictionary = {}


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


## 보급관 NPC(단색 로우폴리 병사). 앞(-z)이 얼굴 쪽. 반환한 노드를 돌려서 플레이어를 보게 한다.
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
	wall(parent, Vector3(0.6, 1.9, 0.5), pos + Vector3(0, 0.95, 0))
	# 옆에 쌓인 보급 상자
	for c in [Vector3(0.75, 0.22, -0.1), Vector3(1.25, 0.22, -0.15), Vector3(0.95, 0.62, -0.12)]:
		box(parent, Vector3(0.48, 0.42, 0.42), pos + c, C_CRATE)
		box(parent, Vector3(0.5, 0.05, 0.44), pos + c + Vector3(0, 0.12, 0), C_CRATE_EDGE)
	wall(parent, Vector3(1.1, 1.0, 0.5), pos + Vector3(1.0, 0.5, -0.12))
	return n


## 생활관 앞 구역 하나.
## 도로(치우는 곳) 양 끝 = 건물 양옆이 적재 구역. 경계에는 주황 말뚝 + 보이지 않는 벽(들어갈 수 없음).
## 반환: {"npcs": [{node, base, name}]}
static func build(root: Node3D, zone: Dictionary) -> Dictionary:
	var x0: float = zone.x_min
	var x1: float = zone.x_max
	var z0: float = zone.z_min
	var z1: float = zone.z_max
	var dw: float = zone.dump_width
	var w := x1 - x0
	var cx := (x0 + x1) * 0.5
	var cz := (z0 + z1) * 0.5
	var zd := z1 - z0
	var walk_z0 := z0 - 1.2 ## 건물 앞 보도
	var fz := z1 + 0.6 ## 앞 울타리

	# 바닥 충돌(넓게)
	wall(root, Vector3(400, 1, 400), Vector3(0, -0.5, 0))

	# 도로(아스팔트) + 중앙선, 양옆 적재 구역 바닥
	box(root, Vector3(w, 0.02, zd), Vector3(cx, -0.01, cz), C_ASPHALT)
	var x := x0 + 1.0
	while x < x1 - 1.0:
		box(root, Vector3(1.2, 0.004, 0.12), Vector3(x + 0.6, 0.002, cz), C_LINE)
		x += 2.4
	for side in [-1.0, 1.0]:
		var dx: float = (x1 + dw * 0.5) if side > 0 else (x0 - dw * 0.5)
		box(root, Vector3(dw, 0.02, zd), Vector3(dx, -0.01, cz), C_DUMP_GROUND)

	# 구역 밖은 이미 쌓인 눈(움직이지 않는 판)
	var far := 150.0
	var gx0 := x0 - dw
	var gx1 := x1 + dw
	box(root, Vector3(far * 2, 0.12, far), Vector3(0, 0.06, z0 - far * 0.5), C_SNOW)
	box(root, Vector3(far * 2, 0.12, far), Vector3(0, 0.06, z1 + far * 0.5), C_SNOW)
	box(root, Vector3(far, 0.12, zd), Vector3(gx0 - far * 0.5, 0.06, cz), C_SNOW)
	box(root, Vector3(far, 0.12, zd), Vector3(gx1 + far * 0.5, 0.06, cz), C_SNOW)

	# 생활관 건물(도로 뒤, 도로보다 좁게 → 양옆이 적재 구역)
	var bz0 := walk_z0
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

	# 도로 양 끝 경계: 주황 말뚝 + 줄 + 보이지 않는 벽(적재 구역에 못 들어감)
	for ex in [x0, x1]:
		var pz := walk_z0 + 0.3
		while pz <= fz - 0.2:
			cylinder(root, 0.03, 0.035, 1.0, Vector3(ex, 0.5, pz), C_POLE, 6)
			cylinder(root, 0.03, 0.03, 0.14, Vector3(ex, 0.95, pz), C_POLE_TIP, 6)
			pz += 1.25
		box(root, Vector3(0.02, 0.02, fz - walk_z0), Vector3(ex, 0.75, (walk_z0 + fz) * 0.5), C_POLE)
		wall(root, Vector3(0.2, 3.0, fz - walk_z0 + 0.5), Vector3(ex + (0.1 if ex > cx else -0.1), 1.5, (walk_z0 + fz) * 0.5))

	# 건물 뒤로 돌아가지 못하게(건물 양옆 틈)
	wall(root, Vector3(w, 3.0, 0.2), Vector3(cx, 1.5, walk_z0 - 0.1))

	# 앞 울타리
	var fx := gx0 - 0.5
	while fx <= gx1 + 0.5:
		box(root, Vector3(0.1, 1.4, 0.1), Vector3(fx, 0.7, fz), C_FENCE)
		fx += 2.0
	box(root, Vector3(gx1 - gx0 + 1.2, 0.06, 0.05), Vector3(cx, 1.15, fz), C_FENCE)
	box(root, Vector3(gx1 - gx0 + 1.2, 0.06, 0.05), Vector3(cx, 0.55, fz), C_FENCE)
	wall(root, Vector3(gx1 - gx0 + 4.0, 3.0, 0.3), Vector3(cx, 1.5, fz))

	# 적재 구역 바깥 끝: 통제 바리케이드(보기용)
	for ex in [gx0 - 0.3, gx1 + 0.3]:
		var bz := walk_z0
		var i := 0
		while bz < fz:
			box(root, Vector3(0.25, 0.9, 1.0), Vector3(ex, 0.45, bz + 0.5), C_BARRIER_A if i % 2 == 0 else C_BARRIER_B)
			bz += 1.0
			i += 1

	# 배경: 나무, 산
	var rng := RandomNumberGenerator.new()
	rng.seed = 42
	for _i in range(70):
		var tx := rng.randf_range(-45, 45)
		var tz := rng.randf_range(fz + 2.0, 40.0)
		tree(root, Vector3(tx, 0.1, tz), rng.randf_range(0.9, 1.8))
	for _i in range(30):
		var side := -1.0 if rng.randf() < 0.5 else 1.0
		var tx := side * rng.randf_range(gx1 + 2.0, 45.0)
		var tz := rng.randf_range(-20.0, fz)
		tree(root, Vector3(tx, 0.1, tz), rng.randf_range(0.9, 1.8))
	for k in range(9):
		var ang := lerpf(-1.3, 1.3, k / 8.0)
		var dist := rng.randf_range(110.0, 140.0)
		var mx := sin(ang) * dist
		var mz := cos(ang) * dist
		var mh := rng.randf_range(25.0, 45.0)
		var mr := rng.randf_range(30.0, 45.0)
		cylinder(root, 0.0, mr, mh, Vector3(mx, mh * 0.5 - 2.0, mz), C_MOUNTAIN, 5)
		cylinder(root, 0.0, mr * 0.35, mh * 0.35, Vector3(mx, mh * 0.825 - 2.0, mz), C_SNOW, 5)

	# 보급관(상점)
	var npcs := []
	if zone.has("shop_npc"):
		var sn: Dictionary = zone.shop_npc
		var base := Vector3(float(sn.x), 0.0, float(sn.z))
		var node := npc(root, base)
		node.rotation.y = PI
		npcs.append({"node": node, "base": base, "name": str(sn.name)})
	return {"npcs": npcs}
