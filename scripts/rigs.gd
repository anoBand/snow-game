class_name Rigs
extends RefCounted
## 몸(플레이어)이나 세계에 붙는 도구 모델: 넉가래, 제설차 운전석, 인공 태양.

const C_PUSHER := Color("2f5fa8")
const C_HANDLE := Color("8a6a45")
const C_GLOVE := Color("4b5a3c")
const C_PLOW := Color("e8962c")
const C_PLOW_BLADE := Color("f2c230")
const C_DASH := Color("2b2f35")
const C_TIRE := Color("1e1f22")
const C_SNOW := Color("eef2f7")


## 두 점을 잇는 막대.
static func stick(parent: Node3D, from: Vector3, to: Vector3, r: float, color: Color) -> MeshInstance3D:
	var v := to - from
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = r
	cm.bottom_radius = r
	cm.height = v.length()
	cm.radial_segments = 6
	cm.rings = 1
	mi.mesh = cm
	mi.material_override = WorldBuilder.mat(color)
	mi.position = (from + to) * 0.5
	mi.basis = Basis(Quaternion(Vector3.UP, v.normalized()))
	parent.add_child(mi)
	return mi


# ---------- 넉가래 ----------

class Pusher extends Node3D:
	var blade: MeshInstance3D
	var load_mesh: MeshInstance3D
	var _width := 0.9
	var _down := false
	var _ratio := 0.0

	func _ready() -> void:
		blade = WorldBuilder.box(self, Vector3(1, 0.34, 0.04), Vector3(0, 0.18, -0.95), C_PUSHER)
		WorldBuilder.box(blade, Vector3(1, 0.04, 0.12), Vector3(0, -0.15, -0.04), C_PUSHER)
		Rigs.stick(self, Vector3(0, 0.3, -0.92), Vector3(0.18, 0.95, -0.55), 0.018, C_HANDLE)
		var grip := WorldBuilder.box(self, Vector3(0.2, 0.025, 0.025), Vector3(0.18, 0.96, -0.54), C_HANDLE)
		grip.rotation.y = 0.2
		for side in [-1.0, 1.0]:
			WorldBuilder.box(self, Vector3(0.06, 0.05, 0.08), Vector3(0.18 + 0.07 * side, 0.96, -0.54), C_GLOVE)
		load_mesh = MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.5
		sm.height = 1.0
		sm.radial_segments = 8
		sm.rings = 3
		load_mesh.mesh = sm
		load_mesh.material_override = WorldBuilder.mat(C_SNOW)
		add_child(load_mesh)
		set_width(_width)
		set_load(0.0)

	func set_width(w: float) -> void:
		_width = w
		blade.scale = Vector3(w, 1, 1)
		set_load(_ratio)

	func set_down(down: bool) -> void:
		_down = down
		blade.position.y = 0.18 if down else 0.32
		blade.rotation.x = 0.0 if down else 0.35

	## ratio = 날 앞에 모인 눈(0~1)
	func set_load(ratio: float) -> void:
		_ratio = ratio
		load_mesh.visible = ratio > 0.01
		load_mesh.scale = Vector3(_width * (0.5 + 0.5 * ratio), 0.08 + 0.3 * ratio, 0.15 + 0.35 * ratio)
		load_mesh.position = Vector3(0, 0.04 + 0.1 * ratio, -1.05 - 0.15 * ratio)


# ---------- 제설차 ----------

