class_name Player
extends CharacterBody3D
## 1인칭 플레이어. 도구 모드(Game.tool_mode())에 따라 조작이 바뀐다.
##   carry(맨손 · 양동이): 클릭 한 번에 담기, 말뚝 너머(버리는 곳)를 보고 클릭하면 버리기
##   push(넉가래): 누른 채 걸으면 날이 지나간 자리의 눈이 모이고, 날이 버리는 곳에 들어가면 버려진다
##   blow(비행기 엔진): 누르는 동안 바라보는 쪽 부채꼴로 바람, 열이 차면 과열
##   plow(제설차): W/S · A/D로 운전, 누르고 있으면 날이 내려가 가까운 버리는 곳(말뚝 너머) 쪽으로 뿌린다
##   melt(인공 태양): 조준한 곳에 태양이 떠서 녹인다, 에너지가 떨어지면 충전
## 판매 NPC를 보고 클릭하면 상점, 넓히기 표지판을 보고 클릭하면 그 구역을 연다. 마우스 휠로 도구를 바꾼다.

signal menu_requested
signal shop_requested(npc_id: String)
signal expand_requested(plot_id: String)

var grid: SnowGrid
var field: SnowField
var sfx: Sfx
var npcs: Array = [] ## [{id, node, base, name}] (main이 넣어 줌)
var frontier: Frontier ## 넓히기 표지판 목록(main이 넣어 줌)

var camera: Camera3D
var view: ViewModel
var aim: Dictionary = {}
var hint := ""
var gauge_text := ""
var gauge_value := 0.0
var gauge_alert := false
var mode := "carry"
var yaw := 0.0 ## 걸을 때 몸 방향
var pitch := 0.0
var look_yaw := 0.0 ## 제설차 안에서 고개 돌린 정도(몸 기준)
var shiver_left := 0.0 ## 추위로 몸이 굳어 못 움직이는 남은 시간

# 개발용(브라우저 확인): 누르고 있는 것처럼, 가속 · 핸들
var debug_hold := false
var debug_throttle := 0.0
var debug_steer := 0.0
var debug_move := Vector2.ZERO

var _marker: MeshInstance3D
var _marker_mat: StandardMaterial3D
var _puff: CPUParticles3D
var _jet_fx: CPUParticles3D
var _plow_fx: CPUParticles3D
var _pusher: Rigs.Pusher
var _plow: Rigs.Plow
var _sun: Rigs.Sun
var _cool := 0.0
var _phase := 0.0
var _heat := 0.0
var _overheated := false
var _energy := 1.0
var _depleted := false
var _speed := 0.0
var _prev_blade := Vector2.INF
var _bank_l := 0.0
var _bank_pos := Vector3.ZERO
var _bank_t := 0.0
var _act_t := 0.0
var _push_sound_t := 0.0
var _plow_acc_l := 0.0
var _plow_acc_pos := Vector2.ZERO
var _plow_acc_n := 0
var _blocked_t := 0.0 ## 깊은 눈더미에 막혔다는 안내를 잠깐 보여 준다

const GRAVITY := 12.0
const ACT_STEP := 0.1 ## 바람 · 녹이기를 계산하는 간격(초)
const C_AIM_SCOOP := Color(1, 1, 1, 0.9)
const C_AIM_DUMP := Color(1.0, 0.55, 0.15, 0.95)
const C_AIM_FULL := Color(1.0, 0.25, 0.2, 0.9)
const C_AIM_FAR := Color(0.6, 0.65, 0.7, 0.6)
const C_AIM_SUN := Color(1.0, 0.85, 0.4, 0.9)


