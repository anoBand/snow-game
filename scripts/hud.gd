class_name Hud
extends CanvasLayer
## 화면 UI: 코인 · 도구 · 계급 · 게이지, 지금 구역 · 부대 전체 진행 · 미니맵, 가진 도구 줄,
## 무전, 안내, 알림, 배너, 일시정지(설정) 창, NPC 상점 창, 전역 화면.

signal resume_requested
signal reset_requested

var player: Player
var grid: SnowGrid
var frontier: Frontier
var npcs: Array = []
var menu_visible := false ## 일시정지 · 상점 · 엔딩 창이 열려 있음

var _coins: Label
var _carry_label: Label
var _carry_bar: ProgressBar
var _tool_label: Label
var _rank_label: Label
var _loc_label: Label
var _plot_label: Label
var _plot_bar: ProgressBar
var _overall_label: Label
var _storm_label: Label
var _minimap: Minimap
var _toolbar: PanelContainer
var _toolbar_box: HBoxContainer
var _hint: Label
var _toast: Label
var _toast_tween: Tween
var _radio_panel: PanelContainer
var _radio_label: Label
var _radio_tween: Tween
var _banner: VBoxContainer
var _banner_title: Label
var _banner_sub: Label
var _banner_tween: Tween
var _frost: ColorRect
var _frost_tween: Tween
var _dev_help: Label

# 일시정지(설정)
var _pause: ColorRect
var _pause_sub: Label
var _resume_btn: Button
var _reset_btn: Button
var _reset_armed := false

# 상점
var _shop: ColorRect
var _shop_npc: Dictionary = {}
var _shop_title: Label
var _shop_line: Label
var _shop_coins: Label
var _shop_income: Label
var _tool_box: VBoxContainer
var _perk_col: VBoxContainer
var _perk_box: VBoxContainer

# 전역(엔딩)
var _ending: ColorRect
var _ending_stats: Label

