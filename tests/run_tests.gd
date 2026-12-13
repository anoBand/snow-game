extends SceneTree
## headless 단위 테스트: godot --headless --script res://tests/run_tests.gd

const SnowGridScript := preload("res://scripts/snow_grid.gd")
const GameScript := preload("res://scripts/game_state.gd")
const InteractScript := preload("res://scripts/interact.gd")
const WorldBuilderScript := preload("res://scripts/world_builder.gd")
const FrontierScript := preload("res://scripts/frontier.gd")

var _fails := 0
var _count := 0
var b: Dictionary
var w: Dictionary


func _init() -> void:
	b = GameScript.load_balance()
	w = b.get("world", {})
	_check(not b.is_empty() and not w.is_empty(), "balance.json 읽기")
	test_world()
	test_open()
	test_scoop_dump()
	test_raycast()
	test_tools_grid()
	test_snowfall_clear()
	test_frontier()
	test_economy()
	test_shops()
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


func _grid(open_ids: Array = ["start"]) -> SnowGrid:
	var g: SnowGrid = SnowGridScript.new()
	g.setup_world(w, b.pile, open_ids)
	return g


func test_world() -> void:
	print("지도")
	var g := _grid()
	_check(g.nx == 449 and g.nz == 193, "꼭짓점 449x193 (실제 %dx%d)" % [g.nx, g.nz])
	_check(g.plots.size() == 40, "구역 40개 (실제 %d)" % g.plots.size())
	_check(g.cnx * g.cnz == 84, "화면 묶음 84개 (실제 %d)" % (g.cnx * g.cnz))
	# 구역끼리 겹치지 않고, 건물과도 겹치지 않는다
	var seen := {}
	var overlap := false
	for p in w.plots:
		var r: Array = p.rect
		for j in range(int(r[2]), int(r[3]) + 1):
			for i in range(int(r[0]), int(r[1]) + 1):
				var key := Vector2i(i, j)
				if seen.has(key):
					overlap = true
				seen[key] = true
	for bd in w.buildings:
		var r: Array = bd.rect
		for j in range(int(r[2]), int(r[3]) + 1):
			for i in range(int(r[0]), int(r[1]) + 1):
				if seen.has(Vector2i(i, j)):
					overlap = true
	_check(not overlap, "구역 · 건물 칸이 겹치지 않음")
	# 부대 울타리 안은 모두 구역이나 건물
	var f: Array = w.fence
	var holes := 0
	for j in range(int(f[2]), int(f[3]) + 1):
		for i in range(int(f[0]), int(f[1]) + 1):
			if not seen.has(Vector2i(i, j)) and not g.square_building(i, j):
				holes += 1
	_check(holes == 0, "울타리 안 빈칸 없음 (빈칸 %d)" % holes)
	_check(g.mask_at(0, -20) == SnowGrid.MASK_ROAD, "시작(생활관 앞)은 치우는 곳")
	_check(g.mask_at(-12, -20) == SnowGrid.MASK_DUMP, "안 연 구역(생활관 앞 서쪽)은 버리는 곳")
	_check(g.mask_at(0, -28) == SnowGrid.MASK_SOLID, "생활관 건물은 막힘")
	_check(g.mask_at(-92, 0) == SnowGrid.MASK_DUMP, "지도 가장자리(울타리 밖)는 버리는 곳")
	_check(g.plot_at(0, -20) == g.plot_index("start"), "좌표로 구역 찾기")
	var sp: Array = w.spawn
	_check(g.plot_at(float(sp[0]), float(sp[1])) == g.plot_index("start"), "시작 위치가 생활관 앞")
	var npc_plots := {"supply": "start", "mech": "apron", "transport": "hw1", "admin": "r_e2"}
	for n in w.npcs:
		var p := g.plot_at(float(n.x), float(n.z))
		_check(p >= 0 and g.plots[p].id == npc_plots[str(n.id)], "%s는 '%s' 안에 서 있다" % [n.name, Game_name(g, npc_plots[str(n.id)])])


