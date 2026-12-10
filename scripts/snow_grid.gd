class_name SnowGrid
extends RefCounted
## 눈 높이 격자 (렌더링과 분리된 순수 로직).
## 꼭짓점마다 눈 깊이(m)를 저장한다. 꼭짓점 하나가 cell x cell 넓이를 대표한다.
## 도로(치우는 곳) = road 직사각형, 그 바깥에 붙은 띠(dump_sides) = 적재 구역(버리는 곳).

var x_min: float ## 격자 원점(적재 구역 포함)
var z_min: float
var cell: float
var nx: int
var nz: int
var road_x_min: float
var road_x_max: float
var road_z_min: float
var road_z_max: float
var max_depth: float
var pile_max: float
var clear_depth: float

var depths := PackedFloat32Array()
var dump_mask := PackedByteArray()
var road_count := 0

const REPOSE_SLOPE := 0.85 ## 눈 더미가 버틸 수 있는 최대 기울기(약 40도)
const EPS := 0.001


func setup(zone: Dictionary, pile: Dictionary, seed_value: int = 1887) -> void:
	cell = float(zone.cell)
	var r: Array = zone.road
	road_x_min = float(r[0])
	road_x_max = float(r[1])
	road_z_min = float(r[2])
	road_z_max = float(r[3])
	var dw: float = float(zone.get("dump_width", 0.0))
	var sides: Array = zone.get("dump_sides", [])
	x_min = road_x_min - (dw if sides.has("x-") else 0.0)
	var x_max := road_x_max + (dw if sides.has("x+") else 0.0)
	z_min = road_z_min - (dw if sides.has("z-") else 0.0)
	var z_max := road_z_max + (dw if sides.has("z+") else 0.0)
	max_depth = float(zone.max_depth)
	clear_depth = float(zone.clear_depth)
	pile_max = float(pile.max_height)
	nx = int(round((x_max - x_min) / cell)) + 1
	nz = int(round((z_max - z_min) / cell)) + 1
	depths.resize(nx * nz)
	dump_mask.resize(nx * nz)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var initial: float = float(zone.initial_depth)
	var noise: float = float(zone.depth_noise)
	road_count = 0
	for iz in range(nz):
		for ix in range(nx):
			var i := iz * nx + ix
			var dump := is_dump(x_min + ix * cell, z_min + iz * cell)
			dump_mask[i] = 1 if dump else 0
			if not dump:
				road_count += 1
			depths[i] = maxf(0.0, initial + rng.randf_range(-noise, noise))


## 꼭짓점 하나에 깊이 1m가 쌓였을 때의 부피(L).
func liters_per_meter() -> float:
	return cell * cell * 1000.0


## 도로 바깥이면 적재 구역(격자 안에서).
func is_dump(x: float, z: float) -> bool:
	return x < road_x_min - EPS or x > road_x_max + EPS or z < road_z_min - EPS or z > road_z_max + EPS


func contains(x: float, z: float) -> bool:
	return x >= x_min and x <= x_min + (nx - 1) * cell and z >= z_min and z <= z_min + (nz - 1) * cell


func index_of(x: float, z: float) -> int:
	if not contains(x, z):
		return -1
	var ix := int(round((x - x_min) / cell))
	var iz := int(round((z - z_min) / cell))
	return iz * nx + ix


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


## 시선 광선과 눈(또는 맨땅 y=0)의 첫 교차점. 멀수록 걸음을 크게 한다.
## 반환: {hit, pos, zone(격자 안인지), dump(적재 구역인지)}
func raycast(origin: Vector3, dir: Vector3, max_dist: float) -> Dictionary:
	var t := 0.0
	var prev := origin
	while t <= max_dist:
		var p := origin + dir * t
		var inside := contains(p.x, p.z)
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
			return {"hit": true, "pos": b, "zone": in_grid, "dump": in_grid and is_dump(b.x, b.z)}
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


