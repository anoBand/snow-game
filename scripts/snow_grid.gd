class_name SnowGrid
extends RefCounted
## 부대 전체 눈 높이 격자 (렌더링과 분리된 순수 로직).
## 꼭짓점마다 눈 깊이(m)를 저장한다. 꼭짓점 하나가 cell x cell 넓이를 대표한다.
## 지도는 square(8m) 칸으로 나뉘고, 칸들이 모여 구역(plot)이 된다.
## mask: 0 = 열린 구역(걸을 수 있고 치우는 곳), 1 = 버리는 곳(아직 안 연 구역, 울타리 밖), 2 = 건물.

const MASK_ROAD := 0
const MASK_DUMP := 1
const MASK_SOLID := 2
const REPOSE_SLOPE := 0.85 ## 눈 더미가 버틸 수 있는 최대 기울기(약 40도)
const CH := 32 ## 화면 묶음(청크) 한 변의 칸 수

var square: float
var cell: float
var per: int ## 한 칸(square)에 들어가는 cell 수
var sq_i0: int
var sq_j0: int
var sq_w: int
var sq_h: int
var x_min: float
var z_min: float
var nx: int
var nz: int
var max_depth: float
var pile_max: float
var clear_depth: float

var depths := PackedFloat32Array()
var mask := PackedByteArray()
var sq_plot := PackedInt32Array() ## 칸 → 구역 번호(-1 없음)
var sq_building := PackedByteArray()
var plots: Array = [] ## [{id, name, kind, rect, area, vx0, vx1, vz0, vz1}]
var plot_open := PackedByteArray()
var cnx: int
var cnz: int
var dirty := PackedByteArray()
var _plot_ids: Dictionary = {}


## 지도 데이터(balance.world)로 만든다. open_ids = 열려 있는 구역 id들.
func setup_world(w: Dictionary, pile: Dictionary, open_ids: Array, seed_value: int = 1887) -> void:
	square = float(w.square)
	cell = float(w.cell)
	per = int(round(square / cell))
	var b: Array = w.bounds
	sq_i0 = int(b[0])
	sq_j0 = int(b[2])
	sq_w = int(b[1]) - sq_i0 + 1
	sq_h = int(b[3]) - sq_j0 + 1
	x_min = sq_i0 * square
	z_min = sq_j0 * square
	nx = sq_w * per + 1
	nz = sq_h * per + 1
	max_depth = float(w.max_depth)
	clear_depth = float(w.clear_depth)
	pile_max = float(pile.max_height)
	cnx = (nx - 1 + CH - 1) / CH
	cnz = (nz - 1 + CH - 1) / CH
	dirty.resize(cnx * cnz)
	dirty.fill(1)

	sq_plot.resize(sq_w * sq_h)
	sq_plot.fill(-1)
	sq_building.resize(sq_w * sq_h)
	sq_building.fill(0)
	for bd in w.get("buildings", []):
		var r: Array = bd.rect
		for j in range(int(r[2]), int(r[3]) + 1):
			for i in range(int(r[0]), int(r[1]) + 1):
				var k := _sq_index(i, j)
				if k >= 0:
					sq_building[k] = 1
	plots = []
	_plot_ids = {}
	var kinds: Dictionary = w.kinds
	for p in w.plots:
		var r: Array = p.rect
		var idx := plots.size()
		var info := {
			"id": str(p.id), "name": str(p.name), "kind": str(p.kind), "rect": r,
			"area": (int(r[1]) - int(r[0]) + 1) * (int(r[3]) - int(r[2]) + 1) * square * square,
			"vx0": (int(r[0]) - sq_i0) * per, "vx1": (int(r[1]) + 1 - sq_i0) * per,
			"vz0": (int(r[2]) - sq_j0) * per, "vz1": (int(r[3]) + 1 - sq_j0) * per,
			"depth": float(kinds[str(p.kind)].depth),
		}
		plots.append(info)
		_plot_ids[info.id] = idx
		for j in range(int(r[2]), int(r[3]) + 1):
			for i in range(int(r[0]), int(r[1]) + 1):
				var k := _sq_index(i, j)
				if k >= 0:
					sq_plot[k] = idx
	plot_open.resize(plots.size())
	plot_open.fill(0)
	for id in open_ids:
		if _plot_ids.has(str(id)):
			plot_open[_plot_ids[str(id)]] = 1

	depths.resize(nx * nz)
	mask.resize(nx * nz)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var outside: float = float(w.outside_depth)
	for iz in range(nz):
		var sz := mini(iz / per, sq_h - 1)
		for ix in range(nx):
			var i := iz * nx + ix
			var sx := mini(ix / per, sq_w - 1)
			var k := sz * sq_w + sx
			var d := outside
			if sq_building[k] == 1:
				d = 0.0
			elif sq_plot[k] >= 0:
				d = float(plots[sq_plot[k]].depth)
			if d > 0.0:
				d = maxf(0.0, d + rng.randf_range(-0.2, 0.2) * d)
			depths[i] = d
			mask[i] = _vertex_mask(ix, iz)