func Game_name(g: SnowGrid, id: String) -> String:
	var p := g.plot_index(id)
	return str(g.plots[p].name) if p >= 0 else id


func test_open() -> void:
	print("넓히기(격자)")
	var g := _grid()
	var p := g.plot_index("r_w1")
	_check(not g.is_open(p), "처음에는 닫힘")
	_check(g.mask_at(-8, -20) == SnowGrid.MASK_ROAD, "경계선 꼭짓점은 열린 쪽(치우는 곳)")
	g.set_open(p, true)
	_check(g.is_open(p) and g.mask_at(-12, -20) == SnowGrid.MASK_ROAD, "열면 치우는 곳이 됨")
	_check(g.mask_at(-24.0, -20) == SnowGrid.MASK_ROAD and g.mask_at(-25.0, -20) == SnowGrid.MASK_DUMP, "그 너머(식당 앞)는 여전히 버리는 곳")
	_check(g.square_walkable(-3, -3) and not g.square_walkable(-4, -3), "칸 단위로 걸을 수 있는지")


func test_scoop_dump() -> void:
	print("담기 · 버리기")
	var g := _grid()
	var before := g.total_liters()
	var got := g.scoop(0.0, -20.0, 0.45, 0.035, 1000.0)
	_check(got > 5.0 and got < 40.0, "맨손 한 번 5~40L (실제 %.1f)" % got)
	_check(absf(before - g.total_liters() - got) < 0.01, "담은 만큼 줄어듦")
	_check(g.scoop(-12.0, -20.0, 0.6, 0.05, 100.0) == 0.0, "안 연 구역(버리는 곳)에서는 담기지 않음")
	var odd := g.scoop(1.25, -20.25, 0.2, 0.035, 100.0)
	_check(odd > 0.0, "범위가 꼭짓점 사이에 떨어져도 가장 가까운 곳에서 담음")
	var road_before := g.plot_liters(g.plot_index("start"))
	var total0 := g.total_liters()
	var put := g.deposit(-10.0, -20.0, 160.0, 0.65)
	_check(absf(put - 160.0) < 0.01, "안 연 구역에 160L 버림")
	_check(absf(g.total_liters() - total0 - 160.0) < 0.05, "부피 보존(무너짐 포함)")
	_check(absf(g.plot_liters(g.plot_index("start")) - road_before) < 0.5, "시작 구역 눈은 그대로")
	for _i in range(300):
		g.deposit(-10.0, -20.0, 160.0, 0.65)
	var max_h := 0.0
	for i in range(g.depths.size()):
		max_h = maxf(max_h, g.depths[i])
	_check(max_h <= g.pile_max + 0.001, "더미 높이 제한 %.2fm (실제 %.2f)" % [g.pile_max, max_h])
	_check(g.mask_at(0, -28) == SnowGrid.MASK_SOLID and g.depths[g.index_of(0, -28)] == 0.0, "건물 안에는 안 쌓임")


func test_raycast() -> void:
	print("조준")
	var g := _grid()
	var hit := g.raycast(Vector3(0, 1.65, -20), Vector3(0, -1, 0.6).normalized(), 3.2)
	_check(hit.get("hit", false) and hit.zone and not hit.dump, "발 앞 열린 구역을 맞힘")
	var hit2 := g.raycast(Vector3(-7.4, 1.65, -20), Vector3(-1.2, -1, 0).normalized(), 3.2)
	_check(hit2.get("hit", false) and hit2.dump, "말뚝 너머(안 연 구역)를 맞힘")
	var hit3 := g.raycast(Vector3(0, 1.65, -22), Vector3(0, -0.1, -1).normalized(), 6.0)
	_check(not hit3.get("hit", false) and hit3.get("blocked", false), "건물 쪽은 막힘")
	var far := g.raycast(Vector3(0, 1.65, -20), Vector3(0, -0.12, 1).normalized(), 45.0)
	_check(far.get("hit", false), "멀리(약 14m)도 맞힘")


