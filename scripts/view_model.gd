class_name ViewModel
extends Node3D
## 화면 아래에 보이는 손 · 양동이. 카메라의 자식.

const C_GLOVE := Color("4b5a3c")
const C_CUFF := Color("39452e")
const C_BUCKET := Color("8a9299")
const C_BUCKET_RIM := Color("6c747b")
const C_SNOW := Color("eef2f7")

const BASE := Vector3(0.0, -0.33, -0.56)

var _hands: Node3D
var _lump: MeshInstance3D
var _bucket: Node3D
var _bucket_snow: MeshInstance3D
var _bucket_mound: MeshInstance3D
var _anim: Node3D
var _fill := 0.0
var _tween: Tween


func _ready() -> void:
	_anim = Node3D.new()
	_anim.scale = Vector3.ONE * 0.8
	add_child(_anim)
	position = BASE

	# 맨손: 벙어리장갑 두 개 + 가운데 눈덩이
	_hands = Node3D.new()
	_anim.add_child(_hands)
	for side in [-1.0, 1.0]:
		var g := _mesh_box(Vector3(0.09, 0.07, 0.17), C_GLOVE)
		g.position = Vector3(0.11 * side, 0.0, 0.0)
		g.rotation = Vector3(0.15, -0.35 * side, 0.25 * side)
		_hands.add_child(g)
		var c := _mesh_box(Vector3(0.10, 0.08, 0.05), C_CUFF)
		c.position = Vector3(0.0, 0.0, 0.1)
		g.add_child(c)
	_lump = MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.5
	sm.height = 1.0
	sm.radial_segments = 7
	sm.rings = 4
	_lump.mesh = sm
	_lump.material_override = WorldBuilder.mat(C_SNOW)
	_lump.position = Vector3(0, 0.04, -0.03)
	_hands.add_child(_lump)

	# 양동이: 오른쪽 아래에 들고 있음
	_bucket = Node3D.new()
	_bucket.position = Vector3(0.16, -0.06, -0.02)
	_bucket.rotation = Vector3(0.35, 0.0, 0.0)
	_anim.add_child(_bucket)
	var body := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.15
	cm.bottom_radius = 0.12
	cm.height = 0.22
	cm.radial_segments = 9
	cm.rings = 1
	body.mesh = cm
	body.material_override = WorldBuilder.mat(C_BUCKET)
	_bucket.add_child(body)
	var rim := MeshInstance3D.new()
	var rm := TorusMesh.new()
	rm.inner_radius = 0.14
	rm.outer_radius = 0.158
	rm.rings = 9
	rm.ring_segments = 4
	rim.mesh = rm
	rim.material_override = WorldBuilder.mat(C_BUCKET_RIM)
	rim.position = Vector3(0, 0.11, 0)
	_bucket.add_child(rim)
	_bucket_snow = MeshInstance3D.new()
	var sc := CylinderMesh.new()
	sc.top_radius = 0.142
	sc.bottom_radius = 0.12
	sc.height = 1.0
	sc.radial_segments = 9
	sc.rings = 1
	_bucket_snow.mesh = sc
	_bucket_snow.material_override = WorldBuilder.mat(C_SNOW)
	_bucket.add_child(_bucket_snow)
	_bucket_mound = MeshInstance3D.new()
	var mm := SphereMesh.new()
	mm.radius = 0.14
	mm.height = 0.12
	mm.radial_segments = 9
	mm.rings = 3
	_bucket_mound.mesh = mm
	_bucket_mound.material_override = WorldBuilder.mat(C_SNOW)
	_bucket_mound.position = Vector3(0, 0.11, 0)
	_bucket.add_child(_bucket_mound)
	var hand := _mesh_box(Vector3(0.08, 0.06, 0.12), C_GLOVE)
	hand.position = Vector3(0.0, 0.17, 0.02)
	_bucket.add_child(hand)
	var handle := _mesh_box(Vector3(0.30, 0.012, 0.012), C_BUCKET_RIM)
	handle.position = Vector3(0, 0.17, 0)
	_bucket.add_child(handle)

	set_tool(Game.tool_id())
	set_fill(0.0)


func _mesh_box(size: Vector3, color: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = WorldBuilder.mat(color)
	return mi


func set_tool(id: String) -> void:
	_hands.visible = id == "hand"
	_bucket.visible = id == "bucket"


func set_fill(ratio: float) -> void:
	_fill = clampf(ratio, 0.0, 1.0)
	# 손: 눈덩이 크기
	var s := 0.0 if _fill <= 0.001 else 0.05 + 0.13 * _fill
	_lump.visible = s > 0.0
	_lump.scale = Vector3(s, s * 0.8, s)
	# 양동이: 눈 높이
	var h := 0.2 * _fill
	_bucket_snow.visible = h > 0.002
	_bucket_snow.scale = Vector3(1, maxf(h, 0.001), 1)
	_bucket_snow.position = Vector3(0, -0.11 + h * 0.5, 0)
	_bucket_mound.visible = _fill > 0.9


## 담을 때: 앞으로 숙였다가 돌아온다.
func play_scoop() -> void:
	_play(Vector3(0, -0.07, -0.09), Vector3(-0.5, 0, 0), 0.07, 0.14)


## 버릴 때: 위로 들어 앞으로 던진다.
func play_dump() -> void:
	_play(Vector3(0, 0.06, -0.14), Vector3(0.6, 0, 0), 0.09, 0.2)


func _play(offset: Vector3, rot: Vector3, t_in: float, t_out: float) -> void:
	if _tween:
		_tween.kill()
	_tween = create_tween()
	_tween.set_trans(Tween.TRANS_QUAD)
	_tween.tween_property(_anim, "position", offset, t_in).set_ease(Tween.EASE_OUT)
	_tween.parallel().tween_property(_anim, "rotation", rot, t_in).set_ease(Tween.EASE_OUT)
	_tween.tween_property(_anim, "position", Vector3.ZERO, t_out).set_ease(Tween.EASE_IN_OUT)
	_tween.parallel().tween_property(_anim, "rotation", Vector3.ZERO, t_out).set_ease(Tween.EASE_IN_OUT)


## 걸을 때 흔들림.
func bob(phase: float, amount: float) -> void:
	position = BASE + Vector3(cos(phase * 0.5) * 0.012, absf(sin(phase)) * -0.018, 0) * amount