# ---------- 칸 · 구역 ----------

func _sq_index(i: int, j: int) -> int:
	var a := i - sq_i0
	var b := j - sq_j0
	if a < 0 or b < 0 or a >= sq_w or b >= sq_h:
		return -1
	return b * sq_w + a


## 칸(전역 번호 i, j)이 걸을 수 있는지(열린 구역).
func square_walkable(i: int, j: int) -> bool:
	var k := _sq_index(i, j)
	if k < 0:
		return false
	var p := sq_plot[k]
	return p >= 0 and plot_open[p] == 1


func square_plot(i: int, j: int) -> int:
	var k := _sq_index(i, j)
	return sq_plot[k] if k >= 0 else -1


func square_building(i: int, j: int) -> bool:
	var k := _sq_index(i, j)
	return k >= 0 and sq_building[k] == 1


func plot_index(id: String) -> int:
	return int(_plot_ids.get(id, -1))


## (x, z)가 들어 있는 구역 번호(없으면 -1).
func plot_at(x: float, z: float) -> int:
	return square_plot(int(floor(x / square)), int(floor(z / square)))


func is_open(p: int) -> bool:
	return p >= 0 and p < plot_open.size() and plot_open[p] == 1


## 꼭짓점이 닿은 칸들(경계에 있으면 2~4개)을 보고 정한다. 열린 구역에 닿으면 도로가 우선.
func _vertex_mask(ix: int, iz: int) -> int:
	var sx := ix / per
	var sz := iz / per
	var on_x := ix % per == 0
	var on_z := iz % per == 0
	var solid := false
	for a in ([sx - 1, sx] if on_x else [sx]):
		for b in ([sz - 1, sz] if on_z else [sz]):
			if a < 0 or b < 0 or a >= sq_w or b >= sq_h:
				continue
			var k: int = b * sq_w + a
			var p := sq_plot[k]
			if p >= 0 and plot_open[p] == 1:
				return MASK_ROAD
			if sq_building[k] == 1:
				solid = true
	return MASK_SOLID if solid else MASK_DUMP


## 구역을 연다(닫는다). 그 구역 꼭짓점(경계 포함)의 mask를 다시 계산한다.
func set_open(p: int, open: bool) -> void:
	plot_open[p] = 1 if open else 0
	var info: Dictionary = plots[p]
	for iz in range(int(info.vz0), int(info.vz1) + 1):
		for ix in range(int(info.vx0), int(info.vx1) + 1):
			mask[iz * nx + ix] = _vertex_mask(ix, iz)
	_mark(int(info.vx0), int(info.vx1), int(info.vz0), int(info.vz1))


## 구역의 꼭짓점 번호들(경계 포함).
func plot_vertices(p: int) -> PackedInt32Array:
	var info: Dictionary = plots[p]
	var out := PackedInt32Array()
	for iz in range(int(info.vz0), int(info.vz1) + 1):
		for ix in range(int(info.vx0), int(info.vx1) + 1):
			out.append(iz * nx + ix)
	return out


## 구역에서 clear_depth보다 얕아진 꼭짓점 비율.
func plot_clear_ratio(p: int) -> float:
	var info: Dictionary = plots[p]
	var n := 0
	var total := 0
	for iz in range(int(info.vz0), int(info.vz1) + 1):
		var row := iz * nx
		for ix in range(int(info.vx0), int(info.vx1) + 1):
			total += 1
			if depths[row + ix] < clear_depth:
				n += 1
	return float(n) / float(total) if total > 0 else 0.0


func plot_liters(p: int) -> float:
	var info: Dictionary = plots[p]
	var s := 0.0
	for iz in range(int(info.vz0), int(info.vz1) + 1):
		for ix in range(int(info.vx0), int(info.vx1) + 1):
			s += depths[iz * nx + ix]
	return s * liters_per_meter()


