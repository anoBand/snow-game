class_name Minimap
extends Control
## 화면 구석 작은 지도: 구역(개통 · 열림 · 닫힘), 건물, 울타리, 넓히기 표지판, 판매 NPC, 나.

var grid: SnowGrid
var player: Node3D
var frontier: Frontier
var npcs: Array = []
var _t := 0.0
var _s := 1.0
var _off := Vector2.ZERO

const C_OUT := Color(0.86, 0.89, 0.93, 0.9)
const C_CLOSED := Color(0.66, 0.70, 0.76, 0.95)
const C_OPEN := Color(0.30, 0.33, 0.38, 0.95)
const C_CLEARED := Color(0.34, 0.56, 0.40, 0.95)
const C_BUILDING := Color(0.20, 0.21, 0.24, 0.95)
const C_EDGE := Color(0.1, 0.1, 0.12, 0.35)
const C_FENCE := Color(0.25, 0.32, 0.22, 0.9)
const C_SIGN := Color(0.98, 0.62, 0.15)
const C_NPC := Color(1.0, 0.85, 0.35)
const C_ME := Color(0.95, 0.25, 0.2)


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _process(delta: float) -> void:
	_t -= delta
	if _t <= 0.0:
		_t = 0.2
		queue_redraw()


func _px(x: float, z: float) -> Vector2:
	return _off + Vector2((x - grid.x_min) * _s, (z - grid.z_min) * _s)


func _rect_m(r: Array) -> Rect2:
	var sq := grid.square
	var a := _px(float(r[0]) * sq, float(r[2]) * sq)
	var b := _px((float(r[1]) + 1.0) * sq, (float(r[3]) + 1.0) * sq)
	return Rect2(a, b - a)


func _draw() -> void:
	if grid == null:
		return
	var ww := (grid.nx - 1) * grid.cell
	var wh := (grid.nz - 1) * grid.cell
	_s = minf(size.x / ww, size.y / wh)
	_off = Vector2((size.x - ww * _s) * 0.5, (size.y - wh * _s) * 0.5)
	draw_rect(Rect2(_off, Vector2(ww, wh) * _s), C_OUT)
	for p in range(grid.plots.size()):
		var info: Dictionary = grid.plots[p]
		var c := C_CLOSED
		if Game.is_cleared(str(info.id)):
			c = C_CLEARED
		elif grid.is_open(p):
			c = C_OPEN
		var r := _rect_m(info.rect)
		draw_rect(r, c)
		draw_rect(r, C_EDGE, false, 1.0)
	var w := Game.world()
	for bd in w.get("buildings", []):
		draw_rect(_rect_m(bd.rect), C_BUILDING)
	draw_rect(_rect_m(w.fence), C_FENCE, false, 1.5)
	if frontier != null:
		for sgn in frontier.signs:
			var b: Vector3 = sgn.base
			draw_circle(_px(b.x, b.z), 2.5, C_SIGN)
	for n in npcs:
		var nb: Vector3 = n.base
		draw_circle(_px(nb.x, nb.z), 3.0, C_NPC)
	if player != null:
		var pp := _px(player.global_position.x, player.global_position.z)
		var yaw: float = player.yaw if "yaw" in player else player.rotation.y
		var f := Vector2(-sin(yaw), -cos(yaw))
		var rt := Vector2(-f.y, f.x)
		draw_colored_polygon(PackedVector2Array([pp + f * 7.0, pp - f * 4.0 + rt * 4.0, pp - f * 4.0 - rt * 4.0]), C_ME)