const C_MUTED := Color("9fb0c0")
const C_GOLD := Color("ffd36b")
const C_HEAD := Color("ffd9a8")
const SHOP_LINES := {
	"supply": "\"필요한 거 있나? 코인만 가져와라.\"",
	"mech": "\"활주로는 사람 손으로는 못 치운다. 엔진을 써라.\"",
	"transport": "\"보급로는 제설차로 미는 거다. 키 줄까?\"",
	"admin": "\"부대 전체를 녹여 버리는 방법이 있다. 비싸지만.\"",
}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	_frost = ColorRect.new()
	_frost.color = Color(0.75, 0.88, 1.0, 0.0)
	_frost.set_anchors_preset(Control.PRESET_FULL_RECT)
	_frost.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_frost)

	# 왼쪽 위: 코인 · 도구 · 계급 · 게이지
	var tl := _panel(root)
	tl.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT, Control.PRESET_MODE_MINSIZE, 16)
	var v1 := VBoxContainer.new()
	tl.add_child(v1)
	_coins = _label(v1, "코인 0", 30)
	_tool_label = _label(v1, "", 16, Color("c9d3dd"))
	_rank_label = _label(v1, "", 16, Color("c9d3dd"))
	_carry_label = _label(v1, "", 16)
	_carry_bar = _bar(v1, Color("e9eef4"))

	# 오른쪽 위: 지금 구역 · 부대 전체 · 미니맵
	var tr := _panel(root)
	tr.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT, Control.PRESET_MODE_MINSIZE, 16)
	tr.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	var v2 := VBoxContainer.new()
	tr.add_child(v2)
	_loc_label = _label(v2, "", 20)
	_plot_label = _label(v2, "", 16)
	_plot_bar = _bar(v2, Color("e8762c"))
	_overall_label = _label(v2, "", 15, Color("c9d3dd"))
	_storm_label = _label(v2, "[ 폭설 경보 ]", 18, Color("ff8a6a"))
	_storm_label.visible = false
	_minimap = Minimap.new()
	_minimap.custom_minimum_size = Vector2(250, 112)
	v2.add_child(_minimap)

	# 가운데 조준점
	var cross := ColorRect.new()
	cross.color = Color(1, 1, 1, 0.85)
	cross.set_anchors_preset(Control.PRESET_CENTER)
	cross.offset_left = -2
	cross.offset_top = -2
	cross.offset_right = 2
	cross.offset_bottom = 2
	cross.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(cross)

	# 아래 가운데: 안내 · 가진 도구
	_hint = _center_label(root, 20, 110)
	_toolbar = _panel(root)
	_toolbar.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM, Control.PRESET_MODE_MINSIZE, 16)
	_toolbar.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_toolbar.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_toolbar_box = HBoxContainer.new()
	_toolbar_box.add_theme_constant_override("separation", 14)
	_toolbar.add_child(_toolbar_box)

	# 가운데 위쪽: 짧은 알림
	_toast = Label.new()
	_toast.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_toast.offset_top = 150
	_toast.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast.add_theme_font_size_override("font_size", 24)
	_toast.add_theme_color_override("font_color", C_GOLD)
	_toast.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	_toast.add_theme_constant_override("outline_size", 8)
	_toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast.modulate.a = 0.0
	root.add_child(_toast)

	# 왼쪽 아래: 무전
	_radio_panel = _panel(root)
	_radio_panel.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT, Control.PRESET_MODE_MINSIZE, 16)
	_radio_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_radio_label = Label.new()
	_radio_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_radio_label.custom_minimum_size = Vector2(420, 0)
	_radio_label.add_theme_font_size_override("font_size", 18)
	_radio_panel.add_child(_radio_label)
	_radio_panel.modulate.a = 0.0

	# 가운데 배너(개통 · 진급)
	_banner = VBoxContainer.new()
	_banner.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_banner.offset_top -= 120
	_banner.offset_bottom -= 120
	_banner.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_banner.grow_vertical = Control.GROW_DIRECTION_BOTH
	_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_banner)
	_banner_title = _label(_banner, "", 52, C_GOLD)
	_banner_sub = _label(_banner, "", 22)
	for l in [_banner_title, _banner_sub]:
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
		l.add_theme_constant_override("outline_size", 10)
	_banner.modulate.a = 0.0

	_dev_help = Label.new()
	_dev_help.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT, Control.PRESET_MODE_MINSIZE, 12)
	_dev_help.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_dev_help.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_dev_help.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_dev_help.add_theme_font_size_override("font_size", 13)
	_dev_help.add_theme_color_override("font_color", Color(1.0, 0.86, 0.45, 0.9))
	_dev_help.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	_dev_help.add_theme_constant_override("outline_size", 4)
	_dev_help.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dev_help.visible = false
	root.add_child(_dev_help)

	_build_pause(root)
	_build_shop(root)
	_build_ending(root)

	_minimap.grid = grid
	_minimap.player = player
	_minimap.frontier = frontier
	_minimap.npcs = npcs

	Game.coins_changed.connect(_on_coins)
	Game.carried_changed.connect(func(_c: float, _cap: float) -> void: _refresh_tool())
	Game.tool_changed.connect(func(_t: String) -> void: _refresh_tool())
	Game.upgrades_changed.connect(_on_upgrades)
	Game.radio.connect(show_radio)
	Game.storm_changed.connect(func(on: bool) -> void: _storm_label.visible = on)
	Game.plot_cleared.connect(_on_plot_cleared)
	Game.rank_changed.connect(_on_rank)
	_on_coins(int(Game.coins))
	_refresh_tool()
	set_location(-1, 0.0)


# ---------- 공통 부품 ----------

func _panel(parent: Control) -> PanelContainer:
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.07, 0.09, 0.11, 0.72)
	sb.set_corner_radius_all(6)
	sb.set_content_margin_all(12)
	p.add_theme_stylebox_override("panel", sb)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(p)
	return p


func _label(parent: Control, text: String, size: int, color: Color = Color.WHITE) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(l)
	return l


func _center_label(root: Control, size: int, from_bottom: int) -> Label:
	var l := Label.new()
	l.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM, Control.PRESET_MODE_MINSIZE, from_bottom)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.grow_horizontal = Control.GROW_DIRECTION_BOTH
	l.grow_vertical = Control.GROW_DIRECTION_BEGIN
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	l.add_theme_constant_override("outline_size", 6)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(l)
	return l