## 개통한 구역은 후임이 조금씩 치운다.
func maintain(p: int, amount: float) -> void:
	var info: Dictionary = plots[p]
	for iz in range(int(info.vz0), int(info.vz1) + 1):
		for ix in range(int(info.vx0), int(info.vx1) + 1):
			var i := iz * nx + ix
			if mask[i] == MASK_ROAD and depths[i] > 0.0:
				depths[i] = maxf(0.0, depths[i] - amount)
	_mark(int(info.vx0), int(info.vx1), int(info.vz0), int(info.vz1))


func mark_plot_dirty(p: int) -> void:
	var info: Dictionary = plots[p]
	_mark(int(info.vx0), int(info.vx1), int(info.vz0), int(info.vz1))


# ---------- 화면 묶음(청크) 변경 표시 ----------

func _mark(ix0: int, ix1: int, iz0: int, iz1: int) -> void:
	var cx0 := clampi((ix0 - 1) / CH if ix0 > 0 else 0, 0, cnx - 1)
	var cx1 := clampi(ix1 / CH, 0, cnx - 1)
	var cz0 := clampi((iz0 - 1) / CH if iz0 > 0 else 0, 0, cnz - 1)
	var cz1 := clampi(iz1 / CH, 0, cnz - 1)
	for cz in range(cz0, cz1 + 1):
		for cx in range(cx0, cx1 + 1):
			dirty[cz * cnx + cx] = 1


func mark_all_dirty() -> void:
	dirty.fill(1)


## 바뀐 묶음 번호들을 돌려주고 표시를 지운다(최대 limit개).
func take_dirty(limit: int = 1 << 30) -> PackedInt32Array:
	var out := PackedInt32Array()
	for c in range(dirty.size()):
		if dirty[c] == 1:
			dirty[c] = 0
			out.append(c)
			if out.size() >= limit:
				break
	return out


# ---------- 위치 ----------

## 꼭짓점 하나에 깊이 1m가 쌓였을 때의 부피(L).
func liters_per_meter() -> float:
	return cell * cell * 1000.0


func contains(x: float, z: float) -> bool:
	return x >= x_min and x <= x_min + (nx - 1) * cell and z >= z_min and z <= z_min + (nz - 1) * cell


func index_of(x: float, z: float) -> int:
	if not contains(x, z):
		return -1
	var ix := int(round((x - x_min) / cell))
	var iz := int(round((z - z_min) / cell))
	return iz * nx + ix


func mask_at(x: float, z: float) -> int:
	var i := index_of(x, z)
	return int(mask[i]) if i >= 0 else MASK_DUMP


func is_dump(x: float, z: float) -> bool:
	return mask_at(x, z) == MASK_DUMP


func is_solid(x: float, z: float) -> bool:
	return mask_at(x, z) == MASK_SOLID


func depth_at_index(ix: int, iz: int) -> float:
	ix = clampi(ix, 0, nx - 1)
	iz = clampi(iz, 0, nz - 1)
	return depths[iz * nx + ix]


## 겉보기 높이(쌍선형 보간).
func height_at(x: float, z: float) -> float:
	var fx := (x - x_min) / cell
	var fz := (z - z_min) / cell
	var ix := int(floor(fx))
	var iz := int(floor(fz))
	var tx := fx - ix
	var tz := fz - iz
	var h00 := depth_at_index(ix, iz)
	var h10 := depth_at_index(ix + 1, iz)
	var h01 := depth_at_index(ix, iz + 1)
	var h11 := depth_at_index(ix + 1, iz + 1)
	return lerpf(lerpf(h00, h10, tx), lerpf(h01, h11, tx), tz)


## 시선 광선과 눈(또는 맨땅 y=0)의 첫 교차점. 건물에 막히면 안 맞음. 멀수록 걸음을 크게 한다.
## 반환: {hit, pos, zone(격자 안인지), dump(버리는 곳인지)}
func raycast(origin: Vector3, dir: Vector3, max_dist: float) -> Dictionary:
	var t := 0.0
	var prev := origin
	while t <= max_dist:
		var p := origin + dir * t
		var inside := contains(p.x, p.z)
		if inside and p.y < 9.0 and mask_at(p.x, p.z) == MASK_SOLID:
			return {"hit": false, "blocked": true}
		var ground := height_at(p.x, p.z) if inside else 0.0
		if p.y <= ground:
			var a := prev
			var b := p
			for _k in range(8):
				var m := (a + b) * 0.5
				var gm := height_at(m.x, m.z) if contains(m.x, m.z) else 0.0
				if m.y <= gm:
					b = m
				else:
					a = m
			var in_grid := contains(b.x, b.z)
			var mk := mask_at(b.x, b.z)
			if mk == MASK_SOLID:
				return {"hit": false, "blocked": true}
			return {"hit": true, "pos": b, "zone": in_grid, "dump": in_grid and mk == MASK_DUMP}
		prev = p
		t += maxf(0.04, t * 0.02)
	return {"hit": false}


