class_name WorldBuilder
extends RefCounted
## 단색 로우폴리 부대 지도를 코드로 만든다(에디터 없이 고칠 수 있게).
## 움직이지 않는 것(땅, 구역 바닥 · 선, 건물, 울타리, 나무, 산, NPC)만. 열린 구역 가장자리는 Frontier.
## 같은 색 상자 · 원뿔은 Batch로 모아 MultiMesh 하나로 그린다(웹에서 그리기 횟수 줄이기).

const FONT_PATH := "res://assets/fonts/ui_font.tres"

const C_SNOW := Color("e9eef4")
const C_EARTH := Color("5b5850")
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
const C_DARK_DOOR := Color("33383f")
const C_SIGN := Color("e8b830")

static var _mats: Dictionary = {}


# ---------- 재료 · 낱개 부품 ----------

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
static func wall(parent: Node, size: Vector3, pos: Vector3) -> StaticBody3D:
	var sb := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = size
	cs.shape = sh
	sb.add_child(cs)
	sb.position = pos
	parent.add_child(sb)
	return sb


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


# ---------- 모아 그리기 ----------

## 같은 모양 · 색끼리 모아 MultiMeshInstance3D 하나로 그린다.
class Batch:
	var groups: Dictionary = {}

	func _group(key: String, mesh_maker: Callable, color: Color) -> Array:
		var k := key + color.to_html()
		if not groups.has(k):
			groups[k] = {"mesh": mesh_maker.call(), "color": color, "xf": []}
		return groups[k].xf

	func box(size: Vector3, pos: Vector3, color: Color, rot_y: float = 0.0) -> void:
		var maker := func() -> Mesh:
			var bm := BoxMesh.new()
			bm.size = Vector3.ONE
			return bm
		var xf: Array = _group("box", maker, color)
		xf.append(Transform3D(Basis(Vector3.UP, rot_y) * Basis.from_scale(size), pos))

	## 원기둥 · 원뿔(top_r=0). 크기는 바닥 반지름 · 높이로 늘린다.
	func cyl(top_r: float, bottom_r: float, h: float, pos: Vector3, color: Color, segs: int = 6, rot: Vector3 = Vector3.ZERO) -> void:
		var ratio := snappedf(top_r / bottom_r, 0.05) if bottom_r > 0.0 else 1.0
		var maker := func() -> Mesh:
			var cm := CylinderMesh.new()
			cm.top_radius = ratio
			cm.bottom_radius = 1.0
			cm.height = 1.0
			cm.radial_segments = segs
			cm.rings = 1
			return cm
		var xf: Array = _group("cyl%.2f_%d" % [ratio, segs], maker, color)
		xf.append(Transform3D(Basis.from_euler(rot) * Basis.from_scale(Vector3(bottom_r, h, bottom_r)), pos))

	## 만든 노드들을 돌려준다(Frontier가 다시 만들 때 지우려고).
	func flush(parent: Node) -> Array:
		var out := []
		for k in groups:
			var g: Dictionary = groups[k]
			var list: Array = g.xf
			if list.is_empty():
				continue
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.mesh = g.mesh
			mm.instance_count = list.size()
			for i in range(list.size()):
				mm.set_instance_transform(i, list[i])
			var mmi := MultiMeshInstance3D.new()
			mmi.multimesh = mm
			mmi.material_override = WorldBuilder.mat(g.color)
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			parent.add_child(mmi)
			out.append(mmi)
		groups = {}
		return out


static func tree(b: Batch, pos: Vector3, s: float) -> void:
	b.cyl(0.12 * s, 0.15 * s, 0.8 * s, pos + Vector3(0, 0.4 * s, 0), C_TRUNK, 6)
	b.cyl(0.0, 1.1 * s, 1.6 * s, pos + Vector3(0, 1.4 * s, 0), C_TREE, 6)
	b.cyl(0.0, 0.8 * s, 1.3 * s, pos + Vector3(0, 2.3 * s, 0), C_TREE, 6)
	b.cyl(0.0, 0.42 * s, 0.6 * s, pos + Vector3(0, 2.8 * s, 0), C_SNOW, 6)


