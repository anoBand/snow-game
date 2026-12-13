extends Node
## 자동 로드 "Game": 열린 · 개통한 구역, 계급, 코인, 도구(가진 것 · 지금 쓰는 것) · 업그레이드,
## 들고 있는 눈, 설정, 저장.

signal coins_changed(coins: int)
signal carried_changed(carried: float, capacity: float)
signal upgrades_changed
signal tool_changed(tool_id: String)
signal radio(text: String)
signal storm_changed(active: bool)
signal plot_opened(plot_id: String)
signal plot_cleared(plot_id: String, bonus: int)
signal rank_changed(rank: String)
signal coins_popped(amount: int, world_pos: Vector3)

const SAVE_PATH := "user://save.dat"
const SAVE_VERSION := 4
const SETTINGS_PATH := "user://settings.cfg" ## 설정은 "처음부터 다시"에도 남는다
const TOOL_ORDER := ["hand", "bucket", "pusher", "jet", "plow", "sun"]

var balance: Dictionary = {}
var opened: Array = [] ## 열린 구역 id
var cleared: Array = [] ## 개통한 구역 id
var current_tool := "hand"
var finished := false ## 전역 엔딩을 봤는지
var coins := 0.0
var carried_l := 0.0
var levels: Dictionary = {}
var total_dumped_l := 0.0
var total_coins := 0.0
var play_time := 0.0
var flags: Dictionary = {}
var saved_depths := PackedByteArray() ## 압축한 눈 높이
var saved_depths_size := 0
var saved_player := {}

## 설정: master/sfx = 음량(0~1), sensitivity = 마우스 감도 배율, shake = 화면 흔들림
var settings := {"master": 0.8, "sfx": 1.0, "sensitivity": 1.0, "shake": true}

var _plot_by_id: Dictionary = {}


func _init() -> void:
	balance = load_balance()
	for p in plot_defs():
		_plot_by_id[str(p.id)] = p
	opened = initial_open()


func _ready() -> void:
	if AudioServer.get_bus_index("SFX") == -1:
		AudioServer.add_bus()
		var idx := AudioServer.bus_count - 1
		AudioServer.set_bus_name(idx, "SFX")
		AudioServer.set_bus_send(idx, "Master")
	load_settings()


static func load_balance() -> Dictionary:
	var f := FileAccess.open("res://data/balance.json", FileAccess.READ)
	if f == null:
		push_error("balance.json을 열 수 없음")
		return {}
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	return parsed if parsed is Dictionary else {}


# ---------- 지도 · 구역 ----------

func world() -> Dictionary:
	return balance.get("world", {})


func plot_defs() -> Array:
	return world().get("plots", [])


func plot_def(id: String) -> Dictionary:
	return _plot_by_id.get(id, {})


func initial_open() -> Array:
	var out := []
	for p in plot_defs():
		if bool(p.get("open", false)):
			out.append(str(p.id))
	return out


func plot_area(id: String) -> float:
	var p := plot_def(id)
	if p.is_empty():
		return 0.0
	var r: Array = p.rect
	var sq := float(world().square)
	return (int(r[1]) - int(r[0]) + 1) * (int(r[3]) - int(r[2]) + 1) * sq * sq


func total_area() -> float:
	var s := 0.0
	for p in plot_defs():
		s += plot_area(str(p.id))
	return s


func is_open(id: String) -> bool:
	return opened.has(id)


func is_cleared(id: String) -> bool:
	return cleared.has(id)


## 넓히는 값: 면적 x 종류별 단가 x (1 + 증가율 x 지금까지 넓힌 횟수), 10코인 단위.
func expand_price(id: String) -> int:
	var p := plot_def(id)
	if p.is_empty():
		return -1
	var w := world()
	var kind: Dictionary = w.kinds[str(p.kind)]
	var n := maxi(0, opened.size() - initial_open().size())
	var raw := plot_area(id) * float(kind.price_m2) * (1.0 + float(w.price_growth) * n)
	return int(round(raw / 10.0)) * 10


## 연다. 옆에 붙어 있는지는 지도(Frontier)가 확인한다. free면 코인 없이(개발용).
func open_plot(id: String, free: bool = false) -> bool:
	if is_open(id) or plot_def(id).is_empty():
		return false
	var price := expand_price(id)
	if not free:
		if coins < price:
			return false
		coins -= price
		coins_changed.emit(int(coins))
	opened.append(id)
	plot_opened.emit(id)
	say_once("first_expand", "first_expand")
	var p := plot_def(id)
	if p.has("radio"):
		say_text_once("plot_" + id, str(p.radio))
	return true


## 개통: 보너스 코인, 후임 수입, 계급.
func clear_plot(id: String) -> int:
	if is_cleared(id) or not is_open(id):
		return 0
	var before := rank()
	cleared.append(id)
	var bonus := int(round(plot_area(id) * float(world().clear_bonus_m2)))
	coins += bonus
	total_coins += bonus
	coins_changed.emit(int(coins))
	plot_cleared.emit(id, bonus)
	if rank() != before:
		rank_changed.emit(rank())
	return bonus