func _bbox(cx: float, cz: float, r: float) -> Array:
	return [
		maxi(0, int(floor((cx - r - x_min) / cell))),
		mini(nx - 1, int(ceil((cx + r - x_min) / cell))),
		maxi(0, int(floor((cz - r - z_min) / cell))),
		mini(nz - 1, int(ceil((cz + r - z_min) / cell))),
	]


# ---------- 눈 다루기 ----------

## 원 범위에서 눈을 담는다(열린 구역 꼭짓점만). 반환: 담은 양(L), max_l을 넘지 않는다.
## 범위 안에 꼭짓점이 없으면 가장 가까운 꼭짓점에서 담는다(격자가 성길 때).
func scoop(cx: float, cz: float, radius: float, depth: float, max_l: float) -> float:
	if max_l <= 0.0:
		return 0.0
	var idx := PackedInt32Array()
	var want := PackedFloat32Array()
	var total := 0.0
	var bb := _bbox(cx, cz, radius)
	var nearest := -1
	var nearest_d := INF
	for iz in range(bb[2], bb[3] + 1):
		for ix in range(bb[0], bb[1] + 1):
			var i: int = iz * nx + ix
			if mask[i] != MASK_ROAD:
				continue
			var dx: float = x_min + ix * cell - cx
			var dz: float = z_min + iz * cell - cz
			var d := sqrt(dx * dx + dz * dz)
			if d < nearest_d and depths[i] > 0.0:
				nearest_d = d
				nearest = i
			if d > radius:
				continue
			var w := 1.0 - 0.5 * (d / radius) * (d / radius)
			var amount := minf(depths[i], depth * w)
			if amount <= 0.0:
				continue
			idx.append(i)
			want.append(amount)
			total += amount
	if total <= 0.0 and nearest >= 0 and nearest_d <= radius + cell * 0.75:
		idx.append(nearest)
		var a := minf(depths[nearest], depth * 0.6)
		want.append(a)
		total = a
	_mark(bb[0], bb[1], bb[2], bb[3])
	return _take(idx, want, total, max_l)


func _take(idx: PackedInt32Array, want: PackedFloat32Array, total: float, max_l: float) -> float:
	if total <= 0.0:
		return 0.0
	var lpm := liters_per_meter()
	var scale := 1.0
	if total * lpm > max_l:
		scale = max_l / (total * lpm)
	var removed := 0.0
	for k in range(idx.size()):
		var take := want[k] * scale
		depths[idx[k]] = maxf(0.0, depths[idx[k]] - take)
		removed += take
	return removed * lpm


## 날(넉가래 · 제설차)이 지나간 직사각형의 열린 구역 눈을 모두 걷어 낸다.
## c = 가운데, dir = 앞 방향(xz, 단위 벡터), width = 날 폭, length = 앞뒤 길이. 반환: 걷어 낸 양(L) ≤ max_l.
func sweep(c: Vector2, dir: Vector2, width: float, length: float, max_l: float) -> float:
	if max_l <= 0.0:
		return 0.0
	var perp := Vector2(-dir.y, dir.x)
	var r := sqrt(width * width + length * length) * 0.5 + cell
	var bb := _bbox(c.x, c.y, r)
	var idx := PackedInt32Array()
	var want := PackedFloat32Array()
	var total := 0.0
	for iz in range(bb[2], bb[3] + 1):
		for ix in range(bb[0], bb[1] + 1):
			var i: int = iz * nx + ix
			if mask[i] != MASK_ROAD or depths[i] <= 0.0:
				continue
			var rel := Vector2(x_min + ix * cell - c.x, z_min + iz * cell - c.y)
			if absf(rel.dot(dir)) > length * 0.5 or absf(rel.dot(perp)) > width * 0.5:
				continue
			idx.append(i)
			want.append(depths[i])
			total += depths[i]
	_mark(bb[0], bb[1], bb[2], bb[3])
	return _take(idx, want, total, max_l)


