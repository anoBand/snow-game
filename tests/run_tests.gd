extends SceneTree
## headless 단위 테스트: godot --headless --script res://tests/run_tests.gd

const SnowGridScript := preload("res://scripts/snow_grid.gd")
const GameScript := preload("res://scripts/game_state.gd")
const InteractScript := preload("res://scripts/interact.gd")
const WorldBuilderScript := preload("res://scripts/world_builder.gd")

var _fails := 0
var _count := 0
var b: Dictionary


func _init() -> void:
	b = GameScript.load_balance()
	_check(not b.is_empty(), "balance.json 읽기")
	test_zones()
	test_scoop()
	test_deposit()
	test_snowfall()
	test_raycast()
	test_sweep()
	test_blow()
	test_melt()
	test_economy()
	test_progression()
	test_npc_aim()
	test_world_build()
	test_pacing()
	print("\n%d개 중 %d개 실패" % [_count, _fails])
	quit(1 if _fails > 0 else 0)


func _check(cond: bool, what: String) -> void:
	_count += 1
	if cond:
		print("  ok  ", what)
	else:
		_fails += 1
		print("  FAIL ", what)


func _grid(zi: int = 0) -> SnowGrid:
	var g: SnowGrid = SnowGridScript.new()
	g.setup(b.zones[zi], b.pile)
	return g


func test_zones() -> void:
	print("구역")
	_check(b.zones.size() == 6, "구역 6개")
	_check(b.ranks.size() == 7, "계급 7단계(전역 포함)")
	for zi in range(b.zones.size()):
		var z: Dictionary = b.zones[zi]
		var g := _grid(zi)
		var dumps := g.depths.size() - g.road_count
		_check(g.road_count > 100 and dumps > 50, "%s: 격자 %dx%d, 도로 %d · 적재 %d" % [z.name, g.nx, g.nz, g.road_count, dumps])
		_check(g.nx * g.nz <= 25000, "%s: 꼭짓점 2.5만 개 이하(웹 성능)" % z.name)
		var walk: Array = z.walk
		var road: Array = z.road
		_check(float(walk[0]) <= float(road[0]) and float(walk[1]) >= float(road[1]), "%s: 걷는 곳이 도로를 덮음(x)" % z.name)
		var sp: Array = z.spawn
		_check(float(sp[0]) >= float(walk[0]) and float(sp[0]) <= float(walk[1]) and float(sp[1]) >= float(walk[2]) and float(sp[1]) <= float(walk[3]), "%s: 시작 위치가 걷는 곳 안" % z.name)
		var sn: Dictionary = z.shop_npc
		var inside_dump := g.contains(float(sn.x), float(sn.z)) and g.is_dump(float(sn.x), float(sn.z))
		_check(not inside_dump, "%s: 보급관이 적재 구역 밖" % z.name)
	var g0 := _grid(0)
	_check(g0.nx == 105 and g0.nz == 21, "생활관 앞 꼭짓점 105x21 (실제 %dx%d)" % [g0.nx, g0.nz])
	_check(g0.is_dump(-11.0, 0) and g0.is_dump(11.0, 0) and not g0.is_dump(10.0, 0), "생활관 앞: 적재 구역은 도로 양 끝 바깥")
	var g2 := _grid(2)
	_check(g2.is_dump(0, 4.0) and g2.is_dump(0, -4.0) and not g2.is_dump(24.0, 0), "진입로: 적재 구역은 길 양옆")


func test_scoop() -> void:
	print("담기")
	var g := _grid()
	var before := g.total_liters()
	var got := g.scoop(0.0, 0.0, 0.3, 0.07, 1000.0)
	_check(got > 5.0 and got < 40.0, "맨손 한 번 5~40L (실제 %.1f)" % got)
	_check(absf(before - g.total_liters() - got) < 0.01, "담은 만큼 격자에서 줄어듦")
	_check(absf(g.scoop(1.0, 0.0, 0.4, 0.09, 3.0) - 3.0) < 0.01, "남은 용량(3L)까지만 담음")
	_check(g.scoop(11.5, 0.0, 0.4, 0.09, 100.0) == 0.0, "적재 구역에서는 담기지 않음")


