extends Node3D
## 메인: 부대 지도 하나를 만들고 눈 내림 · 폭설 경보(패널티) · 구역 넓히기 · 개통 · 후임 ·
## 전역 엔딩 · 저장 · 메뉴를 돌린다. 구역은 플레이어가 표지판에서 골라 넓힌다(정해진 순서 없음).

var grid: SnowGrid
var field: SnowField
var frontier: Frontier
var player: Player
var hud: Hud
var sfx: Sfx

var _snow_fx: CPUParticles3D
var _storm_fx: CPUParticles3D
var _gust_fx: CPUParticles3D
var _tick := 0.0
var _save_t := 0.0
var _storm_t := 0.0
var _storm_left := 0.0
var _shiver_t := 0.0
var _drift_t := 0.0
var _was_captured := false
var _font: Font
var _rng := RandomNumberGenerator.new()
var _npcs: Array = []
var _snow_idx := PackedInt32Array() ## 눈이 내리는 꼭짓점(열렸고 아직 개통 안 한 구역)
var _working: Array = [] ## 열렸고 아직 개통 안 한 구역 번호
var _ratio: Dictionary = {} ## 구역 번호 → 치운 비율
var _maintain_i := 0
var _ending_queued := false
var _debug_log := false ## 개발용 주소 옵션을 쓸 때만 콘솔에 진행을 찍는다(브라우저 확인용)
var _query := ""
var _dev := false ## 개발용 단축키(웹 에디터에서 실행한 디버그 빌드, 또는 주소에 ?dev)

const AUTOSAVE_S := 15.0
const DEV_HELP := "개발용 키  1: 코인 +1천  2: 코인 +1만  3: 서 있는 구역 개통  4: 붙은 구역 모두 열기  5: 다음 도구  6: 폭설 시작/끝  7: 전역 화면  8: 지도 전부 열기  0: 이 안내 숨기기"
## 개발용 데모(?demo=이름): 열어 둘 구역, 쥐여 줄 도구
const DEMOS := {
	"carry": {"open": [], "tool": "hand"},
	"push": {"open": ["e1"], "tool": "pusher"},
	"blow": {"open": ["rw3"], "tool": "jet"},
	"plow": {"open": ["hw1", "hw2", "hw3"], "tool": "plow"},
	"melt": {"open": ["g_c1"], "tool": "sun"},
}


func _ready() -> void:
	Game.load_game()
	_query = _web_query()
	_debug_log = _query != ""
	_dev = OS.is_debug_build() or _query.contains("dev")
	_apply_debug_setup()
	var w := Game.world()
	_font = load(WorldBuilder.FONT_PATH)
	_rng.randomize()

	grid = SnowGrid.new()
	grid.setup_world(w, Game.balance.pile, Game.opened)
	var saved := Game.load_depths(grid.depths.size())
	if saved.size() == grid.depths.size():
		grid.depths = saved

	_build_environment()
	var built := WorldBuilder.build_world(self, w)
	_npcs = built.npcs

	field = SnowField.new()
	field.grid = grid
	add_child(field)

	frontier = Frontier.new()
	frontier.grid = grid
	add_child(frontier)
	frontier.refresh()

	sfx = Sfx.new()
	sfx.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(sfx)

	player = Player.new()
	player.grid = grid
	player.field = field
	player.sfx = sfx
	player.npcs = _npcs
	player.frontier = frontier
	var sp: Array = w.spawn
	player.load_state(Game.saved_player if not Game.saved_player.is_empty() else
		{"x": float(sp[0]), "y": 0.05, "z": float(sp[1]), "yaw": deg_to_rad(float(sp[2])), "pitch": -0.2})
	add_child(player)
	player.menu_requested.connect(_open_menu.bind(false))
	player.shop_requested.connect(_open_shop)
	player.expand_requested.connect(_expand)

	hud = Hud.new()
	hud.player = player
	hud.grid = grid
	hud.frontier = frontier
	hud.npcs = _npcs
	add_child(hud)
	hud.resume_requested.connect(_resume)
	hud.reset_requested.connect(_reset)

	_snow_fx = _make_snow(500, 0.0, 0.05)
	_storm_fx = _make_snow(900, 2.5, 0.06)
	_storm_fx.emitting = false
	_gust_fx = _make_gust()

	Game.coins_popped.connect(_pop_coins)
	Game.coins_changed.connect(func(c: int) -> void:
		if c >= _cheapest_price():
			Game.say_once("shop_hint", "shop_hint"))
	Game.plot_cleared.connect(_on_plot_cleared)
	_rebuild_working()
	_storm_t = float(Game.balance.storm.first_s)
	Game.carried_changed.emit(Game.carried_l, Game.capacity_l())
	# 일시정지 상태로 시작하므로 위치 · 게이지를 한 번 채워 둔다
	player._process(0.0)
	hud.set_location(current_plot(), plot_ratio(current_plot()))
	_open_menu(true)
	if _dev:
		hud.show_dev_help(DEV_HELP)
	if _debug_log:
		print("WORLD_READY opened=%d coins=%d tool=%s" % [Game.opened.size(), int(Game.coins), Game.tool_id()])
	_start_debug()


