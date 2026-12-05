extends SceneTree
## headless 단위 테스트: godot --headless --script res://tests/run_tests.gd

const SnowGridScript := preload("res://scripts/snow_grid.gd")
const GameScript := preload("res://scripts/game_state.gd")

var _fails := 0
var _count := 0


func _init() -> void:
	var b: Dictionary = GameScript.load_balance()
	_check(not b.is_empty(), "balance.json 읽기")
	test_grid(b)
	test_scoop(b)
	test_deposit(b)
	test_snowfall(b)
	test_raycast(b)
	test_economy(b)
	test_pacing(b)
	print("\n%d개 중 %d개 실패" % [_count, _fails])
	quit(1 if _fails > 0 else 0)


func _check(cond: bool, what: String) -> void:
	_count += 1
	if cond:
		print("  ok  ", what)
	else:
		_fails += 1
		print("  FAIL ", what)


func _grid(b: Dictionary) -> SnowGrid:
	var g: SnowGrid = SnowGridScript.new()
	g.setup(b.zone, b.pile)
	return g


func test_grid(b: Dictionary) -> void:
	print("격자")
	var g := _grid(b)
	_check(g.nx == 81 and g.nz == 31, "꼭짓점 수 81x31 (실제 %dx%d)" % [g.nx, g.nz])
	_check(g.road_count == 81 * 21, "도로 꼭짓점 %d" % g.road_count)
	_check(g.clear_ratio() < 0.05, "처음에는 거의 안 치워짐")
	var liters := g.road_liters()
	_check(liters > 8000.0 and liters < 13000.0, "도로 눈 약 1만 L (실제 %d)" % int(liters))


func test_scoop(b: Dictionary) -> void:
	print("담기")
	var g := _grid(b)
	var before := g.total_liters()
	var got := g.scoop(0.0, 0.0, 0.3, 0.07, 1000.0)
	_check(got > 5.0 and got < 40.0, "맨손 한 번 5~40L (실제 %.1f)" % got)
	_check(absf(before - g.total_liters() - got) < 0.01, "담은 만큼 격자에서 줄어듦")
	var capped := g.scoop(1.0, 0.0, 0.4, 0.09, 3.0)
	_check(absf(capped - 3.0) < 0.01, "남은 용량(3L)까지만 담음")
	var none := g.scoop(0.0, 4.0, 0.4, 0.09, 100.0)
	_check(none == 0.0, "적재 구역에서는 담기지 않음")
	for _i in range(10):
		g.scoop(0.0, 0.0, 0.3, 0.07, 1000.0)
	_check(g.depths[g.nx * 10 + 40] >= 0.0, "깊이가 음수가 되지 않음")
	_check(g.height_at(0.0, 0.0) < 0.01, "여러 번 담으면 바닥이 드러남")


func test_deposit(b: Dictionary) -> void:
	print("버리기")
	var g := _grid(b)
	var road := g.road_liters()
	var before := g.total_liters()
	var put := g.deposit(0.0, 3.8, 160.0, 0.65)
	_check(absf(put - 160.0) < 0.01, "160L 모두 쌓임")
	_check(absf(g.total_liters() - before - 160.0) < 0.05, "부피 보존(무너짐 포함)")
	_check(absf(g.road_liters() - road) < 0.001, "도로 쪽 눈은 그대로")
	for _i in range(200):
		g.deposit(0.0, 3.8, 160.0, 0.65)
	var max_h := 0.0
	for i in range(g.depths.size()):
		max_h = maxf(max_h, g.depths[i])
	_check(max_h <= g.pile_max + 0.001, "더미 높이 제한 %.2fm (실제 %.2f)" % [g.pile_max, max_h])