func test_deposit() -> void:
	print("버리기 · 쌓기")
	var g := _grid()
	var road := g.road_liters()
	var before := g.total_liters()
	var put := g.deposit(11.5, 0.0, 160.0, 0.65)
	_check(absf(put - 160.0) < 0.01, "160L 모두 쌓임")
	_check(absf(g.total_liters() - before - 160.0) < 0.05, "부피 보존(무너짐 포함)")
	_check(absf(g.road_liters() - road) < 0.001, "도로 쪽 눈은 그대로")
	for _i in range(200):
		g.deposit(11.5, 0.0, 160.0, 0.65)
	var max_h := 0.0
	for i in range(g.depths.size()):
		max_h = maxf(max_h, g.depths[i])
	_check(max_h <= g.pile_max + 0.001, "더미 높이 제한 %.2fm (실제 %.2f)" % [g.pile_max, max_h])
	var g2 := _grid()
	var r2 := g2.road_liters()
	var onroad := g2.deposit(0.0, 0.0, 50.0, 0.8, false)
	_check(absf(onroad - 50.0) < 0.01 and absf(g2.road_liters() - r2 - 50.0) < 0.05, "도로에 쌓기(제설차 눈 둑)")


func test_snowfall() -> void:
	print("눈 내림 · 눈보라")
	var g := _grid()
	for i in range(g.depths.size()):
		g.depths[i] = 0.0
	_check(g.clear_ratio() == 1.0, "모두 치우면 100%")
	_check(g.snowfall(0.01) == 1.0, "1cm 쌓여도 아직 치운 상태(기준 2cm)")
	_check(g.snowfall(0.015) == 0.0, "2.5cm 쌓이면 다시 덮임")
	for i in range(g.depths.size()):
		g.depths[i] = 0.0
	g.drift(0.0, 0.0, 1.1, 0.04)
	var covered := 1.0 - g.clear_ratio()
	_check(covered > 0.01 and covered < 0.06, "눈보라 한 번에 도로 1~6%%가 다시 덮임 (실제 %.1f%%)" % (covered * 100.0))
	g.snowfall(10.0)
	var road_i := g.nz / 2 * g.nx + g.nx / 2
	_check(absf(g.depths[road_i] - g.max_depth) < 0.001, "도로 최대 깊이에서 멈춤")


func test_raycast() -> void:
	print("조준")
	var g := _grid()
	var hit := g.raycast(Vector3(0, 1.6, 0), Vector3(0, -1, 0.6).normalized(), 3.2)
	_check(hit.get("hit", false) and hit.zone and not hit.dump, "발 앞 도로를 맞힘")
	var hp: Vector3 = hit.get("pos", Vector3.ZERO)
	_check(absf(hp.y - g.height_at(hp.x, hp.z)) < 0.02, "맞힌 높이가 눈 표면")
	var hit2 := g.raycast(Vector3(9.7, 1.6, 0), Vector3(1.2, -1, 0).normalized(), 3.2)
	_check(hit2.get("hit", false) and hit2.dump, "도로 끝에서 적재 구역(건물 옆)을 맞힘")
	_check(not g.raycast(Vector3(0, 1.6, 0), Vector3(0, 0.2, 1).normalized(), 3.2).get("hit", false), "하늘을 보면 안 맞음")
	var g5 := _grid(5)
	var far := g5.raycast(Vector3(0, 1.65, -30), Vector3(0, -0.12, 1).normalized(), 45.0)
	_check(far.get("hit", false) and far.zone, "인공 태양: 먼 곳(약 14m)도 맞힘")