func _ready() -> void:
	var col := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.3
	cap.height = 1.7
	col.shape = cap
	col.position.y = 0.85
	add_child(col)

	camera = Camera3D.new()
	camera.position.y = 1.6
	camera.near = 0.03
	camera.far = 1500.0
	camera.fov = 75.0
	add_child(camera)
	camera.current = true

	view = ViewModel.new()
	camera.add_child(view)

	_pusher = Rigs.Pusher.new()
	add_child(_pusher)
	_plow = Rigs.Plow.new()
	add_child(_plow)
	_sun = Rigs.Sun.new()
	add_child(_sun)

	# 조준 표시(바닥의 고리)
	_marker = MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.9
	tm.outer_radius = 1.0
	tm.rings = 24
	tm.ring_segments = 3
	_marker.mesh = tm
	_marker_mat = StandardMaterial3D.new()
	_marker_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_marker_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_marker.material_override = _marker_mat
	_marker.top_level = true
	_marker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_marker)

	_puff = _particles(16, 0.55, 1.2, 2.6, 55.0, Vector3(0, -7.0, 0), 0.03, 0.07)
	_puff.one_shot = true
	_puff.explosiveness = 1.0
	_puff.top_level = true
	add_child(_puff)

	# 비행기 엔진 바람(카메라 앞으로)
	_jet_fx = _particles(140, 0.7, 10.0, 16.0, 14.0, Vector3(0, -1.5, 0), 0.04, 0.12)
	_jet_fx.direction = Vector3(0, 0, -1)
	_jet_fx.local_coords = false
	_jet_fx.position = Vector3(0.19, -0.35, -0.85)
	camera.add_child(_jet_fx)

	# 제설차가 옆으로 뿌리는 눈
	_plow_fx = _particles(120, 0.8, 4.0, 7.0, 25.0, Vector3(0, -9.0, 0), 0.06, 0.16)
	_plow_fx.local_coords = false
	_plow.add_child(_plow_fx)

	Game.upgrades_changed.connect(_apply_mode)
	Game.tool_changed.connect(func(_t: String) -> void: _apply_mode())
	Game.carried_changed.connect(func(c: float, capacity: float) -> void:
		var r := c / capacity if capacity > 0.0 else 0.0
		view.set_fill(r)
		_pusher.set_load(r))
	_apply_mode()


func _particles(amount: int, life: float, v0: float, v1: float, spread: float, gravity: Vector3, s0: float, s1: float) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.emitting = false
	p.amount = amount
	p.lifetime = life
	p.direction = Vector3.UP
	p.spread = spread
	p.initial_velocity_min = v0
	p.initial_velocity_max = v1
	p.gravity = gravity
	p.scale_amount_min = s0
	p.scale_amount_max = s1
	var bm := BoxMesh.new()
	bm.size = Vector3.ONE
	bm.material = WorldBuilder.mat(Color("f4f7fb"))
	p.mesh = bm
	return p


## 도구가 바뀌면(상점에서 샀을 때) 모델 · 카메라 높이를 바꾼다.
func _apply_mode() -> void:
	var before := mode
	mode = Game.tool_mode()
	var st := Game.tool_stats()
	view.set_tool(Game.tool_id())
	_pusher.visible = mode == "push"
	_plow.visible = mode == "plow"
	view.visible = mode in ["carry", "blow", "melt"]
	camera.position.y = 2.3 if mode == "plow" else 1.6
	if mode == "push":
		_pusher.set_width(float(st.blade_width))
	if mode == "plow":
		_plow.set_width(float(st.blade_width))
		if before != "plow":
			look_yaw = 0.0
	if mode != "blow":
		_jet_fx.emitting = false
		sfx_loop("jet", 0.0)
	if mode != "plow":
		sfx_loop("engine", 0.0)
		_plow_fx.emitting = false
	if mode != "melt":
		sfx_loop("sun", 0.0)
	_apply_look()


func sfx_loop(n: String, level: float, pitch: float = 1.0) -> void:
	if sfx != null:
		sfx.loop(n, level, pitch)


func _apply_look() -> void:
	rotation.y = yaw
	if camera == null:
		return
	if mode == "plow":
		camera.rotation = Vector3(pitch, look_yaw, 0)
	else:
		camera.rotation = Vector3(pitch, 0, 0)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			var sens: float = float(Game.balance.player.mouse_sensitivity) * float(Game.settings.sensitivity)
			if mode == "plow":
				look_yaw = clampf(look_yaw - event.relative.x * sens, -1.9, 1.9)
			else:
				yaw -= event.relative.x * sens
			pitch = clampf(pitch - event.relative.y * sens, -1.45, 1.45)
			_apply_look()
	elif event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			Game.cycle_tool(-1 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1)
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			# 웹에서는 Esc로 계속한 뒤 첫 클릭에 마우스를 다시 잡는다
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			return
		primary(false)
	elif event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		menu_requested.emit()


