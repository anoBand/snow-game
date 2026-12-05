extends Node3D
## 메인: 세계를 만들고, 눈 내림 · 폭설 경보(패널티) · 진행 판정 · 저장 · 메뉴를 돌린다.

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

const SPAWN := {"x": -8.0, "y": 0.05, "z": -1.0, "yaw": -PI / 2.0, "pitch": -0.25}
const AUTOSAVE_S := 15.0


func _ready() -> void:
	Game.load_game()
	var b := Game.balance
	_font = load(WorldBuilder.FONT_PATH)
	_rng.randomize()
	_build_environment()
	var world := WorldBuilder.build(self, b.zone)
	_npcs = world.npcs

	grid = SnowGrid.new()
	grid.setup(b.zone, b.pile)
	if Game.saved_depths.size() == grid.depths.size():
		grid.depths = Game.saved_depths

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
	player.load_state(Game.saved_player if not Game.saved_player.is_empty() else SPAWN)
	add_child(player)
	player.menu_requested.connect(_open_menu.bind(false))
	player.shop_requested.connect(_open_shop)

	hud = Hud.new()
	hud.player = player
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
	Game.zone_cleared.connect(func(_bonus: int) -> void:
		sfx.play("fanfare", 0.0)
		_save())
	_storm_t = float(b.snowfall.storm_first_s)
	Game.progress_changed.emit(grid.clear_ratio())
	Game.carried_changed.emit(Game.carried_l, Game.capacity_l())
	_open_menu(true)

	# 개발용: 주소 끝에 ?autostart(메뉴 건너뛰기), ?demo(자동으로 담기·버리기), ?storm(곧바로 폭설 경보),
	# ?shop(코인 260으로 상점 열기), ?talk(보급관 앞에 서기)
	var q := _web_query()
	_debug_log = q != ""
	if q.contains("storm"):
		_storm_t = 1.0
	if q.contains("autostart") or q.contains("demo") or q.contains("storm") or q.contains("talk"):
		_resume()
	if q.contains("talk"):
		player.load_state({"x": 1.6, "y": 0.05, "z": -1.0, "yaw": 0.0, "pitch": -0.05})
		get_tree().create_timer(1.5).timeout.connect(func() -> void: print("TALK_READY " + player.hint))
	if q.contains("demo"):
		_run_demo()
	if q.contains("shop"):
		Game.coins = 260.0
		Game.coins_changed.emit(int(Game.coins))
		_resume()
		_open_shop()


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
	env.fog_density = 0.012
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

	# 포인터 잠금이 풀리면(웹에서 Esc) 일시정지
	if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		_was_captured = true
	elif _was_captured:
		_open_menu(false)
		return

	var sf: Dictionary = Game.balance.snowfall
	var rate := float(sf.rate_m_per_min) / 60.0
	if _storm_left > 0.0:
		rate *= float(sf.storm_multiplier)

	_tick += delta
	if _tick >= 0.5:
		grid.snowfall(rate * _tick)
		field.mark_dirty()
		_tick = 0.0
		var ratio := grid.clear_ratio()
		Game.progress_changed.emit(ratio)
		var goal := float(Game.balance.zone.clear_ratio)
		if ratio >= 0.5 * goal:
			Game.say_once("half", "half")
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


## 폭설 경보: 눈이 많이 내리고, 추위로 몸이 굳고, 치운 곳에 눈보라가 몰린다.
func _update_storm(delta: float, sf: Dictionary) -> void:
	if _storm_left > 0.0:
		_storm_left -= delta
		_shiver_t -= delta
		if _shiver_t <= 0.0:
			_shiver_t = float(sf.shiver_every_s)
			var resist := clampf(float(Game.tool_stats().cold_resist), 0.0, 0.9)
			var dur := float(sf.shiver_s) * (1.0 - resist)
			player.shiver(dur)
			hud.frost(dur)
			Game.say_once("shiver", "shiver")
			if _debug_log:
				print("SHIVER")
		_drift_t -= delta
		if _drift_t <= 0.0:
			_drift_t = float(sf.drift_every_s)
			var x := _rng.randf_range(grid.road_x_min, grid.road_x_max)
			var z := _rng.randf_range(grid.z_min, grid.z_min + (grid.nz - 1) * grid.cell)
			grid.drift(x, z, float(sf.drift_radius), float(sf.drift_depth))
			field.mark_dirty()
			_gust_fx.global_position = Vector3(x, 0.8, z)
			_gust_fx.restart()
		if _storm_left <= 0.0:
			_storm_fx.emitting = false
			Game.storm_changed.emit(false)
			Game.say("storm_end")
			_storm_t = float(sf.storm_every_s)
	else:
		_storm_t -= delta
		if _storm_t <= 0.0:
			_storm_left = float(sf.storm_duration_s)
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
		if to.length() < 8.0 and to.length() > 0.3:
			var want := atan2(-to.x, -to.z)
			node.rotation.y = lerp_angle(node.rotation.y, want, 0.1)


func _cheapest_price() -> int:
	var best := 1 << 30
	for u in Game.visible_upgrades():
		var p := Game.price(u.id)
		if p >= 0:
			best = mini(best, p)
	return best


func _open_shop() -> void:
	if hud.menu_visible or _npcs.is_empty():
		return
	_was_captured = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().paused = true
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
	l.pixel_size = 0.005
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	add_child(l)
	l.global_position = pos
	var t := create_tween()
	t.tween_property(l, "global_position", pos + Vector3(0, 0.9, 0), 0.9).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	t.parallel().tween_property(l, "modulate:a", 0.0, 0.9).set_delay(0.3)
	t.tween_callback(l.queue_free)


func _run_demo() -> void:
	await get_tree().create_timer(1.0).timeout
	for cycle in range(4):
		player.load_state({"x": -6.0 + cycle * 1.2, "y": 0.05, "z": -1.0, "yaw": PI, "pitch": -1.0})
		await get_tree().create_timer(0.2).timeout
		for _k in range(4):
			player._cool = 0.0
			player.primary(false)
			await get_tree().create_timer(0.25).timeout
		# 도로 끝에서 적재 구역(건물 오른쪽 옆)을 보고 버리기
		player.load_state({"x": 9.4, "y": 0.05, "z": -1.5 + cycle * 0.9, "yaw": -PI / 2.0, "pitch": -0.6})
		await get_tree().create_timer(0.3).timeout
		player._cool = 0.0
		player.primary(false)
		await get_tree().create_timer(0.4).timeout
	player.load_state({"x": 6.0, "y": 0.05, "z": 1.8, "yaw": -PI * 0.62, "pitch": -0.3})
	print("DEMO_DONE")