func _bar(parent: Control, color: Color) -> ProgressBar:
	var b := ProgressBar.new()
	b.custom_minimum_size = Vector2(250, 12)
	b.show_percentage = false
	b.max_value = 1.0
	b.step = 0.0
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(1, 1, 1, 0.12)
	bg.set_corner_radius_all(3)
	var fg := StyleBoxFlat.new()
	fg.bg_color = color
	fg.set_corner_radius_all(3)
	b.add_theme_stylebox_override("background", bg)
	b.add_theme_stylebox_override("fill", fg)
	b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(b)
	return b


## 화면을 덮는 어두운 배경 + 가운데 창. 반환: [배경, 창 안 VBox].
func _overlay(root: Control, width: float) -> Array:
	var bg := ColorRect.new()
	bg.color = Color(0.03, 0.05, 0.08, 0.6)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	root.add_child(bg)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.add_child(center)
	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.09, 0.11, 0.14, 0.95)
	sb.set_corner_radius_all(10)
	sb.set_content_margin_all(24)
	panel.add_theme_stylebox_override("panel", sb)
	panel.custom_minimum_size = Vector2(width, 0)
	center.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	panel.add_child(v)
	bg.visible = false
	return [bg, v]


# ---------- 일시정지(설정) ----------

func _build_pause(root: Control) -> void:
	var made := _overlay(root, 580)
	_pause = made[0]
	var v: VBoxContainer = made[1]
	var title := _label(v, "눈 치우는 게임", 40, Color("eef2f7"))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_pause_sub = _label(v, "", 16, C_MUTED)
	_pause_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_resume_btn = Button.new()
	_resume_btn.add_theme_font_size_override("font_size", 22)
	_resume_btn.custom_minimum_size = Vector2(0, 48)
	_resume_btn.pressed.connect(func() -> void: resume_requested.emit())
	v.add_child(_resume_btn)
	v.add_child(HSeparator.new())

	_label(v, "설정", 20, C_HEAD)
	var grid_c := GridContainer.new()
	grid_c.columns = 3
	grid_c.add_theme_constant_override("h_separation", 14)
	grid_c.add_theme_constant_override("v_separation", 8)
	v.add_child(grid_c)
	_slider_row(grid_c, "전체 음량", "master", 0.0, 1.0, 0.05, func(x: float) -> String: return "%d%%" % int(round(x * 100.0)))
	_slider_row(grid_c, "효과음", "sfx", 0.0, 1.0, 0.05, func(x: float) -> String: return "%d%%" % int(round(x * 100.0)))
	_slider_row(grid_c, "마우스 감도", "sensitivity", 0.3, 2.0, 0.1, func(x: float) -> String: return "×%.1f" % x)
	_label(grid_c, "화면 흔들림", 16)
	var shake := CheckButton.new()
	shake.button_pressed = bool(Game.settings.shake)
	shake.toggled.connect(func(on: bool) -> void: Game.set_setting("shake", on))
	grid_c.add_child(shake)
	_label(grid_c, "", 16)

	v.add_child(HSeparator.new())
	var help := _label(v, "WASD 이동 · 마우스 시점 · 휠: 도구 바꾸기\n클릭: 눈 담기 · 말뚝 너머를 보고 클릭: 버리기\n표지판을 보고 클릭: 그쪽 구역 넓히기(코인)\n보급관 같은 NPC를 보고 클릭: 보급(상점)\nEsc: 일시정지, 다시 Esc: 계속", 15, C_MUTED)
	help.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_reset_btn = Button.new()
	_reset_btn.flat = true
	_reset_btn.add_theme_font_size_override("font_size", 14)
	_reset_btn.pressed.connect(_on_reset)
	v.add_child(_reset_btn)