# ---------- NPC ----------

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
static func crates(b: Batch, pos: Vector3) -> void:
	for c in [Vector3(0.0, 0.22, 0.0), Vector3(0.5, 0.22, -0.05), Vector3(0.2, 0.62, -0.02)]:
		b.box(Vector3(0.48, 0.42, 0.42), pos + c, C_CRATE)
		b.box(Vector3(0.5, 0.05, 0.44), pos + c + Vector3(0, 0.12, 0), C_CRATE_EDGE)


# ---------- 지도 ----------

## 칸 번호 rect [i0, i1, j0, j1] → 미터 [x0, x1, z0, z1]
static func meters(r: Array, sq: float) -> Array:
	return [float(r[0]) * sq, (float(r[1]) + 1.0) * sq, float(r[2]) * sq, (float(r[3]) + 1.0) * sq]


## 반환: {"npcs": [{id, node, base, name}]}
static func build_world(root: Node3D, w: Dictionary) -> Dictionary:
	var b := Batch.new()
	var sq: float = float(w.square)
	var world_r := meters(w.bounds, sq)
	var wx0: float = world_r[0]
	var wx1: float = world_r[1]
	var wz0: float = world_r[2]
	var wz1: float = world_r[3]

	# 바닥 충돌(넓게), 지도 밑 흙(눈이 다 녹으면 보임)
	wall(root, Vector3(1600, 1, 1600), Vector3((wx0 + wx1) * 0.5, -0.5, (wz0 + wz1) * 0.5))
	box(root, Vector3(wx1 - wx0, 0.02, wz1 - wz0), Vector3((wx0 + wx1) * 0.5, -0.04, (wz0 + wz1) * 0.5), C_EARTH)

	# 지도 밖은 움직이지 않는 눈 판
	var far := 400.0
	var y := 0.125
	box(root, Vector3(wx1 - wx0 + far * 2.0, 0.25, far), Vector3((wx0 + wx1) * 0.5, y, wz0 - far * 0.5), C_SNOW)
	box(root, Vector3(wx1 - wx0 + far * 2.0, 0.25, far), Vector3((wx0 + wx1) * 0.5, y, wz1 + far * 0.5), C_SNOW)
	box(root, Vector3(far, 0.25, wz1 - wz0), Vector3(wx0 - far * 0.5, y, (wz0 + wz1) * 0.5), C_SNOW)
	box(root, Vector3(far, 0.25, wz1 - wz0), Vector3(wx1 + far * 0.5, y, (wz0 + wz1) * 0.5), C_SNOW)

	# 구역 바닥 + 선
	var kinds: Dictionary = w.kinds
	for p in w.plots:
		_plot_surface(b, p, meters(p.rect, sq), Color(str(kinds[str(p.kind)].color)))

	# 건물
	for bd in w.buildings:
		_building(root, b, bd, meters(bd.rect, sq))

	_fence(b, w, sq)
	_decor(root, b, w, sq)
	_background(b, w, sq)

	# NPC: 서 있는 구역 가운데 쪽을 본다
	var npcs := []
	for n in w.get("npcs", []):
		var base := Vector3(float(n.x), 0.0, float(n.z))
		var node := npc(root, base)
		var target := _plot_center_at(w, base, sq)
		var to := target - base
		if to.length() > 0.5:
			node.rotation.y = atan2(-to.x, -to.z)
		crates(b, base + node.basis.x.normalized() * 0.9)
		npcs.append({"id": str(n.id), "node": node, "base": base, "name": str(n.name)})

	b.flush(root)
	return {"npcs": npcs}


