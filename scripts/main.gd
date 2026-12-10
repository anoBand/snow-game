extends Node3D
## 메인: 지금 구역(Game.zone())을 만들고, 눈 내림 · 폭설 경보(패널티) · 진행 판정 · 후임 수입 ·
## 다음 구역 이동 · 전역 엔딩 · 저장 · 메뉴를 돌린다.

var grid: SnowGrid
var field: SnowField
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
var _debug_log := false ## 개발용 주소 옵션을 쓸 때만 콘솔에 진행을 찍는다(브라우저 확인용)
var _query := ""
var _dev := false ## 개발용 단축키(웹 에디터에서 실행한 디버그 빌드, 또는 주소에 ?dev)

const AUTOSAVE_S := 15.0
const ZONE_TOOL := ["hand", "bucket", "pusher", "jet", "plow", "sun"] ## 개발용: 구역별로 쥐여 줄 도구
const DEV_HELP := "개발용 키  1: 코인 +1천  2: 코인 +1만  3: 지금 구역 개통  4: 다음 구역  5: 다음 도구  6: 폭설 시작/끝  7: 전역 화면  0: 이 안내 숨기기"


func _ready() -> void:
	Game.load_game()
	_query = _web_query()
	_debug_log = _query != ""
	_dev = OS.is_debug_build() or _query.contains("dev")
	_apply_debug_zone()
	var b := Game.balance
	var z := Game.zone()
	_font = load(WorldBuilder.FONT_PATH)
	_rng.randomize()

	grid = SnowGrid.new()
	grid.setup(z, b.pile)
	if Game.saved_depths.size() == grid.depths.size():
		grid.depths = Game.saved_depths

	_build_environment()
	var world := WorldBuilder.build(self, z)
	_npcs = world.npcs

	field = SnowField.new()
	field.grid = grid
	add_child(field)

	sfx = Sfx.new()
	sfx.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(sfx)

	player = Player.new()
	player.grid = grid
	player.field = field
	player.sfx = sfx
	player.npcs = _npcs
	player.dump_sides = z.get("dump_sides", [])
	var sp: Array = z.spawn
	player.load_state(Game.saved_player if not Game.saved_player.is_empty() else
		{"x": float(sp[0]), "y": 0.05, "z": float(sp[1]), "yaw": deg_to_rad(float(sp[2])), "pitch": -0.2})
	add_child(player)
	player.menu_requested.connect(_open_menu.bind(false))
	player.shop_requested.connect(_open_shop)

	hud = Hud.new()
	hud.player = player
	add_child(hud)
	hud.resume_requested.connect(_resume)
	hud.reset_requested.connect(_reset)
	hud.next_zone_requested.connect(_go_next_zone)

	_snow_fx = _make_snow(500, 0.0, 0.05)
	_storm_fx = _make_snow(900, 2.5, 0.06)
	_storm_fx.emitting = false
	_gust_fx = _make_gust()

	Game.coins_popped.connect(_pop_coins)
	Game.coins_changed.connect(func(c: int) -> void:
		if c >= _cheapest_price():
			Game.say_once("shop_hint", "shop_hint"))
	Game.zone_cleared.connect(_on_zone_cleared)
	_storm_t = float(b.storm.first_s)
	Game.progress_changed.emit(grid.clear_ratio())
	Game.carried_changed.emit(Game.carried_l, Game.capacity_l())
	_open_menu(true)
	if _dev:
		hud.show_dev_help(DEV_HELP)
	if _debug_log:
		print("ZONE_READY %d coins=%d tool=%s" % [Game.zone_index, int(Game.coins), Game.tool_id()])
	_start_debug()


func _web_query() -> String:
	if OS.has_feature("web"):
		return str(JavaScriptBridge.eval("window.location.search", true))
	return ""


## 개발용: ?zone=N 이면 그 구역에서 그 구역 도구를 들고 시작한다(저장은 덮어쓰지 않는 새 상태).
func _apply_debug_zone() -> void:
	var m := RegEx.create_from_string("zone=(\\d+)").search(_query)
	if m == null:
		return
	var n := clampi(int(m.get_string(1)), 0, Game.zones().size() - 1)
	Game.reset_game()
	Game.zone_index = n
	for i in range(n):
		Game.cleared_zones.append(i)
	for k in range(1, n + 1):
		Game.levels[ZONE_TOOL[k]] = 1
	Game.coins = 300.0
	Game.flags["shop_hint"] = true


