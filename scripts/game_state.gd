extends Node
## 자동 로드 "Game": 코인, 업그레이드, 들고 있는 눈, 저장.

signal coins_changed(coins: int)
signal carried_changed(carried: float, capacity: float)
signal upgrades_changed
signal radio(text: String)
signal storm_changed(active: bool)
signal progress_changed(ratio: float)
signal zone_cleared(bonus: int)
signal coins_popped(amount: int, world_pos: Vector3)

const SAVE_PATH := "user://save.dat"
const SETTINGS_PATH := "user://settings.cfg" ## 설정은 "처음부터 다시"에도 남는다
const SAVE_VERSION := 2

var balance: Dictionary = {}
var coins := 0.0
var carried_l := 0.0
var levels: Dictionary = {}
var total_dumped_l := 0.0
var play_time := 0.0
var cleared := false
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


static func load_balance() -> Dictionary:
	var f := FileAccess.open("res://data/balance.json", FileAccess.READ)
	if f == null:
		push_error("balance.json을 열 수 없음")
		return {}
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	return parsed if parsed is Dictionary else {}


# ---------- 도구 · 업그레이드 ----------

func tool_id() -> String:
	return "bucket" if level("bucket") > 0 else "hand"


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


## 지금 상점에 보일 업그레이드. kind: "tool"(지금 도구용) / "perk"(부가 능력). 빈 문자열이면 전부.
func visible_upgrades(kind: String = "") -> Array:
	var out := []
	for u in upgrade_defs():
		var t: String = u.get("tool", "")
		if kind != "" and u.get("kind", "tool") != kind:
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
		say_once("bucket", "bucket")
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
		if stat == "" or (tool != "" and tool != tool_id()):
			continue
		var lv := level(u.id)
		if u.has("mul"):
			t[stat] = float(t[stat]) * (1.0 + float(u.mul) * lv)
		if u.has("add"):
			t[stat] = float(t[stat]) + float(u.add) * lv
	return t


func capacity_l() -> float:
	return float(tool_stats().capacity_l)


# ---------- 눈 담기 · 버리기 ----------

func add_carried(liters: float) -> void:
	carried_l = minf(capacity_l(), carried_l + liters)
	_emit_carried()


## 버린 양만큼 코인. 반환: 받은 코인(정수 표시용).
func on_dumped(liters: float, world_pos: Vector3) -> int:
	if liters <= 0.0:
		return 0
	carried_l = maxf(0.0, carried_l - liters)
	total_dumped_l += liters
	var before := int(coins)
	coins += liters * float(balance.coin_per_liter)
	var gained := int(coins) - before
	coins_changed.emit(int(coins))
	coins_popped.emit(gained, world_pos)
	_emit_carried()
	say_once("first_dump", "first_dump")
	return gained


func _emit_carried() -> void:
	carried_changed.emit(carried_l, capacity_l())


func clear_zone() -> void:
	if cleared:
		return
	cleared = true
	var bonus := int(balance.zone.clear_bonus)
	coins += bonus
	coins_changed.emit(int(coins))
	zone_cleared.emit(bonus)
	say_once("cleared", "cleared")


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


# ---------- 저장 ----------

func save_game(depths: PackedFloat32Array, player: Dictionary) -> void:
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f == null:
		return
	f.store_var({
		"v": SAVE_VERSION,
		"coins": coins,
		"carried": carried_l,
		"levels": levels,
		"total": total_dumped_l,
		"time": play_time,
		"cleared": cleared,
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
	coins = float(d.get("coins", 0.0))
	carried_l = float(d.get("carried", 0.0))
	levels = d.get("levels", {})
	total_dumped_l = float(d.get("total", 0.0))
	play_time = float(d.get("time", 0.0))
	cleared = bool(d.get("cleared", false))
	flags = d.get("flags", {})
	saved_depths = d.get("depths", PackedFloat32Array())
	saved_player = d.get("player", {})


func reset_game() -> void:
	if FileAccess.file_exists(SAVE_PATH):
		DirAccess.remove_absolute(SAVE_PATH)
	coins = 0.0
	carried_l = 0.0
	levels = {}
	total_dumped_l = 0.0
	play_time = 0.0
	cleared = false
	flags = {}
	saved_depths = PackedFloat32Array()
	saved_player = {}