static func _plot_center_at(w: Dictionary, pos: Vector3, sq: float) -> Vector3:
	for p in w.plots:
		var r := meters(p.rect, sq)
		if pos.x >= r[0] and pos.x <= r[1] and pos.z >= r[2] and pos.z <= r[3]:
			return Vector3((r[0] + r[1]) * 0.5, 0, (r[2] + r[3]) * 0.5)
	return pos + Vector3(0, 0, 1)


## 구역 바닥과 종류별 선(눈 밑에 있다가 치우면 드러난다).
static func _plot_surface(b: Batch, p: Dictionary, r: Array, c: Color) -> void:
	var x0: float = r[0]
	var x1: float = r[1]
	var z0: float = r[2]
	var z1: float = r[3]
	var cx := (x0 + x1) * 0.5
	var cz := (z0 + z1) * 0.5
	var w := x1 - x0
	var h := z1 - z0
	b.box(Vector3(w, 0.02, h), Vector3(cx, -0.01, cz), c)
	var ly := 0.002
	match str(p.kind):
		"yard", "road":
			if maxf(w, h) >= 16.0:
				if w >= h:
					var x := x0 + 1.0
					while x < x1 - 1.5:
						b.box(Vector3(1.2, 0.004, 0.12), Vector3(x + 0.6, ly, cz), C_LINE)
						x += 2.4
				else:
					var z := z0 + 1.0
					while z < z1 - 1.5:
						b.box(Vector3(0.12, 0.004, 1.2), Vector3(cx, ly, z + 0.6), C_LINE)
						z += 2.4
		"parade":
			var i := 0.8
			b.box(Vector3(w - i * 2.0, 0.004, 0.12), Vector3(cx, ly, z0 + i), C_WHITE_LINE)
			b.box(Vector3(w - i * 2.0, 0.004, 0.12), Vector3(cx, ly, z1 - i), C_WHITE_LINE)
			b.box(Vector3(0.12, 0.004, h - i * 2.0), Vector3(x0 + i, ly, cz), C_WHITE_LINE)
			b.box(Vector3(0.12, 0.004, h - i * 2.0), Vector3(x1 - i, ly, cz), C_WHITE_LINE)
		"concrete":
			if w >= h:
				b.box(Vector3(w, 0.004, 0.2), Vector3(cx, ly, cz), C_LINE)
			else:
				b.box(Vector3(0.2, 0.004, h), Vector3(cx, ly, cz), C_LINE)
		"runway":
			var z := z0 + 1.5
			while z < z1 - 1.5:
				b.box(Vector3(0.3, 0.004, 3.0), Vector3(cx, ly, z + 1.5), C_WHITE_LINE)
				z += 6.0
			b.box(Vector3(0.2, 0.004, h), Vector3(x0 + 0.6, ly, cz), C_WHITE_LINE)
			b.box(Vector3(0.2, 0.004, h), Vector3(x1 - 0.6, ly, cz), C_WHITE_LINE)
			var th := str(p.get("threshold", ""))
			if th != "":
				var tz := z0 + 1.6 if th == "z-" else z1 - 1.6
				var x := x0 + 2.0
				while x < x1 - 1.5:
					b.box(Vector3(0.7, 0.004, 2.6), Vector3(x + 0.35, ly, tz), C_WHITE_LINE)
					x += 1.5
		"highway":
			b.box(Vector3(w, 0.004, 0.14), Vector3(cx, ly, cz - 0.15), C_LINE)
			b.box(Vector3(w, 0.004, 0.14), Vector3(cx, ly, cz + 0.15), C_LINE)
			for lz in [z0 + h * 0.25, z1 - h * 0.25]:
				var x := x0 + 1.0
				while x < x1 - 2.0:
					b.box(Vector3(3.0, 0.004, 0.14), Vector3(x + 1.5, ly, lz), C_WHITE_LINE)
					x += 8.0
			b.box(Vector3(w, 0.004, 0.14), Vector3(cx, ly, z0 + 0.4), C_WHITE_LINE)
			b.box(Vector3(w, 0.004, 0.14), Vector3(cx, ly, z1 - 0.4), C_WHITE_LINE)