func _start_debug() -> void:
	var q := _query
	if q.contains("storm"):
		_storm_t = 1.0
	if q.contains("autostart") or q.contains("demo") or q.contains("storm") or q.contains("talk") or q.contains("zone="):
		_resume()
	if q.contains("talk") and not _npcs.is_empty():
		var base: Vector3 = _npcs[0].base
		var to := Vector3((grid.road_x_min + grid.road_x_max) * 0.5, 0, (grid.road_z_min + grid.road_z_max) * 0.5) - base
		to.y = 0
		var stand := base + to.normalized() * 2.2
		player.load_state({"x": stand.x, "y": 0.05, "z": stand.z, "yaw": atan2(to.x, to.z), "pitch": -0.05})
		get_tree().create_timer(1.5).timeout.connect(func() -> void: print("TALK_READY " + player.hint))
	if q.contains("shop"):
		Game.coins = 260.0
		Game.coins_changed.emit(int(Game.coins))
		_open_shop()
	if q.contains("ending"):
		get_tree().create_timer(0.5).timeout.connect(_show_ending)
	if q.contains("demo"):
		_run_demo()


func _build_environment() -> void:
	var ext := maxf(grid.nx, grid.nz) * grid.cell * 0.5
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("c4cdd7")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("c0cbe0")
	env.ambient_light_energy = 0.5
	env.fog_enabled = true
	env.fog_light_color = Color("c4cdd7")
	env.fog_density = 0.012 * clampf(25.0 / maxf(ext, 1.0), 0.3, 1.0)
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


func _process(delta: float) -> void:
	Game.play_time += delta
	Game.add_income(delta)

	# 포인터 잠금이 풀리면(웹에서 Esc) 일시정지
	if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		_was_captured = true
	elif _was_captured:
		_open_menu(false)
		return

	var sf: Dictionary = Game.zone().snowfall
	var rate := float(sf.rate_m_per_min) / 60.0
	if _storm_left > 0.0:
		rate *= float(sf.storm_multiplier)

	_tick += delta
	if _tick >= 0.5:
		var ratio := grid.snowfall(rate * _tick)
		field.mark_dirty()
		_tick = 0.0
		Game.progress_changed.emit(ratio)
		var goal := float(Game.zone().clear_ratio)
		if ratio >= 0.5 * goal:
			Game.say_once("half_%d" % Game.zone_index, "half")
		if ratio >= goal:
			Game.clear_zone()

	_update_storm(delta, sf)
	_face_player()

	var above := player.global_position + Vector3(0, 8.0, 0)
	_snow_fx.global_position = above
	_storm_fx.global_position = above

	_save_t += delta
	if _save_t >= AUTOSAVE_S:
		_save()


## 폭설 경보: 눈이 많이 내리고, 추위로 몸이 굳고(제설차 안은 빼고), 치운 곳에 눈보라가 몰린다.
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
		if _drift_t <= 0.0:
			_drift_t = float(st.drift_every_s)
			var x := _rng.randf_range(grid.road_x_min, grid.road_x_max)
			var z := _rng.randf_range(grid.road_z_min, grid.road_z_max)
			grid.drift(x, z, float(sf.drift_radius), float(sf.drift_depth))
			field.mark_dirty()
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


## 보급관은 가까이 온 플레이어 쪽으로 몸을 돌린다.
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
	for u in Game.visible_upgrades():
		var p := Game.price(u.id)
		if p >= 0:
			best = mini(best, p)
	return best


func _on_zone_cleared(_bonus: int) -> void:
	sfx.play("fanfare", 0.0)
	_save()
	if bool(Game.zone().get("final", false)):
		Game.finished = true
		_save()
		get_tree().create_timer(4.0).timeout.connect(_show_ending)


# ---------- 개발용 단축키 ----------

func _unhandled_input(event: InputEvent) -> void:
	if not _dev or not (event is InputEventKey) or not event.pressed or event.echo:
		return
	var k: Key = event.physical_keycode
	if not k in [KEY_0, KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_6, KEY_7]:
		return
	# 다음 구역(4)은 장면을 다시 불러오므로 먼저 처리 끝 표시
	get_viewport().set_input_as_handled()
	match k:
		KEY_1:
			_dev_coins(1000)
		KEY_2:
			_dev_coins(10000)
		KEY_3:
			_dev_clear()
		KEY_4:
			_dev_next_zone()
		KEY_5:
			_dev_next_tool()
		KEY_6:
			_dev_storm()
		KEY_7:
			_show_ending()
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


## 도로 눈을 모두 없애고 개통(보너스 · 진급 포함).
func _dev_clear() -> void:
	for i in range(grid.depths.size()):
		if grid.dump_mask[i] == 0:
			grid.depths[i] = 0.0
	field.mark_dirty()
	Game.progress_changed.emit(grid.clear_ratio())
	if Game.is_cleared():
		_dev_say("도로 눈을 모두 치움(이미 개통)")
	else:
		Game.clear_zone()
		_dev_say("%s 개통" % str(Game.zone().name))