## 원 범위에서 눈을 담는다(도로 꼭짓점만). 반환: 담은 양(L), max_l을 넘지 않는다.
func scoop(cx: float, cz: float, radius: float, depth: float, max_l: float) -> float:
	if max_l <= 0.0:
		return 0.0
	var idx := PackedInt32Array()
	var want := PackedFloat32Array()
	var total := 0.0
	var bb := _bbox(cx, cz, radius)
	for iz in range(bb[2], bb[3] + 1):
		for ix in range(bb[0], bb[1] + 1):
			var i: int = iz * nx + ix
			if dump_mask[i] == 1:
				continue
			var dx: float = x_min + ix * cell - cx
			var dz: float = z_min + iz * cell - cz
			var d := sqrt(dx * dx + dz * dz)
			if d > radius:
				continue
			var w := 1.0 - 0.5 * (d / radius) * (d / radius)
			var amount := minf(depths[i], depth * w)
			if amount <= 0.0:
				continue
			idx.append(i)
			want.append(amount)
			total += amount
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


## 날(넉가래 · 제설차)이 지나간 직사각형의 도로 눈을 모두 걷어 낸다.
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
			if dump_mask[i] == 1 or depths[i] <= 0.0:
				continue
			var rel := Vector2(x_min + ix * cell - c.x, z_min + iz * cell - c.y)
			if absf(rel.dot(dir)) > length * 0.5 or absf(rel.dot(perp)) > width * 0.5:
				continue
			idx.append(i)
			want.append(depths[i])
			total += depths[i]
	return _take(idx, want, total, max_l)


## 쌓기. to_dump면 적재 구역에(더미, 무너짐), 아니면 도로에(제설차가 옆으로 뿌린 눈 둑).
## 반환: 실제로 쌓은 양(L). 자리가 없으면 범위를 넓힌다.
func deposit(cx: float, cz: float, liters: float, radius: float, to_dump: bool = true) -> float:
	var lpm := liters_per_meter()
	var remaining := liters / lpm
	var placed_total := 0.0
	var r := maxf(radius, cell * 1.01)
	var cap := pile_max if to_dump else max_depth * 1.5
	var want_mask := 1 if to_dump else 0
	for _attempt in range(8):
		var idx := PackedInt32Array()
		var weight := PackedFloat32Array()
		var wsum := 0.0
		var bb := _bbox(cx, cz, r)
		for iz in range(bb[2], bb[3] + 1):
			for ix in range(bb[0], bb[1] + 1):
				var i: int = iz * nx + ix
				if dump_mask[i] != want_mask or depths[i] >= cap:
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
	return placed_total * lpm


## 너무 가파른 더미를 옆으로 흘려 보낸다(적재 구역 안에서만, 부피 보존).
func _slump(cx: float, cz: float, radius: float) -> void:
	var max_diff := REPOSE_SLOPE * cell
	var bb := _bbox(cx, cz, radius)
	var offsets := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	for _iter in range(6):
		for iz in range(bb[2], bb[3] + 1):
			for ix in range(bb[0], bb[1] + 1):
				var i: int = iz * nx + ix
				if dump_mask[i] == 0:
					continue
				for o in offsets:
					var jx: int = ix + o.x
					var jz: int = iz + o.y
					if jx < 0 or jz < 0 or jx >= nx or jz >= nz:
						continue
					var j := jz * nx + jx
					if dump_mask[j] == 0:
						continue
					var diff := depths[i] - depths[j]
					if diff > max_diff:
						var move := (diff - max_diff) * 0.25
						depths[i] -= move
						depths[j] += move


## 비행기 엔진 바람. 부채꼴(origin에서 dir 방향, reach, 반각 half_angle) 안의 도로 눈을 amount(m)씩 날려
## throw만큼 앞에 떨어뜨린다. 적재 구역에 떨어지면 dumped(코인), 도로면 그 자리에 쌓이고, 격자 밖이면 사라진다.
## 반환: {"dumped": L, "moved": L, "lost": L, "points": [떨어진 적재 구역 지점(코인 표시용)]}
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
			if dump_mask[i] == 1 or depths[i] <= 0.0:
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
			if not contains(land.x, land.y):
				lost += take
				continue
			var key := Vector2i(int(floor(land.x / 1.5)), int(floor(land.y / 1.5)))
			var acc: Array = bins.get(key, [0.0, 0.0, 0.0, 0])
			acc[0] += land.x
			acc[1] += land.y
			acc[2] += take
			acc[3] += 1
			bins[key] = acc
	var dumped := 0.0
	var points := []
	for key in bins:
		var acc: Array = bins[key]
		var lx: float = acc[0] / acc[3]
		var lz: float = acc[1] / acc[3]
		var liters: float = acc[2] * lpm
		if is_dump(lx, lz):
			dumped += deposit(lx, lz, liters, 0.9, true)
			points.append(Vector2(lx, lz))
		else:
			moved += deposit(lx, lz, liters, 0.9, false)
	return {"dumped": dumped, "moved": moved, "lost": lost * lpm, "points": points}