func _key(a: Key, b: Key) -> float:
	return 1.0 if Input.is_physical_key_pressed(a) or Input.is_physical_key_pressed(b) else 0.0


func _held() -> bool:
	if debug_hold:
		return true
	return Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) \
		and not _interacting()


## 보급관이나 표지판을 보고 있는지.
func _interacting() -> bool:
	return aim.has("npc") or aim.has("sign")


## (x, z)의 눈이 너무 깊어 걸어 들어갈 수 없는지(지금 선 곳보다 높을 때만).
func _too_deep(x: float, z: float) -> bool:
	if not grid.contains(x, z):
		return false
	var h := grid.height_at(x, z)
	return h > float(Game.balance.player.deep_block) and h > grid.height_at(position.x, position.z) + 0.05


func forward_xz() -> Vector2:
	return Vector2(-sin(yaw), -cos(yaw))


# ---------- 이동 ----------

func _physics_process(delta: float) -> void:
	if mode == "plow":
		_drive(delta)
		return
	var stats := Game.tool_stats()
	var input := Vector2(_key(KEY_D, KEY_RIGHT) - _key(KEY_A, KEY_LEFT), _key(KEY_S, KEY_DOWN) - _key(KEY_W, KEY_UP))
	if debug_move != Vector2.ZERO:
		input = debug_move
	if shiver_left > 0.0:
		input = Vector2.ZERO
	var dir := transform.basis * Vector3(input.x, 0.0, input.y)
	dir.y = 0.0
	if dir.length() > 0.001:
		dir = dir.normalized()
	var cap := Game.capacity_l()
	var fill := Game.carried_l / cap if cap > 0.0 else 0.0
	var speed: float = float(stats.walk_speed)
	if mode == "carry":
		speed *= 1.0 - float(Game.balance.player.carry_slow) * fill
	elif mode == "push" and _held():
		speed *= float(stats.push_slow) * (float(stats.full_slow) if fill >= 0.99 else 1.0)
	if grid.contains(position.x, position.z) and mode != "push":
		# 깊은 눈에서는 느려진다(넉가래는 날이 길을 낸다)
		speed *= 1.0 - clampf(grid.height_at(position.x, position.z) / 0.4, 0.0, 1.0) * 0.3
	velocity.x = dir.x * speed
	velocity.z = dir.z * speed
	# 깊은 눈더미(버린 눈이 쌓였던 곳)는 걸어서 못 들어간다 → 먼저 퍼내야 한다
	if dir.length() > 0.001:
		if absf(dir.x) > 0.01 and _too_deep(position.x + signf(dir.x) * 0.45, position.z):
			velocity.x = 0.0
			_blocked_t = 1.0
		if absf(dir.z) > 0.01 and _too_deep(position.x, position.z + signf(dir.z) * 0.45):
			velocity.z = 0.0
			_blocked_t = 1.0
	if is_on_floor():
		velocity.y = -0.1
	else:
		velocity.y -= GRAVITY * delta
	move_and_slide()
	var moving := dir.length() > 0.001
	if moving:
		_phase += delta * speed * 2.6
	view.bob(_phase, 1.0 if moving else 0.0)
	if mode == "push":
		_push(delta)


## 제설차 운전.
func _drive(delta: float) -> void:
	var st := Game.tool_stats()
	var max_speed: float = float(st.max_speed)
	var throttle := debug_throttle if debug_throttle != 0.0 else _key(KEY_W, KEY_UP) - _key(KEY_S, KEY_DOWN)
	var steer := debug_steer if debug_steer != 0.0 else _key(KEY_A, KEY_LEFT) - _key(KEY_D, KEY_RIGHT)
	var target := throttle * max_speed * (1.0 if throttle >= 0.0 else 0.4)
	var accel: float = float(st.accel) * (2.0 if signf(target) != signf(_speed) and absf(_speed) > 0.1 else 1.0)
	_speed = move_toward(_speed, target, accel * delta)
	var turn := steer * float(st.turn_rate) * clampf(_speed / 3.0, -1.0, 1.0)
	yaw += turn * delta
	_plow.steer(steer)
	var f := forward_xz()
	velocity = Vector3(f.x * _speed, -0.1 if is_on_floor() else velocity.y - GRAVITY * delta, f.y * _speed)
	move_and_slide()
	# 벽에 막히면 속도가 줄어든다
	var real := get_real_velocity()
	if absf(_speed) > 0.5 and Vector2(real.x, real.z).length() < absf(_speed) * 0.3:
		_speed *= 0.5
	_apply_look()
	_plow_work(delta, st)
	var r := absf(_speed) / max_speed
	sfx_loop("engine", 0.35 + 0.45 * r, 0.7 + 0.7 * r)