func _dev_next_zone() -> void:
	if not Game.has_next_zone():
		_dev_say("마지막 구역이다. 7로 전역 화면")
		return
	if not Game.is_cleared():
		_dev_clear()
	_dev_say("다음 구역으로: " + Game.next_zone_name())
	_go_next_zone()


## 다음 단계 도구를 공짜로(구역 제한 없이).
func _dev_next_tool() -> void:
	var order: Array = Game.TOOL_ORDER
	var idx := order.find(Game.tool_id())
	if idx < 0 or idx + 1 >= order.size():
		_dev_say("이미 마지막 도구")
		return
	var next: String = order[idx + 1]
	Game.levels[next] = 1
	Game.carried_l = 0.0
	Game.upgrades_changed.emit()
	Game.carried_changed.emit(Game.carried_l, Game.capacity_l())
	_dev_say("도구: " + str(Game.balance.tools[next].name))


func _dev_storm() -> void:
	if _storm_left > 0.0:
		_storm_left = 0.01
		_dev_say("폭설 끝")
	else:
		_storm_t = 0.0
		_dev_say("폭설 시작")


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


func _go_next_zone() -> void:
	if not Game.advance_zone():
		return
	sfx.stop_loops()
	Game.save_game(PackedFloat32Array(), {})
	get_tree().paused = false
	get_tree().reload_current_scene()


func _open_shop() -> void:
	if hud.menu_visible or _npcs.is_empty():
		return
	_was_captured = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().paused = true
	sfx.stop_loops()
	hud.show_shop(str(_npcs[0].name))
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
	var z := Game.zone()
	if z.has("radio_arrive"):
		Game.say_text_once("arrive_" + str(z.id), str(z.radio_arrive))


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


# ---------- 개발용 자동 데모(브라우저 확인) ----------

func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout


func _run_demo() -> void:
	await _wait(1.0)
	var mode := player.mode
	var r0 := grid.road_liters()
	var c0 := Game.coins
	var sides: Array = Game.zone().get("dump_sides", [])
	var x_dump := sides.has("x+")
	match mode:
		"carry":
			for cycle in range(4):
				var sx := grid.road_x_max - 4.0 - cycle * 1.2 if x_dump else (grid.road_x_min + 4.0 + cycle * 1.2)
				var sz := (grid.road_z_min + grid.road_z_max) * 0.5 - 0.5 + (cycle * 0.8 if x_dump else 0.0)
				player.load_state({"x": sx, "y": 0.05, "z": sz, "yaw": PI, "pitch": -1.0})
				await _wait(0.2)
				for _k in range(4):
					player._cool = 0.0
					player.primary(false)
					await _wait(0.25)
				if x_dump:
					player.load_state({"x": grid.road_x_max - 0.6, "y": 0.05, "z": sz, "yaw": -PI / 2.0, "pitch": -0.6})
				else:
					player.load_state({"x": sx, "y": 0.05, "z": grid.road_z_max - 0.6, "yaw": PI, "pitch": -0.6})
				await _wait(0.3)
				player._cool = 0.0
				player.primary(false)
				await _wait(0.4)
		"push":
			player.debug_hold = true
			for lane in range(4):
				var lx := grid.road_x_min + 6.0 + lane * 1.0
				player.load_state({"x": lx, "y": 0.05, "z": grid.road_z_min + 0.4, "yaw": PI, "pitch": -0.5})
				player.debug_move = Vector2(0, -1)
				await _wait(2.4)
				player.debug_move = Vector2.ZERO
				await _wait(0.2)
			player.debug_hold = false
		"blow":
			var bx := grid.road_x_min + 10.0
			player.load_state({"x": bx, "y": 0.05, "z": grid.road_z_max - 4.0, "yaw": PI, "pitch": -0.2})
			player.debug_hold = true
			await _wait(4.0)
			player.debug_hold = false
			await _wait(0.3)
		"plow":
			player.load_state({"x": grid.road_x_max - 6.0, "y": 0.05, "z": grid.road_z_max - 2.0, "yaw": PI / 2.0, "pitch": -0.15})
			player.debug_hold = true
			player.debug_throttle = 1.0
			await _wait(7.0)
			player.debug_throttle = -1.0
			await _wait(0.8)
			player.debug_throttle = 0.0
			player.debug_hold = false
		"melt":
			player.load_state({"x": 0.0, "y": 0.05, "z": grid.road_z_min + 3.0, "yaw": PI, "pitch": -0.3})
			player.debug_hold = true
			await _wait(4.0)
			player.debug_hold = false
			await _wait(0.6)
	await _wait(0.6)
	print("DEMO_DONE mode=%s cleared_L=%d coins=+%d progress=%d%%" % [mode, int(r0 - grid.road_liters()), int(Game.coins - c0), int(grid.clear_ratio() * 100.0)])