## 인공 태양: 원 범위의 눈을 녹인다(도로 + 적재 구역 더미도). 반환: 녹인 도로 눈의 양(L) — 코인은 이것만.
func melt(cx: float, cz: float, radius: float, amount: float) -> float:
	var lpm := liters_per_meter()
	var bb := _bbox(cx, cz, radius)
	var road_melted := 0.0
	for iz in range(bb[2], bb[3] + 1):
		for ix in range(bb[0], bb[1] + 1):
			var i: int = iz * nx + ix
			if depths[i] <= 0.0:
				continue
			var dx: float = x_min + ix * cell - cx
			var dz: float = z_min + iz * cell - cz
			var d := sqrt(dx * dx + dz * dz)
			if d > radius:
				continue
			var take := minf(depths[i], amount * (1.0 - 0.6 * (d / radius) * (d / radius)))
			depths[i] -= take
			if dump_mask[i] == 0:
				road_melted += take
	return road_melted * lpm


## 눈보라가 몰린다(폭설 경보): 도로의 원 범위에 눈이 다시 쌓인다.
func drift(cx: float, cz: float, radius: float, depth: float) -> void:
	var bb := _bbox(cx, cz, radius)
	for iz in range(bb[2], bb[3] + 1):
		for ix in range(bb[0], bb[1] + 1):
			var i: int = iz * nx + ix
			if dump_mask[i] == 1:
				continue
			var dx: float = x_min + ix * cell - cx
			var dz: float = z_min + iz * cell - cz
			var d := sqrt(dx * dx + dz * dz)
			if d > radius:
				continue
			var w := 1.0 - 0.6 * (d / radius) * (d / radius)
			depths[i] = minf(max_depth, depths[i] + depth * w)


## 눈이 내린다. amount = 이번에 쌓일 깊이(m). 반환: 도로에서 clear_depth보다 얕은 비율(진행도).
func snowfall(amount: float) -> float:
	var n := 0
	for i in range(depths.size()):
		var road := dump_mask[i] == 0
		var cap := max_depth if road else pile_max
		if depths[i] < cap:
			depths[i] = minf(cap, depths[i] + amount)
		if road and depths[i] < clear_depth:
			n += 1
	return float(n) / float(road_count) if road_count > 0 else 0.0


## 도로에서 clear_depth보다 얕아진 꼭짓점 비율.
func clear_ratio() -> float:
	if road_count == 0:
		return 0.0
	var n := 0
	for i in range(depths.size()):
		if dump_mask[i] == 0 and depths[i] < clear_depth:
			n += 1
	return float(n) / float(road_count)


## 도로에 남은 눈의 양(L).
func road_liters() -> float:
	var s := 0.0
	for i in range(depths.size()):
		if dump_mask[i] == 0:
			s += depths[i]
	return s * liters_per_meter()


func total_liters() -> float:
	var s := 0.0
	for d in depths:
		s += d
	return s * liters_per_meter()


## 가까운 적재 구역 쪽 방향(xz 단위 벡터). 없으면 Vector2.ZERO. 제설차가 눈을 어느 쪽으로 뿌릴지 정한다.
func nearest_dump_dir(x: float, z: float, sides: Array) -> Vector2:
	var best := INF
	var out := Vector2.ZERO
	for s in sides:
		var d := INF
		var v := Vector2.ZERO
		match s:
			"x-":
				d = x - road_x_min
				v = Vector2(-1, 0)
			"x+":
				d = road_x_max - x
				v = Vector2(1, 0)
			"z-":
				d = z - road_z_min
				v = Vector2(0, -1)
			"z+":
				d = road_z_max - z
				v = Vector2(0, 1)
		if d < best:
			best = d
			out = v
	return out