# ---------- 매 프레임 ----------

func _process(delta: float) -> void:
	_cool = maxf(0.0, _cool - delta)
	_blocked_t = maxf(0.0, _blocked_t - delta)
	_bank_t += delta
	if _bank_l > 0.0 and _bank_t > 0.5:
		Game.earn(_bank_l, _bank_pos, false)
		_bank_l = 0.0
		_bank_t = 0.0
	# 추위로 굳었을 때: 덜덜 떨림
	if shiver_left > 0.0:
		shiver_left = maxf(0.0, shiver_left - delta)
		var k := 1.0 if Game.settings.shake else 0.0
		camera.h_offset = randf_range(-0.012, 0.012) * k
		camera.v_offset = randf_range(-0.008, 0.008) * k
	else:
		camera.h_offset = 0.0
		camera.v_offset = 0.0
	var st := Game.tool_stats()
	_update_aim(st)
	match mode:
		"carry":
			_update_marker_carry(st)
			if float(st.hold) >= 1.0 and _cool <= 0.0 and _held():
				primary(true)
			var cap := Game.capacity_l()
			gauge_text = "들고 있는 눈 %d / %d L" % [int(round(Game.carried_l)), int(round(cap))]
			gauge_value = Game.carried_l / cap if cap > 0.0 else 0.0
			gauge_alert = false
		"push":
			_marker.visible = false
			var cap := Game.capacity_l()
			var full := Game.carried_l >= cap - 0.5
			gauge_text = "넉가래 앞 눈 %d / %d L" % [int(round(Game.carried_l)), int(round(cap))]
			gauge_value = Game.carried_l / cap if cap > 0.0 else 0.0
			gauge_alert = full
			hint = "꽉 찼다 → 말뚝 너머까지 밀어 넣기" if full else "누른 채 밀기 → 말뚝 너머로 밀어 넣기"
		"blow":
			_marker.visible = false
			_blow(delta, st)
		"plow":
			_marker.visible = false
			gauge_text = "속도 %d km/h" % int(absf(_speed) * 3.6)
			gauge_value = absf(_speed) / float(st.max_speed)
			gauge_alert = false
			hint = "W/S 가속 · 후진, A/D 핸들 · 누르고 있으면 날 내림 (눈은 가까운 말뚝 너머로)"
		"melt":
			_melt(delta, st)
	if _blocked_t > 0.0 and mode != "plow":
		hint = "눈더미가 너무 깊다 → 먼저 퍼내기"
	if aim.has("npc"):
		_marker.visible = false
		hint = "클릭: %s (보급)" % aim.npc.name
		view.set_activity(0.0, _energy)
	elif aim.has("sign"):
		_marker.visible = false
		var price := Game.expand_price(str(aim.sign.id))
		if Game.coins >= price:
			hint = "클릭: '%s' 넓히기 · %d 코인" % [aim.sign.name, price]
		else:
			hint = "'%s' 넓히기 · %d 코인 (모자람)" % [aim.sign.name, price]
		view.set_activity(0.0, _energy)


func shiver(duration: float) -> void:
	if mode == "plow":
		return
	shiver_left = maxf(shiver_left, duration)


