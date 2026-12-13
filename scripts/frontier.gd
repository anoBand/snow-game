class_name Frontier
extends Node3D
## 열린 구역의 가장자리. 구역이 열릴 때마다 refresh()로 다시 만든다.
##   - 보이지 않는 벽: 열린 칸과 안 열린 칸(버리는 곳 · 건물) 사이 → 못 들어감
##   - 주황 말뚝 줄: 버리는 곳 쪽 경계(건물 쪽은 없음)
##   - 넓히기 표지판: 열린 구역에 붙은 닫힌 구역마다 하나. 보고 클릭하면 그 구역을 연다(코인).

var grid: SnowGrid
var signs: Array = [] ## [{plot, id, name, base: Vector3, node, label}]
var _nodes: Array = []
var _label_t := 0.0

const SIGN_RADIUS := 0.6
const SIGN_BOARD_Y := 1.2 ## 표지판 판 높이(바닥을 보고 버릴 때 걸리지 않게 판만 반응)
const SIGN_HEIGHT := 1.1
const LABEL_RANGE := 14.0


## 칸 (a, b)는 지도 안 번호(0부터). 걸을 수 있으면 true.
func _walk(a: int, b: int) -> bool:
	return grid.square_walkable(a + grid.sq_i0, b + grid.sq_j0)


func refresh() -> void:
	for n in _nodes:
		if is_instance_valid(n):
			if n.is_inside_tree():
				n.queue_free()
			else:
				n.free()
	_nodes = []
	signs = []
	var batch := WorldBuilder.Batch.new()
	var sq := grid.square
	var dirs := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	var plot_edges := {} ## 닫힌 구역 번호 → [[가운데, 바깥쪽(그 구역 쪽) 방향], ...]
	var walls := StaticBody3D.new()
	add_child(walls)
	_nodes.append(walls)
	for b in range(grid.sq_h):
		for a in range(grid.sq_w):
			if not _walk(a, b):
				continue
			var x0 := (a + grid.sq_i0) * sq
			var z0 := (b + grid.sq_j0) * sq
			for d in dirs:
				var na: int = a + d.x
				var nb: int = b + d.y
				if na >= 0 and nb >= 0 and na < grid.sq_w and nb < grid.sq_h and _walk(na, nb):
					continue
				# 경계선: 이 칸의 d쪽 변
				var mid := Vector3(x0 + sq * 0.5 + d.x * sq * 0.5, 0, z0 + sq * 0.5 + d.y * sq * 0.5)
				var along_x: bool = d.y != 0
				var out := Vector3(d.x, 0, d.y)
				# 벽(경계선 바로 바깥)
				var cs := CollisionShape3D.new()
				var sh := BoxShape3D.new()
				sh.size = Vector3(sq + 0.2, 4.0, 0.2) if along_x else Vector3(0.2, 4.0, sq + 0.2)
				cs.shape = sh
				cs.position = mid + out * 0.1 + Vector3(0, 2.0, 0)
				walls.add_child(cs)
				var building := grid.square_building(na + grid.sq_i0, nb + grid.sq_j0)
				if building:
					continue
				# 말뚝 + 줄
				var t := -sq * 0.5 + 1.0
				while t <= sq * 0.5 - 0.5:
					var p := mid + (Vector3(t, 0, 0) if along_x else Vector3(0, 0, t))
					batch.cyl(0.03, 0.035, 1.0, p + Vector3(0, 0.5, 0), WorldBuilder.C_POLE, 6)
					batch.cyl(0.03, 0.03, 0.14, p + Vector3(0, 0.95, 0), WorldBuilder.C_POLE_TIP, 6)
					t += 2.0
				batch.box(Vector3(sq, 0.02, 0.02) if along_x else Vector3(0.02, 0.02, sq), mid + Vector3(0, 0.75, 0), WorldBuilder.C_POLE)
				# 닫힌 구역이면 표지판 후보
				var np := grid.square_plot(na + grid.sq_i0, nb + grid.sq_j0)
				if np >= 0 and not grid.is_open(np):
					if not plot_edges.has(np):
						plot_edges[np] = []
					plot_edges[np].append([mid, out])
	_nodes.append_array(batch.flush(self))
	for p in plot_edges:
		_make_sign(int(p), plot_edges[p])


## 맞닿은 변들 가운데에 가장 가까운 변에 표지판.
func _make_sign(p: int, edges: Array) -> void:
	var avg := Vector3.ZERO
	for e in edges:
		avg += e[0]
	avg /= edges.size()
	var best: Array = edges[0]
	for e in edges:
		if (e[0] as Vector3).distance_to(avg) < (best[0] as Vector3).distance_to(avg):
			best = e
	var mid: Vector3 = best[0]
	var out: Vector3 = best[1]
	var base := mid - out * 0.35
	var node := Node3D.new()
	node.position = base
	add_child(node)
	_nodes.append(node)
	# 표지판이 열린 쪽(-out)을 본다
	node.rotation.y = atan2(out.x, out.z)
	var post := WorldBuilder.cylinder(node, 0.05, 0.05, 1.7, Vector3(0, 0.85, 0), WorldBuilder.C_METAL_DARK, 6)
	post.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	WorldBuilder.box(node, Vector3(1.1, 0.75, 0.06), Vector3(0, 1.75, -0.04), WorldBuilder.C_SIGN)
	WorldBuilder.box(node, Vector3(0.5, 0.1, 0.02), Vector3(0, 1.75, -0.08), WorldBuilder.C_BOOT)
	WorldBuilder.box(node, Vector3(0.1, 0.5, 0.02), Vector3(0, 1.75, -0.08), WorldBuilder.C_BOOT)
	var info: Dictionary = grid.plots[p]
	var l := WorldBuilder.label(node, str(info.name), Vector3(0, 2.45, 0), 44, Color("ffe7a8"))
	l.visible = false
	signs.append({"plot": p, "id": str(info.id), "name": str(info.name), "base": base, "node": node, "label": l})


func has_sign(plot_id: String) -> bool:
	for s in signs:
		if s.id == plot_id:
			return true
	return false


## 가까이 가야 표지판 이름이 보인다.
func _process(delta: float) -> void:
	_label_t -= delta
	if _label_t > 0.0:
		return
	_label_t = 0.25
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var cp := cam.global_position
	for s in signs:
		var l: Label3D = s.label
		if is_instance_valid(l):
			l.visible = (s.base as Vector3).distance_to(cp) < LABEL_RANGE