func test_tools_grid() -> void:
	print("넉가래 · 바람 · 녹이기 · 제설차 방향")
	var g := _grid(["start", "e1", "rw3", "g_c1", "hw1"])
	var before := g.plot_liters(g.plot_index("e1"))
	var got := g.sweep(Vector2(30, 4), Vector2(0, 1), 0.9, 1.0, 1e9)
	_check(got > 60.0 and got < 300.0, "넉가래 0.9m x 1m 한 번에 약 %dL" % int(got))
	_check(absf(before - g.plot_liters(g.plot_index("e1")) - got) < 0.05, "걷어 낸 만큼 줄어듦")
	_check(g.sweep(Vector2(30, 10), Vector2(0, 1), 0.9, 1.0, 1e9) == 0.0, "안 연 구역은 안 걷힘")
	_check(absf(g.sweep(Vector2(33, 4), Vector2(0, 1), 0.9, 1.0, 40.0) - 40.0) < 0.01, "날 용량(40L)까지만")
	var r := g.blow(Vector2(-84, 0), Vector2(-1, 0), 7.0, deg_to_rad(22.0), 0.1, 6.0)
	_check(float(r.dumped) > 20.0, "활주로 끝에서 바깥으로 쏘면 버리는 곳에 떨어짐 (%dL)" % int(r.dumped))
	var r2 := g.blow(Vector2(-76, -7), Vector2(0, 1), 7.0, deg_to_rad(22.0), 0.1, 6.0)
	_check(float(r2.moved) > 0.0 and float(r2.dumped) == 0.0, "활주로를 따라 쏘면 활주로 위로 옮겨질 뿐")
	var m := g.melt(-12, 32, 6.0, 0.05)
	_check(m > 1000.0, "인공 태양 한 번(0.05m)에 %dL 녹음" % int(m))
	_check(g.nearest_dump_dir(6.0, -20.0) == Vector2(1, 0), "제설차: 생활관 앞 동쪽 끝에서 가까운 버리는 곳은 동쪽")
	_check(g.nearest_dump_dir(60.0, 14.0) == Vector2(0, 1), "제설차: 보급로 남쪽 가장자리에서는 남쪽")


func test_snowfall_clear() -> void:
	print("눈 내림 · 개통 판정 · 후임")
	var g := _grid()
	var p := g.plot_index("start")
	var idx := g.plot_vertices(p)
	for i in idx:
		g.depths[i] = 0.0
	_check(g.plot_clear_ratio(p) == 1.0, "다 치우면 100%")
	g.snowfall_on(idx, 0.015)
	_check(g.plot_clear_ratio(p) == 1.0, "1.5cm 쌓여도 아직 치운 상태(기준 2cm)")
	g.snowfall_on(idx, 0.01)
	_check(g.plot_clear_ratio(p) == 0.0, "2.5cm 쌓이면 다시 덮임")
	g.maintain(p, 0.02)
	_check(g.plot_clear_ratio(p) == 1.0, "후임이 치우면 다시 깨끗")
	g.drift(0, -20, 2.0, 0.05)
	_check(g.plot_clear_ratio(p) < 1.0 and g.plot_clear_ratio(p) > 0.8, "눈보라 한 번은 일부만 덮음 (%.0f%%)" % (g.plot_clear_ratio(p) * 100.0))
	var c0 := g.dirty.count(1)
	g.take_dirty()
	_check(c0 > 0 and g.dirty.count(1) == 0, "바뀐 화면 묶음 표시 · 비우기")
	g.scoop(0, -20, 0.45, 0.035, 100.0)
	_check(g.dirty.count(1) >= 1 and g.dirty.count(1) <= 4, "담기는 그 근처 묶음만 다시 그림 (%d개)" % g.dirty.count(1))