func _update_aim(st: Dictionary) -> void:
	var origin := camera.global_position
	var fwd := -camera.global_basis.z
	aim = {}
	if mode == "carry":
		var max_reach := maxf(float(Game.balance.player.reach), float(st.dump_reach))
		aim = grid.raycast(origin, fwd, max_reach)
		if aim.get("hit", false):
			var dist := (aim.pos as Vector3).distance_to(origin)
			var limit: float = float(st.dump_reach) if aim.get("dump", false) else float(Game.balance.player.reach)
			aim["far"] = dist > limit
	elif mode == "melt":
		aim = grid.raycast(origin, fwd, float(st.reach))
	# 보급관 · 표지판을 보고 있으면(눈보다 가까우면) 상호작용이 우선
	var reach := float(Game.balance.player.talk_reach)
	var best := INF
	var pick := {}
	for n in npcs:
		var t := Interact.ray_hits_npc(origin, fwd, n.base, 0.4, 1.9, reach)
		if t >= 0.0 and t < best:
			best = t
			pick = {"npc": n}
	if frontier != null:
		for sg in frontier.signs:
			var board: Vector3 = sg.base + Vector3(0, Frontier.SIGN_BOARD_Y, 0)
			var t := Interact.ray_hits_npc(origin, fwd, board, Frontier.SIGN_RADIUS, Frontier.SIGN_HEIGHT, reach)
			if t >= 0.0 and t < best:
				best = t
				pick = {"sign": sg}
	if not pick.is_empty() and (not aim.get("hit", false) or best < (aim.pos as Vector3).distance_to(origin)):
		aim = pick


func _update_marker_carry(st: Dictionary) -> void:
	var on: bool = aim.get("hit", false) and aim.get("zone", false)
	_marker.visible = on
	if not on:
		hint = ""
		return
	var r: float = float(st.scoop_radius)
	var p: Vector3 = aim.pos
	var full := Game.carried_l >= Game.capacity_l() - 0.5
	if aim.far:
		_marker_mat.albedo_color = C_AIM_FAR
		hint = "너무 멀다"
	elif aim.dump:
		r = float(Game.balance.pile.radius)
		_marker_mat.albedo_color = C_AIM_DUMP
		hint = "클릭: 버리기" if Game.carried_l > 0.0 else ""
	elif full:
		_marker_mat.albedo_color = C_AIM_FULL
		hint = "가득 찼다 → 말뚝 너머를 보고 클릭해서 버리기"
	else:
		_marker_mat.albedo_color = C_AIM_SCOOP
		hint = "클릭: 눈 담기"
	_marker.global_position = p + Vector3(0, 0.03, 0)
	_marker.scale = Vector3(r, 0.4, r)


## 클릭 한 번: 보급관이면 상점, 표지판이면 넓히기, 담기 모드면 담기 / 버리기.
func primary(held: bool) -> void:
	if aim.has("npc"):
		if not held:
			shop_requested.emit(str(aim.npc.id))
		return
	if aim.has("sign"):
		if not held:
			expand_requested.emit(str(aim.sign.id))
		return
	if mode != "carry" or _cool > 0.0:
		return
	var st := Game.tool_stats()
	_cool = float(st.cooldown)
	if not (aim.get("hit", false) and aim.get("zone", false)) or aim.get("far", false):
		if not held:
			sfx.play("deny", 0.02, -10.0)
		return
	var p: Vector3 = aim.pos
	if aim.dump:
		_dump_at(p, held)
		return
	var room := Game.capacity_l() - Game.carried_l
	if room <= 0.5:
		if not held:
			sfx.play("deny", 0.02, -6.0)
		Game.say_once("full", "full")
		return
	var got := grid.scoop(p.x, p.z, float(st.scoop_radius), float(st.scoop_depth), room)
	if got <= 0.05:
		if not held:
			sfx.play("deny", 0.02, -12.0)
		return
	Game.add_carried(got)
	field.mark_dirty()
	sfx.play("crunch", 0.15)
	view.play_scoop()
	_emit_puff(p)


func _dump_at(p: Vector3, held: bool) -> void:
	if Game.carried_l <= 0.0:
		if not held:
			sfx.play("deny", 0.02, -10.0)
		return
	var put := grid.deposit(p.x, p.z, Game.carried_l, float(Game.balance.pile.radius))
	if put <= 0.0:
		sfx.play("deny")
		return
	field.mark_dirty()
	Game.earn(put, p + Vector3(0, 0.6, 0), true)
	sfx.play("thud", 0.1)
	sfx.play("coin", 0.03, -4.0)
	view.play_dump()
	_emit_puff(p)


# ---------- 넉가래 ----------