func cleared_fraction() -> float:
	var total := total_area()
	if total <= 0.0:
		return 0.0
	var s := 0.0
	for id in cleared:
		s += plot_area(str(id))
	return s / total


func all_cleared() -> bool:
	return cleared.size() >= plot_defs().size()


func rank() -> String:
	var ranks: Array = balance.get("ranks", ["이병"])
	var at: Array = balance.get("rank_at", [0.0])
	if all_cleared():
		return str(ranks[ranks.size() - 1])
	var f := cleared_fraction()
	var r := 0
	for i in range(mini(at.size(), ranks.size() - 1)):
		if f >= float(at[i]) - 1e-6:
			r = i
	return str(ranks[r])


## 개통한 구역들을 후임이 맡아서 들어오는 코인(분당).
func income_per_min() -> float:
	var s := 0.0
	for id in cleared:
		s += plot_area(str(id))
	return s * float(world().get("income_m2_per_min", 0.0))


func add_income(delta: float) -> void:
	var per_min := income_per_min()
	if per_min <= 0.0:
		return
	var before := int(coins)
	coins += per_min * delta / 60.0
	total_coins += per_min * delta / 60.0
	if int(coins) != before:
		coins_changed.emit(int(coins))


# ---------- 도구 ----------

func has_tool(id: String) -> bool:
	return id == "hand" or level(id) > 0


func owned_tools() -> Array:
	var out := []
	for t in TOOL_ORDER:
		if has_tool(t):
			out.append(t)
	return out


func tool_id() -> String:
	return current_tool if has_tool(current_tool) else "hand"


func tool_mode() -> String:
	return str(balance.tools[tool_id()].get("mode", "carry"))


func set_tool(id: String) -> void:
	if not has_tool(id) or id == current_tool:
		return
	current_tool = id
	carried_l = 0.0
	tool_changed.emit(id)
	_emit_carried()


## 마우스 휠: 가진 도구를 차례로.
func cycle_tool(step: int) -> void:
	var list := owned_tools()
	if list.size() <= 1:
		return
	var i := list.find(tool_id())
	set_tool(str(list[(i + step + list.size()) % list.size()]))


func level(id: String) -> int:
	return int(levels.get(id, 0))


func upgrade_defs() -> Array:
	return balance.get("upgrades", [])


func upgrade_def(id: String) -> Dictionary:
	for u in upgrade_defs():
		if u.id == id:
			return u
	return {}


## 다음 단계 가격. 다 샀으면 -1.
func price(id: String) -> int:
	var u := upgrade_def(id)
	var prices: Array = u.get("prices", [])
	var lv := level(id)
	return int(prices[lv]) if lv < prices.size() else -1


## 이 NPC가 파는 것.
func items_for(seller: String) -> Array:
	var out := []
	for u in upgrade_defs():
		if str(u.get("seller", "")) == seller:
			out.append(u)
	return out


func requirement_ok(id: String) -> bool:
	var u := upgrade_def(id)
	var req := str(u.get("requires", ""))
	return req == "" or has_tool(req)


func can_buy(id: String) -> bool:
	var p := price(id)
	return p >= 0 and coins >= p and requirement_ok(id)


func buy(id: String) -> bool:
	if not can_buy(id):
		return false
	coins -= price(id)
	levels[id] = level(id) + 1
	var u := upgrade_def(id)
	coins_changed.emit(int(coins))
	upgrades_changed.emit()
	if u.has("unlock"):
		var t := str(u.unlock)
		var td: Dictionary = balance.tools[t]
		if td.has("radio"):
			radio.emit(str(td.radio))
		current_tool = ""
		set_tool(t)
		if owned_tools().size() > 1:
			say_once("tools", "tools")
	_emit_carried()
	return true


## 지금 도구의 최종 수치(업그레이드 반영).
func tool_stats() -> Dictionary:
	var tid := tool_id()
	var t: Dictionary = (balance.tools[tid] as Dictionary).duplicate()
	t["walk_speed"] = float(balance.player.walk_speed)
	t["dump_reach"] = float(balance.player.dump_reach)
	t["cold_resist"] = 0.0
	t["hold"] = 0.0
	for u in upgrade_defs():
		var stat: String = u.get("stat", "")
		var tool: String = u.get("tool", "")
		if stat == "" or (tool != "" and tool != tid) or not t.has(stat):
			continue
		var lv := level(u.id)
		if u.has("mul"):
			t[stat] = float(t[stat]) * (1.0 + float(u.mul) * lv)
		if u.has("add"):
			t[stat] = float(t[stat]) + float(u.add) * lv
	return t


func capacity_l() -> float:
	return float(tool_stats().get("capacity_l", 0.0))


# ---------- 눈 담기 · 버리기 · 녹이기 ----------

func add_carried(liters: float) -> void:
	carried_l = minf(capacity_l(), carried_l + liters)
	_emit_carried()


