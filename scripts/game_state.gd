extends Node
## 자동 로드 "Game": 구역 진행, 계급, 코인, 도구 · 업그레이드, 들고 있는 눈, 설정, 저장.

signal coins_changed(coins: int)
signal carried_changed(carried: float, capacity: float)
signal upgrades_changed
signal radio(text: String)
signal storm_changed(active: bool)
signal progress_changed(ratio: float)
signal zone_cleared(bonus: int)
signal coins_popped(amount: int, world_pos: Vector3)

const SAVE_PATH := "user://save.dat"
const SAVE_VERSION := 3
const SETTINGS_PATH := "user://settings.cfg" ## 설정은 "처음부터 다시"에도 남는다
const TOOL_ORDER := ["hand", "bucket", "pusher", "jet", "plow", "sun"]

var balance: Dictionary = {}
var zone_index := 0
var cleared_zones: Array = [] ## 개통한 구역 번호
var finished := false ## 전역 엔딩을 봤는지
var coins := 0.0
var carried_l := 0.0
var levels: Dictionary = {}
var total_dumped_l := 0.0
var total_coins := 0.0
var play_time := 0.0
var flags: Dictionary = {}
var saved_depths := PackedFloat32Array()
var saved_player := {}

## 설정: master/sfx = 음량(0~1), sensitivity = 마우스 감도 배율, shake = 화면 흔들림
var settings := {"master": 0.8, "sfx": 1.0, "sensitivity": 1.0, "shake": true}


func _init() -> void:
	balance = load_balance()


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


# ---------- 구역 · 계급 ----------

func zones() -> Array:
	return balance.get("zones", [])


func zone() -> Dictionary:
	return zones()[clampi(zone_index, 0, zones().size() - 1)]


func is_cleared(idx: int = -1) -> bool:
	return cleared_zones.has(zone_index if idx < 0 else idx)


func has_next_zone() -> bool:
	return zone_index + 1 < zones().size()


func next_zone_name() -> String:
	return str(zones()[zone_index + 1].name) if has_next_zone() else ""


func rank() -> String:
	var ranks: Array = balance.get("ranks", ["이병"])
	return str(ranks[mini(cleared_zones.size(), ranks.size() - 1)])


## 개통한 구역들을 후임이 맡아서 들어오는 코인(분당).
func income_per_min() -> float:
	var s := 0.0
	for i in cleared_zones:
		s += float(zones()[int(i)].get("maintain_income", 0))
	return s


func add_income(delta: float) -> void:
	var per_min := income_per_min()
	if per_min <= 0.0:
		return
	var before := int(coins)
	coins += per_min * delta / 60.0
	total_coins += per_min * delta / 60.0
	if int(coins) != before:
		coins_changed.emit(int(coins))


## 다음 구역으로. 도로 상태·위치는 새로 시작한다.
func advance_zone() -> bool:
	if not (is_cleared() and has_next_zone()):
		return false
	zone_index += 1
	carried_l = 0.0
	saved_depths = PackedFloat32Array()
	saved_player = {}
	return true


func clear_zone() -> void:
	if is_cleared():
		return
	cleared_zones.append(zone_index)
	var bonus := int(zone().get("clear_bonus", 0))
	coins += bonus
	total_coins += bonus
	coins_changed.emit(int(coins))
	zone_cleared.emit(bonus)
	if zone().has("radio_cleared"):
		radio.emit(str(zone().radio_cleared))


# ---------- 도구 · 업그레이드 ----------

## 가진 도구 중 가장 뒤 단계 도구.
func tool_id() -> String:
	for i in range(TOOL_ORDER.size() - 1, 0, -1):
		if level(TOOL_ORDER[i]) > 0:
			return TOOL_ORDER[i]
	return "hand"


func tool_mode() -> String:
	return str(balance.tools[tool_id()].get("mode", "carry"))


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


## 지금 상점에 보일 업그레이드. kind: "tool" / "perk". 빈 문자열이면 전부.
func visible_upgrades(kind: String = "") -> Array:
	var out := []
	for u in upgrade_defs():
		var t: String = u.get("tool", "")
		if kind != "" and u.get("kind", "tool") != kind:
			continue
		if int(u.get("zone_min", 0)) > zone_index:
			continue
		if t == "" or t == tool_id():
			out.append(u)
	return out


func can_buy(id: String) -> bool:
	var p := price(id)
	return p >= 0 and coins >= p


func buy(id: String) -> bool:
	if not can_buy(id):
		return false
	coins -= price(id)
	var before := tool_id()
	levels[id] = level(id) + 1
	if tool_id() != before:
		carried_l = 0.0
		var t: Dictionary = balance.tools[tool_id()]
		if t.has("radio"):
			radio.emit(str(t.radio))
	coins_changed.emit(int(coins))
	upgrades_changed.emit()
	_emit_carried()
	return true


## 지금 도구의 최종 수치(업그레이드 반영).
func tool_stats() -> Dictionary:
	var t: Dictionary = (balance.tools[tool_id()] as Dictionary).duplicate()
	t["walk_speed"] = float(balance.player.walk_speed)
	t["dump_reach"] = float(balance.player.dump_reach)
	t["cold_resist"] = 0.0
	t["hold"] = 0.0
	for u in upgrade_defs():
		var stat: String = u.get("stat", "")
		var tool: String = u.get("tool", "")
		if stat == "" or (tool != "" and tool != tool_id()) or not t.has(stat):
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


## 적재 구역에 들어간(또는 녹인) 양만큼 코인. from_carried면 들고 있던 눈에서 뺀다.
## 반환: 받은 코인(정수 표시용).
func earn(liters: float, world_pos: Vector3, from_carried: bool = true) -> int:
	if liters <= 0.0:
		return 0
	if from_carried:
		carried_l = maxf(0.0, carried_l - liters)
	total_dumped_l += liters
	var before := int(coins)
	var gain := liters * float(zone().get("pay", 0.2))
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


## 예전 이름(맨손 · 양동이 버리기).
func on_dumped(liters: float, world_pos: Vector3) -> int:
	return earn(liters, world_pos, true)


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
	f.store_var({
		"v": SAVE_VERSION,
		"zone": zone_index,
		"cleared_zones": cleared_zones,
		"finished": finished,
		"coins": coins,
		"carried": carried_l,
		"levels": levels,
		"total": total_dumped_l,
		"total_coins": total_coins,
		"time": play_time,
		"flags": flags,
		"depths": depths,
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
	zone_index = clampi(int(d.get("zone", 0)), 0, zones().size() - 1)
	cleared_zones = d.get("cleared_zones", [])
	finished = bool(d.get("finished", false))
	coins = float(d.get("coins", 0.0))
	carried_l = float(d.get("carried", 0.0))
	levels = d.get("levels", {})
	total_dumped_l = float(d.get("total", 0.0))
	total_coins = float(d.get("total_coins", 0.0))
	play_time = float(d.get("time", 0.0))
	flags = d.get("flags", {})
	saved_depths = d.get("depths", PackedFloat32Array())
	saved_player = d.get("player", {})


func reset_game() -> void:
	if FileAccess.file_exists(SAVE_PATH):
		DirAccess.remove_absolute(SAVE_PATH)
	zone_index = 0
	cleared_zones = []
	finished = false
	coins = 0.0
	carried_l = 0.0
	levels = {}
	total_dumped_l = 0.0
	total_coins = 0.0
	play_time = 0.0
	flags = {}
	saved_depths = PackedFloat32Array()
	saved_player = {}
