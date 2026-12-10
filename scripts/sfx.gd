class_name Sfx
extends Node
## 효과음을 코드로 만든다(파일 없음). 웹의 샘플 재생 모드에서도 되도록 AudioStreamWAV로 만든다.

const RATE := 22050

var _players: Dictionary = {}
var _loops: Dictionary = {} ## 계속 나는 소리(비행기 엔진, 제설차, 인공 태양)


func _ready() -> void:
	_add("crunch", _noise(0.14, 0.9, 2400.0, 11, 0.35), 3)
	_add("thud", _noise(0.24, 1.0, 650.0, 23, 0.6), 2)
	_add("coin", _tone([1318.5, 1975.5], 0.18, 0.22), 3)
	_add("deny", _tone([196.0, 185.0], 0.14, 0.25), 1)
	_add("buy", _tone([880.0, 1108.7, 1318.5], 0.30, 0.22), 1)
	_add("fanfare", _tone([523.3, 659.3, 784.0, 1046.5], 0.9, 0.22), 1)
	_add("push", _noise(0.18, 0.7, 900.0, 31, 0.2), 2)
	_add_loop("jet", _loop_noise(1.0, 0.55, 5200.0, 0.0, 41))
	_add_loop("engine", _loop_noise(1.0, 0.6, 260.0, 55.0, 43))
	_add_loop("sun", _loop_noise(1.0, 0.25, 1200.0, 110.0, 47))


func _add_loop(sound_name: String, stream: AudioStreamWAV) -> void:
	var p := AudioStreamPlayer.new()
	p.stream = stream
	p.bus = "SFX"
	p.volume_db = -60.0
	add_child(p)
	_loops[sound_name] = p


## 계속 나는 소리: level 0이면 멈춤, 0~1이면 그 크기로. pitch로 엔진 회전 느낌.
func loop(sound_name: String, level: float, pitch: float = 1.0) -> void:
	var p: AudioStreamPlayer = _loops.get(sound_name)
	if p == null:
		return
	if level <= 0.01:
		if p.playing:
			p.stop()
		return
	p.volume_db = linear_to_db(clampf(level, 0.0, 1.0))
	p.pitch_scale = clampf(pitch, 0.3, 3.0)
	if not p.playing:
		p.play()


func stop_loops() -> void:
	for k in _loops:
		(_loops[k] as AudioStreamPlayer).stop()


## 반복용 소리: 걸러 낸 잡음 + (있으면) 낮은 사인파. 처음과 끝이 이어지게 둘 다 0 근처로 맞춘다.
func _loop_noise(dur: float, vol: float, cutoff: float, hum_hz: float, seed_value: int) -> AudioStreamWAV:
	var n := int(dur * RATE)
	var data := PackedByteArray()
	data.resize(n * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var a := 1.0 - exp(-TAU * cutoff / RATE)
	var y := 0.0
	var fade := int(0.02 * RATE)
	for i in range(n):
		var t := float(i) / RATE
		y += a * (rng.randf_range(-1.0, 1.0) - y)
		var s := y * 2.2
		if hum_hz > 0.0:
			s = s * 0.6 + sin(TAU * hum_hz * t) * 0.5 + sin(TAU * hum_hz * 2.0 * t) * 0.2
		var edge := minf(1.0, minf(float(i) / fade, float(n - 1 - i) / fade))
		s *= lerpf(0.6, 1.0, edge)
		data.encode_s16(i * 2, int(clampf(s * vol, -1.0, 1.0) * 32767.0))
	var w := _wav(data)
	w.loop_mode = AudioStreamWAV.LOOP_FORWARD
	w.loop_begin = 0
	w.loop_end = n
	return w


## 같은 소리가 겹쳐 나도록 플레이어를 여러 개 둔다.
func _add(sound_name: String, stream: AudioStreamWAV, voices: int) -> void:
	var list: Array[AudioStreamPlayer] = []
	for _i in range(voices):
		var p := AudioStreamPlayer.new()
		p.stream = stream
		p.bus = "SFX"
		add_child(p)
		list.append(p)
	_players[sound_name] = list


func play(sound_name: String, pitch_jitter: float = 0.08, volume_db: float = 0.0) -> void:
	var list: Array = _players.get(sound_name, [])
	for p in list:
		var player := p as AudioStreamPlayer
		if not player.playing:
			player.pitch_scale = 1.0 + randf_range(-pitch_jitter, pitch_jitter)
			player.volume_db = volume_db
			player.play()
			return
	if not list.is_empty():
		(list[0] as AudioStreamPlayer).play()


## 저역 통과한 잡음 + 지글거림 → 눈 밟는/퍼는 소리.
func _noise(dur: float, vol: float, cutoff: float, seed_value: int, grain: float) -> AudioStreamWAV:
	var n := int(dur * RATE)
	var data := PackedByteArray()
	data.resize(n * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var a := 1.0 - exp(-TAU * cutoff / RATE)
	var y := 0.0
	for i in range(n):
		var t := float(i) / RATE
		var env := minf(1.0, t / 0.004) * exp(-t * 5.0 / dur)
		var x := rng.randf_range(-1.0, 1.0)
		if rng.randf() < grain:
			x *= 2.2
		y += a * (x - y)
		var s := clampf(y * env * vol * 2.5, -1.0, 1.0)
		data.encode_s16(i * 2, int(s * 32767.0))
	return _wav(data)


## 사인파 음을 차례로(조금씩 겹쳐) 낸다.
func _tone(freqs: Array, dur: float, vol: float) -> AudioStreamWAV:
	var n := int(dur * RATE)
	var data := PackedByteArray()
	data.resize(n * 2)
	var seg := dur / float(freqs.size())
	for i in range(n):
		var t := float(i) / RATE
		var s := 0.0
		for k in range(freqs.size()):
			var t0 := k * seg
			if t < t0:
				continue
			var lt := t - t0
			var env := minf(1.0, lt / 0.005) * exp(-lt * 6.0 / maxf(seg * 2.0, 0.05))
			s += sin(TAU * float(freqs[k]) * lt) * env
		data.encode_s16(i * 2, int(clampf(s * vol, -1.0, 1.0) * 32767.0))
	return _wav(data)


func _wav(data: PackedByteArray) -> AudioStreamWAV:
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.stereo = false
	w.data = data
	return w