func _push(delta: float) -> void:
	var st := Game.tool_stats()
	var held := _held()
	_pusher.set_down(held)
	var f := forward_xz()
	var blade := Vector2(position.x, position.z) + f * 0.95
	if not held:
		_prev_blade = Vector2.INF
		return
	_push_sound_t -= delta
	# 날이 버리는 곳(말뚝 너머)에 들어가면 모은 눈을 거기에 버린다
	var front := blade + f * 0.2
	if grid.contains(front.x, front.y) and grid.is_dump(front.x, front.y):
		if Game.carried_l > 0.5:
			var put := grid.deposit(front.x, front.y, Game.carried_l, 0.6, true)
			if put > 0.0:
				field.mark_dirty()
				Game.earn(put, Vector3(front.x, 0.8, front.y), true)
				sfx.play("thud", 0.1)
				sfx.play("coin", 0.03, -4.0)
				_emit_puff(Vector3(front.x, 0.1, front.y))
		_prev_blade = blade
		return
	if _prev_blade == Vector2.INF:
		_prev_blade = blade
	var moved := blade - _prev_blade
	var along := moved.dot(f)
	if along > 0.0:
		var room := Game.capacity_l() - Game.carried_l
		var c := (blade + _prev_blade) * 0.5
		var got := grid.sweep(c, f, float(st.blade_width), along + 0.02, room)
		if got > 0.0:
			Game.add_carried(got)
			field.mark_dirty()
			if _push_sound_t <= 0.0:
				sfx.play("push", 0.15, -4.0)
				_push_sound_t = 0.25
	_prev_blade = blade


# ---------- 비행기 엔진 ----------

func _blow(delta: float, st: Dictionary) -> void:
	var on := _held() and not _overheated
	if on:
		_heat += delta / float(st.heat_s)
		if _heat >= 1.0:
			_heat = 1.0
			_overheated = true
			on = false
			Game.say_once("overheat", "overheat")
			sfx.play("deny", 0.0, 0.0)
	else:
		_heat = maxf(0.0, _heat - delta / float(st.cool_s))
		if _overheated and _heat <= 0.0:
			_overheated = false
	_jet_fx.emitting = on
	view.set_activity(1.0 if on else 0.0)
	sfx_loop("jet", 0.75 if on else 0.0, 0.9 + 0.3 * _heat)
	if on:
		_act_t += delta
		if _act_t >= ACT_STEP:
			var d3 := -camera.global_basis.z
			var dir := Vector2(d3.x, d3.z)
			if dir.length() > 0.05:
				dir = dir.normalized()
				var o := Vector2(position.x, position.z) + dir * 0.4
				var r := grid.blow(o, dir, float(st.reach), deg_to_rad(float(st.half_angle_deg)), float(st.rate) * _act_t, float(st.throw))
				field.mark_dirty()
				if float(r.dumped) > 0.0:
					var pts: Array = r.points
					var pp: Vector2 = pts[0] if not pts.is_empty() else o
					_bank(float(r.dumped), Vector3(pp.x, 1.0, pp.y))
			_act_t = 0.0
	gauge_text = "과열! 식는 중" if _overheated else "엔진 열 %d%%" % int(_heat * 100.0)
	gauge_value = _heat
	gauge_alert = _overheated or _heat > 0.8
	hint = "과열! 식을 때까지 기다리기" if _overheated else "누르고 있으면 바람 → 말뚝 너머 쪽으로 날리기"


# ---------- 제설차 ----------