func _web_query() -> String:
	if OS.has_feature("web"):
		return str(JavaScriptBridge.eval("window.location.search", true))
	return ""


func _build_environment() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("c4cdd7")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("c0cbe0")
	env.ambient_light_energy = 0.5
	env.fog_enabled = true
	env.fog_light_color = Color("c4cdd7")
	env.fog_density = 0.006
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55.0, -35.0, 0.0)
	sun.light_energy = 0.6
	sun.light_color = Color("fff3e2")
	add_child(sun)


func _snow_material(alpha: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.albedo_color = Color(1, 1, 1, alpha)
	if alpha < 0.99:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return m


func _make_snow(amount: int, wind: float, size: float) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.amount = amount
	p.lifetime = 7.0
	p.preprocess = 7.0
	p.local_coords = false
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	p.emission_box_extents = Vector3(14.0, 0.5, 14.0)
	p.direction = Vector3(wind, -1.0, 0.0)
	p.spread = 12.0
	p.initial_velocity_min = 0.6
	p.initial_velocity_max = 1.3
	p.gravity = Vector3(wind * 0.4, -0.35, 0.0)
	var q := QuadMesh.new()
	q.size = Vector2(size, size)
	q.material = _snow_material(0.95)
	p.mesh = q
	add_child(p)
	return p


## 눈보라가 몰리는 자리에 잠깐 뿌옇게.
func _make_gust() -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.emitting = false
	p.one_shot = true
	p.amount = 60
	p.lifetime = 1.2
	p.explosiveness = 0.8
	p.local_coords = false
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 1.0
	p.direction = Vector3(1, -0.6, 0)
	p.spread = 40.0
	p.initial_velocity_min = 1.0
	p.initial_velocity_max = 2.5
	p.gravity = Vector3(0, -2.0, 0)
	p.scale_amount_min = 1.0
	p.scale_amount_max = 3.0
	var q := QuadMesh.new()
	q.size = Vector2(0.08, 0.08)
	q.material = _snow_material(0.8)
	p.mesh = q
	add_child(p)
	return p


# ---------- 구역 ----------

## 열렸고 아직 개통 안 한 구역들 + 그 꼭짓점(눈이 내리는 곳)을 다시 모은다.
func _rebuild_working() -> void:
	_working = []
	_snow_idx = PackedInt32Array()
	var seen := PackedByteArray()
	seen.resize(grid.depths.size())
	for p in range(grid.plots.size()):
		if grid.is_open(p) and not Game.is_cleared(str(grid.plots[p].id)):
			_working.append(p)
			for i in grid.plot_vertices(p):
				if seen[i] == 0:
					seen[i] = 1
					_snow_idx.append(i)
	_check_plots()


func _check_plots() -> void:
	var goal := float(Game.world().clear_ratio)
	var done := []
	for p in _working:
		var r := grid.plot_clear_ratio(p)
		_ratio[p] = r
		if r >= goal:
			done.append(p)
	for p in done:
		Game.clear_plot(str(grid.plots[p].id))


func _on_plot_cleared(id: String, _bonus: int) -> void:
	sfx.play("fanfare", 0.0)
	var p := grid.plot_index(id)
	_ratio[p] = 1.0
	_working.erase(p)
	_rebuild_working()
	if Game.cleared_fraction() >= 0.5:
		Game.say_once("half", "half")
	_save()
	if Game.all_cleared() and not _ending_queued:
		_ending_queued = true
		Game.finished = true
		Game.say("final")
		_save()
		get_tree().create_timer(4.0).timeout.connect(_show_ending)


## 표지판에서 넓히기.
func _expand(id: String) -> void:
	if not frontier.has_sign(id):
		return
	var price := Game.expand_price(id)
	if Game.coins < price:
		sfx.play("deny", 0.0, -4.0)
		hud.toast("코인이 모자라다 (%d 코인 필요)" % price)
		return
	if Game.open_plot(id):
		_after_open(id)


func _after_open(id: String) -> void:
	var p := grid.plot_index(id)
	grid.set_open(p, true)
	frontier.refresh()
	_rebuild_working()
	sfx.play("buy", 0.0)
	hud.toast("새 구역: %s" % str(grid.plots[p].name))
	if _debug_log:
		print("EXPANDED " + id)
	_save()


## 플레이어가 서 있는 구역(번호, 없으면 -1).
func current_plot() -> int:
	return grid.plot_at(player.global_position.x, player.global_position.z)


func plot_ratio(p: int) -> float:
	if p < 0:
		return 0.0
	if Game.is_cleared(str(grid.plots[p].id)):
		return 1.0
	return float(_ratio.get(p, 0.0))


# ---------- 매 프레임 ----------

func _process(delta: float) -> void:
	Game.play_time += delta
	Game.add_income(delta)

	# 포인터 잠금이 풀리면(웹에서 Esc) 일시정지
	if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		_was_captured = true
	elif _was_captured:
		_open_menu(false)
		return

	var sf: Dictionary = Game.world().snowfall
	var rate := float(sf.rate_m_per_min) / 60.0
	if _storm_left > 0.0:
		rate *= float(sf.storm_multiplier)

	_tick += delta
	if _tick >= 0.5:
		grid.snowfall_on(_snow_idx, rate * _tick)
		for p in _working:
			grid.mark_plot_dirty(p)
		_check_plots()
		_maintain(_tick)
		_tick = 0.0
		var cp := current_plot()
		hud.set_location(cp, plot_ratio(cp))

	_update_storm(delta, sf)
	_face_player()

	var above := player.global_position + Vector3(0, 8.0, 0)
	_snow_fx.global_position = above
	_storm_fx.global_position = above

	_save_t += delta
	if _save_t >= AUTOSAVE_S:
		_save()


## 개통한 구역은 후임들이 치운다(한 번에 한 구역씩 돌아가며).
func _maintain(dt: float) -> void:
	if Game.cleared.is_empty():
		return
	_maintain_i = (_maintain_i + 1) % Game.cleared.size()
	var p := grid.plot_index(str(Game.cleared[_maintain_i]))
	if p < 0:
		return
	var amount := float(Game.world().maintain_m_per_min) / 60.0 * dt * Game.cleared.size()
	grid.maintain(p, amount)


## 폭설 경보: 눈이 많이 내리고, 추위로 몸이 굳고(제설차 안은 빼고), 아직 개통 안 한 구역에 눈보라가 몰린다.
func _update_storm(delta: float, sf: Dictionary) -> void:
	var st: Dictionary = Game.balance.storm
	if _storm_left > 0.0:
		_storm_left -= delta
		_shiver_t -= delta
		if _shiver_t <= 0.0:
			_shiver_t = float(st.shiver_every_s)
			if player.mode == "plow":
				Game.say_once("warm_cab", "warm_cab")
			else:
				var resist := clampf(float(Game.tool_stats().cold_resist), 0.0, 0.9)
				var dur := float(st.shiver_s) * (1.0 - resist)
				player.shiver(dur)
				hud.frost(dur)
				Game.say_once("shiver", "shiver")
				if _debug_log:
					print("SHIVER")
		_drift_t -= delta
		if _drift_t <= 0.0 and not _working.is_empty():
			_drift_t = float(st.drift_every_s)
			var p: int = _working[_rng.randi_range(0, _working.size() - 1)]
			var r: Array = grid.plots[p].rect
			var sq := grid.square
			var x := _rng.randf_range(float(r[0]) * sq, (float(r[1]) + 1.0) * sq)
			var z := _rng.randf_range(float(r[2]) * sq, (float(r[3]) + 1.0) * sq)
			grid.drift(x, z, float(sf.drift_radius), float(sf.drift_depth))
			_gust_fx.global_position = Vector3(x, 0.8, z)
			_gust_fx.emission_sphere_radius = float(sf.drift_radius) * 0.8
			_gust_fx.restart()
		if _storm_left <= 0.0:
			_storm_fx.emitting = false
			Game.storm_changed.emit(false)
			Game.say("storm_end")
			_storm_t = float(st.every_s)
	else:
		_storm_t -= delta
		if _storm_t <= 0.0:
			_storm_left = float(st.duration_s)
			_shiver_t = 2.0
			_drift_t = 0.5
			_storm_fx.emitting = true
			Game.storm_changed.emit(true)
			Game.say("storm")


## 판매 NPC는 가까이 온 플레이어 쪽으로 몸을 돌린다.
func _face_player() -> void:
	for n in _npcs:
		var node: Node3D = n.node
		var to := player.global_position - node.global_position
		to.y = 0.0
		if to.length() < 10.0 and to.length() > 0.3:
			var want := atan2(-to.x, -to.z)
			node.rotation.y = lerp_angle(node.rotation.y, want, 0.1)


func _cheapest_price() -> int:
	var best := 1 << 30
	for u in Game.items_for("supply"):
		var p := Game.price(u.id)
		if p >= 0 and Game.requirement_ok(u.id):
			best = mini(best, p)
	return best


# ---------- 창(메뉴 · 상점 · 엔딩) ----------

func _show_ending() -> void:
	if hud.menu_visible:
		hud.hide_menu()
	_was_captured = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().paused = true
	sfx.stop_loops()
	hud.show_ending({
		"time": Game.play_time,
		"liters": Game.total_dumped_l,
		"coins": Game.total_coins,
	})


func _open_shop(npc_id: String) -> void:
	if hud.menu_visible:
		return
	var npc := {}
	for n in _npcs:
		if n.id == npc_id:
			npc = n
	if npc.is_empty():
		return
	_was_captured = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().paused = true
	sfx.stop_loops()
	hud.show_shop(npc)
	sfx.play("buy", 0.0, -8.0)


func _save() -> void:
	_save_t = 0.0
	Game.save_game(grid.depths, player.save_state())


func _open_menu(first: bool) -> void:
	if hud.menu_visible:
		return
	_was_captured = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().paused = true
	if sfx != null:
		sfx.stop_loops()
	hud.show_menu(first)
	if not first:
		_save()


func _resume() -> void:
	hud.hide_menu()
	get_tree().paused = false
	# 웹에서 Esc로 계속하면 브라우저가 마우스 잠금을 막는다 → 첫 클릭에 다시 잡는다(Player)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	Game.say_once("start", "start")


func _reset() -> void:
	Game.reset_game()
	get_tree().paused = false
	get_tree().reload_current_scene()


func on_bought(_id: String) -> void:
	sfx.play("buy", 0.0)
	_save()


## 버린 자리에서 "+코인" 글자가 떠오른다.
func _pop_coins(amount: int, pos: Vector3) -> void:
	if amount <= 0:
		return
	var l := Label3D.new()
	l.text = "+%d" % amount
	l.font = _font
	l.font_size = 72
	l.outline_size = 14
	l.modulate = Color("ffd36b")
	l.outline_modulate = Color(0, 0, 0, 0.8)
	l.pixel_size = 0.005 * clampf(pos.distance_to(player.global_position) / 4.0, 1.0, 4.0)
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	add_child(l)
	l.global_position = pos
	var t := create_tween()
	t.tween_property(l, "global_position", pos + Vector3(0, 0.9, 0), 0.9).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	t.parallel().tween_property(l, "modulate:a", 0.0, 0.9).set_delay(0.3)
	t.tween_callback(l.queue_free)


# ---------- 개발용 단축키 ----------

func _unhandled_input(event: InputEvent) -> void:
	if not _dev or not (event is InputEventKey) or not event.pressed or event.echo:
		return
	var k: Key = event.physical_keycode
	if not k in [KEY_0, KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_6, KEY_7, KEY_8]:
		return
	get_viewport().set_input_as_handled()
	match k:
		KEY_1:
			_dev_coins(1000)
		KEY_2:
			_dev_coins(10000)
		KEY_3:
			_dev_clear_here()
		KEY_4:
			_dev_open_adjacent()
		KEY_5:
			_dev_next_tool()
		KEY_6:
			_dev_storm()
		KEY_7:
			_show_ending()
		KEY_8:
			_dev_open_all()
		KEY_0:
			hud.toggle_dev_help()


func _dev_say(text: String) -> void:
	Game.radio.emit("[개발] " + text)
	if _debug_log:
		print("DEV " + text)


func _dev_coins(n: int) -> void:
	Game.coins += n
	Game.coins_changed.emit(int(Game.coins))
	_dev_say("코인 +%d" % n)


## 서 있는 구역의 눈을 모두 없애고 개통(보너스 · 진급 포함).
func _dev_clear_here() -> void:
	var p := current_plot()
	if p < 0 or not grid.is_open(p):
		_dev_say("열린 구역 안에 서서 누르기")
		return
	for i in grid.plot_vertices(p):
		if grid.mask[i] == SnowGrid.MASK_ROAD:
			grid.depths[i] = 0.0
	grid.mark_plot_dirty(p)
	_check_plots()
	_dev_say("%s 개통" % str(grid.plots[p].name))


func _dev_open_adjacent() -> void:
	var ids := []
	for s in frontier.signs:
		ids.append(str(s.id))
	for id in ids:
		Game.open_plot(id, true)
		grid.set_open(grid.plot_index(id), true)
	frontier.refresh()
	_rebuild_working()
	_dev_say("붙은 구역 %d개 열기" % ids.size())


func _dev_open_all() -> void:
	for p in range(grid.plots.size()):
		var id := str(grid.plots[p].id)
		if not Game.is_open(id):
			Game.open_plot(id, true)
			grid.set_open(p, true)
	frontier.refresh()
	_rebuild_working()
	_dev_say("지도 전부 열기")


## 아직 없는 다음 도구를 공짜로.
func _dev_next_tool() -> void:
	for t in Game.TOOL_ORDER:
		if not Game.has_tool(t):
			Game.levels[t] = 1
			Game.upgrades_changed.emit()
			Game.set_tool(t)
			_dev_say("도구: " + str(Game.balance.tools[t].name))
			return
	_dev_say("도구를 다 가졌다")


func _dev_storm() -> void:
	if _storm_left > 0.0:
		_storm_left = 0.01
		_dev_say("폭설 끝")
	else:
		_storm_t = 0.0
		_dev_say("폭설 시작")


# ---------- 개발용 주소 옵션(브라우저 확인) ----------

## ?demo=carry|push|blow|plow|melt: 그 도구를 쥐고 그 구역을 열어 둔 새 게임. ?openall: 지도 전부 열기.
func _apply_debug_setup() -> void:
	var m := RegEx.create_from_string("demo=([a-z]+)").search(_query)
	if m != null and DEMOS.has(m.get_string(1)):
		var d: Dictionary = DEMOS[m.get_string(1)]
		Game.reset_game()
		for id in d.open:
			Game.opened.append(id)
		var tool: String = d.tool
		var upto: int = Game.TOOL_ORDER.find(tool)
		for k in range(1, upto + 1):
			Game.levels[Game.TOOL_ORDER[k]] = 1
		Game.current_tool = tool
		Game.coins = 300.0
		Game.flags["shop_hint"] = true
	elif _query.contains("openall") or _query.contains("overview"):
		Game.reset_game()
		for p in Game.plot_defs():
			if not Game.is_open(str(p.id)):
				Game.opened.append(str(p.id))
	elif _query.contains("expand") or _query.contains("shop") or _query.contains("talk") or _query.contains("fresh"):
		Game.reset_game()


func _start_debug() -> void:
	var q := _query
	if q.contains("storm"):
		_storm_t = 1.0
	if q.contains("autostart") or q.contains("demo") or q.contains("storm") or q.contains("talk") \
			or q.contains("expand") or q.contains("openall") or q.contains("overview"):
		_resume()
	if q.contains("talk"):
		var base: Vector3 = _npcs[0].base
		player.load_state({"x": base.x, "y": 0.05, "z": base.z + 2.2, "yaw": 0.0, "pitch": -0.05})
		get_tree().create_timer(1.5).timeout.connect(func() -> void: print("TALK_READY " + player.hint))
	if q.contains("expand"):
		Game.coins = 2000.0
		Game.coins_changed.emit(int(Game.coins))
		player.load_state({"x": -5.5, "y": 0.05, "z": -20.0, "yaw": PI / 2.0, "pitch": 0.0})
		get_tree().create_timer(1.5).timeout.connect(func() -> void:
			print("EXPAND_HINT " + player.hint)
			player.primary(false))
	if q.contains("shop"):
		Game.coins = 2600.0
		Game.coins_changed.emit(int(Game.coins))
		_resume()
		_open_shop("supply")
	if q.contains("ending"):
		get_tree().create_timer(0.5).timeout.connect(_show_ending)
	if q.contains("overview"):
		# 지도 전체를 위에서 비스듬히 내려다보기(브라우저 확인용)
		_resume()
		hud.visible = false
		var cam := Camera3D.new()
		cam.far = 2000.0
		add_child(cam)
		cam.global_position = Vector3(14.0, 115.0, 105.0)
		cam.look_at(Vector3(14.0, 0.0, 0.0))
		cam.current = true
		get_tree().create_timer(2.5).timeout.connect(func() -> void: print("OVERVIEW_READY"))
	var m := RegEx.create_from_string("demo=([a-z]+)").search(q)
	if m != null and DEMOS.has(m.get_string(1)):
		_run_demo(m.get_string(1))


func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout


func _run_demo(kind: String) -> void:
	await _wait(1.0)
	var total0 := 0.0
	for p in _working:
		total0 += grid.plot_liters(p)
	var c0 := Game.coins
	match kind:
		"carry":
			for cycle in range(4):
				var sx := -3.0 + cycle * 0.8
				player.load_state({"x": sx, "y": 0.05, "z": -21.0, "yaw": PI, "pitch": -1.0})
				await _wait(0.2)
				for _k in range(4):
					player._cool = 0.0
					player.primary(false)
					await _wait(0.25)
				player.load_state({"x": -7.4, "y": 0.05, "z": -17.2 - cycle * 0.4, "yaw": PI / 2.0, "pitch": -0.6})
				await _wait(0.3)
				player._cool = 0.0
				player.primary(false)
				await _wait(0.4)
		"push":
			player.debug_hold = true
			for lane in range(4):
				player.load_state({"x": 27.0 + lane * 1.0, "y": 0.05, "z": 0.4, "yaw": PI, "pitch": -0.5})
				player.debug_move = Vector2(0, -1)
				var t := 0.0
				while player.position.z < 7.5 and t < 10.0:
					await _wait(0.1)
					t += 0.1
				await _wait(0.4)
				player.debug_move = Vector2.ZERO
				await _wait(0.2)
			player.debug_hold = false
		"blow":
			player.load_state({"x": -83.0, "y": 0.05, "z": 0.0, "yaw": PI / 2.0, "pitch": -0.2})
			player.debug_hold = true
			await _wait(4.0)
			player.debug_hold = false
			await _wait(0.3)
		"plow":
			player.load_state({"x": 116.0, "y": 0.05, "z": 14.0, "yaw": PI / 2.0, "pitch": -0.15})
			player.debug_hold = true
			player.debug_throttle = 1.0
			await _wait(7.0)
			player.debug_throttle = -1.0
			await _wait(0.8)
			player.debug_throttle = 0.0
			player.debug_hold = false
		"melt":
			player.load_state({"x": -12.0, "y": 0.05, "z": 25.0, "yaw": PI, "pitch": -0.3})
			player.debug_hold = true
			await _wait(4.0)
			player.debug_hold = false
			await _wait(0.6)
	await _wait(0.6)
	var total1 := 0.0
	for p in _working:
		total1 += grid.plot_liters(p)
	print("DEMO_DONE mode=%s cleared_L=%d coins=+%d" % [player.mode, int(total0 - total1), int(Game.coins - c0)])
