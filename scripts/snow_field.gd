class_name SnowField
extends MeshInstance3D
## SnowGrid를 화면에 그린다. 평평한 격자 메시를 한 번 만들고,
## 높이는 텍스처(꼭짓점 1개 = 텍셀 1개)로 넘겨 셰이더가 올린다.
## 바뀔 때마다 메시를 다시 만들지 않아도 돼서 웹에서도 가볍다.

const SNOW_SHADER := """
shader_type spatial;
render_mode cull_disabled, specular_disabled;

uniform sampler2D heights : filter_nearest, repeat_disable;
uniform ivec2 grid_n;
uniform vec3 snow_color : source_color = vec3(0.93, 0.95, 0.98);

varying float v_h;

void vertex() {
	ivec2 idx = ivec2(round(UV));
	float h = 0.0;
	if (idx.x >= 0 && idx.y >= 0 && idx.x < grid_n.x && idx.y < grid_n.y) {
		h = texelFetch(heights, idx, 0).r;
	}
	v_h = h;
	VERTEX.y = h > 0.0 ? h + 0.004 : 0.0;
}

void fragment() {
	if (v_h < 0.004) {
		discard;
	}
	// 면마다 한 가지 법선 → 로우폴리처럼 각진 음영
	vec3 n = normalize(cross(dFdx(VERTEX), dFdy(VERTEX)));
	if (dot(n, VIEW) < 0.0) {
		n = -n;
	}
	NORMAL = n;
	ALBEDO = snow_color;
	ROUGHNESS = 1.0;
}
"""

var grid: SnowGrid
var _image: Image
var _texture: ImageTexture
var _material: ShaderMaterial
var _dirty := true


func _ready() -> void:
	mesh = _build_mesh()
	var shader := Shader.new()
	shader.code = SNOW_SHADER
	_material = ShaderMaterial.new()
	_material.shader = shader
	_material.set_shader_parameter("grid_n", Vector2i(grid.nx, grid.nz))
	material_override = _material
	# 셰이더가 꼭짓점을 올리므로 화면 밖 판정 상자를 넉넉하게
	custom_aabb = AABB(Vector3(grid.x_min - 1.0, -0.5, grid.z_min - 1.0),
		Vector3((grid.nx + 2) * grid.cell, grid.pile_max + 1.5, (grid.nz + 2) * grid.cell))
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_upload()


func mark_dirty() -> void:
	_dirty = true


func _process(_delta: float) -> void:
	if _dirty:
		_upload()


func _upload() -> void:
	_dirty = false
	_image = Image.create_from_data(grid.nx, grid.nz, false, Image.FORMAT_RF, grid.depths.to_byte_array())
	if _texture == null:
		_texture = ImageTexture.create_from_image(_image)
		_material.set_shader_parameter("heights", _texture)
	else:
		_texture.update(_image)


## (nx+2) x (nz+2) 꼭짓점. 바깥 한 줄은 높이 0인 "치마"라서 눈 가장자리에 옆면이 생긴다.
func _build_mesh() -> ArrayMesh:
	var vx := grid.nx + 2
	var vz := grid.nz + 2
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var normals := PackedVector3Array()
	verts.resize(vx * vz)
	uvs.resize(vx * vz)
	normals.resize(vx * vz)
	for jz in range(vz):
		for jx in range(vx):
			var ix := jx - 1
			var iz := jz - 1
			var cx := clampi(ix, 0, grid.nx - 1)
			var cz := clampi(iz, 0, grid.nz - 1)
			var k := jz * vx + jx
			verts[k] = Vector3(grid.x_min + cx * grid.cell, 0.0, grid.z_min + cz * grid.cell)
			uvs[k] = Vector2(ix, iz)
			normals[k] = Vector3.UP
	var indices := PackedInt32Array()
	for jz in range(vz - 1):
		for jx in range(vx - 1):
			var a := jz * vx + jx
			var b := a + 1
			var c := a + vx
			var d := c + 1
			# 대각선 방향을 번갈아 → 덜 규칙적인 로우폴리 면
			if (jx + jz) % 2 == 0:
				indices.append_array([a, b, d, a, d, c])
			else:
				indices.append_array([a, b, c, b, d, c])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return m
