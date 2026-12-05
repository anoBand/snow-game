class_name Player
extends CharacterBody3D
## 1인칭 플레이어: 이동, 시점, 클릭으로 담기 / 적재 구역(도로 양 끝 너머)을 보고 클릭하면 버리기.
## 보급관(NPC)을 보고 클릭하면 상점.

signal menu_requested
signal shop_requested

var grid: SnowGrid
var field: SnowField
var sfx: Sfx

var camera: Camera3D
var view: ViewModel
var aim: Dictionary = {}
var hint := ""
var yaw := 0.0
var pitch := 0.0
var shiver_left := 0.0 ## 추위로 몸이 굳어 못 움직이는 남은 시간
var npcs: Array = [] ## [{node, base, name}] (main이 넣어 줌)

var _marker: MeshInstance3D
var _marker_mat: StandardMaterial3D
var _puff: CPUParticles3D
var _cool := 0.0
var _phase := 0.0

const GRAVITY := 12.0
const C_AIM_SCOOP := Color(1, 1, 1, 0.9)
const C_AIM_DUMP := Color(1.0, 0.55, 0.15, 0.95)
const C_AIM_FULL := Color(1.0, 0.25, 0.2, 0.9)
const C_AIM_FAR := Color(0.6, 0.65, 0.7, 0.6)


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
	camera.fov = 75.0
	add_child(camera)
	camera.current = true

	view = ViewModel.new()
	camera.add_child(view)

	# 조준 표시(바닥의 고리)
	_marker = MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.9
	tm.outer_radius = 1.0
	tm.rings = 16
	tm.ring_segments = 3
	_marker.mesh = tm
	_marker_mat = StandardMaterial3D.new()
	_marker_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_marker_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_marker.material_override = _marker_mat
	_marker.top_level = true
	_marker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_marker)

	# 눈가루 튀는 효과
	_puff = CPUParticles3D.new()
	_puff.emitting = false
	_puff.one_shot = true
	_puff.amount = 16
	_puff.lifetime = 0.55
	_puff.explosiveness = 1.0
	_puff.direction = Vector3.UP
	_puff.spread = 55.0
	_puff.initial_velocity_min = 1.2
	_puff.initial_velocity_max = 2.6
	_puff.gravity = Vector3(0, -7.0, 0)
	_puff.scale_amount_min = 0.03
	_puff.scale_amount_max = 0.07
	var bm := BoxMesh.new()
	bm.size = Vector3.ONE
	bm.material = WorldBuilder.mat(Color("f4f7fb"))
	_puff.mesh = bm
	_puff.top_level = true
	add_child(_puff)

	Game.upgrades_changed.connect(func() -> void: view.set_tool(Game.tool_id()))
	Game.carried_changed.connect(func(c: float, capacity: float) -> void:
		view.set_fill(c / capacity if capacity > 0.0 else 0.0))
	_apply_look()


func _apply_look() -> void:
	rotation.y = yaw
	camera.rotation.x = pitch


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			var sens: float = float(Game.balance.player.mouse_sensitivity) * float(Game.settings.sensitivity)
			yaw -= event.relative.x * sens
			pitch = clampf(pitch - event.relative.y * sens, -1.45, 1.45)
			_apply_look()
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


func _physics_process(delta: float) -> void:
	var stats := Game.tool_stats()
	var input := Vector2(_key(KEY_D, KEY_RIGHT) - _key(KEY_A, KEY_LEFT), _key(KEY_S, KEY_DOWN) - _key(KEY_W, KEY_UP))
	if shiver_left > 0.0:
		input = Vector2.ZERO
	var dir := transform.basis * Vector3(input.x, 0.0, input.y)
	dir.y = 0.0
	if dir.length() > 0.001:
		dir = dir.normalized()
	var cap := Game.capacity_l()
	var fill := Game.carried_l / cap if cap > 0.0 else 0.0
	var speed: float = float(stats.walk_speed) * (1.0 - float(Game.balance.player.carry_slow) * fill)
	if grid.contains(position.x, position.z):
		# 깊은 눈에서는 느려진다
		speed *= 1.0 - clampf(grid.height_at(position.x, position.z) / 0.4, 0.0, 1.0) * 0.3
	velocity.x = dir.x * speed
	velocity.z = dir.z * speed
	if is_on_floor():
		velocity.y = -0.1
	else:
		velocity.y -= GRAVITY * delta
	move_and_slide()
	var moving := dir.length() > 0.001
	if moving:
		_phase += delta * speed * 2.6
	view.bob(_phase, 1.0 if moving else 0.0)


func _process(delta: float) -> void:
	_cool = maxf(0.0, _cool - delta)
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
	var max_reach := maxf(float(Game.balance.player.reach), float(st.dump_reach))
	aim = grid.raycast(camera.global_position, -camera.global_basis.z, max_reach)
	if aim.get("hit", false):
		var dist := (aim.pos as Vector3).distance_to(camera.global_position)
		var limit: float = float(st.dump_reach) if aim.get("dump", false) else float(Game.balance.player.reach)
		aim["far"] = dist > limit
	# 보급관을 보고 있으면(눈보다 가까우면) 상호작용이 우선
	var origin := camera.global_position
	var fwd := -camera.global_basis.z
	for n in npcs:
		var t := Interact.ray_hits_npc(origin, fwd, n.base, 0.4, 1.9, float(Game.balance.player.talk_reach))
		if t >= 0.0 and (not aim.get("hit", false) or t < (aim.pos as Vector3).distance_to(origin)):
			aim = {"npc": n}
			break
	_update_marker(st)
	# 부가 능력: 누르고 있으면 계속
	if float(st.hold) >= 1.0 and _cool <= 0.0 and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED \
			and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		primary(true)


func shiver(duration: float) -> void:
	shiver_left = maxf(shiver_left, duration)


func _update_marker(st: Dictionary) -> void:
	if aim.has("npc"):
		_marker.visible = false
		hint = "클릭: %s (보급)" % aim.npc.name
		return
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
		hint = "가득 찼다 → 도로 양 끝 너머를 보고 클릭해서 버리기"
	else:
		_marker_mat.albedo_color = C_AIM_SCOOP
		hint = "클릭: 눈 담기"
	_marker.global_position = p + Vector3(0, 0.03, 0)
	_marker.scale = Vector3(r, 0.4, r)


## 클릭 한 번(또는 누르고 있을 때 반복): 도로를 보면 담기, 적재 구역을 보면 버리기.
func primary(held: bool) -> void:
	if _cool > 0.0:
		return
	if aim.has("npc"):
		if not held:
			shop_requested.emit()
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
	Game.on_dumped(put, p + Vector3(0, 0.6, 0))
	sfx.play("thud", 0.1)
	sfx.play("coin", 0.03, -4.0)
	view.play_dump()
	_emit_puff(p)


func _emit_puff(p: Vector3) -> void:
	_puff.global_position = p + Vector3(0, 0.05, 0)
	_puff.restart()


func save_state() -> Dictionary:
	return {"x": position.x, "y": position.y, "z": position.z, "yaw": yaw, "pitch": pitch}


func load_state(d: Dictionary) -> void:
	position = Vector3(float(d.get("x", 0.0)), float(d.get("y", 0.05)), float(d.get("z", 0.0)))
	yaw = float(d.get("yaw", 0.0))
	pitch = float(d.get("pitch", 0.0))
	if is_inside_tree():
		_apply_look()