func test_frontier() -> void:
	print("가장자리 · 표지판")
	var g := _grid()
	var f: Frontier = FrontierScript.new()
	f.grid = g
	f.refresh()
	var ids := []
	for s in f.signs:
		ids.append(s.id)
	ids.sort()
	_check(ids == ["p_ne", "p_nw", "r_e1", "r_w1"], "처음 표지판: 서·동·연병장 둘 %s" % str(ids))
	g.set_open(g.plot_index("r_w1"), true)
	f.refresh()
	ids = []
	for s in f.signs:
		ids.append(s.id)
	_check(ids.has("r_w2") and ids.has("al2") and not ids.has("r_w1"), "넓히면 그 너머 표지판이 생김 %s" % str(ids))
	var walls := 0
	for c in f.get_children():
		if c is StaticBody3D:
			walls += c.get_child_count()
	_check(walls == 10, "열린 칸 4개 둘레 벽 10개 (실제 %d)" % walls)
	f.free()


func test_economy() -> void:
	print("경제 · 넓히는 값")
	var game: Node = GameScript.new()
	_check(game.opened == ["start"], "처음 열린 구역은 생활관 앞")
	var p1: int = game.expand_price("r_w1")
	_check(p1 == 190, "생활관 앞 서쪽 넓히는 값 190 (실제 %d)" % p1)
	game.coins = 100.0
	_check(not game.open_plot("r_w1"), "코인이 모자라면 못 넓힘")
	game.coins = 1000.0
	_check(game.open_plot("r_w1") and game.is_open("r_w1") and int(game.coins) == 810, "넓히면 코인이 빠짐")
	var p2: int = game.expand_price("r_e1")
	_check(p2 == 200, "넓힐수록 비싸짐: 생활관 앞 동쪽 200 (실제 %d)" % p2)
	var bonus: int = game.clear_plot("start")
	_check(bonus == 256, "생활관 앞 개통 보너스 256 (실제 %d)" % bonus)
	_check(game.income_per_min() > 5.0, "후임 수입 %.1f 코인/분" % game.income_per_min())
	_check(game.clear_plot("r_e1") == 0, "안 연 구역은 개통할 수 없음")
	game.carried_l = 100.0
	var gained: int = game.earn(100.0, Vector3.ZERO, true)
	_check(gained == 10 and game.carried_l == 0.0, "100L 버리면 10 코인, 빈손")
	game.free()


func test_shops() -> void:
	print("상점 · 도구")
	var game: Node = GameScript.new()
	var supply := []
	for u in game.items_for("supply"):
		supply.append(u.id)
	_check(supply.has("bucket") and supply.has("pusher") and supply.has("hold") and not supply.has("jet"), "보급관: 양동이 · 넉가래 · 부가 능력")
	var mech := []
	for u in game.items_for("mech"):
		mech.append(u.id)
	_check(mech.has("jet") and mech.has("jet_power"), "정비관: 비행기 엔진")
	_check(game.items_for("transport").size() == 4 and game.items_for("admin").size() == 4, "수송관 · 행정보급관 각 4개")
	game.coins = 1e6
	_check(not game.can_buy("bucket_size"), "양동이 없이 큰 양동이 못 삼")
	_check(game.buy("bucket") and game.tool_id() == "bucket", "양동이 사면 바로 들기")
	_check(game.buy("bucket_size"), "그다음 큰 양동이")
	_check(game.buy("jet") and game.tool_id() == "jet" and game.tool_mode() == "blow", "넉가래 없이 비행기 엔진도 살 수 있음(순서 자유)")
	_check(game.owned_tools() == ["hand", "bucket", "jet"], "가진 도구 %s" % str(game.owned_tools()))
	game.cycle_tool(1)
	_check(game.tool_id() == "hand", "휠: 다음 도구(처음으로 돌아감)")
	game.cycle_tool(-1)
	_check(game.tool_id() == "jet", "휠: 이전 도구")
	game.set_tool("bucket")
	_check(absf(game.capacity_l() - 220.0) < 0.01, "양동이 용량 160+60 (실제 %.0f)" % game.capacity_l())
	game.free()