func _slider_row(grid_c: GridContainer, title: String, key: String, lo: float, hi: float, step: float, fmt: Callable) -> void:
	_label(grid_c, title, 16)
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.value = float(Game.settings[key])
	s.custom_minimum_size = Vector2(260, 24)
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	grid_c.add_child(s)
	var val := _label(grid_c, fmt.call(s.value), 16, C_MUTED)
	val.custom_minimum_size = Vector2(56, 0)
	s.value_changed.connect(func(x: float) -> void:
		val.text = fmt.call(x)
		Game.set_setting(key, x))


func show_menu(first: bool) -> void:
	_shop.visible = false
	_ending.visible = false
	menu_visible = true
	_pause.visible = true
	_reset_armed = false
	_reset_btn.text = "처음부터 다시"
	_resume_btn.text = "시작" if first else "계속"
	_pause_sub.text = "군대 제설 · 직접 넓혀 가는 부대 · 프로토타입" if first else "일시정지"


func _on_reset() -> void:
	if not _reset_armed:
		_reset_armed = true
		_reset_btn.text = "정말 처음부터? 한 번 더 누르면 저장이 지워진다 (설정은 남음)"
		return
	reset_requested.emit()


# ---------- 상점(NPC) ----------

func _build_shop(root: Control) -> void:
	var made := _overlay(root, 900)
	_shop = made[0]
	var v: VBoxContainer = made[1]
	var head := HBoxContainer.new()
	v.add_child(head)
	_shop_title = _label(head, "", 28)
	_shop_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_shop_coins = _label(head, "", 22, C_GOLD)
	_shop_line = _label(v, "", 16, C_MUTED)
	_shop_income = _label(v, "", 15, C_MUTED)
	v.add_child(HSeparator.new())
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 28)
	v.add_child(cols)
	_tool_box = _shop_column(cols, "도구")
	_perk_box = _shop_column(cols, "부가 능력")
	_perk_col = _perk_box.get_parent() as VBoxContainer
	v.add_child(HSeparator.new())
	var close := Button.new()
	close.text = "닫기 (Esc)"
	close.add_theme_font_size_override("font_size", 20)
	close.custom_minimum_size = Vector2(0, 44)
	close.pressed.connect(func() -> void: resume_requested.emit())
	v.add_child(close)


func _shop_column(parent: Control, title: String) -> VBoxContainer:
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 6)
	parent.add_child(col)
	_label(col, title, 16, C_HEAD)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	col.add_child(box)
	return box


func show_shop(npc: Dictionary) -> void:
	_pause.visible = false
	_ending.visible = false
	menu_visible = true
	_shop.visible = true
	_shop_npc = npc
	_shop_title.text = str(npc.name)
	_shop_line.text = str(SHOP_LINES.get(str(npc.id), ""))
	_refresh_shop()


func hide_menu() -> void:
	menu_visible = false
	_pause.visible = false
	_shop.visible = false
	_ending.visible = false


func _refresh_shop() -> void:
	if _tool_box == null or _shop_npc.is_empty():
		return
	_shop_coins.text = "코인 %d" % int(Game.coins)
	var inc := Game.income_per_min()
	_shop_income.text = "후임들이 개통한 구역을 맡는 중: +%d 코인/분" % int(inc)
	_shop_income.visible = inc > 0.0
	for box in [_tool_box, _perk_box]:
		for c in box.get_children():
			c.queue_free()
	var has_perk := false
	for u in Game.items_for(str(_shop_npc.id)):
		var id: String = u.id
		var is_perk := str(u.get("kind", "tool")) == "perk"
		has_perk = has_perk or is_perk
		var row := HBoxContainer.new()
		(_perk_box if is_perk else _tool_box).add_child(row)
		var info := VBoxContainer.new()
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(info)
		var lv := Game.level(id)
		var max_lv: int = (u.prices as Array).size()
		var name_text: String = u.name
		if max_lv > 1:
			name_text += "  Lv.%d/%d" % [lv, max_lv]
		_label(info, name_text, 18)
		_label(info, str(u.desc), 14, C_MUTED)
		var b := Button.new()
		b.custom_minimum_size = Vector2(120, 40)
		var p := Game.price(id)
		if p < 0:
			b.text = "완료"
			b.disabled = true
		elif not Game.requirement_ok(id):
			b.text = "필요: %s" % str(Game.balance.tools[str(u.requires)].name)
			b.disabled = true
		else:
			b.text = "%d 코인" % p
			b.disabled = not Game.can_buy(id)
		b.pressed.connect(func() -> void:
			if Game.buy(id):
				var main := get_parent()
				if main.has_method("on_bought"):
					main.on_bought(id)
				_refresh_shop())
		row.add_child(b)
	_perk_col.visible = has_perk