## 건물: 몸통(충돌) + 지붕 + 지붕 눈 + 앞면 창문 · 문 + 이름판.
static func _building(root: Node3D, b: Batch, bd: Dictionary, r: Array) -> void:
	var inset := 0.3
	var x0: float = r[0] + inset
	var x1: float = r[1] - inset
	var z0: float = r[2] + inset
	var z1: float = r[3] - inset
	var cx := (x0 + x1) * 0.5
	var cz := (z0 + z1) * 0.5
	var w := x1 - x0
	var d := z1 - z0
	var h: float = float(bd.get("h", 6.0))
	var front := str(bd.get("front", "z+"))
	var style := str(bd.get("style", "barracks"))
	# 충돌은 칸 전체(눈이 건물 안으로 버려지지 않게 격자에서도 막혀 있다)
	wall(root, Vector3(w, h, d), Vector3(cx, h * 0.5, cz))
	# 앞면 정보
	var fn := Vector3(0, 0, 1)
	match front:
		"z-":
			fn = Vector3(0, 0, -1)
		"x+":
			fn = Vector3(1, 0, 0)
		"x-":
			fn = Vector3(-1, 0, 0)
	var along_x := front == "z+" or front == "z-"
	var face_len := w if along_x else d
	var face_c := Vector3(cx, 0, cz) + fn * ((d if along_x else w) * 0.5 + 0.03)
	var side := Vector3(1, 0, 0) if along_x else Vector3(0, 0, 1)

	match style:
		"tower":
			var s := minf(w, d) * 0.45
			b.box(Vector3(s, h, s), Vector3(cx, h * 0.5, cz), C_WALL_2)
			b.box(Vector3(s * 1.7, 2.4, s * 1.7), Vector3(cx, h + 1.2, cz), C_GLASS)
			b.box(Vector3(s * 1.9, 0.4, s * 1.9), Vector3(cx, h + 2.6, cz), C_METAL_DARK)
			b.box(Vector3(s * 1.8, 0.15, s * 1.8), Vector3(cx, h + 2.9, cz), C_SNOW)
			return
		"hangar":
			b.box(Vector3(w, h, d), Vector3(cx, h * 0.5, cz), C_METAL)
			b.box(Vector3(w + 0.6, 0.6, d + 0.6), Vector3(cx, h + 0.3, cz), C_METAL_DARK)
			b.box(Vector3(w + 0.4, 0.15, d + 0.4), Vector3(cx, h + 0.65, cz), C_SNOW)
			var door := Vector3(face_len * 0.7, h * 0.75, 0.08) if along_x else Vector3(0.08, h * 0.75, face_len * 0.7)
			b.box(door, face_c + Vector3(0, h * 0.375, 0), C_DARK_DOOR)
			_name_plate(root, str(bd.name), face_c + Vector3(0, h * 0.86, 0) + fn * 0.05, front)
			return
		"guard":
			b.box(Vector3(w * 0.45, h, d * 0.45), Vector3(cx, h * 0.5, cz), C_WALL_2)
			b.box(Vector3(w * 0.55, 0.25, d * 0.55), Vector3(cx, h + 0.12, cz), C_ROOF)
			b.box(Vector3(w * 0.5, 0.1, d * 0.5), Vector3(cx, h + 0.3, cz), C_SNOW)
			b.box(Vector3(1.2, 0.9, 0.06) if along_x else Vector3(0.06, 0.9, 1.2), Vector3(cx, 1.7, cz) + fn * (d * 0.225 + 0.03), C_GLASS)
			return
	var wall_c := C_WALL
	var roof_c := C_ROOF
	match style:
		"dining":
			wall_c = C_WALL_2
			roof_c = C_ROOF_2
		"garage", "depot":
			wall_c = C_WALL_2
			roof_c = C_RED if style == "depot" else C_METAL_DARK
		"warehouse":
			wall_c = C_METAL
			roof_c = C_METAL_DARK
	b.box(Vector3(w, h, d), Vector3(cx, h * 0.5, cz), wall_c)
	b.box(Vector3(w + 0.6, 0.35, d + 0.6), Vector3(cx, h + 0.17, cz), roof_c)
	b.box(Vector3(w + 0.5, 0.12, d + 0.5), Vector3(cx, h + 0.4, cz), C_SNOW)
	# 앞면 창문(층마다) + 문
	var floors := maxi(1, int(h / 3.0))
	for f in range(floors):
		var wy := 1.7 + f * 3.1
		var t := -face_len * 0.5 + 1.5
		while t < face_len * 0.5 - 1.0:
			if absf(t) > 1.6 or f > 0:
				var p := face_c + side * t + Vector3(0, wy, 0)
				b.box(Vector3(1.3, 1.1, 0.06) if along_x else Vector3(0.06, 1.1, 1.3), p, C_WINDOW)
			t += 2.6
	var big := style == "garage" or style == "depot"
	var dw := 4.0 if big else 1.8
	var dh := 3.6 if big else 2.3
	b.box(Vector3(dw, dh, 0.08) if along_x else Vector3(0.08, dh, dw), face_c + Vector3(0, dh * 0.5, 0), C_DARK_DOOR if big else C_DOOR)
	if not big:
		b.box(Vector3(2.6, 0.15, 1.2) if along_x else Vector3(1.2, 0.15, 2.6), face_c + Vector3(0, 2.55, 0) + fn * 0.6, roof_c)
	_name_plate(root, str(bd.name), face_c + Vector3(0, minf(3.05, h - 0.8), 0) + fn * 0.05, front)
	if style == "depot":
		b.cyl(0.0, 4.0, 4.5, Vector3(cx + 2.0, 2.25, z0 - 5.0), Color("8c7f6a"), 7)
		b.cyl(0.0, 1.6, 1.0, Vector3(cx + 2.0, 4.0, z0 - 5.0), C_SNOW, 7)


