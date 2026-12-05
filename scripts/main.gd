extends Node3D
## 메인: 세계를 만들고, 눈 내림 · 폭설 · 진행 판정 · 저장 · 메뉴를 돌린다.

var grid: SnowGrid
var field: SnowField
var player: Player
var hud: Hud
var sfx: Sfx

var _snow_fx: CPUParticles3D
var _storm_fx: CPUParticles3D
var _tick := 0.0
var _save_t := 0.0
var _storm_t := 0.0
var _storm_left := 0.0
var _was_captured := false
var _font: Font

const SPAWN := {"x": -8.0, "y": 0.05, "z": -1.0, "yaw": -PI / 2.0, "pitch": -0.25}
const AUTOSAVE_S := 15.0


func _ready() -> void:
	Game.load_game()
	var b := Game.balance
	_font = load(WorldBuilder.FONT_PATH)
	_build_environment()
	WorldBuilder.build(self, b.zone)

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
	player.load_state(Game.saved_player if not Game.saved_player.is_empty() else SPAWN)
	add_child(player)
	player.menu_requested.connect(_open_menu.bind(false))

	hud = Hud.new()
	hud.player = player
	add_child(hud)
	hud.resume_requested.connect(_resume)
	hud.reset_requested.connect(_reset)

	_snow_fx = _make_snow(500, 0.0, 0.05)
	_storm_fx = _make_snow(900, 2.5, 0.06)
	_storm_fx.emitting = false

	Game.coins_popped.connect(_pop_coins)
	Game.zone_cleared.connect(func(_bonus: int) -> void:
		sfx.play("fanfare", 0.0)
		_save())
	_storm_t = float(b.snowfall.storm_first_s)
	Game.progress_changed.emit(grid.clear_ratio())
	Game.carried_changed.emit(Game.carried_l, Game.capacity_l())
	_open_menu(true)

	# 개발용: 주소 끝에 ?autostart(메뉴 건너뛰기), ?demo(자동으로 담기·버리기)
	var q := _web_query()
	if q.contains("autostart") or q.contains("demo"):
		_resume()
	if q.contains("demo"):
		_run_demo()


func _web_query() -> String:
	if OS.has_feature("web"):
		return str(JavaScriptBridge.eval("window.location.search", true))
	return ""


func _run_demo() -> void:
	await get_tree().create_timer(1.0).timeout
	for cycle in range(4):
		player.load_state({"x": -6.0 + cycle * 1.2, "y": 0.05, "z": -1.0, "yaw": PI, "pitch": -1.0})
		await get_tree().create_timer(0.2).timeout
		for _k in range(4):
			player._cool = 0.0
			player.primary()
			await get_tree().create_timer(0.25).timeout
		player.load_state({"x": -6.0 + cycle * 1.2, "y": 0.05, "z": 1.6, "yaw": PI, "pitch": -0.75})
		await get_tree().create_timer(0.3).timeout
		player._cool = 0.0
		player.primary()
		await get_tree().create_timer(0.4).timeout
	player.load_state({"x": -3.0, "y": 0.05, "z": -0.5, "yaw": PI * 0.8, "pitch": -0.45})
	print("DEMO_DONE")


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
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.albedo_color = Color(1, 1, 1, 0.95)
	q.material = m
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
		if ratio >= 0.5 * float(Game.balance.zone.clear_ratio):
			Game.say_once("half", "half")
		if ratio >= float(Game.balance.zone.clear_ratio):
			Game.clear_zone()

	# 폭설 경보
	if _storm_left > 0.0:
		_storm_left -= delta
		if _storm_left <= 0.0:
			_storm_fx.emitting = false
			Game.storm_changed.emit(false)
			Game.say("storm_end")
			_storm_t = float(sf.storm_every_s)
	else:
		_storm_t -= delta
		if _storm_t <= 0.0:
			_storm_left = float(sf.storm_duration_s)
			_storm_fx.emitting = true
			Game.storm_changed.emit(true)
			Game.say("storm")

	var above := player.global_position + Vector3(0, 8.0, 0)
	_snow_fx.global_position = above
	_storm_fx.global_position = above

	_save_t += delta
	if _save_t >= AUTOSAVE_S:
		_save()


func _save() -> void:
	_save_t = 0.0
	Game.save_game(grid.depths, player.save_state())


func _open_menu(first: bool) -> void:
	_was_captured = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().paused = true
	hud.show_menu(first)
	if not first:
		_save()


func _resume() -> void:
	hud.hide_menu()
	get_tree().paused = false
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