class Plow extends Node3D:
	var blade: Node3D
	var blade_mesh: MeshInstance3D
	var wheel: MeshInstance3D
	var _width := 2.6

	func _ready() -> void:
		# 운전석
		WorldBuilder.box(self, Vector3(1.8, 0.3, 0.45), Vector3(0, 1.45, -1.0), C_DASH)
		WorldBuilder.box(self, Vector3(0.22, 0.02, 0.12), Vector3(0.4, 1.61, -0.95), Color("6ad1a0")).material_override = WorldBuilder.mat(Color("6ad1a0"), true)
		wheel = MeshInstance3D.new()
		var tm := TorusMesh.new()
		tm.inner_radius = 0.13
		tm.outer_radius = 0.15
		tm.rings = 12
		tm.ring_segments = 4
		wheel.mesh = tm
		wheel.material_override = WorldBuilder.mat(C_DASH)
		wheel.position = Vector3(-0.35, 1.68, -0.78)
		wheel.rotation.x = 1.1
		add_child(wheel)
		for side in [-1.0, 1.0]:
			WorldBuilder.box(self, Vector3(0.07, 1.3, 0.07), Vector3(1.0 * side, 2.25, -1.15), C_PLOW)
		WorldBuilder.box(self, Vector3(2.1, 0.08, 0.08), Vector3(0, 2.9, -1.15), C_PLOW)
		# 보닛 · 바퀴
		WorldBuilder.box(self, Vector3(1.9, 0.9, 2.1), Vector3(0, 1.15, -2.0), C_PLOW)
		WorldBuilder.box(self, Vector3(1.6, 0.05, 1.9), Vector3(0, 1.63, -2.0), C_SNOW)
		for side in [-1.0, 1.0]:
			var t := WorldBuilder.cylinder(self, 0.55, 0.55, 0.45, Vector3(1.05 * side, 0.55, -2.1), C_TIRE, 8)
			t.rotation.z = PI / 2.0
		# 날(가까운 갓길 쪽으로 비스듬히)
		blade = Node3D.new()
		blade.position = Vector3(0, 0, -3.35)
		add_child(blade)
		blade_mesh = WorldBuilder.box(blade, Vector3(1, 0.85, 0.12), Vector3(0, 0.45, 0), C_PLOW_BLADE)
		Rigs.stick(self, Vector3(-0.5, 0.7, -3.0), Vector3(-0.5, 0.9, -2.2), 0.05, C_DASH)
		Rigs.stick(self, Vector3(0.5, 0.7, -3.0), Vector3(0.5, 0.9, -2.2), 0.05, C_DASH)
		set_width(_width)

	func set_width(w: float) -> void:
		_width = w
		blade_mesh.scale = Vector3(w, 1, 1)

	## side: +1이면 오른쪽(+x 로컬)으로 뿌림, -1이면 왼쪽.
	func set_cast_side(side: float) -> void:
		blade.rotation.y = -0.35 * side

	func set_blade_down(down: bool) -> void:
		blade.position.y = 0.0 if down else 0.35

	func steer(amount: float) -> void:
		wheel.rotation.z = -amount * 1.2


# ---------- 인공 태양 ----------

class Sun extends Node3D:
	var core: MeshInstance3D
	var halo: MeshInstance3D
	var light: OmniLight3D
	var _power := 0.0

	func _ready() -> void:
		top_level = true
		core = MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 1.0
		sm.height = 2.0
		sm.radial_segments = 10
		sm.rings = 5
		core.mesh = sm
		core.material_override = WorldBuilder.mat(Color("fff1b8"), true)
		add_child(core)
		halo = MeshInstance3D.new()
		var hm := SphereMesh.new()
		hm.radius = 1.0
		hm.height = 2.0
		hm.radial_segments = 10
		hm.rings = 5
		halo.mesh = hm
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.albedo_color = Color(1.0, 0.75, 0.3, 0.25)
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		halo.material_override = m
		halo.scale = Vector3.ONE * 2.0
		add_child(halo)
		light = OmniLight3D.new()
		light.light_color = Color("ffd9a0")
		light.omni_range = 16.0
		light.light_energy = 0.0
		add_child(light)
		visible = false

	## power 0~1, radius = 녹이는 범위(태양 크기에 반영)
	func show_at(pos: Vector3, power: float, radius: float) -> void:
		_power = lerpf(_power, power, 0.2)
		visible = _power > 0.02
		global_position = global_position.lerp(pos, 0.25) if visible else pos
		var s := (0.6 + 0.15 * radius) * (0.4 + 0.6 * _power)
		core.scale = Vector3.ONE * s
		halo.scale = Vector3.ONE * s * (1.8 + 0.2 * sin(Time.get_ticks_msec() * 0.01))
		light.light_energy = 3.0 * _power
		light.omni_range = radius * 2.5