## 쌓기. to_dump면 버리는 곳에(더미, 무너짐), 아니면 열린 구역에(제설차가 옆으로 뿌린 눈 둑).
## 반환: 실제로 쌓은 양(L). 자리가 없으면 범위를 넓힌다.
func deposit(cx: float, cz: float, liters: float, radius: float, to_dump: bool = true) -> float:
	var lpm := liters_per_meter()
	var remaining := liters / lpm
	var placed_total := 0.0
	var r := maxf(radius, cell * 1.01)
	var cap := pile_max if to_dump else max_depth * 1.5
	var want_mask := MASK_DUMP if to_dump else MASK_ROAD
	var last_bb: Array = []
	for _attempt in range(8):
		var idx := PackedInt32Array()
		var weight := PackedFloat32Array()
		var wsum := 0.0
		var bb := _bbox(cx, cz, r)
		last_bb = bb
		for iz in range(bb[2], bb[3] + 1):
			for ix in range(bb[0], bb[1] + 1):
				var i: int = iz * nx + ix
				if mask[i] != want_mask or depths[i] >= cap:
					continue
				var dx: float = x_min + ix * cell - cx
				var dz: float = z_min + iz * cell - cz
				var d := sqrt(dx * dx + dz * dz)
				if d > r:
					continue
				var w := 1.0 - 0.7 * (d / r) * (d / r)
				idx.append(i)
				weight.append(w)
				wsum += w
		if wsum > 0.0:
			var placed := 0.0
			for k in range(idx.size()):
				var i := idx[k]
				var add := minf(remaining * weight[k] / wsum, cap - depths[i])
				depths[i] += add
				placed += add
			remaining -= placed
			placed_total += placed
			if remaining <= 1e-6:
				break
		r += maxf(0.5, cell * 2.0)
	if to_dump:
		_slump(cx, cz, r + cell * 3.0)
	else:
		_mark(last_bb[0], last_bb[1], last_bb[2], last_bb[3])
	return placed_total * lpm


## 너무 가파른 더미를 옆으로 흘려 보낸다(버리는 곳 안에서만, 부피 보존).
func _slump(cx: float, cz: float, radius: float) -> void:
	var max_diff := REPOSE_SLOPE * cell
	var bb := _bbox(cx, cz, radius)
	var offsets := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	for _iter in range(6):
		for iz in range(bb[2], bb[3] + 1):
			for ix in range(bb[0], bb[1] + 1):
				var i: int = iz * nx + ix
				if mask[i] != MASK_DUMP:
					continue
				for o in offsets:
					var jx: int = ix + o.x
					var jz: int = iz + o.y
					if jx < 0 or jz < 0 or jx >= nx or jz >= nz:
						continue
					var j := jz * nx + jx
					if mask[j] != MASK_DUMP:
						continue
					var diff := depths[i] - depths[j]
					if diff > max_diff:
						var move := (diff - max_diff) * 0.25
						depths[i] -= move
						depths[j] += move
	_mark(bb[0], bb[1], bb[2], bb[3])


## 비행기 엔진 바람. 부채꼴(origin에서 dir 방향, reach, 반각 half_angle) 안의 열린 구역 눈을 amount(m)씩 날려
## throw만큼 앞에 떨어뜨린다. 버리는 곳에 떨어지면 dumped(코인), 열린 구역이면 그 자리에 쌓이고,
## 건물에 부딪히거나 지도 밖이면 사라진다.
## 반환: {"dumped": L, "moved": L, "lost": L, "points": [떨어진 버리는 곳 지점(코인 표시용)]}
func blow(origin: Vector2, dir: Vector2, reach: float, half_angle: float, amount: float, throw: float) -> Dictionary:
	var lpm := liters_per_meter()
	var cos_half := cos(half_angle)
	var bb := _bbox(origin.x, origin.y, reach)
	var bins := {} ## 떨어지는 곳(1.5m 칸) → [x합, z합, 깊이합, 개수]
	var lost := 0.0
	var moved := 0.0
	for iz in range(bb[2], bb[3] + 1):
		for ix in range(bb[0], bb[1] + 1):
			var i: int = iz * nx + ix
			if mask[i] != MASK_ROAD or depths[i] <= 0.0:
				continue
			var p := Vector2(x_min + ix * cell, z_min + iz * cell)
			var rel := p - origin
			var d := rel.length()
			if d > reach or d < 0.3:
				continue
			if rel.dot(dir) / d < cos_half:
				continue
			var take := minf(depths[i], amount * (1.0 - 0.5 * d / reach))
			if take <= 0.0:
				continue
			depths[i] -= take
			var land := p + dir * throw * (1.0 - 0.25 * d / reach)
			if not contains(land.x, land.y) or mask_at(land.x, land.y) == MASK_SOLID:
				lost += take
				continue
			var key := Vector2i(int(floor(land.x / 1.5)), int(floor(land.y / 1.5)))
			var acc: Array = bins.get(key, [0.0, 0.0, 0.0, 0])
			acc[0] += land.x
			acc[1] += land.y
			acc[2] += take
			acc[3] += 1
			bins[key] = acc
	_mark(bb[0], bb[1], bb[2], bb[3])
	var dumped := 0.0
	var points := []
	for key in bins:
		var acc: Array = bins[key]
		var lx: float = acc[0] / acc[3]
		var lz: float = acc[1] / acc[3]
		var liters: float = acc[2] * lpm
		if mask_at(lx, lz) == MASK_DUMP:
			dumped += deposit(lx, lz, liters, 0.9, true)
			points.append(Vector2(lx, lz))
		else:
			moved += deposit(lx, lz, liters, 0.9, false)
	return {"dumped": dumped, "moved": moved, "lost": lost * lpm, "points": points}


