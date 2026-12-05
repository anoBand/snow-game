class_name SnowGrid
extends RefCounted
## 눈 높이 격자 (렌더링과 분리된 순수 로직).
## 꼭짓점마다 눈 깊이(m)를 저장한다. 꼭짓점 하나가 cell x cell 넓이를 대표한다.
## 도로(치우는 곳)는 road_x_min~road_x_max, 그 양 끝 바깥이 적재 구역(버리는 곳, 건물 양옆).

var x_min: float ## 격자 원점(적재 구역 포함)
var z_min: float
var cell: float
var nx: int
var nz: int
var road_x_min: float
var road_x_max: float
var max_depth: float
var pile_max: float
var clear_depth: float

var depths := PackedFloat32Array()
var dump_mask := PackedByteArray()
var road_count := 0

const REPOSE_SLOPE := 0.85 ## 눈 더미가 버틸 수 있는 최대 기울기(약 40도)


func setup(zone: Dictionary, pile: Dictionary, seed_value: int = 1887) -> void:
	cell = float(zone.cell)
	road_x_min = float(zone.x_min)
	road_x_max = float(zone.x_max)
	var dw: float = float(zone.dump_width)
	x_min = road_x_min - dw
	z_min = float(zone.z_min)
	max_depth = float(zone.max_depth)
	clear_depth = float(zone.clear_depth)
	pile_max = float(pile.max_height)
	nx = int(round((road_x_max + dw - x_min) / cell)) + 1
	nz = int(round((float(zone.z_max) - z_min) / cell)) + 1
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
			var dump := is_dump_x(x_min + ix * cell)
			dump_mask[i] = 1 if dump else 0
			if not dump:
				road_count += 1
			depths[i] = maxf(0.0, initial + rng.randf_range(-noise, noise))


## 꼭짓점 하나에 깊이 1m가 쌓였을 때의 부피(L).
func liters_per_meter() -> float:
	return cell * cell * 1000.0


func is_dump_x(x: float) -> bool:
	return x < road_x_min - 0.001 or x > road_x_max + 0.001


func contains(x: float, z: float) -> bool:
	return x >= x_min and x <= x_min + (nx - 1) * cell and z >= z_min and z <= z_min + (nz - 1) * cell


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


## 시선 광선과 눈(또는 맨땅 y=0)의 첫 교차점.
## 반환: {hit, pos, zone(격자 안인지), dump(적재 구역인지)}
func raycast(origin: Vector3, dir: Vector3, max_dist: float) -> Dictionary:
	var step := 0.04
	var t := 0.0
	var prev := origin
	while t <= max_dist:
		var p := origin + dir * t
		var inside := contains(p.x, p.z)
		var ground := height_at(p.x, p.z) if inside else 0.0
		if p.y <= ground:
			# 이분법으로 다듬기
			var a := prev
			var b := p
			for _k in range(6):
				var m := (a + b) * 0.5
				var gm := height_at(m.x, m.z) if contains(m.x, m.z) else 0.0
				if m.y <= gm:
					b = m
				else:
					a = m
			return {"hit": true, "pos": b, "zone": inside, "dump": inside and is_dump_x(b.x)}
		prev = p
		t += step
	return {"hit": false}


## 원 범위에서 눈을 담는다(도로 꼭짓점만). 반환: 담은 양(L), max_l을 넘지 않는다.
func scoop(cx: float, cz: float, radius: float, depth: float, max_l: float) -> float:
	if max_l <= 0.0:
		return 0.0
	var idx := PackedInt32Array()
	var want := PackedFloat32Array()
	var total := 0.0
	var ix0 := maxi(0, int(floor((cx - radius - x_min) / cell)))
	var ix1 := mini(nx - 1, int(ceil((cx + radius - x_min) / cell)))
	var iz0 := maxi(0, int(floor((cz - radius - z_min) / cell)))
	var iz1 := mini(nz - 1, int(ceil((cz + radius - z_min) / cell)))
	for iz in range(iz0, iz1 + 1):
		for ix in range(ix0, ix1 + 1):
			var i := iz * nx + ix
			if dump_mask[i] == 1:
				continue
			var dx := x_min + ix * cell - cx
			var dz := z_min + iz * cell - cz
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