static func _name_plate(root: Node3D, text: String, pos: Vector3, front: String) -> void:
	var l := label(root, text, pos, 64, Color("2b2b2b"))
	l.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	l.outline_modulate = Color(1, 1, 1, 0.5)
	match front:
		"z-":
			l.rotation.y = PI
		"x+":
			l.rotation.y = PI / 2.0
		"x-":
			l.rotation.y = -PI / 2.0


## 부대 울타리(정문 · 서문 자리는 비운다). 보기용 — 막는 것은 Frontier의 벽.
static func _fence(b: Batch, w: Dictionary, sq: float) -> void:
	var f := meters(w.fence, sq)
	var gaps := {}
	for g in w.get("gates", []):
		gaps[str(g.side)] = [float(g.j) * sq, (float(g.j) + 1.0) * sq]
	var edges := [
		["z-", Vector3(f[0], 0, f[2]), Vector3(f[1], 0, f[2])],
		["z+", Vector3(f[0], 0, f[3]), Vector3(f[1], 0, f[3])],
		["x-", Vector3(f[0], 0, f[2]), Vector3(f[0], 0, f[3])],
		["x+", Vector3(f[1], 0, f[2]), Vector3(f[1], 0, f[3])],
	]
	for e in edges:
		var side: String = e[0]
		var a: Vector3 = e[1]
		var c: Vector3 = e[2]
		var along_x := side == "z-" or side == "z+"
		var t0: float = a.x if along_x else a.z
		var t1: float = c.x if along_x else c.z
		var spans := [[t0, t1]]
		if gaps.has(side):
			var gp: Array = gaps[side]
			spans = [[t0, gp[0]], [gp[1], t1]]
		for s in spans:
			var s0: float = s[0]
			var s1: float = s[1]
			if s1 - s0 < 0.5:
				continue
			var t := s0
			while t <= s1 + 0.01:
				var p := Vector3(t, 0.7, a.z) if along_x else Vector3(a.x, 0.7, t)
				b.box(Vector3(0.12, 1.4, 0.12), p, C_FENCE)
				t += 2.5
			var mid := (s0 + s1) * 0.5
			for yy in [0.55, 1.15]:
				if along_x:
					b.box(Vector3(s1 - s0, 0.06, 0.05), Vector3(mid, yy, a.z), C_FENCE)
				else:
					b.box(Vector3(0.05, 0.06, s1 - s0), Vector3(a.x, yy, mid), C_FENCE)
		if gaps.has(side):
			# 정문 기둥
			var gp2: Array = gaps[side]
			for t in [gp2[0], gp2[1]]:
				var p := Vector3(t, 1.6, a.z) if along_x else Vector3(a.x, 1.6, t)
				b.box(Vector3(0.9, 3.2, 0.9), p, C_WALL_2)
				b.box(Vector3(1.1, 0.2, 1.1), p + Vector3(0, 1.7, 0), C_SNOW)