## 인공 태양: 원 범위의 눈을 녹인다(열린 구역 + 버린 더미도). 반환: 녹인 열린 구역 눈의 양(L) — 코인은 이것만.
func melt(cx: float, cz: float, radius: float, amount: float) -> float:
	var lpm := liters_per_meter()
	var bb := _bbox(cx, cz, radius)
	var road_melted := 0.0
	for iz in range(bb[2], bb[3] + 1):
		for ix in range(bb[0], bb[1] + 1):
			var i: int = iz * nx + ix
			if depths[i] <= 0.0 or mask[i] == MASK_SOLID:
				continue
			var dx: float = x_min + ix * cell - cx
			var dz: float = z_min + iz * cell - cz
			var d := sqrt(dx * dx + dz * dz)
			if d > radius:
				continue
			var take := minf(depths[i], amount * (1.0 - 0.6 * (d / radius) * (d / radius)))
			depths[i] -= take
			if mask[i] == MASK_ROAD:
				road_melted += take
	_mark(bb[0], bb[1], bb[2], bb[3])
	return road_melted * lpm


## 눈보라가 몰린다(폭설 경보): 열린 구역의 원 범위에 눈이 다시 쌓인다.
func drift(cx: float, cz: float, radius: float, depth: float) -> void:
	var bb := _bbox(cx, cz, radius)
	for iz in range(bb[2], bb[3] + 1):
		for ix in range(bb[0], bb[1] + 1):
			var i: int = iz * nx + ix
			if mask[i] != MASK_ROAD:
				continue
			var dx: float = x_min + ix * cell - cx
			var dz: float = z_min + iz * cell - cz
			var d := sqrt(dx * dx + dz * dz)
			if d > radius:
				continue
			var w := 1.0 - 0.6 * (d / radius) * (d / radius)
			depths[i] = minf(max_depth, depths[i] + depth * w)
	_mark(bb[0], bb[1], bb[2], bb[3])


## 눈이 내린다: 주어진 꼭짓점들(아직 개통 안 한 열린 구역)에 amount(m)씩.
func snowfall_on(idx: PackedInt32Array, amount: float) -> void:
	for i in idx:
		if depths[i] < max_depth:
			depths[i] = minf(max_depth, depths[i] + amount)


func total_liters() -> float:
	var s := 0.0
	for d in depths:
		s += d
	return s * liters_per_meter()


## 가까운 버리는 곳 쪽 방향(xz 단위 벡터, 4방향 중). 없으면 Vector2.ZERO. 제설차가 눈을 어느 쪽으로 뿌릴지 정한다.
func nearest_dump_dir(x: float, z: float, max_d: float = 24.0) -> Vector2:
	var best := INF
	var out := Vector2.ZERO
	for d in [Vector2(1, 0), Vector2(-1, 0), Vector2(0, 1), Vector2(0, -1)]:
		var t := cell
		while t <= max_d and t < best:
			var px: float = x + d.x * t
			var pz: float = z + d.y * t
			if not contains(px, pz):
				break
			var m := mask_at(px, pz)
			if m == MASK_DUMP:
				best = t
				out = d
				break
			if m == MASK_SOLID:
				break
			t += cell
	return out