## 적재 구역에 눈을 쌓는다. 반환: 실제로 쌓은 양(L). 자리가 없으면 범위를 넓힌다.
func deposit(cx: float, cz: float, liters: float, radius: float) -> float:
	var lpm := liters_per_meter()
	var remaining := liters / lpm
	var placed_total := 0.0
	var r := radius
	for _attempt in range(8):
		var idx := PackedInt32Array()
		var weight := PackedFloat32Array()
		var wsum := 0.0
		var ix0 := maxi(0, int(floor((cx - r - x_min) / cell)))
		var ix1 := mini(nx - 1, int(ceil((cx + r - x_min) / cell)))
		var iz0 := maxi(0, int(floor((cz - r - z_min) / cell)))
		var iz1 := mini(nz - 1, int(ceil((cz + r - z_min) / cell)))
		for iz in range(iz0, iz1 + 1):
			for ix in range(ix0, ix1 + 1):
				var i := iz * nx + ix
				if dump_mask[i] == 0 or depths[i] >= pile_max:
					continue
				var dx := x_min + ix * cell - cx
				var dz := z_min + iz * cell - cz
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
				var add := minf(remaining * weight[k] / wsum, pile_max - depths[i])
				depths[i] += add
				placed += add
			remaining -= placed
			placed_total += placed
			if remaining <= 1e-6:
				break
		r += 0.5
	_slump(cx, cz, r + cell * 3.0)
	return placed_total * lpm


## 너무 가파른 더미를 옆으로 흘려 보낸다(적재 구역 안에서만, 부피 보존).
func _slump(cx: float, cz: float, radius: float) -> void:
	var max_diff := REPOSE_SLOPE * cell
	var ix0 := maxi(0, int(floor((cx - radius - x_min) / cell)))
	var ix1 := mini(nx - 1, int(ceil((cx + radius - x_min) / cell)))
	var iz0 := maxi(0, int(floor((cz - radius - z_min) / cell)))
	var iz1 := mini(nz - 1, int(ceil((cz + radius - z_min) / cell)))
	var offsets := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	for _iter in range(6):
		for iz in range(iz0, iz1 + 1):
			for ix in range(ix0, ix1 + 1):
				var i := iz * nx + ix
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


## 눈이 내린다. amount = 이번에 쌓일 깊이(m).
func snowfall(amount: float) -> void:
	for i in range(depths.size()):
		var cap := pile_max if dump_mask[i] == 1 else max_depth
		if depths[i] < cap:
			depths[i] = minf(cap, depths[i] + amount)


## 눈보라가 몰린다(폭설 경보): 도로의 원 범위에 눈이 다시 쌓인다.
func drift(cx: float, cz: float, radius: float, depth: float) -> void:
	var ix0 := maxi(0, int(floor((cx - radius - x_min) / cell)))
	var ix1 := mini(nx - 1, int(ceil((cx + radius - x_min) / cell)))
	var iz0 := maxi(0, int(floor((cz - radius - z_min) / cell)))
	var iz1 := mini(nz - 1, int(ceil((cz + radius - z_min) / cell)))
	for iz in range(iz0, iz1 + 1):
		for ix in range(ix0, ix1 + 1):
			var i := iz * nx + ix
			if dump_mask[i] == 1:
				continue
			var dx := x_min + ix * cell - cx
			var dz := z_min + iz * cell - cz
			var d := sqrt(dx * dx + dz * dz)
			if d > radius:
				continue
			var w := 1.0 - 0.6 * (d / radius) * (d / radius)
			depths[i] = minf(max_depth, depths[i] + depth * w)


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