# ---------- 전역(엔딩) ----------

func _build_ending(root: Control) -> void:
	_ending = ColorRect.new()
	_ending.color = Color(0.97, 0.98, 1.0, 1.0)
	_ending.set_anchors_preset(Control.PRESET_FULL_RECT)
	_ending.mouse_filter = Control.MOUSE_FILTER_STOP
	root.add_child(_ending)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_ending.add_child(center)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	v.custom_minimum_size = Vector2(640, 0)
	center.add_child(v)
	var dark := Color("1d2530")
	var t := _label(v, "전 역", 72, dark)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var sub := _label(v, "부대의 모든 눈을 치웠다.\n행보관도, 당직사관도, 보급관도 더는 부르지 않는다.", 20, Color("3a4656"))
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_ending_stats = _label(v, "", 18, Color("4a5666"))
	_ending_stats.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var twist := _label(v, "위병소를 나서는 순간, 하늘에서 눈이 내리기 시작했다.", 18, Color("6a7686"))
	twist.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 16)
	v.add_child(row)
	var keep := Button.new()
	keep.text = "계속 치우기"
	keep.custom_minimum_size = Vector2(200, 46)
	keep.pressed.connect(func() -> void: resume_requested.emit())
	row.add_child(keep)
	var again := Button.new()
	again.text = "처음부터 (재입대)"
	again.custom_minimum_size = Vector2(200, 46)
	again.pressed.connect(func() -> void: reset_requested.emit())
	row.add_child(again)
	_ending.visible = false


func show_ending(stats: Dictionary) -> void:
	_pause.visible = false
	_shop.visible = false
	menu_visible = true
	var secs := int(float(stats.time))
	_ending_stats.text = "복무(플레이) 시간 %d시간 %d분\n치운 눈 %s L · 번 코인 %d" % [secs / 3600, (secs % 3600) / 60, _thousands(int(float(stats.liters))), int(float(stats.coins))]
	_ending.visible = true
	_ending.modulate.a = 0.0
	create_tween().tween_property(_ending, "modulate:a", 1.0, 1.5)


func _thousands(n: int) -> String:
	var s := str(n)
	var out := ""
	while s.length() > 3:
		out = "," + s.substr(s.length() - 3) + out
		s = s.substr(0, s.length() - 3)
	return s + out


# ---------- 매 프레임 · 입력 ----------

func _process(_delta: float) -> void:
	if player == null:
		return
	_carry_label.text = player.gauge_text
	_carry_bar.value = clampf(player.gauge_value, 0.0, 1.0)
	_carry_label.add_theme_color_override("font_color", Color("ff8a6a") if player.gauge_alert else Color.WHITE)
	if menu_visible:
		_hint.text = ""
	elif player.shiver_left > 0.0:
		_hint.text = "추워서 몸이 굳었다!"
	elif Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		_hint.text = "클릭하면 시점 조작"
	else:
		_hint.text = player.hint


func show_dev_help(text: String) -> void:
	_dev_help.text = text.replace("  ", "\n")
	_dev_help.visible = true


func toggle_dev_help() -> void:
	_dev_help.visible = not _dev_help.visible


## 창이 열려 있을 때 Esc → 닫고 계속.
func _unhandled_input(event: InputEvent) -> void:
	if menu_visible and event is InputEventKey and event.pressed and not event.echo \
			and event.physical_keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		resume_requested.emit()


# ---------- 게임 상태 표시 ----------

func _on_coins(c: int) -> void:
	_coins.text = "코인 %d" % c
	if _shop != null and _shop.visible:
		_refresh_shop()


func _on_upgrades() -> void:
	_refresh_tool()
	if _shop != null and _shop.visible:
		_refresh_shop()