## 버리는 곳에 들어간(또는 녹인) 양만큼 코인. from_carried면 들고 있던 눈에서 뺀다.
## 반환: 받은 코인(정수 표시용).
func earn(liters: float, world_pos: Vector3, from_carried: bool = true) -> int:
	if liters <= 0.0:
		return 0
	if from_carried:
		carried_l = maxf(0.0, carried_l - liters)
	total_dumped_l += liters
	var before := int(coins)
	var gain := liters * float(world().get("pay", 0.1))
	coins += gain
	total_coins += gain
	var gained := int(coins) - before
	coins_changed.emit(int(coins))
	if gained > 0:
		coins_popped.emit(gained, world_pos)
	if from_carried:
		_emit_carried()
		say_once("first_dump", "first_dump")
	return gained


func _emit_carried() -> void:
	carried_changed.emit(carried_l, capacity_l())


# ---------- 무전 ----------

func say(key: String) -> void:
	var r: Dictionary = balance.get("radio", {})
	if r.has(key):
		radio.emit(r[key])


func say_once(flag: String, key: String) -> void:
	if flags.get(flag, false):
		return
	flags[flag] = true
	say(key)


func say_text_once(flag: String, text: String) -> void:
	if flags.get(flag, false):
		return
	flags[flag] = true
	radio.emit(text)


# ---------- 설정 ----------

func load_settings() -> void:
	var cf := ConfigFile.new()
	if cf.load(SETTINGS_PATH) == OK:
		for k in settings.keys():
			settings[k] = cf.get_value("settings", k, settings[k])
	apply_settings()


func set_setting(key: String, value: Variant) -> void:
	settings[key] = value
	apply_settings()
	var cf := ConfigFile.new()
	for k in settings.keys():
		cf.set_value("settings", k, settings[k])
	cf.save(SETTINGS_PATH)


func apply_settings() -> void:
	AudioServer.set_bus_volume_db(0, linear_to_db(maxf(float(settings.master), 0.0001)))
	AudioServer.set_bus_mute(0, float(settings.master) <= 0.001)
	var sfx := AudioServer.get_bus_index("SFX")
	if sfx >= 0:
		AudioServer.set_bus_volume_db(sfx, linear_to_db(maxf(float(settings.sfx), 0.0001)))
		AudioServer.set_bus_mute(sfx, float(settings.sfx) <= 0.001)


# ---------- 저장 ----------

func save_game(depths: PackedFloat32Array, player: Dictionary) -> void:
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f == null:
		return
	var raw := depths.to_byte_array()
	f.store_var({
		"v": SAVE_VERSION,
		"opened": opened,
		"cleared": cleared,
		"tool": current_tool,
		"finished": finished,
		"coins": coins,
		"carried": carried_l,
		"levels": levels,
		"total": total_dumped_l,
		"total_coins": total_coins,
		"time": play_time,
		"flags": flags,
		"depths": raw.compress(FileAccess.COMPRESSION_DEFLATE),
		"depths_size": raw.size(),
		"player": player,
	})


func load_game() -> void:
	if not FileAccess.file_exists(SAVE_PATH):
		return
	var f := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if f == null:
		return
	var d: Variant = f.get_var()
	if not (d is Dictionary) or int(d.get("v", 0)) != SAVE_VERSION:
		return
	opened = d.get("opened", initial_open())
	cleared = d.get("cleared", [])
	current_tool = str(d.get("tool", "hand"))
	finished = bool(d.get("finished", false))
	coins = float(d.get("coins", 0.0))
	carried_l = float(d.get("carried", 0.0))
	levels = d.get("levels", {})
	total_dumped_l = float(d.get("total", 0.0))
	total_coins = float(d.get("total_coins", 0.0))
	play_time = float(d.get("time", 0.0))
	flags = d.get("flags", {})
	saved_depths = d.get("depths", PackedByteArray())
	saved_depths_size = int(d.get("depths_size", 0))
	saved_player = d.get("player", {})


## 저장해 둔 눈 높이(없거나 크기가 다르면 빈 배열).
func load_depths(expected: int) -> PackedFloat32Array:
	if saved_depths.is_empty() or saved_depths_size != expected * 4:
		return PackedFloat32Array()
	var raw := saved_depths.decompress(saved_depths_size, FileAccess.COMPRESSION_DEFLATE)
	return raw.to_float32_array() if raw.size() == expected * 4 else PackedFloat32Array()


func reset_game() -> void:
	if FileAccess.file_exists(SAVE_PATH):
		DirAccess.remove_absolute(SAVE_PATH)
	opened = initial_open()
	cleared = []
	current_tool = "hand"
	finished = false
	coins = 0.0
	carried_l = 0.0
	levels = {}
	total_dumped_l = 0.0
	total_coins = 0.0
	play_time = 0.0
	flags = {}
	saved_depths = PackedByteArray()
	saved_depths_size = 0
	saved_player = {}