func test_progression() -> void:
	print("진행 · 계급 · 전역")
	var game: Node = GameScript.new()
	_check(game.rank() == "이병", "처음 계급 이병")
	for p in game.plot_defs():
		game.opened.append(str(p.id))
	var ranks := []
	for p in game.plot_defs():
		game.clear_plot(str(p.id))
		if not ranks.has(game.rank()):
			ranks.append(game.rank())
	_check(ranks == ["이병", "일병", "상병", "병장", "분대장", "말년 병장", "전역"], "계급이 차례로 %s" % str(ranks))
	_check(game.all_cleared() and game.cleared_fraction() > 0.999, "전부 개통 → 전역")
	_check(game.income_per_min() > 300.0, "후임 수입 %d 코인/분" % int(game.income_per_min()))
	game.free()


func test_npc_aim() -> void:
	print("NPC · 표지판 조준")
	var base := Vector3(2.0, 0, -23.2)
	var eye := Vector3(2.0, 1.65, -21.0)
	var t: float = InteractScript.ray_hits_npc(eye, Vector3(0, -0.05, -1).normalized(), base, 0.4, 1.9, 3.0)
	_check(t > 1.5 and t < 2.5, "정면에서 보면 맞음 (거리 %.2f)" % t)
	_check(InteractScript.ray_hits_npc(eye, Vector3(1, 0, -1).normalized(), base, 0.4, 1.9, 3.0) < 0.0, "옆을 보면 안 맞음")
	_check(InteractScript.ray_hits_npc(Vector3(2, 1.65, -18), Vector3(0, 0, -1), base, 0.4, 1.9, 3.0) < 0.0, "멀면(3m 넘게) 안 맞음")


func test_world_build() -> void:
	print("지도 만들기")
	var root := Node3D.new()
	var built: Dictionary = WorldBuilderScript.build_world(root, w)
	var n := root.get_child_count()
	var mm := 0
	for c in root.get_children():
		if c is MultiMeshInstance3D:
			mm += 1
	_check((built.npcs as Array).size() == 4, "판매 NPC 4명")
	_check(n < 400, "노드 %d개(400 미만), 그중 묶음 그리기 %d개" % [n, mm])
	root.free()


## 대략적인 규모 · 코인(참고). 눈이 계속 내리므로 실제로는 더 많다.
func test_pacing() -> void:
	print("규모 · 경제(참고)")
	var g := _grid()
	var game: Node = GameScript.new()
	var by_kind := {}
	var total_l := 0.0
	for p in range(g.plots.size()):
		var k: String = g.plots[p].kind
		var l := g.plot_liters(p)
		by_kind[k] = float(by_kind.get(k, 0.0)) + l
		total_l += l
	for k in by_kind:
		print("    %-9s 눈 %8dL" % [k, int(by_kind[k])])
	var pay := float(w.pay)
	var bonus: float = game.total_area() * float(w.clear_bonus_m2)
	# 넓히는 값(시작 빼고 39개, 면적 작은 순으로 넓힌다고 치고)
	var order := []
	for p in w.plots:
		if not bool(p.get("open", false)):
			order.append(str(p.id))
	order.sort_custom(func(a: String, c: String) -> bool: return game.plot_area(a) < game.plot_area(c))
	var expand_total := 0
	for id in order:
		expand_total += game.expand_price(id)
		game.opened.append(id)
	var shop_total := 0
	for u in b.upgrades:
		for pr in u.prices:
			shop_total += int(pr)
	var earn: float = total_l * pay + bonus
	print("    전체 눈 %dL → 코인 약 %d + 개통 보너스 %d" % [int(total_l), int(total_l * pay), int(bonus)])
	print("    넓히기 합계 약 %d, 상점 전부 %d → 쓸 곳 %d" % [expand_total, shop_total, expand_total + shop_total])
	_check(earn > (expand_total + shop_total) * 0.8, "번 코인(보너스 포함)이 쓸 곳의 80% 이상 (내리는 눈 · 후임 수입 빼고)")
	var start_l := g.plot_liters(g.plot_index("start"))
	_check(start_l * pay > 150.0 * 3.0, "생활관 앞만 치워도 양동이 + 넓히기 몇 번 (시작 구역 코인 %d)" % int(start_l * pay))
	game.free()