func test_snowfall(b: Dictionary) -> void:
	print("눈 내림")
	var g := _grid(b)
	for i in range(g.depths.size()):
		g.depths[i] = 0.0
	_check(g.clear_ratio() == 1.0, "모두 치우면 100%")
	g.snowfall(0.01)
	_check(g.clear_ratio() == 1.0, "1cm 쌓여도 아직 치운 상태(기준 2cm)")
	g.snowfall(0.015)
	_check(g.clear_ratio() == 0.0, "2.5cm 쌓이면 다시 덮임")
	g.snowfall(10.0)
	_check(absf(g.depths[0] - g.max_depth) < 0.001, "도로 최대 깊이에서 멈춤")


func test_raycast(b: Dictionary) -> void:
	print("조준")
	var g := _grid(b)
	var hit := g.raycast(Vector3(0, 1.6, 0), Vector3(0, -1, 0.6).normalized(), 3.2)
	_check(hit.get("hit", false) and hit.zone and not hit.dump, "발 앞 도로를 맞힘")
	var hp: Vector3 = hit.get("pos", Vector3.ZERO)
	_check(absf(hp.y - g.height_at(hp.x, hp.z)) < 0.02, "맞힌 높이가 눈 표면")
	var hit2 := g.raycast(Vector3(0, 1.6, 1.5), Vector3(0, -1, 1.2).normalized(), 3.2)
	_check(hit2.get("hit", false) and hit2.dump, "적재 구역을 맞힘")
	var sky := g.raycast(Vector3(0, 1.6, 0), Vector3(0, 0.2, 1).normalized(), 3.2)
	_check(not sky.get("hit", false), "하늘을 보면 안 맞음")


func test_economy(b: Dictionary) -> void:
	print("경제")
	var game: Node = GameScript.new()
	_check(game.tool_id() == "hand", "처음 도구는 맨손")
	var cap0: float = game.capacity_l()
	game.coins = 1000.0
	_check(game.buy("arms"), "끌어안기 구매")
	_check(absf(game.capacity_l() - cap0 - 15.0) < 0.01, "맨손 용량 +15L")
	_check(game.buy("bucket"), "양동이 구매")
	_check(game.tool_id() == "bucket", "도구가 양동이로 바뀜")
	_check(absf(game.capacity_l() - float(b.tools.bucket.capacity_l)) < 0.01, "맨손 업그레이드는 양동이에 영향 없음")
	_check(not game.buy("bucket"), "양동이는 한 번만")
	var ids := []
	for u in game.visible_upgrades():
		ids.append(u.id)
	_check(not ids.has("gloves") and ids.has("bucket_size") and ids.has("boots"), "상점: 양동이용 + 공통만 보임")
	game.coins = 0.0
	_check(not game.buy("bucket_size"), "코인이 모자라면 못 삼")
	game.carried_l = 100.0
	var gained: int = game.on_dumped(100.0, Vector3.ZERO)
	_check(gained == int(100.0 * float(b.coin_per_liter)), "100L 버리면 %d 코인" % gained)
	_check(game.carried_l == 0.0, "버린 뒤 빈손")
	game.free()


## 대략적인 진행 속도 추정(손으로 몇 번 오가야 양동이를 사는지).
func test_pacing(b: Dictionary) -> void:
	print("진행 속도(참고)")
	var g := _grid(b)
	var t: Dictionary = b.tools.hand
	var per_trip := 0.0
	var x := -9.0
	while per_trip < float(t.capacity_l) - 0.5:
		var got := g.scoop(x, -1.0, float(t.scoop_radius), float(t.scoop_depth), float(t.capacity_l) - per_trip)
		per_trip += got
		x += 0.3
	var coins_per_trip := per_trip * float(b.coin_per_liter)
	var bucket_price := 200.0
	for u in b.upgrades:
		if u.id == "bucket":
			bucket_price = float(u.prices[0])
	var trips := bucket_price / coins_per_trip
	print("    맨손 한 번 오가면 %.0fL, %.1f코인 → 양동이까지 약 %d번" % [per_trip, coins_per_trip, int(ceil(trips))])
	_check(trips > 15 and trips < 80, "양동이까지 15~80번 오감")