func _refresh_tool() -> void:
	_tool_label.text = "도구: " + str(Game.balance.tools[Game.tool_id()].name)
	_rank_label.text = "계급: " + Game.rank()
	for c in _toolbar_box.get_children():
		c.queue_free()
	var owned := Game.owned_tools()
	_toolbar.visible = owned.size() > 1
	for t in owned:
		var on: bool = t == Game.tool_id()
		_label(_toolbar_box, ("[ %s ]" if on else "%s") % str(Game.balance.tools[t].name), 16, C_GOLD if on else C_MUTED)
	if owned.size() > 1:
		_label(_toolbar_box, "휠: 바꾸기", 13, C_MUTED)


## main이 0.5초마다: 지금 서 있는 구역과 그 구역 치운 정도.
func set_location(p: int, ratio: float) -> void:
	var overall := Game.cleared_fraction()
	_overall_label.text = "부대 전체 개통 %d%% · 넓힌 구역 %d/%d" % [int(floor(overall * 100.0)), Game.opened.size(), Game.plot_defs().size()]
	if grid == null or p < 0:
		_loc_label.text = "부대 밖"
		_plot_label.text = ""
		_plot_bar.value = 0.0
		return
	var info: Dictionary = grid.plots[p]
	_loc_label.text = str(info.name)
	var goal := float(Game.world().clear_ratio)
	var shown := clampf(ratio / goal, 0.0, 1.0)
	_plot_bar.value = shown
	if Game.is_cleared(str(info.id)):
		_plot_label.text = "개통 완료 · 후임들이 맡는 중"
	elif not grid.is_open(p):
		_plot_label.text = "아직 안 넓힌 구역"
	else:
		_plot_label.text = "치운 정도 %d%%  (목표 100%%)" % int(floor(shown * 100.0))


func show_radio(text: String) -> void:
	_radio_label.text = text
	if _radio_tween:
		_radio_tween.kill()
	_radio_tween = create_tween()
	_radio_tween.tween_property(_radio_panel, "modulate:a", 1.0, 0.2)
	_radio_tween.tween_interval(6.0)
	_radio_tween.tween_property(_radio_panel, "modulate:a", 0.0, 0.8)


## 짧은 알림(새 구역, 코인 모자람 등).
func toast(text: String) -> void:
	_toast.text = text
	if _toast_tween:
		_toast_tween.kill()
	_toast_tween = create_tween()
	_toast_tween.tween_property(_toast, "modulate:a", 1.0, 0.15)
	_toast_tween.tween_interval(2.2)
	_toast_tween.tween_property(_toast, "modulate:a", 0.0, 0.6)


## 추위로 굳는 동안 화면이 하얗게 언다.
func frost(duration: float) -> void:
	if _frost_tween:
		_frost_tween.kill()
	_frost_tween = create_tween()
	_frost_tween.tween_property(_frost, "color:a", 0.38, 0.15)
	_frost_tween.tween_interval(maxf(0.0, duration - 0.5))
	_frost_tween.tween_property(_frost, "color:a", 0.0, 0.35)


func _show_banner(title: String, sub: String) -> void:
	_banner_title.text = title
	_banner_sub.text = sub
	if _banner_tween:
		_banner_tween.kill()
	_banner_tween = create_tween()
	_banner_tween.tween_property(_banner, "modulate:a", 1.0, 0.3)
	_banner_tween.tween_interval(4.5)
	_banner_tween.tween_property(_banner, "modulate:a", 0.0, 1.0)


func _on_plot_cleared(id: String, bonus: int) -> void:
	var p := Game.plot_def(id)
	_rank_label.text = "계급: " + Game.rank()
	if Game.all_cleared():
		_show_banner("전역!", "부대 전체 제설 완료")
	else:
		_show_banner("%s 개통!" % str(p.get("name", id)), "+%d 코인 · 이제 후임들이 맡는다" % bonus)


func _on_rank(r: String) -> void:
	_rank_label.text = "계급: " + r
	if r != "전역":
		_banner_sub.text += "\n진급: " + r