func _plow_work(delta: float, st: Dictionary) -> void:
	var held := _held()
	_plow.set_blade_down(held)
	var f := forward_xz()
	var right := Vector2(cos(yaw), -sin(yaw)) ## 몸 기준 오른쪽(+x 로컬)
	var want := grid.nearest_dump_dir(position.x, position.z)
	var side := 1.0 if right.dot(want) >= 0.0 else -1.0
	_plow.set_cast_side(side)
	var width: float = float(st.blade_width)
	var blade := Vector2(position.x, position.z) + f * 3.35
	var moving_fwd := _speed > 0.3
	var emitting := false
	if held and moving_fwd:
		if _prev_blade == Vector2.INF:
			_prev_blade = blade
		var along := (blade - _prev_blade).dot(f)
		if along > 0.0:
			var c := (blade + _prev_blade) * 0.5
			var got := grid.sweep(c, f, width, along + 0.02, 1e9)
			if got > 0.0:
				var land := c + right * side * (width * 0.5 + float(st.cast))
				_plow_acc_l += got
				_plow_acc_pos += land
				_plow_acc_n += 1
				emitting = true
		_prev_blade = blade
	else:
		_prev_blade = Vector2.INF
	# 0.1초마다 뿌린 눈을 한꺼번에 쌓는다(버리는 곳이면 코인, 열린 구역이면 눈 둑)
	_act_t += delta
	if _act_t >= ACT_STEP and _plow_acc_n > 0:
		var lp := _plow_acc_pos / _plow_acc_n
		var to_dump := grid.contains(lp.x, lp.y) and grid.is_dump(lp.x, lp.y)
		if not grid.contains(lp.x, lp.y):
			pass ## 격자 밖(가드레일 너머)으로 날아간 눈은 사라진다
		else:
			var put := grid.deposit(lp.x, lp.y, _plow_acc_l, 1.0, to_dump)
			if to_dump:
				_bank(put, Vector3(lp.x, 1.2, lp.y))
		field.mark_dirty()
		_plow_acc_l = 0.0
		_plow_acc_pos = Vector2.ZERO
		_plow_acc_n = 0
		_act_t = 0.0
	_plow_fx.emitting = emitting
	_plow_fx.position = Vector3(side * (width * 0.5 + 0.2), 0.8, -3.35)
	_plow_fx.direction = Vector3(side, 0.6, -0.2)


# ---------- 인공 태양 ----------

func _melt(delta: float, st: Dictionary) -> void:
	var radius: float = float(st.radius)
	var target_ok: bool = aim.get("hit", false) and aim.get("zone", false)
	var on := _held() and not _depleted and target_ok
	if on:
		_energy -= delta / float(st.energy_s)
		if _energy <= 0.0:
			_energy = 0.0
			_depleted = true
			on = false
	else:
		_energy = minf(1.0, _energy + delta / float(st.recharge_s))
		if _depleted and _energy >= 1.0:
			_depleted = false
	if target_ok:
		var p: Vector3 = aim.pos
		_marker.visible = true
		_marker_mat.albedo_color = C_AIM_SUN if not _depleted else C_AIM_FAR
		_marker.global_position = p + Vector3(0, 0.05, 0)
		_marker.scale = Vector3(radius, 0.4, radius)
		_sun.show_at(p + Vector3(0, 3.0 + radius * 0.6, 0), 1.0 if on else 0.0, radius)
	else:
		_marker.visible = false
		_sun.show_at(_sun.global_position, 0.0, radius)
	view.set_activity(0.15 if on else 0.0, _energy)
	sfx_loop("sun", 0.6 if on else 0.0, 1.0)
	if on:
		_act_t += delta
		if _act_t >= ACT_STEP:
			var p: Vector3 = aim.pos
			var melted := grid.melt(p.x, p.z, radius, float(st.rate) * _act_t)
			field.mark_dirty()
			_bank(melted, p + Vector3(0, 1.5, 0))
			_act_t = 0.0
	gauge_text = "충전 중..." if _depleted else "태양 에너지 %d%%" % int(_energy * 100.0)
	gauge_value = _energy
	gauge_alert = _depleted or _energy < 0.2
	hint = "충전될 때까지 기다리기" if _depleted else ("녹일 곳을 보고 누르고 있기" if target_ok else "")


## 바람 · 제설차 · 태양은 조금씩 자주 버리므로 모아서 0.5초마다 코인.
func _bank(liters: float, pos: Vector3) -> void:
	if liters <= 0.0:
		return
	_bank_l += liters
	_bank_pos = pos


func _emit_puff(p: Vector3) -> void:
	_puff.global_position = p + Vector3(0, 0.05, 0)
	_puff.restart()


func save_state() -> Dictionary:
	return {"x": position.x, "y": position.y, "z": position.z, "yaw": yaw, "pitch": pitch}


func load_state(d: Dictionary) -> void:
	position = Vector3(float(d.get("x", 0.0)), float(d.get("y", 0.05)), float(d.get("z", 0.0)))
	yaw = float(d.get("yaw", 0.0))
	pitch = float(d.get("pitch", 0.0))
	look_yaw = 0.0
	_speed = 0.0
	_prev_blade = Vector2.INF
	if is_inside_tree():
		_apply_look()
