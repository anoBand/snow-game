class_name SnowField
extends Node3D
## SnowGrid를 화면에 그린다. 지도를 CH x CH 칸 묶음(청크)으로 나누고, 묶음마다
## 평평한 격자 메시 + 높이 텍스처(꼭짓점 1개 = 텍셀 1개)를 둔다. 셰이더가 높이만큼 올린다.
## 바뀐 묶음(grid.dirty)만 텍스처를 다시 올려서 지도가 커도 웹에서 가볍다.

const SNOW_SHADER := """
shader_type spatial;
render_mode cull_disabled, specular_disabled;

uniform sampler2D heights : filter_nearest, repeat_disable;
uniform ivec2 grid_n;
uniform vec3 snow_color : source_color = vec3(0.93, 0.95, 0.98);

varying float v_h;

void vertex() {
	ivec2 idx = clamp(ivec2(round(UV)), ivec2(0), grid_n - ivec2(1));
	float h = texelFetch(heights, idx, 0).r;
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

const UPLOADS_PER_FRAME := 24

var grid: SnowGrid
var _shader: Shader
var _chunks: Array = [] ## [{mi, mat, tex, ix0, iz0, w, h}]
var _meshes: Dictionary = {} ## (w,h) → ArrayMesh


func _ready() -> void:
	_shader = Shader.new()
	_shader.code = SNOW_SHADER
	for cz in range(grid.cnz):
		for cx in range(grid.cnx):
			var ix0 := cx * SnowGrid.CH
			var iz0 := cz * SnowGrid.CH
			var w := mini(SnowGrid.CH, grid.nx - 1 - ix0) + 1
			var h := mini(SnowGrid.CH, grid.nz - 1 - iz0) + 1
			var mi := MeshInstance3D.new()
			mi.mesh = _mesh_for(w, h)
			mi.position = Vector3(grid.x_min + ix0 * grid.cell, 0.0, grid.z_min + iz0 * grid.cell)
			var mat := ShaderMaterial.new()
			mat.shader = _shader
			mat.set_shader_parameter("grid_n", Vector2i(w, h))
			mi.material_override = mat
			mi.custom_aabb = AABB(Vector3(-0.5, -0.5, -0.5), Vector3(w * grid.cell + 1.0, grid.pile_max + 1.5, h * grid.cell + 1.0))
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(mi)
			_chunks.append({"mi": mi, "mat": mat, "tex": null, "ix0": ix0, "iz0": iz0, "w": w, "h": h})
	grid.mark_all_dirty()
	_upload(grid.take_dirty())


## 예전 이름. 이제 grid가 바뀐 곳을 스스로 표시하므로 할 일이 없다.
func mark_dirty() -> void:
	pass


func _process(_delta: float) -> void:
	var list := grid.take_dirty(UPLOADS_PER_FRAME)
	if not list.is_empty():
		_upload(list)


func _upload(list: PackedInt32Array) -> void:
	for c in list:
		var ch: Dictionary = _chunks[c]
		var w: int = ch.w
		var h: int = ch.h
		var data := PackedFloat32Array()
		for r in range(h):
			var start: int = (int(ch.iz0) + r) * grid.nx + int(ch.ix0)
			data.append_array(grid.depths.slice(start, start + w))
		var img := Image.create_from_data(w, h, false, Image.FORMAT_RF, data.to_byte_array())
		if ch.tex == null:
			var tex := ImageTexture.create_from_image(img)
			ch.tex = tex
			(ch.mat as ShaderMaterial).set_shader_parameter("heights", tex)
		else:
			(ch.tex as ImageTexture).update(img)


## w x h 꼭짓점 평면(같은 크기 묶음끼리 함께 쓴다). UV = 묶음 안 꼭짓점 번호.
func _mesh_for(w: int, h: int) -> ArrayMesh:
	var key := Vector2i(w, h)
	if _meshes.has(key):
		return _meshes[key]
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var normals := PackedVector3Array()
	verts.resize(w * h)
	uvs.resize(w * h)
	normals.resize(w * h)
	for j in range(h):
		for i in range(w):
			var k := j * w + i
			verts[k] = Vector3(i * grid.cell, 0.0, j * grid.cell)
			uvs[k] = Vector2(i, j)
			normals[k] = Vector3.UP
	var indices := PackedInt32Array()
	for j in range(h - 1):
		for i in range(w - 1):
			var a := j * w + i
			var b := a + 1
			var c := a + w
			var d := c + 1
			# 대각선 방향을 번갈아 → 덜 규칙적인 로우폴리 면
			if (i + j) % 2 == 0:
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
	_meshes[key] = m
	return m