func test_sweep() -> void:
	print("넉가래 · 제설차 날")
	var g := _grid(2)
	var before := g.road_liters()
	var got := g.sweep(Vector2(0, 0), Vector2(0, 1), 0.9, 1.0, 1e9)
	_check(got > 100.0 and got < 250.0, "0.9m x 1m 한 번에 약 %dL" % int(got))
	_check(absf(before - g.road_liters() - got) < 0.05, "걷어 낸 만큼 도로에서 줄어듦")
	_check(g.height_at(0, 0) < 0.01, "날이 지나간 자리는 맨바닥")
	var capped := g.sweep(Vector2(5, 0), Vector2(0, 1), 0.9, 1.0, 40.0)
	_check(absf(capped - 40.0) < 0.01, "날 용량(40L)까지만")
	var g2 := _grid(2)
	_check(g2.sweep(Vector2(0, 4.5), Vector2(0, 1), 0.9, 1.0, 1e9) == 0.0, "적재 구역 눈은 안 걷힘")
	var dir := g2.nearest_dump_dir(0, 2.0, ["z-", "z+"])
	_check(dir == Vector2(0, 1), "제설차: z=2에서 가까운 갓길은 z+")
	_check(g2.nearest_dump_dir(0, -2.0, ["z-", "z+"]) == Vector2(0, -1), "제설차: z=-2에서 가까운 갓길은 z-")


func test_blow() -> void:
	print("비행기 엔진 바람")
	var g := _grid(3)
	var road0 := g.road_liters()
	var total0 := g.total_liters()
	var r := g.blow(Vector2(0, 5), Vector2(0, 1), 7.0, deg_to_rad(22.0), 0.1, 6.0)
	_check(float(r.dumped) > 50.0, "적재 구역 쪽으로 쏘면 적재 구역에 들어감 (%dL)" % int(r.dumped))
	_check(g.road_liters() < road0 - 100.0, "도로 눈이 줄어듦 (%dL)" % int(road0 - g.road_liters()))
	var balance := total0 - g.total_liters() - float(r.lost)
	_check(absf(balance) < 1.0, "부피 보존(사라진 것 빼고, 오차 %.2fL)" % balance)
	var g2 := _grid(3)
	var r2 := g2.blow(Vector2(0, 0), Vector2(1, 0), 7.0, deg_to_rad(22.0), 0.1, 6.0)
	_check(float(r2.dumped) == 0.0 and float(r2.moved) > 0.0, "도로를 따라 쏘면 도로 위로 옮겨질 뿐")


func test_melt() -> void:
	print("인공 태양")
	var g := _grid(5)
	var road0 := g.road_liters()
	var m := g.melt(0, 0, 6.0, 0.05)
	_check(m > 1000.0, "한 번(0.05m)에 %dL 녹음" % int(m))
	_check(absf(road0 - g.road_liters() - m) < 0.5, "녹인 만큼 도로에서 사라짐")
	for _i in range(20):
		g.melt(0, 0, 6.0, 0.05)
	_check(g.height_at(0, 0) < 0.01, "가운데는 맨바닥까지")


func test_economy() -> void:
	print("경제")
	var game: Node = GameScript.new()
	_check(game.tool_id() == "hand" and game.tool_mode() == "carry", "처음 도구는 맨손(담기)")
	var cap0: float = game.capacity_l()
	game.coins = 1000.0
	_check(game.buy("arms"), "끌어안기 구매")
	_check(absf(game.capacity_l() - cap0 - 15.0) < 0.01, "맨손 용량 +15L")
	_check(game.buy("bucket") and game.tool_id() == "bucket", "양동이 구매 → 도구 바뀜")
	_check(absf(game.capacity_l() - float(b.tools.bucket.capacity_l)) < 0.01, "맨손 업그레이드는 양동이에 영향 없음")
	_check(not game.buy("bucket"), "양동이는 한 번만")
	var perks := []
	for u in game.visible_upgrades("perk"):
		perks.append(u.id)
	_check(perks == ["hold", "boots", "throw", "thermal"], "부가 능력 목록 %s" % str(perks))
	game.coins = 1000.0
	_check(game.buy("hold") and game.buy("throw") and game.buy("thermal"), "부가 능력 구매")
	var st1: Dictionary = game.tool_stats()
	_check(st1.hold >= 1.0 and absf(st1.cold_resist - 0.35) < 0.01, "꾹 눌러 계속 담기 · 추위 저항")
	game.carried_l = 100.0
	var gained: int = game.earn(100.0, Vector3.ZERO, true)
	_check(gained == int(100.0 * float(b.zones[0].pay)), "100L 버리면 %d 코인(구역 단가)" % gained)
	_check(game.carried_l == 0.0, "버린 뒤 빈손")
	game.free()