## 건물이 아닌 소품: 격납고 옆 전투기, 제설 기지 옆 제설차, 깃대, 급수탑, 보급로 끝 터널.
static func _decor(_root: Node3D, b: Batch, w: Dictionary, sq: float) -> void:
	for bd in w.buildings:
		var r := meters(bd.rect, sq)
		match str(bd.style):
			"hangar":
				_jet_plane(b, Vector3((r[0] + r[1]) * 0.5, 0, r[2] - 5.0))
			"depot":
				_parked_plow(b, Vector3(r[1] + 4.0, 0, (r[2] + r[3]) * 0.5))
			"admin":
				var fx: float = (r[0] + r[1]) * 0.5
				for k in range(3):
					var p := Vector3(fx + (k - 1) * 3.0, 0, r[2] - 10.0)
					b.cyl(0.06, 0.06, 10.0, p + Vector3(0, 5.0, 0), C_METAL, 6)
					var fc: Color = [Color("3b5ba5"), Color("eeeeee"), Color("4f6b47")][k]
					b.box(Vector3(1.6, 1.0, 0.03), p + Vector3(0.85, 9.3, 0), fc)
			"warehouse":
				var wx: float = r[1] + 14.0
				var wz: float = r[3] + 6.0
				for dx in [-1.2, 1.2]:
					for dz in [-1.2, 1.2]:
						b.box(Vector3(0.2, 10.0, 0.2), Vector3(wx + dx, 5.0, wz + dz), C_METAL_DARK)
				b.cyl(2.2, 2.2, 3.0, Vector3(wx, 11.5, wz), C_METAL, 8)
				b.cyl(0.0, 2.4, 1.2, Vector3(wx, 13.6, wz), C_SNOW, 8)
	# 보급로 끝 터널(지도 밖)
	var wr := meters(w.bounds, sq)
	var tx: float = wr[1] + 6.0
	b.box(Vector3(5.0, 10.0, 34.0), Vector3(tx, 5.0, 8.0), C_WALL_2)
	b.box(Vector3(0.1, 6.0, 16.0), Vector3(tx - 2.55, 3.0, 8.0), Color("1c1f24"))
	b.box(Vector3(5.4, 0.3, 34.4), Vector3(tx, 10.15, 8.0), C_SNOW)
	b.cyl(0.0, 45.0, 32.0, Vector3(tx + 40.0, 14.0, 8.0), C_MOUNTAIN, 6)
	b.cyl(0.0, 16.0, 10.0, Vector3(tx + 40.0, 25.0, 8.0), C_SNOW, 6)