func test_progression() -> void:
	print("진행 · 도구 해금 · 계급")
	var game: Node = GameScript.new()
	game.coins = 1e7
	_check(game.rank() == "이병", "처음 계급 이병")
	_check(not game.advance_zone(), "개통 전에는 다음 구역으로 못 감")
	game.buy("bucket")
	var ids := []
	for u in game.visible_upgrades():
		ids.append(u.id)
	_check(not ids.has("pusher"), "넉가래는 3번째 구역부터 보임")
	var expect := ["bucket", "pusher", "jet", "plow", "sun"]
	for zi in range(6):
		_check(game.zone_index == zi, "구역 %d: %s" % [zi + 1, game.zone().name])
		if zi >= 2:
			var tool_up: String = expect[zi - 1]
			_check(game.buy(tool_up) and game.tool_id() == tool_up, "%s 해금" % b.tools[tool_up].name)
		game.clear_zone()
		_check(game.is_cleared(), "개통")
		if zi < 5:
			_check(game.advance_zone(), "다음 구역으로")
	_check(game.rank() == "전역", "마지막 개통 → 전역")
	_check(not game.has_next_zone(), "마지막 구역 뒤는 없음")
	_check(game.income_per_min() > 300.0, "후임 수입 %d 코인/분" % int(game.income_per_min()))
	for mode_tool in ["pusher", "jet", "plow", "sun"]:
		_check(b.tools[mode_tool].has("mode"), "%s 모드 %s" % [mode_tool, b.tools[mode_tool].mode])
	game.free()


func test_npc_aim() -> void:
	print("보급관 조준")
	var base := Vector3(1.6, 0, -3.25)
	var eye := Vector3(1.6, 1.65, -1.0)
	var t: float = InteractScript.ray_hits_npc(eye, Vector3(0, -0.05, -1).normalized(), base, 0.4, 1.9, 3.0)
	_check(t > 1.5 and t < 2.5, "정면에서 보면 맞음 (거리 %.2f)" % t)
	_check(InteractScript.ray_hits_npc(eye, Vector3(1, 0, -1).normalized(), base, 0.4, 1.9, 3.0) < 0.0, "옆을 보면 안 맞음")
	_check(InteractScript.ray_hits_npc(Vector3(1.6, 1.65, 2.0), Vector3(0, 0, -1), base, 0.4, 1.9, 3.0) < 0.0, "멀면(3m 넘게) 안 맞음")


func test_world_build() -> void:
	print("맵 만들기")
	for zi in range(b.zones.size()):
		var root := Node3D.new()
		var w: Dictionary = WorldBuilderScript.build(root, b.zones[zi])
		var n := root.get_child_count()
		_check(n > 50 and (w.npcs as Array).size() == 1, "%s: 노드 %d개, 보급관 1명" % [b.zones[zi].name, n])
		_check(n < 2500, "%s: 노드 2500개 미만(그리기 부담)" % b.zones[zi].name)
		root.free()


## 구역별 대략적인 규모 · 코인(참고). 눈이 계속 내리므로 실제로는 더 많다.
func test_pacing() -> void:
	print("구역별 규모(참고)")
	var prices := {}
	for u in b.upgrades:
		if u.has("unlock"):
			prices[u.unlock] = int(u.prices[0])
	var tools := ["bucket", "bucket", "pusher", "jet", "plow", "sun"]
	for zi in range(b.zones.size()):
		var z: Dictionary = b.zones[zi]
		var g := _grid(zi)
		var liters := g.road_liters()
		var coins := liters * float(z.pay) + float(z.clear_bonus)
		var next_tool: String = tools[zi + 1] if zi + 1 < tools.size() else ""
		var need: int = int(prices.get(next_tool, 0)) if next_tool != "" and next_tool != tools[zi] else 0
		print("    %d. %-8s 도로 눈 %7dL → 코인 약 %5d (보너스 포함), 다음 도구 %s %d" % [zi + 1, z.name, int(liters), int(coins), next_tool, need])
		if need > 0:
			_check(coins >= need * 0.8, "%s에서 번 코인으로 %s를 살 수 있음(80%% 이상)" % [z.name, b.tools[next_tool].name])