static func _jet_plane(b: Batch, p: Vector3) -> void:
	b.box(Vector3(8.0, 1.2, 1.3), p + Vector3(0, 1.6, 0), C_METAL)
	b.cyl(0.0, 0.62, 1.6, p + Vector3(4.6, 1.6, 0), C_METAL_DARK, 6, Vector3(0, 0, -PI / 2.0))
	b.box(Vector3(2.6, 0.12, 7.0), p + Vector3(0.2, 1.5, 0), C_METAL_DARK)
	b.box(Vector3(1.2, 1.8, 0.12), p + Vector3(-3.4, 2.9, 0), C_METAL_DARK)
	b.box(Vector3(1.2, 0.1, 2.8), p + Vector3(-3.4, 1.7, 0), C_METAL_DARK)
	b.box(Vector3(1.4, 0.5, 0.8), p + Vector3(2.2, 2.4, 0), C_GLASS)
	for wz in [-0.8, 0.8]:
		b.cyl(0.2, 0.2, 1.0, p + Vector3(1.5, 0.5, wz), C_BOOT, 6)
	b.box(Vector3(7.6, 0.08, 1.0), p + Vector3(0, 2.25, 0), C_SNOW)


static func _parked_plow(b: Batch, p: Vector3) -> void:
	b.box(Vector3(2.2, 1.6, 4.5), p + Vector3(0, 1.3, 0), Color("e8962c"))
	b.box(Vector3(2.0, 1.2, 1.8), p + Vector3(0, 2.6, 1.0), Color("e8962c"))
	b.box(Vector3(1.9, 0.6, 0.06), p + Vector3(0, 2.8, 0.08), C_GLASS)
	b.box(Vector3(3.2, 0.9, 0.15), p + Vector3(0, 0.55, -2.8), Color("f2c230"))
	for wz in [-1.4, 1.4]:
		for sx in [-1.1, 1.1]:
			b.cyl(0.55, 0.55, 0.45, p + Vector3(sx, 0.55, wz), C_BOOT, 8, Vector3(0, 0, PI / 2.0))
	b.box(Vector3(2.0, 0.1, 4.3), p + Vector3(0, 2.15, -0.4), C_SNOW)


## 나무(구역 · 건물에서 떨어진 바깥) + 먼 산.
static func _background(b: Batch, w: Dictionary, sq: float) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	var wr := meters(w.bounds, sq)
	var blocked := []
	for p in w.plots:
		blocked.append(meters(p.rect, sq))
	for bd in w.buildings:
		blocked.append(meters(bd.rect, sq))
	var placed := 0
	var guard := 0
	while placed < 170 and guard < 6000:
		guard += 1
		var tx := rng.randf_range(wr[0] - 50.0, wr[1] + 30.0)
		var tz := rng.randf_range(wr[2] - 50.0, wr[3] + 50.0)
		var ok := true
		for r in blocked:
			if tx > r[0] - 4.0 and tx < r[1] + 4.0 and tz > r[2] - 4.0 and tz < r[3] + 4.0:
				ok = false
				break
		if not ok:
			continue
		tree(b, Vector3(tx, 0.2, tz), rng.randf_range(0.9, 1.9))
		placed += 1
	var cx: float = (wr[0] + wr[1]) * 0.5
	var cz: float = (wr[2] + wr[3]) * 0.5
	for k in range(13):
		var ang := TAU * k / 13.0 + 0.2
		var d := rng.randf_range(190.0, 240.0)
		var mx: float = cx + sin(ang) * d * 1.2
		var mz: float = cz + cos(ang) * d * 0.8
		var mh := rng.randf_range(30.0, 55.0)
		var mr := rng.randf_range(40.0, 60.0)
		b.cyl(0.0, mr, mh, Vector3(mx, mh * 0.5 - 2.0, mz), C_MOUNTAIN, 5)
		b.cyl(0.0, mr * 0.35, mh * 0.35, Vector3(mx, mh * 0.825 - 2.0, mz), C_SNOW, 5)
